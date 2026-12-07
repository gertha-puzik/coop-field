'use client';

import { useEffect, useState } from 'react';
import { consoleError, consoleRequest } from '@/lib/net/http-console';
import s from './admin-console.module.css';

const fields = {
  wet: [
    ['rainSeconds', 'Секунды за 1% влажности', 0.1, 120],
    ['wetRecovery', 'Штраф к восстановлению энергии за стадию, %', 0, 25],
    ['wetComfort', 'Снижение комфорта за стадию, п. п.', 0, 25],
    ['dry1', 'Высыхание первой стадии, сек.', 1, 3600],
    ['dry2', 'Высыхание второй стадии, сек.', 1, 3600],
    ['dry3', 'Высыхание третьей стадии, сек.', 1, 3600],
    ['dry4', 'Высыхание четвёртой стадии, сек.', 1, 3600],
    ['sunDry', 'Сокращение высыхания на солнце, %', 0, 95],
    ['shelterDry', 'Сокращение высыхания в укрытии, %', 0, 95],
    ['sandDry', 'Сокращение высыхания на песке, %', 0, 95],
  ],
  trail: [['trailSpeed', 'Бонус к скорости на тропе, %', 0, 100]],
  shelter: [],
  nugget: [
    ['nuggetSpeed', 'Бонус к скорости после наггетса, %', 0, 100],
    ['nuggetDuration', 'Длительность, сек.', 1, 3600],
  ],
} as const;
const names = { wet: 'Промокание', trail: 'Лёгкий шаг', shelter: 'В укрытии', nugget: 'Бонус от наггетса' };
type Status = keyof typeof fields;
type NumericKey = (typeof fields)[Status][number][0];
type Rules = Record<NumericKey, number> & { order: Status[] };

export function EffectsSettingsTab() {
  const [rules, setRules] = useState<Rules | null>(null);
  const [message, setMessage] = useState('');
  const [busy, setBusy] = useState(false);
  useEffect(() => {
    let live = true;
    void consoleRequest<{ rules: Rules }>('/effects').then(result => {
      if (live && result.ok) setRules(result.rules);
      else if (live && !result.ok) setMessage(consoleError(result.reason));
    });
    return () => { live = false; };
  }, []);

  function move(index: number, offset: number) {
    if (!rules) return;
    const order = [...rules.order];
    [order[index], order[index + offset]] = [order[index + offset], order[index]];
    setRules({ ...rules, order });
    setMessage('');
  }

  async function save() {
    if (!rules) return;
    setBusy(true);
    const result = await consoleRequest<{ rules: Rules }>('/effects', 'POST', rules);
    setBusy(false);
    if (result.ok) setRules(result.rules);
    setMessage(result.ok ? 'Эффекты сохранены.' : consoleError(result.reason));
  }

  return <section className={s.panel}>
    <h2>Эффекты</h2>
    {rules && <form onSubmit={event => { event.preventDefault(); void save(); }} className={s.stack}>
      {rules.order.map((id, index) => <fieldset key={id} className={s.stack} disabled={busy}>
        <legend>{names[id]}</legend>
        <div className={s.actions}>
          <button type="button" disabled={index === 0} onClick={() => move(index, -1)} aria-label={`Поднять «${names[id]}»`}>↑</button>
          <button type="button" disabled={index === rules.order.length - 1} onClick={() => move(index, 1)} aria-label={`Опустить «${names[id]}»`}>↓</button>
        </div>
        {id === 'shelter' && <p>Нейтральное состояние. Сокращение высыхания настраивается в «Промокании».</p>}
        {fields[id].map(([key, label, min, max]) => <label key={key} className={s.actions}>
          <span>{label}</span>
          <input type="number" required min={min} max={max} step="0.1" value={Number.isNaN(rules[key]) ? '' : rules[key]}
            onChange={event => { setRules({ ...rules, [key]: event.target.valueAsNumber }); setMessage(''); }} />
        </label>)}
      </fieldset>)}
      <button type="submit" disabled={busy}>{busy ? 'Сохраняем…' : 'Сохранить'}</button>
    </form>}
    {message && <p role="status">{message}</p>}
  </section>;
}
