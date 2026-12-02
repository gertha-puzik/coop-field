extends Node3D

const Session = preload("res://session.gd")
const Sprites = preload("res://sprites.gd")
const WorldItems = preload("res://world-items.gd")
const Inventory = preload("res://inventory.gd")
const Terrain = preload("res://terrain.gd")
const FOOT := Vector2(0.45, 0.95)

var session := Session.new()
var sprites := Sprites.new()
var terrain := Terrain.new()
var actors := Node3D.new()
var camera := Camera3D.new()
var status := Label.new()
var chat_panel := VBoxContainer.new()
var chat_log := RichTextLabel.new()
var chat_input := LineEdit.new()
var chat_channel := OptionButton.new()
var cats: Dictionary = {}
var own_id := ""
var own_position := Vector2.ZERO
var login_form: HBoxContainer
var travel_hint := ""
var location_name := ""
var ready_to_move := false
var move_clock := 0.0
var was_moving := false
var in_battle := false
var own_cell := Vector2i.ZERO
var step_pending_ms := 0
var facing := Vector2i.RIGHT
var jump_started_ms := 0
var blocking := false
var atmosphere_text := ""
var scene_tint := Color.WHITE
var battle_zone := OptionButton.new()
var inventory := Inventory.new()
var world_items := WorldItems.new()
var inventory_button := Button.new()
const STRIKE_PARTS := ["muzzle", "paws", "back", "belly", "neck", "throat", "tail"]


func _ready() -> void:
	add_child(sprites)
	add_child(terrain)
	add_child(actors)
	world_items.session = session
	world_items.terrain = terrain
	world_items.inventory = inventory
	add_child(world_items)
	add_child(camera)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.current = true
	add_child(session)
	session.received.connect(_on_frame)
	session.status_changed.connect(func(message: String) -> void:
		ready_to_move = false
		login_form.visible = not session.has_session()
		world_items.set_actor("")
		inventory.hide()
		inventory_button.hide()
		status.text = message
	)
	_build_ui()

func _build_ui() -> void:
	var overlay := CanvasLayer.new()
	add_child(overlay)
	var panel := PanelContainer.new()
	overlay.add_child(panel)
	panel.position = Vector2(16, 16)
	var form := VBoxContainer.new()
	panel.add_child(form)
	var row := HBoxContainer.new()
	login_form = row
	form.add_child(row)
	var address := LineEdit.new()
	address.text = "https://phainonsmilk.ru" if OS.has_feature("template") else "http://127.0.0.1:3780"
	address.custom_minimum_size.x = 210
	row.add_child(address)
	var login_name := LineEdit.new()
	login_name.placeholder_text = "Логин аккаунта"
	login_name.tooltip_text = "Используйте логин для входа на сайт Элизии."
	login_name.custom_minimum_size.x = 130
	row.add_child(login_name)
	var password := LineEdit.new()
	password.placeholder_text = "Пароль"
	password.secret = true
	password.custom_minimum_size.x = 130
	row.add_child(password)
	var button := Button.new()
	button.text = "Войти"
	row.add_child(button)
	form.add_child(status)
	form.add_child(battle_zone)
	for title in ["Морда", "Лапы", "Спина", "Живот", "Шея", "Горло", "Хвост"]:
		battle_zone.add_item(title)
	battle_zone.hide()
	form.add_child(inventory_button)
	inventory_button.text = "Инвентарь (I)"
	inventory_button.pressed.connect(inventory.toggle)
	inventory_button.hide()
	inventory.session = session
	overlay.add_child(inventory)
	inventory.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	inventory.offset_left = -326
	inventory.offset_right = -16
	inventory.offset_top = 16
	button.pressed.connect(func() -> void:
		if login_name.text.is_empty() or password.text.is_empty():
			status.text = "Введите логин и пароль."
			return
		session.login(address.text, login_name.text, password.text)
		password.clear()
		button.release_focus()
	)
	password.text_submitted.connect(func(_value: String) -> void: button.pressed.emit())

	var chat_box := PanelContainer.new()
	overlay.add_child(chat_box)
	chat_box.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	chat_box.offset_left = 16
	chat_box.offset_right = 396
	chat_box.offset_top = -170
	chat_box.offset_bottom = -16
	chat_box.add_child(chat_panel)
	chat_panel.hide()
	chat_panel.add_child(chat_log)
	chat_log.custom_minimum_size.y = 110
	chat_log.scroll_following = true
	var chat_row := HBoxContainer.new()
	chat_panel.add_child(chat_row)
	chat_row.add_child(chat_channel)
	chat_channel.add_item("Рядом")
	chat_channel.add_item("Общий")
	chat_row.add_child(chat_input)
	chat_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chat_input.placeholder_text = "Сообщение"
	chat_input.text_submitted.connect(_submit_chat)

