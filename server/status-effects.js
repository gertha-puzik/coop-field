import fs from "node:fs";
import path from "node:path";
import { DATA_DIR } from "./config.js";
import { writeFileAtomic } from "./atomic-file.js";

export const STATUS_IDS = ["wet", "trail", "shelter", "nugget"];
const bounds = {
  rainSeconds: [0.1, 120], wetRecovery: [0, 25], wetComfort: [0, 25],
  dry1: [1, 3600], dry2: [1, 3600], dry3: [1, 3600], dry4: [1, 3600],
  sunDry: [0, 95], shelterDry: [0, 95], sandDry: [0, 95],
  trailSpeed: [0, 100], nuggetSpeed: [0, 100], nuggetDuration: [1, 3600],
};
const defaults = {
  rainSeconds: 3, wetRecovery: 10, wetComfort: 7,
  dry1: 60, dry2: 90, dry3: 150, dry4: 200,
  sunDry: 30, shelterDry: 30, sandDry: 15,
  trailSpeed: 5, nuggetSpeed: 10, nuggetDuration: 30, order: STATUS_IDS,
};
const file = path.join(DATA_DIR, "status-effects.json");
let rules = defaults;
const active = new Map();
const keyOf = (account, character) => account + ":" + character;

function parse(raw) {
  if (!raw || !Array.isArray(raw.order) || raw.order.length !== STATUS_IDS.length ||
      new Set(raw.order).size !== STATUS_IDS.length || !raw.order.every(id => STATUS_IDS.includes(id))) return null;
  for (const [key, [min, max]] of Object.entries(bounds))
    if (!Number.isFinite(raw[key]) || raw[key] < min || raw[key] > max) return null;
  return { ...Object.fromEntries(Object.keys(bounds).map(key => [key, raw[key]])), order: [...raw.order] };
}
try {
  rules = parse(JSON.parse(fs.readFileSync(file, "utf8"))) ?? defaults;
} catch (error) {
  if (error.code !== "ENOENT") console.error("Status effect settings:", error.message);
}
export const effectRules = () => rules;

export function saveEffectRules(raw) {
  const next = parse(raw);
  if (!next) return null;
  fs.mkdirSync(DATA_DIR, { recursive: true });
  writeFileAtomic(file, JSON.stringify(next));
  return rules = next;
}

export function wetStage(wet) {
  return Math.ceil(Math.max(0, Math.min(100, wet)) / 25);
}

export function advanceWet(wet, seconds, { immersion = 0, rain = false, sunny = false, shelter = false, sand = false, rainScale = shelter ? 0 : 1, windDry = 0, allowDry = true }, config = rules) {
  const floor = wetStage(immersion * 100) * 25;
  wet = Math.max(wet, floor);
  if (rain && rainScale > 0) return Math.min(100, wet + seconds * rainScale / config.rainSeconds);
  if (!allowDry) return wet;
  let time = seconds * (1 + windDry / 100) / ((sunny ? 1 - config.sunDry / 100 : 1) *
    (shelter ? 1 - config.shelterDry / 100 : 1) * (sand ? 1 - config.sandDry / 100 : 1));
  while (wet > floor && time > 0) {
    const stage = wetStage(wet);
    const lower = (stage - 1) * 25;
    const rate = 25 / config["dry" + stage];
    const untilLower = (wet - lower) / rate;
    if (time < untilLower) return Math.max(floor, wet - time * rate);
    wet = Math.max(floor, lower);
    time -= untilLower;
  }
  return wet;
}

export function currentWet(account, character, now = Date.now()) {
  const state = active.get(keyOf(account, character));
  if (!state) return 0;
  const drySeconds = Math.max(0, now - state.at - 1500) / 1000;
  const wet = advanceWet(state.wet, drySeconds, {});
  if (wet === 0 && drySeconds > 0) active.delete(keyOf(account, character));
  return wet;
}

export function wetModifiers(key, now) {
  const separator = key.indexOf(":");
  const stage = wetStage(currentWet(key.slice(0, separator), key.slice(separator + 1), now));
  return { recovery: 1 - stage * rules.wetRecovery / 100, comfort: stage * rules.wetComfort };
}

export function observeWet(cat, conditions, now, checkpoint) {
  const key = keyOf(cat.accountId, cat.characterId);
  const previous = active.get(key);
  if (previous && now - previous.at < 750) return null;
  const base = currentWet(cat.accountId, cat.characterId, now);
  const delta = previous ? Math.min(1.5, (now - previous.at) / 1000) : 0;
  const wet = advanceWet(base, delta, conditions);
  if (wetStage(wet) !== wetStage(base)) checkpoint(cat.accountId, cat.characterId, now);
  active.set(key, { at: now, wet });
  return wet;
}
