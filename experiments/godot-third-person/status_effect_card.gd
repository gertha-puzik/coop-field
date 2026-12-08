extends PanelContainer

const Olive := preload("res://olive_theme.gd")
const FRAME := {"wet": Color("#c6a685"), "trail": Color("#a4b07e"), "nugget": Color("#a4b07e"), "shelter": Color("#d4cb8c"), "tailwind": Color("#a4b07e"), "headwind": Color("#c6a685"), "wind_dry": Color("#a4b07e"), "storm": Color("#c6a685")}
const ICON := {
	"wet": preload("res://assets/status-wet.svg"),
	"trail": preload("res://assets/status-trail.svg"),
	"nugget": preload("res://assets/status-nugget.svg"),
	"shelter": preload("res://assets/status-shelter.svg"),
	"tailwind": preload("res://assets/status-tailwind.svg"),
	"headwind": preload("res://assets/status-headwind.svg"),
	"wind_dry": preload("res://assets/status-wind-dry.svg"),
	"storm": preload("res://assets/status-storm.svg"),
}

var title := Label.new()
var origin := Label.new()
var description := Label.new()
var modifiers := Label.new()
var duration := Label.new()
var picture := TextureRect.new()
var effect := ""

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var body := VBoxContainer.new()
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_theme_constant_override("separation", 6)
	add_child(body)
	var header := HBoxContainer.new()
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_theme_constant_override("separation", 8)
	body.add_child(header)
	picture.custom_minimum_size = Vector2(23, 23)
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(picture)
	header.add_child(title)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_label(title, 16, Color("#f6edd7"))
	for label: Label in [origin, description, modifiers, duration]:
		body.add_child(label)
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_style_label(origin, 13, Color("#b5c18f"))
	_style_label(description, 14, Color("#e0d9c3"))
	var italic := FontVariation.new()
	italic.base_font = ThemeDB.fallback_font
	italic.variation_transform = Transform2D(Vector2.RIGHT, Vector2(-0.23, 1.0), Vector2.ZERO)
	description.add_theme_font_override("font", italic)
	_style_label(modifiers, 12, Color("#f0e2be"))
	_style_label(duration, 13, Color("#d4cb8c"))

func _style_label(label: Label, points: int, color: Color) -> void:
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", points)
	label.add_theme_color_override("font_color", color)

func render(id: String, status) -> void:
	if effect != id:
		effect = id
		var color: Color = FRAME[id]
		add_theme_stylebox_override("panel", Olive.box(Color("#33291f") if id in ["wet", "headwind", "storm"] else Color("#343922"), color, 11, 12))
		picture.texture = ICON[id]
		picture.modulate = color
		modifiers.add_theme_color_override("font_color", color.lightened(0.18))
	title.text = status.caption(id)
	origin.text = "Источник · " + status.source(id)
	description.text = status.description(id)
	modifiers.text = status.summary(id)
	duration.text = status.expiration(id)
