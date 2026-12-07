/**
 * One day/night clock and weather for the Elysiae world, separate anchors
 * for public rooms. Each uses the wire anchor {t, cs, pl, wl, w, ws, dp}.
 * Weather advances on its own interval and net.js runs the 5 s ticker. Phase and
 * weather names, default lengths and clamp bounds are imported from
 * ./protocol.js (W3 canon, mirrored by src/lib/net/protocol.ts).
 */
import {
  EV, ATMO_PHASE_LIST, ATMO_WEATHER_LIST, ATMO_PHASE_MS_DEF, ATMO_WEATHER_MS_DEF,
  ATMO_PHASE_MS_MIN, ATMO_PHASE_MS_MAX, ATMO_WEATHER_MS_MIN, ATMO_WEATHER_MS_MAX,
} from "./protocol.js";
import { changeNativeWeather, nativeWeatherAnchor, rollWeather, WEATHER_KINDS } from "./weather-settings.js";
import { broadcast, rooms } from "./room.js";
import { atmoLengths } from "./runtime-config.js";
// F2 §3.4 + мандат владелицы 2026-11-08: гейт atmoset/atmo — ДВА слоя. Глобальный
// master-ключ atmo.playerControl (runtime-слой) глушит игроков во ВСЕХ комнатах;
// per-room override atmo.allowPlayerAtmosphereControl настраивает отдельную комнату
// (эффективность = глобальный && (override ?? true)). НЕ путать с живым краевым
// механизмом: сам якорь и его трансляции не меняются — гейт только молча
// отбрасывает кадры УПРАВЛЕНИЯ от игроков.
import { isPlayerAtmoControlAllowed } from "./room-config.js";

const ATMO_DAYPARTS = new Set(ATMO_PHASE_LIST);
const ATMO_WEATHERS = new Set(ATMO_WEATHER_LIST);
let worldAtmosphere;
const lastPublished = new WeakMap();

/**
 * Стартовое состояние атмосферы новой комнаты: цикл открывается серединой «дня»,
 * погода — солнечная, её отсчёт пошёл сейчас.
 */
function atmoDefaults(now) {
  const len = atmoLengths();
  const pl = len.pl || ATMO_PHASE_MS_DEF;
  const wl = len.wl || ATMO_WEATHER_MS_DEF;
  return {
    cs: now - Math.round(1.5 * pl), // floor(1.5)=1 → «день»
    pl,
    wl,
    w: "sun",
    ws: now,
  };
}

const atmoPhaseIdx = (a, now) => Math.floor((((now - a.cs) / a.pl) % 4) + 4) % 4;

/**
 * Текущее состояние атмосферы комнаты. Погода доезжает лениво: если её интервал
 * истёк — выбирается другая (из двух оставшихся), отсчёт начинается заново.
 * Рассылку смен делает тикер (atmoTimer) и обработчики atmo/atmoset.
 */
function atmoState(room, now = Date.now()) {
  const a = room.fmt === "test"
    ? (worldAtmosphere ??= atmoDefaults(now))
    : (room.atmo ??= atmoDefaults(now));
  if (room.fmt === "test") {
    if (!a.native || now - a.ws >= a.wl)
      changeNativeWeather(a, a.native ? rollWeather(a.native.kind) : a.w, now, a.native?.ordinaryDuration ?? a.wl);
  } else if (now - a.ws >= a.wl) {
    const others = [...ATMO_WEATHERS].filter((x) => x !== a.w);
    a.w = others[Math.floor(Math.random() * others.length)];
    a.ws = now;
  }
  return a;
}

/** Якорь атмосферы для рассылки: часы цикла + погода + часть суток на момент now. */
function atmoAnchor(room, now = Date.now()) {
  return anchorOf(atmoState(room, now), now);
}

function anchorOf(a, now) {
  return { t: now, cs: a.cs, pl: a.pl, wl: a.wl, w: a.w, ws: a.ws, dp: ATMO_PHASE_LIST[atmoPhaseIdx(a, now)], ...(a.native ? { nativeWeather: nativeWeatherAnchor(a) } : {}) };
}

function atmoBroadcast(room, now = Date.now()) {
  const state = atmoState(room, now);
  publishAtmosphere(room, state, anchorOf(state, now));
}

function publishAtmosphere(room, state, anchor) {
  lastPublished.set(state, anchor);
  if (room.fmt !== "test") {
    broadcast(room, EV.ATMO, anchor, null);
    return;
  }
  for (const location of rooms.values()) {
    if (location.fmt === "test") broadcast(location, EV.ATMO, anchor, null);
  }
}

