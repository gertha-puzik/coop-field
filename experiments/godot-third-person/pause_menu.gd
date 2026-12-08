extends CanvasLayer

signal main_visibility_changed(open: bool)
signal workshop_requested
signal editor_requested
signal entry_requested
signal valley_requested
signal center_requested
signal server_return_requested

const StatsHud = preload("res://player_stats_hud.gd")
const CoatEditor = preload("res://coat_editor.gd")
const Player = preload("res://player.gd")
const RESOLUTIONS := [Vector2i(1280, 720), Vector2i(1600, 900), Vector2i(1920, 1080)]
const SETTINGS_PATH := "user://display.cfg"

var player: Player
var stats_hud: StatsHud
var stats_button: Button
var action_rail := PanelContainer.new()
var inventory_shortcut: Button
var admin_button: Button
var skills_page := preload("res://skills_hud.gd").new()
var pobeda := CheckButton.new()
var original_font: Font
const FONT_SETTINGS := "Wanderpaws/font.cfg"
const POBEDA := preload("res://assets/pobeda-bold.ttf")
var return_server_button: Button
var stats_from_menu := false
var room: Node
var atmosphere: Node
var coat_editor := CoatEditor.new()
var admin := VBoxContainer.new()
var admin_tabs := TabBar.new()
var admin_world := VBoxContainer.new()
var character_poses := VBoxContainer.new()
var pose_status := Label.new()
var admin_status := Label.new()
var pose_picker := FileDialog.new()
const CatVisual := preload("res://cat.gd")
var selected_pose := CatVisual.Pose.IDLE
var workshop: CanvasLayer
var entry_active := false
var maps := VBoxContainer.new()
const Olive = preload("res://olive_theme.gd")
const BLUR := preload("res://pause_blur.gdshader")
var overlay := Control.new()
var blur := ColorRect.new()
var page_frame := PanelContainer.new()
var tabs: Dictionary = {}
var active_page := ""
var main_menu := VBoxContainer.new()
var menu_rail := PanelContainer.new()
var rail_shade := ColorRect.new()
var settings := VBoxContainer.new()
var controls := VBoxContainer.new()
var resolution := OptionButton.new()
var fullscreen := CheckButton.new()
var water_reflections := CheckButton.new()
var flashes := OptionButton.new()
var weather_quality := OptionButton.new()
var display_status := Label.new()
var resume_button: Button
var screen_button: Button

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 10
	_build_action_rail()
	add_child(overlay)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.theme = Olive.create()
	var capture := BackBufferCopy.new()
	capture.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT
	overlay.add_child(capture)
	var blur_material := ShaderMaterial.new()
	blur_material.shader = BLUR
	blur.material = blur_material
	blur.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(blur)
	blur.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var rail := menu_rail
	rail.add_theme_stylebox_override("panel", Olive.box(Color.TRANSPARENT, Color.TRANSPARENT, 0, 24))
	var fade := ShaderMaterial.new()
	fade.shader = preload("res://pause_rail.gdshader")
	rail_shade.material = fade
	rail_shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(rail_shade)
	rail_shade.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	rail_shade.offset_right = 350
	overlay.add_child(rail)
	rail.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	rail.offset_right = 350
	rail.add_child(main_menu)
	main_menu.add_theme_constant_override("separation", 12)
	var emblem := TextureRect.new()
	emblem.texture = preload("res://assets/entry-emblem.svg")
	emblem.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	emblem.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	emblem.custom_minimum_size.y = 53
	main_menu.add_child(emblem)
	var wordmark := Label.new()
	wordmark.text = "WANDERPAWS"
	wordmark.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	wordmark.add_theme_font_size_override("font_size", 26)
	main_menu.add_child(wordmark)
	_nav("servers", "Список серверов", func() -> void: _page("servers"))
	screen_button = _nav("settings", "Настройки", _open_settings)
	_nav("coat", "Редактор окраса", _open_coat)
	admin_button = _nav("admin", "Админ-панель", _open_admin)
	admin_button.hide()
	room.access_changed.connect(_sync_admin)
	stats_button = _nav("stats", "Характеристики", _open_stats)
	main_menu.add_child(HSeparator.new())
	return_server_button = _button(main_menu, "Вернуться на сервер", server_return_requested.emit)
	return_server_button.hide()
	_button(main_menu, "Выйти в главное меню", func() -> void:
		_resume()
		entry_requested.emit())
	_button(main_menu, "Выйти из игры", func() -> void: get_tree().quit())

	var spacer := Control.new()
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main_menu.add_child(spacer)
	var version := Label.new()
	version.name = "GameVersion"
	version.text = "Версия игры %s" % ProjectSettings.get_setting("application/config/version")
	version.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	version.add_theme_font_size_override("font_size", 16)
	main_menu.add_child(version)

	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.add_child(page_frame)
	page_frame.custom_minimum_size.x = 540
	page_frame.add_theme_stylebox_override("panel", Olive.box(Color("#292b1df5"), Olive.GOLD, 22, 25))
	var pages := VBoxContainer.new()
	page_frame.add_child(pages)
	for page in [maps, settings, admin, controls]:
		pages.add_child(page)
		page.add_theme_constant_override("separation", 10)
	stats_hud.build_details(_close_hud_stats)
	pages.add_child(skills_page)
	skills_page.build(_close_stats)
	stats_hud.server_stats_changed.connect(func() -> void:
		if active_page == "skills":
			skills_page.render(stats_hud.online_stats, room.connected))
	stats_hud.details_requested.connect(_open_stats)
	_title(maps, "Список серверов")
	_location_card("Долина", "Онлайн · общая комната", preload("res://assets/entry-valley.webp"), func() -> void:
		_resume()
		valley_requested.emit())
	_location_card("Грибное святилище", "Онлайн · 3D-клиент", preload("res://assets/entry-sanctuary.webp"), func() -> void:
		_resume()
		workshop_requested.emit())
	var editor_button := _button(overlay, "Редактор локаций", func() -> void:
		_resume()
		editor_requested.emit())
	editor_button.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	editor_button.offset_left = -110
	editor_button.offset_right = 110
	editor_button.offset_top = 16
	editor_button.offset_bottom = 59
	editor_button.add_theme_stylebox_override("normal", Olive.box(Color("#dfc591"), Olive.GOLD))
	editor_button.add_theme_color_override("font_color", Color("#302719"))
	main_menu.visibility_changed.connect(func() -> void: editor_button.visible = main_menu.visible)
	resume_button = _button(overlay, "Esc   Закрыть меню", _resume)
	resume_button.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	resume_button.offset_left = -220
	resume_button.offset_right = -15
	resume_button.offset_top = 16
	resume_button.offset_bottom = 59
	main_menu.visibility_changed.connect(func() -> void: resume_button.visible = main_menu.visible)
	_title(controls, "Управление")
	for instruction in [
		"WASD · движение     Shift · бег     Пробел · прыжок",
		"Мышь · обзор     Колесо · масштаб     Alt · показать курсор",
		"R · сесть / встать     B · инвентарь     T · навыки",
		"F · взять в сумку     G · взять в пасть     Enter · чат",
		"F3 · характеристики     Esc · меню"]:
		var line := Label.new()
		line.text = instruction
		controls.add_child(line)
	_button(controls, "Закрыть", _close_stats)
	_title(settings, "Настройки экрана")
	var title := Label.new()
	title.text = "Разрешение"
	settings.add_child(title)
	settings.add_child(resolution)
	for size in RESOLUTIONS:
		resolution.add_item("%d × %d" % [size.x, size.y])
	fullscreen.text = "Полноэкранный режим"
	settings.add_child(fullscreen)
	water_reflections.text = "Зеркальные отражения воды"
	settings.add_child(water_reflections)
	_title(settings, "Вспышки молний")
	for caption in ["Выключены", "Слабые", "Обычные"]:
		flashes.add_item(caption)
	settings.add_child(flashes)
	_title(settings, "Погодные частицы")
	for caption in ["Выключены", "Низкое", "Высокое"]:
		weather_quality.add_item(caption)
	settings.add_child(weather_quality)
	flashes.item_selected.connect(func(_index: int) -> void: _save_display())
	weather_quality.item_selected.connect(func(_index: int) -> void: _save_display())
	pobeda.text = "Шрифт «Победа»"
	settings.add_child(pobeda)
	original_font = ThemeDB.get_default_theme().default_font
	var font_config := ConfigFile.new()
	font_config.load(OS.get_data_dir().path_join(FONT_SETTINGS))
	pobeda.set_pressed_no_signal(font_config.get_value("font", "pobeda", false))
	_apply_font(pobeda.button_pressed)
	pobeda.toggled.connect(_save_font)
	display_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	settings.add_child(display_status)
	resolution.item_selected.connect(func(_index: int) -> void: _save_display())
	fullscreen.toggled.connect(func(_enabled: bool) -> void: _save_display())
	water_reflections.toggled.connect(func(_enabled: bool) -> void: _save_display())
	_button(settings, "Назад", _back_from_settings)
	add_child(coat_editor)
	coat_editor.closed.connect(func() -> void:
		stats_hud.visible = not entry_active
		if entry_active:
			overlay.hide()
		else:
			overlay.show()
			_show_main())
	coat_editor.applied.connect(_apply_coat)
	_restore_coat()
	_build_admin()
	_load_display()
	_apply_display()
	_page("")
	overlay.hide()

