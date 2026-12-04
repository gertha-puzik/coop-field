extends CanvasLayer

signal layout_changed(layout: Dictionary)
signal editing_changed(enabled: bool)

const Kit = preload("res://kit_catalog.gd")
const Valley = preload("res://valley.gd")
const SAVE_PATH := "user://workshop-map.json"
const WIDTH := 26
const HEIGHT := 20
const TOOLS := ["Дерево", "Камень", "Растение", "Переместить", "Удалить", "Поднять землю", "Опустить землю", "Вода", "Убрать воду", "Точка появления", "Пучок травы", "Нарисовать тропу", "Вернуть траву", "Изменить размер и поворот"]

var layout: Dictionary
var undo: Array[Dictionary] = []
var panel := Control.new()
var palette := GridContainer.new()
var category := OptionButton.new()
var search := LineEdit.new()
var selected_model := "CommonTree_1"
var dialog := FileDialog.new()
var importing := false
var mode := OptionButton.new()
var angle := SpinBox.new()
var scale_box := SpinBox.new()
var note := Label.new()
var camera := Camera3D.new()
var active := false
var moving_index := -1

func _ready() -> void:
	layer = 8
	layout = _load_layout()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = HEIGHT * Valley.CELL + 3.0
	camera.position = Vector3(WIDTH * Valley.CELL * 0.27, 70, HEIGHT * Valley.CELL * 0.5)
	camera.rotation.x = -PI / 2.0
	add_child(camera)
	add_child(panel)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var header := _bar(Control.PRESET_TOP_WIDE, Rect2(0, 0, 0, 55))
	var tools := HBoxContainer.new()
	header.add_child(tools)
	var title := Label.new()
	title.text = "Редактор локации   ·   %d × %d" % [WIDTH, HEIGHT]
	tools.add_child(title)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_button(tools, "Отменить", _undo)
	_button(tools, "Импорт JSON", func() -> void: _pick_file(true))
	_button(tools, "Экспорт JSON", func() -> void: _pick_file(false))
	_button(tools, "Тестировать", func() -> void: set_editing(false))

	var sidebar := _bar(Control.PRESET_LEFT_WIDE, Rect2(0, 55, 340, -110))
	var columns := HBoxContainer.new()
	sidebar.add_child(columns)
	var tabs := VBoxContainer.new()
	columns.add_child(tabs)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	columns.add_child(list)
	var objects := VBoxContainer.new()
	var brushes := VBoxContainer.new()
	list.add_child(objects)
	list.add_child(brushes)
	var sections := {"Объекты": [0, 3, 4, 13], "Поверхность": [7, 8, 11, 12], "Высоты": [5, 6], "Мир": [9]}
	for caption in sections:
		var indexes: Array = sections[caption]
		var show_palette: bool = caption == "Объекты"
		_button(tabs, caption, func() -> void:
			objects.visible = show_palette
			mode.clear()
			for index in indexes:
				mode.add_item(TOOLS[index], index)
			_select_mode())
	for index in sections["Объекты"]:
		mode.add_item(TOOLS[index], index)
	mode.set_item_text(0, "Разместить модель")
	mode.item_selected.connect(func(_index: int) -> void: _select_mode())
	brushes.add_child(mode)
	var groups: Array = []
	for group in Kit.MODELS.values():
		if not groups.has(group):
			groups.append(group)
	groups.sort()
	category.add_item("Все модели")
	for group in groups:
		category.add_item(group)
	category.item_selected.connect(func(_index: int) -> void: _refresh_palette())
	objects.add_child(category)
	search.placeholder_text = "Найти модель"
	search.text_changed.connect(func(_value: String) -> void: _refresh_palette())
	objects.add_child(search)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size.y = 210
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	objects.size_flags_vertical = Control.SIZE_EXPAND_FILL
	objects.add_child(scroll)
	palette.columns = 2
	scroll.add_child(palette)
	_refresh_palette()
	_number(brushes, "Поворот", angle, -180.0, 180.0, 15.0, 0.0)
	_number(brushes, "Размер", scale_box, 0.5, 2.0, 0.1, 1.0)

	var footer := _bar(Control.PRESET_BOTTOM_WIDE, Rect2(0, -55, 0, 55))
	var foot := HBoxContainer.new()
	footer.add_child(foot)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(note)
	_button(foot, "Сохранить локацию", _save_layout)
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
	style.bg_color = Color("#24222e")
	style.border_color = Color("#504657")
	style.set_border_width_all(1)
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		style.set_content_margin(side, 8)
	bar.add_theme_stylebox_override("panel", style)
	return bar

