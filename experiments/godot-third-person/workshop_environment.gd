extends RefCounted

const OPTIONS := {"water_reflection": 2, "grass": 1, "water": 1, "rain": 1, "sky": 1, "cloud": 6, "weather": 4, "phase": 3}
const VALUES := {
	"sky_tint": ["Оттенок неба", "#ffffff"],
	"sun_color": ["Цвет света", "#ffffff"],
	"sun_power": ["Яркость солнца", 1.0, 0.0, 3.0, 0.05],
	"sun_azimuth": ["Направление солнца, °", -35.0, -180.0, 180.0, 1.0],
	"sun_pitch": ["Смещение высоты солнца, °", 0.0, -25.0, 25.0, 1.0],
	"shadows": ["Тени", true],
	"shadow_distance": ["Дальность теней, м", 38.0, 8.0, 120.0, 1.0],
	"fog": ["Плотность тумана", 1.0, 0.0, 12.0, 0.1],
	"fog_color": ["Оттенок тумана", "#ffffff"],
	"water_tint": ["Оттенок воды", "#ffffff"],
	"wave_scale": ["Сила волн на воде Renka", 1.0, 0.0, 3.0, 0.05],
	"rain_amount": ["Интенсивность дождя", 1.0, 0.0, 2.0, 0.05],
	"wind": ["Базовая сила ветра", 0.45, 0.0, 1.0, 0.05],
	"manual_wind": ["Ручной ветер", false],
	"wind_direction": ["Направление ветра, °", 0.0, -180.0, 180.0, 1.0],
	"weather_intensity": ["Локальная интенсивность непогоды", 1.0, 0.0, 2.0, 0.05],
	"wind_audio": ["Фоновый звук ветра", 0.0, 0.0, 1.0, 0.05],
	"brightness": ["Яркость изображения", 1.0, 0.5, 1.75, 0.05],
	"contrast": ["Контраст", 1.0, 0.5, 1.75, 0.05],
	"saturation": ["Насыщенность", 1.0, 0.0, 2.0, 0.05],
	"fixed_time": ["Остановить течение времени", false],
}
const GroundGrass := preload("res://ground_grass.gd")
const WATER_VALUES := {
	"shore_enabled": ["Включить береговые волны", true],
	"shore_height": ["Высота волн, м", 0.05, 0.0, 0.16, 0.01],
	"shore_speed": ["Скорость движения, м/с", 0.4, 0.05, 1.5, 0.05],
	"shore_width": ["Ширина береговой зоны, м", 2.0, 0.3, 5.0, 0.1],
	"shore_spacing": ["Расстояние между волнами, м", 0.8, 0.25, 3.0, 0.05],
	"shore_foam": ["Интенсивность пены", 0.11, 0.0, 1.0, 0.01],
}
const GRASS_VALUES := {
	"grass_density": ["Плотность покрытия", GroundGrass.DEFAULT_DENSITY, 0.0, 2.0, 0.05],
	"grass_height": ["Высота пучков ×", GroundGrass.DEFAULT_HEIGHT, 0.2, 1.25, 0.05],
	"grass_bend": ["Приминание под лапами", GroundGrass.DEFAULT_BEND, 0.0, 1.0, 0.05],
}
const PATH := "user://workshop-environment-presets.json"
const BUILT_INS := {
	"Туманный лес": {"phase": 0, "weather": 1, "fog": 4.8, "fog_color": "#a0b8ab", "sun_power": 0.65, "saturation": 0.8, "wind_audio": 0.3},
	"Солнечная долина": {"phase": 1, "weather": 0, "fog": 0.65, "sun_power": 1.2, "saturation": 1.1},
	"Ночное озеро": {"phase": 3, "weather": 0, "water": 1, "water_tint": "#a5c9f5", "sun_power": 0.75, "wind": 0.2, "wind_audio": 0.2},
}

var inputs := {}
var presets := {}
var names := OptionButton.new()
var caption := LineEdit.new()
var editor: CanvasLayer

static func sanitize(raw: Variant) -> Dictionary:
	var result := {}
	if not raw is Dictionary:
		return result
	for key in OPTIONS:
		var value: Variant = raw.get(key)
		if (value is float or value is int) and is_finite(float(value)):
			result[key] = clampi(int(value), 0, OPTIONS[key])
	for key in VALUES.merged(GRASS_VALUES).merged(WATER_VALUES):
		var value: Variant = raw.get(key)
		var rule: Array = VALUES.get(key, GRASS_VALUES.get(key, WATER_VALUES.get(key)))
		if rule[1] is bool and value is bool:
			result[key] = value
		elif rule[1] is String and value is String and Color.html_is_valid(value):
			result[key] = "#" + Color.html(value).to_html(false)
		elif rule.size() == 5 and (value is float or value is int) and is_finite(float(value)):
			result[key] = clampf(float(value), rule[2], rule[3])
	return result

