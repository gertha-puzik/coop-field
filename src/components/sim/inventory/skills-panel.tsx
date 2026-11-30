"use client";

import { useEffect, useRef, useState } from "react";
import { Icon, type IconName } from "@/components/players/profile-icons";
import { SKILL_IDS, SKILL_MAX, SKILL_NAMES, skillBonus, type SkillId, type SkillView } from "@/lib/net/skills";
import type { PlayerStats } from "@/lib/net/player-stats";
import { FieldShortcut } from "../field-shortcut";
import s from "./skills-panel.module.css";

const intervalNumber = new Intl.NumberFormat("ru",{maximumFractionDigits:2});
const icons: Record<SkillId,IconName> = {land:"paw",swim:"pulse",energy:"chart",food:"leaf",carry:"plus"};

export function SkillsPanel({stats}:{stats:PlayerStats|null}) {
  const [tab,setTab] = useState<"basic"|"personal">("basic");
  if (!stats?.skills || !stats.skillRules) return <p role="status">Загружаем навыки…</p>;
  const {skills, skillRules: rules} = stats;
  function description(id:SkillId, difficulty:number) {
    const rule = rules[id];
    const format = intervalNumber.format;
    const interval = format(rule.every * difficulty);
    const gain = `+${rule.gain}% за ${interval}`;
    switch (id) {
      case "land": return `${gain} сек. бега по суше с Shift`;
      case "swim": return `${gain} сек. плавания на глубине 4`;
      case "energy": return `${gain} потраченных ед. энергии`;
      case "food": return `${gain} ед. энергии и комфорта, восстановленных предметами`;
      case "carry": return `${gain} сек. с весом от ${rules.carry.load}% лимита. При полном весе в движении +${rules.carry.fullGain}% за ${format(rules.carry.fullEvery * difficulty)} сек.`;
    }
  }
  return <>
    <div className={s.tabs} role="tablist" aria-label="Виды навыков">
      {(["basic","personal"] as const).map(id=><button
        key={id} type="button" role="tab" id={`skills-${id}`} aria-controls="skills-content"
        aria-selected={tab===id} onClick={()=>setTab(id)}>
        <Icon name={id==="basic"?"paw":"cat"} />{id==="basic"?"Базовые":"Личные"}
      </button>)}
    </div>
    <div className={s.columns}>
      <div className={s.list} id="skills-content" role="tabpanel" aria-labelledby={`skills-${tab}`}>
        {tab==="personal"?<p className={s.personal}><Icon name="cat" size={44}/>Личные навыки пока в разработке.</p>:
          SKILL_IDS.map(id=>{
            const {level, progress, difficulty = 1} = skills[id];
            const max = level===SKILL_MAX;
            return <article className={s.skill} key={id}>
              <span className={s.badge}><Icon name={icons[id]} size={23}/></span>
              <div>
                <div className={s.line}><strong>{SKILL_NAMES[id]}</strong><span>Ур. {level}{!max && ` · ×${difficulty}`}</span></div>
                <div className={s.line}>
                  <progress max={100} value={max?100:progress} aria-label={`Прогресс: ${SKILL_NAMES[id]}`}/>
                  <span>{max?"Макс.":`${progress}%`}</span>
                </div>
                {!max && <small>{description(id,difficulty)}</small>}
              </div>
            </article>;
          })}
      </div>
      <aside className={s.summary}>
        <h3>Прирост от навыков</h3>
        <dl>{SKILL_IDS.map(id=><div key={id}>
          <dt><Icon name={icons[id]} />{id==="food"?"Эффекты предметов":SKILL_NAMES[id]}</dt>
          <dd>{skillBonus(id,skills[id].bonus)}</dd>
        </div>)}</dl>
      </aside>
    </div>
  </>;
}

export function SkillsButton({onOpen}:{onOpen:()=>void}) {
  return <FieldShortcut hotkey="T" label="Навыки" icon="paw" onClick={onOpen} />;
}

export function SkillNotifications({skills}:{skills?:SkillView}) {
  const previous = useRef<SkillView | undefined>(undefined);
  const [messages,setMessages] = useState<string[]>([]);
  useEffect(()=>{
    const before = previous.current;
    previous.current = skills;
    if (!before || !skills) return;
    const next = SKILL_IDS.flatMap(id=>{
      const old = before[id], current = skills[id];
      if (current.level > old.level) return [`${SKILL_NAMES[id]} · ур. ${current.level} · ${skillBonus(id,current.bonus-old.bonus)}`];
      if (current.level === old.level && current.progress > old.progress) {
        return [`${SKILL_NAMES[id]} +${current.progress-old.progress}% · шкала ${current.progress}%`];
      }
      return [];
    });
    if (next.length) setMessages(next);
  },[skills]);
  useEffect(()=>{
    if (!messages.length) return;
    const timer = window.setTimeout(()=>setMessages([]),4500);
    return ()=>window.clearTimeout(timer);
  },[messages]);
  return <div className={s.messages} role="status">
    {messages.map(message=><div key={message}>{message}</div>)}
  </div>;
}
