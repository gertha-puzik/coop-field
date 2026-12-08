import { weatherSettings } from "./weather-settings.js";
import { atmoState } from "./atmo.js";
import { currentWet, observeWet } from "./status-effects.js";
import { publishedSanctuary } from "./sanctuary-publication.js";
// Native-only appearance state. Coordinates and inventory still use room authority.
import { SANCTUARY_ID, SANCTUARY_REST } from "./sanctuary.js";
import { recoverZoneEnergy, checkpointEffectStage, setCharacterStat } from "./inventory-store.js";

export const NATIVE_VIEW = "wanderpaws-view";
export const NATIVE_VIEW_LIMIT = 360000;
const PNG_MAGIC = Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]);

function send(ws, payload) {
  if (ws.readyState === 1 && ws.bufferedAmount < 1024 * 1024)
    ws.send(JSON.stringify([NATIVE_VIEW, payload]));
}

function validCoat(value) {
  if (value === "") return true;
  if (typeof value !== "string" || value.length > NATIVE_VIEW_LIMIT - 128 ||
      value.length % 4 !== 0 || !/^[A-Za-z0-9+/]+={0,2}$/.test(value)) return false;
  const png = Buffer.from(value, "base64");
  if (png.length < 45 || !png.subarray(0, 8).equals(PNG_MAGIC) ||
      png.readUInt32BE(8) !== 13 || png.toString("ascii", 12, 16) !== "IHDR") return false;
  return [png.readUInt32BE(16), png.readUInt32BE(20)].every(n => n >= 1 && n <= 256);
}

export function nativeRoomView(ws, raw, now = Date.now()) {
  const room = ws.room;
  const cat = room?.sockets.get(ws);
  if (!ws.wanderpawsNative || !ws.account || room?.fmt !== "test" || !cat || !raw) return;
  if (raw.type === "exposure" && cat.accountId && cat.characterId) {
    const atmosphere = atmoState(room, now);
    const weather = atmosphere.native?.kind ?? atmosphere.w;
    const settings = weatherSettings(), storm = weather === "storm";
    const protection = Number.isFinite(raw.rainProtection) ? Math.min(1, Math.max(0, raw.rainProtection)) : raw.shelter === true ? 1 : 0;
    const exposed = 1 - protection;
    const wet = observeWet(cat, {
      immersion: Number.isFinite(raw.immersion) ? Math.max(0, Math.min(1, raw.immersion)) : 0,
      shelter: raw.shelter === true && raw.canDry !== false, sand: raw.sand === true,
      rain: exposed > 0 && (weather === "rain" && settings.rainIntensity > 0 || storm && settings.stormRain > 0), rainScale: exposed * (storm ? settings.stormWet : 1),
      sunny: weather === "sun", allowDry: raw.canDry !== false,
      windDry: weather === "wind" ? settings.windDry * (1 - Math.min(1, Math.max(0, Number(raw.windProtection) || 0))) : 0,
    }, now, checkpointEffectStage);
    if (wet !== null) {
      const seconds = Math.min(1.5, Math.max(0, (now - (cat.stormExposureAt ?? now)) / 1000));
      cat.stormExposureAt = now;
      cat.stormComfortCredit = storm && exposed > 0 ? (cat.stormComfortCredit ?? 0) + seconds * exposed : 0;
      if (cat.stormComfortCredit >= settings.stormComfortInterval) {
        cat.stormComfortCredit -= settings.stormComfortInterval;
        if (settings.stormComfort > 0) setCharacterStat(cat.accountId, cat.characterId, "comfort", settings.stormComfort, true);
      }
      const value = Math.round(wet * 10) / 10;
      send(ws, { id: cat.id, wet: value });
      if (Math.round(value) !== cat.nativeWet) {
        cat.nativeWet = Math.round(value);
        for (const peer of room.sockets.keys())
          if (peer !== ws && peer.wanderpawsNative && peer.account) send(peer, { id: cat.id, wet: value });
      }
    }
    return;
  }
  if (raw.type === "sync") {
    if (now - (cat.nativeSyncedAt ?? 0) < 2000) return;
    cat.nativeSyncedAt = now;
    for (const peer of room.cats.values()) {
      if (peer === cat) continue;
      if (peer.nativeCoat) send(ws, { id: peer.id, coat: peer.nativeCoat });
      if (peer.accountId && peer.characterId) send(ws, { id: peer.id, wet: currentWet(peer.accountId, peer.characterId, now) });
      if (peer.nativePose) send(ws, { id: peer.id, ...peer.nativePose });
    }
    return;
  }
  let view;
  if (raw.type === "coat") {
    if (now - (cat.nativeCoatAt ?? 0) < 1000 || !validCoat(raw.coat)) return;
    cat.nativeCoatAt = now;
    cat.nativeCoat = raw.coat;
    view = { coat: raw.coat };
  } else if (raw.type === "motion") {
    if (now - (cat.nativeMotionAt ?? 0) < 40 ||
        ![0, 1, 2, 3, 5, 6, 7, 8, 9].includes(raw.pose) ||
        ![raw.height, raw.yaw, raw.roll].every(Number.isFinite)) return;
    cat.nativeMotionAt = now;
    view = cat.nativePose = {
      pose: raw.pose,
      height: Math.max(-4, Math.min(32, raw.height)),
      yaw: raw.yaw % (Math.PI * 2),
      roll: Math.max(-0.8, Math.min(0.8, raw.roll)),
    };
  } else return;
  for (const peer of room.sockets.keys())
    if (peer !== ws && peer.wanderpawsNative && peer.account) send(peer, { id: cat.id, ...view });
}

export function tickSanctuaryRest(rooms, now) {
  const zones = publishedSanctuary()?.rest ?? [{ ...SANCTUARY_REST, angle: 0 }];
  const resting = new Map();
  for (const room of rooms.values()) {
    for (const [ws, cat] of room.sockets) {
      if (!ws.wanderpawsNative || !cat.accountId || !cat.characterId || cat.locationId !== SANCTUARY_ID) continue;
      const x = (cat.fm && Number.isFinite(cat.fx) ? cat.fx : cat.x - 1) + (cat.freeFoot?.dx ?? 0.5);
      const y = (cat.fm && Number.isFinite(cat.fy) ? cat.fy : cat.y - 1) + (cat.freeFoot?.dy ?? 0.5);
      const previous = cat.nativeRest;
      cat.nativeRest = { x, y, at: now };
      const pose = now - (cat.nativeMotionAt ?? 0) < 1500 ? cat.nativePose?.pose : 0;
      if (!previous || cat.jp || (pose !== 0 && pose !== 3) ||
          Math.hypot(x - previous.x, y - previous.y) > 0.02) continue;
      let rate = 0;
      for (const zone of zones) {
        const dx = x - zone.x, dy = y - zone.y;
        const cos = Math.cos(zone.angle), sin = Math.sin(zone.angle);
        if (Math.abs(dx * cos - dy * sin) <= zone.halfWidth &&
            Math.abs(dx * sin + dy * cos) <= zone.halfLength) rate = Math.max(rate, zone.rate);
      }
      if (rate > 0) {
        const key = cat.accountId + ":" + cat.characterId;
        resting.set(key, Math.min(1, Math.max(0, now - previous.at) / 1000) * rate);
      }
    }
  }
  recoverZoneEnergy(resting, now);
}
