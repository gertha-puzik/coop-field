#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
scratch_dir="$(mktemp -d)"
trap 'rm -rf "$scratch_dir"' EXIT
download_dir="$PWD/public/godot-trial"
godot_bin="${GODOT_BIN:-godot}"

mkdir -p -m 0755 "$download_dir"
"$godot_bin" --headless --path godot --editor --import
"$godot_bin" --headless --path godot --export-release 'Windows x86_64' "$scratch_dir/Elyria.exe"
"$godot_bin" --headless --path godot --export-release 'Linux x86_64' "$scratch_dir/Elyria.x86_64"

cat > "$scratch_dir/licenses.gd" <<'GDSCRIPT'
extends SceneTree

func _initialize() -> void:
	var notice := FileAccess.open(OS.get_cmdline_user_args()[0], FileAccess.WRITE)
	if notice == null:
		quit(1)
		return
	notice.store_line(Engine.get_license_text())
	notice.store_line(JSON.stringify(Engine.get_copyright_info(), "  "))
	for license_name in Engine.get_license_info():
		notice.store_line("\n" + license_name)
		notice.store_line(Engine.get_license_info()[license_name])
	notice.close()
	quit()
GDSCRIPT
notice="$scratch_dir/GODOT-LICENSES.txt"
"$godot_bin" --headless --path godot --script "$scratch_dir/licenses.gd" -- "$notice"

zip -jq "$scratch_dir/elyria-windows-x86_64.zip" "$scratch_dir/Elyria.exe" "$notice"
zip -jq "$scratch_dir/elyria-linux-x86_64.zip" "$scratch_dir/Elyria.x86_64" "$notice"
chmod 0644 "$scratch_dir"/elyria-*-x86_64.zip
mv "$scratch_dir"/elyria-*-x86_64.zip "$download_dir/"
