extends CanvasLayer

signal weather_test(lightning: bool)

signal environment_changed(style: Dictionary, restart_clock: bool)
signal layout_changed(layout: Dictionary)
signal editing_changed(enabled: bool)
signal server_return_requested

const PerformanceTools := preload("res://workshop_performance.gd")
const EnvironmentTools := preload("res://workshop_environment.gd")
const StageThree := preload("res://workshop_stage_three.gd")
const Physics := preload("res://workshop_physics.gd")
const ZONE_TOOL := 27
const Packs = preload("res://workshop_packs.gd")
const Preview = preload("res://kit_preview.gd")
const Kit = preload("res://kit_catalog.gd")
const TerrainPreview = preload("res://terrain_preview.gd")
const Sculpt = preload("res://terrain_sculpt.gd")
const ScatterWindow := preload("res://scatter_window.gd")
const ScatterBrush = preload("res://scatter_brush.gd")
const GrassBrush := preload("res://grass_brush.gd")
const SurfaceBrush = preload("res://surface_brush.gd")
const WATER_LEVEL := 24
const CAVE := 25
const ARCH := 26
const FIREFLIES := 29
const TRAIL := 30
var trail_erase := CheckButton.new()
const Olive = preload("res://olive_theme.gd")
const Valley = preload("res://valley.gd")
const SAVE_PATH := "user://workshop-map.json"
const WIDTH := 26
const MAX_SIZE := 56
const MIN_SIZE := 8
const MAX_OBJECTS := 4096
const SANCTUARY_PATH := "res://assets/sanctuary.json"
const HEIGHT := 20
const WATER_LASSO := 14
const TOOLS := ["Дерево", "Камень", "Растение", "Переместить", "Удалить", "Поднять землю", "Опустить землю", "Вода", "Убрать воду", "Точка появления", "Пучок травы", "Нарисовать тропу", "Вернуть траву", "Изменить размер и поворот", "Вода · лассо", "Насыпь", "Выемка", "Сгладить", "Выровнять", "Скальный уступ", "Scatter Brush", "Шум", "Установить высоту", "Кисть поверхностей", "Уровень водоёма", "Пещера", "Каменный навес", "Разместить зону", "Кисть травы", "Светлячки", "Тропа"]

var stage_three := StageThree.new()
var layout: Dictionary
var map_title := Label.new()
var width_input := SpinBox.new()
var height_input := SpinBox.new()
var resize_confirm := ConfirmationDialog.new()
var clear_confirm := ConfirmationDialog.new()
var transform_slider_dragging := false
var pending_size := Vector2i.ZERO
var category_buttons: Array[Button] = []
var undo: Array[Dictionary] = []
var redo: Array[Dictionary] = []
var recovery_clock := Timer.new()
var restore_button: Button
const RECOVERY_PATH := "user://workshop-autosave.json"
const AXIS_COLORS := [Color("#ff766e"), Color("#8ed771"), Color("#81aaff")]
var active_axis := -1
var axis_origin := Vector3.ZERO
var axis_mouse := Vector2.ZERO
var axis_screen := Vector2.ZERO
var metres_per_pixel := 0.0
var camera_distance := 48.0
var camera_speed := SpinBox.new()
var hidden_layers := {}
var panel := Control.new()
var palette := GridContainer.new()
var object_scroll := ScrollContainer.new()
var category := OptionButton.new()
var search := LineEdit.new()
var selected_model := "CommonTree_1"
var dialog := FileDialog.new()
var importing := false
var importing_pack := false
var performance_tools := PerformanceTools.new()
var environment_tools := EnvironmentTools.new()
var environment_panel := VBoxContainer.new()
var environment_inputs: Dictionary = {}
var mode := OptionButton.new()
var angle := SpinBox.new()
var pitch_angle := SpinBox.new()
var roll_angle := SpinBox.new()
var rotation_panel := VBoxContainer.new()
var scale_box := SpinBox.new()
var note := Label.new()
var water_depth := SpinBox.new()
var water_controls := VBoxContainer.new()
var water_lasso_controls := VBoxContainer.new()
var water_level_controls := VBoxContainer.new()
var water_erase := CheckButton.new()
var lasso_overlay := Control.new()
var lasso_points := PackedVector2Array()
var lasso_screen := PackedVector2Array()
var lasso_active := false
var sculpt_controls := VBoxContainer.new()
var cliff_controls := VBoxContainer.new()
var brush_radius := SpinBox.new()
var brush_strength := SpinBox.new()
var brush_softness := SpinBox.new()
var brush_speed := SpinBox.new()
var absolute_height := SpinBox.new()
var grass_controls := VBoxContainer.new()
var grass_color := ColorPickerButton.new()
var grass_slope := SpinBox.new()
var grass_height := SpinBox.new()
var grass_density := SpinBox.new()
var grass_erase := CheckButton.new()
var surface_channel := OptionButton.new()
var auto_stone := CheckButton.new()
var water_level := SpinBox.new()
var scatter := ScatterBrush.new()
var scatter_window := ScatterWindow.new()
var scatter_button := Button.new()
var scatter_items: Array = []
var scatter_preview: Array = []
var scatter_last := Vector2.INF
var cliff_width := SpinBox.new()
var cliff_height := SpinBox.new()
var terrain_cursor := Vector2.INF
var stroke_active := false
var stroke_samples := {}
var stroke_field := ""
var stroke_grass_erasures := {}
var grass_preview_elapsed := 0.0
var stroke_point := Vector2.INF
var stroke_previous := Vector2.INF
var stroke_level := 0.0
var stroke_changed := false
var camera := Camera3D.new()
var active := false
var selected_index := -1
var selected_indices: Array[int] = []
var locked_layers := {}
var layer_controls := {}
var selection_shapes: Array[Dictionary] = []
var movement_origins := {}
var dragging := false
var drag_start := Vector2.ZERO
var drag_offset := Vector2.ZERO
var selected_node: Node3D

var position_fields: Array[SpinBox] = []
var position_panel := VBoxContainer.new()
var terrain: Node3D
var orbit_center := Vector3(WIDTH * Valley.CELL * 0.5, 0, HEIGHT * Valley.CELL * 0.5)
var orbit_yaw := 0.0
var orbit_pitch := -PI / 2.0
var syncing_properties := false
var preview_queue: Array = []
var reverse_library := false

