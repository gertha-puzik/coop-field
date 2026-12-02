import { existsSync } from "node:fs";
import type { NextConfig } from "next";

function trialDownload(platform: "windows" | "linux", configured?: string) {
  if (process.env.NEXT_PUBLIC_SITE !== "elyria") return "";
  if (configured?.startsWith("https://")) return configured;
  const archive = `/godot-trial/elyria-${platform}-x86_64.zip`;
  const release = "https://github.com/gertha-puzik/coop-field/releases/download/godot-trial-v0.2.0";
  return existsSync(`public${archive}`) ? archive : `${release}/elyria-${platform}-x86_64.zip`;
}

const nextConfig: NextConfig = {
  env: {
    NEXT_PUBLIC_GODOT_TRIAL_WINDOWS_URL: trialDownload("windows", process.env.NEXT_PUBLIC_GODOT_TRIAL_WINDOWS_URL),
    NEXT_PUBLIC_GODOT_TRIAL_LINUX_URL: trialDownload("linux", process.env.NEXT_PUBLIC_GODOT_TRIAL_LINUX_URL),
  },
  output: "export",
  // Static export writes routes as <route>/index.html (not <route>.html),
  // so plain nginx dir-index serves /elision/ /combat/ /hunger/ without a 403.
  trailingSlash: true,
  images: { unoptimized: true },
  // Строгий режим сборки с W1: ошибки типов валят build, а не молчат.
  reactStrictMode: true,
  // Карта репо в AGENTS.md ведётся вручную. Без этого флага `next dev`
  // дописывает туда блок nextjs-agent-rules и пачкает рабочее дерево.
  agentRules: false,
};

export default nextConfig;
