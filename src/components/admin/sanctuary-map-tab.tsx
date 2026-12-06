'use client';

import { useState } from 'react';
import { consoleError, consoleRequest } from '@/lib/net/http-console';
import s from './admin-console.module.css';

export function SanctuaryMapTab() {
  const [file, setFile] = useState<File | null>(null);
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState('');
  const [failed, setFailed] = useState(false);

  async function publish() {
    if (!file || busy) return;
    setBusy(true);
    setFailed(false);
    setMessage('');
    try {
      if (file.size > 12 * 1024 * 1024) throw new Error('Максимальный размер файла — 12 МБ.');
      let map: unknown;
      try { map = JSON.parse(await file.text()); }
      catch { throw new Error('Не удалось прочитать JSON. Используй «Экспорт JSON» в редакторе локаций.'); }
      const result = await consoleRequest<{ cols: number; rows: number }>('/sanctuary-map', 'POST', map);
      if (!result.ok) {
        if (result.reason === 'sanctuary_occupied') throw new Error('В Святилище ещё есть игроки. Опубликуй карту, когда комната опустеет.');
        if (result.reason === 'invalid_sanctuary_map') throw new Error('Карта не прошла проверку. Проверь размеры, точку появления и объекты.');
        throw new Error(consoleError(result.reason));
      }
      setMessage(`Карта ${result.cols} × ${result.rows} опубликована. Игра загрузит её при входе в Святилище.`);
    } catch (error) {
      setFailed(true);
      setMessage(error instanceof Error ? error.message : 'Не удалось опубликовать карту.');
    } finally {
      setBusy(false);
    }
  }

  return <section className={s.panel}>
    <h2>Грибное святилище</h2>
    <p>Выбери JSON из редактора локаций. Новая карта заменит текущую, когда комната пуста.</p>
    <form className={s.actions} onSubmit={event => { event.preventDefault(); void publish(); }}>
      <input type="file" accept=".json,application/json" aria-label="Экспорт карты" disabled={busy}
        onChange={event => { setFile(event.target.files?.[0] ?? null); setMessage(''); }} />
      <button type="submit" disabled={!file || busy}>{busy ? 'Публикация…' : 'Опубликовать карту'}</button>
    </form>
    {message && <p role={failed ? 'alert' : 'status'} className={failed ? s.error : undefined}>{message}</p>}
  </section>;
}
