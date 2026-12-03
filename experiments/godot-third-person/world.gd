extends Node3D

const Player = preload("res://player.gd")
const JumpCourse = preload("res://jump_course.gd")
const PauseMenu = preload("res://pause_menu.gd")
const Atmosphere = preload("res://atmosphere.gd")

@export var player_model: PackedScene

func _ready() -> void:
	var course := JumpCourse.new()
	course.name = "JumpCourse"
	add_child(course)
	var player := Player.new()
	player.name = "CatPlayer"
	player.player_model = player_model
	player.position = course.build()
	add_child(player)
	var atmosphere := Atmosphere.new()
	atmosphere.name = "Atmosphere"
	atmosphere.player = player
	add_child(atmosphere)
	_hud(atmosphere.label)
	var pause_menu := PauseMenu.new()
	pause_menu.player = player
	add_child(pause_menu)

func _hud(weather_label: Label) -> void:
	var overlay := CanvasLayer.new()
	add_child(overlay)
	var panel := PanelContainer.new()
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
	text.text = "Тренировочная поляна · WASD и Q/E/Z/X · Пробел — прыжок\nМышь — обзор · Alt — сохранить направление · R — к началу\nF6 — время суток · F7 — погода · Esc — меню"
	text.add_theme_font_size_override("font_size", 16)
	var column := VBoxContainer.new()
	panel.add_child(column)
	column.add_child(text)
	column.add_child(weather_label)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
