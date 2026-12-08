#!/usr/bin/env bash
# Read-only. Run on the VPS. An operator with existing read access can
# optionally rerun as root to include firewall and reverse-proxy details.
set -u
live_app=/opt/coop-field
if [[ $# -gt 1 || ( $# -eq 1 && $1 != /* ) ]]; then
  printf 'Usage: bash %s [absolute LIVE data directory]\n' "$0" >&2
  exit 2
fi

section() { printf '\n### %s\n' "$1"; }

section "CPU, load and pressure"
getconf _NPROCESSORS_ONLN
uptime
vmstat 1 5
for resource in cpu memory io; do
  if [[ -r /proc/pressure/$resource ]]; then
    printf '%s: ' "$resource"
    cat "/proc/pressure/$resource"
  fi
done

section "Memory, swap, disk and inodes"
free -h
swapon --show
df -hT / "$live_app" /var/lib
df -i / "$live_app" /var/lib

section "Services and cgroup usage"
systemctl list-units --type=service --state=running --no-pager --plain
systemctl show coop-field nginx --property=ActiveState,MainPID,CPUUsageNSec,MemoryCurrent,MemoryPeak,MemoryMax,TasksCurrent,CPUAccounting,MemoryAccounting,ControlGroup
live_pid=$(systemctl show coop-field --property=MainPID --value)
if [[ $live_pid =~ ^[1-9][0-9]*$ ]]; then
  ps -p "$live_pid" -o pid,pcpu,rss,etime
fi
printf 'cgroup filesystem: '
stat -fc %T /sys/fs/cgroup
if [[ -r /sys/fs/cgroup/cgroup.controllers ]]; then
  printf 'available controllers: '
  cat /sys/fs/cgroup/cgroup.controllers
fi
if command -v systemd-cgtop >/dev/null; then
  systemd-cgtop --batch --iterations=2 --delay=1 --depth=2
fi

section "LIVE data and server sizes"
if [[ $# -eq 1 ]]; then
  printf 'Explicit LIVE data directory\n'
  timeout 20s du -shx -- "$1"
else
  live_data=
  if [[ $live_pid =~ ^[1-9][0-9]*$ && -r /proc/$live_pid/environ ]]; then
    while IFS= read -r -d '' entry; do
      if [[ $entry == DATA_DIR=* ]]; then live_data=${entry#DATA_DIR=}; break; fi
    done < "/proc/$live_pid/environ"
  else
    printf 'Process environment unavailable; size below is for the default path only\n'
  fi
  if [[ -z $live_data ]]; then live_data=$live_app/data; fi
  if [[ $live_data == /* ]]; then
    set -o pipefail
    timeout 20s du -shx -- "$live_data" 2>/dev/null | cut -f1 ||
      printf 'LIVE data size unavailable\n'
  else
    printf 'LIVE data size unavailable: relative DATA_DIR\n'
  fi
fi
timeout 20s du -shx -- "$live_app/server" "$live_app/server.js" "$live_app/node_modules"
section "Listening ports and TEST listener"
ss -lntu
listeners=$(ss -H -ltn 'sport = :8788')
if [[ $? -ne 0 ]]; then
  printf 'Port 8788 could not be checked\n'
elif [[ -z $listeners ]]; then
  printf 'No TCP listener found on port 8788\n'
else
  printf '%s\n' "$listeners"
fi

section "Health endpoints"
for endpoint in http://127.0.0.1:8787/health http://127.0.0.1:8788/health https://phainonsmilk.ru/health; do
  curl -s --max-time 5 -o /dev/null -w "$endpoint HTTP %{http_code}\n" "$endpoint" ||
    printf 'Endpoint unavailable from VPS\n'
done

section "Firewall visibility"
if (( EUID != 0 )); then
  printf 'Firewall rules unavailable without existing elevated read access\n'
elif command -v nft >/dev/null; then
  if nft list tables >/dev/null 2>&1; then
    printf 'nftables accessible (rules intentionally omitted)\n'
  else
    printf 'nftables tables unavailable\n'
  fi
elif command -v iptables >/dev/null; then
  if iptables -S >/dev/null 2>&1; then
    printf 'iptables accessible (rules intentionally omitted)\n'
  else
    printf 'iptables rules unavailable\n'
  fi
else
  printf 'No supported firewall command found\n'
fi
