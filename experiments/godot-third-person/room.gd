extends CanvasLayer

signal offline_requested(course: bool)
signal map_received(map: Dictionary, caption: String)

const Session = preload("res://session.gd")
const Valley = preload("res://valley.gd")
const Player = preload("res://player.gd")
const Cat = preload("res://cat.tscn")
const FOOT := Vector2(0.45, 0.95)
const MOVE_INTERVAL := 0.06

var player: Player
var atmosphere: Node3D
var terrain: Valley
var session := Session.new()
var actors := Node3D.new()
var peers: Dictionary = {}
var own_id := ""
var connected := false
var last_position := Vector2.ZERO
var last_supported := Vector2.ZERO
var move_elapsed := 0.0
var was_moving := false
var jump_sent := false
var login_overlay := ColorRect.new()
var login_panel := PanelContainer.new()
var status := Label.new()
var login_name := LineEdit.new()
var password := LineEdit.new()
var server := LineEdit.new()
var chat_panel := PanelContainer.new()
var chat_log := RichTextLabel.new()
var message := LineEdit.new()
var chat_lines: Array[String] = []

func _ready() -> void:
	layer = 3
	session.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(session)
	actors.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(actors)
	session.received.connect(_on_frame)
	session.status_changed.connect(_on_status)
	_build_ui()

func _build_ui() -> void:
	add_child(login_overlay)
	login_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	login_overlay.color = Color("#101711a8")
	var center := CenterContainer.new()
	login_overlay.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.add_child(login_panel)
	login_panel.custom_minimum_size.x = 450
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#273326")
	style.border_color = Color("#ab9b72")
	style.set_corner_radius_all(14)
	style.set_border_width_all(1)
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		style.set_content_margin(side, 22)
	login_panel.add_theme_stylebox_override("panel", style)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 8)
	login_panel.add_child(rows)
	var heading := Label.new()
	heading.text = "Тестовая Долина · онлайн"
	heading.add_theme_font_size_override("font_size", 22)
	rows.add_child(heading)
	server.text = "https://phainonsmilk.ru"
	login_name.placeholder_text = "Логин от браузерной игры"
	password.placeholder_text = "Пароль"
	password.secret = true
	for field in [server, login_name, password]:
		rows.add_child(field)
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rows.add_child(status)
	_button(rows, "Войти в Долину", _login)
	_button(rows, "Тренировочная поляна офлайн", func() -> void: _offline(true))
	_button(rows, "Закрыть", func() -> void: _show_login(false))
	password.text_submitted.connect(func(_value: String) -> void: _login())
	login_overlay.hide()

	add_child(chat_panel)
	chat_panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	chat_panel.offset_left = 18
	chat_panel.offset_bottom = -18
	chat_panel.offset_top = -171
	chat_panel.custom_minimum_size.x = 410
	var chat := VBoxContainer.new()
	chat_panel.add_child(chat)
	chat.add_child(chat_log)
	chat_log.custom_minimum_size.y = 114
	chat_log.scroll_following = true
	message.placeholder_text = "Чат «Рядом» · Enter"
	message.max_length = 300
	chat.add_child(message)
	message.text_submitted.connect(_send_chat)
	message.focus_entered.connect(_update_input)
	message.focus_exited.connect(_update_input)
	chat_panel.hide()
	move_child(login_overlay, -1)

func _button(parent: Control, caption: String, action: Callable) -> void:
	var btn := Button.new()
	btn.text = caption
	parent.add_child(btn)
	btn.pressed.connect(action)

func _input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	if event.physical_keycode == KEY_F2:
		_show_login(not login_overlay.visible)
		get_viewport().set_input_as_handled()
	elif event.physical_keycode == KEY_ENTER and connected and not login_overlay.visible and not message.has_focus():
		message.grab_focus()
		get_viewport().set_input_as_handled()

func _update_input() -> void:
	player.input_blocked = login_overlay.visible or message.has_focus()
	if not get_tree().paused:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if player.input_blocked else Input.MOUSE_MODE_CAPTURED

func _show_login(open: bool) -> void:
	login_overlay.visible = open
	if open:
		login_name.grab_focus()
	else:
		var focused := get_viewport().gui_get_focus_owner()
		if focused and login_panel.is_ancestor_of(focused):
			focused.release_focus()
	_update_input()

func _login() -> void:
	if login_name.text.strip_edges().is_empty() or password.text.is_empty():
		status.text = "Введите логин и пароль."
		return
	_clear_room()
	session.login(server.text, login_name.text.strip_edges(), password.text)

func _offline(course: bool) -> void:
	password.clear()
	session.disconnect_room()
	_clear_room()
	atmosphere.use_local_clock()
	offline_requested.emit(course)
	_show_login(false)

func _clear_room() -> void:
	connected = false
	own_id = ""
	was_moving = false
	jump_sent = false
	for child in actors.get_children():
		actors.remove_child(child)
		child.queue_free()
	peers.clear()
	chat_lines.clear()
	chat_log.clear()
	chat_panel.hide()

func _on_status(text: String) -> void:
	status.text = text
	if text.begins_with("Связь потеряна") or text.begins_with("Сессия истекла"):
		_clear_room()
		call_deferred("_show_login", true)