func _ready() -> void:
	layer = 8
	layout = _load_layout()
	_normalize_ids(layout)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	camera.size = _map_size().y * Valley.CELL * 1.7
	orbit_center = Vector3(_map_size().x, 0, _map_size().y) * Valley.CELL * 0.5
	camera.h_offset = 3.5
	camera.v_offset = -5.8
	camera.environment = Environment.new()
	camera.environment.background_mode = Environment.BG_COLOR
	camera.environment.background_color = Color("#22271b")
	camera.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	camera.environment.ambient_light_color = Color("#e0e7f1")
	camera.environment.ambient_light_energy = 0.62
	_orbit()
	add_child(camera)
	add_child(lasso_overlay)
	lasso_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lasso_overlay.draw.connect(_draw_lasso)
	lasso_overlay.draw.connect(_draw_terrain_tool)
	lasso_overlay.draw.connect(_draw_selection_contour)
	lasso_overlay.draw.connect(_draw_axis_handles)
	add_child(panel)
	panel.theme = Olive.create()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var header := _bar(Control.PRESET_TOP_WIDE, Rect2(0, 0, 0, 55))
	var tools := HBoxContainer.new()
	header.add_child(tools)
	tools.add_child(map_title)
	map_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var views := OptionButton.new()
	views.add_item("Вид сверху")
	views.add_item("Перспектива")
	views.item_selected.connect(_change_view)
	tools.add_child(views)
	_button(tools, "Отмена", _undo)
	_button(tools, "Повтор", _redo)
	_button(tools, "Очистить локацию", func() -> void: clear_confirm.popup_centered(Vector2i(500, 170)))
	add_child(clear_confirm)
	clear_confirm.title = "Очистить локацию"
	clear_confirm.dialog_text = "Вы точно хотите очистить локацию?\nРельеф, вода и объекты будут удалены. Окружение сохранится."
	clear_confirm.ok_button_text = "Очистить"
	clear_confirm.cancel_button_text = "Отмена"
	clear_confirm.confirmed.connect(_clear_location)
	_button(tools, "Импорт JSON", func() -> void: _pick_file(true))
	_button(tools, "Экспорт JSON", func() -> void: _pick_file(false))
	_button(tools, "Тест карты", func() -> void: set_editing(false))
	_button(tools, "Вернуться на сервер", server_return_requested.emit)

	var sidebar := _bar(Control.PRESET_LEFT_WIDE, Rect2(0, 55, 155, -234))
	var tabs := VBoxContainer.new()
	sidebar.add_child(tabs)
	var inspector := _bar(Control.PRESET_RIGHT_WIDE, Rect2(-315, 55, 315, -60))
	var inspector_scroll := ScrollContainer.new()
	inspector_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	inspector.add_child(inspector_scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inspector_scroll.add_child(list)
	var inspector_title := Label.new()
	inspector_title.text = "Свойства"
	var layer_title := Label.new()
	layer_title.text = "Слои объектов"
	list.add_child(layer_title)
	var layers := HFlowContainer.new()
	list.add_child(layers)
	for layer_name in ["Деревья", "Растения", "Трава", "Камни", "Грибы", "Прочее"]:
		var layer_toggle := CheckButton.new()
		layer_toggle.text = layer_name
		layer_toggle.button_pressed = true
		var layer_row := HBoxContainer.new()
		layers.add_child(layer_row)
		_green_button(layer_toggle)
		layer_row.add_child(layer_toggle)
		var lock := CheckBox.new()
		lock.tooltip_text = "Заблокировать группу «%s»" % layer_name
		lock.text = "🔒"
		_green_button(lock)
		layer_row.add_child(lock)
		layer_controls[layer_name] = [layer_toggle, lock]
		lock.toggled.connect(func(locked: bool) -> void:
			_clear_selection()
			if locked:
				locked_layers[layer_name] = true
			else:
				locked_layers.erase(layer_name)
			_store_layer_preferences())
		layer_toggle.toggled.connect(func(shown: bool) -> void:
			_clear_selection()
			if shown:
				hidden_layers.erase(layer_name)
			else:
				hidden_layers[layer_name] = true
			_store_layer_preferences())
	_load_layer_preferences()
	list.add_child(HSeparator.new())
	list.add_child(inspector_title)
	_number(list, "Скорость камеры", camera_speed, 1.0, 35.0, 0.5, 8.0)
	var library := _bar(Control.PRESET_BOTTOM_WIDE, Rect2(0, -234, -315, 179))
	var objects := VBoxContainer.new()
	library.add_child(objects)
	var caption_label := Label.new()
	caption_label.text = "Библиотека объектов"
	objects.add_child(caption_label)
	var brushes := VBoxContainer.new()
	list.add_child(brushes)
	list.add_child(environment_panel)
	environment_panel.hide()
	var sections := {"Объекты": [3, 0, ScatterBrush.TOOL, 4, CAVE, ARCH, FIREFLIES], "Поверхность": [SurfaceBrush.TOOL, GrassBrush.TOOL, WATER_LASSO, WATER_LEVEL, 7, 8], "Высоты": [Sculpt.RAISE, Sculpt.LOWER, Sculpt.SMOOTH, Sculpt.LEVEL, Sculpt.NOISE, Sculpt.ABSOLUTE, Sculpt.CLIFF], "Мир": [9], "Зоны": [ZONE_TOOL, TRAIL, 3, 4, WATER_LASSO, WATER_LEVEL]}
	for caption in sections:
		var indexes: Array = sections[caption]
		var show_palette: bool = caption == "Объекты"
		_category(tabs, caption, func() -> void:
			library.visible = show_palette
			brushes.show()
			environment_panel.hide()
			performance_tools.panel.hide()
			mode.clear()
			for index in indexes:
				mode.add_item("Выбрать и переместить" if index == 3 else ("Разместить модель" if index == 0 else TOOLS[index]), index)
			_select_mode())
	_category(tabs, "Окружение", func() -> void:
		_clear_selection()
		_cancel_lasso()
		_cancel_stroke()
		library.hide()
		brushes.hide()
		environment_panel.show()
		performance_tools.panel.hide())
	performance_tools.build(self, list)
	_category(tabs, "Производительность", func() -> void:
		_clear_selection()
		_cancel_lasso()
		_cancel_stroke()
		brushes.hide()
		library.hide()
		environment_panel.hide()
		performance_tools.panel.show())
	category_buttons[-1].add_theme_font_size_override("font_size", 12)
	_environment_choices()
	category_buttons[0].set_pressed_no_signal(true)
	for index in sections["Объекты"]:
		mode.add_item(TOOLS[index], index)
	mode.set_item_text(0, "Выбрать и переместить")
	mode.set_item_text(1, "Разместить модель")
	mode.item_selected.connect(func(_index: int) -> void: _select_mode())
	brushes.add_child(mode)
	var resize := VBoxContainer.new()
	brushes.add_child(resize)
	_number(resize, "Ширина карты", width_input, MIN_SIZE, MAX_SIZE, 1, WIDTH)
	_number(resize, "Длина карты", height_input, MIN_SIZE, MAX_SIZE, 1, HEIGHT)
	_button(resize, "Изменить размер", _resize_requested)
	mode.item_selected.connect(func(_i: int) -> void: resize.visible = _tool() == 9)
	for button in category_buttons:
		button.pressed.connect(func() -> void: resize.visible = _tool() == 9 and not environment_panel.visible)
	resize.hide()
	add_child(resize_confirm)
	resize_confirm.title = "Уменьшить локацию"
	resize_confirm.confirmed.connect(func() -> void: _resize_map(pending_size))
	_sync_size()
	brushes.add_child(water_controls)
	water_controls.add_child(water_lasso_controls)
	_number(water_lasso_controls, "Глубина воды", water_depth, 1.0, 4.0, 1.0, 1.0)
	water_erase.text = "Стереть воду лассо"
	water_erase.toggled.connect(func(enabled: bool) -> void: water_depth.editable = not enabled)
	water_lasso_controls.add_child(water_erase)
	water_controls.hide()
	brushes.add_child(sculpt_controls)
	_number(sculpt_controls, "Радиус, м", brush_radius, 0.35, 12.0, 0.05, 2.5)
	_number(sculpt_controls, "Сила", brush_strength, 0.1, 6.0, 0.1, 1.6)
	_number(sculpt_controls, "Мягкость края", brush_softness, 0.05, 1.0, 0.05, 1.0)
	_number(sculpt_controls, "Скорость изменения", brush_speed, 0.1, 3.0, 0.1, 1.0)
	_number(sculpt_controls, "Целевая высота, м", absolute_height, -12, 12, 0.1, 1.0)
	for name_text in SurfaceBrush.COLORS:
		surface_channel.add_item(name_text)
	sculpt_controls.add_child(surface_channel)
	sculpt_controls.add_child(grass_controls)
	var color_label := Label.new()
	color_label.text = "Цвет травы"
	grass_controls.add_child(color_label)
	grass_color.color = Color("#799543")
	grass_color.edit_alpha = false
	grass_color.custom_minimum_size.y = 30
	grass_controls.add_child(grass_color)
	_number(grass_controls, "Высота травы ×", grass_height, 0.2, 1.25, 0.05, 0.5)
	_number(grass_controls, "Плотность травы ×", grass_density, 0.0, 2.0, 0.05, 1.25)
	_number(grass_controls, "Предельный уклон, °", grass_slope, 0.0, 70.0, 1.0, 30.0)
	grass_erase.text = "Убрать объёмную траву"
	grass_controls.add_child(grass_erase)
	auto_stone.text = "Камень на крутых склонах"
	sculpt_controls.add_child(auto_stone)
	auto_stone.toggled.connect(func(enabled: bool) -> void:
		_remember()
		layout.auto_stone = enabled
		terrain.apply_surface_samples(layout.get("surface_samples", {}))
		recovery_clock.start())
	water_controls.add_child(water_level_controls)
	_number(water_level_controls, "Смещение глади, м", water_level, -2.0, 0.06, 0.01, 0.0)
	scatter_button.text = "Настройка и предпросмотр кисти"
	scatter_button.pressed.connect(_open_scatter_window)
	brushes.add_child(scatter_button)
	scatter_button.hide()
	scatter_window.build(self, scatter)
	add_child(scatter_window)
	camera.cull_mask &= ~ScatterWindow.OVERLAY_LAYER
	scatter_window.popup_hide.connect(func() -> void:
		terrain_cursor = scatter_window.center
		_refresh_scatter_ghost())
	sculpt_controls.hide()
	brushes.add_child(cliff_controls)
	_number(cliff_controls, "Ширина уступа, м", cliff_width, 2.0, 14.0, 0.25, 5.0)
	_number(cliff_controls, "Высота уступа, м", cliff_height, 0.5, 6.0, 0.1, 1.8)
	cliff_controls.hide()
	var groups: Array = []
	for group in Kit.MODELS.values():
		if not groups.has(group):
			groups.append(group)
	groups.append("Эффекты")
	groups.sort()
	category.add_item("Все модели")
	for group in groups:
		category.add_item(group)
	category.item_selected.connect(func(_index: int) -> void: _refresh_palette())
	var filters := HBoxContainer.new()
	objects.add_child(filters)
	filters.add_child(category)
	var sort := OptionButton.new()
	sort.add_item("Имя: А–Я")
	sort.add_item("Имя: Я–А")
	sort.item_selected.connect(func(index: int) -> void:
		reverse_library = index == 1
		_refresh_palette())
	filters.add_child(sort)
	search.placeholder_text = "Найти модель"
	search.text_changed.connect(func(_value: String) -> void: _refresh_palette())
	search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	filters.add_child(search)
	object_scroll.custom_minimum_size.y = 94
	object_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	object_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	objects.size_flags_vertical = Control.SIZE_EXPAND_FILL
	objects.add_child(object_scroll)
	palette.columns = 1024
	object_scroll.add_child(palette)
	category.select(1)
	_refresh_palette()
	_transform_number(brushes, "Поворот Y, °", angle, -180.0, 180.0, 1.0, 0.0)
	brushes.add_child(rotation_panel)
	trail_erase.text = "Стирать зону тропы"
	brushes.add_child(trail_erase)
	_transform_number(rotation_panel, "Поворот X, °", pitch_angle, -180.0, 180.0, 1.0, 0.0)
	_transform_number(rotation_panel, "Поворот Z, °", roll_angle, -180.0, 180.0, 1.0, 0.0)
	var step_picker := OptionButton.new()
	step_picker.add_item("Свободный поворот", 0)
	for degrees in [15, 45, 90]:
		step_picker.add_item("Привязка %d°" % degrees, degrees)
	rotation_panel.add_child(step_picker)
	step_picker.item_selected.connect(func(index: int) -> void:
		var step := float(step_picker.get_item_id(index))
		for field in [pitch_angle, angle, roll_angle]:
			field.step = 1.0 if step == 0.0 else step)
	rotation_panel.hide()
	pitch_angle.value_changed.connect(func(_value: float) -> void: _apply_properties())
	roll_angle.value_changed.connect(func(_value: float) -> void: _apply_properties())
	_transform_number(brushes, "Размер", scale_box, Kit.MIN_SCALE, Kit.MAX_SCALE, 0.01, 1.0)
	angle.value_changed.connect(func(_value: float) -> void: _apply_properties())
	scale_box.value_changed.connect(func(_value: float) -> void: _apply_properties())
	var selection_tools := HFlowContainer.new()
	brushes.add_child(selection_tools)
	_button(selection_tools, "Группа", _group_selection)
	_button(selection_tools, "Разгруппировать", _ungroup_selection)
	_button(selection_tools, "Дублировать", _duplicate_selection)
	_button(selection_tools, "Удалить", _delete_selected)
	stage_three.build(self, brushes, brushes)
	brushes.move_child(stage_three.model_controls, 1)
	brushes.move_child(stage_three.zone_controls, 2)
	brushes.add_child(position_panel)
	var position_title := Label.new()
	position_title.text = "Положение, м"
	position_panel.add_child(position_title)
	for axis in range(3):
		var row := HBoxContainer.new()
		position_panel.add_child(row)
		var label := Label.new()
		label.text = ["X", "Y", "Z"][axis]
		row.add_child(label)
		var field := SpinBox.new()
		field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		field.min_value = -64.0 if axis == 1 else 0.0
		field.max_value = [_map_size().x * Valley.CELL - 0.01, 64.0, _map_size().y * Valley.CELL - 0.01][axis]
		field.step = 0.01
		row.add_child(field)
		position_fields.append(field)
		field.value_changed.connect(func(value: float) -> void: _move_axis(axis, value))
	position_panel.hide()

	var footer := _bar(Control.PRESET_BOTTOM_WIDE, Rect2(0, -55, 0, 55))
	var foot := HBoxContainer.new()
	footer.add_child(foot)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(note)
	restore_button = Button.new()
	restore_button.text = "Восстановить черновик"
	restore_button.visible = FileAccess.file_exists(RECOVERY_PATH)
	restore_button.pressed.connect(_restore_recovery)
	foot.add_child(restore_button)
	_button(foot, "Сохранить локацию", _save_layout)
	recovery_clock.one_shot = true
	recovery_clock.wait_time = 3.0
	add_child(recovery_clock)
	recovery_clock.timeout.connect(func() -> void: _write_layout(RECOVERY_PATH))
	layout_changed.connect(func(_layout: Dictionary) -> void:
		recovery_clock.start()
		_sync_layers())
	add_child(dialog)
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.filters = PackedStringArray(["*.json ; Карта Wanderpaws"])
	dialog.file_selected.connect(_transfer_map)
	panel.hide()

func _bar(preset: Control.LayoutPreset, box: Rect2) -> PanelContainer:
	var bar := PanelContainer.new()
	panel.add_child(bar)
	bar.set_anchors_and_offsets_preset(preset)
	bar.offset_left = box.position.x
	bar.offset_top = box.position.y
	bar.offset_right = box.end.x
	bar.offset_bottom = box.end.y
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#292c1d")
	style.border_color = Color("#837549")
	style.set_border_width_all(1)
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		style.set_content_margin(side, 8)
	bar.add_theme_stylebox_override("panel", style)
	return bar

func _select_mode() -> void:
	_cancel_lasso()
	_cancel_stroke()
	trail_erase.visible = _tool() == TRAIL
	sculpt_controls.visible = _is_brush() and _tool() != ScatterBrush.TOOL
	scatter_button.visible = _tool() == ScatterBrush.TOOL
	if not scatter_button.visible:
		scatter_window.hide()
	grass_controls.visible = _tool() == GrassBrush.TOOL
	surface_channel.visible = _tool() == SurfaceBrush.TOOL
	auto_stone.visible = surface_channel.visible
	auto_stone.set_pressed_no_signal(bool(layout.get("auto_stone", false)))
	if scatter_button.visible:
		note.text = "Откройте настройки и предпросмотр или проведите кистью по карте."
		if active:
			_open_scatter_window()
	cliff_controls.visible = _tool() == Sculpt.CLIFF
	if sculpt_controls.visible:
		note.text = "Зажмите ЛКМ и ведите кисть. Отпустите кнопку, чтобы завершить мазок."
	elif cliff_controls.visible:
		note.text = "ЛКМ — поставить уступ. Ширину, высоту и поворот можно задать до установки."
	water_controls.visible = _tool() in [WATER_LASSO, WATER_LEVEL]
	water_lasso_controls.visible = _tool() == WATER_LASSO
	water_level_controls.visible = _tool() == WATER_LEVEL
	if _tool() == TRAIL:
		note.text = "Закрасьте зону тропы. ЛКМ — мазок, Ctrl+Z — отмена."
	elif _tool() == FIREFLIES:
		note.text = "ЛКМ по карте — поставить светлячков. В игре они появляются ночью."
	elif _tool() == ZONE_TOOL:
		note.text = "Выберите тип и размеры зоны. ЛКМ по карте — разместить."
	elif _tool() == WATER_LEVEL:
		note.text = "Задайте смещение глади, затем щёлкните по нужному водоёму."
	elif water_controls.visible:
		note.text = "Обведите участок с зажатой ЛКМ. Большая глубина углубляет воду. Переключатель включает стирание."
	_clear_selection()

func _open_scatter_window() -> void:
	if not active or not is_instance_valid(terrain):
		return
	var point := terrain_cursor if _valid_point(terrain_cursor.x, terrain_cursor.y) else Vector2(orbit_center.x, orbit_center.z) / Valley.CELL
	scatter_window.open_at(point)

func _refresh_scatter_ghost() -> void:
	if not active or _tool() != ScatterBrush.TOOL or not is_instance_valid(terrain):
		return
	scatter_preview = scatter.sample(terrain, terrain_cursor, layout.objects, scatter.seed_value) if _valid_point(terrain_cursor.x, terrain_cursor.y) else []
	lasso_overlay.queue_redraw()

func _tool() -> int:
	return mode.get_selected_id()

func _refresh_palette() -> void:
	preview_queue.clear()
	for child in palette.get_children():
		palette.remove_child(child)
		child.queue_free()
	var group := category.get_item_text(category.selected)
	var query := search.text.strip_edges().to_lower()
	var models := Kit.MODELS.duplicate()
	for key in Packs.EFFECTS:
		models[key] = "Эффекты"
	for model_id: String in models:
		if category.selected > 0 and models[model_id] != group:
			continue
		var caption: String = Packs.EFFECTS[model_id][0] if Packs.EFFECTS.has(model_id) else Kit.caption(model_id)
		if not query.is_empty() and not caption.to_lower().contains(query):
			continue
		var tile := Button.new()
		tile.text = caption
		tile.custom_minimum_size = Vector2(188, 82)
		tile.add_theme_constant_override("icon_max_width", 52)
		tile.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		tile.tooltip_text = caption
		tile.pressed.connect(func() -> void:
			selected_model = model_id
			mode.select(mode.get_item_index(0))
			_select_mode()
			note.text = "Выбрано: " + caption)
		palette.add_child(tile)
		if Kit.MODELS.has(model_id):
			preview_queue.append([tile, model_id])

func _process(delta: float) -> void:
	if active and not stroke_active and not dragging and active_axis < 0 and not dialog.visible and not scatter_window.visible:
		var focus := get_viewport().gui_get_focus_owner()
		if not focus is LineEdit and not focus is TextEdit:
			var motion := Vector2(
				float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)),
				float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W)))
			if not motion.is_zero_approx():
				var direction := Vector3(motion.x, 0.0, motion.y).rotated(Vector3.UP, orbit_yaw)
				orbit_center += direction.normalized() * camera_speed.value * delta
				_orbit()
	if stroke_active:
		if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			_finish_stroke()
		elif stroke_point != Vector2.INF:
			_apply_stroke(delta)
	if active and (_is_brush() or _tool() == Sculpt.CLIFF or is_instance_valid(selected_node)):
		lasso_overlay.queue_redraw()
	if not active or preview_queue.is_empty() or DisplayServer.get_name() == "headless":
		return
	var entry: Array = preview_queue.pop_front()
	Preview.add_to(entry[0], entry[1])

