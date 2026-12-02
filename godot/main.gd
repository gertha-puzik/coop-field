extends Node3D

const Session = preload("res://session.gd")
const Sprites = preload("res://sprites.gd")
const LIFT := 0.32

var session := Session.new()
var sprites := Sprites.new()
var terrain := Node3D.new()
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
var dimensions := Vector2.ZERO
var levels: Dictionary = {}
var ground: Dictionary = {}
var ready_to_move := false
var move_clock := 0.0
var was_moving := false

func _ready() -> void:
	add_child(sprites)
	add_child(terrain)
	add_child(actors)
	add_child(camera)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.current = true
	add_child(session)
	session.received.connect(_on_frame)
	session.status_changed.connect(func(message: String) -> void:
		ready_to_move = false
		status.text = message
	)
	_build_ui()

func _build_ui() -> void:
	var overlay := CanvasLayer.new()
	add_child(overlay)
	var panel := PanelContainer.new()
	overlay.add_child(panel)
	panel.position = Vector2(16, 16)
	var row := HBoxContainer.new()
	panel.add_child(row)
	var address := LineEdit.new()
	address.text = "https://phainonsmilk.ru" if OS.has_feature("template") else "http://127.0.0.1:3780"
	address.custom_minimum_size.x = 210
	row.add_child(address)
	var login_name := LineEdit.new()
	login_name.placeholder_text = "Логин"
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
	row.add_child(status)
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
			_draw_map(payload.map)
			for actor in actors.get_children():
				actors.remove_child(actor)
				actor.queue_free()
			cats.clear()
			for cat in payload.get("cats", []):
				_sync_cat(cat)
			ready_to_move = cats.has(own_id)
			chat_panel.visible = ready_to_move
			chat_log.clear()
			status.text = "%s · стрелки для ходьбы" % payload.get("location", {}).get("name", "Элизия")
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
				cats[id].position = _world_point(Vector2(payload.x, payload.y))
		"chat":
			_append_chat(payload)
		"chatlog":
			for entry in payload:
				_append_chat(entry)
		"noplace", "info":
			status.text = str(payload.get("reason", "") if payload is Dictionary else payload)

func _draw_map(map: Dictionary) -> void:
	for tile in terrain.get_children():
		terrain.remove_child(tile)
		tile.queue_free()
	dimensions = Vector2(map.cols, map.rows)
	levels = map.get("elev", {}).duplicate()
	var stone_cells: Dictionary = {}
	for object in map.get("objects", []):
		if object.get("kind") == "stone":
			var key := "%d,%d" % [int(object.get("c", -1)), int(object.get("r", -1))]
			levels[key] = maxf(float(levels.get(key, 0)), 1.0)
			stone_cells[key] = true
	var colors := {
		"green": _material(Color("#61784d")),
		"cells": _material(Color("#a08b53")),
		"stone": _material(Color("#92918a")),
	}
	ground.clear()
	for zone in map.get("zones", []):
		for row in range(int(zone.r0), int(zone.r1) + 1):
			for column in range(int(zone.c0), int(zone.c1) + 1):
				ground[Vector2i(column, row)] = zone.kind
	for cell: Vector2i in ground:
		var key := "%d,%d" % [cell.x, cell.y]
		var height := float(levels.get(key, 0)) * LIFT
		var tile := MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size = Vector3(0.995, height + 0.15, 0.995)
		tile.mesh = mesh
		tile.material_override = colors["stone" if stone_cells.has(key) else ground[cell]]
		terrain.add_child(tile)
		tile.position = Vector3(cell.x + 0.5, (height - 0.15) / 2.0, cell.y + 0.5)
	var center := Vector3(dimensions.x / 2.0, 0.0, dimensions.y / 2.0)
	camera.position = center + Vector3(0, 16, 16)
	camera.look_at(center)
	camera.size = maxf(dimensions.x * 0.72, dimensions.y + 4.0)

func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = color
	return material

func _world_point(point: Vector2) -> Vector3:
	var foot := point + Vector2(0.45, 0.95)
	var key := "%d,%d" % [floori(foot.x), floori(foot.y)]
	return Vector3(foot.x, float(levels.get(key, 0)) * LIFT, foot.y)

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
		sprite.hide()
		actor.add_child(sprite)
		var nameplate := Label3D.new()
		nameplate.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		nameplate.text = str(cat.get("login", ""))
		actor.add_child(nameplate)
		nameplate.position.y = 0.95
	var actor: Node3D = cats[id]
	var sprite_id := str(cat.get("sprite", ""))
	if not sprite_id.is_empty() and actor.get_meta("sprite_id", "") != sprite_id:
		actor.set_meta("sprite_id", sprite_id)
		var sprite: Sprite3D = actor.get_node("CatSprite")
		var fallback: MeshInstance3D = actor.get_node("Fallback")
		sprite.hide()
		fallback.show()
		sprites.show_sprite(session.server_origin(), sprite_id, sprite, fallback)
	var point := Vector2(float(cat.get("fx", cat.x - 1)), float(cat.get("fy", cat.y - 1)))
	cats[id].position = _world_point(point)
	if id == own_id:
		own_position = point

func _process(delta: float) -> void:
	if not ready_to_move:
		return
	move_clock += delta
	if move_clock < 0.055:
		return
	var direction := Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
	if get_viewport().gui_get_focus_owner() is LineEdit:
		direction = Vector2.ZERO
	if direction != Vector2.ZERO:
		var destination := (own_position + direction * minf(move_clock, 0.1) * 2.0).clamp(Vector2.ZERO, dimensions - Vector2.ONE)
		var foot := destination + Vector2(0.45, 0.95)
		var supported := ground.has(Vector2i(floori(foot.x), floori(foot.y)))
		if supported and absf(_world_point(destination).y - _world_point(own_position).y) <= LIFT + 0.001:
			own_position = destination
			cats[own_id].position = _world_point(destination)
	if direction != Vector2.ZERO or was_moving:
		session.send_event("freemove", {"x": own_position.x, "y": own_position.y,
			"foot": {"dx": 0.45, "dy": 0.95}, "stop": direction == Vector2.ZERO})
	was_moving = direction != Vector2.ZERO
	move_clock = 0.0