func _on_frame(event: String, data: Variant) -> void:
	if event == "chatlog" and data is Array:
		for row in data:
			if row is Dictionary:
				_append_chat(row)
		return
	if not data is Dictionary:
		if event == "info":
			status.text = str(data)
		return
	match event:
		"you":
			own_id = str(data.get("id", ""))
		"field":
			_join(data)
		"move", "update cat":
			if connected and data.has("x") and data.has("y"):
				_update_cat(data)
		"freemove":
			if connected and peers.has(str(data.get("id", ""))):
				var point := Vector2(float(data.x), float(data.y)) + FOOT
				var peer: Node3D = peers[str(data.id)]
				peer.set_meta("jumping", bool(data.get("jp", 0)))
				_set_target(peer, terrain.position_at(point))
		"atmo":
			if connected:
				atmosphere.sync_room(data)
		"chat":
			_append_chat(data)
		"noplace":
			status.text = "Вход в комнату отклонён (%s)." % data.get("reason", "нет места")
		"refuse":
			status.text = str(data.get("text", "Сервер отклонил действие."))
			if connected:
				_add_line(status.text)

func _join(data: Dictionary) -> void:
	var map: Variant = data.get("map")
	if not map is Dictionary or not map.has("cols") or not map.has("rows"):
		status.text = "Сервер не прислал карту Долины."
		return
	var cats: Array = data.get("cats", [])
	var own: Dictionary = {}
	for cat in cats:
		if str(cat.get("id", "")) == own_id:
			own = cat
			break
	if own.is_empty():
		status.text = "Сервер не прислал позицию вашего персонажа."
		return
	var identity := own_id
	_clear_room()
	own_id = identity
	var caption := str(data.get("location", {}).get("name", "Долина"))
	var place: Variant = map.get("place", {})
	if place is Dictionary and not str(place.get("zoneName", "")).is_empty():
		caption = "%s — %s" % [place.zoneName, place.get("name", caption)]
	map_received.emit(map, caption)
	var point := _feet(own)
	if not terrain.supports(point):
		point = Vector2(float(own.x) - 0.5, float(own.y) - 0.5)
	if terrain.supports(point):
		player.relocate(terrain.position_at(point), false)
	last_position = Vector2(player.position.x, player.position.z) / Valley.CELL
	last_supported = last_position
	for cat in cats:
		_update_cat(cat)
	atmosphere.sync_room(data.get("atmo", {}))
	connected = true
	password.clear()
	status.text = "Подключено к общей Долине."
	chat_panel.show()
	_show_login(false)

func _feet(cat: Dictionary) -> Vector2:
	if int(cat.get("fm", 1)) == 0:
		return Vector2(float(cat.x) - 0.5, float(cat.y) - 0.5)
	return Vector2(float(cat.get("fx", float(cat.x) - 1.0)),
		float(cat.get("fy", float(cat.y) - 1.0))) + FOOT

func _update_cat(cat: Dictionary) -> void:
	var id := str(cat.get("id", ""))
	if id.is_empty() or id == own_id:
		return
	if int(cat.x) == 0 and int(cat.y) == 0:
		if peers.has(id):
			peers[id].queue_free()
			peers.erase(id)
		return
	var target := terrain.position_at(_feet(cat))
	if not peers.has(id):
		var actor := Node3D.new()
		actors.add_child(actor)
		actor.position = target
		var cat_model := Cat.instantiate()
		cat_model.name = "CatModel"
		actor.add_child(cat_model)
		var label := Label3D.new()
		label.name = "Nameplate"
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.position.y = 1.1
		label.pixel_size = 0.006
		actor.add_child(label)
		peers[id] = actor
	var peer: Node3D = peers[id]
	var label: Label3D = peer.get_node("Nameplate")
	label.text = str(cat.get("login", label.text))
	_set_target(peer, target)

func _set_target(actor: Node3D, target: Vector3) -> void:
	actor.set_meta("target", target)
	if actor.position.distance_squared_to(target) > 64.0:
		actor.position = target

func _process(delta: float) -> void:
	if not connected:
		return
	for actor: Node3D in peers.values():
		var target: Vector3 = actor.get_meta("target")
		var direction := target - actor.position
		if Vector2(direction.x, direction.z).length_squared() > 0.0004:
			actor.rotation.y = lerp_angle(actor.rotation.y, atan2(-direction.x, -direction.z), 1.0 - exp(-15.0 * delta))
		var weight := 1.0 - exp(-18.0 * delta)
		var cat_model := actor.get_node("CatModel")
		var speed := Vector2(direction.x, direction.z).length() * weight / maxf(delta, 0.001)
		cat_model.set_walk_speed(0.0 if actor.get_meta("jumping", false) else speed)
		actor.position = actor.position.lerp(target, weight)
	move_elapsed += delta
	if move_elapsed < MOVE_INTERVAL:
		return
	move_elapsed = 0.0
	var point := Vector2(player.position.x, player.position.z) / Valley.CELL
	var supported := terrain.supports(point)
	var jumping := player.velocity.y > 0.1 or (jump_sent and not player.is_on_floor() and player.position.y > -2.0)
	var moving := point.distance_squared_to(last_position) > 0.000001
	if not jumping and not supported:
		player.relocate(terrain.position_at(last_supported), false)
		return
	if supported and not jumping:
		last_supported = point
	if moving or was_moving or jumping != jump_sent:
		session.send_event("freemove", {"x": point.x - FOOT.x, "y": point.y - FOOT.y,
			"foot": {"dx": FOOT.x, "dy": FOOT.y}, "stop": not moving and not jumping, "jp": int(jumping)})
		last_position = point
	was_moving = moving
	jump_sent = jumping

func _send_chat(value: String) -> void:
	var content := value.strip_edges()
	if connected and not content.is_empty():
		session.send_event("chat", {"channel": "near", "text": content})
		message.clear()
	message.release_focus()

func _append_chat(row: Dictionary) -> void:
	if row.get("channel") == "near":
		_add_line("%s — %s" % [row.get("login", ""), row.get("text", "")])

func _add_line(line: String) -> void:
	chat_lines.append(line)
	if chat_lines.size() > 60:
		chat_lines.pop_front()
	chat_log.text = "\n".join(chat_lines)
