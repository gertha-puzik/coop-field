extends VBoxContainer

signal preview_changed

const Kit = preload("res://kit_catalog.gd")
const PATH := "user://scatter-patterns.json"
const TOOL := 20
enum ScaleMode { RANGE, FROM, UP_TO }
const DEFAULT_MIN := 0.8
const DEFAULT_MAX := 1.22
var radius := SpinBox.new()
var density := SpinBox.new()
var slope := SpinBox.new()
var above_water := SpinBox.new()
var spacing := SpinBox.new()
var weight := SpinBox.new()
var scale_mode := OptionButton.new()
var scale_min := SpinBox.new()
var scale_max := SpinBox.new()
var picker := OptionButton.new()
var models := OptionButton.new()
var entries := ItemList.new()
var pattern_name := LineEdit.new()
var patterns := {}
var mix := {}
var seed_value := 3487

func _ready() -> void:
	_number("Радиус, м", radius, 0.5, 25.0, 0.5, 4.0)
	_number("Плотность, %", density, 0, 100, 1, 40)
	_number("Предельный уклон, °", slope, 0, 70, 1, 30)
	_number("Минимум над водой, м", above_water, 0, 15, 0.05, 0.0)
	add_child(picker)
	picker.item_selected.connect(_choose_pattern)
	pattern_name.placeholder_text = "Название паттерна"
	add_child(pattern_name)
	_button("Сохранить паттерн", _save)
	entries.custom_minimum_size.y = 92
	add_child(entries)
	entries.item_selected.connect(_choose_model)
	var keys := Kit.MODELS.keys()
	keys.sort()
	for id: String in keys:
		models.add_item(Kit.caption(id))
		models.set_item_metadata(models.item_count - 1, id)
	add_child(models)
	_number("Вес модели", weight, 1, 100, 1, 1)
	_number("Расстояние в категории, м", spacing, 0.05, 20, 0.05, 0.75)
	for caption in ["Размер модели · Диапазон", "Размер модели · От", "Размер модели · До"]:
		scale_mode.add_item(caption)
	scale_mode.tooltip_text = "Случайный масштаб относительно исходной модели. «От» задаёт нижнюю границу (верхняя — 100), «До» задаёт верхнюю (нижняя — 0,1)."
	add_child(scale_mode)
	_number("Размер от", scale_min, Kit.MIN_SCALE, Kit.MAX_SCALE, 0.01, DEFAULT_MIN)
	_number("Размер до", scale_max, Kit.MIN_SCALE, Kit.MAX_SCALE, 0.01, DEFAULT_MAX)
	scale_mode.item_selected.connect(func(_index: int) -> void:
		_refresh_scale_fields()
		_update_existing_model())
	scale_min.value_changed.connect(func(value: float) -> void:
		if scale_mode.selected == ScaleMode.RANGE and value > scale_max.value:
			scale_max.set_value_no_signal(value)
		_update_existing_model())
	scale_max.value_changed.connect(func(value: float) -> void:
		if scale_mode.selected == ScaleMode.RANGE and value < scale_min.value:
			scale_min.set_value_no_signal(value)
		_update_existing_model())
	radius.tooltip_text = "Радиус круга вокруг точки мазка."
	density.tooltip_text = "Число попыток размещения. Фильтры могут отклонить часть попыток."
	slope.tooltip_text = "Объекты можно ставить на поверхностях с таким или меньшим уклоном."
	above_water.tooltip_text = "Минимальная высота суши относительно глади. Вода исключена и при нуле."
	weight.tooltip_text = "Вероятность выбора равна весу модели, делённому на сумму весов всех моделей."
	spacing.tooltip_text = "Минимальное расстояние до объектов той же категории."
	for field in [radius, density, slope, above_water, weight, spacing]:
		field.get_parent().tooltip_text = field.tooltip_text
	for field in [radius, density, slope, above_water]:
		field.value_changed.connect(func(_value: float) -> void: preview_changed.emit())
	for field in [weight, spacing]:
		field.value_changed.connect(func(_value: float) -> void: _update_existing_model())
	models.item_selected.connect(func(index: int) -> void: _load_model_controls(models.get_item_metadata(index)))
	_button("Добавить или обновить модель", _add_model)
	_button("Убрать модель из паттерна", _remove_model)
	patterns = {"test1": {"radius": 4.0, "density": 40, "slope": 30, "water": 0.0,
		"mix": {"Fern_1": [4, 0.75], "Pebble_Round_1": [3, 0.60], "Mushroom_Common": [3, 0.55]}}}
	var file := FileAccess.open(PATH, FileAccess.READ)
	if file and file.get_length() <= 1024 * 1024:
		var raw: Variant = JSON.parse_string(file.get_as_text())
		if raw is Dictionary:
			for name_text in raw:
				var preset: Variant = raw[name_text]
				if preset is Dictionary and preset.get("mix") is Dictionary:
					patterns[name_text] = preset
	_refresh_patterns("test1")
	_choose_pattern(picker.selected)