func _title(parent: Control, caption: String) -> void:
	var heading := Label.new()
	heading.text = caption
	heading.add_theme_font_size_override("font_size", 26)
	parent.add_child(heading)

func _button(parent: Control, caption: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = caption
	button.add_theme_stylebox_override("hover", _shine(Color("#595b36"), 0.32))
	button.add_theme_stylebox_override("pressed", _shine(Color("#b9b170"), 0.54))
	button.custom_minimum_size.y = 38
	parent.add_child(button)
	button.pressed.connect(action)
	return button

func _shine(base: Color, intensity: float) -> StyleBoxFlat:
	var style := Olive.box(base, Olive.GOLD)
	style.shadow_color = Color(0.92, 0.79, 0.38, intensity)
	style.shadow_size = 7 if intensity < 0.45 else 11
	return style

func _nav(id: String, caption: String, action: Callable) -> Button:
	var button := _button(main_menu, caption, action)
	button.custom_minimum_size.y = 52
	button.alignment = HORIZONTAL_ALIGNMENT_CENTER
	tabs[id] = button
	return button

func _build_action_rail() -> void:
	action_rail.theme = Olive.create()
	add_child(action_rail)
	action_rail.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
	action_rail.offset_left = -76
	action_rail.offset_right = -16
	action_rail.offset_top = -86
	action_rail.offset_bottom = 86
	action_rail.add_theme_stylebox_override("panel", Olive.box(Color("#282b1eee"), Olive.GOLD, 21, 7))
	var buttons := VBoxContainer.new()
	buttons.add_theme_constant_override("separation", 6)
	action_rail.add_child(buttons)
	_rail_button(buttons, preload("res://assets/rail-settings.svg"), "Управление", func() -> void: _open_details("controls"))
	inventory_shortcut = _rail_button(buttons, preload("res://assets/rail-bag.svg"), "Инвентарь [B]", func() -> void: room.inventory.toggle(true))
	_rail_button(buttons, preload("res://assets/rail-skills.svg"), "Навыки [T]", _open_skills)
	action_rail.hide()

func _rail_button(parent: Container, glyph: Texture2D, label: String, action: Callable) -> Button:
	var button := Button.new()
	button.icon = glyph
	button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	button.tooltip_text = label
	button.custom_minimum_size = Vector2(44, 44)
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.pressed.connect(action)
	parent.add_child(button)
	return button

func _open_main() -> void:
	player.jump_requested = false
	_pause_controls()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	overlay.show()
	_show_main()
	resume_button.grab_focus()

func _page(id: String) -> void:
	active_page = id
	var standalone := id in ["skills", "controls"]
	menu_rail.visible = not standalone
	rail_shade.visible = not standalone
	main_menu.visible = not standalone
	controls.visible = id == "controls"
	page_frame.visible = not id.is_empty()
	maps.visible = id == "servers"
	settings.visible = id == "settings"
	admin.visible = id == "admin"
	skills_page.visible = id == "skills"
	for key: String in tabs:
		var button: Button = tabs[key]
		button.add_theme_stylebox_override("normal", Olive.box(Color("#a3965a") if key == id else Color("#323321"), Olive.GOLD if key == id else Olive.BORDER))
		button.add_theme_color_override("font_color", Color("#231f13") if key == id else Olive.GOLD)

func _location_card(title: String, subtitle: String, texture: Texture2D, action: Callable) -> void:
	var button := _button(maps, "", action)
	button.custom_minimum_size.y = 82
	button.tooltip_text = title
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 16)
	button.add_child(row)
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 8
	row.offset_right = -8
	row.offset_top = 7
	row.offset_bottom = -7
	var image := TextureRect.new()
	image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	image.texture = texture
	image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	image.custom_minimum_size.x = 160
	row.add_child(image)
	var labels := VBoxContainer.new()
	labels.mouse_filter = Control.MOUSE_FILTER_IGNORE
	labels.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(labels)
	for caption in [title, subtitle]:
		var label := Label.new()
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.text = caption
		label.add_theme_font_size_override("font_size", 21 if caption == title else 15)
		labels.add_child(label)

