extends Node

signal catalogue_loaded(rows: Array, online: bool)
signal activity(message: String, fraction: float)
signal installation_finished(error: String)

const REPO := "gertha-puzik/coop-field"
const TAG_PREFIX := "wanderpaws-preview-v"
const ZIP_NAME := "Elysia-3D-Windows-x64.zip"
const EXE_NAME := "Elysia3D.exe"
const CACHE := "user://releases.json"
const ROOT := "user://versions"
const MAX_ARCHIVE := 512 * 1024 * 1024

var _catalogue := HTTPRequest.new()
var _download := HTTPRequest.new()
var _rows: Array = []
var _pending: Dictionary = {}
var _package := ""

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

static func read_releases(payload: Array) -> Array:
	var rows: Array = []
	var tags := RegEx.create_from_string("^wanderpaws-preview-v[0-9]{1,4}\\.[0-9]{1,4}\\.[0-9]{1,4}$")
	var hashes := RegEx.create_from_string("^sha256:[0-9a-f]{64}$")
	for release in payload:
		if not release is Dictionary or release.get("draft", true):
			continue
		var tag := str(release.get("tag_name", ""))
		if not tags.search(tag) or not release.get("assets") is Array:
			continue
		for asset in release.assets:
			if not asset is Dictionary or asset.get("name") != ZIP_NAME:
				continue
			var digest := str(asset.get("digest", ""))
			var size := int(asset.get("size", 0))
			if not hashes.search(digest) or size <= 0 or size > MAX_ARCHIVE:
				continue
			rows.append({"tag": tag, "version": tag.trim_prefix(TAG_PREFIX),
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
	return FileAccess.file_exists(install_folder(row).path_join(EXE_NAME))

func install(row: Dictionary) -> void:
	if not _pending.is_empty():
		return
	var error := DirAccess.make_dir_recursive_absolute(ROOT)
	if error != OK:
		installation_finished.emit("Не удалось создать папку установки.")
		return
	_pending = row.duplicate()
	_package = "%s/.download-%d-%d.zip" % [ROOT, OS.get_process_id(), Time.get_ticks_usec()]
	_download.download_file = _package
	var url := "https://github.com/%s/releases/download/%s/%s" % [REPO, row.tag, ZIP_NAME]
	if _download.request(url) != OK:
		_finish("Не удалось начать скачивание.")
		return
	activity.emit("Скачиваем игру…", 0.0)
	set_process(true)

func _process(_delta: float) -> void:
	var bytes := _download.get_downloaded_bytes()
	activity.emit("%.1f / %.1f МБ" % [bytes / 1048576.0, _pending.size / 1048576.0],
		clampf(float(bytes) / float(_pending.size), 0.0, 1.0))

func _on_package(result: int, code: int, _headers: PackedStringArray, _bytes: PackedByteArray) -> void:
	set_process(false)
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		_finish("Загрузка прервалась. Можно попробовать снова.")
		return
	activity.emit("Проверяем архив и устанавливаем…", 1.0)
	WorkerThreadPool.add_task(_install_package.bind(_package, _pending.digest, install_folder(_pending)))

func _install_package(package: String, digest: String, destination: String) -> void:
	var error := unpack_verified(package, digest, destination)
	_finish.call_deferred(error)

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
