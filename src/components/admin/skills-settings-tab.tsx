"use client";

import { useEffect, useState } from "react";
import { consoleError, consoleRequest } from "@/lib/net/http-console";
import { SKILL_IDS, SKILL_NAMES, skillBonus, type SkillRules } from "@/lib/net/skills";
import s from "./admin-console.module.css";

const thresholds = {
  land:"Секунд бега по суше",swim:"Секунд плавания на глубине 4",
  energy:"Единиц потраченной энергии",food:"Единиц восстановления предметами",
  carry:"Секунд с тяжёлым грузом",
};

export function SkillsSettingsTab() {
  const [draft,setDraft] = useState<SkillRules|null>(null);
  const [error,setError] = useState("");
  const [note,setNote] = useState("");
  const [busy,setBusy] = useState(false);
  useEffect(()=>{
    let active = true;
    void consoleRequest<{rules:SkillRules}>("/skills").then(result=>{
      if (!active) return;
      if(result.ok) setDraft(result.rules);
      else setError(consoleError(result.reason));
    });
    return ()=>{active=false;};
  },[]);
  async function save() {
    if(!draft || busy) return;
    setBusy(true);setNote("");setError("");
    const result = await consoleRequest<{rules:SkillRules}>("/skills","POST",draft);
    setBusy(false);
    if(result.ok) {setDraft(result.rules);setNote("Правила навыков сохранены.");}
    else setError(consoleError(result.reason));
  }
  return <section className={s.panel}>
    <h2>Базовые навыки</h2>
    <p>Базовые интервалы действуют для уровней 1–2. Далее интервалы умножаются на 2, 3, 4 и 5 каждые два уровня.</p>
    {error && <p role="alert" className={s.error}>{error}</p>}
    {note && <p role="status">{note}</p>}
    {!draft ? !error && <p>Загружаем правила навыков…</p> : <form className={s.stack} onSubmit={event=>{event.preventDefault();void save();}}>
      {SKILL_IDS.map(id=>{
        const fields:{key:keyof SkillRules["carry"];label:string;min:number;max:number;step:number|"any"}[] = [
          {key:"bonus",label:`Прирост за уровень (${skillBonus(id,draft[id].bonus)})`,min:0,max:100,step:"any"},
          {key:"every",label:thresholds[id],min:.1,max:3600,step:"any"},
          {key:"gain",label:"Прогресс за интервал, %",min:1,max:100,step:1},
          ...(id==="carry"?([
            {key:"load",label:"Минимальная загрузка, % лимита",min:1,max:100,step:"any"},
            {key:"fullEvery",label:"Секунд движения с полным весом",min:.1,max:3600,step:"any"},
            {key:"fullGain",label:"Прогресс при полном весе, %",min:1,max:100,step:1},
          ] as const):[]),
        ];
        return <fieldset className={s.panel} key={id} disabled={busy}>
          <legend>{SKILL_NAMES[id]}</legend>
          <div className={s.filters}>{fields.map(({key,label,min,max,step})=>{
            const value=id==="carry" ? draft.carry[key] : draft[id][key as "bonus"|"every"|"gain"];
            return <label key={key}>
              {label}<input required type="number" min={min} max={max} step={step}
                value={Number.isFinite(value)?value:""}
                onChange={event=>{const value=event.currentTarget.valueAsNumber;setDraft(old=>old&&({...old,[id]:{...old[id],[key]:value}}));setNote("");}}/>
            </label>;
          })}</div>
        </fieldset>;
      })}
      <button type="submit" disabled={busy}>Сохранить правила навыков</button>
    </form>}
  </section>;
}