func _submit_chat(text: String) -> void:
	if not ready_to_move or text.strip_edges().is_empty():
		return
	var channel := "global" if chat_channel.selected == 1 else "near"
	session.send_event("chat", {"channel": channel, "text": text})
	chat_input.clear()
	chat_input.release_focus()

func _append_chat(entry: Dictionary) -> void:
	var channel := "Общий" if entry.get("channel") == "global" else "Рядом"
	chat_log.add_text("[%s] %s — %s\n" % [channel, entry.get("login", ""), entry.get("text", "")])
	if chat_log.get_paragraph_count() > 100:
		chat_log.remove_paragraph(0)

func _on_frame(event: String, payload: Variant) -> void:
	match event:
		"you":
			own_id = str(payload.id)
		"field":
			if not payload.get("map") is Dictionary:
				return
			terrain.rebuild(payload.map, session.server_origin(), sprites)
			_apply_atmosphere(payload.get("atmo", {}))
			step_pending_ms = 0
			jump_started_ms = 0
			blocking = false
			for actor in actors.get_children():
				actors.remove_child(actor)
				actor.queue_free()
			cats.clear()
			for cat in payload.get("cats", []):
				_sync_cat(cat)
			ready_to_move = cats.has(own_id)
			login_form.visible = not ready_to_move
			chat_panel.visible = ready_to_move
			inventory_button.visible = ready_to_move
			inventory.set_actor(own_id)
			world_items.set_actor(own_id)
			chat_log.clear()
			location_name = str(payload.get("location", {}).get("name", "Элизия"))
			camera.size = 12.0
			_follow_camera()
			_update_travel_hint()
		"move", "update cat":
			if int(payload.get("x", -1)) == 0 and int(payload.get("y", -1)) == 0:
				var id := str(payload.id)
				if cats.has(id):
					cats[id].queue_free()
					cats.erase(id)
			elif payload.has("x") and payload.has("y"):
				_sync_cat(payload)
		"freemove":
			var id := str(payload.id)
			if cats.has(id):
				_place_cat(cats[id], _world_point(Vector2(payload.x, payload.y)))
		"atmo":
			_apply_atmosphere(payload)
			if ready_to_move:
				_update_travel_hint()
		"fight":
			if str(payload.get("attackerId", "")) == own_id or str(payload.get("targetId", "")) == own_id:
				chat_log.add_text("%s → %s · %s · %s урона\n" % [
					payload.get("attacker", ""), payload.get("name", ""), payload.get("part", ""), payload.get("damage", 0)])
		"refuse":
			step_pending_ms = 0
			status.text = str(payload.get("text", "Действие отклонено."))
		"chat":
			_append_chat(payload)
		"chatlog":
			for entry in payload:
				_append_chat(entry)
		"noplace", "info":
			status.text = str(payload.get("reason", "") if payload is Dictionary else payload)

func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = color
	return material

func _world_point(point: Vector2) -> Vector3:
	var foot := point + FOOT
	return Vector3(foot.x, terrain.height_at(foot), foot.y)

func _follow_camera() -> void:
	var point := _world_point(own_position)
	camera.position = point + Vector3(0, 12, 12)
	camera.look_at(point)

func _update_travel_hint() -> void:
	travel_hint = ""
	var foot := own_position + FOOT
	for passage in terrain.passages:
		var trigger := Rect2(float(passage.x), float(passage.y), float(passage.w), float(passage.h))
		if trigger.has_point(foot):
			travel_hint = str(passage.id)
			break
	var controls := "WASD / стрелки · G/R — предметы"
	if in_battle:
		controls = "Бой · F — выйти · K — блок · Пробел — прыжок · ЛКМ — удар"
	elif not travel_hint.is_empty():
		controls = "E — перейти"
	elif terrain.battle_cells.has(Vector2i(foot.floor())):
		controls = "F — в бой"
	status.text = location_name + atmosphere_text + " · " + controls