func build(host: CanvasLayer, panel: VBoxContainer) -> void:
	editor = host
	var presets_bar := HBoxContainer.new()
	panel.add_child(presets_bar)
	names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	presets_bar.add_child(names)
	editor._button(presets_bar, "Применить", _apply_preset)
	caption.placeholder_text = "Название пресета"
	panel.add_child(caption)
	editor._button(panel, "Сохранить как пресет", _save_preset)
	editor._button(panel, "Применить настройки и тестировать", func() -> void:
		_apply_controls()
		editor.set_editing(false))
	presets = BUILT_INS.duplicate(true)
	var saved := FileAccess.open(PATH, FileAccess.READ)
	if saved and saved.get_length() <= 256 * 1024:
		var raw: Variant = JSON.parse_string(saved.get_as_text())
		if raw is Dictionary:
			for key in raw:
				if key is String and not BUILT_INS.has(key):
					presets[key] = sanitize(raw[key])
	_refresh("")
	var grass_title := Label.new()
	grass_title.text = "Автоматическая трава"
	panel.add_child(grass_title)
	for key in GRASS_VALUES:
		var rule: Array = GRASS_VALUES[key]
		var number := SpinBox.new()
		editor._number(panel, rule[0], number, rule[2], rule[3], rule[4], rule[1])
		inputs[key] = number
	editor._button(panel, "Применить настройки травы", _apply_controls)
	var shore_title := Label.new()
	shore_title.text = "Береговые волны"
	panel.add_child(shore_title)
	for key in WATER_VALUES:
		var rule: Array = WATER_VALUES[key]
		if rule[1] is bool:
			var check := CheckButton.new()
			check.text = rule[0]
			panel.add_child(check)
			inputs[key] = check
		else:
			var number := SpinBox.new()
			editor._number(panel, rule[0], number, rule[2], rule[3], rule[4], rule[1])
			inputs[key] = number
	editor._button(panel, "Применить настройки берега", _apply_controls)
	for key in VALUES:
		var rule: Array = VALUES[key]
		if rule[1] is bool:
			var check := CheckButton.new()
			check.text = rule[0]
			panel.add_child(check)
			inputs[key] = check
		elif rule[1] is String:
			var label := Label.new()
			label.text = rule[0]
			panel.add_child(label)
			var picker := ColorPickerButton.new()
			picker.custom_minimum_size.y = 28
			picker.edit_alpha = false
			panel.add_child(picker)
			inputs[key] = picker
		else:
			var number := SpinBox.new()
			editor._number(panel, rule[0], number, rule[2], rule[3], rule[4], rule[1])
			inputs[key] = number
	editor._button(panel, "Применить расширенные настройки", _apply_controls)

func sync(style: Dictionary) -> void:
	for key in inputs:
		var control: Control = inputs[key]
		var rule: Array = VALUES.get(key, GRASS_VALUES.get(key, WATER_VALUES.get(key)))
		var value: Variant = style.get(key, rule[1])
		if control is CheckButton:
			control.set_pressed_no_signal(value)
		elif control is ColorPickerButton:
			control.color = Color(value)
		else:
			control.set_value_no_signal(value)

func _read_controls() -> Dictionary:
	var style: Dictionary = editor.layout.environment.duplicate()
	for key in inputs:
		var control: Control = inputs[key]
		if control is CheckButton:
			style[key] = control.button_pressed
		elif control is ColorPickerButton:
			style[key] = "#" + control.color.to_html(false)
		else:
			style[key] = control.value
	return sanitize(style)

func _apply_controls() -> void:
	editor._apply_environment(_read_controls())

func _apply_preset() -> void:
	if names.selected >= 0:
		editor._apply_environment(presets[names.get_item_text(names.selected)].duplicate(), true)

func _save_preset() -> void:
	var title := caption.text.strip_edges().left(60)
	if title.is_empty() or BUILT_INS.has(title):
		editor.note.text = "Введите новое название пресета."
		return
	var written := presets.duplicate()
	var data := _read_controls()
	written[title] = data
	for key in BUILT_INS:
		written.erase(key)
	var json := JSON.stringify(written)
	var pending := PATH + ".new"
	var file := FileAccess.open(pending, FileAccess.WRITE)
	if json.to_utf8_buffer().size() > 256 * 1024 or not file or not file.store_string(json):
		editor.note.text = "Не удалось записать пресет."
		return
	file.close()
	if DirAccess.rename_absolute(pending, PATH) != OK:
		editor.note.text = "Не удалось сохранить пресет."
		return
	presets[title] = data
	_refresh(title)
	editor.note.text = "Пресет сохранён: " + title

func _refresh(preferred: String) -> void:
	names.clear()
	for key in presets:
		names.add_item(key)
		if key == preferred:
			names.select(names.item_count - 1)
