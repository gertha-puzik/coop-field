extends Control

const Olive := preload("res://olive_theme.gd")
const FRAME := {"wet": Color("#b88762"), "trail": Color("#b6bd80"), "nugget": Color("#b6bd80"), "shelter": Color("#e3cca3")}
const ICON := {
	"wet": preload("res://assets/status-wet.svg"),
	"trail": preload("res://assets/status-trail.svg"),
	"nugget": preload("res://assets/status-nugget.svg"),
	"shelter": preload("res://assets/status-shelter.svg"),
}
var status
var icons := {}
var labels := {}
var was_active := {}
var ordering := []
var notifications: Array[Dictionary] = []
var wet_meter := ProgressBar.new()
var notice := Label.new()
var notice_frame := PanelContainer.new()
var rail := HBoxContainer.new()
var notice_until := 0

func build(effects) -> void:
	status = effects
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	theme = Olive.create()
	theme.set_stylebox("panel", "TooltipPanel", Olive.box(Color("#313622"), Olive.GOLD, 9, 8))
	theme.set_color("font_color", "TooltipLabel", Color("#f5e8c8"))
	add_child(rail)
	rail.position = Vector2(10, -30)
	rail.add_theme_constant_override("separation", 8)
	rail.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(notice_frame)
	notice_frame.position = Vector2(10, -73)
	notice_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	notice_frame.add_child(notice)
	notice.add_theme_color_override("font_color", Olive.GOLD)
	notice.add_theme_color_override("font_shadow_color", Color("#141809"))
	notice.add_theme_constant_override("shadow_offset_y", 2)
	notice.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for id in FRAME:
		var stack := VBoxContainer.new()
		stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rail.add_child(stack)
		var icon := Button.new()
		icon.focus_mode = Control.FOCUS_NONE
		icon.custom_minimum_size = Vector2(48, 38)
		icon.icon = ICON[id]
		icon.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		icon.add_theme_color_override("icon_normal_color", FRAME[id])
		icon.add_theme_color_override("icon_hover_color", FRAME[id])
		icon.add_theme_font_size_override("font_size", 24)
		for style in ["normal", "hover", "pressed"]:
			icon.add_theme_stylebox_override(style, Olive.box(Color("#313622"), FRAME[id], 9, 4))
		icon.add_theme_color_override("font_color", FRAME[id])
		stack.add_child(icon)
		icons[id] = icon
		if id == "wet":
			wet_meter.show_percentage = false
			wet_meter.custom_minimum_size = Vector2(0, 4)
			wet_meter.mouse_filter = Control.MOUSE_FILTER_IGNORE
			wet_meter.add_theme_stylebox_override("background", Olive.box(Color("#25261a"), Color.TRANSPARENT, 2, 0))
			wet_meter.add_theme_stylebox_override("fill", Olive.box(FRAME.wet, Color.TRANSPARENT, 2, 0))
			stack.add_child(wet_meter)
		var value := Label.new()
		value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		value.add_theme_font_size_override("font_size", 12)
		value.mouse_filter = Control.MOUSE_FILTER_IGNORE
		stack.add_child(value)
		labels[id] = value

func refresh() -> void:
	if ordering != status.rules.order:
		ordering = status.rules.order.duplicate()
		for i in ordering.size():
			rail.move_child(icons[ordering[i]].get_parent(), i)
	for id in ordering:
		var active: bool = status.active(id)
		var icon: Button = icons[id]
		icon.get_parent().visible = active
		if id in ["wet", "nugget"] and active != bool(was_active.get(id, false)):
			var caption: String = status.caption(id) if active or id != "wet" else "Шерсть высохла"
			notifications.append({"id": id, "text": ("Получен эффект · " if active else "Эффект снят · ") + caption})
		was_active[id] = active
		if not active:
			continue
		var duration := "До высыхания шерсти" if id == "wet" else ("Осталось " + _timer() if id == "nugget" else "Пока действует условие")
		icon.tooltip_text = "%s\n%s\n%s\nИсточник: %s\n%s" % [status.caption(id), status.description(id), status.summary(id), status.source(id), duration]
		var value: Label = labels[id]
		value.text = {"wet": "%d%%" % ceili(status.wet), "trail": "+%s%%" % status.rules.trailSpeed, "shelter": "", "nugget": _timer()}[id]
	wet_meter.value = status.wet
	var now := Time.get_ticks_msec()
	if now >= notice_until and not notifications.is_empty():
		var message: Dictionary = notifications.pop_front()
		notice.text = message.text
		notice_frame.add_theme_stylebox_override("panel", Olive.box(Color("#303322ef"), FRAME[message.id], 9, 7))
		notice_until = now + 3000
	notice_frame.visible = now < notice_until

func _timer() -> String:
	var seconds := ceili(status.remaining())
	return "%d:%02d" % [floori(seconds / 60.0), seconds % 60]
