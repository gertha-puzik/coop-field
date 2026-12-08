extends Control

const Olive := preload("res://olive_theme.gd")
const Card := preload("res://status_effect_card.gd")
const FRAME = Card.FRAME
const ICON = Card.ICON
var popup := Card.new()
var hovered := ""
var pinned := ""
var badges := {}
var status
var icons := {}
var labels := {}
var was_active := {}
var ordering := []
var notifications: Array[Dictionary] = []
var wet_meter := ProgressBar.new()
var notice := Label.new()
var notice_frame := PanelContainer.new()
var rail := GridContainer.new()
var notice_until := 0

func build(effects) -> void:
	status = effects
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	theme = Olive.create()
	add_child(rail)
	rail.position = Vector2(10, -43)
	rail.columns = 5
	rail.add_theme_constant_override("h_separation", 5)
	rail.add_theme_constant_override("v_separation", 4)
	rail.resized.connect(func() -> void: rail.position.y = 18.0 - rail.size.y)
	rail.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(notice_frame)
	notice_frame.position = Vector2(10, -88)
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
		icon.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		icon.mouse_entered.connect(func() -> void: hovered = id)
		icon.mouse_exited.connect(func() -> void:
			if hovered == id:
				hovered = "")
		icon.pressed.connect(func() -> void:
			pinned = "" if pinned == id else id
			hovered = "")
		icon.custom_minimum_size = Vector2(42, 38)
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
		var badge := PanelContainer.new()
		badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		badge.add_theme_stylebox_override("panel", Olive.box(Color("#242718"), FRAME[id], 6, 3))
		stack.add_child(badge)
		badges[id] = badge
		var value := Label.new()
		value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		value.add_theme_font_size_override("font_size", 12)
		value.mouse_filter = Control.MOUSE_FILTER_IGNORE
		badge.add_child(value)
		labels[id] = value
	add_child(popup)
	popup.z_index = 5
	popup.custom_minimum_size.x = 302
	popup.hide()

func refresh() -> void:
	if ordering != status.ordered_ids():
		ordering = status.ordered_ids()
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
		var value: Label = labels[id]
		value.text = {"wet": "%d%%" % ceili(status.wet), "trail": "+%s%%" % status.rules.trailSpeed, "shelter": "", "nugget": status.clock_text(status.remaining()),
			"tailwind": "%+.1f%%" % status.wind_modifier, "headwind": "%+.1f%%" % status.wind_modifier,
			"wind_dry": "+%s%%" % status.wind_dry, "storm": "−%s" % snappedf(status.weather_comfort, 0.01)}[id]
		badges[id].visible = not value.text.is_empty()
	wet_meter.value = status.wet
	var now := Time.get_ticks_msec()
	if now >= notice_until and not notifications.is_empty():
		var message: Dictionary = notifications.pop_front()
		notice.text = message.text
		notice_frame.add_theme_stylebox_override("panel", Olive.box(Color("#303322ef"), FRAME[message.id], 9, 7))
		notice_until = now + 3000
	rail.reset_size()
	notice_frame.position.y = rail.position.y - 41.0
	_refresh_popup()
	notice_frame.visible = now < notice_until and not popup.visible

func _refresh_popup() -> void:
	if not pinned.is_empty() and not status.active(pinned):
		pinned = ""
	var id := pinned if not pinned.is_empty() else hovered
	if id.is_empty() or not status.active(id) or Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and pinned.is_empty():
		popup.hide()
		return
	popup.render(id, status)
	popup.reset_size()
	var width := popup.size.x
	var viewport := get_viewport_rect().size
	var anchor: Rect2 = icons[id].get_global_rect()
	var left := clampf(anchor.get_center().x - width / 2.0, 8.0, maxf(8.0, viewport.x - width - 8.0))
	popup.global_position = Vector2(left, anchor.position.y - popup.size.y - 10.0)
	popup.show()

func close_popup() -> bool:
	var was_open := popup.visible
	pinned = ""
	hovered = ""
	popup.hide()
	return was_open

func _input(event: InputEvent) -> void:
	if not pinned.is_empty() and popup.is_visible_in_tree() and event is InputEventMouseButton and event.pressed:
		if not popup.get_global_rect().has_point(event.position) and not icons[pinned].get_global_rect().has_point(event.position):
			close_popup()
