extends Node

signal catalogue_loaded(rows: Array, online: bool)
signal activity(message: String, fraction: float)
signal installation_finished(error: String)

const Delta = preload("res://delta.gd")
const REPO := "gertha-puzik/coop-field"
const TAG_PREFIX := "wanderpaws-preview-v"
const ZIP_NAME := "Elysia-3D-Windows-x64.zip"
const MAC_ZIP_NAME := "Elysia-3D-macOS-Universal.zip"
const MAC_BUNDLE := "Elysia3D.app"
const MAC_BASE := ".installed.zip"
const EXE_NAME := "Elysia3D.exe"
const CACHE := "user://releases.json"
const ROOT := "user://versions"
const MAX_ARCHIVE := 512 * 1024 * 1024

var _catalogue := HTTPRequest.new()
var _download := HTTPRequest.new()
var _rows: Array = []
var _pending: Dictionary = {}
var _package := ""
var _asset: Dictionary = {}
var _base_path := ""

func _ready() -> void:
	add_child(_catalogue)
	add_child(_download)
	_catalogue.timeout = 20
	_catalogue.body_size_limit = 4 * 1024 * 1024
	_catalogue.request_completed.connect(_on_catalogue)
	_download.timeout = 900
	_download.body_size_limit = MAX_ARCHIVE
	_download.request_completed.connect(_on_package)
	set_process(false)

func refresh() -> void:
	if _catalogue.get_http_client_status() != HTTPClient.STATUS_DISCONNECTED:
		return
	var url := "https://api.github.com/repos/%s/releases?per_page=100" % REPO
	if _catalogue.request(url, ["Accept: application/vnd.github+json", "User-Agent: Wanderpaws-Launcher"]) != OK:
		_use_cached()

func _on_catalogue(result: int, code: int, _headers: PackedStringArray, bytes: PackedByteArray) -> void:
	var parsed: Variant = JSON.parse_string(bytes.get_string_from_utf8()) if result == HTTPRequest.RESULT_SUCCESS and code == 200 else null
	if not parsed is Array:
		_use_cached()
		return
	_rows = read_releases(parsed)
	var staging := "%s.tmp-%d-%d" % [CACHE, OS.get_process_id(), Time.get_ticks_usec()]
	var file := FileAccess.open(staging, FileAccess.WRITE)
	if file:
		file.store_string(bytes.get_string_from_utf8())
		file.close()
		if DirAccess.rename_absolute(staging, CACHE) != OK:
			DirAccess.remove_absolute(staging)
	catalogue_loaded.emit(_rows, true)

func _use_cached() -> void:
	if FileAccess.file_exists(CACHE):
		var cached: Variant = JSON.parse_string(FileAccess.get_file_as_string(CACHE))
		if cached is Array:
			_rows = read_releases(cached)
	catalogue_loaded.emit(_rows, false)

static func package_name(platform := OS.get_name()) -> String:
	return MAC_ZIP_NAME if platform == "macOS" else ZIP_NAME

static func read_releases(payload: Array, platform := OS.get_name()) -> Array:
	var rows: Array = []
	var tags := RegEx.create_from_string("^wanderpaws-preview-v[0-9]{1,4}\\.[0-9]{1,4}\\.[0-9]{1,4}$")
	var prefix := "Elysia-3D-macOS-Delta-from-v" if platform == "macOS" else "Elysia-3D-Delta-from-v"
	var patch_names := RegEx.create_from_string("^" + prefix + "([0-9]{1,4}\\.[0-9]{1,4}\\.[0-9]{1,4})\\.zip$")
	var hashes := RegEx.create_from_string("^sha256:[0-9a-f]{64}$")
	for release in payload:
		if not release is Dictionary or release.get("draft", true):
			continue
		var tag := str(release.get("tag_name", ""))
		if not tags.search(tag) or not release.get("assets") is Array:
			continue
		for asset in release.assets:
			if not asset is Dictionary or asset.get("name") != package_name(platform):
				continue
			var digest := str(asset.get("digest", ""))
			var size := int(asset.get("size", 0))
			if not hashes.search(digest) or size <= 0 or size > MAX_ARCHIVE:
				continue
			var patches: Array = []
			for candidate in release.assets:
				if not candidate is Dictionary:
					continue
				var name := str(candidate.get("name", ""))
				var match_name := patch_names.search(name)
				var patch_digest := str(candidate.get("digest", ""))
				var patch_size := int(candidate.get("size", 0))
				if match_name and hashes.search(patch_digest) and patch_size > 0 and patch_size < size:
					patches.append({"name": name, "version": match_name.get_string(1),
						"digest": patch_digest.trim_prefix("sha256:"), "size": patch_size})
			rows.append({"tag": tag, "patches": patches, "version": tag.trim_prefix(TAG_PREFIX),
				"digest": digest.trim_prefix("sha256:"), "size": size,
				"title": str(release.get("name", "")).strip_edges(),
				"notes": str(release.get("body", "")).strip_edges(),
				"date": str(release.get("published_at", "")).left(10)})
			break
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.version.naturalnocasecmp_to(b.version) > 0)
	return rows