func _apply_atmosphere(anchor: Dictionary) -> void:
	var part := str(anchor.get("dp", "day"))
	var weather := str(anchor.get("w", "clear"))
	var parts := {"morning": "Утро", "day": "День", "evening": "Вечер", "night": "Ночь"}
	var weather_labels := {"clear": "Ясно", "cloudy": "Облачно", "rain": "Дождь"}
	var tints := {"morning": Color("#ffe8d2"), "evening": Color("#eebf9d"), "night": Color("#879bc9")}
	scene_tint = tints.get(part, Color.WHITE)
	if weather in ["cloudy", "rain"]:
		scene_tint = scene_tint.lerp(Color("#98aabc"), 0.3)
	atmosphere_text = " · " + str(parts.get(part, part)) + " · " + str(weather_labels.get(weather, weather))
	if is_instance_valid(terrain.material):
		terrain.material.set_shader_parameter("sky_tint", scene_tint)
	for actor in cats.values():
		actor.get_node("CatSprite").modulate = scene_tint

func _unhandled_key_input(event: InputEvent) -> void:
	if not ready_to_move or not event is InputEventKey or event.echo:
		return
	match event.physical_keycode:
		KEY_I:
			if event.pressed:
				inventory.toggle()
		KEY_E:
			if event.pressed and not travel_hint.is_empty() and not in_battle:
				session.send_event("join", {"passageId": travel_hint})
		KEY_G, KEY_R:
			if event.pressed and not inventory.visible:
				world_items.interact(own_position + FOOT, event.physical_keycode == KEY_G)
		KEY_F:
			if event.pressed:
				_toggle_battle()
		KEY_K:
			if in_battle and blocking != event.pressed:
				blocking = event.pressed
				session.send_event("block", {"on": blocking})
		KEY_SPACE:
			if in_battle:
				_charge_jump(event.pressed)

func _toggle_battle() -> void:
	if in_battle:
		if blocking:
			blocking = false
			session.send_event("block", {"on": false})
		if jump_started_ms > 0:
			jump_started_ms = 0
			session.send_event("space", {"on": false, "cancel": true})
		in_battle = false
		battle_zone.hide()
		_send_free_move(true)
		_update_travel_hint()
		return
	var cell := Vector2i((own_position + FOOT).floor())
	if terrain.battle_cells.has(cell):
		session.send_event("cellsync", {"x": cell.x + 1, "y": cell.y + 1})

func _charge_jump(pressed: bool) -> void:
	if pressed:
		jump_started_ms = Time.get_ticks_msec()
		session.send_event("space", {"on": true})
	elif jump_started_ms > 0:
		var hold := mini(Time.get_ticks_msec() - jump_started_ms, 4000)
		jump_started_ms = 0
		session.send_event("space", {"on": false, "hold": hold})
		var charge := float(hold) / 4000.0
		var destination := own_cell + facing * clampi(ceili(charge * 3.0), 1, 3)
		session.send_event("jump", {"x": destination.x, "y": destination.y, "charge": charge,
			"deg": rad_to_deg(Vector2(facing).angle())})

func _attack(cursor: Vector2) -> void:
	var target_id := ""
	var distance := 60.0
	for id in cats:
		if id == own_id:
			continue
		var actor: Node3D = cats[id]
		var on_screen := camera.unproject_position(actor.position + Vector3.UP * 0.4)
		var error := cursor.distance_to(on_screen)
		if error < distance:
			distance = error
			target_id = id
	if target_id.is_empty():
		return
	var target: Vector2i = cats[target_id].get_meta("game_cell", Vector2i.ZERO)
	var delta := target - own_cell
	if delta == Vector2i.ZERO:
		return
	var angle := rad_to_deg(Vector2(delta).angle())
	session.send_event("aim", {"deg": angle})
	session.send_event("strike", {"target": int(target_id), "angle": angle,
		"zone": STRIKE_PARTS[battle_zone.selected]})

func _unhandled_input(event: InputEvent) -> void:
	if ready_to_move and not inventory.visible and event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT and in_battle:
			_attack(event.position)
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP:
			camera.size = maxf(5.0, camera.size - 1.5)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			camera.size = minf(32.0, camera.size + 1.5)

func _place_cat(actor: Node3D, point: Vector3) -> void:
	var shift := point.x - actor.position.x
	if absf(shift) > 0.0001:
		actor.get_node("CatSprite").flip_h = shift < 0.0
	actor.position = point

