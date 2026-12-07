extends Button

const Paw := preload("res://assets/footprint-paw.svg")
const Frame := preload("res://olive_theme.gd")
const EMPTY := Color("#827939")
const ITEM_GOLD := Color("#f2d18f")

var data := {}
var item: Texture2D
var count := ""
var key_badge := ""
var marked := false
var compact := false
var hit_proxy := false
var tooltip_item := {}
var plain: StyleBoxFlat
var glowing: StyleBoxFlat

func configure(size_hint: Vector2, small: bool) -> void:
	compact = small
	custom_minimum_size = size_hint
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	plain = Frame.box(Color("#373a20"), Color("#79733d"), 12 if small else 19, 4)
	plain.set_border_width_all(2)
	glowing = Frame.box(Color("#484622"), Color("#ffe7a0"), 12 if small else 19, 4)
	glowing.set_border_width_all(2)
	glowing.shadow_color = Color("#e7ca5265")
	glowing.shadow_size = 7
	add_theme_stylebox_override("normal", plain)
	add_theme_stylebox_override("hover", glowing)
	add_theme_stylebox_override("pressed", glowing)
	add_theme_stylebox_override("focus", Frame.box(Color.TRANSPARENT, ITEM_GOLD, 12))

func update_item(texture: Texture2D, quantity: String, selected: bool) -> void:
	if item != texture or count != quantity or marked != selected:
		item = texture
		count = quantity
		marked = selected
		add_theme_stylebox_override("normal", glowing if marked else plain)
		queue_redraw()

func _draw() -> void:
	if hit_proxy:
		return
	var side := minf(size.x, size.y) * (0.65 if item else 0.4)
	var texture := item if item else Paw
	var dimensions := Vector2(texture.get_size())
	dimensions *= side / maxf(dimensions.x, dimensions.y)
	draw_texture_rect(texture, Rect2((size - dimensions) * 0.5, dimensions), false, Color.WHITE if item else EMPTY)
	var font := get_theme_default_font()
	if not key_badge.is_empty():
		var tag := Frame.box(Color("#24261a"), Color("#a09552"), 5)
		draw_style_box(tag, Rect2(7, 5, 19, 19))
		draw_string(font, Vector2(12, 19), key_badge, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, ITEM_GOLD)
	if not count.is_empty():
		var text_size := 14 if compact else 19
		var width := font.get_string_size(count, HORIZONTAL_ALIGNMENT_LEFT, -1, text_size).x
		draw_string(font, Vector2(size.x - width - 9, size.y - 9), count, HORIZONTAL_ALIGNMENT_LEFT, -1, text_size, ITEM_GOLD)

func _get_drag_data(_position: Vector2) -> Variant:
	var owner_ui := get_meta("inventory_ui") as Control
	var payload: Dictionary = owner_ui._drag_payload(data)
	if payload.is_empty():
		return null
	if item:
		var preview := TextureRect.new()
		preview.texture = item
		preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		preview.size = Vector2(46, 46)
		preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_drag_preview(preview)
	return payload

func _can_drop_data(_position: Vector2, payload: Variant) -> bool:
	return (get_meta("inventory_ui") as Control)._can_drop(payload, data)

func _drop_data(_position: Vector2, payload: Variant) -> void:
	(get_meta("inventory_ui") as Control)._drop_on(payload, data)

func set_item_tooltip(definition: Dictionary) -> void:
	if definition == tooltip_item:
		return
	tooltip_item = definition
	tooltip_text = str(definition.get("name", "Предмет")) if not definition.is_empty() else ""

func _make_custom_tooltip(_text: String) -> Object:
	var info := PanelContainer.new()
	info.add_theme_stylebox_override("panel", Frame.box(Color("#2e3020"), ITEM_GOLD, 11, 10))
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 5)
	info.add_child(rows)
	var title := Label.new()
	title.text = tooltip_text
	title.add_theme_font_size_override("font_size", 17)
	title.add_theme_color_override("font_color", ITEM_GOLD)
	rows.add_child(title)
	var description := str(tooltip_item.get("description", "")).strip_edges()
	if not description.is_empty():
		var body := Label.new()
		body.custom_minimum_size.x = 240
		body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		body.text = description
		rows.add_child(body)
	var lines := PackedStringArray()
	for effect in [["energyRestore", "Энергия"], ["comfortRestore", "Комфорт"]]:
		var gain := float(tooltip_item.get(effect[0], 0.0))
		if gain > 0.0:
			lines.append("%s +%s%s" % [effect[1], str(snappedf(gain, 0.01)).replace(".", ","), " п. п." if effect[0] == "comfortRestore" else ""])
	var stats := Label.new()
	stats.text = "Без эффектов" if lines.is_empty() else "\n".join(lines)
	stats.add_theme_color_override("font_color", Color("#c6dc9b"))
	rows.add_child(stats)
	if tooltip_item.has("weight"):
		var weight := Label.new()
		weight.text = "Вес %.2f" % float(tooltip_item.weight)
		rows.add_child(weight)
	return info
