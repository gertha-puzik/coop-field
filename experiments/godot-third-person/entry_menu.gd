extends CanvasLayer

signal enter_requested(location: int)
signal editor_requested
signal cancel_requested
signal settings_requested
signal coat_requested

const Session = preload("res://session.gd")
const FOREST := preload("res://assets/entry-background.jpg")
const PAW := preload("res://assets/entry-emblem.svg")
const GOLD := Color("#f5cf8e")
const TEXT := Color("#fff0e1")
const MUTED := Color("#c7c09b")
const LOCATIONS := [
	["Долина", "●  Онлайн · общая комната", "res://assets/entry-valley.webp"],
	["Грибное святилище", "●  Офлайн · локальная карта", "res://assets/entry-sanctuary.webp"],
]

var selected := 1
var choices: Array[Button] = []
var avatar := SubViewport.new()
var avatar_rig: Node3D
var account := Label.new()
var character := Label.new()
var overlay := Control.new()
var connection := Label.new()
var enter: Button
var cancel: Button
var waiting := false

func _ready() -> void:
	layer = 9
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(overlay)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var background := TextureRect.new()
	background.texture = FOREST
	background.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	background.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	overlay.add_child(background)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var shade := ColorRect.new()
	shade.color = Color("#16191080")
	overlay.add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var editor := _button("Редактор локаций", editor_requested.emit, true)
	overlay.add_child(editor)
	editor.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	editor.offset_left = -106
	editor.offset_right = 106
	editor.offset_top = 14
	editor.offset_bottom = 52
	var controls := HBoxContainer.new()
	overlay.add_child(controls)
	controls.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	controls.offset_left = -161
	controls.offset_right = -15
	controls.offset_top = 14
	for option in [
		["⚙", "Настройки", settings_requested.emit],
		["−", "Свернуть", func() -> void: get_window().mode = Window.MODE_MINIMIZED],
		["×", "Закрыть", func() -> void: get_tree().quit()],
	]:
		var button := _button(option[0], option[2])
		button.tooltip_text = option[1]
		button.custom_minimum_size = Vector2(42, 40)
		controls.add_child(button)

	var center := CenterContainer.new()
	overlay.add_child(center)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.offset_top = 66
	center.offset_bottom = -32
	var contents := VBoxContainer.new()
	contents.add_theme_constant_override("separation", 10)
	center.add_child(contents)
	var logo := VBoxContainer.new()
	logo.alignment = BoxContainer.ALIGNMENT_CENTER
	logo.add_theme_constant_override("separation", 2)
	contents.add_child(logo)
	var mark := TextureRect.new()
	mark.texture = PAW
	mark.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	mark.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	mark.custom_minimum_size = Vector2(0, 52)
	logo.add_child(mark)
	var nameplate := _label("WANDERPAWS", 37, GOLD)
	nameplate.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	logo.add_child(nameplate)
	var title := _label("Выбор локации", 23, TEXT)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	contents.add_child(title)
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 26)
	contents.add_child(columns)
	_build_character(columns)
	var locations := VBoxContainer.new()
	locations.custom_minimum_size.x = 640
	locations.add_theme_constant_override("separation", 13)
	columns.add_child(locations)
	for index in range(LOCATIONS.size()):
		_add_location(locations, index)
	enter = _button("Войти в игру", func() -> void: enter_requested.emit(selected), true)
	enter.custom_minimum_size = Vector2(290, 53)
	enter.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	locations.add_child(enter)
	_style_label(connection, 15, GOLD)
	connection.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	connection.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	locations.add_child(connection)
	cancel = _button("Отменить подключение", cancel_requested.emit)
	cancel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	locations.add_child(cancel)
	_select(selected)
	set_connection("", false)

func _build_character(columns: Container) -> void:
	var panel := PanelContainer.new()
	panel.custom_minimum_size.x = 277
	panel.add_theme_stylebox_override("panel", _box(Color("#292b1dee"), GOLD, 19, 17))
	columns.add_child(panel)
	var card := VBoxContainer.new()
	card.add_theme_constant_override("separation", 4)
	panel.add_child(card)
	_style_label(account, 20, GOLD)
	account.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	card.add_child(account)
	card.add_child(_label("Текущий персонаж", 14, MUTED))
	_style_label(character, 21, TEXT)
	character.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	card.add_child(character)
	var view := SubViewportContainer.new()
	view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	view.stretch = true
	view.custom_minimum_size = Vector2(238, 197)
	view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	card.add_child(view)
	avatar.transparent_bg = true
	avatar.own_world_3d = true
	avatar.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	view.add_child(avatar)
	var holder := WorldEnvironment.new()
	holder.environment = Environment.new()
	holder.environment.background_mode = Environment.BG_COLOR
	holder.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	holder.environment.ambient_light_color = Color("#ffe7d6")
	holder.environment.ambient_light_energy = 0.75
	avatar.add_child(holder)
	var camera := Camera3D.new()
	avatar.add_child(camera)
	camera.fov = 38
	camera.position = Vector3(0.88, 0.53, -0.83)
	camera.look_at(Vector3(0, 0.24, 0))
	camera.current = true
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-42, -40, 0)
	light.light_energy = 1.25
	avatar.add_child(light)
	card.add_child(_button("Редактор окраса", coat_requested.emit))

