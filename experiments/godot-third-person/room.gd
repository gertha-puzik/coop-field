extends CanvasLayer

signal map_received(map: Dictionary, caption: String)
signal connection_status(text: String, pending: bool)
signal connection_interrupted
signal joined
signal location_menu_requested
signal access_changed

const Workshop = preload("res://workshop.gd")
const Inventory = preload("res://room_inventory.gd")
const Session = preload("res://session.gd")
const Valley = preload("res://valley.gd")
const Player = preload("res://player.gd")
const Cat = preload("res://cat.tscn")
const FOOT := Vector2(0.45, 0.95)
const MOVE_INTERVAL := 0.06
const NATIVE_VIEW := "wanderpaws-view"
var sent_pose := []
var sent_coat: Texture2D
var coat_wait := 0.0
var pose_wait := 0.0
var menu_open := false

var player: Player
var atmosphere: Node3D
var terrain: Valley
var workshop: Workshop
var map_fetch := HTTPRequest.new()
var pending_field := {}
var pending_world_frames: Array = []
var session := Session.new()
var inventory := Inventory.new()
var actors := Node3D.new()
var peers: Dictionary = {}
var own_id := ""
var online_wet := 0.0
var nugget_until := 0
var account_logins := {}
var connected := false
var last_position := Vector2.ZERO
var last_supported := Vector2.ZERO
var move_elapsed := 0.0
var was_moving := false
var jump_sent := false
var jump_request_id := 0
var jump_request_deadline := 0
var chat_panel := preload("res://chat_dock.gd").new()
var message: LineEdit = chat_panel.message
var can_open_admin := false

func _ready() -> void:
	layer = 3
	player.request_online_jump = _request_jump
	session.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(session)
	map_fetch.process_mode = Node.PROCESS_MODE_ALWAYS
	map_fetch.timeout = 15.0
	map_fetch.max_redirects = 0
	map_fetch.body_size_limit = 12 * 1024 * 1024
	map_fetch.request_completed.connect(_map_downloaded)
	add_child(map_fetch)
	actors.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(actors)
	session.received.connect(_on_frame)
	session.status_changed.connect(_on_status)
	_build_ui()
	add_child(inventory)
	inventory.build(self)
	inventory.opened_changed.connect(func(open: bool) -> void: chat_panel.visible = connected and not open)

func _build_ui() -> void:
	add_child(chat_panel)
	chat_panel.build(_send_chat)
	message.focus_entered.connect(_update_input)
	message.focus_exited.connect(_update_input)
	chat_panel.hide()

func _input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	if connected and not menu_open and not message.has_focus() and inventory.handle_key(event.physical_keycode):
		get_viewport().set_input_as_handled()
	elif event.physical_keycode == KEY_F2:
		if inventory.panel.visible:
			inventory.toggle(false)
		location_menu_requested.emit()
		get_viewport().set_input_as_handled()
	elif event.physical_keycode == KEY_ENTER and connected and not message.has_focus() and not inventory.panel.visible and not menu_open:
		message.grab_focus()
		get_viewport().set_input_as_handled()

func _update_input() -> void:
	player.input_blocked = menu_open or message.has_focus() or inventory.panel.visible
	if not get_tree().paused:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if player.input_blocked else Input.MOUSE_MODE_CAPTURED

func _login(code := Session.VALLEY_ROOM) -> void:
	if connected:
		leave_room()
	session.room_code = code
	if not session.connect_saved():
		connection_status.emit("Войдите во вкладке «Аккаунт» лаунчера и повторите попытку.", false)

func leave_room() -> void:
	session.disconnect_room()
	_set_admin_access(false)
	_clear_room()
	terrain = null
	atmosphere.use_local_clock()
	_update_input()

func _clear_room() -> void:
	map_fetch.cancel_request()
	pending_field.clear()
	pending_world_frames.clear()
	inventory.stop()
	connected = false
	sent_pose.clear()
	sent_coat = null
	coat_wait = 0.0
	pose_wait = 0.0
	own_id = ""
	online_wet = 0.0
	nugget_until = 0
	account_logins.clear()
	was_moving = false
	jump_sent = false
	jump_request_deadline = 0
	player.online_jump_approved = false
	for child in actors.get_children():
		actors.remove_child(child)
		child.queue_free()
	peers.clear()
	chat_panel.reset()
	chat_panel.hide()

func _on_status(text: String) -> void:
	var expired := text.begins_with("Сессия истекла")
	var lost := text.begins_with("Связь потеряна")
	if expired or lost:
		_set_admin_access(false)
		var was_connected := connected
		_clear_room()
		if was_connected:
			connection_interrupted.emit()
	connection_status.emit(text, not expired)

func _join_failed(text: String) -> void:
	session.disconnect_room()
	connection_status.emit(text, false)