func _pick_file(reading: bool) -> void:
	importing_pack = false
	dialog.filters = PackedStringArray(["*.json ; Карта Wanderpaws"])
	importing = reading
	dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE if reading else FileDialog.FILE_MODE_SAVE_FILE
	if not reading:
		dialog.current_file = "wanderpaws-map.json"
	dialog.popup_centered_ratio(0.68)

func _transfer_map(path: String) -> void:
	if importing_pack:
		var count := Packs.import_archive(path)
		note.text = "Подключено файлов окружения: %d" % count if count > 0 else "Подходящих файлов в архиве нет."
		if count > 0:
			layout_changed.emit(layout)
		return
	if importing:
		var imported := _read_layout(path)
		if imported.is_empty():
			note.text = "Файл не является картой Мастерской."
			return
		_remember()
		_clear_selection()
		layout = imported
		_normalize_ids(layout)
		_sync_environment()
		layout_changed.emit(layout)
		note.text = "Карта импортирована. Сохраните её, чтобы открыть при следующем запуске."
		return
	if not path.to_lower().ends_with(".json"):
		path += ".json"
	note.text = "Карта экспортирована." if _write_layout(path) == OK else "Не удалось экспортировать карту."

func _environment_choices() -> void:
	_style_picker("grass", "Трава", ["Объёмная", "Объёмная + Grass Shader из архива"])
	_style_picker("water", "Вода", ["Простая", "Renka · лесная вода"])
	_style_picker("water_reflection", "Отражения воды", ["Упрощённые", "Зеркальные · 512", "Зеркальные · 1024"])
	_style_picker("weather", "Погода сейчас", ["Солнечно", "Облачно", "Дождь", "Ветрено", "Гроза"])
	_style_picker("rain", "Эффект дождя", ["Обычный дождь", "Emberset · дождь"])
	_style_picker("phase", "Время суток сейчас", ["Утро", "День", "Вечер", "Ночь"])
	_style_picker("sky", "Оформление неба", ["Обычное небо", "Объёмное небо · SourceCode"])
	_style_picker("cloud", "Рисунок облаков", ["1", "2", "3", "4", "5", "6", "7"])
	_button(environment_panel, "Подключить архив окружения", func() -> void:
		importing_pack = true
		dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		dialog.filters = PackedStringArray(["*.zip ; Архив окружения"])
		dialog.popup_centered_ratio(0.68))
	_button(environment_panel, "Тест порыва ветра", func() -> void: weather_test.emit(false))
	_button(environment_panel, "Тест молнии", func() -> void: weather_test.emit(true))
	environment_tools.build(self, environment_panel)
	_sync_environment()

func _apply_environment(style: Dictionary, restart_clock := false) -> void:
	var previous: Dictionary = layout.environment
	if previous != style:
		_remember()
		layout.environment = style
		_sync_environment()
		recovery_clock.start()
		if previous.get("grass", 0) != style.get("grass", 0) or previous.get("water", 0) != style.get("water", 0):
			layout_changed.emit(layout)
	environment_changed.emit(style, restart_clock)
	note.text = "Окружение применено."

func _style_picker(key: String, caption: String, names: Array) -> void:
	var label := Label.new()
	label.text = caption
	environment_panel.add_child(label)
	var choice := OptionButton.new()
	for value in names:
		choice.add_item(value)
	environment_panel.add_child(choice)
	environment_inputs[key] = choice
	choice.item_selected.connect(func(index: int) -> void:
		var style: Dictionary = environment_tools._read_controls()
		style[key] = index
		if key == "rain" and index == 1:
			style.weather = 2
		_apply_environment(style, key in ["phase", "weather"]))

