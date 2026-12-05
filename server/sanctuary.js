// Godot bundles the detailed map. The room uses the same horizontal bounds and
// spawn for movement, persistence and item placement on the shared grid.
export const SANCTUARY_ID = 9000;
export const SANCTUARY_PLACE = { id: SANCTUARY_ID, name: "Грибное святилище", zoneId: 1, zoneName: "Средиземье" };
export const SANCTUARY_MAP = {
  v: 2, cols: 26, rows: 26, margin: 0.5, seed: "sanctuary-a3b1acf1375101ab",
  place: SANCTUARY_PLACE,
  zones: [{ id: "grass", kind: "green", name: "Трава", c0: 0, c1: 25, r0: 0, r1: 25 }],
  spawns: [{ c: 13, r: 13 }],
  objects: [],
  passages: [],
};
