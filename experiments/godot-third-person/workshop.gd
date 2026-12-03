extends CanvasLayer

signal layout_changed(layout: Dictionary)
signal editing_changed(enabled: bool)

const Valley = preload("res://valley.gd")
const SAVE_PATH := "user://workshop-map.json"
const WIDTH := 26
const HEIGHT := 20
const TOOLS := ["Дерево", "Камень", "Растение", "Переместить", "Удалить", "Поднять землю", "Опустить землю", "Вода", "Убрать воду", "Точка появления", "Пучок травы", "Нарисовать тропу", "Вернуть траву", "Изменить размер и поворот"]
const KINDS := ["tree", "stone", "plant"]

var layout: Dictionary
var undo: Array[Dictionary] = []
var panel := PanelContainer.new()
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
	camera.position = Vector3(WIDTH * Valley.CELL * 0.71, 70, HEIGHT * Valley.CELL * 0.5)
	camera.rotation.x = -PI / 2.0
	add_child(camera)
	add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE)
	panel.offset_left = -300
	panel.offset_top = 16
	panel.offset_right = -16
	panel.offset_bottom = -16
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#24372c")
	style.set_corner_radius_all(10)
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		style.set_content_margin(side, 16)
	panel.add_theme_stylebox_override("panel", style)
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 8)
	panel.add_child(list)
	var title := Label.new()
	title.text = "Редактор локации"
	title.add_theme_font_size_override("font_size", 22)
	list.add_child(title)
	for caption in TOOLS:
		mode.add_item(caption)
	mode.item_selected.connect(func(_index: int) -> void:
		moving_index = -1
		note.text = "Выберите клетку левой кнопкой мыши.")
	list.add_child(mode)
	_number(list, "Поворот новых объектов", angle, -180.0, 180.0, 15.0, 0.0)
	_number(list, "Размер новых объектов", scale_box, 0.5, 2.0, 0.1, 1.0)
	_button(list, "Отменить последнее", _undo)
	_button(list, "Сохранить карту", _save_layout)
	_button(list, "Тестировать карту", func() -> void: set_editing(false))
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	list.add_child(note)
	panel.hide()

func _number(list: VBoxContainer, caption: String, input: SpinBox, low: float, high: float, step: float, value: float) -> void:
	var label := Label.new()
	label.text = caption
	list.add_child(label)
	input.min_value = low
	input.max_value = high
	input.step = step
	input.value = value
	list.add_child(input)

func _button(list: VBoxContainer, caption: String, action: Callable) -> void:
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
	if (mode.selected < KINDS.size() or mode.selected == 10) and index >= 0:
		note.text = "В этой клетке уже есть объект."
		return
	if mode.selected == 3 and moving_index < 0:
		moving_index = index
		note.text = "Выберите новое место." if index >= 0 else "Сначала выберите объект."
		return
	if mode.selected == 3 and index >= 0:
		note.text = "Выберите свободную клетку."
		return
	if mode.selected in [4, 13] and index < 0:
		return
	undo.append(layout.duplicate(true))
	if undo.size() > 32:
		undo.pop_front()
	var key := "%d,%d" % [cell.x, cell.y]
	match mode.selected:
		0, 1, 2, 10:
			objects.append({"kind": "grass" if mode.selected == 10 else KINDS[mode.selected], "c": cell.x, "r": cell.y,
				"s": scale_box.value, "rot": angle.value})
		3:
			objects[moving_index].c = cell.x
			objects[moving_index].r = cell.y
			moving_index = -1
		4:
			objects.remove_at(index)
		5, 6:
			var step := 1 if mode.selected == 5 else -1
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
	var staged := SAVE_PATH + ".new"
	var file := FileAccess.open(staged, FileAccess.WRITE)
	if file == null:
		note.text = "Не удалось открыть файл карты."
		return
	var written := file.store_string(JSON.stringify(layout))
	file.close()
	var error := DirAccess.rename_absolute(staged, SAVE_PATH) if written else ERR_FILE_CANT_WRITE
	note.text = "Карта сохранена на этом устройстве." if error == OK else "Не удалось сохранить карту."

func _load_layout() -> Dictionary:
	if FileAccess.file_exists(SAVE_PATH):
		var stored: Variant = JSON.parse_string(FileAccess.get_file_as_string(SAVE_PATH))
		if stored is Dictionary and stored.get("cols") == WIDTH and stored.get("rows") == HEIGHT and stored.get("objects") is Array and stored.get("spawns") is Array and stored.get("elev") is Dictionary and stored.get("water") is Dictionary:
			stored.paths = stored.get("paths", {})
			return stored
	return {
		"cols": WIDTH, "rows": HEIGHT,
		"zones": [{"kind": "green", "c0": 0, "r0": 0, "c1": WIDTH - 1, "r1": HEIGHT - 1}],
		"spawns": [{"c": 13, "r": 13}],
		"elev": {"12,8": 1, "13,8": 1, "14,8": 2},
		"water": {}, "paths": {},
		"objects": [{"kind": "tree", "c": 10, "r": 9}, {"kind": "tree", "c": 16, "r": 8},
			{"kind": "stone", "c": 15, "r": 11}, {"kind": "plant", "c": 11, "r": 11}],
	}
