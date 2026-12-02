'use client';

import { useCallback, useState } from 'react';
import { Button } from '@/components/ui/button';
import { Dialog } from '@/components/ui/dialog';

const downloads = [
  { name: 'Windows (64-разрядная)', url: process.env.NEXT_PUBLIC_GODOT_TRIAL_WINDOWS_URL },
  { name: 'Linux (64-разрядная)', url: process.env.NEXT_PUBLIC_GODOT_TRIAL_LINUX_URL },
].filter((item) => item.url);

export function GodotTrial() {
  const [open, setOpen] = useState(false);
  const close = useCallback(() => setOpen(false), []);

  return (
    <>
      <Button className="wander-trial-button" variant="outline" aria-haspopup="dialog" onClick={() => setOpen(true)}>
        Попробовать пробную версию
      </Button>
      <Dialog open={open} onClose={close} labelledBy="godot-trial-title" describedBy="godot-trial-description">
        <h2 id="godot-trial-title" className="text-lg font-semibold">Пробная версия Godot</h2>
        <p id="godot-trial-description" className="mt-2 text-sm">
          {downloads.length
            ? 'Скачайте архив для своей системы, распакуйте его и запустите Элизию. Войдите своим игровым аккаунтом.'
            : 'Установочные сборки пока недоступны. В Элизию можно войти через браузер.'}
        </p>
        {downloads.length ? (
          <div className="mt-4 flex flex-wrap gap-2">
            {downloads.map(({ name, url }) => (
              <Button key={name} variant="primary" asChild><a href={url} download>Скачать для {name}</a></Button>
            ))}
          </div>
        ) : null}
        <div className="mt-4 flex flex-wrap gap-2">
          <Button variant="outline" asChild><a href="/game/">Играть в браузере</a></Button>
          <Button variant="ghost" onClick={close}>Закрыть</Button>
        </div>
      </Dialog>
    </>
  );
}
