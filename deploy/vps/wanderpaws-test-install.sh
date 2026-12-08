#!/usr/bin/env bash
# Fresh, stopped TEST install. Run from an existing owner/root console after approval.
set -euo pipefail
umask 077
if [[ $# != 2 || $1 != /* || ! $2 =~ ^[0-9a-f]{64}$ ]]; then
  echo 'Usage: wanderpaws-test-install.sh /absolute/bundle.tar.gz approved-sha256' >&2
  exit 2
fi
if (( EUID != 0 )); then echo 'This installer requires an authorized root operator' >&2; exit 1; fi

name=wanderpaws-test
app=/opt/$name
state=/var/lib/$name
unit=/etc/systemd/system/$name.service
exec 9>/run/lock/$name-install.lock
flock -n 9 || { echo 'Another TEST installation is in progress' >&2; exit 1; }

for path in "$app" "$state" "$unit" "/etc/systemd/system/$name.service.d"; do
  if [[ -e $path || -L $path ]]; then echo "Refusing to replace $path" >&2; exit 1; fi
done
if getent passwd "$name" >/dev/null || getent group "$name" >/dev/null; then
  echo 'TEST account or group already exists; fresh installation required' >&2
  exit 1
fi
[[ $(systemctl show -p LoadState --value "$name.service") == not-found ]]
[[ $(stat -fc %T /sys/fs/cgroup) == cgroup2fs ]]
listeners=$(ss -H -ltn 'sport = :8788')
[[ -z $listeners ]] || { echo 'TCP/8788 already has a listener' >&2; exit 1; }
curl -fsS --max-time 5 http://127.0.0.1:8787/health >/dev/null

available=$(df -B1 --output=avail /opt | tail -n 1)
archive_size=$(stat --format=%s -- "$1")
if (( available < archive_size + 3 * 1024 * 1024 * 1024 )); then
  echo 'Insufficient disk space to stage the TEST archive with the LIVE reserve' >&2
  exit 1
fi

stage=$(mktemp -d /opt/.wanderpaws-test-install.XXXXXXXX)
account_created=0
app_created=0
state_created=0
unit_created=0
finished=0
cleanup() {
  if (( ! finished )); then
    if (( unit_created )); then rm -f -- "$unit"; systemctl daemon-reload || true; fi
    if (( app_created )); then rm -rf -- "$app"; fi
    if (( state_created )); then rmdir -- "$state" || true; fi
    if (( account_created )); then userdel "$name" || true; fi
    if (( account_created )) && getent group "$name" >/dev/null; then groupdel "$name" || true; fi
  fi
  rm -rf -- "$stage"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
install -m 0600 -- "$1" "$stage/bundle.tar.gz"
printf '%s  %s\n' "$2" "$stage/bundle.tar.gz" | sha256sum --check --status ||
  { echo 'Bundle SHA-256 does not match the approved value' >&2; exit 1; }

mkdir "$stage/app"
python3 - "$stage" <<'PY'
import pathlib
import shutil
import sys
import tarfile

stage = pathlib.Path(sys.argv[1])
directories = {".node", ".node/bin", "deploy", "deploy/vps"}
trees = {"server", "public", "node_modules"}
required = {
    ".node/bin/node", "server.js", "package.json", "package-lock.json",
    "server/net.js", "node_modules/ws/package.json",
    "deploy/vps/wanderpaws-test.service", "deploy/vps/wanderpaws-test-start.mjs",
}
seen = set()
with tarfile.open(stage / "bundle.tar.gz", "r:gz") as archive:
    members = archive.getmembers()
    for member in members:
        name = pathlib.PurePosixPath(member.name)
        if name.is_absolute() or ".." in name.parts or not (member.isdir() or member.isreg()):
            raise SystemExit(f"Unsafe bundle entry: {member.name}")
        if not name.parts and member.isdir():
            continue
        if not (str(name) in required or (member.isdir() and str(name) in directories) or name.parts[0] in trees):
            raise SystemExit(f"Unexpected bundle entry: {member.name}")
        if str(name) in seen:
            raise SystemExit(f"Duplicate bundle entry: {member.name}")
        seen.add(str(name))
        if str(name) in required and not member.isreg():
            raise SystemExit(f"Expected a file: {member.name}")
    if not required <= seen:
        raise SystemExit(f"Incomplete bundle: missing {sorted(required - seen)}")
    size = sum((member.size + 4095) // 4096 * 4096 + 4096 for member in members)
    if shutil.disk_usage(stage).free < size + 3 * 1024**3:
        raise SystemExit("Insufficient disk space to unpack TEST with the LIVE reserve")
    for member in members:
        if pathlib.PurePosixPath(member.name).parts:
            archive.extract(member, stage / "app", filter="data", set_attrs=False)
PY
# No execution of package-supplied code as root. Only the owner-approved
# checksum authorizes the bundle, including the unit parsed by systemd.
find "$stage/app" -type d -exec chmod 0755 {} +
find "$stage/app" -type f -exec chmod 0644 {} +
chmod 0755 "$stage/app/.node/bin/node"
mv -T -- "$stage/app" "$app"
app_created=1

useradd --system --user-group --no-create-home --home-dir "$state" --shell /usr/sbin/nologin "$name"
account_created=1
mkdir -m 0700 -- "$state"
state_created=1
chown "$name:$name" "$state"
runuser -u "$name" -- env -i PATH=/usr/bin:/bin "$app/.node/bin/node" --check "$app/deploy/vps/wanderpaws-test-start.mjs"
runuser -u "$name" -- env -i PATH=/usr/bin:/bin "$app/.node/bin/node" --check "$app/server.js"
runuser -u "$name" -- env -i PATH=/usr/bin:/bin COOP_INSTANCE_CLASS=test \
  AUTH_CSRF_STRICT=1 WANDERPAWS_TEST_PROTOCOL=1 HOST=127.0.0.1 PORT=8788 \
  DATA_DIR="$state" STATE_DIRECTORY="$state" "$app/.node/bin/node" --input-type=module \
  -e 'const guard = await import(process.argv[1]); guard.validateTestEnvironment(process.env);' \
  "$app/deploy/vps/wanderpaws-test-start.mjs"
systemd-analyze verify "$app/deploy/vps/$name.service"
install -m 0644 -- "$app/deploy/vps/$name.service" "$unit"
unit_created=1
systemctl daemon-reload

[[ $(systemctl show -p LoadState --value "$name.service") == loaded ]]
[[ $(systemctl show -p ActiveState --value "$name.service") == inactive ]]
[[ $(systemctl show -p UnitFileState --value "$name.service") == static ]]
listeners=$(ss -H -ltn 'sport = :8788')
[[ -z $listeners ]]
curl -fsS --max-time 5 http://127.0.0.1:8787/health >/dev/null
finished=1
echo 'TEST installed, inactive, with no boot activation. LIVE health check passed.'
