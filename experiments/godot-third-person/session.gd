extends Node

signal received(event: String, payload: Variant)
signal status_changed(message: String)

const VALLEY_ROOM := "test"
const SANCTUARY_ROOM := "test-loc-9000"
const SERVER := "https://phainonsmilk.ru"
const ACCOUNT_PATH := "Wanderpaws/account-session.cfg"
var server_origin := SERVER
var room_code := VALLEY_ROOM
var _socket: WebSocketPeer
var _origin := ""
var _cookie := ""
var _retry_at := 0
var _delay := 1000
var _socket_deadline := 0
var _received_field := false
var _joined := false

func connect_saved() -> bool:
	var config := ConfigFile.new()
	if config.load(OS.get_data_dir().path_join(ACCOUNT_PATH)) != OK:
		return false
	var cookie := str(config.get_value("session", "cookie", ""))
	if RegEx.create_from_string("^coop_session=[a-f0-9]{32,128}$").search(cookie) == null:
		return false
	disconnect_room()
	_cookie = cookie
	_origin = server_origin
	_delay = 1000
	_open()
	return true

func disconnect_room() -> void:
	if _socket:
		_socket.close()
	_socket = null
	_cookie = ""
	_retry_at = 0
	_joined = false

func _open() -> void:
	_joined = false
	_received_field = false
	_socket_deadline = Time.get_ticks_msec() + 20000
	_socket = WebSocketPeer.new()
	_socket.handshake_headers = PackedStringArray(["Cookie: " + _cookie, "Origin: " + _origin, "X-Wanderpaws-Client: godot"])
	_socket.inbound_buffer_size = 32 * 1024 * 1024
	_socket.outbound_buffer_size = 512 * 1024
	var scheme := "wss" if _origin.begins_with("https") else "ws"
	var error := _socket.connect_to_url(scheme + _origin.substr(_origin.find(":")) + "/ws")
	if error != OK:
		_schedule_retry()
	else:
		status_changed.emit("Подключение к комнате…")

func _schedule_retry() -> void:
	_socket = null
	_joined = false
	_retry_at = Time.get_ticks_msec() + _delay
	_delay = mini(_delay * 2, 30000)
	var message := "Связь потеряна. Переподключение…" if _received_field else "Вход выполнен, но комната не ответила по WebSocket. Повторяем…"
	status_changed.emit(message)

func inventory_request(http: HTTPRequest, path: String, method := HTTPClient.METHOD_GET, data := {}) -> Error:
	if _cookie.is_empty() or not path.begins_with("/cfg/inventory"):
		return ERR_UNAUTHORIZED
	var headers := PackedStringArray(["Cookie: " + _cookie, "Origin: " + _origin, "Content-Type: application/json"])
	return http.request(_origin + path, headers, method, JSON.stringify(data) if method == HTTPClient.METHOD_POST else "")

func sanctuary_request(http: HTTPRequest, version: String) -> Error:
	if _cookie.is_empty():
		return ERR_UNAUTHORIZED
	return http.request(_origin + "/cfg/sanctuary-map?version=" + version.uri_encode(),
		PackedStringArray(["Cookie: " + _cookie, "Origin: " + _origin]))

func send_event(event: String, payload: Dictionary) -> Error:
	if _socket and _socket.get_ready_state() == WebSocketPeer.STATE_OPEN:
		return _socket.send_text(JSON.stringify([event, payload]))
	return ERR_UNAVAILABLE

func _process(_delta: float) -> void:
	if not _socket:
		if _retry_at > 0 and Time.get_ticks_msec() >= _retry_at:
			_retry_at = 0
			_open()
		return
	_socket.poll()
	if not _received_field and Time.get_ticks_msec() >= _socket_deadline:
		_socket.close()
		_schedule_retry()
		return
	match _socket.get_ready_state():
		WebSocketPeer.STATE_CLOSED:
			_schedule_retry()
		WebSocketPeer.STATE_OPEN:
			if not _joined:
				_joined = true
				send_event("join", {"room": room_code})
			while _socket and _socket.get_available_packet_count() > 0:
				var packet := _socket.get_packet()
				if not _socket.was_string_packet():
					continue
				var frame: Variant = JSON.parse_string(packet.get_string_from_utf8())
				if not frame is Array or frame.size() != 2 or not frame[0] is String:
					continue
				if frame[0] == "field" and frame[1] is Dictionary:
					_received_field = true
					_delay = 1000
				if frame[0] == "noplace" and frame[1] is Dictionary and frame[1].get("reason") == "auth_required":
					_cookie = ""
					_socket.close()
					_socket = null
					status_changed.emit("Сессия истекла. Войдите снова в лаунчере.")
					return
				received.emit(frame[0], frame[1])