func _number(caption: String, item: SpinBox, low: float, high: float, step: float, initial: float) -> void:
	var row := HBoxContainer.new()
	add_child(row)
	var label := Label.new()
	label.text = caption
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	item.custom_minimum_size.x = 78
	item.min_value = low
	item.max_value = high
	item.step = step
	item.value = initial
	row.add_child(item)

func _button(caption: String, action: Callable) -> void:
	var button := Button.new()
	button.text = caption
	button.pressed.connect(action)
	add_child(button)

func _refresh_patterns(name_text: String) -> void:
	picker.clear()
	for key: String in patterns:
		picker.add_item(key)
		if key == name_text:
			picker.select(picker.item_count - 1)

func _choose_pattern(index: int) -> void:
	if index < 0:
		return
	pattern_name.text = picker.get_item_text(index)
	var preset: Dictionary = patterns[pattern_name.text]
	for property in [["radius", radius, 4.0], ["density", density, 40.0], ["slope", slope, 30.0], ["water", above_water, 0.0]]:
		var value: Variant = preset.get(property[0], property[2])
		property[1].value = float(value) if value is float or value is int else property[2]
	mix.clear()
	for id: String in preset.mix:
		var rule: Variant = preset.mix[id]
		if Kit.MODELS.has(id) and rule is Array and rule.size() in [2, 5] and (rule[0] is int or rule[0] is float) and (rule[1] is int or rule[1] is float):
			var mode := ScaleMode.RANGE
			var low := DEFAULT_MIN
			var high := DEFAULT_MAX
			if rule.size() == 5:
				var saved_mode: Variant = rule[2]
				if (saved_mode is float or saved_mode is int) and float(saved_mode) in [0.0, 1.0, 2.0]:
					mode = int(saved_mode)
				low = _read_scale(rule[3], DEFAULT_MIN)
				high = _read_scale(rule[4], DEFAULT_MAX)
			mix[id] = [clampf(float(rule[0]), 1, 100), clampf(float(rule[1]), 0.05, 20), mode, low, high]
	_refresh_entries()
	if models.selected >= 0:
		_load_model_controls(models.get_item_metadata(models.selected))

func _refresh_entries() -> void:
	entries.clear()
	var total := 0.0
	for rule in mix.values():
		total += rule[0]
	for id: String in mix:
		entries.add_item("%s · вес %d · %.0f%%" % [Kit.caption(id), mix[id][0], 100.0 * mix[id][0] / total])
		entries.set_item_metadata(entries.item_count - 1, id)
		if models.selected >= 0 and models.get_item_metadata(models.selected) == id:
			entries.select(entries.item_count - 1)
	preview_changed.emit()

func _choose_model(index: int) -> void:
	var id: String = entries.get_item_metadata(index)
	for i in range(models.item_count):
		if models.get_item_metadata(i) == id:
			models.select(i)
			break
	_load_model_controls(id)

func _load_model_controls(id: String) -> void:
	var rule: Array = mix.get(id, [1, 0.75, ScaleMode.RANGE, DEFAULT_MIN, DEFAULT_MAX])
	weight.set_value_no_signal(rule[0])
	spacing.set_value_no_signal(rule[1])
	scale_mode.select(rule[2])
	scale_min.set_value_no_signal(rule[3])
	scale_max.set_value_no_signal(rule[4])
	_refresh_scale_fields()

func _refresh_scale_fields() -> void:
	scale_min.get_parent().visible = scale_mode.selected != ScaleMode.UP_TO
	scale_max.get_parent().visible = scale_mode.selected != ScaleMode.FROM
	if scale_mode.selected == ScaleMode.RANGE and scale_min.value > scale_max.value:
		scale_max.set_value_no_signal(scale_min.value)

