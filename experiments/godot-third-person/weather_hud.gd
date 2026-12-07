extends Control

const DIAL := preload("res://assets/weather-dial.svg")
const LABELS := ["Солнечно", "Облачно", "Дождь", "Ветрено", "Гроза"]
const ICONS := ["☀", "☁", "🌧", "≋", "ϟ"]
const CENTER := Vector2(76, 66)

var atmosphere: Node3D
var place := Label.new()
var condition := Label.new()
var icon := Label.new()
var wind_text := Label.new()
var _weather := -1

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	offset_left = -342
	offset_right = -10
	offset_top = 8
	offset_bottom = 154
	_plate(Vector2(120, 47), Vector2(190, 41), 6, place, Color("#33351e"))
	place.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_plate(Vector2(95, 84), Vector2(237, 47), 24, condition, Color("#383c22"))
	_plate(Vector2(95, 84), Vector2(47, 47), 24, icon, Color("#515532"))
	icon.add_theme_font_size_override("font_size", 23)
	place.add_theme_font_size_override("font_size", 13)
	_plate(Vector2(155, 137), Vector2(175, 24), 12, wind_text, Color("#383c22"))
	wind_text.add_theme_font_size_override("font_size", 12)

func _plate(at: Vector2, extent: Vector2, radius: int, label: Label, color: Color) -> void:
	var panel := Panel.new()
	add_child(panel)
	panel.position = at
	panel.size = extent
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.border_color = Color("#99854e")
	style.set_border_width_all(1)
	style.set_corner_radius_all(radius)
	panel.add_theme_stylebox_override("panel", style)
	panel.add_child(label)
	label.size = extent
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_color_override("font_color", Color("#f5e6c7"))

func _process(_delta: float) -> void:
	if _weather != atmosphere.weather:
		_weather = atmosphere.weather
		condition.text = LABELS[_weather]
		icon.text = ICONS[_weather]
	var wind = atmosphere.wind
	var names := ["С", "СВ", "В", "ЮВ", "Ю", "ЮЗ", "З", "СЗ"]
	var heading := posmod(roundi(rad_to_deg(wind.breeze.angle()) / 45.0) + 2, 8)
	wind_text.text = "Ветер → %s · %d%%" % [names[heading], roundi(wind.strength * 100)]
	queue_redraw()

func _draw() -> void:
	if not is_instance_valid(atmosphere):
		return
	draw_circle(CENTER, 53, Color("#132343"))
	draw_set_transform(CENTER, -float(atmosphere.clock) / float(atmosphere.phase_duration) * PI / 2.0)
	draw_texture(DIAL, Vector2(-60, -60))
	draw_set_transform(Vector2.ZERO)
	draw_arc(CENTER, 49, 0, TAU, 72, Color("#e6a74d"), 5.0, true)
	draw_arc(CENTER, 46, 0, TAU, 72, Color("#fff0bd"), 1.0, true)
	for offset in [-49, 49]:
		var point := CENTER + Vector2(0, offset)
		draw_colored_polygon(PackedVector2Array([point + Vector2(0,-8),point + Vector2(3,0),point + Vector2(0,8),point + Vector2(-3,0)]), Color("#ffdc83"))
	var pointer := PackedVector2Array([CENTER + Vector2(-62,-8), CENTER + Vector2(-42,0), CENTER + Vector2(-62,8)])
	draw_colored_polygon(pointer, Color("#162846"))
	draw_polyline(PackedVector2Array([pointer[0],pointer[1],pointer[2],pointer[0]]), Color("#ffe6a2"), 3.0, true)

func set_place(value: String) -> void:
	place.text = value
