extends Node3D

const Player = preload("res://player.gd")
const JumpCourse = preload("res://jump_course.gd")
const PauseMenu = preload("res://pause_menu.gd")
const Atmosphere = preload("res://atmosphere.gd")

const Valley = preload("res://valley.gd")
const Room = preload("res://room.gd")
const Workshop = preload("res://workshop.gd")
const WeatherHud = preload("res://weather_hud.gd")

@export var player_model: PackedScene

var terrain: Node3D
var player := Player.new()
var atmosphere := Atmosphere.new()
var room := Room.new()
var workshop := Workshop.new()
var in_workshop := false
var workshop_spawn := Vector3.ZERO
var location := Label.new()
var hud := PanelContainer.new()
var weather_hud := WeatherHud.new()

func _ready() -> void:
	get_window().title = "Wanderpaws"
	Input.set_custom_mouse_cursor(preload("res://assets/paw-cursor.svg"), Input.CURSOR_ARROW, Vector2(10, 12))
	Input.set_custom_mouse_cursor(preload("res://assets/paw-cursor.svg"), Input.CURSOR_POINTING_HAND, Vector2(10, 12))
	player.name = "CatPlayer"
	player.player_model = player_model
	player.spawn_yaw = PI
	add_child(player)
	atmosphere.name = "Atmosphere"
	atmosphere.player = player
	add_child(atmosphere)
	_hud(atmosphere.label)
	var weather_layer := CanvasLayer.new()
	weather_layer.layer = 2
	add_child(weather_layer)
	weather_hud.atmosphere = atmosphere
	weather_layer.add_child(weather_hud)
	room.name = "Room"
	room.player = player
	room.atmosphere = atmosphere
	room.offline_requested.connect(_offline)
	room.map_received.connect(_online)
	add_child(room)
	workshop.layout_changed.connect(_rebuild_workshop)
	workshop.editing_changed.connect(_editing_changed)
	add_child(workshop)
	_offline(false)
	var pause_menu := PauseMenu.new()
	pause_menu.player = player
	pause_menu.room = room
	pause_menu.atmosphere = atmosphere
	pause_menu.center_requested.connect(_teleport_center)
	pause_menu.workshop = workshop
	pause_menu.workshop_requested.connect(_open_workshop)
	pause_menu.main_visibility_changed.connect(func(open: bool) -> void: hud.visible = open)
	add_child(pause_menu)
	room._show_login(true)
	room._login()

func _exit_tree() -> void:
	Input.set_custom_mouse_cursor(null, Input.CURSOR_ARROW)
	Input.set_custom_mouse_cursor(null, Input.CURSOR_POINTING_HAND)

func _replace_map(next: Node3D) -> void:
	if terrain:
		remove_child(terrain)
		terrain.queue_free()
	terrain = next
	add_child(terrain)

func _offline(course: bool) -> void:
	atmosphere.set_workshop_style({})
	in_workshop = false
	if course:
		var practice := JumpCourse.new()
		practice.name = "JumpCourse"
		_replace_map(practice)
		player.spawn_yaw = 0
		player.terrain_step = 0.0
		player.relocate(practice.build(), true)
		room.terrain = null
		location.text = "Тренировочная поляна · офлайн"
		weather_hud.set_place("Тренировочная поляна")
	else:
		var valley := Valley.new()
		_replace_map(valley)
		player.spawn_yaw = PI
		player.terrain_step = Valley.LIFT
		player.relocate(valley.build(), true)
		room.terrain = valley
		location.text = "Долина · офлайн"
		weather_hud.set_place("Долина")

func _online(map: Dictionary, caption: String) -> void:
	atmosphere.set_workshop_style({})
	in_workshop = false
	var valley := Valley.new()
	_replace_map(valley)
	player.terrain_step = Valley.LIFT
	player.relocate(valley.build(map), false)
	room.terrain = valley
	location.text = caption + " · общая комната"
	weather_hud.set_place(caption)

func _open_workshop() -> void:
	room._offline(true)
	in_workshop = true
	_rebuild_workshop(workshop.layout)
	_editing_changed(false)

func _rebuild_workshop(layout: Dictionary) -> void:
	var valley := Valley.new()
	_replace_map(valley)
	valley.decorative_assets = true
	workshop_spawn = valley.build(layout)
	workshop.terrain = valley
	atmosphere.set_workshop_style(layout.get("environment", {}))
	player.terrain_step = Valley.LIFT
	location.text = "Мастерская 3D · локальная карта"
	weather_hud.set_place("Мастерская 3D")

func _editing_changed(enabled: bool) -> void:
	weather_hud.visible = not enabled
	player.input_blocked = enabled
	player.set_physics_process(not enabled)
	room.set_process_unhandled_input(not enabled)
	room.set_process_input(not enabled)
	if not enabled:
		player.camera.make_current()
		player.relocate(workshop_spawn, true)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if enabled else Input.MOUSE_MODE_CAPTURED

func _unhandled_key_input(event: InputEvent) -> void:
	if in_workshop and not workshop.active and event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_F8:
		workshop.set_editing(true)
		get_viewport().set_input_as_handled()

func _teleport_center() -> void:
	var point := Vector3(0, 0.05, 0)
	if terrain is Valley:
		var center := Vector2(terrain.cols, terrain.rows) * 0.5
		var nearest := INF
		for row in range(terrain.rows):
			for column in range(terrain.cols):
				var cell := Vector2(column + 0.5, row + 0.5)
				var distance := center.distance_squared_to(cell)
				if distance < nearest and terrain.supports(cell):
					nearest = distance
					point = terrain.position_at(cell)
	player.relocate(point, true)

func _hud(weather_label: Label) -> void:
	var overlay := CanvasLayer.new()
	overlay.layer = 11
	add_child(overlay)
	var panel := hud
	panel.hide()
	panel.position = Vector2(18, 18)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var background := StyleBoxFlat.new()
	background.bg_color = Color("#172922dd")
	background.set_corner_radius_all(12)
	background.content_margin_left = 16
	background.content_margin_right = 16
	background.content_margin_top = 12
	background.content_margin_bottom = 12
	panel.add_theme_stylebox_override("panel", background)
	overlay.add_child(panel)
	var text := Label.new()
	text.text = "WASD и Q/E/Z/X · Пробел — прыжок\nМышь — обзор · Alt — сохранить направление · R — к началу\nКолесо — масштаб · Enter — чат · Esc — меню"
	text.add_theme_font_size_override("font_size", 16)
	var column := VBoxContainer.new()
	panel.add_child(column)
	column.add_child(location)
	column.add_child(text)
	column.add_child(weather_label)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