func _add_location(parent: Container, index: int) -> void:
	var item: Array = LOCATIONS[index]
	var choice := _button("", func() -> void: _select(index))
	choice.custom_minimum_size = Vector2(640, 116)
	parent.add_child(choice)
	choices.append(choice)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 20)
	choice.add_child(row)
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 12
	row.offset_top = 10
	row.offset_right = -20
	row.offset_bottom = -10
	var art := TextureRect.new()
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art.texture = load(item[2])
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	art.custom_minimum_size = Vector2(198, 94)
	row.add_child(art)
	var labels := VBoxContainer.new()
	labels.mouse_filter = Control.MOUSE_FILTER_IGNORE
	labels.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	labels.alignment = BoxContainer.ALIGNMENT_CENTER
	labels.add_theme_constant_override("separation", 5)
	row.add_child(labels)
	labels.add_child(_label(item[0], 25, TEXT))
	labels.add_child(_label(item[1], 15, Color("#b8d787") if index == 0 else MUTED))
	var arrow := _label("›", 34, GOLD)
	arrow.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(arrow)
	choice.tooltip_text = item[0]

func _select(index: int) -> void:
	selected = index
	_refresh_connection()
	for i in range(choices.size()):
		var button := choices[i]
		var border := GOLD if i == selected else Color("#77744b")
		button.add_theme_stylebox_override("normal", _box(Color("#42432bee") if i == selected else Color("#2c2d1eec"), border, 17))
		button.add_theme_stylebox_override("hover", _box(Color("#515137"), border, 17))

func set_connection(message: String, pending: bool) -> void:
	connection.text = message
	waiting = pending
	_refresh_connection()

func _refresh_connection() -> void:
	var online := selected == 0
	connection.visible = online and not connection.text.is_empty()
	enter.disabled = online and waiting
	enter.text = "Подключение…" if enter.disabled else "Войти в игру"
	cancel.visible = online and waiting

func set_open(open: bool) -> void:
	visible = open
	overlay.visible = open
	avatar.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE if open else SubViewport.UPDATE_DISABLED

func refresh_character(model: Node3D) -> void:
	var profile := ConfigFile.new()
	profile.load(OS.get_data_dir().path_join(Session.ACCOUNT_PATH))
	var login := str(profile.get_value("session", "login", ""))
	account.text = str(profile.get_value("session", "display_name", login)) if not login.is_empty() else "Локальный игрок"
	var name_text := str(profile.get_value("session", "character_name", ""))
	character.text = name_text if not name_text.is_empty() else ("Кот" if login.is_empty() else login)
	if is_instance_valid(avatar_rig):
		avatar.remove_child(avatar_rig)
		avatar_rig.queue_free()
	if not is_instance_valid(model):
		return
	var source: Node3D = model.idle_rig if "idle_rig" in model else model
	if "static_rig" in model and is_instance_valid(model.static_rig):
		source = model.static_rig
	avatar_rig = source.duplicate(0) as Node3D
	avatar.add_child(avatar_rig)
	avatar_rig.show()
	if "idle_clip" in model and source == model.idle_rig:
		for animation: AnimationPlayer in avatar_rig.find_children("*", "AnimationPlayer", true, false):
			if animation.has_animation(model.idle_clip):
				animation.play(model.idle_clip)
				break

func _label(value: String, font_size: int, tint: Color) -> Label:
	var label := Label.new()
	label.text = value
	_style_label(label, font_size, tint)
	return label

func _style_label(label: Label, font_size: int, tint: Color) -> void:
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", tint)

func _button(caption: String, action: Callable, primary := false) -> Button:
	var control := Button.new()
	control.text = caption
	control.custom_minimum_size.y = 36
	control.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	control.add_theme_font_size_override("font_size", 19 if primary else 16)
	control.add_theme_color_override("font_color", Color("#282515") if primary else GOLD)
	control.add_theme_color_override("font_hover_color", Color("#282515") if primary else TEXT)
	control.add_theme_stylebox_override("normal", _box(Color("#b7b16e") if primary else Color("#303121ee"), GOLD if primary else Color("#77744b"), 12, 10))
	control.add_theme_stylebox_override("hover", _box(Color("#d5ca88") if primary else Color("#4b4d35"), GOLD, 12, 10))
	control.pressed.connect(action)
	return control

static func _box(bg: Color, border: Color, radius: int, margin := 0) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = border
	style.set_border_width_all(2)
	style.set_corner_radius_all(radius)
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		style.set_content_margin(side, margin)
	return style