func _select_mode() -> void:
	moving_index = -1

func _tool() -> int:
	return mode.get_selected_id()

func _refresh_palette() -> void:
	for child in palette.get_children():
		palette.remove_child(child)
		child.queue_free()
	var group := category.get_item_text(category.selected)
	var query := search.text.strip_edges().to_lower()
	for model_id: String in Kit.MODELS:
		if category.selected > 0 and Kit.MODELS[model_id] != group:
			continue
		var caption := model_id.replace("_", " ")
		if not query.is_empty() and not caption.to_lower().contains(query):
			continue
		var tile := Button.new()
		tile.text = caption
		tile.custom_minimum_size = Vector2(103, 40)
		tile.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		tile.tooltip_text = caption
		tile.pressed.connect(func() -> void:
			selected_model = model_id
			mode.select(0)
			_select_mode()
			note.text = "Выбрано: " + caption)
		palette.add_child(tile)

func _pick_file(reading: bool) -> void:
	importing = reading
	dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE if reading else FileDialog.FILE_MODE_SAVE_FILE
	if not reading:
		dialog.current_file = "wanderpaws-map.json"
	dialog.popup_centered_ratio(0.68)

func _transfer_map(path: String) -> void:
	if importing:
		var imported := _read_layout(path)
		if imported.is_empty():
			note.text = "Файл не является картой Мастерской 26 × 20."
			return
		undo.append(layout.duplicate(true))
		layout = imported
		moving_index = -1
		layout_changed.emit(layout)
		note.text = "Карта импортирована. Сохраните её, чтобы открыть при следующем запуске."
		return
	if not path.to_lower().ends_with(".json"):
		path += ".json"
	note.text = "Карта экспортирована." if _write_layout(path) == OK else "Не удалось экспортировать карту."