func _input(event: InputEvent) -> void:
	if coat_editor.active or (workshop and workshop.active) or (entry_active and not overlay.visible):
		return
	if not event is InputEventKey or event.physical_keycode != KEY_ESCAPE:
		return
	get_viewport().set_input_as_handled()
	if not event.pressed or event.echo:
		return
	if stats_hud.effects_hud.close_popup():
		return
	if stats_hud.details_page.visible:
		_close_hud_stats()
		return
	if not overlay.visible and room.connected and room.inventory.panel.visible:
		room.inventory.toggle(false)
		return
	if not overlay.visible:
		_open_main()
	elif entry_active:
		_back_from_settings()
	else:
		_resume()

func _pause_controls() -> void:
	room.menu_open = true
	room._update_input()
	get_tree().paused = not room.connected

func _resume() -> void:
	stats_hud.set_details_open(false)
	overlay.hide()
	main_visibility_changed.emit(false)
	get_tree().paused = false
	room.menu_open = false
	room._update_input()

func _show_main() -> void:
	_page("")
	main_menu.show()
	blur.show()
	main_visibility_changed.emit(false)

func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode in [KEY_F3, KEY_T]:
		if event.physical_keycode == KEY_F3 and stats_hud.details_page.visible:
			_close_hud_stats()
			get_viewport().set_input_as_handled()
			return
		if event.physical_keycode == KEY_T and overlay.visible and active_page == "skills":
			_close_stats()
			get_viewport().set_input_as_handled()
			return
		if not entry_active and not overlay.visible and not coat_editor.active and not workshop.active and not player.input_blocked:
			if event.physical_keycode == KEY_T:
				_open_skills()
				get_viewport().set_input_as_handled()
			else:
				_open_stats()

