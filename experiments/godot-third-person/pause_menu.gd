extends CanvasLayer

signal main_visibility_changed(open: bool)
signal workshop_requested

const Player = preload("res://player.gd")
const RESOLUTIONS := [Vector2i(1280, 720), Vector2i(1600, 900), Vector2i(1920, 1080)]
const SETTINGS_PATH := "user://display.cfg"

var player: Player
var room: Node
var workshop: CanvasLayer
var maps := VBoxContainer.new()
var overlay := ColorRect.new()
var main_menu := VBoxContainer.new()
var settings := VBoxContainer.new()
var resolution := OptionButton.new()
var fullscreen := CheckButton.new()
var display_status := Label.new()
var resume_button: Button
var screen_button: Button

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 10
	add_child(overlay)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.color = Color("#151b13bb")
	var center := CenterContainer.new()
	overlay.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var columns := HBoxContainer.new()
	center.add_child(columns)
	columns.add_theme_constant_override("separation", 20)
	var panel := PanelContainer.new()
	columns.add_child(panel)
	panel.custom_minimum_size.x = 365
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#303829")
	style.border_color = Color("#cbb481")
	style.set_border_width_all(1)
	style.set_corner_radius_all(14)
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		style.set_content_margin(side, 25)
	panel.add_theme_stylebox_override("panel", style)
	var map_panel := PanelContainer.new()
	columns.add_child(map_panel)
	map_panel.add_theme_stylebox_override("panel", style)
	map_panel.add_child(maps)
	maps.add_theme_constant_override("separation", 10)
	_title(maps, "Режим игры")
	_button(maps, "Тестовая Долина · онлайн", func() -> void:
		_resume()
		room._show_login(not room.connected))
	_button(maps, "Тренировочная поляна · офлайн", func() -> void:
		_resume()
		room._offline(true))
	_button(maps, "Мастерская 3D · локальная", func() -> void:
		_resume()
		workshop_requested.emit()
		workshop.set_editing(true))
	main_menu.visibility_changed.connect(func() -> void: map_panel.visible = main_menu.visible)
	var pages := VBoxContainer.new()
	panel.add_child(pages)
	pages.add_child(main_menu)
	pages.add_child(settings)
	for page in [main_menu, settings]:
		page.add_theme_constant_override("separation", 10)
	_title(main_menu, "Вандерпавс")
	resume_button = _button(main_menu, "Продолжить", _resume)
	screen_button = _button(main_menu, "Настройки экрана", _open_settings)
	_button(main_menu, "Выйти из игры", func() -> void: get_tree().quit())
	_title(settings, "Настройки экрана")
	var title := Label.new()
	title.text = "Разрешение"
	settings.add_child(title)
	settings.add_child(resolution)
	for size in RESOLUTIONS:
		resolution.add_item("%d × %d" % [size.x, size.y])
	fullscreen.text = "Полноэкранный режим"
	settings.add_child(fullscreen)
	display_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	settings.add_child(display_status)
	resolution.item_selected.connect(func(_index: int) -> void: _save_display())
	fullscreen.toggled.connect(func(_enabled: bool) -> void: _save_display())
	_button(settings, "Назад", _show_main)
	_load_display()
	_apply_display()
	overlay.hide()

func _title(parent: Control, caption: String) -> void:
	var heading := Label.new()
	heading.text = caption
	heading.add_theme_font_size_override("font_size", 26)
	parent.add_child(heading)

func _button(parent: Control, caption: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = caption
	button.custom_minimum_size.y = 38
	parent.add_child(button)
	button.pressed.connect(action)
	return button

func _input(event: InputEvent) -> void:
	if workshop and workshop.active:
		return
	if not event is InputEventKey or event.physical_keycode != KEY_ESCAPE:
		return
	get_viewport().set_input_as_handled()
	if not event.pressed or event.echo:
		return
	if not overlay.visible:
		player.jump_requested = false
		get_tree().paused = true
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		overlay.show()
		_show_main()
		resume_button.grab_focus()
	elif settings.visible:
		_show_main()
	else:
		_resume()

func _resume() -> void:
	overlay.hide()
	main_visibility_changed.emit(false)
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if player.input_blocked else Input.MOUSE_MODE_CAPTURED

func _show_main() -> void:
	settings.hide()
	main_menu.show()
	main_visibility_changed.emit(true)
	screen_button.grab_focus()

func _open_settings() -> void:
	main_visibility_changed.emit(false)
	main_menu.hide()
	settings.show()
	resolution.grab_focus()

func _load_display() -> void:
	var config := ConfigFile.new()
	config.load(SETTINGS_PATH)
	resolution.select(clampi(int(config.get_value("display", "resolution", 0)), 0, RESOLUTIONS.size() - 1))
	fullscreen.set_pressed_no_signal(bool(config.get_value("display", "fullscreen", false)))

func _apply_display() -> void:
	var window := get_window()
	var size: Vector2i = RESOLUTIONS[resolution.selected]
	window.content_scale_size = size
	if DisplayServer.get_name() != "headless":
		window.mode = Window.MODE_FULLSCREEN if fullscreen.button_pressed else Window.MODE_WINDOWED
		if not fullscreen.button_pressed:
			var usable := DisplayServer.screen_get_usable_rect(window.current_screen)
			window.size = size.min(usable.size - Vector2i(0, 64))
			window.position = usable.position + (usable.size - window.size) / 2

func _save_display() -> void:
	_apply_display()
	var config := ConfigFile.new()
	config.set_value("display", "resolution", resolution.selected)
	config.set_value("display", "fullscreen", fullscreen.button_pressed)
	var error := config.save(SETTINGS_PATH)
	display_status.text = "Настройки сохранены" if error == OK else "Не удалось сохранить настройки (%s)" % error_string(error)
