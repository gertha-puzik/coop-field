export const SKILL_MAX = 10;
export const SKILL_NAMES = {
  land: "Скорость передвижения",
  swim: "Скорость плавания",
  energy: "Запас энергии",
  food: "Насыщаемость",
  carry: "Грузоподъёмность",
} as const;
export type SkillId = keyof typeof SKILL_NAMES;
export const SKILL_IDS = Object.keys(SKILL_NAMES) as SkillId[];
export type SkillView = Record<SkillId,{level:number;progress:number;bonus:number;difficulty?:number}>;
type Rule = {bonus:number;every:number;gain:number};
export type SkillRules = Record<SkillId,Rule> & {
  carry: Rule & {load:number;fullEvery:number;fullGain:number};
};
export const skillBonus = (id:SkillId, value:number) =>
  `+${new Intl.NumberFormat("ru",{maximumFractionDigits:2}).format(value)}${id==="energy" || id==="carry" ? " ед." : "%"}`;