func _open_skills() -> void:
	if not _open_details("skills"):
		return
	skills_page.render(stats_hud.online_stats, room.connected)

func _open_stats() -> void:
	if stats_hud.details_page.visible:
		_close_hud_stats()
		return
	if entry_active or workshop.active or coat_editor.active or room.inventory.panel.visible:
		return
	if overlay.visible:
		_resume()
	player.jump_requested = false
	room.menu_open = true
	room._update_input()
	stats_hud.set_details_open(true)

func _close_hud_stats() -> void:
	stats_hud.set_details_open(false)
	room.menu_open = false
	room._update_input()

func _open_details(page: String) -> bool:
	if entry_active or workshop.active or coat_editor.active or (room.connected and room.inventory.panel.visible):
		return false
	stats_from_menu = overlay.visible
	player.jump_requested = false
	_pause_controls()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	overlay.show()
	_page(page)
	blur.show()
	main_visibility_changed.emit(false)
	return true

func _close_stats() -> void:
	if stats_from_menu:
		_show_main()
	else:
		_resume()

func _back_from_settings() -> void:
	if entry_active:
		_page("")
		overlay.hide()
	else:
		_show_main()

func open_entry_settings() -> void:
	main_menu.hide()
	blur.hide()
	overlay.show()
	_open_settings()

