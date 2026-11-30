import assert from "node:assert/strict";
import { mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { comfortBonus, DEFAULT_STATS_RULES as rules, settleStats } from "../server/player-stats.js";

assert.equal(comfortBonus(54.99, rules), 0);
assert.equal(comfortBonus(55, rules), 4);
assert.equal(comfortBonus(60, rules), 8);
const base = { at: 0, energy: 0, comfort: 40 };
assert.deepEqual(settleStats(base, rules, 420000, []), { at: 420000, energy: 0, comfort: 40, comfortTickAt: 420000 });
const falling = settleStats({ ...base, comfort: 50.5 }, rules, 840000, [[0, 840000]]);
assert.equal(falling.comfort, 50);
assert.equal(falling.energy, 42);
const partial = settleStats({ ...base, comfort: 55.25 }, rules, 200_000, [[0, 200_000]]);
assert.equal(partial.comfort, 55.25);
const crossing = settleStats(partial, rules, 630_000, [[200_000, 630_000]]);
assert.equal(crossing.comfort, 54.75);
assert.ok(Math.abs(crossing.energy - 32.34) < 1e-10);

const data = mkdtempSync(path.join(tmpdir(), "player-stats-"));
const realNow = Date.now;
let time = realNow();
Date.now = () => time;
process.env.DATA_DIR = data;
try {
  const { touchActivity, recoveryRanges, bindStatsPresence } = await import("../server/presence.js");
  const { acceptSprint, sprintCredit } = await import("../server/sprint-energy.js");
  const { statsView, spendEnergy, checkpointStats, setCharacterStat } = await import("../server/inventory-store.js");
  bindStatsPresence(checkpointStats);
  const cat = { accountId: "runner", characterId: "cat" };
  const { accountId, characterId } = cat;
  const view = () => statsView(accountId, characterId).energy;
  touchActivity(accountId, true);
  assert.equal(view(), 100);
  assert.equal(spendEnergy(accountId, characterId, 98), true);
  assert.equal(acceptSprint(cat, false, time), false);
  assert.equal(view(), 2);
  assert.equal(acceptSprint(cat, true, time), true);
  assert.equal(view(), 0);
  assert.equal(sprintCredit(cat), true);
  for (let i = 0; i < 29; i++) {
    time += 100;
    assert.equal(acceptSprint(cat, true, time), true);
  }
  time += 100;
  assert.equal(acceptSprint(cat, true, time), false);
  assert.equal(sprintCredit(cat), false);
  assert.equal(spendEnergy(accountId, characterId, 10), false);

  // The live heartbeat has 45 seconds of life. Only the following 20 seconds
  // recover energy. Reconnecting must settle both portions before resetting it.
  time += 62_000;
  assert.equal(view(), 1);
  touchActivity(accountId, true);
  assert.equal(view(), 1);
  time += 10_000;
  assert.equal(view(), 1);

  const old = time;
  for (let i = 0; i < 14; i++) {
    time += 40_000;
    touchActivity("active", true);
  }
  assert.deepEqual(recoveryRanges("active", old, time), []);
  const { defaultTestMap, sanitizeTestMap, terrainAt } = await import("../server/testmap.js");
  const { tickWaterEnergy, saveWaterRules, waterRules } = await import("../server/water.js");
  const dry = defaultTestMap();
  assert.equal(sanitizeTestMap(dry).map.water, undefined);
  const water = sanitizeTestMap({ ...dry, water: {
    "0,0": 4, "1,0,1,1": 3, "1.5,0,0.5,1": 0, "2,0": 1,
  } }).map.water;
  assert.equal(terrainAt(water, 1.7, .5), 0);
  assert.equal(terrainAt(water, 1.2, .5), 3);
  assert.equal(sanitizeTestMap({ ...dry, water: [] }).map, undefined);
  touchActivity(accountId, true);
  setCharacterStat(accountId, characterId, "energy", 7);
  Object.assign(cat, { x: 1, y: 1 });
  tickWaterEnergy(cat, time, water);
  time += 2999;
  tickWaterEnergy(cat, time, water);
  assert.equal(view(), 7);
  tickWaterEnergy(cat, ++time, water);
  assert.equal(view(), 4);
  cat.x = 2;
  time += 1000;
  tickWaterEnergy(cat, time, water);
  cat.x = 3;
  tickWaterEnergy(cat, time, water);
  cat.x = 1;
  time += 2600;
  tickWaterEnergy(cat, time, water);
  assert.equal(view(), 4);
  time += 6000;
  tickWaterEnergy(cat, time, water);
  assert.equal(view(), 0);
  assert.equal(saveWaterRules({ ...waterRules(), drainDepth: 5 }), null);
  assert.equal(saveWaterRules({ ...waterRules(), drainSeconds: 5 }).drainSeconds, 5);
  const {
    skillView,skillRules,saveSkillRules,setCharacterSkill,drainEnergy,trainActiveSkills,
    flushSkillTraining,saveItem,grantItems,inventoryView,useItem,itemUseHistory,
  } = await import("../server/inventory-store.js");
  const learner = {accountId:"learner",characterId:"first"};
  const ids = [learner.accountId,learner.characterId];
  touchActivity(learner.accountId,true);
  const skill = id => skillView(...ids)[id];
  assert.equal(skill("energy").level,0);
  assert.equal(setCharacterSkill(...ids,"energy",-1),false);
  assert.equal(setCharacterSkill(...ids,"energy",11),false);
  assert.equal(saveSkillRules({...skillRules(),land:{...skillRules().land,every:0}}),null);
  assert.equal(setCharacterSkill(...ids,"energy",1),true);
  assert.equal(statsView(...ids).maxEnergy,110);
  assert.equal(statsView(...ids).energy,100,"a level does not refill energy");
  assert.equal(setCharacterStat(...ids,"energy",50),true);
  assert.equal(statsView(...ids).energy,55,"the admin value is a percentage of the current cap");
  assert.equal(spendEnergy(...ids,24),true);
  assert.equal(skill("energy").progress,0);
  drainEnergy(...ids,1,time);
  assert.equal(skill("energy").progress,10,"all energy sources share one accumulator");
  assert.equal(setCharacterSkill(...ids,"energy",1),true);
  assert.equal(skill("energy").progress,0,"manual level sets clear progress");
  trainActiveSkills(learner,4,time,"land");
  flushSkillTraining(time);
  trainActiveSkills(learner,1,time,"land");
  trainActiveSkills(learner,3,time,"swim");
  flushSkillTraining(time);
  assert.equal(skill("land").progress,1);
  assert.equal(skill("swim").progress,1);
  assert.equal(skillView(learner.accountId,"second").land.progress,0);

  const consume = () => {
    const inv = inventoryView(...ids);
    return useItem(...ids,{version:inv.version,from:{area:"bag",index:0},itemId:"nugget"});
  };
  assert.ok(saveItem({id:"nugget",name:"Наггетс",sprite:"/items/nugget.png",weight:3,energyRestore:3,comfortRestore:2}).item);
  assert.ok(grantItems("admin",...ids,{itemId:"nugget",quantity:3,operationId:"training-skill-food"}).inventory);
  assert.ok(consume().inventory);
  assert.equal(skill("food").progress,0);
  assert.ok(consume().inventory);
  assert.equal(skill("food").progress,5);
  assert.ok(consume().inventory);
  assert.equal(skill("food").progress,10,"unused restoration carries into the next item");
  setCharacterSkill(...ids,"food",5);
  assert.ok(grantItems("admin",...ids,{itemId:"nugget",quantity:1,operationId:"training-boost-food"}).inventory);
  assert.ok(consume().inventory);
  const {energy,comfort} = itemUseHistory(...ids,0).entries[0];
  assert.deepEqual([energy,comfort],[4.5,3]);
  assert.equal(skill("food").progress,0,"level 5 needs 21 units per award");
  setCharacterStat(...ids,"energy",100);
  setCharacterStat(...ids,"comfort",99);
  assert.ok(grantItems("admin",...ids,{itemId:"nugget",quantity:1,operationId:"training-capped-food"}).inventory);
  assert.ok(consume().inventory);
  assert.equal(skill("food").progress,0,"overflow does not train saturation");

  setCharacterSkill(...ids,"carry",2);
  assert.equal(inventoryView(...ids).maxWeight,36);
  assert.ok(grantItems("admin",...ids,{itemId:"nugget",quantity:12,operationId:"training-full-carry"}).inventory);
  trainActiveSkills(learner,15,time,null);
  flushSkillTraining(time);
  assert.equal(skill("carry").progress,0);
  trainActiveSkills(learner,15,time,"walk");
  flushSkillTraining(time);
  assert.equal(skill("carry").progress,0);
  trainActiveSkills(learner,15,time,"walk");
  flushSkillTraining(time);
  assert.equal(skill("carry").progress,2);
  trainActiveSkills(learner,15,time,null);
  flushSkillTraining(time);
  assert.equal(skill("carry").progress,2,"full inventory at rest only gets the normal bonus");
  assert.equal(grantItems("admin",...ids,{itemId:"nugget",quantity:1,operationId:"training-heavy-carry"}).error,"weight_limit");
  setCharacterSkill(...ids,"carry",0);
  assert.equal(inventoryView(...ids).weight,36,"lowering the cap preserves items");
  const faster = {...skillRules(),energy:{...skillRules().energy,every:1,gain:100}};
  assert.ok(saveSkillRules(faster));
  setCharacterSkill(...ids,"energy",9);
  assert.ok(spendEnergy(...ids,5));
  assert.deepEqual(skill("energy"),{level:10,progress:0,bonus:100,difficulty:5});
  assert.equal(statsView(...ids).energy,105,"unlocking a cap never refills remaining energy");

  const {advanceSkill,DEFAULT_SKILL_RULES,emptySkill}=await import("../server/skills.js");
  const land=DEFAULT_SKILL_RULES.land;
  const almostTwo={...emptySkill(),level:1,progress:99,remainder:4};
  assert.deepEqual(advanceSkill(almostTwo,land,10),{...emptySkill(),level:2,remainder:9});
  assert.deepEqual(advanceSkill(almostTwo,land,11),{...emptySkill(),level:2,progress:1});
  assert.deepEqual(advanceSkill(undefined,land,14999),{...emptySkill(),level:9,progress:99,remainder:24});
  assert.deepEqual(advanceSkill(undefined,land,15000),{...emptySkill(),level:10});
  const boostedFood=advanceSkill({...emptySkill(),level:5,remainder:14},DEFAULT_SKILL_RULES.food,7.5);
  assert.equal(boostedFood.progress,5);
  assert.equal(boostedFood.remainder,.5);
  console.log("player stats: PASS — decay, comfort bonus, sprint threshold, offline recovery and deep-water depletion");
} finally {
  Date.now = realNow;
  rmSync(data, { recursive: true, force: true });
}
