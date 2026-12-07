'use client';

import { useEffect, useState } from 'react';
import { consoleError, consoleRequest } from '@/lib/net/http-console';
import s from './admin-console.module.css';

const labels: Record<string, string> = {
  windChance: 'Вероятность ветра, %', stormChance: 'Вероятность грозы, %',
  windMin: 'Ветрено — от, сек.', windMax: 'Ветрено — до, сек.',
  stormMin: 'Гроза — от, сек.', stormMax: 'Гроза — до, сек.',
  windBase: 'Ветер — базовая сила 0–1', windPeak: 'Ветер — максимальная сила 0–1',
  stormBase: 'Гроза — базовая сила ветра 0–1', stormPeak: 'Гроза — максимальная сила ветра 0–1',
  windGustMin: 'Ветер — интервал порывов от, сек.', windGustMax: 'Ветер — интервал порывов до, сек.',
  windGustLengthMin: 'Ветер — длительность порыва от, сек.', windGustLengthMax: 'Ветер — длительность порыва до, сек.',
  stormGustMin: 'Гроза — интервал порывов от, сек.', stormGustMax: 'Гроза — интервал порывов до, сек.',
  stormGustLengthMin: 'Гроза — длительность порыва от, сек.', stormGustLengthMax: 'Гроза — длительность порыва до, сек.',
  tailwind: 'Ветер — попутный бонус, %', headwind: 'Ветер — встречный штраф, %',
  stormTailwind: 'Гроза — попутный бонус, %', stormHeadwind: 'Гроза — встречный штраф, %',
  windDry: 'Ускорение высыхания на ветру, %', stormWet: 'Множитель намокания в грозу',
  stormComfort: 'Снижение комфорта за интервал, п. п.', stormComfortInterval: 'Интервал снижения комфорта, сек.',
  lightningMin: 'Молнии — интервал от, сек.', lightningMax: 'Молнии — интервал до, сек.',
  directionRate: 'Скорость изменения направления', rainIntensity: 'Интенсивность обычного дождя 0–1',
  stormRain: 'Интенсивность дождя в грозу 0–1', stormIntensity: 'Интенсивность грозы 0–1',
  transition: 'Длительность перехода, сек.',
};
const groups = [
  ['Вероятность и длительность', 'windChance stormChance windMin windMax stormMin stormMax'],
  ['Ветер', 'windBase windPeak stormBase stormPeak directionRate windGustMin windGustMax windGustLengthMin windGustLengthMax stormGustMin stormGustMax stormGustLengthMin stormGustLengthMax'],
  ['Эффекты персонажа', 'tailwind headwind stormTailwind stormHeadwind windDry stormWet stormComfort stormComfortInterval'],
  ['Осадки и молнии', 'rainIntensity stormRain stormIntensity lightningMin lightningMax transition'],
];
const kinds = { sun: 'Солнечно', cloud: 'Облачно', rain: 'Дождь', wind: 'Ветрено', storm: 'Гроза' };
type Rules = Record<string, number>;

export function WeatherSettingsTab() {
  const [rules, setRules] = useState<Rules | null>(null);
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState('');
  useEffect(() => {
    let active = true;
    void consoleRequest<{ rules: Rules }>('/weather').then(result => {
      if (!active) return;
      if (result.ok) setRules(result.rules);
      else setMessage(consoleError(result.reason));
    });
    return () => { active = false; };
  }, []);

  async function apply(force?: keyof typeof kinds) {
    setBusy(true);
    const result = await consoleRequest<{ rules: Rules }>('/weather', 'POST', force ? { force } : rules ?? {});
    setBusy(false);
    if (result.ok && !force) setRules(result.rules);
    setMessage(result.ok ? (force ? `На сервере включено «${kinds[force]}».` : 'Настройки погоды сохранены.') :
      result.reason === 'invalid_rules' ? 'Проверьте диапазоны и сумму вероятностей.' : consoleError(result.reason));
  }

  return <section className={s.panel}>
    <h2>Погода</h2>
    <div className={s.actions} aria-label="Установить погоду на сервере">
      {(Object.keys(kinds) as (keyof typeof kinds)[]).map(kind =>
        <button type="button" key={kind} disabled={busy || !rules} onClick={() => void apply(kind)}>{kinds[kind]}</button>)}
    </div>
    {rules && <form onSubmit={event => { event.preventDefault(); void apply(); }} className={s.stack}>
      {groups.map(([title, keys]) => <fieldset className={s.stack} key={title} disabled={busy}>
        <legend>{title}</legend>
        {keys.split(' ').map(key => <label className={s.actions} key={key}>
          <span>{labels[key]}</span>
          <input type="number" min={0} required step="any" value={Number.isNaN(rules[key]) ? '' : rules[key]}
            onChange={event => setRules({ ...rules, [key]: event.target.valueAsNumber })} />
        </label>)}
      </fieldset>)}
      <button type="submit" disabled={busy}>Сохранить</button>
    </form>}
    {message && <p role="status">{message}</p>}
  </section>;
}