func _open_settings() -> void:
	main_visibility_changed.emit(false)
	_page("settings")
	resolution.grab_focus()

func _open_coat() -> void:
	stats_hud.hide()
	overlay.hide()
	main_visibility_changed.emit(false)
	coat_editor.open(player.cat_visual)

func _restore_coat() -> void:
	var model := player.cat_visual
	if model.has_method("coat_save_path"):
		var saved := CoatEditor.saved_image(model.coat_save_path())
		_apply_coat(CoatEditor.game_texture(saved) if saved and not saved.is_empty() else null)

func _apply_coat(texture: Texture2D) -> void:
	if player.cat_visual.has_method("set_coat_texture"):
		player.cat_visual.set_coat_texture(texture)

func _build_admin() -> void:
	_title(admin, "Админ-панель")
	admin.add_child(admin_tabs)
	admin_tabs.add_theme_stylebox_override("tab_selected", Olive.box(Color("#69643c"), Olive.GOLD, 10, 10))
	admin_tabs.add_theme_stylebox_override("tab_unselected", Olive.box(Color("#343522"), Olive.BORDER, 10, 10))
	admin_tabs.add_theme_stylebox_override("tab_hovered", Olive.box(Color("#525033"), Olive.GOLD, 10, 10))
	for state in ["font_selected_color", "font_unselected_color", "font_hovered_color"]:
		admin_tabs.add_theme_color_override(state, Olive.GOLD)
	admin_tabs.add_tab("Мир")
	admin_tabs.add_tab("Персонаж")
	admin_tabs.tab_changed.connect(_admin_section)
	admin.add_child(admin_world)
	admin.add_child(character_poses)
	for section in [admin_world, character_poses]:
		section.add_theme_constant_override("separation", 10)
	var phase := OptionButton.new()
	var weather := OptionButton.new()
	for name_text in ["Утро", "День", "Вечер", "Ночь"]:
		phase.add_item(name_text)
	for name_text in ["Солнечно", "Облачно", "Дождь"]:
		weather.add_item(name_text)
	admin_world.add_child(phase)
	admin_world.add_child(weather)
	_button(admin_world, "Применить время и погоду", func() -> void:
		if room.connected:
			room.session.send_event("atmo", {"dp": ["morning", "day", "evening", "night"][phase.selected],
				"w": ["clear", "cloudy", "rain"][weather.selected]})
			admin_status.text = "Запрос отправлен. Изменение зависит от настроек комнаты."
		else:
			atmosphere.set_preview(phase.selected, weather.selected)
			admin_status.text = "Время и погода применены.")
	_button(admin_world, "Телепорт в центр локации", func() -> void:
		if room.connected:
			admin_status.text = "Телепорт доступен в локальной игре."
		else:
			center_requested.emit()
			_resume())
	admin_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	admin_status.custom_minimum_size.x = 300
	admin_world.add_child(admin_status)
	_build_character_poses()
	_button(admin, "Назад", _show_main)
	_admin_section(0)

func _admin_section(index: int) -> void:
	admin_world.visible = index == 0
	character_poses.visible = index == 1

