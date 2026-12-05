'use client';

import { useEffect, useState } from 'react';
import { Button } from '@/components/ui/button';

const releases = 'https://github.com/gertha-puzik/coop-field/releases';
const windowsArchive = 'Wanderpaws-Launcher-Windows-x64.zip';
const macArchive = 'Wanderpaws-Launcher-macOS-Universal.zip';
const macFallback = `${releases}/download/wanderpaws-preview-v0.1.53/${macArchive}`;

function downloadFor(catalogue: Release[], archive: string, fallback: string) {
  const latest = catalogue
    .filter(({ tag_name, draft, assets }) =>
      !draft && /^wanderpaws-preview-v\d+\.\d+\.\d+$/.test(tag_name) &&
      assets?.some(({ name }) => name === archive))
    .sort((a, b) => b.tag_name.localeCompare(a.tag_name, 'en', { numeric: true }))[0];
  return latest ? `${releases}/download/${latest.tag_name}/${archive}` : fallback;
}

type Release = { tag_name: string; draft: boolean; assets: { name: string }[] };

export function GodotTrial() {
  const [windowsDownload, setWindowsDownload] = useState(releases);
  const [macDownload, setMacDownload] = useState(macFallback);

  useEffect(() => {
    const controller = new AbortController();
    void fetch('https://api.github.com/repos/gertha-puzik/coop-field/releases?per_page=100', {
      signal: controller.signal,
    }).then(async (response) => {
      if (!response.ok) return;
      const catalogue: Release[] = await response.json();
      if (!Array.isArray(catalogue)) return;
      setWindowsDownload(downloadFor(catalogue, windowsArchive, releases));
      setMacDownload(downloadFor(catalogue, macArchive, macFallback));
    }).catch(() => {
      // The release listing is still usable when GitHub limits API requests.
    });
    return () => controller.abort();
  }, []);

  return (
    <div className="mt-3 flex flex-wrap justify-center gap-2">
      <Button variant="outline" asChild><a href="/game/">Играть в браузере</a></Button>
      <Button variant="outline" asChild><a href={windowsDownload}>Скачать лаунчер · Windows</a></Button>
      <Button variant="outline" asChild><a href={macDownload}>Скачать лаунчер · macOS</a></Button>
    </div>
  );
}