func _on_frame(event: String, data: Variant) -> void:
	if not pending_field.is_empty() and event in ["move", "update cat", "freemove", "atmo", "chat", "chatlog"]:
		if pending_world_frames.size() < 512:
			pending_world_frames.append([event, data])
		return
	if event == "chatlog" and data is Array:
		for row in data:
			if row is Dictionary:
				_append_chat(row)
		return
	if not data is Dictionary:
		return
	match event:
		"whoami":
			_set_admin_access(data.get("ok", false) and (data.get("role") == "admin" or not data.get("permissions", []).is_empty()))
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
				_set_target(peer, _actor_position(point))
		NATIVE_VIEW:
			if connected:
				if data.has("jumpApproved"):
					if jump_request_deadline > Time.get_ticks_msec() and int(data.jumpApproved) == jump_request_id:
						jump_request_deadline = 0
						jump_sent = true
						player.online_jump_approved = true
				else:
					_apply_native_view(data)
		"atmo":
			if connected:
				atmosphere.sync_room(data)
		"chat":
			_append_chat(data)
		"noplace":
			var reason := str(data.get("reason", "нет места"))
			if session.room_code == Session.SANCTUARY_ROOM and reason == "unknown_location":
				_join_failed("Онлайн-Святилище ещё не открыто на сервере.")
			else:
				_join_failed("Вход в комнату отклонён (%s)." % reason)
		"refuse":
			if connected:
				match str(data.get("code", "")):
					"jump_energy":
						jump_request_deadline = 0
						player.stats.energy_refused.emit()
					"sprint_energy":
						player.online_can_sprint = false
						player.stats.energy_refused.emit()
					_:
						_add_line(str(data.get("text", "Сервер отклонил действие.")))

func _join(data: Dictionary) -> void:
	var map: Variant = data.get("map")
	if not map is Dictionary or not map.has("cols") or not map.has("rows"):
		_join_failed("Сервер не прислал карту комнаты.")
		return
	if str(data.get("room", "")) != Session.SANCTUARY_ROOM:
		_join_with_map(data, map, false)
		return
	var version := str(map.get("seed", ""))
	var signature := "sanctuary-" + FileAccess.get_sha256(Workshop.SANCTUARY_PATH).left(16)
	if version == signature:
		_finish_sanctuary(data, JSON.parse_string(FileAccess.get_file_as_string(Workshop.SANCTUARY_PATH)))
		return
	map_fetch.cancel_request()
	pending_world_frames.clear()
	pending_field = data
	if session.sanctuary_request(map_fetch, version) == OK:
		connection_status.emit("Загрузка карты Грибного святилища…", true)
	else:
		_join_failed("Не удалось запросить карту Грибного святилища.")

