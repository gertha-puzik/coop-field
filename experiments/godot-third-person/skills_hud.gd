extends VBoxContainer

const Olive := preload("res://olive_theme.gd")
const LABELS := {"land": "Скорость передвижения", "swim": "Скорость плавания", "energy": "Запас энергии", "food": "Насыщаемость", "carry": "Грузоподъёмность"}
const HOW := {"land": "сек. бега по суше с Shift", "swim": "сек. плавания на глубине 4", "energy": "потраченных ед. энергии", "food": "ед. энергии и комфорта от предметов", "carry": "сек. с весом от %s%% лимита"}
var rows := {}
var summary := {}
var unavailable := Label.new()
var skills_tabs := TabContainer.new()

func build(close: Callable) -> void:
	var heading := HBoxContainer.new()
	add_child(heading)
	var title := Label.new()
	title.text = "Навыки"
	title.add_theme_font_size_override("font_size", 26)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_child(title)
	var button := Button.new()
	button.text = "×"
	button.pressed.connect(close)
	heading.add_child(button)
	add_child(unavailable)
	unavailable.text = "Загрузка навыков…"
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 14)
	add_child(columns)
	skills_tabs.custom_minimum_size.x = 450
	columns.add_child(skills_tabs)
	var base := VBoxContainer.new()
	base.name = "Базовые"
	base.add_theme_constant_override("separation", 7)
	skills_tabs.add_child(base)
	var personal := Label.new()
	personal.name = "Личные"
	personal.text = "Личные навыки пока в разработке."
	personal.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	personal.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	skills_tabs.add_child(personal)
	var bonuses := VBoxContainer.new()
	bonuses.add_theme_constant_override("separation", 12)
	var aside := PanelContainer.new()
	aside.add_theme_stylebox_override("panel", Olive.box(Color("#353823"), Olive.BORDER, 14, 12))
	aside.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	columns.add_child(aside)
	aside.add_child(bonuses)
	var caption := Label.new()
	caption.text = "Прирост от навыков"
	caption.add_theme_font_size_override("font_size", 21)
	bonuses.add_child(caption)
	for id in LABELS:
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", Olive.box(Color("#41462a"), Olive.BORDER, 10, 8))
		base.add_child(card)
		var stack := VBoxContainer.new()
		card.add_child(stack)
		var name_text := Label.new()
		var bar := ProgressBar.new()
		var help := Label.new()
		name_text.add_theme_font_size_override("font_size", 17)
		bar.custom_minimum_size.y = 11
		bar.show_percentage = false
		bar.add_theme_stylebox_override("background", Olive.box(Color("#242719"), Olive.BORDER, 5, 0))
		bar.add_theme_stylebox_override("fill", Olive.box(Color("#9bae55"), Color("#cad68c"), 5, 0))
		help.add_theme_font_size_override("font_size", 13)
		help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		for node in [name_text, bar, help]:
			stack.add_child(node)
		rows[id] = [name_text, bar, help]
		var bonus := Label.new()
		bonus.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		bonuses.add_child(bonus)
		summary[id] = bonus

func render(stats: Dictionary, online: bool) -> void:
	var data: Dictionary = stats.get("skills", {})
	var rules: Dictionary = stats.get("skillRules", {})
	var available := not data.is_empty() and not rules.is_empty()
	unavailable.visible = not available
	unavailable.text = "Загрузка навыков…" if online else "Навыки синхронизируются с сервером. Подключись к онлайн-комнате."
	skills_tabs.get_parent().visible = available
	if not available:
		return
	for id: String in LABELS:
		var skill: Dictionary = data.get(id, {})
		var rule: Dictionary = rules.get(id, {})
		var fields: Array = rows[id]
		var level := int(skill.get("level", 0))
		var difficulty := float(skill.get("difficulty", 1))
		var progress := float(skill.get("progress", 0))
		fields[0].text = "%s · Ур. %d · %s" % [LABELS[id], level, "Макс." if level >= 10 else _number(progress) + "% · ×" + _number(difficulty)]
		fields[1].value = 100 if level >= 10 else progress
		var how: String = HOW[id]
		if id == "carry":
			how = (how % rule.get("load", 50)) + ". При полном весе в движении +%s%% за %s сек." % [_number(rule.get("fullGain", 0)), _number(float(rule.get("fullEvery", 0)) * difficulty)]
		fields[2].text = "" if level >= 10 else "+%s%% за %s %s" % [_number(rule.get("gain", 0)), _number(float(rule.get("every", 0)) * difficulty), how]
		summary[id].text = "%s  +%s%s" % ["Эффекты предметов" if id == "food" else LABELS[id], _number(skill.get("bonus", 0)), " ед." if id in ["energy", "carry"] else "%"]

func _number(value: float) -> String:
	return str(snappedf(value, 0.01)).trim_suffix(".0").replace(".", ",")
