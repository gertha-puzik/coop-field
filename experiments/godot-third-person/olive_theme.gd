extends RefCounted

const GOLD := Color("#f1d9a6")
const SHADE := Color("#292b1d")
const BORDER := Color("#77744b")

static func box(fill: Color, edge: Color, radius := 13, margin := 10) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = edge
	style.set_border_width_all(1)
	style.set_corner_radius_all(radius)
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		style.set_content_margin(side, margin)
	return style

static func create() -> Theme:
	var theme := Theme.new()
	theme.default_font_size = 17
	for type in [&"Label", &"Button", &"OptionButton", &"CheckButton", &"CheckBox", &"LineEdit", &"PopupMenu", &"RichTextLabel"]:
		theme.set_color("font_color", type, GOLD)
		theme.set_color("font_hover_color", type, Color("#fff0c9"))
		theme.set_color("font_pressed_color", type, Color("#231f13"))
		theme.set_color("font_focus_color", type, GOLD)
	theme.set_color("default_color", "RichTextLabel", GOLD)
	for type in [&"Button", &"OptionButton", &"CheckButton"]:
		theme.set_stylebox("normal", type, box(Color("#323321"), BORDER))
		theme.set_stylebox("hover", type, box(Color("#4e4e31"), GOLD))
		theme.set_stylebox("pressed", type, box(Color("#c8bc77"), GOLD))
		theme.set_stylebox("focus", type, box(Color.TRANSPARENT, GOLD))
	theme.set_stylebox("normal", "LineEdit", box(Color("#222418"), BORDER, 7, 5))
	theme.set_stylebox("focus", "LineEdit", box(Color.TRANSPARENT, GOLD, 7, 5))
	theme.set_stylebox("panel", "PopupMenu", box(SHADE, BORDER, 9, 6))
	theme.set_stylebox("hover", "PopupMenu", box(Color("#545134"), GOLD, 7, 4))
	return theme