export function tickAtmosphere(now = Date.now()) {
  const seen = new Set();
  for (const room of rooms.values()) {
    if (!room.sockets.size) continue;
    const state = atmoState(room, now);
    if (seen.has(state)) continue;
    seen.add(state);
    const previous = lastPublished.get(state);
    const phase = ATMO_PHASE_LIST[atmoPhaseIdx(state, now)];
    if (!previous || previous.dp !== phase || previous.ws !== state.ws || previous.w !== state.w || (state.native && previous.nativeWeather?.rules !== nativeWeatherAnchor(state).rules)) {
      publishAtmosphere(room, state, anchorOf(state, now));
    }
  }
}

/**
 * Атмосфера комнаты — общая для всех и живёт сама: сутки едут непрерывно
 * (утро → день → вечер → ночь → утро), погода меняется по своему интервалу.
 * Клиент → ["atmo", { dp, w }] — перемотать цикл к середине части суток dp и
 * поставить погоду w (кнопки в панели). Сервер переприменяет значения и шлёт
 * ВСЕМ в области действия якоря (включая отправителя). При входе якорь
 * приходит в field, право на управление проверяется по комнате отправителя.
 */
function atmo(ws, payload = {}) {
  const room = ws.room;
  if (!room || !room.sockets.get(ws)) return;
  // Гейт двух слоёв: глобальный master-ключ atmo.playerControl + per-room
  // override. Отказ — прежний механизм невалидных кадров: молчаливый drop.
  if (!isPlayerAtmoControlAllowed(room.code)) return;
  const dp = String(payload.dp || "");
  const w = String(payload.w || "");
  if (!ATMO_DAYPARTS.has(dp) || !ATMO_WEATHERS.has(w)) return;
  const now = Date.now();
  const a = atmoState(room, now);
  a.cs = now - (ATMO_PHASE_LIST.indexOf(dp) + 0.5) * a.pl;
  if (room.fmt === "test") changeNativeWeather(a, w, now, a.native.ordinaryDuration);
  else { a.w = w; a.ws = now; }
  atmoBroadcast(room, now);
}

/**
 * Клиент → ["atmoset", { pl, wl }] — длительности части суток (pl) и интервала
 * погоды (wl) в минутах. Общие для мира Элизии или текущей комнаты гротов:
 * игроки получают новый якорь рассылкой. Позиция суток при смене темпа
 * сохраняется (день не прыгает в ночь), отсчёт погоды начинается заново.
 */
function atmoset(ws, payload = {}) {
  const room = ws.room;
  if (!room || !room.sockets.get(ws)) return;
  // Тот же гейт для слайдеров «Сутки»/«Погода» (atmoset): глобальный master-
  // ключ + per-room override, отказ — молчаливый drop.
  if (!isPlayerAtmoControlAllowed(room.code)) return;
  const plMin = Number(payload.pl);
  const wlMin = Number(payload.wl);
  // Отсутствующее/мусорное значение (NaN, 0, null) просто не применяется.
  const hasPl = Number.isFinite(plMin) && plMin > 0;
  const hasWl = Number.isFinite(wlMin) && wlMin > 0;
  if (!hasPl && !hasWl) return;
  const now = Date.now();
  const a = atmoState(room, now);
  if (hasPl) {
    const pl = Math.round(Math.min(ATMO_PHASE_MS_MAX, Math.max(ATMO_PHASE_MS_MIN, plMin * 60_000)));
    if (pl !== a.pl) {
      // Сохраняем позицию в цикле (0..1 долю полных суток), чтобы картинка не прыгала.
      const frac = ((((now - a.cs) / (a.pl * 4)) % 1) + 1) % 1;
      a.pl = pl;
      a.cs = now - frac * pl * 4;
    }
  }
  if (hasWl) {
    a.wl = Math.round(Math.min(ATMO_WEATHER_MS_MAX, Math.max(ATMO_WEATHER_MS_MIN, wlMin * 60_000)));
    if (a.native) changeNativeWeather(a, a.native.kind, now, a.wl);
    else a.ws = now;
  }
  atmoBroadcast(room, now);
}

export function forceWorldWeather(kind, now = Date.now()) {
  if (!WEATHER_KINDS.includes(kind)) return false;
  const state = worldAtmosphere ??= atmoDefaults(now);
  changeNativeWeather(state, kind, now, state.native?.ordinaryDuration ?? state.wl);
  const anchor = anchorOf(state, now);
  lastPublished.set(state, anchor);
  for (const room of rooms.values()) if (room.fmt === "test") broadcast(room, EV.ATMO, anchor, null);
  return true;
}

export { atmoPhaseIdx, atmoState, atmoAnchor, atmoBroadcast, atmo, atmoset };