func _read_scale(value: Variant, fallback: float) -> float:
	if (value is float or value is int) and is_finite(float(value)):
		return clampf(float(value), Kit.MIN_SCALE, Kit.MAX_SCALE)
	return fallback

func _model_rule() -> Array:
	return [weight.value, spacing.value, scale_mode.selected, scale_min.value, scale_max.value]

func _scale_bounds(rule: Array) -> Vector2:
	match int(rule[2]):
		ScaleMode.FROM:
			return Vector2(rule[3], Kit.MAX_SCALE)
		ScaleMode.UP_TO:
			return Vector2(Kit.MIN_SCALE, rule[4])
	return Vector2(rule[3], maxf(rule[3], rule[4]))

func _update_existing_model() -> void:
	if models.selected < 0:
		return
	var id: String = models.get_item_metadata(models.selected)
	if mix.has(id):
		mix[id] = _model_rule()
		_refresh_entries()

func _add_model() -> void:
	if models.selected >= 0:
		mix[models.get_item_metadata(models.selected)] = _model_rule()
		_refresh_entries()

func _remove_model() -> void:
	var indexes := entries.get_selected_items()
	if not indexes.is_empty():
		mix.erase(entries.get_item_metadata(indexes[0]))
		_refresh_entries()

func _save() -> void:
	var name_text := pattern_name.text.strip_edges().left(48)
	if name_text.is_empty() or mix.is_empty():
		return
	patterns[name_text] = {"radius": radius.value, "density": density.value,
		"slope": slope.value, "water": above_water.value, "mix": mix.duplicate(true)}
	var staged := PATH + ".new"
	var file := FileAccess.open(staged, FileAccess.WRITE)
	if file:
		var ok := file.store_string(JSON.stringify(patterns))
		file.close()
		if ok and DirAccess.rename_absolute(staged, PATH) == OK:
			_refresh_patterns(name_text)

func sample(terrain: Node3D, point: Vector2, occupied: Array, salt: int) -> Array:
	var result := []
	if mix.is_empty() or density.value <= 0:
		return result
	var random := RandomNumberGenerator.new()
	random.seed = salt
	var cell_size: float = terrain.CELL
	var extent := radius.value / cell_size
	var budget := clampi(roundi(PI * radius.value * radius.value * density.value / 180.0), 1, 180)
	var total := 0.0
	for rule in mix.values():
		total += rule[0]
	var nearby := {}
	for object: Dictionary in occupied:
		var id := str(object.get("model", terrain.DEFAULT_MODELS.get(object.get("kind", ""), "")))
		var at := Vector2(float(object.get("x", float(object.c) + 0.5)), float(object.get("y", float(object.r) + 0.5)))
		if at.distance_to(point) * cell_size <= radius.value + 20.0:
			var category: String = Kit.MODELS.get(id, "")
			if not category.is_empty():
				if not nearby.has(category):
					nearby[category] = []
				nearby[category].append(at)
	for i in range(budget):
		var at := point + Vector2.from_angle(random.randf() * TAU) * sqrt(random.randf()) * extent
		if not terrain.supports(at) or terrain.depth_at(at) > 0:
			continue
		var height: float = terrain.ground_height(at)
		var reference: float = terrain.water_height(at) if terrain.is_near_water(at, 0.65) else terrain.water_floor
		if not is_inf(reference) and height - reference < above_water.value:
			continue
		var gradient: Vector2 = terrain.surface_gradient(at)
		if rad_to_deg(atan(gradient.length())) > slope.value:
			continue
		var choice := random.randf() * total
		for id: String in mix:
			choice -= mix[id][0]
			if choice > 0.0:
				continue
			var category: String = Kit.MODELS[id]
			var clear := true
			for other: Vector2 in nearby.get(category, []):
				if other.distance_to(at) * cell_size < float(mix[id][1]):
					clear = false
					break
			if clear:
				if not nearby.has(category):
					nearby[category] = []
				nearby[category].append(at)
				var bounds := _scale_bounds(mix[id])
				result.append({"kind": "kit", "model": id, "x": at.x, "y": at.y,
					"c": floori(at.x), "r": floori(at.y), "rot": random.randf_range(-180, 180), "s": random.randf_range(bounds.x, bounds.y)})
			break
	return result