func install_folder(row: Dictionary) -> String:
	return "%s/%s-%s" % [ROOT, row.tag, row.digest]

func is_installed(row: Dictionary) -> bool:
	var folder := install_folder(row)
	if OS.get_name() == "macOS":
		return _mac_bundle_present(folder)
	return FileAccess.file_exists(folder.path_join(EXE_NAME))

func play(row: Dictionary) -> bool:
	var path := ProjectSettings.globalize_path(install_folder(row))
	if OS.get_name() == "macOS":
		return OS.execute("/usr/bin/open", PackedStringArray([path.path_join(MAC_BUNDLE)])) == 0
	return OS.create_process(path.path_join(EXE_NAME), PackedStringArray()) > 0

func install(row: Dictionary) -> void:
	if not _pending.is_empty():
		return
	var error := DirAccess.make_dir_recursive_absolute(ROOT)
	if error != OK:
		installation_finished.emit("Не удалось создать папку установки.")
		return
	_pending = row.duplicate()
	_base_path = ""
	for patch in row.get("patches", []):
		for installed in _rows:
			if installed.version != patch.version or not is_installed(installed):
				continue
			var filename := MAC_BASE if OS.get_name() == "macOS" else EXE_NAME
			var path := install_folder(installed).path_join(filename)
			if not FileAccess.file_exists(path):
				continue
			_base_path = path
			_download_asset(patch)
			return
	_download_full()

func _download_full() -> void:
	_base_path = ""
	_download_asset({"name": package_name(), "size": _pending.size, "digest": _pending.digest})

func _download_asset(asset: Dictionary) -> void:
	_asset = asset
	_package = "%s/.download-%d-%d.zip" % [ROOT, OS.get_process_id(), Time.get_ticks_usec()]
	_download.download_file = _package
	var url := "https://github.com/%s/releases/download/%s/%s" % [REPO, _pending.tag, asset.name]
	if _download.request(url) != OK:
		_package_done.call_deferred("Не удалось начать скачивание.")
		return
	activity.emit("Скачиваем изменения…" if not _base_path.is_empty() else "Скачиваем игру…", 0.0)
	set_process(true)

func _process(_delta: float) -> void:
	var bytes := _download.get_downloaded_bytes()
	activity.emit("%.1f / %.1f МБ" % [bytes / 1048576.0, _asset.size / 1048576.0],
		clampf(float(bytes) / float(_asset.size), 0.0, 1.0))

func _on_package(result: int, code: int, _headers: PackedStringArray, _bytes: PackedByteArray) -> void:
	set_process(false)
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		_package_done.call_deferred("Загрузка прервалась. Можно попробовать снова.")
		return
	activity.emit("Проверяем архив и устанавливаем…", 1.0)
	WorkerThreadPool.add_task(_install_package.bind(_package, _asset.digest, install_folder(_pending), _base_path, _pending.digest))

func _install_package(package: String, digest: String, destination: String, base: String, full_digest: String) -> void:
	var error: String
	if base.is_empty():
		error = unpack_mac_verified(package, digest, destination) if OS.get_name() == "macOS" else unpack_verified(package, digest, destination)
	elif FileAccess.get_sha256(package) == digest:
		var binary := Delta.reconstruct(package, base, MAX_ARCHIVE)
		if OS.get_name() == "macOS":
			error = _install_mac_delta(package + ".full", binary, full_digest, destination)
		else:
			error = _publish_binary(binary, destination)
	else:
		error = "Контрольная сумма обновления не совпала."
	_package_done.call_deferred(error)

func _package_done(error: String) -> void:
	if not error.is_empty() and not _base_path.is_empty():
		DirAccess.remove_absolute(_package)
		_download_full()
		return
	_finish(error)