func _map_downloaded(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	var data := pending_field
	pending_field = {}
	if data.is_empty():
		return
	var digest := HashingContext.new()
	digest.start(HashingContext.HASH_SHA256)
	digest.update(body)
	var version := "sanctuary-" + digest.finish().hex_encode().left(16)
	if result != HTTPRequest.RESULT_SUCCESS or code != 200 or version != data.map.seed:
		_join_failed("Не удалось загрузить опубликованную карту Грибного святилища.")
		return
	_finish_sanctuary(data, JSON.parse_string(body.get_string_from_utf8()))

func _finish_sanctuary(data: Dictionary, raw: Variant) -> void:
	var detailed := workshop.decode_layout(raw)
	if detailed.is_empty() or int(detailed.cols) != int(data.map.cols) or int(detailed.rows) != int(data.map.rows):
		_join_failed("Опубликованная карта несовместима с этой версией игры.")
		return
	detailed.sanctuary = true
	_join_with_map(data, detailed, true)

func _join_with_map(data: Dictionary, map: Dictionary, sanctuary: bool) -> void:
	var cats: Array = data.get("cats", [])
	var own: Dictionary = {}
	for cat in cats:
		if str(cat.get("id", "")) == own_id:
			own = cat
			break
	if own.is_empty():
		_join_failed("Сервер не прислал позицию вашего персонажа.")
		return
	var identity := own_id
	var queued := pending_world_frames.duplicate()
	_clear_room()
	own_id = identity
	var caption := str(data.get("location", {}).get("name", "Грибное святилище" if sanctuary else "Долина"))
	var place: Variant = map.get("place", {})
	if place is Dictionary and not str(place.get("zoneName", "")).is_empty():
		caption = "%s — %s" % [place.zoneName, place.get("name", caption)]
	map_received.emit(map, caption)
	var point := _feet(own)
	if not terrain.supports(point):
		point = Vector2(float(own.x) - 0.5, float(own.y) - 0.5)
	if terrain.supports(point):
		player.relocate(_actor_position(point), false)
	last_position = Vector2(player.position.x, player.position.z) / Valley.CELL
	last_supported = last_position
	for cat in cats:
		_update_cat(cat)
	atmosphere.sync_room(data.get("atmo", {}))
	connected = true
	for frame: Array in queued:
		_on_frame(frame[0], frame[1])
	session.send_event(NATIVE_VIEW, {"type": "sync"})
	inventory.start()
	chat_panel.show()
	_update_input()
	joined.emit()

func _actor_position(point: Vector2) -> Vector3:
	var target := terrain.position_at(point)
	var depth := terrain.depth_at(point)
	if player.water_rules and player.water_rules.can_swim(depth):
		target.y = maxf(target.y, terrain.water_height(point) - player.water_rules.immersion(depth))
	return target

func _feet(cat: Dictionary) -> Vector2:
	if int(cat.get("fm", 1)) == 0:
		return Vector2(float(cat.x) - 0.5, float(cat.y) - 0.5)
	return Vector2(float(cat.get("fx", float(cat.x) - 1.0)),
		float(cat.get("fy", float(cat.y) - 1.0))) + FOOT

func _update_cat(cat: Dictionary) -> void:
	var id := str(cat.get("id", ""))
	if not id.is_empty() and cat.has("accountLogin"):
		account_logins[id] = str(cat.accountLogin)
	if id.is_empty() or id == own_id:
		return
	if int(cat.x) == 0 and int(cat.y) == 0:
		if peers.has(id):
			peers[id].queue_free()
			peers.erase(id)
		return
	var target := _actor_position(_feet(cat))
	if not peers.has(id):
		var actor := Node3D.new()
		actors.add_child(actor)
		actor.position = target
		var cat_model := Cat.instantiate()
		cat_model.name = "CatModel"
		actor.add_child(cat_model)
		cat_model.load_player_poses(false)
		_add_nameplate_line(actor, "Nameplate", 28)
		_add_nameplate_line(actor, "AccountLogin", 23)
		_add_nameplate_line(actor, "ServerStatus", 23)
		peers[id] = actor
	var peer: Node3D = peers[id]
	var nickname: Label3D = peer.get_node("Nameplate")
	var login: Label3D = peer.get_node("AccountLogin")
	var status: Label3D = peer.get_node("ServerStatus")
	if cat.has("login"):
		var name_text := str(cat.login).strip_edges()
		nickname.text = "‹ %s ›" % name_text if not name_text.is_empty() else ""
	login.text = account_logins.get(id, "")
	if cat.has("status"):
		status.text = str(cat.status).strip_edges()
	var height := 0.52
	for line: Label3D in [status, login, nickname]:
		line.visible = not line.text.is_empty()
		line.position.y = height
		if line.visible:
			height += 0.066
	_set_target(peer, target)

func _add_nameplate_line(actor: Node3D, line_name: String, font_size: int) -> void:
	var line := Label3D.new()
	line.name = line_name
	line.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	line.font_size = font_size
	line.pixel_size = 0.0025
	line.outline_size = 6
	line.no_depth_test = true
	line.render_priority = 8
	line.outline_render_priority = 7
	line.layers = 1 << 18
	actor.add_child(line)

func _set_target(actor: Node3D, target: Vector3) -> void:
	actor.set_meta("target", target)
	if actor.position.distance_squared_to(target) > 64.0:
		actor.position = target

func _apply_native_view(data: Dictionary) -> void:
	if data.has("wet") and str(data.get("id", "")) == own_id:
		online_wet = float(data.wet)
		return
	var peer: Node3D = peers.get(str(data.get("id", "")))
	if not is_instance_valid(peer):
		return
	if data.has("wet"):
		peer.get_node("CatModel").set_wetness(float(data.wet))
	if data.has("pose"):
		peer.set_meta("native_pose", data)
	if data.has("coat"):
		var encoded := str(data.coat)
		if encoded.length() > 360000:
			return
		var model := peer.get_node("CatModel")
		if encoded.is_empty():
			model.set_coat_texture(null)
		else:
			var image := Image.new()
			if image.load_png_from_buffer(Marshalls.base64_to_raw(encoded)) == OK and image.get_width() <= 256 and image.get_height() <= 256:
				model.set_coat_texture(ImageTexture.create_from_image(image))

func _send_native_view(point: Vector2) -> void:
	var model := player.cat_visual
	if not "active_pose" in model:
		return
	var pose := [int(model.active_pose), snappedf(player.position.y - _actor_position(point).y, 0.025),
		snappedf(player.visual.rotation.y, 0.01), snappedf(player.visual.rotation.z, 0.01)]
	if pose != sent_pose or pose_wait <= 0.0:
		session.send_event(NATIVE_VIEW, {"type": "motion", "pose": pose[0], "height": pose[1], "yaw": pose[2], "roll": pose[3]})
		sent_pose = pose
		pose_wait = 0.75
	if model.applied_coat == sent_coat or coat_wait > 0.0:
		return
	var encoded := ""
	if model.applied_coat:
		var image: Image = model.applied_coat.get_image()
		if not image.is_empty():
			image.convert(Image.FORMAT_RGBA8)
			var factor := minf(1.0, 256.0 / maxi(image.get_width(), image.get_height()))
			if factor < 1.0:
				image.resize(maxi(1, roundi(image.get_width() * factor)), maxi(1, roundi(image.get_height() * factor)), Image.INTERPOLATE_LANCZOS)
			encoded = Marshalls.raw_to_base64(image.save_png_to_buffer())
	if encoded.length() <= 359800:
		if session.send_event(NATIVE_VIEW, {"type": "coat", "coat": encoded}) == OK:
			sent_coat = model.applied_coat
	coat_wait = 1.1

func _request_jump() -> void:
	if not connected or jump_sent or jump_request_deadline > Time.get_ticks_msec():
		return
	var point := Vector2(player.position.x, player.position.z) / Valley.CELL
	if not terrain.supports(point):
		return
	jump_request_id += 1
	if session.send_event("freemove", {"x": point.x - FOOT.x, "y": point.y - FOOT.y,
			"foot": {"dx": FOOT.x, "dy": FOOT.y}, "jp": 1, "jumpRequest": jump_request_id}) == OK:
		jump_request_deadline = Time.get_ticks_msec() + 1500
		# Send a grounded frame after a timed-out or cancelled request.
		jump_sent = true

func _process(delta: float) -> void:
	if not connected:
		return
	for actor: Node3D in peers.values():
		var target: Vector3 = actor.get_meta("target")
		var native: Dictionary = actor.get_meta("native_pose", {})
		var weight := 1.0 - exp(-18.0 * delta)
		var cat_model := actor.get_node("CatModel")
		if native.is_empty():
			var direction := target - actor.position
			if Vector2(direction.x, direction.z).length_squared() > 0.0004:
				actor.rotation.y = lerp_angle(actor.rotation.y, atan2(-direction.x, -direction.z), weight)
			var speed := Vector2(direction.x, direction.z).length() * weight / maxf(delta, 0.001)
			cat_model.set_walk_speed(speed, false, false, 2 if actor.get_meta("jumping", false) else 0)
		else:
			target.y += float(native.height)
			actor.rotation.y = lerp_angle(actor.rotation.y, float(native.yaw), weight)
			actor.rotation.z = lerpf(actor.rotation.z, float(native.roll), weight)
			var pose := int(native.pose)
			cat_model.set_walk_speed(3.3 if pose == 2 else (1.76 if pose == 1 else 0.0), pose == 2, pose == 3, pose - 4 if pose >= 5 and pose <= 7 else 0, pose - 7 if pose in [8, 9] else 0)
		actor.position = actor.position.lerp(target, weight)
	coat_wait = maxf(0.0, coat_wait - delta)
	pose_wait = maxf(0.0, pose_wait - delta)
	move_elapsed += delta
	if move_elapsed < MOVE_INTERVAL:
		return
	move_elapsed = 0.0
	if jump_request_deadline > Time.get_ticks_msec() or player.online_jump_approved:
		return
	var point := Vector2(player.position.x, player.position.z) / Valley.CELL
	var supported := terrain.supports(point)
	var jumping := player.airborne_jump
	var moving := point.distance_squared_to(last_position) > 0.000001
	if not jumping and not supported:
		player.relocate(_actor_position(last_supported), false)
		return
	if supported and not jumping:
		last_supported = point
	_send_native_view(point)
	if moving or was_moving or jumping != jump_sent:
		session.send_event("freemove", {"x": point.x - FOOT.x, "y": point.y - FOOT.y,
			"foot": {"dx": FOOT.x, "dy": FOOT.y}, "stop": not moving and not jumping, "jp": int(jumping), "sp": int(player.running and player.water_depth == 0)})
		last_position = point
	was_moving = moving
	jump_sent = jumping

func _send_chat(value: String) -> void:
	var content := value.strip_edges()
	if connected and not content.is_empty():
		session.send_event("chat", {"channel": chat_panel.channel, "text": content})
		message.clear()
	message.release_focus()

func _append_chat(row: Dictionary) -> void:
	chat_panel.append(row, account_logins.get(str(row.get("id", "")), ""))

func _add_line(line: String) -> void:
	chat_panel.append_line(line)

func _set_admin_access(allowed: bool) -> void:
	can_open_admin = allowed
	access_changed.emit()
