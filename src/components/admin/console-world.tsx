'use client';
import { useCallback,useEffect,useState,type ReactNode } from 'react';
import { consoleRequest,consoleError } from '@/lib/net/http-console';
import { ConsoleSubtabs } from './console-subtabs';
import { WaterSettingsTab } from './water-settings-tab';
import { WeatherSettingsTab } from './weather-settings-tab';
import { EffectsSettingsTab } from './effects-settings-tab';
import { SanctuaryMapTab } from './sanctuary-map-tab';
import { ResourceSpawnTab } from './resource-spawn-tab';
import { SKILL_IDS, SKILL_NAMES, SKILL_MAX, type SkillId, type SkillView } from '@/lib/net/skills';
import s from './admin-console.module.css';
type Location={id:number;name:string;zoneName:string;spawns:{index:number;c:number;r:number;automatic?:boolean}[]};
type Field={rooms:{room:string;title:string;cats:{id:number;accountId:string|null;accountLogin:string|null;login:string;x:number;y:number;locationLabel?:string;skills?:SkillView|null}[]}[];locations:Location[]};
const statLabels = { energy: 'энергии', comfort: 'комфорта' } as const;
type Stat = keyof typeof statLabels;

function FieldPlayers() {
  const [data,setData]=useState<Field|null>(null),[error,setError]=useState(''),[target,setTarget]=useState<Record<string,string>>({}),[busy,setBusy]=useState(''),[note,setNote]=useState('');
  const load=useCallback(async()=>{const r=await consoleRequest<Field>('/field');if(r.ok)setData(r);else setError(consoleError(r.reason));},[]);
  useEffect(()=>{void load();const id=setInterval(()=>void load(),10000);return()=>clearInterval(id);},[load]);
  const teleport=async(accountId:string)=>{const [locationId,spawnIndex]=(target[accountId] || '').split(':').map(Number);setBusy(accountId);setError('');const r=await consoleRequest('/teleport','POST',{accountId,locationId,spawnIndex});setBusy('');if(!r.ok)setError(consoleError(r.reason));else await load();};
  const setStat = async (catId: number, accountId: string, login: string, stat: Stat, value: number) => {
    setBusy(String(catId)); setError(''); setNote('');
    const result = await consoleRequest('/player-stat', 'POST', { accountId, catId, stat, value });
    setBusy('');
    if (!result.ok) setError(consoleError(result.reason));
    else setNote(`${login} · установлено ${value}% ${statLabels[stat]}`);
  };
  async function setSkill(catId:number,accountId:string,login:string,skill:SkillId,level:number) {
    setBusy(String(catId));setError('');setNote('');
    const result = await consoleRequest('/player-skill','POST',{accountId,catId,skill,level});
    setBusy('');
    if (!result.ok) setError(consoleError(result.reason));
    else {setNote(`${login} · ${SKILL_NAMES[skill]}: уровень ${level}`);await load();}
  }
  return <section className={s.panel}><h2>Игроки на поле</h2>{error?<p role="alert" className={s.error}>{error}</p>:null}{note?<p role="status">{note}</p>:null}
    <div className={s.tableWrap}><table className={s.table}><thead><tr><th>Игрок</th><th>Местонахождение</th><th>Координаты</th><th>Телепортировать на спавн</th><th>Характеристики и навыки</th></tr></thead><tbody>
      {data?.rooms.flatMap(room=>room.cats.map((cat)=><tr key={`${room.room}:${cat.id}`}><td>{cat.login}<br/><small>{cat.accountLogin}</small></td><td>{cat.locationLabel || room.title}</td><td>{cat.x}, {cat.y}</td><td>{cat.accountId?<div className={s.actions}>
        <select aria-label={`Точка спавна: ${cat.login}`} value={target[cat.accountId] || ''} onChange={e=>setTarget({...target,[cat.accountId!]:e.target.value})}><option value="">Выберите локацию и спавн</option>
          {data.locations.map(location=><optgroup key={location.id} label={`${location.zoneName} · ${location.name}`}>{location.spawns.map(spawn=><option key={spawn.index} value={`${location.id}:${spawn.index}`}>{spawn.automatic ? 'Свободная точка спавна' : `Спавн ${spawn.index+1} (${spawn.c+1}, ${spawn.r+1})`}</option>)}</optgroup>)}
        </select><button type="button" disabled={!!busy || !target[cat.accountId]} onClick={()=>void teleport(cat.accountId!)}>Переместить</button>
      </div>:<span className={s.muted}>Гостевая комната</span>}</td><td>{cat.accountId && cat.locationLabel ? (
        <div className={s.actions}>
          {(Object.keys(statLabels) as Stat[]).map(stat => (
            <form className={s.actions} key={stat} onSubmit={event => {
              event.preventDefault();
              const value = Number(new FormData(event.currentTarget).get('value'));
              void setStat(cat.id, cat.accountId!, cat.login, stat, value);
            }}>
              <input name="value" type="number" min={0} max={100} step="any" required
                aria-label={`Процент ${statLabels[stat]} — ${cat.login}`} placeholder="%"
                disabled={!!busy} className={s.statInput} />
              <button type="submit" disabled={!!busy}>Установить % {statLabels[stat]}</button>
            </form>
          ))}
          {cat.skills && <form className={s.actions} onSubmit={event=>{
            event.preventDefault();
            const form = new FormData(event.currentTarget);
            void setSkill(cat.id,cat.accountId!,cat.login,form.get('skill') as SkillId,Number(form.get('level')));
          }}>
            <select name="skill" aria-label={`Навык — ${cat.login}`} disabled={!!busy}>{SKILL_IDS.map(id=><option key={id} value={id}>{SKILL_NAMES[id]} · ур. {cat.skills![id].level}</option>)}</select>
            <input name="level" type="number" min={0} max={SKILL_MAX} step={1} required aria-label={`Уровень навыка — ${cat.login}`} disabled={!!busy} className={s.statInput}/>
            <button type="submit" disabled={!!busy}>Установить уровень</button>
          </form>}
        </div>
      ) : null}</td></tr>))}
    </tbody></table></div>{data && !data.rooms.length?<p className={s.muted}>На поле никого нет.</p>:null}
  </section>;
}
export function ConsoleWorld({permissions,settings,armor}:{permissions:string[];settings:ReactNode;armor:ReactNode}) {
  return <ConsoleSubtabs tabs={[
    ...(permissions.includes('world')?[{id:'field',label:'Игроки на поле',content:<FieldPlayers/>},{id:'resource-spawn',label:'Спавн предметов',content:<ResourceSpawnTab/>},{id:'sanctuary-map',label:'Грибное святилище',content:<SanctuaryMapTab/>}]:[]),
    ...(permissions.includes('config')?[{id:'settings',label:'Настройки мира',content:<ConsoleSubtabs inlineLabel="Настройки мира" tabs={[{id:'general',label:'Общие',content:<div className={s.stack}>{settings}{armor}</div>},{id:'water',label:'Вода',content:<WaterSettingsTab/>},{id:'weather',label:'Погода',content:<WeatherSettingsTab/>},{id:'effects',label:'Эффекты',content:<EffectsSettingsTab/>}]}/>}]:[]),
  ]}/>;
}
