extends Node

signal received(event: String, payload: Variant)
signal status_changed(message: String)

var _http := HTTPRequest.new()
var _socket: WebSocketPeer
var _origin := ""
var _cookie := ""
var _retry_at := 0
var _delay := 1000
var _socket_deadline := 0
var _received_field := false
var _joined := false

func _ready() -> void:
	add_child(_http)
	_http.max_redirects = 0
	_http.use_threads = true
	_http.body_size_limit = 64 * 1024
	_http.timeout = 20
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
	_retry_at = 0
	_joined = false
	_delay = 1000
	_origin = origin
	var body := JSON.stringify({"login": login_name, "pass": password})
	var error := _http.request(origin + "/auth/login", ["Content-Type: application/json", "Origin: " + origin], HTTPClient.METHOD_POST, body)
	status_changed.emit("Вход…" if error == OK else "Не удалось начать вход.")

func _on_login(result: int, code: int, headers: PackedStringArray, _body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS:
		var detail: String = {
			HTTPRequest.RESULT_CANT_RESOLVE: "не удалось найти сервер по DNS",
			HTTPRequest.RESULT_CANT_CONNECT: "не удалось подключиться к серверу",
			HTTPRequest.RESULT_TLS_HANDSHAKE_ERROR: "не удалось установить защищённое соединение TLS",
			HTTPRequest.RESULT_TIMEOUT: "сервер не ответил вовремя",
			HTTPRequest.RESULT_NO_RESPONSE: "сервер закрыл соединение без ответа",
			HTTPRequest.RESULT_CONNECTION_ERROR: "соединение прервалось",
		}.get(result, "сбой запроса")
		status_changed.emit("Вход через HTTPS — %s (код %d)." % [detail, result])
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

func disconnect_room() -> void:
	_http.cancel_request()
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
	_socket.handshake_headers = PackedStringArray(["Cookie: " + _cookie, "Origin: " + _origin])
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
	var message := "Связь потеряна. Переподключение…" if _received_field else "Вход выполнен, но комната не ответила по WebSocket. Повторяем…"
	status_changed.emit(message)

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
				send_event("join", {"room": "test"})
			while _socket.get_available_packet_count() > 0:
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
					status_changed.emit("Сессия истекла. Войдите снова.")
					return
				received.emit(frame[0], frame[1])