static func unpack_verified(package: String, digest: String, destination: String) -> String:
	if FileAccess.get_sha256(package) != digest:
		return "Контрольная сумма архива не совпала."
	var archive := ZIPReader.new()
	if archive.open(package) != OK:
		return "Не удалось открыть архив игры."
	if not archive.file_exists(EXE_NAME) or archive.get_files().count(EXE_NAME) != 1:
		archive.close()
		return "В архиве должна быть одна копия Elysia3D.exe в корне."
	# The preview is one embedded-PCK executable. Never extract arbitrary paths.
	var binary := archive.read_file(EXE_NAME)
	archive.close()
	return _publish_binary(binary, destination)

static func _install_mac_delta(staged: String, binary: PackedByteArray, digest: String, destination: String) -> String:
	if binary.is_empty():
		return "Не удалось собрать обновление macOS."
	var file := FileAccess.open(staged, FileAccess.WRITE)
	if not file:
		return "Не удалось записать обновление macOS."
	var written := file.store_buffer(binary)
	file.close()
	var error := unpack_mac_verified(staged, digest, destination) if written else "Не удалось записать архив macOS."
	DirAccess.remove_absolute(staged)
	return error

static func _mac_bundle_present(directory: String) -> bool:
	var contents := directory.path_join(MAC_BUNDLE).path_join("Contents")
	return FileAccess.file_exists(contents.path_join("Info.plist")) and not DirAccess.get_files_at(contents.path_join("MacOS")).is_empty()

static func unpack_mac_verified(package: String, digest: String, destination: String) -> String:
	if FileAccess.get_sha256(package) != digest:
		return "Контрольная сумма архива не совпала."
	var archive := ZIPReader.new()
	if archive.open(package) != OK:
		return "Не удалось открыть архив игры."
	var files := archive.get_files()
	archive.close()
	if files.count(MAC_BUNDLE + "/Contents/Info.plist") != 1:
		return "В архиве нет приложения Elysia3D для macOS."
	for path in files:
		if (path != MAC_BUNDLE + "/" and not path.begins_with(MAC_BUNDLE + "/Contents/")) or ".." in path.split("/") or path.contains("\\"):
			return "Архив приложения содержит недопустимый путь."
	if _mac_bundle_present(destination):
		return ""
	var staged := destination + ".tmp-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	if DirAccess.make_dir_recursive_absolute(staged) != OK:
		return "Не удалось подготовить папку установки."
	var absolute := ProjectSettings.globalize_path(staged)
	var extract := OS.execute("/usr/bin/ditto", PackedStringArray(["-x", "-k", ProjectSettings.globalize_path(package), absolute]))
	var bundle := absolute.path_join(MAC_BUNDLE)
	var signature_ok := extract == 0 and _mac_bundle_present(staged) and OS.execute("/usr/bin/codesign", PackedStringArray(["--verify", "--deep", "--strict", bundle])) == 0
	if signature_ok:
		var cached := DirAccess.copy_absolute(package, staged.path_join(MAC_BASE)) == OK
		if cached and DirAccess.rename_absolute(staged, destination) == OK:
			return ""
	_remove_staging(staged)
	if _mac_bundle_present(destination):
		return ""
	return "Не удалось распаковать или проверить подпись приложения macOS."

static func _remove_staging(path: String) -> void:
	var directory := DirAccess.open(path)
	if directory:
		for file in directory.get_files():
			directory.remove(file)
		for child in directory.get_directories():
			if directory.is_link(child):
				directory.remove(child)
			else:
				_remove_staging(path.path_join(child))
	DirAccess.remove_absolute(path)

static func _publish_binary(binary: PackedByteArray, destination: String) -> String:
	if binary.size() < 2 or binary[0] != 77 or binary[1] != 90:
		return "В архиве нет корректного файла Windows."
	if FileAccess.file_exists(destination.path_join(EXE_NAME)):
		return ""
	var staged := destination + ".tmp-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	if DirAccess.make_dir_recursive_absolute(staged) != OK:
		return "Не удалось подготовить папку установки."
	var temporary_exe := staged.path_join(EXE_NAME)
	var file := FileAccess.open(temporary_exe, FileAccess.WRITE)
	var wrote := false
	if file:
		wrote = file.store_buffer(binary)
		file.close()
	if wrote and DirAccess.rename_absolute(staged, destination) == OK:
		return ""
	DirAccess.remove_absolute(temporary_exe)
	DirAccess.remove_absolute(staged)
	if FileAccess.file_exists(destination.path_join(EXE_NAME)):
		return ""
	return "Не удалось сохранить игру. Проверьте свободное место."

func _finish(error: String) -> void:
	if FileAccess.file_exists(_package):
		DirAccess.remove_absolute(_package)
	_pending.clear()
	installation_finished.emit(error)