func _build_character_poses() -> void:
	_button(character_poses, "Загрузить статичную модель · GLB", func() -> void: _open_pose(CatVisual.Pose.STATIC))
	_button(character_poses, "Загрузить позу покоя · GLB", func() -> void: _open_pose(CatVisual.Pose.IDLE))
	_button(character_poses, "Загрузить позу ходьбы · GLB", func() -> void: _open_pose(CatVisual.Pose.WALK))
	_button(character_poses, "Загрузить анимацию бега · GLB", func() -> void: _open_pose(CatVisual.Pose.RUN))
	_button(character_poses, "Загрузить анимацию сидения · GLB", func() -> void: _open_pose(CatVisual.Pose.SIT))
	_button(character_poses, "Плавание в движении · GLB", func() -> void: _open_pose(CatVisual.Pose.SWIM))
	_button(character_poses, "Плавание на месте · GLB", func() -> void: _open_pose(CatVisual.Pose.SWIM_IDLE))
	pose_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	pose_status.custom_minimum_size.x = 300
	character_poses.add_child(pose_status)
	add_child(pose_picker)
	pose_picker.access = FileDialog.ACCESS_FILESYSTEM
	pose_picker.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	pose_picker.filters = PackedStringArray(["*.glb ; Модель или анимация GLB"])
	pose_picker.file_selected.connect(func(path: String) -> void:
		var model := player.cat_visual
		pose_status.text = model.import_pose(path, selected_pose) if model.has_method("import_pose") else "Модель не поддерживает смену позы."
		_restore_coat())

func _sync_admin() -> void:
	admin_button.visible = room.can_open_admin
	if not room.can_open_admin and active_page == "admin":
		_show_main()

func _open_admin() -> void:
	if not room.can_open_admin:
		return
	main_visibility_changed.emit(false)
	_page("admin")

func _open_pose(pose: CatVisual.Pose) -> void:
	selected_pose = pose
	pose_picker.popup_centered_ratio(0.64)

func _load_display() -> void:
	var config := ConfigFile.new()
	config.load(SETTINGS_PATH)
	resolution.select(clampi(int(config.get_value("display", "resolution", RESOLUTIONS.size() - 1)), 0, RESOLUTIONS.size() - 1))
	fullscreen.set_pressed_no_signal(bool(config.get_value("display", "fullscreen", false)))
	water_reflections.set_pressed_no_signal(bool(config.get_value("display", "water_reflections", true)))
	flashes.select(clampi(int(config.get_value("display", "lightning", 2)), 0, 2))
	weather_quality.select(clampi(int(config.get_value("display", "weather_quality", 1)), 0, 2))
	_apply_weather_display()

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

func _apply_weather_display() -> void:
	if is_instance_valid(atmosphere):
		atmosphere.effects.intensity = [0.0, 0.33, 0.75][flashes.selected]
		atmosphere.effects.quality = weather_quality.selected

func _save_display() -> void:
	_apply_display()
	var config := ConfigFile.new()
	config.set_value("display", "resolution", resolution.selected)
	config.set_value("display", "fullscreen", fullscreen.button_pressed)
	config.set_value("display", "water_reflections", water_reflections.button_pressed)
	config.set_value("display", "lightning", flashes.selected)
	config.set_value("display", "weather_quality", weather_quality.selected)
	_apply_weather_display()
	var error := config.save(SETTINGS_PATH)
	display_status.text = "Настройки сохранены" if error == OK else "Не удалось сохранить настройки (%s)" % error_string(error)

func _apply_font(enabled: bool) -> void:
	var active_font := original_font
	if enabled:
		var pobeda_font: Font = POBEDA.duplicate()
		pobeda_font.fallbacks = [original_font] if original_font else []
		active_font = pobeda_font
	ThemeDB.get_default_theme().default_font = active_font
	room.inventory.set_pobeda_enabled(enabled)

func _save_font(enabled: bool) -> void:
	_apply_font(enabled)
	var path := OS.get_data_dir().path_join(FONT_SETTINGS)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var config := ConfigFile.new()
	config.set_value("font", "pobeda", enabled)
	config.save(path)
