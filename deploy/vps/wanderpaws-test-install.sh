#!/usr/bin/env bash
# Fresh, stopped TEST install. Run from an existing owner/root console after approval.
set -euo pipefail
umask 077
if [[ $# != 2 || $1 != /* || ! $2 =~ ^[0-9a-f]{64}$ ]]; then
  echo 'Usage: wanderpaws-test-install.sh /absolute/bundle.tar.gz approved-sha256' >&2
  exit 2
fi
if (( EUID != 0 )); then echo 'This installer requires an authorized root operator' >&2; exit 1; fi

incoming=/root/wanderpaws-stage
if [[ $1 != "$incoming/wanderpaws-test.tar.gz" || $(realpath -e -- "$1") != "$1" ||
      ! -f $1 || $(stat -c '%u:%a:%h' -- "$1") != 0:600:1 ||
      $(stat -c '%u:%a' -- "$incoming") != 0:700 ]]; then
  echo 'Use the root-owned staging directory (0700) and its regular archive (0600)' >&2
  exit 1
fi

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

# Check the actual running LIVE process without printing its environment.
live_pid=$(systemctl show coop-field.service -p MainPID --value)
[[ $live_pid =~ ^[1-9][0-9]*$ ]]
live_app=/opt/coop-field
[[ $(realpath -e -- "$live_app") == "$live_app" && $(readlink -e "/proc/$live_pid/cwd") == "$live_app" ]]
live_data=$live_app/data
while IFS= read -r -d '' entry; do
  case $entry in
    DATA_DIR=*) live_data=${entry#DATA_DIR=} ;;
    CREDENTIALS_DIRECTORY=*)
      [[ ${entry#CREDENTIALS_DIRECTORY=} == /run/credentials/coop-field.service ]] ||
        { echo 'Unreviewed LIVE credentials directory' >&2; exit 1; }
      ;;
  esac
done < "/proc/$live_pid/environ"
unset entry
case $live_data in
  "$live_app"/*) ;;
  *) echo 'LIVE DATA_DIR is outside the protected application tree' >&2; exit 1 ;;
esac
[[ -d $live_data && $(realpath -e -- "$live_data") == "$live_data" ]]
[[ -z $(systemctl show coop-field.service -p EnvironmentFiles --value) ]] ||
  { echo 'LIVE has EnvironmentFiles; review their paths before installing TEST' >&2; exit 1; }
aliases=$(find "$live_data" \( -type l -o -type f -links +1 \) -print -quit)
[[ -z $aliases ]] || { echo 'LIVE data has an unreviewed link; stop for path review' >&2; exit 1; }

available=$(df -B1 --output=avail /opt | tail -n 1)
archive_size=$(stat --format=%s -- "$1")
if (( available < archive_size + 3 * 1024 * 1024 * 1024 )); then
  echo 'Insufficient disk space to stage the TEST archive with the LIVE reserve' >&2
  exit 1
fi

stage=$(mktemp -d /opt/.wanderpaws-test-install.XXXXXXXX)
account_created=0
app_id=
state_id=
unit_id=
unit_stage=
account_id=
group_id=
finished=0
file_id() { stat -c '%d:%i' -- "$1" 2>/dev/null; }
cleanup() {
  if (( ! finished )); then
    if [[ -n $unit_id && $(file_id "$unit") == "$unit_id" ]]; then
      rm -f -- "$unit"; systemctl daemon-reload || true
    fi
    if [[ -n $app_id && $(file_id "$app") == "$app_id" ]]; then rm -rf -- "$app"; fi
    if [[ -n $state_id && $(file_id "$state") == "$state_id" ]]; then rmdir -- "$state" || true; fi
    if [[ -n $account_id && $(getent passwd "$name") == "$account_id" ]]; then userdel "$name" || true; fi
    if [[ -n $group_id && $(getent group "$name") == "$group_id" ]]; then groupdel "$name" || true; fi
  fi
  if [[ -n $unit_stage ]]; then rm -f -- "$unit_stage"; fi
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
staged_app_id=$(file_id "$stage/app")
mv -nT -- "$stage/app" "$app"
[[ ! -e $stage/app && $(file_id "$app") == "$staged_app_id" ]]
app_id=$staged_app_id

useradd --system --user-group --no-create-home --home-dir "$state" --shell /usr/sbin/nologin "$name"
account_id=$(getent passwd "$name")
group_id=$(getent group "$name")
mkdir -m 0700 -- "$state"
state_id=$(file_id "$state")
chown "$name:$name" "$state"
runuser -u "$name" -- env -i PATH=/usr/bin:/bin "$app/.node/bin/node" --check "$app/deploy/vps/wanderpaws-test-start.mjs"
runuser -u "$name" -- env -i PATH=/usr/bin:/bin "$app/.node/bin/node" --check "$app/server.js"
runuser -u "$name" -- env -i PATH=/usr/bin:/bin COOP_INSTANCE_CLASS=test \
  AUTH_CSRF_STRICT=1 WANDERPAWS_TEST_PROTOCOL=1 HOST=127.0.0.1 PORT=8788 \
  DATA_DIR="$state" STATE_DIRECTORY="$state" "$app/.node/bin/node" --input-type=module \
  -e 'const guard = await import(process.argv[1]); guard.validateTestEnvironment(process.env);' \
  "$app/deploy/vps/wanderpaws-test-start.mjs"
systemd-analyze verify "$app/deploy/vps/$name.service"
unit_stage=$(mktemp "/etc/systemd/system/.$name.XXXXXXXX")
install -m 0644 -- "$app/deploy/vps/$name.service" "$unit_stage"
staged_unit_id=$(file_id "$unit_stage")
ln -T -- "$unit_stage" "$unit"
[[ $(file_id "$unit") == "$staged_unit_id" ]]
unit_id=$staged_unit_id
systemctl daemon-reload

[[ $(systemctl show -p LoadState --value "$name.service") == loaded ]]
[[ $(systemctl show -p ActiveState --value "$name.service") == inactive ]]
[[ $(systemctl show -p UnitFileState --value "$name.service") == static ]]
listeners=$(ss -H -ltn 'sport = :8788')
[[ -z $listeners ]]
curl -fsS --max-time 5 http://127.0.0.1:8787/health >/dev/null
finished=1
echo 'TEST installed, inactive, with no boot activation. LIVE health check passed.'
