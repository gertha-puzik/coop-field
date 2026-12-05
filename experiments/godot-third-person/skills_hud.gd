extends VBoxContainer

const Olive := preload("res://olive_theme.gd")
const LABELS := {"land": "Скорость передвижения", "swim": "Скорость плавания", "energy": "Запас энергии", "food": "Насыщаемость", "carry": "Грузоподъёмность"}
const HOW := {"land": "сек. бега по суше с Shift", "swim": "сек. плавания на глубине 4", "energy": "потраченных ед. энергии", "food": "ед. энергии и комфорта от предметов", "carry": "сек. с весом от %s%% лимита"}
const PAW := preload("res://assets/footprint-paw.svg")
const CAT := preload("res://assets/skills-cat.svg")
const ICONS := {
	"land": PAW,
	"swim": preload("res://assets/skills-pulse.svg"),
	"energy": preload("res://assets/skills-chart.svg"),
	"food": preload("res://assets/skills-leaf.svg"),
	"carry": preload("res://assets/skills-plus.svg"),
}

var rows := {}
var summary := {}
var unavailable := Label.new()
var columns := HBoxContainer.new()
var base := VBoxContainer.new()
var personal := VBoxContainer.new()

func build(close: Callable) -> void:
	var heading := HBoxContainer.new()
	add_child(heading)
	var title := _label(heading, "Навыки", 26)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var button := Button.new()
	button.text = "×"
	button.pressed.connect(close)
	heading.add_child(button)

	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 8)
	add_child(tabs)
	var group := ButtonGroup.new()
	for id in ["Базовые", "Личные"]:
		var tab := Button.new()
		tab.text = id
		tab.icon = PAW if id == "Базовые" else CAT
		tab.expand_icon = true
		tab.add_theme_constant_override("icon_max_width", 19)
		tab.toggle_mode = true
		tab.button_group = group
		tab.focus_mode = Control.FOCUS_NONE
		tab.set_pressed_no_signal(id == "Базовые")
		tab.toggled.connect(func(pressed: bool) -> void:
			if pressed:
				base.visible = id == "Базовые"
				personal.visible = not base.visible)
		tabs.add_child(tab)

	add_child(unavailable)
	unavailable.text = "Загрузка навыков…"
	columns.add_theme_constant_override("separation", 12)
	add_child(columns)
	var list := _panel(columns, Color("#303420"), 10)
	list.custom_minimum_size.x = 440
	list.add_child(base)
	list.add_child(personal)
	personal.alignment = BoxContainer.ALIGNMENT_CENTER
	personal.custom_minimum_size.y = 180
	var cat := _icon(personal, CAT, 40)
	cat.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_label(personal, "Личные навыки пока в разработке.", 15).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	personal.hide()
	base.add_theme_constant_override("separation", 6)

	var aside := _panel(columns, Color("#353823"), 10)
	aside.custom_minimum_size.x = 250
	var bonuses := VBoxContainer.new()
	bonuses.add_theme_constant_override("separation", 5)
	aside.add_child(bonuses)
	_label(bonuses, "Прирост от навыков", 21)
	for id: String in LABELS:
		_build_card(id)
		var divider := HSeparator.new()
		divider.add_theme_stylebox_override("separator", Olive.box(Color("#666542"), Color("#666542"), 0, 0))
		bonuses.add_child(divider)
		var line := HBoxContainer.new()
		bonuses.add_child(line)
		_icon(line, ICONS[id], 18)
		_label(line, "Эффекты предметов" if id == "food" else LABELS[id], 14).size_flags_horizontal = Control.SIZE_EXPAND_FILL
		summary[id] = _label(line, "", 14)

func _build_card(id: String) -> void:
	var card := _panel(base, Color("#454a2b"), 7)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 9)
	card.add_child(row)
	var badge := _panel(row, Color("#292d1c"), 4)
	badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_icon(badge, ICONS[id], 24)
	var stack := VBoxContainer.new()
	stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(stack)
	var top := HBoxContainer.new()
	var middle := HBoxContainer.new()
	stack.add_child(top)
	stack.add_child(middle)
	_label(top, LABELS[id], 16).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var level := _label(top, "", 13)
	var bar := ProgressBar.new()
	bar.custom_minimum_size.y = 8
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.show_percentage = false
	bar.add_theme_stylebox_override("background", Olive.box(Color("#252a19"), Color("#252a19"), 3, 0))
	bar.add_theme_stylebox_override("fill", Olive.box(Color("#a2ba59"), Color("#a2ba59"), 3, 0))
	middle.add_child(bar)
	var percent := _label(middle, "", 13)
	percent.custom_minimum_size.x = 44
	percent.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var help := _label(stack, "", 13)
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rows[id] = [level, bar, percent, help]

func _panel(parent: Control, color: Color, margin: int) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	panel.add_theme_stylebox_override("panel", Olive.box(color, Olive.BORDER, 12, margin))
	parent.add_child(panel)
	return panel

func _label(parent: Control, text: String, font_size: int) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	parent.add_child(label)
	return label

func _icon(parent: Control, texture: Texture2D, extent: int) -> TextureRect:
	var icon := TextureRect.new()
	icon.texture = texture
	icon.custom_minimum_size = Vector2(extent, extent)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(icon)
	return icon

func render(stats: Dictionary, online: bool) -> void:
	var data: Dictionary = stats.get("skills", {})
	var rules: Dictionary = stats.get("skillRules", {})
	var available := not data.is_empty() and not rules.is_empty()
	unavailable.visible = not available
	unavailable.text = "Загрузка навыков…" if online else "Навыки синхронизируются с сервером. Подключись к онлайн-комнате."
	columns.visible = available
	if not available:
		return
	for id: String in LABELS:
		var skill: Dictionary = data.get(id, {})
		var rule: Dictionary = rules.get(id, {})
		var fields: Array = rows[id]
		var level := int(skill.get("level", 0))
		var difficulty := float(skill.get("difficulty", 1))
		var progress := float(skill.get("progress", 0))
		fields[0].text = "Ур. %d" % level if level >= 10 else "Ур. %d · ×%s" % [level, _number(difficulty)]
		fields[1].value = 100 if level >= 10 else progress
		var how: String = HOW[id]
		if id == "carry":
			how = (how % rule.get("load", 50)) + ". При полном весе в движении +%s%% за %s сек." % [_number(rule.get("fullGain", 0)), _number(float(rule.get("fullEvery", 0)) * difficulty)]
		fields[2].text = "Макс." if level >= 10 else _number(progress) + "%"
		fields[3].visible = level < 10
		fields[3].text = "" if level >= 10 else "+%s%% за %s %s" % [_number(rule.get("gain", 0)), _number(float(rule.get("every", 0)) * difficulty), how]
		summary[id].text = "+%s%s" % [ _number(skill.get("bonus", 0)), " ед." if id in ["energy", "carry"] else "%"]

func _number(value: float) -> String:
	return str(snappedf(value, 0.01)).trim_suffix(".0").replace(".", ",")
