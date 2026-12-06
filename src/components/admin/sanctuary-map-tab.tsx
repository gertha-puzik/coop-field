'use client';

import { useState } from 'react';
import { consoleError } from '@/lib/net/http-console';
import { apiFetch, asText } from '@/lib/net/http-auth';
import s from './admin-console.module.css';

const CHUNK_BYTES = 384 * 1024;
const uploadErrors: Record<string, string> = {
  sanctuary_occupied: 'В Святилище ещё есть игроки. Опубликуй карту, когда комната опустеет.',
  invalid_sanctuary_map: 'Карта не прошла проверку. Проверь размеры, точку появления и объекты.',
  sanctuary_upload_interrupted: 'Загрузка прервалась. Нажми «Опубликовать карту» ещё раз.',
  sanctuary_upload_busy: 'Сервер уже принимает другие карты. Попробуй немного позже.',
};

function encodeChunk(bytes: Uint8Array) {
  let raw = '';
  for (let i = 0; i < bytes.length; i += 8192) {
    raw += String.fromCharCode(...bytes.subarray(i, i + 8192));
  }
  return btoa(raw);
}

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
      if (!map || typeof map !== 'object' || Array.isArray(map)) throw new Error(uploadErrors.invalid_sanctuary_map);
      const id = crypto.randomUUID();
      for (let offset = 0; offset < file.size; offset += CHUNK_BYTES) {
        const part = await file.slice(offset, offset + CHUNK_BYTES).arrayBuffer();
        const { status, row } = await apiFetch('/cfg/console/sanctuary-map/upload', {
          method: 'POST', body: { id, offset, size: file.size, data: encodeChunk(new Uint8Array(part)) },
        });
        if (status === 413) throw new Error('Прокси отклонил часть файла (HTTP 413).');
        if (!status) throw new Error('Не удалось связаться с сервером. Попробуй загрузить карту ещё раз.');
        if (status === 404 && !row?.reason) throw new Error('Сервер ещё не поддерживает загрузку карты по частям.');
        if (row?.ok !== true) {
          const reason = asText(row?.reason, `HTTP ${status}`);
          throw new Error(uploadErrors[reason] || consoleError(reason));
        }
        const end = offset + part.byteLength;
        if (end === file.size && typeof row.cols === 'number' && typeof row.rows === 'number') {
          setMessage(`Карта ${row.cols} × ${row.rows} опубликована. Игра загрузит её при входе в Святилище.`);
        } else if (row.offset === end && end < file.size) {
          setMessage(`Загрузка карты… ${Math.floor(end / file.size * 100)}%`);
        } else {
          throw new Error('Сервер не подтвердил публикацию карты.');
        }
      }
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
