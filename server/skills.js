export const SKILL_MAX = 10;
export const DEFAULT_SKILL_RULES = {
  land: { bonus: 3, every: 5, gain: 1 },
  swim: { bonus: 3, every: 3, gain: 1 },
  energy: { bonus: 10, every: 25, gain: 10 },
  food: { bonus: 10, every: 7, gain: 5 },
  carry: { bonus: 3, every: 30, gain: 1, load: 50, fullEvery: 15, fullGain: 2 },
};
export const SKILL_IDS = Object.keys(DEFAULT_SKILL_RULES);
const bounds = { bonus: [0,100], every: [.1,3600], gain: [1,100], load: [1,100],
  fullEvery: [.1,3600], fullGain: [1,100] };
export const emptySkill = () => ({level:0, progress:0, remainder:0, fullRemainder:0});
export function parseSkillRules(raw) {
  if (!raw || typeof raw !== "object") return null;
  const rules = {};
  for (const [id, defaults] of Object.entries(DEFAULT_SKILL_RULES)) {
    const row = raw[id];
    if (!row || typeof row !== "object") return null;
    rules[id] = {};
    for (const key of Object.keys(defaults)) {
      const value = row[key], [min,max] = bounds[key];
      if (!Number.isFinite(value) || value < min || value > max ||
          (key.endsWith("ain") && !Number.isInteger(value))) return null;
      rules[id][key] = value;
    }
  }
  return rules;
}

export const skillDifficulty = level => Math.min(5, 1 + Math.floor(level / 2));

export function advanceSkill(row, rule, amount, full = false) {
  const old = row ?? emptySkill();
  if (old.level >= SKILL_MAX || amount <= 0) return old;
  const key = full ? "fullRemainder" : "remainder";
  const base = full ? rule.fullEvery : rule.every;
  const gain = full ? rule.fullGain : rule.gain;
  let remaining = old[key] + amount;
  let {level, progress} = old;
  while (level < SKILL_MAX) {
    const interval = base * skillDifficulty(level);
    const steps = Math.min(Math.floor((remaining + 1e-9) / interval), Math.ceil((100-progress) / gain));
    if (steps <= 0) break;
    remaining -= steps * interval;
    progress += steps * gain;
    if (progress >= 100) {
      level++;
      progress -= 100;
    }
  }
  return level === SKILL_MAX ? {...emptySkill(),level} :
    {...old,level,progress,[key]:Math.max(0,remaining)};
}