func _sync_cat(cat: Dictionary) -> void:
	var id := str(cat.id)
	if not cats.has(id):
		var actor := Node3D.new()
		actors.add_child(actor)
		cats[id] = actor
		var body := MeshInstance3D.new()
		var shape := CapsuleMesh.new()
		shape.radius = 0.22
		shape.height = 0.7
		body.mesh = shape
		body.material_override = _material(Color("#f5d49a") if id == own_id else Color("#b4d9ee"))
		body.name = "Fallback"
		actor.add_child(body)
		body.position.y = 0.35
		var sprite := Sprite3D.new()
		sprite.name = "CatSprite"
		sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		sprite.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
		sprite.hide()
		sprite.modulate = scene_tint
		actor.add_child(sprite)
		var nameplate := Label3D.new()
		nameplate.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		nameplate.text = str(cat.get("login", ""))
		actor.add_child(nameplate)
		nameplate.position.y = 1.0
		nameplate.pixel_size = 0.005
	var actor: Node3D = cats[id]
	var sprite_id := str(cat.get("sprite", ""))
	if not sprite_id.is_empty() and actor.get_meta("sprite_id", "") != sprite_id:
		actor.set_meta("sprite_id", sprite_id)
		var sprite: Sprite3D = actor.get_node("CatSprite")
		var fallback: MeshInstance3D = actor.get_node("Fallback")
		sprite.set_meta("size", float(cat.get("size", 100)) / 100.0)
		sprite.hide()
		fallback.show()
		sprites.show_sprite(session.server_origin(), sprite_id, sprite, fallback)
	var point := Vector2(float(cat.get("fx", cat.x - 1)), float(cat.get("fy", cat.y - 1)))
	var game_cell := Vector2i(int(cat.x), int(cat.y))
	actor.set_meta("game_cell", game_cell)
	_place_cat(actor, _world_point(point))
	if id == own_id:
		if game_cell != own_cell:
			step_pending_ms = 0
		own_cell = game_cell
		own_position = point
		in_battle = int(cat.get("fm", 1)) == 0
		battle_zone.visible = in_battle
		_follow_camera()
		if ready_to_move:
			_update_travel_hint()

func _process(delta: float) -> void:
	if not ready_to_move:
		return
	move_clock += delta
	if move_clock < 0.055:
		return
	var direction := Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
	if inventory.visible or get_viewport().gui_get_focus_owner() is LineEdit:
		direction = Vector2.ZERO
	else:
		var wasd := Vector2(
			int(Input.is_physical_key_pressed(KEY_D)) - int(Input.is_physical_key_pressed(KEY_A)),
			int(Input.is_physical_key_pressed(KEY_S)) - int(Input.is_physical_key_pressed(KEY_W))
		)
		if wasd != Vector2.ZERO:
			direction = wasd.normalized()
	if in_battle:
		if direction != Vector2.ZERO:
			facing = Vector2i(direction.sign())
			if jump_started_ms == 0 and Time.get_ticks_msec() >= step_pending_ms:
				step_pending_ms = Time.get_ticks_msec() + 220
				session.send_event("move", {"x": facing.x, "y": facing.y,
					"deg": rad_to_deg(Vector2(facing).angle())})
		move_clock = 0.0
		return
	if direction != Vector2.ZERO:
		var destination := own_position + direction * minf(move_clock, 0.1) * 2.0
		if terrain.supports(destination + FOOT) and absf(_world_point(destination).y - _world_point(own_position).y) <= Terrain.LIFT + 0.001:
			own_position = destination
			_place_cat(cats[own_id], _world_point(destination))
			_follow_camera()
			_update_travel_hint()
	if direction != Vector2.ZERO or was_moving:
		_send_free_move(direction == Vector2.ZERO)
	was_moving = direction != Vector2.ZERO
	move_clock = 0.0


func _send_free_move(stop: bool) -> void:
	session.send_event("freemove", {"x": own_position.x, "y": own_position.y,
		"foot": {"dx": FOOT.x, "dy": FOOT.y}, "stop": stop})

func _notification(what: int) -> void:
	if what != NOTIFICATION_APPLICATION_FOCUS_OUT or not ready_to_move:
		return
	if blocking:
		blocking = false
		session.send_event("block", {"on": false})
	if jump_started_ms > 0:
		jump_started_ms = 0
		session.send_event("space", {"on": false, "cancel": true})
