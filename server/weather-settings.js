import fs from "node:fs";
import path from "node:path";
import { DATA_DIR } from "./config.js";
import { writeFileAtomic } from "./atomic-file.js";

export const WEATHER_KINDS = ["sun", "cloud", "rain", "wind", "storm"];
const file = path.join(DATA_DIR, "weather-settings.json");
export const WEATHER_FIELDS = {
  windChance: [18, 0, 100], stormChance: [10, 0, 100],
  windMin: [480, 30, 14400], windMax: [900, 30, 14400],
  stormMin: [240, 30, 14400], stormMax: [480, 30, 14400],
  windBase: [0.4, 0, 1], windPeak: [0.7, 0, 1],
  stormBase: [0.65, 0, 1], stormPeak: [1, 0, 1],
  windGustMin: [15, 1, 180], windGustMax: [40, 1, 180],
  windGustLengthMin: [3, 0.5, 90], windGustLengthMax: [7, 0.5, 90],
  stormGustMin: [5, 1, 180], stormGustMax: [20, 1, 180],
  stormGustLengthMin: [4, 0.5, 90], stormGustLengthMax: [10, 0.5, 90],
  tailwind: [5, 0, 25], headwind: [5, 0, 25],
  stormTailwind: [8, 0, 25], stormHeadwind: [8, 0, 25],
  windDry: [30, 0, 200], stormWet: [1.75, 1, 5],
  stormComfort: [0.5, 0, 20], stormComfortInterval: [60, 5, 600],
  lightningMin: [15, 8, 180], lightningMax: [45, 8, 180],
  directionRate: [0.25, 0, 5], rainIntensity: [0.6, 0, 1],
  stormRain: [1, 0, 1], stormIntensity: [0.85, 0, 1], transition: [22, 2, 120],
};
export const WEATHER_DEFAULTS = Object.fromEntries(Object.entries(WEATHER_FIELDS).map(([key, [value]]) => [key, value]));
let settings = WEATHER_DEFAULTS;

function parse(raw) {
  if (!raw || Object.entries(WEATHER_FIELDS).some(([key, [, min, max]]) =>
    !Number.isFinite(raw[key]) || raw[key] < min || raw[key] > max)) return null;
  if (raw.windChance + raw.stormChance > 100) return null;
  for (const key of ["wind", "storm", "lightning", "windGust", "stormGust", "windGustLength", "stormGustLength"])
    if (raw[key + "Min"] > raw[key + "Max"]) return null;
  if (raw.windBase > raw.windPeak || raw.stormBase > raw.stormPeak) return null;
  return Object.fromEntries(Object.keys(WEATHER_FIELDS).map(key => [key, raw[key]]));
}
try {
  settings = parse({ ...WEATHER_DEFAULTS, ...JSON.parse(fs.readFileSync(file, "utf8")) }) ?? WEATHER_DEFAULTS;
} catch (error) {
  if (error.code !== "ENOENT") console.error("Weather settings:", error.message);
}
export const weatherSettings = () => settings;
export function saveWeatherSettings(raw) {
  const next = parse(raw);
  if (!next) return null;
  fs.mkdirSync(DATA_DIR, { recursive: true });
  writeFileAtomic(file, JSON.stringify(next));
  return settings = next;
}

const between = (min, max) => min + Math.random() * (max - min);
export function rollWeather(previous, random = Math.random) {
  const pool = WEATHER_KINDS.filter(kind => kind !== previous).map(kind =>
    [kind, kind === "wind" ? settings.windChance : kind === "storm" ? settings.stormChance :
      (100 - settings.windChance - settings.stormChance) / 3]);
  const total = pool.reduce((sum, row) => sum + row[1], 0);
  let roll = random() * total;
  for (const [kind, weight] of pool) {
    if (weight > 0 && roll < weight) return kind;
    roll -= weight;
  }
  return pool.find(row => row[1] > 0)?.[0] ?? previous;
}

export function changeNativeWeather(state, kind, now, ordinaryDuration) {
  const previous = state.native?.kind ?? state.w;
  const previousDirection = state.native?.direction;
  const direction = previousDirection ?? between(0, Math.PI * 2);
  const mode = kind === "wind" || kind === "storm" ? kind : null;
  const duration = mode ? Math.round(between(settings[mode + "Min"], settings[mode + "Max"]) * 1000) : ordinaryDuration;
  state.w = kind === "wind" ? "cloud" : kind === "storm" ? "rain" : kind;
  state.ws = now;
  state.wl = duration;
  const lightning = [];
  if (kind === "storm") {
    let next = between(settings.lightningMin, settings.lightningMax);
    while (next < duration / 1000) {
      lightning.push(Math.round(next * 100) / 100);
      next += between(settings.lightningMin, settings.lightningMax);
    }
  }
  state.native = { kind, previous, direction, seed: Math.trunc(between(1, 1_000_000)),
    lightning, ordinaryDuration, startedAt: now, endsAt: now + duration };
}

export function nativeWeatherAnchor(state) {
  return { ...state.native, rules: settings };
}