func _sync_environment() -> void:
	_sync_size()
	_load_layer_preferences()
	for key in environment_inputs:
		environment_inputs[key].select(int(layout.environment.get(key, 1 if key in ["phase", "water_reflection"] else 0)))
	environment_tools.sync(layout.environment)

func _read_layout(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() > 12 * 1024 * 1024:
		return {}
	return decode_layout(JSON.parse_string(file.get_as_text()))

func decode_layout(data: Variant) -> Dictionary:
	if not data is Dictionary:
		return {}
	var cols: Variant = data.get("cols")
	var rows: Variant = data.get("rows")
	if not _whole_dimension(cols) or not _whole_dimension(rows):
		return {}
	var size := Vector2i(int(cols), int(rows))
	for field in ["objects", "spawns"]:
		var entries: Variant = data.get(field)
		if not entries is Array or entries.size() > MAX_OBJECTS:
			return {}
		for entry in entries:
			if not entry is Dictionary or not _valid_cell(entry.get("c"), entry.get("r"), size):
				return {}
			if field == "objects":
				var model := str(entry.get("model", ""))
				if not Kit.MODELS.has(model) and not Packs.EFFECTS.has(model) and (not model.is_empty() or entry.get("kind") not in ["tree", "stone", "plant", "grass", "cliff", "cave", "rock_arch", "gameplay_zone", "fireflies"]):
					return {}
				if entry.get("kind") == "gameplay_zone":
					entry.zone = Physics.clean_zone(entry.get("zone"))
					if entry.zone.is_empty():
						return {}
				if entry.has("physics"):
					entry.physics = Physics.clean_profile(entry.physics)
				for property in ["s", "rot", "pitch", "roll"]:
					var value: Variant = entry.get(property, 1)
					if not (value is float or value is int) or not is_finite(float(value)):
						return {}
				for field_name in ["pitch", "roll"]:
					if entry.has(field_name):
						entry[field_name] = clampf(float(entry[field_name]), -180, 180)
				if entry.get("kind") == "cliff":
					if entry.has("cliff_base"):
						var anchor: Variant = entry.cliff_base
						if not (anchor is float or anchor is int) or not is_finite(float(anchor)) or absf(float(anchor)) > Sculpt.HEIGHT_LIMIT + 6.0 * Valley.LIFT:
							return {}
					for field_name in ["width", "height"]:
						var dimension: Variant = entry.get(field_name)
						var maximum := 14.0 if field_name == "width" else 6.0
						var minimum := 2.0 if field_name == "width" else 0.5
						if not (dimension is float or dimension is int) or not is_finite(float(dimension)) or dimension < minimum or dimension > maximum:
							return {}
				if entry.has("world_y"):
					var placement: Variant = entry.world_y
					if not (placement is int or placement is float) or not is_finite(float(placement)) or absf(float(placement)) > 64.0:
						return {}
				entry.s = clampf(float(entry.get("s", 1)), Kit.MIN_SCALE, Kit.MAX_SCALE)
				if entry.has("x") or entry.has("y"):
					if not _valid_point(entry.get("x"), entry.get("y"), size):
						return {}
	var trail: Variant = data.get("trail_samples", {})
	if not trail is Dictionary or trail.size() > size.x * size.y * Valley.SUBDIVISIONS ** 2:
		return {}
	for key: String in trail:
		var parts := key.split(",")
		if parts.size() != 2 or not parts[0].is_valid_int() or not parts[1].is_valid_int() or trail[key] != true:
			return {}
		var tile := Vector2i(int(parts[0]), int(parts[1]))
		if not Rect2i(Vector2i.ZERO, size * Valley.SUBDIVISIONS).has_point(tile) or key != "%d,%d" % [tile.x, tile.y]:
			return {}
	data.trail_samples = trail
	data.paths = data.get("paths", {})
	for field in ["paths", "elev", "water"]:
		var cells: Variant = data.get(field)
		if not cells is Dictionary or cells.size() > size.x * size.y:
			return {}
		for key: String in cells:
			var parts := key.split(",")
			if parts.size() != 2 or not parts[0].is_valid_int() or not parts[1].is_valid_int() or not _valid_cell(int(parts[0]), int(parts[1]), size):
				return {}
			var value: Variant = cells[key]
			if field != "paths" and (not (value is float or value is int) or not is_finite(float(value)) or float(value) < 0 or float(value) > 6):
				return {}
	var detail: Variant = data.get("water_detail", {})
	if not detail is Dictionary or detail.size() > size.x * size.y * Valley.SUBDIVISIONS ** 2:
		return {}
	for key: String in detail:
		var parts := key.split(",")
		var depth: Variant = detail[key]
		if parts.size() != 2 or not parts[0].is_valid_int() or not parts[1].is_valid_int():
			return {}
		var tile := Vector2i(int(parts[0]), int(parts[1]))
		if not Rect2i(Vector2i.ZERO, size * Valley.SUBDIVISIONS).has_point(tile):
			return {}
		if not (depth is int or depth is float) or not is_finite(float(depth)) or depth < 0 or depth > 4 or float(depth) != int(depth):
			return {}
		if key != "%d,%d" % [tile.x, tile.y]:
			return {}
		detail[key] = int(depth)
	data.water_detail = detail
	var samples: Variant = Sculpt.import_samples(data.get("height_samples", {}), size * Valley.SUBDIVISIONS)
	if samples == null:
		return {}
	data.height_samples = samples
	var textures: Variant = SurfaceBrush.validate(data.get("surface_samples", {}), size * Valley.SUBDIVISIONS)
	if textures == null:
		return {}
	data.surface_samples = textures
	var grass_samples: Variant = GrassBrush.validate(data.get("grass_samples", {}), size * Valley.SUBDIVISIONS)
	if grass_samples == null:
		return {}
	data.grass_samples = grass_samples
	var grass_erasures: Variant = GrassBrush.validate(data.get("grass_erase_samples", {}), size * Valley.SUBDIVISIONS, true)
	if grass_erasures == null:
		return {}
	data.grass_erase_samples = grass_erasures
	data.auto_stone = data.get("auto_stone", false) == true
	var levels: Variant = data.get("pond_levels", {})
	if not levels is Dictionary or levels.size() > size.x * size.y:
		return {}
	for id: String in levels:
		var parts := id.split(",")
		var offset: Variant = levels[id]
		if parts.size() != 2 or not parts[0].is_valid_int() or not parts[1].is_valid_int() or not Rect2i(Vector2i.ZERO, size * Valley.SUBDIVISIONS).has_point(Vector2i(int(parts[0]), int(parts[1]))):
			return {}
		if not (offset is int or offset is float) or not is_finite(float(offset)) or offset < -2.0 or offset > 0.061:
			return {}
	data.pond_levels = levels
	data.environment = EnvironmentTools.sanitize(data.get("environment", {}))
	var presets: Variant = data.get("physics_models", {})
	data.physics_models = {}
	if presets is Dictionary and presets.size() <= 512:
		for key in presets:
			data.physics_models[key] = Physics.clean_profile(presets[key])
	data.zones = _ground_zones(size)
	data.bare = data.get("bare", false) == true
	data.erase("paint")
	return data

func _valid_cell(x: Variant, y: Variant, size: Vector2i) -> bool:
	return (x is float or x is int) and (y is float or y is int) and is_finite(float(x)) and is_finite(float(y)) and float(x) == int(x) and float(y) == int(y) and Rect2i(Vector2i.ZERO, size).has_point(Vector2i(int(x), int(y)))

func _ground_zones(size := Vector2i(WIDTH, HEIGHT)) -> Array:
	return [{"kind": "green", "c0": 0, "r0": 0, "c1": size.x - 1, "r1": size.y - 1}]

func _whole_dimension(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and value >= MIN_SIZE and value <= MAX_SIZE and float(value) == int(value)

func _map_size() -> Vector2i:
	return Vector2i(int(layout.cols), int(layout.rows))

func _sync_size() -> void:
	var size := _map_size()
	map_title.text = "Редактор локации   ·   %d × %d" % [size.x, size.y]
	width_input.set_value_no_signal(size.x)
	height_input.set_value_no_signal(size.y)
	if position_fields.size() == 3:
		position_fields[0].max_value = size.x * Valley.CELL - 0.01
		position_fields[2].max_value = size.y * Valley.CELL - 0.01

func _crop_map(source: Dictionary, size: Vector2i) -> Dictionary:
	var next := source.duplicate(true)
	next.cols = size.x
	next.rows = size.y
	next.zones = _ground_zones(size)
	next.objects = next.objects.filter(func(object: Dictionary) -> bool:
		var point := _object_point(object)
		return _valid_point(point.x, point.y, size))
	next.spawns = next.spawns.filter(func(spawn: Dictionary) -> bool: return _valid_cell(spawn.c, spawn.r, size))
	if next.spawns.is_empty():
		next.spawns = [{"c": size.x >> 1, "r": size.y >> 1}]
	for field in ["paths", "elev", "water", "water_detail", "height_samples", "surface_samples", "grass_samples", "grass_erase_samples", "pond_levels", "trail_samples"]:
		var limit := size if field in ["paths", "elev", "water"] else size * Valley.SUBDIVISIONS
		if field in ["height_samples", "surface_samples", "grass_samples", "grass_erase_samples"]:
			limit += Vector2i.ONE
		var values: Dictionary = next.get(field, {})
		for key: String in values.keys():
			var parts := key.split(",")
			if not Rect2i(Vector2i.ZERO, limit).has_point(Vector2i(int(parts[0]), int(parts[1]))):
				values.erase(key)
	return next

func _resize_requested() -> void:
	pending_size = Vector2i(int(width_input.value), int(height_input.value))
	if pending_size == _map_size():
		return
	if pending_size.x >= _map_size().x and pending_size.y >= _map_size().y:
		_resize_map(pending_size)
		return
	var next := _crop_map(layout, pending_size)
	var removed: int = layout.objects.size() - next.objects.size()
	var details := 0
	for field in ["paths", "elev", "water", "water_detail", "height_samples", "surface_samples", "grass_samples", "grass_erase_samples", "pond_levels", "trail_samples"]:
		details += layout.get(field, {}).size() - next.get(field, {}).size()
	var lost_names := PackedStringArray()
	for object: Dictionary in layout.objects:
		var point := _object_point(object)
		if not _valid_point(point.x, point.y, pending_size) and lost_names.size() < 5:
			lost_names.append(Kit.caption(str(object.get("model", object.kind))))
	var names := "\n" + ", ".join(lost_names) if not lost_names.is_empty() else ""
	resize_confirm.dialog_text = "За новой правой и нижней границей окажутся %d объектов и %d отметок рельефа, поверхности или воды.%s\nCtrl+Z восстановит карту." % [removed, details, names]
	resize_confirm.popup_centered(Vector2i(500, 170))

func _resize_map(size: Vector2i) -> void:
	_clear_selection()
	_remember()
	layout = _crop_map(layout, size)
	_sync_size()
	layout_changed.emit(layout)

func _green_button(button: BaseButton) -> void:
	var idle := Olive.box(Color("#50573c"), Color("#7c8557"), 8, 5)
	var bright := Olive.box(Color("#899662"), Color("#aab47c"), 8, 5)
	for key in ["normal", "disabled"]:
		button.add_theme_stylebox_override(key, idle)
	for key in ["hover", "pressed", "hover_pressed"]:
		button.add_theme_stylebox_override(key, bright)

func _category(parent: Container, caption: String, action: Callable) -> void:
	var button := Button.new()
	button.text = caption
	button.toggle_mode = true
	button.custom_minimum_size.y = 37
	_green_button(button)
	parent.add_child(button)
	category_buttons.append(button)
	button.pressed.connect(func() -> void:
		for item in category_buttons:
			item.set_pressed_no_signal(item == button)
		action.call())

func _number(list: VBoxContainer, caption: String, input: SpinBox, low: float, high: float, step: float, value: float) -> void:
	var label := Label.new()
	label.text = caption
	list.add_child(label)
	input.min_value = low
	input.max_value = high
	input.step = step
	input.value = value
	list.add_child(input)

func _transform_number(list: VBoxContainer, caption: String, input: SpinBox, low: float, high: float, step: float, value: float) -> void:
	_number(list, caption, input, low, high, step, value)
	var row := HBoxContainer.new()
	list.remove_child(input)
	list.add_child(row)
	var slider := HSlider.new()
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.tooltip_text = caption
	row.add_child(slider)
	row.add_child(input)
	input.share(slider)
	slider.drag_started.connect(func() -> void: transform_slider_dragging = true)
	slider.drag_ended.connect(func(changed: bool) -> void:
		transform_slider_dragging = false
		if changed:
			_apply_properties())

func _button(list: Container, caption: String, action: Callable) -> void:
	var button := Button.new()
	button.text = caption
	button.pressed.connect(action)
	list.add_child(button)

func set_editing(enabled: bool) -> void:
	active = enabled
	if not enabled:
		scatter_window.hide()
	_cancel_lasso()
	_cancel_stroke()
	_clear_selection()
	panel.visible = enabled
	if is_instance_valid(terrain):
		terrain.set_zone_preview(enabled)
	if is_instance_valid(stage_three.navigation_preview):
		stage_three.navigation_preview.visible = enabled
	_sync_layers()
	if enabled:
		note.text = "ЛКМ — выбрать и переместить · ПКМ — вращать · Пробел + ЛКМ — панорама · Колесо — масштаб."
		camera.make_current()
	editing_changed.emit(enabled)

func _store_layer_preferences() -> void:
	layout.editor_layers = {"hidden": hidden_layers.keys(), "locked": locked_layers.keys()}
	recovery_clock.start()
	_sync_layers()

func _load_layer_preferences() -> void:
	hidden_layers.clear()
	locked_layers.clear()
	var raw: Variant = layout.get("editor_layers", {})
	if not raw is Dictionary:
		raw = {}
	var hidden: Variant = raw.get("hidden", [])
	var locked: Variant = raw.get("locked", [])
	for layer_name: String in layer_controls:
		var shown: bool = not (hidden is Array and hidden.has(layer_name))
		var blocked: bool = locked is Array and locked.has(layer_name)
		if not shown:
			hidden_layers[layer_name] = true
		if blocked:
			locked_layers[layer_name] = true
		layer_controls[layer_name][0].set_pressed_no_signal(shown)
		layer_controls[layer_name][1].set_pressed_no_signal(blocked)

func _object_layer(object: Dictionary) -> String:
	var model := str(object.get("model", Valley.DEFAULT_MODELS.get(object.get("kind", ""), "")))
	var group := str(Kit.MODELS.get(model, "Прочее"))
	if object.get("kind") == "cliff":
		return "Камни"
	return group if group in ["Деревья", "Растения", "Трава", "Камни", "Грибы"] else "Прочее"

func _sync_layers() -> void:
	if not is_instance_valid(terrain):
		return
	for index: int in terrain.workshop_nodes:
		var node: Node3D = terrain.workshop_nodes[index]
		var group := _object_layer(layout.objects[index])
		var hidden := active and hidden_layers.has(group)
		var blocked := hidden or (active and locked_layers.has(group))
		if node.visible == not hidden and bool(node.get_meta("workshop_pick_blocked", false)) == blocked:
			continue
		node.visible = not hidden
		node.set_meta("workshop_pick_blocked", blocked)
		var bodies := node.find_children("*", "CollisionObject3D", true, false)
		if node is CollisionObject3D:
			bodies.append(node)
		for body: CollisionObject3D in bodies:
			if blocked and body.get_collision_layer_value(4):
				body.set_meta("restore_workshop_pick", true)
				body.set_collision_layer_value(4, false)
			elif not blocked and body.has_meta("restore_workshop_pick"):
				body.set_collision_layer_value(4, true)
				body.remove_meta("restore_workshop_pick")

func _new_id() -> String:
	return Crypto.new().generate_random_bytes(12).hex_encode()

func _normalize_ids(data: Dictionary) -> void:
	var seen := {}
	for object: Dictionary in data.objects:
		var id := str(object.get("editor_id", ""))
		if id.length() != 24 or not id.is_valid_hex_number() or seen.has(id):
			id = _new_id()
		object.editor_id = id
		seen[id] = true
		var group: Variant = object.get("group_id")
		if not group is String or group.length() != 24 or not group.is_valid_hex_number():
			object.erase("group_id")

func _objects_edited() -> void:
	stage_three.invalidate_navigation()
	_normalize_ids(layout)
	terrain.sync_objects(layout)
	recovery_clock.start()
	_sync_layers()

func _emit_history(previous: Dictionary) -> void:
	var metadata := previous.duplicate()
	var next := layout.duplicate()
	for field in ["objects", "editor_layers"]:
		metadata.erase(field)
		next.erase(field)
	if metadata == next and is_instance_valid(terrain):
		_objects_edited()
	else:
		layout_changed.emit(layout)

func _exit_tree() -> void:
	if not recovery_clock.is_stopped() and not layout.is_empty():
		_write_layout(RECOVERY_PATH)

func _change_view(index: int) -> void:
	var perspective := index == 1
	camera.projection = Camera3D.PROJECTION_PERSPECTIVE if perspective else Camera3D.PROJECTION_ORTHOGONAL
	orbit_pitch = -0.65 if perspective else -PI / 2.0
	_orbit()

func _orbit() -> void:
	camera.rotation = Vector3(orbit_pitch, orbit_yaw, 0.0)
	camera.position = orbit_center + camera.basis.z * (camera_distance if camera.projection == Camera3D.PROJECTION_PERSPECTIVE else 65.0)

func _input(event: InputEvent) -> void:
	if active_axis >= 0:
		if event is InputEventMouseMotion:
			_drag_axis(event.position)
			get_viewport().set_input_as_handled()
		elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
			_finish_axis()
			get_viewport().set_input_as_handled()
		return
	if stroke_active:
		if event is InputEventMouseMotion:
			_set_stroke_point(event.position)
			get_viewport().set_input_as_handled()
		elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
			_set_stroke_point(event.position)
			_apply_stroke(0.02)
			_finish_stroke()
			get_viewport().set_input_as_handled()
		return
	if not lasso_active:
		return
	if event is InputEventMouseMotion:
		_extend_lasso(event.position)
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
		_extend_lasso(event.position)
		_finish_lasso()
		get_viewport().set_input_as_handled()

func _is_brush() -> bool:
	return _tool() in [Sculpt.RAISE, Sculpt.LOWER, Sculpt.SMOOTH, Sculpt.LEVEL, Sculpt.NOISE, Sculpt.ABSOLUTE, SurfaceBrush.TOOL, GrassBrush.TOOL, ScatterBrush.TOOL, TRAIL]

func _begin_stroke(point: Vector2) -> void:
	stroke_active = true
	stroke_field = {SurfaceBrush.TOOL: "surface_samples", GrassBrush.TOOL: "grass_samples", TRAIL: "trail_samples"}.get(_tool(), "height_samples")
	stroke_samples = layout.get(stroke_field, {}).duplicate()
	if _tool() == GrassBrush.TOOL:
		stroke_grass_erasures = layout.get("grass_erase_samples", {}).duplicate()
	grass_preview_elapsed = 0.08
	scatter_items.clear()
	scatter_last = Vector2.INF
	stroke_point = point
	stroke_previous = point
	stroke_level = absolute_height.value if _tool() == Sculpt.ABSOLUTE else terrain.ground_height(point)
	terrain_cursor = point
	_apply_stroke(0.08)

func _set_stroke_point(screen: Vector2) -> void:
	var point := _map_point(screen)
	terrain_cursor = point
	stroke_point = point if _valid_point(point.x, point.y) else Vector2.INF
	if stroke_point == Vector2.INF:
		stroke_previous = Vector2.INF

func _apply_stroke(delta: float) -> void:
	if stroke_point == Vector2.INF:
		return
	if _tool() == ScatterBrush.TOOL:
		if scatter_last != Vector2.INF and scatter_last.distance_to(stroke_point) * Valley.CELL < scatter.radius.value * 0.22:
			return
		var first := scatter_last if scatter_last != Vector2.INF else stroke_point
		var count := clampi(ceili(first.distance_to(stroke_point) * Valley.CELL / maxf(0.15, scatter.radius.value * 0.28)), 1, 12)
		for i in range(1, count + 1):
			var point := first.lerp(stroke_point, float(i) / count)
			var batch := scatter.sample(terrain, point, layout.objects + scatter_items, scatter.seed_value)
			for object in batch:
				object.scatter = true
				if layout.objects.size() + scatter_items.size() >= MAX_OBJECTS:
					break
				scatter_items.append(object)
			scatter.seed_value += 1
		scatter_last = stroke_point
		scatter_preview = scatter_items
		stroke_changed = not scatter_items.is_empty()
		return
	var radius := brush_radius.value / Valley.CELL
	var start := stroke_previous if stroke_previous != Vector2.INF else stroke_point
	var steps := clampi(ceili(start.distance_to(stroke_point) / maxf(0.08, radius * 0.25)), 1, 48)
	var preview := {}
	for index in range(1, steps + 1):
		var at := start.lerp(stroke_point, float(index) / steps)
		var strength := minf(delta, 0.1) * brush_speed.value / steps
		var changed: bool
		if _tool() == TRAIL:
			changed = _paint_trail(at, radius)
		elif _tool() == SurfaceBrush.TOOL:
			changed = SurfaceBrush.paint(stroke_samples, at, Valley.SUBDIVISIONS, _map_size(),
				surface_channel.selected, radius, brush_strength.value * strength, brush_softness.value)
		elif _tool() == GrassBrush.TOOL:
			var tint := grass_color.color
			changed = GrassBrush.paint(stroke_samples, at, Valley.SUBDIVISIONS, _map_size(), radius,
				brush_strength.value * strength, brush_softness.value,
				[tint.r, tint.g, tint.b, grass_height.value, grass_density.value, float(not grass_erase.button_pressed)],
				terrain.surface_gradient, grass_slope.value, stroke_grass_erasures)
		else:
			changed = Sculpt.apply(stroke_samples, at, Valley.SUBDIVISIONS, _map_size(),
				_tool(), radius, brush_strength.value, strength, stroke_level, terrain.legacy_height, preview, brush_softness.value)
		stroke_changed = stroke_changed or changed
	if _tool() == SurfaceBrush.TOOL and stroke_changed:
		terrain.apply_surface_samples(stroke_samples)
	elif _tool() == GrassBrush.TOOL:
		grass_preview_elapsed += delta
		if stroke_changed and grass_preview_elapsed >= 0.08:
			terrain.ground_grass.set_paint(stroke_samples, stroke_grass_erasures)
			grass_preview_elapsed = 0.0
	elif _tool() != TRAIL:
		terrain.preview_sculpt(preview)
	stroke_previous = stroke_point

func _paint_trail(point: Vector2, radius: float) -> bool:
	var center := point * Valley.SUBDIVISIONS
	var reach := maxf(0.75, radius * Valley.SUBDIVISIONS)
	var bounds := Rect2i(Vector2i.ZERO, _map_size() * Valley.SUBDIVISIONS)
	var first := Vector2i((center - Vector2.ONE * reach).floor()).max(Vector2i.ZERO)
	var last := Vector2i((center + Vector2.ONE * reach).floor()).min(bounds.end - Vector2i.ONE)
	var add := not trail_erase.button_pressed
	var changed := false
	for y in range(first.y, last.y + 1):
		for x in range(first.x, last.x + 1):
			if (Vector2(x, y) + Vector2(0.5, 0.5)).distance_squared_to(center) > reach * reach:
				continue
			var key := "%d,%d" % [x, y]
			if add and not stroke_samples.has(key):
				stroke_samples[key] = true
				changed = true
			elif not add and stroke_samples.erase(key):
				changed = true
	return changed

func _finish_stroke() -> void:
	if stroke_changed:
		_remember()
		match _tool():
			ScatterBrush.TOOL:
				layout.objects.append_array(scatter_items)
				_objects_edited()
				note.text = "Расставлено объектов: %d. Ctrl+Z отменяет мазок." % scatter_items.size()
			TRAIL:
				layout.trail_samples = stroke_samples
				terrain.apply_trail_samples(stroke_samples)
				recovery_clock.start()
			SurfaceBrush.TOOL:
				layout.surface_samples = stroke_samples
				terrain.apply_surface_samples(stroke_samples)
				recovery_clock.start()
				note.text = "Поверхность обновлена. Ctrl+Z отменяет мазок."
			GrassBrush.TOOL:
				layout.grass_samples = stroke_samples
				layout.grass_erase_samples = stroke_grass_erasures
				recovery_clock.start()
				note.text = "Трава обновлена. Ctrl+Z отменяет мазок."
			_:
				layout.height_samples = stroke_samples
				layout_changed.emit(layout)
				note.text = "Рельеф обновлён. Ctrl+Z отменяет весь мазок."
	_cancel_stroke()

func _cancel_stroke() -> void:
	if stroke_active and is_instance_valid(terrain):
		terrain.clear_sculpt_preview()
		terrain.apply_surface_samples(layout.get("surface_samples", {}))
		if stroke_field == "grass_samples":
			terrain.ground_grass.set_paint(layout.get("grass_samples", {}), layout.get("grass_erase_samples", {}))
	scatter_preview = []
	scatter_items = []
	stroke_active = false
	stroke_changed = false
	stroke_samples = {}
	stroke_grass_erasures = {}
	stroke_previous = Vector2.INF
	terrain_cursor = Vector2.INF
	lasso_overlay.queue_redraw()

func _place_cliff(point: Vector2) -> void:
	if layout.objects.size() >= MAX_OBJECTS:
		note.text = "На карте достигнут предел количества объектов."
		return
	_remember()
	layout.objects.append({"kind": "cliff", "c": floori(point.x), "r": floori(point.y),
		"x": point.x, "y": point.y, "width": cliff_width.value, "height": cliff_height.value,
		"rot": angle.value, "s": 1.0})
	_objects_edited()
	note.text = "Уступ поставлен. Его можно переместить или удалить во вкладке «Объекты»."

func _draw_terrain_tool() -> void:
	if not active or not is_instance_valid(terrain) or environment_panel.visible:
		return
	if _valid_point(terrain_cursor.x, terrain_cursor.y) and (_is_brush() or _tool() == Sculpt.CLIFF):
		TerrainPreview.draw(lasso_overlay, camera, terrain, terrain_cursor, Vector2(_map_size()),
			Valley.CELL, scatter.radius.value if _tool() == ScatterBrush.TOOL else brush_radius.value, cliff_width.value, cliff_height.value,
			deg_to_rad(angle.value), _tool() == Sculpt.CLIFF)
		if _tool() == ScatterBrush.TOOL:
			for object: Dictionary in scatter_preview:
				var point := Vector2(object.x, object.y)
				var marker: Vector3 = terrain.position_at(point)
				lasso_overlay.draw_circle(camera.unproject_position(marker), 3.0, Color("#dce99a"))

func _set_pond_level(point: Vector2) -> void:
	if not _valid_point(point.x, point.y):
		return
	var component: Dictionary = terrain.pond_component(point)
	if component.is_empty():
		note.text = "Выберите точку внутри водоёма."
		return
	_remember()
	var levels: Dictionary = layout.get("pond_levels", {})
	for key: String in levels.keys():
		var parts := key.split(",")
		if component.has(Vector2i(int(parts[0]), int(parts[1]))):
			levels.erase(key)
	var tile := Vector2i((point * Valley.SUBDIVISIONS).floor())
	levels["%d,%d" % [tile.x, tile.y]] = water_level.value
	layout.pond_levels = levels
	layout_changed.emit(layout)
	note.text = "Уровень выбранного водоёма обновлён."

func _extend_lasso(screen: Vector2) -> void:
	if lasso_screen.size() >= 512 or (not lasso_screen.is_empty() and screen.distance_squared_to(lasso_screen[-1]) < 9):
		return
	var point := _map_point(screen)
	if _valid_point(point.x, point.y):
		lasso_points.append(point)
		lasso_screen.append(screen)
		lasso_overlay.queue_redraw()

func _draw_lasso() -> void:
	if lasso_screen.size() < 2:
		return
	var outline := lasso_screen.duplicate()
	outline.append(outline[0])
	lasso_overlay.draw_polyline(outline, Color("#ff987c") if water_erase.button_pressed else Color("#72e0fb"), 2.0, true)

func _finish_lasso() -> void:
	var detail: Dictionary = layout.water_detail.duplicate()
	var depth := 0 if water_erase.button_pressed else int(water_depth.value)
	if Valley.paint_water(detail, lasso_points, depth, _map_size(), terrain):
		_remember()
		if depth == 0 and not layout.get("pond_levels", {}).is_empty():
			layout.pond_levels = terrain.water_levels_after_erase(detail)
		layout.water_detail = detail
		layout_changed.emit(layout)
		note.text = "Вода в области удалена." if depth == 0 else "Область обновлена · глубина %d/4." % depth
	else:
		note.text = "Обведите область удерживая ЛКМ, затем отпустите кнопку."
	_cancel_lasso()

func _cancel_lasso() -> void:
	lasso_active = false
	lasso_points.clear()
	lasso_screen.clear()
	lasso_overlay.queue_redraw()

func _unhandled_input(event: InputEvent) -> void:
	if not active or scatter_window.visible or clear_confirm.visible:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_ESCAPE:
				if stroke_active:
					_cancel_stroke()
				elif lasso_active:
					_cancel_lasso()
				else:
					set_editing(false)
			KEY_F8: set_editing(false)
			KEY_DELETE: _delete_selected()
			KEY_D:
				if event.ctrl_pressed:
					_duplicate_selection()
			KEY_G:
				if event.ctrl_pressed:
					if event.shift_pressed:
						_ungroup_selection()
					else:
						_group_selection()
			KEY_F:
				if is_instance_valid(selected_node):
					orbit_center = selected_node.global_position
					_orbit()
			KEY_Z:
				if event.ctrl_pressed:
					if event.shift_pressed:
						_redo()
					else:
						_undo()
			KEY_Y:
				if event.ctrl_pressed:
					_redo()
		return
	if event is InputEventMouseMotion:
		if _is_brush() or _tool() == Sculpt.CLIFF:
			terrain_cursor = _map_point(event.position)
			if _tool() == ScatterBrush.TOOL:
				_refresh_scatter_ghost()
		if event.button_mask & MOUSE_BUTTON_MASK_RIGHT:
			orbit_yaw -= event.relative.x * 0.006
			orbit_pitch = clampf(orbit_pitch - event.relative.y * 0.006, -PI / 2.0, -0.18)
			_orbit()
		elif event.button_mask & MOUSE_BUTTON_MASK_MIDDLE or (event.button_mask & MOUSE_BUTTON_MASK_LEFT and Input.is_physical_key_pressed(KEY_SPACE)):
			var unit := camera.size / get_viewport().get_visible_rect().size.y
			orbit_center -= (camera.basis.x * event.relative.x - Vector3.FORWARD.rotated(Vector3.UP, orbit_yaw) * event.relative.y) * unit
			_orbit()
		elif dragging and is_instance_valid(selected_node):
			var point := _map_point(event.position) + drag_offset
			if _valid_point(point.x, point.y):
				var shift := (point - drag_start) * Valley.CELL
				_preview_translation(_bound_translation(Vector3(shift.x, 0.0, shift.y)))
		return
	if not event is InputEventMouseButton:
		return
	if event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		var factor := 0.9 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.1
		if camera.projection == Camera3D.PROJECTION_PERSPECTIVE:
			camera_distance = clampf(camera_distance * factor, 4.0, 100.0)
			_orbit()
		else:
			camera.size = clampf(camera.size * factor, 8.0, 80.0)
	elif event.button_index == MOUSE_BUTTON_LEFT:
		if not event.pressed:
			_end_drag()
		elif not Input.is_physical_key_pressed(KEY_SPACE):
			_click_map(event.position, event.shift_pressed)

func _ray(screen: Vector2, mask: int) -> Dictionary:
	var start := camera.project_ray_origin(screen)
	var end := start + camera.project_ray_normal(screen) * 180.0
	return camera.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(start, end, mask))

func _map_point(screen: Vector2) -> Vector2:
	var hit := _ray(screen, 16)
	if not hit.is_empty():
		return Vector2(hit.position.x, hit.position.z) / Valley.CELL
	var step: Variant = Plane(Vector3.UP, 0.0).intersects_ray(camera.project_ray_origin(screen), camera.project_ray_normal(screen))
	return Vector2(step.x, step.z) / Valley.CELL if step != null else Vector2(-100, -100)

func _valid_point(x: Variant, y: Variant, size := Vector2i.ZERO) -> bool:
	var bounds := _map_size() if size == Vector2i.ZERO else size
	return (x is float or x is int) and (y is float or y is int) and float(x) >= 0.0 and float(y) >= 0.0 and float(x) < bounds.x and float(y) < bounds.y

func _click_map(screen: Vector2, additive := false) -> void:
	if environment_panel.visible or performance_tools.panel.visible:
		return
	var tool := _tool()
	if tool == 3 and not additive and _grab_axis(screen):
		return
	var point := _map_point(screen)
	if tool == ZONE_TOOL:
		if _valid_point(point.x, point.y):
			stage_three.add_zone(point)
		return
	if _is_brush() or tool == Sculpt.CLIFF:
		if _valid_point(point.x, point.y):
			if tool == Sculpt.CLIFF:
				_place_cliff(point)
			else:
				_begin_stroke(point)
		return
	if tool == WATER_LEVEL:
		_set_pond_level(point)
		return
	if tool in [CAVE, ARCH, FIREFLIES] and layout.objects.size() < MAX_OBJECTS and _valid_point(point.x, point.y):
		_remember()
		var kind: String = {CAVE: "cave", ARCH: "rock_arch", FIREFLIES: "fireflies"}[tool]
		layout.objects.append({"kind": kind, "c": floori(point.x), "r": floori(point.y), "x": point.x, "y": point.y, "s": scale_box.value, "rot": angle.value})
		_objects_edited()
		_select_object(layout.objects.size() - 1)
		return
	if tool == WATER_LASSO:
		lasso_active = _valid_point(point.x, point.y)
		if lasso_active:
			_extend_lasso(screen)
		return
	var hit := _ray(screen, 8) if tool in [0, 3, 4] else {}
	var index := int(hit.collider.get_meta("workshop_index", -1)) if not hit.is_empty() else -1
	if tool in [3, 4] or (tool == 0 and index >= 0):
		if tool == 0:
			mode.select(mode.get_item_index(3))
		_select_object(index, additive)
		if index < 0 or additive:
			return
		if tool == 4:
			_delete_selected()
		else:
			dragging = true
			drag_start = _object_point(layout.objects[index])
			drag_offset = drag_start - point
			_capture_origins()
	elif _valid_point(point.x, point.y):
		_edit_cell(Vector2i(point.floor()), point)

func _object_point(object: Dictionary) -> Vector2:
	return Vector2(float(object.get("x", float(object.c) + 0.5)), float(object.get("y", float(object.r) + 0.5)))

func _clear_selection() -> void:
	if active_axis >= 0:
		_preview_translation(Vector3.ZERO)
		movement_origins.clear()
	active_axis = -1
	lasso_overlay.queue_redraw()
	_end_drag()
	selected_index = -1
	if stage_three.editor:
		stage_three.sync()
	selected_indices.clear()
	selected_node = null
	_clear_wire()
	position_panel.hide()
	rotation_panel.hide()
	object_scroll.custom_minimum_size.y = 94

func _select_object(index: int, additive := false, retain := false) -> void:
	if additive and index < 0:
		return
	if not retain:
		if not additive and not selected_indices.has(index):
			selected_indices.clear()
		if index < 0 or not terrain.workshop_nodes.has(index):
			selected_indices.clear()
		else:
			var group := str(layout.objects[index].get("group_id", ""))
			var members: Array[int] = [index]
			if not group.is_empty():
				members.clear()
				for i in range(layout.objects.size()):
					if layout.objects[i].get("group_id", "") == group and terrain.workshop_nodes.has(i):
						var node: Node3D = terrain.workshop_nodes[i]
						if node.visible and not node.get_meta("workshop_pick_blocked", false):
							members.append(i)
			var remove := additive and selected_indices.has(index)
			for member in members:
				if remove:
					selected_indices.erase(member)
				elif not selected_indices.has(member):
					selected_indices.append(member)
	_select_primary(index)

func _select_primary(index: int) -> void:
	_clear_wire()
	selected_index = index if selected_indices.has(index) else (-1 if selected_indices.is_empty() else selected_indices[-1])
	selected_node = terrain.workshop_nodes.get(selected_index)
	position_panel.visible = is_instance_valid(selected_node)
	stage_three.sync()
	rotation_panel.visible = position_panel.visible
	if not position_panel.visible:
		return
	index = selected_index
	var object: Dictionary = layout.objects[index]
	syncing_properties = true
	angle.set_value_no_signal(float(object.get("rot", 0)))
	pitch_angle.set_value_no_signal(float(object.get("pitch", 0)))
	roll_angle.set_value_no_signal(float(object.get("roll", 0)))
	scale_box.set_value_no_signal(float(object.get("s", 1)))
	syncing_properties = false
	_sync_position()
	_draw_selection_wire()
	note.text = "Выбрано: %d · Shift добавляет и снимает выделение." % selected_indices.size()

func _axis_projection(axis: int) -> Vector2:
	var direction := Vector3.ZERO
	direction[axis] = 1.0
	var at := selected_node.global_position
	return camera.unproject_position(at + direction) - camera.unproject_position(at)

func _axis_direction(projection: Vector2, axis: int) -> Vector2:
	return projection.normalized() if projection.length() >= 2.0 else [Vector2.RIGHT, Vector2.UP, Vector2.DOWN][axis]

func _draw_axis_handles() -> void:
	if not active or _tool() != 3 or not is_instance_valid(selected_node) or camera.is_position_behind(selected_node.global_position):
		return
	var center := camera.unproject_position(selected_node.global_position)
	for axis in range(3):
		var direction := _axis_direction(_axis_projection(axis), axis)
		var tip := center + direction * 65.0
		var color: Color = AXIS_COLORS[axis]
		lasso_overlay.draw_line(center + direction * 12.0, tip, color, 3.0, true)
		lasso_overlay.draw_colored_polygon(PackedVector2Array([tip, tip - direction * 11 + direction.orthogonal() * 5,
			tip - direction * 11 - direction.orthogonal() * 5]), color)
		lasso_overlay.draw_string(ThemeDB.fallback_font, tip + direction * 8 + Vector2(-4, 5), ["X", "Y", "Z"][axis], HORIZONTAL_ALIGNMENT_LEFT, -1, 14, color)

func _grab_axis(screen: Vector2) -> bool:
	if not is_instance_valid(selected_node) or camera.is_position_behind(selected_node.global_position):
		return false
	var center := camera.unproject_position(selected_node.global_position)
	var best := 9.0
	for axis in range(3):
		var projection := _axis_projection(axis)
		var direction := _axis_direction(projection, axis)
		var nearest := Geometry2D.get_closest_point_to_segment(screen, center + direction * 22.0, center + direction * 69.0)
		var distance := screen.distance_to(nearest)
		if distance < best:
			best = distance
			active_axis = axis
			axis_screen = direction
			metres_per_pixel = 1.0 / maxf(12.0, projection.length())
	if active_axis < 0:
		return false
	axis_mouse = screen
	axis_origin = selected_node.position
	_capture_origins()
	return true

func _drag_axis(screen: Vector2) -> void:
	if not is_instance_valid(selected_node):
		return
	var delta := Vector3.ZERO
	delta[active_axis] = (screen - axis_mouse).dot(axis_screen) * metres_per_pixel
	_preview_translation(_bound_translation(delta))

func _finish_axis() -> void:
	active_axis = -1
	if is_instance_valid(selected_node):
		_commit_translation(selected_node.position - axis_origin)
	movement_origins.clear()

func _clear_wire() -> void:
	selection_shapes.clear()
	lasso_overlay.queue_redraw()

func _draw_selection_wire() -> void:
	for index in selected_indices:
		var node: Node3D = terrain.workshop_nodes.get(index)
		if not is_instance_valid(node):
			continue
		var colliders := node.find_children("*", "CollisionShape3D", true, false)
		var physical := false
		for collider: CollisionShape3D in colliders:
			physical = physical or (collider.get_parent().collision_layer & 1) != 0
		for collider: CollisionShape3D in colliders:
			var layer: int = collider.get_parent().collision_layer
			if not collider.shape or collider.disabled or layer == 0 or layer == Physics.JUMP_BARRIER or physical and (layer & 1) == 0:
				continue
			var mesh := collider.shape.get_debug_mesh()
			if not mesh or mesh.get_surface_count() == 0:
				continue
			var vertices: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
			var unique := {}
			for vertex in vertices:
				unique[vertex.snapped(Vector3.ONE * 0.0001)] = true
			selection_shapes.append({"collider": collider, "vertices": PackedVector3Array(unique.keys())})
	lasso_overlay.queue_redraw()

func _draw_selection_contour() -> void:
	if not active:
		return
	for entry in selection_shapes:
		var collider: CollisionShape3D = entry.collider
		if not is_instance_valid(collider):
			continue
		var points := PackedVector2Array()
		for vertex: Vector3 in entry.vertices:
			var point := collider.global_transform * vertex
			if not camera.is_position_behind(point):
				points.append(camera.unproject_position(point))
		if points.size() >= 3:
			var outline := Geometry2D.convex_hull(points)
			lasso_overlay.draw_polyline(outline, Color("#261e12"), 4.0, true)
			lasso_overlay.draw_polyline(outline, Color("#ffd477"), 2.0, true)

func _sync_position() -> void:
	for axis in range(3):
		position_fields[axis].set_value_no_signal(selected_node.position[axis])

func _capture_origins() -> void:
	movement_origins.clear()
	for index in selected_indices:
		movement_origins[index] = terrain.workshop_nodes[index].position

func _bound_translation(delta: Vector3) -> Vector3:
	var limit := Vector3(_map_size().x * Valley.CELL - 0.01, 64.0, _map_size().y * Valley.CELL - 0.01)
	var low := Vector3(-INF, -INF, -INF)
	var high := Vector3(INF, INF, INF)
	for index in selected_indices:
		var node: Node3D = terrain.workshop_nodes[index]
		var at: Vector3 = movement_origins.get(index, node.position)
		low = low.max(Vector3(0.0, -64.0, 0.0) - at)
		high = high.min(limit - at)
	return delta.clamp(low, high)

func _preview_translation(delta: Vector3) -> void:
	for index: int in movement_origins:
		if terrain.workshop_nodes.has(index):
			terrain.workshop_nodes[index].position = movement_origins[index] + delta
	if is_instance_valid(selected_node):
		_sync_position()

func _move_axis(axis: int, value: float) -> void:
	if not is_instance_valid(selected_node):
		return
	var delta := Vector3.ZERO
	delta[axis] = value - selected_node.position[axis]
	_commit_translation(_bound_translation(delta))

func _commit_translation(delta: Vector3) -> void:
	if delta.is_zero_approx():
		return
	_remember()
	for index in selected_indices:
		var object: Dictionary = layout.objects[index]
		if not is_zero_approx(delta.x) or not is_zero_approx(delta.z):
			_set_object_point(object, _object_point(object) + Vector2(delta.x, delta.z) / Valley.CELL)
		if not is_zero_approx(delta.y):
			var node: Node3D = terrain.workshop_nodes[index]
			var base: Vector3 = movement_origins.get(index, node.position)
			object.world_y = clampf(base.y + delta.y, -64.0, 64.0)
	_objects_edited()
	_select_primary(selected_index)

func _set_object_point(object: Dictionary, point: Vector2) -> void:
	object.x = point.x
	object.y = point.y
	object.c = floori(point.x)
	object.r = floori(point.y)
	object.erase("cliff_base")

func _end_drag() -> void:
	if not dragging:
		return
	dragging = false
	if is_instance_valid(selected_node) and movement_origins.has(selected_index):
		_commit_translation(selected_node.position - movement_origins[selected_index])
	movement_origins.clear()

func _remember() -> void:
	redo.clear()
	undo.append(layout.duplicate(true))
	if undo.size() > 32:
		undo.pop_front()

func _group_selection() -> void:
	if selected_indices.size() < 2:
		return
	_remember()
	var id := _new_id()
	for index in selected_indices:
		layout.objects[index].group_id = id
	_objects_edited()
	_select_primary(selected_index)
	note.text = "Группа создана · объектов: %d." % selected_indices.size()

func _ungroup_selection() -> void:
	if selected_indices.is_empty():
		return
	var groups := {}
	for index in selected_indices:
		var group := str(layout.objects[index].get("group_id", ""))
		if not group.is_empty():
			groups[group] = true
	if groups.is_empty():
		return
	_remember()
	for object in layout.objects:
		if groups.has(object.get("group_id", "")):
			object.erase("group_id")
	_objects_edited()
	_select_primary(selected_index)
	note.text = "Группа разобрана."

func _duplicate_selection() -> void:
	if selected_indices.is_empty() or layout.objects.size() + selected_indices.size() > MAX_OBJECTS:
		return
	_remember()
	var copies: Array[int] = []
	var groups := {}
	for index in selected_indices:
		var object: Dictionary = layout.objects[index].duplicate(true)
		object.editor_id = _new_id()
		var old_group := str(object.get("group_id", ""))
		if not old_group.is_empty():
			if not groups.has(old_group):
				groups[old_group] = _new_id()
			object.group_id = groups[old_group]
		var point := (_object_point(object) + Vector2(0.35, 0.35)).clamp(Vector2.ZERO, Vector2(_map_size()) - Vector2.ONE * 0.005)
		_set_object_point(object, point)
		copies.append(layout.objects.size())
		layout.objects.append(object)
	selected_indices = copies
	_objects_edited()
	_select_primary(copies[-1])

func _delete_selected() -> void:
	if selected_indices.is_empty():
		return
	_end_drag()
	_remember()
	var indexes := selected_indices.duplicate()
	indexes.sort()
	indexes.reverse()
	_clear_selection()
	for index in indexes:
		layout.objects.remove_at(index)
	_objects_edited()
	note.text = "Удалено объектов: %d." % indexes.size()

func _apply_properties() -> void:
	if syncing_properties or transform_slider_dragging or selected_index < 0:
		return
	_remember()
	layout.objects[selected_index].s = scale_box.value
	layout.objects[selected_index].rot = angle.value
	layout.objects[selected_index].pitch = pitch_angle.value
	layout.objects[selected_index].roll = roll_angle.value
	_objects_edited()
	_select_object(selected_index, false, true)

func _edit_cell(cell: Vector2i, point := Vector2(-1, -1)) -> void:
	var tool := _tool()
	if tool == 0 and layout.objects.size() >= MAX_OBJECTS:
		return
	_remember()
	var key := "%d,%d" % [cell.x, cell.y]
	match tool:
		0:
			if point.x < 0:
				point = Vector2(cell) + Vector2(0.5, 0.5)
			layout.objects.append({"kind": "kit", "model": selected_model,
				"c": cell.x, "r": cell.y, "x": point.x, "y": point.y, "s": scale_box.value, "rot": angle.value})
		5, 6:
			var step := 1 if tool == 5 else -1
			layout.elev[key] = clampi(int(layout.elev.get(key, 0)) + step, 0, 6)
		7, 8:
			if tool == 7:
				layout.water[key] = 1
			else:
				layout.water.erase(key)
			var start := cell * Valley.SUBDIVISIONS
			for y in range(start.y, start.y + Valley.SUBDIVISIONS):
				for x in range(start.x, start.x + Valley.SUBDIVISIONS):
					layout.water_detail.erase("%d,%d" % [x, y])
		11: layout.paths[key] = true
		12: layout.paths.erase(key)
		9: layout.spawns = [{"c": cell.x, "r": cell.y}]
	if tool == 0:
		_objects_edited()
		_select_object(layout.objects.size() - 1)
	else:
		layout_changed.emit(layout)
		note.text = "Клетка %d, %d. Сохраните карту перед выходом." % [cell.x + 1, cell.y + 1]

func _undo() -> void:
	if stroke_active:
		_cancel_stroke()
		return
	_end_drag()
	if undo.is_empty():
		note.text = "Отменять пока нечего."
		return
	var previous := layout
	redo.append(layout.duplicate(true))
	_clear_selection()
	layout = undo.pop_back()
	_sync_environment()
	_emit_history(previous)
	note.text = "Последнее действие отменено."

func _redo() -> void:
	if redo.is_empty() or stroke_active or dragging:
		return
	var previous := layout
	undo.append(layout.duplicate(true))
	_clear_selection()
	layout = redo.pop_back()
	_sync_environment()
	_emit_history(previous)
	note.text = "Действие повторено."

func _restore_recovery() -> void:
	var recovered := _read_layout(RECOVERY_PATH)
	if not recovered.is_empty():
		_clear_selection()
		_remember()
		layout = recovered
		_normalize_ids(layout)
		_sync_environment()
		layout_changed.emit(layout)
		note.text = "Черновик восстановлен."

func _clear_location() -> void:
	_cancel_lasso()
	_cancel_stroke()
	_clear_selection()
	_remember()
	var environment: Dictionary = layout.environment
	layout = _empty_layout(_map_size())
	layout.environment = environment
	layout.bare = true
	_sync_environment()
	layout_changed.emit(layout)
	note.text = "Локация очищена. Ctrl+Z вернёт прежнюю карту."

func _save_layout() -> void:
	if _write_layout(SAVE_PATH) == OK:
		recovery_clock.stop()
		if FileAccess.file_exists(RECOVERY_PATH):
			DirAccess.remove_absolute(RECOVERY_PATH)
		restore_button.hide()
		note.text = "Карта сохранена на этом устройстве."
	else:
		note.text = "Не удалось сохранить карту."

func _write_layout(path: String) -> Error:
	var staged := path + ".new"
	var file := FileAccess.open(staged, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	var written := file.store_string(JSON.stringify(layout))
	file.close()
	return DirAccess.rename_absolute(staged, path) if written else ERR_FILE_CANT_WRITE

func _load_layout() -> Dictionary:
	var stored := _read_layout(SAVE_PATH)
	if not stored.is_empty():
		return stored
	var bundled := _read_layout(SANCTUARY_PATH)
	return bundled if not bundled.is_empty() else _empty_layout()

func _empty_layout(size := Vector2i(WIDTH, HEIGHT)) -> Dictionary:
	return {
		"cols": size.x, "rows": size.y, "zones": _ground_zones(size), "spawns": [{"c": mini(13, size.x - 1), "r": mini(13, size.y - 1)}],
		"elev": {}, "water": {}, "water_detail": {}, "height_samples": {}, "paths": {}, "environment": {},
		"objects": [],
	}
