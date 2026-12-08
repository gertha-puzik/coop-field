#!/usr/bin/env bash
# Build on an operator workstation from the reviewed TEST checkout.
set -euo pipefail
umask 077
if [[ $# != 2 || $1 != /* || $2 != /* ]]; then
  echo 'Usage: wanderpaws-test-package.sh /absolute/verified-linux-node /absolute/new-bundle.tar.gz' >&2
  exit 2
fi
node_binary=$1
archive=$2
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
app=$work/app
mkdir -p "$app/.node/bin" "$app/deploy/vps"
install -m 0755 "$node_binary" "$app/.node/bin/node"
cp -R "$root/server" "$root/public" "$app/"
cp "$root/server.js" "$app/"
cp "$root/deploy/vps/"{package.json,package-lock.json} "$app/"
cp "$root/deploy/vps/"{wanderpaws-test.service,wanderpaws-test-start.mjs} "$app/deploy/vps/"
(cd "$app" && npm ci --cache "$work/npm-cache" --omit=dev --ignore-scripts --no-audit --no-fund)
if [[ -n $(find "$app" -mindepth 1 ! -type f ! -type d -print -quit) ]]; then
  echo 'TEST bundle may contain only regular files and directories' >&2
  exit 1
fi
(
  set -o noclobber
  LC_ALL=C tar --sort=name --mtime=@0 --owner=0 --group=0 --numeric-owner \
    -cf - -C "$app" . | gzip -n > "$archive"
)
sha256sum -- "$archive"
