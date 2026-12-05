extends Node

signal changed(login: String, message: String)

const SERVER := "https://phainonsmilk.ru"
const SESSION_DIRECTORY := "Wanderpaws"
const SESSION_FILE := "account-session.cfg"

var http := HTTPRequest.new()
var operation := ""
var server := SERVER
var login_name := ""
var restoring_cookie := ""

func _ready() -> void:
	add_child(http)
	http.timeout = 18
	http.max_redirects = 0
	http.use_threads = true
	http.body_size_limit = 65536
	http.request_completed.connect(_response)

static func session_path() -> String:
	return OS.get_data_dir().path_join(SESSION_DIRECTORY).path_join(SESSION_FILE)

static func valid_cookie(cookie: String) -> bool:
	return RegEx.create_from_string("^coop_session=[a-f0-9]{32,128}$").search(cookie) != null

func restore() -> void:
	var config := ConfigFile.new()
	if config.load(session_path()) != OK:
		return
	var cookie := str(config.get_value("session", "cookie", ""))
	if valid_cookie(cookie):
		login_name = str(config.get_value("session", "login", ""))
		restoring_cookie = cookie
		_request("restore", "/auth/me", cookie)

func login(name_text: String, password: String) -> void:
	if not name_text.strip_edges().is_empty() and not password.is_empty():
		_request("login", "/auth/login", "", JSON.stringify({"login": name_text.strip_edges(), "pass": password}))

func logout() -> void:
	if not operation.is_empty():
		return
	var config := ConfigFile.new()
	var cookie := ""
	if config.load(session_path()) == OK:
		cookie = str(config.get_value("session", "cookie", ""))
	DirAccess.remove_absolute(session_path())
	login_name = ""
	if valid_cookie(cookie):
		_request("logout", "/auth/logout", cookie, "{}")
	else:
		changed.emit("", "Вы вышли на этом устройстве.")

func _request(action: String, path: String, cookie: String, body := "") -> void:
	if not operation.is_empty():
		return
	operation = action
	var headers := PackedStringArray(["Origin: " + server, "Content-Type: application/json"])
	if not cookie.is_empty():
		headers.append("Cookie: " + cookie)
	var error := http.request(server + path, headers, HTTPClient.METHOD_POST if not body.is_empty() else HTTPClient.METHOD_GET, body)
	if error != OK:
		operation = ""
		changed.emit(login_name, "Не удалось начать запрос.")
	else:
		changed.emit(login_name, "Проверяем вход…")

func _response(result: int, code: int, headers: PackedStringArray, body: PackedByteArray) -> void:
	var action := operation
	var saved_cookie := restoring_cookie
	restoring_cookie = ""
	operation = ""
	if result != HTTPRequest.RESULT_SUCCESS:
		changed.emit(login_name, "Нет связи с сервером (код %d)." % result)
		return
	if action == "logout":
		changed.emit("", "Вы вышли на этом устройстве.")
		return
	if code != 200:
		changed.emit(login_name, "Проверьте логин и пароль." if code == 401 else "Сервер вернул HTTP %d." % code)
		return
	var data: Variant = JSON.parse_string(body.get_string_from_utf8())
	if not data is Dictionary or str(data.get("role", "guest")) == "guest":
		if action == "restore":
			DirAccess.remove_absolute(session_path())
			login_name = ""
		changed.emit(login_name, "Войдите заново.")
		return
	var name_text := str(data.get("login", login_name))
	if action == "login":
		var cookie := ""
		for header in headers:
			if header.to_lower().begins_with("set-cookie:"):
				var value := header.substr(11).strip_edges().get_slice(";", 0)
				if valid_cookie(value):
					cookie = value
					break
		if cookie.is_empty() or not _save(cookie, name_text, data):
			changed.emit(login_name, "Не удалось сохранить игровую сессию.")
			return
	if action == "restore" and valid_cookie(saved_cookie):
		_save(saved_cookie, name_text, data)
	login_name = name_text
	changed.emit(login_name, "Вход сохранён на этом устройстве.")

func _save(cookie: String, name_text: String, account: Dictionary) -> bool:
	var path := session_path()
	if DirAccess.make_dir_recursive_absolute(path.get_base_dir()) != OK:
		return false
	var config := ConfigFile.new()
	config.set_value("session", "cookie", cookie)
	config.set_value("session", "login", name_text)
	var profile: Variant = account.get("profile")
	if profile is Dictionary:
		config.set_value("session", "display_name", str(profile.get("displayName", name_text)))
	var character: Variant = account.get("character")
	if character is Dictionary:
		config.set_value("session", "character_name", str(character.get("name", "")))
	var staged := path + ".%d.tmp" % OS.get_process_id()
	if config.save(staged) != OK:
		return false
	if OS.get_name() != "Windows":
		FileAccess.set_unix_permissions(staged, FileAccess.UNIX_READ_OWNER | FileAccess.UNIX_WRITE_OWNER)
	var result := DirAccess.rename_absolute(staged, path)
	if result != OK:
		DirAccess.remove_absolute(staged)
	return result == OK
