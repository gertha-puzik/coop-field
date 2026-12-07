import fs from "node:fs";
import path from "node:path";
import { createHash } from "node:crypto";
import { DATA_DIR } from "./config.js";
import { writeFileAtomic } from "./atomic-file.js";
import { SANCTUARY_MAP } from "./sanctuary.js";

export const SANCTUARY_UPLOAD_LIMIT = 12 * 1024 * 1024;
const file = path.join(DATA_DIR, "sanctuary-published.json");
const record = value => value && typeof value === "object" && !Array.isArray(value);
const number = (value, min, max) => Number.isFinite(value) && value >= min && value <= max;
const cell = (value, limit) => Number.isInteger(value) && value >= 0 && value < limit;
const finiteOptional = (row, key, min, max) => !(key in row) || number(row[key], min, max);
const models = new Set(JSON.parse(fs.readFileSync(new URL("./sanctuary-models.json", import.meta.url), "utf8")));
const builtinKinds = new Set(["tree", "stone", "plant", "grass", "cliff", "cave", "rock_arch", "gameplay_zone", "fireflies"]);
let current;

function validate(map) {
  if (!record(map) || !Number.isInteger(map.cols) || !Number.isInteger(map.rows) ||
      !number(map.cols, 8, 56) || !number(map.rows, 8, 56)) return false;
  const { cols, rows } = map;
  const validCell = row => record(row) && cell(row.c, cols) && cell(row.r, rows);
  if (!Array.isArray(map.spawns) || map.spawns.length < 1 || map.spawns.length > cols * rows ||
      !map.spawns.every(validCell) || !Array.isArray(map.objects) || map.objects.length > 4096) return false;
  if (!map.objects.every(row => validCell(row) && typeof row.kind === "string" &&
      (models.has(row.model) || ((row.model === undefined || row.model === "") && builtinKinds.has(row.kind))) &&
      (!("x" in row || "y" in row) || (number(row.x, 0, cols) && row.x < cols && number(row.y, 0, rows) && row.y < rows)) &&
      finiteOptional(row, "s", 0.1, 100) && finiteOptional(row, "world_y", -64, 64) &&
      ["rot", "pitch", "roll"].every(key => finiteOptional(row, key, -36000, 36000)) &&
      (row.kind !== "cliff" || (number(row.width, 2, 14) && number(row.height, 0.5, 6) &&
        finiteOptional(row, "cliff_base", -14.88, 14.88))) &&
      (row.kind !== "gameplay_zone" || (record(row.zone) &&
        ["shelter", "rest", "comfort", "blocked", "sound", "camera"].includes(row.zone.type) &&
        ["width", "height", "length"].every(key => finiteOptional(row.zone, key, 0.2, 56)) &&
        ["rain_cover", "wind_cover", "weather_audio"].every(key => finiteOptional(row.zone, key, 0, 1)) &&
        (!("can_dry" in row.zone) || typeof row.zone.can_dry === "boolean") &&
        ["strength", "energy_rate", "comfort_rate"].every(key => finiteOptional(row.zone, key, -3, 3)))))) return false;
  const grids = [
    ["elev", 1, value => number(value, 0, 6)],
    ["water", 1, value => number(value, 0, 6)],
    ["paths", 1, value => typeof value === "boolean" || typeof value === "string" || typeof value === "number"],
    ["trail_samples", 5, value => value === true],
    ["water_detail", 5, value => Number.isInteger(value) && number(value, 0, 4)],
    ["height_samples", 5, value => number(value, -12, 12)],
    ["grass_samples", 5, value => Array.isArray(value) && value.length === 6 &&
      value.every((component, index) => number(component, 0, [1, 1, 1, 1.25, 2, 1][index]))],
    ["grass_erase_samples", 5, value => number(value, 0, 1)],
    ["surface_samples", 5, value => Array.isArray(value) && value.length === 4 && value.every(weight => number(weight, 0, 1))],
    ["pond_levels", 5, value => number(value, -2, 0.061)],
  ];
  return grids.every(([key, scale, valid]) => {
    const corners = key === "height_samples" || key === "surface_samples" || key === "grass_samples" || key === "grass_erase_samples" ? 1 : 0;
    if (!(key in map)) return true;
    if (!record(map[key])) return false;
    return Object.entries(map[key]).every(([coord, value]) => {
      const match = /^(0|[1-9]\d*),(0|[1-9]\d*)$/.exec(coord);
      return match && cell(Number(match[1]), cols * scale + corners) && cell(Number(match[2]), rows * scale + corners) && valid(value);
    });
  }) && ["environment", "physics_models", "editor_layers"].every(key => !(key in map) || record(map[key]));
}

function publication(body, raw) {
  const seed = "sanctuary-" + createHash("sha256").update(body).digest("hex").slice(0, 16);
  const { cols, rows } = raw;
  const map = { ...SANCTUARY_MAP, seed, cols, rows,
    spawns: raw.spawns.map(({ c, r }) => ({ c, r })),
    zones: [{ ...SANCTUARY_MAP.zones[0], c1: cols - 1, r1: rows - 1 }] };
  const rest = [];
  for (const row of raw.objects) {
    if (row.kind !== "gameplay_zone") continue;
    const z = row.zone;
    const rate = z.type === "rest" ? z.strength ?? 1 : z.type === "shelter" ? z.energy_rate ?? 0 : 0;
    if (rate <= 0) continue;
    rest.push({
      x: row.x ?? row.c + 0.5, y: row.y ?? row.r + 0.5,
      halfWidth: (z.width ?? 3) / 3.5, halfLength: (z.length ?? 3) / 3.5,
      angle: (row.rot ?? 0) * Math.PI / 180, rate,
    });
  }
  return { body, raw, map, rest };
}

export function publishedSanctuary() {
  if (current !== undefined) return current;
  try {
    const body = fs.readFileSync(file);
    const raw = JSON.parse(body);
    if (body.length > SANCTUARY_UPLOAD_LIMIT || !validate(raw)) throw new Error("invalid map");
    current = publication(body, raw);
  } catch (error) {
    if (error.code !== "ENOENT") console.error("Sanctuary publication:", error.message);
    current = null;
  }
  return current;
}

export function publishSanctuary(raw) {
  if (!validate(raw)) return null;
  // Only editor fields are published. Derived room metadata stays server-owned.
  const fields = ["cols", "rows", "spawns", "objects", "zones", "elev", "water", "water_detail", "height_samples",
    "surface_samples", "grass_samples", "grass_erase_samples", "pond_levels", "trail_samples", "paths", "environment", "physics_models", "editor_layers", "auto_stone", "bare"];
  const layout = Object.fromEntries(fields.filter(key => Object.hasOwn(raw, key)).map(key => [key, raw[key]]));
  layout.zones = [{ c0: 0, c1: layout.cols - 1, r0: 0, r1: layout.rows - 1, kind: "green" }];
  layout.bare = true;
  layout.elev ??= {};
  layout.water ??= {};
  const body = Buffer.from(JSON.stringify(layout));
  if (body.length > SANCTUARY_UPLOAD_LIMIT) return null;
  const next = publication(body, layout);
  fs.mkdirSync(DATA_DIR, { recursive: true });
  writeFileAtomic(file, body);
  current = next;
  return next.map;
}
