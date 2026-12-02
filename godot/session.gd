extends Node

signal received(event: String, payload: Variant)
signal status_changed(message: String)

var _http := HTTPRequest.new()
var _socket: WebSocketPeer
var _origin := ""
var _cookie := ""
var _room := "test"
var _retry_at := 0
var _delay := 1000
var _joined := false
var character_id := ""

func _ready() -> void:
	add_child(_http)
	_http.max_redirects = 0
	_http.timeout = 12
	_http.request_completed.connect(_on_login)

func login(origin: String, login_name: String, password: String) -> void:
	if _http.get_http_client_status() != HTTPClient.STATUS_DISCONNECTED:
		return
	origin = origin.strip_edges().trim_suffix("/")
	var local := RegEx.create_from_string("^http://(localhost|127\\.0\\.0\\.1)(:[0-9]+)?$")
	var secure := RegEx.create_from_string("^https://[a-zA-Z0-9.-]+(:[0-9]+)?$")
	if local.search(origin) == null and secure.search(origin) == null:
		status_changed.emit("Укажите адрес HTTPS или локальный HTTP.")
		return
	if _socket:
		_socket.close()
	_socket = null
	_cookie = ""
	character_id = ""
	_retry_at = 0
	_joined = false
	_delay = 1000
	_origin = origin
	var body := JSON.stringify({"login": login_name, "pass": password})
	var error := _http.request(origin + "/auth/login", ["Content-Type: application/json"], HTTPClient.METHOD_POST, body)
	status_changed.emit("Вход…" if error == OK else "Не удалось начать вход.")

func has_session() -> bool:
	return not _cookie.is_empty()

func server_origin() -> String:
	return _origin

func _on_login(result: int, code: int, headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS:
		status_changed.emit("Не удалось связаться с сервером. Проверьте адрес и подключение.")
		return
	if code != 200:
		match code:
			401:
				status_changed.emit("Логин или пароль не подошли. Введите логин, с которым входите на сайт.")
			429:
				status_changed.emit("Слишком много попыток входа. Подождите и попробуйте снова.")
			_:
				status_changed.emit("Сервер отклонил вход (HTTP %d)." % code)
		return
	var identity: Variant = JSON.parse_string(body.get_string_from_utf8())
	if identity is Dictionary:
		character_id = str(identity.get("activeCharacterId", ""))
	for header in headers:
		if header.to_lower().begins_with("set-cookie:"):
			var pair := header.substr(11).strip_edges().get_slice(";", 0)
			if RegEx.create_from_string("^coop_session=[0-9a-f]+$").search(pair):
				_cookie = pair
				break
	if _cookie.is_empty():
		status_changed.emit("Сервер не выдал игровую сессию.")
		return
	_open()

func request_json(path: String, payload: Dictionary, complete: Callable) -> void:
	if _cookie.is_empty():
		complete.call({"reason": "auth_required"})
		return
	var request := HTTPRequest.new()
	request.max_redirects = 0
	request.timeout = 10
	request.body_size_limit = 2 * 1024 * 1024
	add_child(request)
	var cookie := _cookie
	var origin := _origin
	request.request_completed.connect(
		func(result: int, _code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
			request.queue_free()
			if _cookie != cookie or _origin != origin:
				return
			var row: Variant = JSON.parse_string(body.get_string_from_utf8()) if result == HTTPRequest.RESULT_SUCCESS else null
			complete.call(row if row is Dictionary else {"reason": "offline"})
	)
	var headers := PackedStringArray(["Cookie: " + cookie])
	var method := HTTPClient.METHOD_GET
	var body := ""
	if not payload.is_empty():
		method = HTTPClient.METHOD_POST
		headers.append("Origin: " + origin)
		headers.append("Content-Type: application/json")
		body = JSON.stringify(payload)
	if request.request(origin + path, headers, method, body) != OK:
		request.queue_free()
		complete.call({"reason": "offline"})

func _open() -> void:
	_joined = false
	_socket = WebSocketPeer.new()
	_socket.handshake_headers = PackedStringArray(["Cookie: " + _cookie])
	_socket.inbound_buffer_size = 32 * 1024 * 1024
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
	status_changed.emit("Связь потеряна. Переподключение…")

func send_event(event: String, payload: Dictionary) -> void:
	if _socket and _socket.get_ready_state() == WebSocketPeer.STATE_OPEN:
		_socket.send_text(JSON.stringify([event, payload]))

func _process(_delta: float) -> void:
	if not _socket:
		if _retry_at > 0 and Time.get_ticks_msec() >= _retry_at:
			_retry_at = 0
			_open()
		return
	_socket.poll()
	match _socket.get_ready_state():
		WebSocketPeer.STATE_CLOSED:
			_schedule_retry()
		WebSocketPeer.STATE_OPEN:
			if not _joined:
				_joined = true
				send_event("join", {"room": _room, "resume": true})
			while _socket.get_available_packet_count() > 0:
				var packet := _socket.get_packet()
				if not _socket.was_string_packet():
					continue
				var frame: Variant = JSON.parse_string(packet.get_string_from_utf8())
				if not frame is Array or frame.size() != 2 or not frame[0] is String:
					continue
				if frame[0] == "field" and frame[1] is Dictionary:
					_room = str(frame[1].get("room", _room))
					_delay = 1000
				if frame[0] == "noplace" and frame[1] is Dictionary and frame[1].get("reason") == "auth_required":
					_cookie = ""
					_socket.close()
					_socket = null
					status_changed.emit("Сессия истекла. Войдите снова.")
					return
				received.emit(frame[0], frame[1])
