extends CanvasLayer

signal main_visibility_changed(open: bool)
signal workshop_requested
signal editor_requested
signal entry_requested
signal pond_requested
signal center_requested

const StatsHud = preload("res://player_stats_hud.gd")
const CoatEditor = preload("res://coat_editor.gd")
const Player = preload("res://player.gd")
const RESOLUTIONS := [Vector2i(1280, 720), Vector2i(1600, 900), Vector2i(1920, 1080)]
const SETTINGS_PATH := "user://display.cfg"

var player: Player
var stats_hud: StatsHud
var stats_button: Button
var stats_from_menu := false
var room: Node
var atmosphere: Node
var coat_editor := CoatEditor.new()
var admin := VBoxContainer.new()
var admin_status := Label.new()
var pose_picker := FileDialog.new()
var walking_pose := false
var workshop: CanvasLayer
var entry_active := false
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
		room._show_login(not room.connected)
		room._login())
	_button(maps, "Тренировочная поляна · офлайн", func() -> void:
		_resume()
		room._offline(true))
	_button(maps, "Тестовый пруд · офлайн", func() -> void:
		_resume()
		pond_requested.emit())
	_button(maps, "Грибное святилище · офлайн", func() -> void:
		_resume()
		workshop_requested.emit())
	var editor_button := _button(overlay, "Редактор локаций", func() -> void:
		_resume()
		editor_requested.emit())
	editor_button.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	editor_button.offset_left = -110
	editor_button.offset_right = 110
	editor_button.offset_top = 18
	editor_button.offset_bottom = 56
	var editor_style := StyleBoxFlat.new()
	editor_style.bg_color = Color("#e5c997")
	editor_style.set_corner_radius_all(9)
	editor_button.add_theme_stylebox_override("normal", editor_style)
	editor_button.add_theme_color_override("font_color", Color("#352733"))
	main_menu.visibility_changed.connect(func() -> void: editor_button.visible = main_menu.visible)
	main_menu.visibility_changed.connect(func() -> void: map_panel.visible = main_menu.visible)
	var pages := VBoxContainer.new()
	panel.add_child(pages)
	pages.add_child(main_menu)
	pages.add_child(settings)
	pages.add_child(admin)
	stats_hud.build_details(_close_stats)
	pages.add_child(stats_hud.details_page)
	stats_hud.details_page.hide()
	stats_hud.details_requested.connect(_open_stats)
	admin.hide()
	for page in [main_menu, settings]:
		page.add_theme_constant_override("separation", 10)
	_title(main_menu, "Вандерпавс")
	resume_button = _button(main_menu, "Продолжить", _resume)
	screen_button = _button(main_menu, "Настройки экрана", _open_settings)
	stats_button = _button(main_menu, "Характеристики", _open_stats)
	_button(main_menu, "Редактор окраса", _open_coat)
	_button(main_menu, "Админ-панель", _open_admin)
	_button(main_menu, "Выбор локации", func() -> void:
		_resume()
		entry_requested.emit())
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
	_button(settings, "Назад", _back_from_settings)
	add_child(coat_editor)
	coat_editor.closed.connect(func() -> void:
		if entry_active:
			overlay.hide()
		else:
			overlay.show()
			_show_main())
	coat_editor.applied.connect(_apply_coat)
	var saved := CoatEditor.saved_image()
	if saved and not saved.is_empty():
		_apply_coat(CoatEditor.game_texture(saved))
	_build_admin()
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
	if coat_editor.active or (workshop and workshop.active) or (entry_active and not overlay.visible):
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
	elif stats_hud.details_page.visible:
		_close_stats()
	elif settings.visible:
		_back_from_settings()
	elif admin.visible:
		_show_main()
	else:
		_resume()

func _resume() -> void:
	stats_hud.details_page.hide()
	overlay.hide()
	main_visibility_changed.emit(false)
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if player.input_blocked else Input.MOUSE_MODE_CAPTURED

func _show_main() -> void:
	stats_hud.details_page.hide()
	stats_button.visible = player.local_respawn
	settings.hide()
	admin.hide()
	main_menu.show()
	main_visibility_changed.emit(true)
	screen_button.grab_focus()

func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_F3:
		if not entry_active and not overlay.visible and not coat_editor.active and not workshop.active and not player.input_blocked:
			_open_stats()

func _open_stats() -> void:
	if not player.local_respawn:
		return
	stats_from_menu = overlay.visible
	player.jump_requested = false
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	overlay.show()
	main_menu.hide()
	settings.hide()
	admin.hide()
	main_visibility_changed.emit(false)
	stats_hud.details_page.show()

func _close_stats() -> void:
	if stats_from_menu:
		_show_main()
	else:
		_resume()

func _back_from_settings() -> void:
	if entry_active:
		settings.hide()
		overlay.hide()
	else:
		_show_main()

func open_entry_settings() -> void:
	overlay.show()
	_open_settings()

func _open_settings() -> void:
	main_visibility_changed.emit(false)
	main_menu.hide()
	settings.show()
	resolution.grab_focus()

func _open_coat() -> void:
	overlay.hide()
	main_visibility_changed.emit(false)
	coat_editor.open()

func _apply_coat(texture: Texture2D) -> void:
	if player.cat_visual.has_method("set_coat_texture"):
		player.cat_visual.set_coat_texture(texture)

func _build_admin() -> void:
	_title(admin, "Админ-панель")
	var phase := OptionButton.new()
	var weather := OptionButton.new()
	for name_text in ["Утро", "День", "Вечер", "Ночь"]:
		phase.add_item(name_text)
	for name_text in ["Солнечно", "Облачно", "Дождь"]:
		weather.add_item(name_text)
	admin.add_child(phase)
	admin.add_child(weather)
	_button(admin, "Применить время и погоду", func() -> void:
		if room.connected:
			room.session.send_event("atmo", {"dp": ["morning", "day", "evening", "night"][phase.selected],
				"w": ["clear", "cloudy", "rain"][weather.selected]})
			admin_status.text = "Запрос отправлен. Изменение зависит от настроек комнаты."
		else:
			atmosphere.set_preview(phase.selected, weather.selected)
			admin_status.text = "Время и погода применены.")
	_button(admin, "Телепорт в центр локации", func() -> void:
		if room.connected:
			admin_status.text = "Телепорт доступен в локальной игре."
		else:
			center_requested.emit()
			_resume())
	_title(admin, "Персонаж")
	_button(admin, "Загрузить позу покоя · GLB", func() -> void: _open_pose(false))
	_button(admin, "Загрузить позу ходьбы · GLB", func() -> void: _open_pose(true))
	admin_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	admin_status.custom_minimum_size.x = 300
	admin.add_child(admin_status)
	_button(admin, "Назад", _show_main)
	add_child(pose_picker)
	pose_picker.access = FileDialog.ACCESS_FILESYSTEM
	pose_picker.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	pose_picker.filters = PackedStringArray(["*.glb ; Модель Godot"])
	pose_picker.file_selected.connect(func(path: String) -> void:
		var model := player.cat_visual
		admin_status.text = model.replace_pose(path, walking_pose) if model.has_method("replace_pose") else "Модель не поддерживает смену позы.")

func _open_admin() -> void:
	main_visibility_changed.emit(false)
	main_menu.hide()
	settings.hide()
	admin.show()

func _open_pose(for_walk: bool) -> void:
	walking_pose = for_walk
	pose_picker.popup_centered_ratio(0.64)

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
