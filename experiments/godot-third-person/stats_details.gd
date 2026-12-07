extends PanelContainer

const Olive := preload("res://olive_theme.gd")
const Card := preload("res://status_effect_card.gd")
const GOLD := Color("#d4cb8c")
const TEXT := Color("#f0ead8")
const POSITIVE := Color("#a4b07e")
const WARNING := Color("#c6a685")
const TILE := Color("#353b24")

var status
var tabs := TabBar.new()
var scroll := ScrollContainer.new()
var pages: Array[VBoxContainer] = []
var effect_cards := {}
var empty_effects: Label
var energy_number: Label
var comfort_number: Label
var energy_meter: ProgressBar
var comfort_meter: Control
var comfort_value := 0.0
var comfort_gradient := GradientTexture2D.new()
var recovery_state: Label
var prognosis: Label
var recovery_breakdown: Label
var summary: Label
var history: Label
var mechanics: Label

func build(effects, close: Callable) -> void:
	status = effects
	theme = Olive.create()
	theme.default_font_size = 15
	add_theme_stylebox_override("panel", Olive.box(Color("#282d1d"), WARNING, 17, 16))
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 12)
	add_child(body)
	var header := HBoxContainer.new()
	body.add_child(header)
	var title := _label(header, "Характеристики", 21, GOLD)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var exit := Button.new()
	exit.text = "×"
	exit.tooltip_text = "Закрыть характеристики"
	exit.custom_minimum_size = Vector2(32, 31)
	exit.pressed.connect(close)
	header.add_child(exit)
	tabs.add_theme_stylebox_override("tab_selected", Olive.box(Color("#707c4f"), Color.TRANSPARENT, 7, 7))
	tabs.add_theme_stylebox_override("tab_unselected", Olive.box(Color("#343922"), Color.TRANSPARENT, 7, 7))
	tabs.add_theme_color_override("font_selected_color", TEXT)
	tabs.add_theme_color_override("font_unselected_color", GOLD)
	body.add_child(tabs)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(scroll)
	var page_stack := VBoxContainer.new()
	page_stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(page_stack)
	for caption in ["Обзор", "Эффекты", "История"]:
		tabs.add_tab(caption)
		var rows := VBoxContainer.new()
		rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		rows.add_theme_constant_override("separation", 12)
		page_stack.add_child(rows)
		pages.append(rows)
	tabs.tab_changed.connect(_select)
	var meters := HBoxContainer.new()
	meters.add_theme_constant_override("separation", 8)
	pages[0].add_child(meters)
	var energy := _tile(meters, "Энергия")
	var comfort := _tile(meters, "Комфорт")
	energy_number = _label(energy, "", 25, TEXT)
	comfort_number = _label(comfort, "", 25, TEXT)
	energy_meter = _meter(energy)
	comfort_meter = Control.new()
	comfort_meter.custom_minimum_size.y = 10
	comfort_meter.mouse_filter = Control.MOUSE_FILTER_IGNORE
	comfort.add_child(comfort_meter)
	var ramp := Gradient.new()
	ramp.colors = PackedColorArray([Color("#b65d51"), GOLD, Color("#374f99")])
	ramp.offsets = PackedFloat32Array([0, 0.5, 1])
	comfort_gradient.gradient = ramp
	comfort_meter.draw.connect(_draw_comfort)
	var forecast := _tile(pages[0], "Прогноз восстановления")
	recovery_state = _label(forecast, "", 15, POSITIVE)
	prognosis = _label(forecast, "", 15, TEXT)
	recovery_breakdown = _label(forecast, "", 13, TEXT)
	var help := Button.new()
	help.text = "Как работают характеристики ▾"
	help.alignment = HORIZONTAL_ALIGNMENT_LEFT
	pages[0].add_child(help)
	mechanics = _label(pages[0], "", 13, TEXT)
	mechanics.hide()
	help.pressed.connect(func() -> void: mechanics.visible = not mechanics.visible)
	summary = _label(_tile(pages[1], "Итоговые модификаторы"), "", 14, TEXT)
	var cards := VBoxContainer.new()
	cards.add_theme_constant_override("separation", 8)
	pages[1].add_child(cards)
	empty_effects = _label(cards, "Сейчас нет активных эффектов.", 14, TEXT)
	for id in Card.ICON:
		var card := Card.new()
		cards.add_child(card)
		effect_cards[id] = card
	history = _label(_tile(pages[2], "Использованные предметы"), "", 14, TEXT)
	_select(0)

func _select(index: int) -> void:
	for i in pages.size():
		pages[i].visible = i == index
	scroll.set_deferred("scroll_vertical", 0)

func _label(parent: Container, content: String, points: int, color: Color) -> Label:
	var label := Label.new()
	label.text = content
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", points)
	label.add_theme_color_override("font_color", color)
	parent.add_child(label)
	return label

func _tile(parent: Container, caption: String) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", Olive.box(TILE, Color.TRANSPARENT, 11, 10))
	parent.add_child(panel)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 6)
	panel.add_child(rows)
	_label(rows, caption, 15, GOLD)
	return rows

func _meter(parent: Container) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.custom_minimum_size.y = 7
	bar.show_percentage = false
	bar.add_theme_stylebox_override("background", Olive.box(Color("#242719"), Color.TRANSPARENT, 4, 0))
	bar.add_theme_stylebox_override("fill", Olive.box(GOLD, Color.TRANSPARENT, 4, 0))
	parent.add_child(bar)
	return bar

func set_comfort(value: float) -> void:
	if not is_equal_approx(value, comfort_value):
		comfort_value = value
		comfort_meter.queue_redraw()

func _draw_comfort() -> void:
	var width := comfort_meter.size.x
	comfort_meter.draw_texture_rect(comfort_gradient, Rect2(3, 2, maxf(0.0, width - 6.0), 6), false)
	var x := lerpf(3.0, width - 3.0, clampf(comfort_value / 100.0, 0.0, 1.0))
	comfort_meter.draw_circle(Vector2(x, 5), 4.5, TEXT, true, -1.0, true)

func render_effects(recovery: float) -> void:
	summary.text = "Восстановление энергии  %+.0f%%\nСкорость от эффектов  %+.0f%%" % [(recovery - 1.0) * 100.0, status.modifier()]
	var count := 0
	for i in status.rules.order.size():
		var id: String = status.rules.order[i]
		var card: PanelContainer = effect_cards[id]
		if card.get_index() != i + 1:
			card.get_parent().move_child(card, i + 1)
		card.visible = status.active(id)
		if card.visible:
			count += 1
			card.render(id, status)
	empty_effects.visible = count == 0