func _read_layout(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() > 1024 * 1024:
		return {}
	var data: Variant = JSON.parse_string(file.get_as_text())
	if not data is Dictionary or data.get("cols") != WIDTH or data.get("rows") != HEIGHT:
		return {}
	for field in ["objects", "spawns"]:
		var entries: Variant = data.get(field)
		if not entries is Array or entries.size() > WIDTH * HEIGHT:
			return {}
		for entry in entries:
			if not entry is Dictionary or not _valid_cell(entry.get("c"), entry.get("r")):
				return {}
			if field == "objects":
				var model := str(entry.get("model", ""))
				if not Kit.MODELS.has(model) and (not model.is_empty() or entry.get("kind") not in ["tree", "stone", "plant", "grass"]):
					return {}
				for property in ["s", "rot"]:
					var value: Variant = entry.get(property, 1)
					if not (value is float or value is int) or not is_finite(float(value)):
						return {}
				entry.s = clampf(float(entry.get("s", 1)), 0.5, 2.0)
				entry.erase("x")
				entry.erase("y")
	data.paths = data.get("paths", {})
	for field in ["paths", "elev", "water"]:
		var cells: Variant = data.get(field)
		if not cells is Dictionary or cells.size() > WIDTH * HEIGHT:
			return {}
		for key: String in cells:
			var parts := key.split(",")
			if parts.size() != 2 or not parts[0].is_valid_int() or not parts[1].is_valid_int() or not _valid_cell(int(parts[0]), int(parts[1])):
				return {}
			var value: Variant = cells[key]
			if field != "paths" and (not (value is float or value is int) or not is_finite(float(value)) or float(value) < 0 or float(value) > 6):
				return {}
	data.zones = _ground_zones()
	data.erase("paint")
	return data

func _valid_cell(x: Variant, y: Variant) -> bool:
	return (x is float or x is int) and (y is float or y is int) and is_finite(float(x)) and is_finite(float(y)) and float(x) == int(x) and float(y) == int(y) and Rect2i(0, 0, WIDTH, HEIGHT).has_point(Vector2i(int(x), int(y)))

func _ground_zones() -> Array:
	return [{"kind": "green", "c0": 0, "r0": 0, "c1": WIDTH - 1, "r1": HEIGHT - 1}]

func _number(list: VBoxContainer, caption: String, input: SpinBox, low: float, high: float, step: float, value: float) -> void:
	var label := Label.new()
	label.text = caption
	list.add_child(label)
	input.min_value = low
	input.max_value = high
	input.step = step
	input.value = value
	list.add_child(input)

func _button(list: Container, caption: String, action: Callable) -> void:
	var button := Button.new()
	button.text = caption
	button.pressed.connect(action)
	list.add_child(button)

func set_editing(enabled: bool) -> void:
	active = enabled
	moving_index = -1
	panel.visible = enabled
	if enabled:
		note.text = "ЛКМ — правка. Колесо — масштаб. Средняя кнопка — панорама. F8 — в игру."
		camera.make_current()
	editing_changed.emit(enabled)

func _unhandled_input(event: InputEvent) -> void:
	if not active:
		return
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode in [KEY_ESCAPE, KEY_F8]:
		set_editing(false)
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_MIDDLE:
		var units_per_pixel := camera.size / get_viewport().get_visible_rect().size.y
		camera.position -= Vector3(event.relative.x, 0, event.relative.y) * units_per_pixel
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		camera.size = clampf(camera.size * (0.9 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.1), 10.0, 65.0)
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var point := camera.project_ray_origin(event.position) / Valley.CELL
		var cell := Vector2i(floori(point.x), floori(point.z))
		if Rect2i(0, 0, WIDTH, HEIGHT).has_point(cell):
			_edit_cell(cell)
		get_viewport().set_input_as_handled()

func _edit_cell(cell: Vector2i) -> void:
	var objects: Array = layout.objects
	var index := _object_at(cell)
	var tool := _tool()
	if tool == 0 and index >= 0:
		note.text = "В этой клетке уже есть объект."
		return
	if tool == 3 and moving_index < 0:
		moving_index = index
		note.text = "Выберите новое место." if index >= 0 else "Сначала выберите объект."
		return
	if tool == 3 and index >= 0:
		note.text = "Выберите свободную клетку."
		return
	if tool in [4, 13] and index < 0:
		return
	undo.append(layout.duplicate(true))
	if undo.size() > 32:
		undo.pop_front()
	var key := "%d,%d" % [cell.x, cell.y]
	match tool:
		0:
			objects.append({"kind": "kit", "model": selected_model, "c": cell.x, "r": cell.y,
				"s": scale_box.value, "rot": angle.value})
		3:
			objects[moving_index].c = cell.x
			objects[moving_index].r = cell.y
			moving_index = -1
		4:
			objects.remove_at(index)
		5, 6:
			var step := 1 if tool == 5 else -1
			layout.elev[key] = clampi(int(layout.elev.get(key, 0)) + step, 0, 6)
		7:
			layout.water[key] = 1
		8:
			layout.water.erase(key)
		11:
			layout.paths[key] = true
		12:
			layout.paths.erase(key)
		13:
			objects[index].s = scale_box.value
			objects[index].rot = angle.value
		9:
			layout.spawns = [{"c": cell.x, "r": cell.y}]
	layout_changed.emit(layout)
	note.text = "Клетка %d, %d. Сохраните карту перед выходом." % [cell.x + 1, cell.y + 1]

func _object_at(cell: Vector2i) -> int:
	for i in range(layout.objects.size() - 1, -1, -1):
		var object: Dictionary = layout.objects[i]
		if Vector2i(int(object.c), int(object.r)) == cell:
			return i
	return -1

func _undo() -> void:
	if undo.is_empty():
		note.text = "Отменять пока нечего."
		return
	layout = undo.pop_back()
	moving_index = -1
	layout_changed.emit(layout)
	note.text = "Последнее действие отменено."

func _save_layout() -> void:
	note.text = "Карта сохранена на этом устройстве." if _write_layout(SAVE_PATH) == OK else "Не удалось сохранить карту."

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
	return {
		"cols": WIDTH, "rows": HEIGHT,
		"zones": _ground_zones(),
		"spawns": [{"c": 13, "r": 13}],
		"elev": {"12,8": 1, "13,8": 1, "14,8": 2},
		"water": {}, "paths": {},
		"objects": [{"kind": "tree", "c": 10, "r": 9}, {"kind": "tree", "c": 16, "r": 8},
			{"kind": "stone", "c": 15, "r": 11}, {"kind": "plant", "c": 11, "r": 11}],
	}
