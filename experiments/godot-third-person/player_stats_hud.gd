extends Control

signal details_requested
signal server_stats_changed

const Stats = preload("res://player_stats.gd")
const Olive := preload("res://olive_theme.gd")
const INK := Color("#fae8c9")
const PAW := preload("res://assets/footprint-paw.svg")
const ENERGY_TRACK := Rect2(27, 122, 160, 14)
const COMFORT_TRACK := Rect2(307, 47, 9, 94)
const GOLD := Color("#ffe3aa")

var stats: Stats
var status
var effects_hud := preload("res://status_effects_hud.gd").new()
var detail_effects := Label.new()
var effects_box: PanelContainer
var room: CanvasLayer
var online_stats := {}
var identity := ""
var fetch := HTTPRequest.new()
var history_fetch := HTTPRequest.new()
var poll := Timer.new()
var history := Label.new()
var history_loaded := false
var history_pending := false
var fetch_pending := false
var details_page := VBoxContainer.new()

var energy_fill := _gradient(PackedColorArray([Color("#ffe480"), Color("#ffcc3b")]))
var comfort_fill := _gradient(PackedColorArray([Color("#648cf2"), Color("#63c7bd"), Color("#ecd165"), Color("#e6534b")]))
var energy_text := Label.new()
var comfort_text := Label.new()
var detail_energy := Label.new()
var detail_comfort := Label.new()
var energy_flash := Timer.new()

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(effects_hud)
	effects_hud.build(status)
	set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	offset_left = -382
	offset_right = -16
	offset_top = -192
	offset_bottom = -16
	for request in [fetch, history_fetch]:
		request.max_redirects = 0
		request.timeout = 5
		request.body_size_limit = 256 * 1024
		add_child(request)
	fetch.request_completed.connect(_stats_response)
	history_fetch.request_completed.connect(_history_response)
	add_child(poll)
	poll.wait_time = 2.0
	poll.timeout.connect(_refresh_online)
	poll.start()
	add_child(energy_flash)
	energy_flash.one_shot = true
	stats.energy_refused.connect(func() -> void: energy_flash.start(0.85))
	var details := Button.new()
	details.text = "Подробнее  ⌃"
	details.tooltip_text = "Характеристики игрока"
	details.position = Vector2(70, 49)
	details.size = Vector2(135, 28)
	details.add_theme_font_size_override("font_size", 14)
	details.add_theme_color_override("font_color", INK)
	details.add_theme_stylebox_override("normal", _style(Color("#383b22"), Color("#efc58e"), 16))
	details.add_theme_stylebox_override("hover", _style(Color("#596033"), Color("#efc58e"), 16))
	details.pressed.connect(func() -> void: details_requested.emit())
	add_child(details)
	_label(Label.new(), "⚡ Энергия", Vector2(18, 80), Vector2(237, 29), 19)
	_label(energy_text, "", Vector2(184, 115), Vector2(68, 28), 13)
	_label(Label.new(), "Комфорт", Vector2(270, 23), Vector2(82, 20), 12)
	_label(comfort_text, "", Vector2(270, 147), Vector2(82, 20), 12)

func _label(label: Label, value: String, at: Vector2, extent: Vector2, font_size: int) -> void:
	add_child(label)
	label.text = value
	label.position = at
	label.size = extent
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_color_override("font_color", INK)
	label.add_theme_font_size_override("font_size", font_size)

func _style(background: Color, border: Color, radius: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = background
	style.border_color = border
	style.set_border_width_all(1)
	style.set_corner_radius_all(radius)
	return style

func _format(value: float) -> String:
	return str(snappedf(value, 0.01)).trim_suffix(".0").replace(".", ",")

func _refresh_online() -> void:
	if identity.is_empty():
		return
	var query := "?characterId=%s&catId=%s" % [room.inventory.character.uri_encode(), room.own_id]
	if not fetch_pending:
		fetch_pending = room.session.inventory_request(fetch, "/cfg/inventory/stats" + query) == OK
	if details_page.is_visible_in_tree() and not history_pending:
		history_pending = room.session.inventory_request(history_fetch, "/cfg/inventory/history" + query) == OK

func _stats_response(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	fetch_pending = false
	if result != HTTPRequest.RESULT_SUCCESS or code != 200 or identity.is_empty():
		return
	var packet: Variant = JSON.parse_string(body.get_string_from_utf8())
	if packet is Dictionary and packet.get("stats") is Dictionary:
		online_stats = packet.stats
		if online_stats.get("effects") is Dictionary:
			status.rules = online_stats.effects
			var remaining := float(online_stats.get("nuggetRemaining", 0.0))
			var expires := Time.get_ticks_msec() + roundi(remaining * 1000.0)
			if remaining > 0.0:
				room.nugget_until = maxi(room.nugget_until, expires)
		var skills: Dictionary = online_stats.get("skills", {})
		room.player.land_skill = 1.0 + float(skills.get("land", {}).get("bonus", 0.0)) / 100.0
		room.player.swim_skill = 1.0 + float(skills.get("swim", {}).get("bonus", 0.0)) / 100.0
		room.player.online_can_sprint = bool(online_stats.get("canSprint", true))
		server_stats_changed.emit()

func _history_response(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	history_pending = false
	if result != HTTPRequest.RESULT_SUCCESS or code != 200 or identity.is_empty():
		return
	var packet: Variant = JSON.parse_string(body.get_string_from_utf8())
	if not packet is Dictionary or not packet.get("entries") is Array:
		return
	history_loaded = true
	var rows := PackedStringArray()
	for item: Dictionary in packet.entries.slice(0, 5):
		var effects := PackedStringArray()
		if float(item.get("energy", 0)) > 0:
			effects.append("+" + _format(item.energy) + " энергии")
		if float(item.get("comfort", 0)) > 0:
			effects.append("+" + _format(item.comfort) + " п. п. комфорта")
		rows.append("%s  ·  %s" % [item.get("name", "Предмет"), ", ".join(effects)])
	history.text = "Предметы ещё не использованы." if rows.is_empty() else "\n".join(rows)

func _process(_delta: float) -> void:
	var online := is_instance_valid(room) and bool(room.connected)
	var current := "%s:%s" % [room.own_id, room.inventory.character] if online and not room.inventory.character.is_empty() else ""
	if current != identity:
		fetch.cancel_request()
		history_fetch.cancel_request()
		fetch_pending = false
		history_pending = false
		history_loaded = false
		identity = current
		online_stats.clear()
		if is_instance_valid(room):
			room.player.land_skill = 1.0
			room.player.swim_skill = 1.0
			room.player.online_can_sprint = true
		server_stats_changed.emit()
		_refresh_online()
	if not is_visible_in_tree():
		return
	effects_hud.refresh()
	var ready := not online or not online_stats.is_empty()
	var energy := float(online_stats.get("energy", 0.0)) if online else stats.energy
	var maximum := float(online_stats.get("maxEnergy", Stats.MAX_ENERGY))
	var comfort := _effective_comfort(online)
	energy_text.text = "%d / %d" % [floori(energy), roundi(maximum)] if ready else "…"
	comfort_text.text = "%s%%" % _format(comfort) if ready else "…"
	if details_page.is_visible_in_tree():
		if not online:
			history.text = "Предметы ещё не использованы."
		elif not history_loaded:
			history.text = "Загрузка истории…"
		_update_details(online, ready, energy, maximum)
	queue_redraw()

func _effective_comfort(online: bool) -> float:
	if online and not online_stats.has("baseComfort"):
		return float(online_stats.get("comfort", 0.0))
	return maxf(0.0, (float(online_stats.baseComfort) if online else stats.comfort) - stats.comfort_penalty)

func _update_details(online: bool, ready: bool, energy: float, maximum: float) -> void:
	var effects := PackedStringArray()
	for id in status.rules.order:
		if status.active(id):
			effects.append("%s · %s
%s" % [status.caption(id), status.source(id), status.summary(id)])
	if not effects.is_empty():
		var recovery := (1.0 + (float(online_stats.get("bonus", 0.0)) if online else stats.bonus()) / 100.0) * stats.recovery_factor
		effects.append("Итого · восстановление %+.0f%% · скорость от эффектов %+.0f%%" % [(recovery - 1.0) * 100.0, status.modifier()])
	effects_box.visible = not effects.is_empty()
	detail_effects.text = "

".join(effects)
	if not ready:
		detail_energy.text = "Загрузка с сервера…"
		detail_comfort.text = "Загрузка с сервера…"
		return
	var rules: Dictionary = online_stats.get("rules", {})
	var bonus := float(online_stats.get("bonus", 0.0)) if online else stats.bonus()
	detail_energy.text = "%s\nВосстанавливается в AFK и офлайн. Сейчас 1 пункт за %s сек.\nПереход между локациями −%s ед.\nБег с Shift −%s ед. за %s сек." % [
		energy_text.text, _format(float(rules.get("regenSeconds", Stats.REGEN_SECONDS)) / maxf(0.01, (1.0 + bonus / 100.0) * stats.recovery_factor)),
		_format(rules.get("travelCost", Stats.TRAVEL_COST)), _format(rules.get("sprintCost", Stats.SPRINT_COST)),
		_format(rules.get("sprintSeconds", Stats.SPRINT_SECONDS))]
	detail_energy.text += "\nПрыжок −%s ед." % _format(Stats.JUMP_COST)
	if (online_stats.get("recovering", false) if online else stats.recovering) and energy < maximum:
		detail_energy.text += "\nЭнергия восстанавливается."
	detail_comfort.text = "%s\nПредметы повышают комфорт. Выше %s%% он снижается на %s п. п. за %s мин.\nТекущий бонус к восстановлению энергии +%s%%." % [
		comfort_text.text, _format(rules.get("comfortFloor", Stats.COMFORT_FLOOR)),
		_format(rules.get("comfortLoss", Stats.COMFORT_LOSS)),
		_format(rules.get("comfortMinutes", Stats.COMFORT_SECONDS / 60.0)), _format(bonus)]

func _draw() -> void:
	if not stats:
		return
	draw_style_box(Olive.box(Color("#2d301ce9"), Color("#b49d5b"), 20), Rect2(0, 38, 366, 138))
	draw_style_box(Olive.box(Color("#363b22"), Color("#b49d5b"), 16), Rect2(266, 5, 91, 166))
	var flashing := not energy_flash.is_stopped()
	var track_color := Color("#6d211e") if flashing else Color("#242819")
	var border_color := Color("#ff7568") if flashing else Color("#827641")
	draw_style_box(Olive.box(track_color, border_color, 6), ENERGY_TRACK)
	draw_style_box(Olive.box(Color("#262c18"), Color("#827641"), 7), COMFORT_TRACK)
	var online := is_instance_valid(room) and bool(room.connected)
	var energy := float(online_stats.get("energy", 0.0)) if online else stats.energy
	var maximum := float(online_stats.get("maxEnergy", Stats.MAX_ENERGY))
	var inner := ENERGY_TRACK.grow(-2)
	inner.size.x *= clampf(energy / maxf(1.0, maximum), 0.0, 1.0)
	if inner.size.x > 0.0:
		draw_texture_rect(energy_fill, inner, false, Color("#ff6258") if flashing else Color.WHITE)
	var track := COMFORT_TRACK.grow(-2)
	draw_texture_rect(comfort_fill, track, false)
	if not online or not online_stats.is_empty():
		var comfort := _effective_comfort(online)
		var center := Vector2(track.get_center().x, lerpf(track.end.y - 3.0, track.position.y + 3.0, clampf(comfort / 100.0, 0.0, 1.0)))
		draw_arc(center, 11.0, 0, TAU, 40, GOLD, 1.0, true)
		draw_texture_rect(PAW, Rect2(center - Vector2(9, 9), Vector2(18, 18)), false, GOLD)

func _gradient(colors: PackedColorArray) -> GradientTexture2D:
	var gradient := Gradient.new()
	var offsets := PackedFloat32Array()
	for index in colors.size():
		offsets.append(float(index) / (colors.size() - 1))
	gradient.offsets = offsets
	gradient.colors = colors
	var texture := GradientTexture2D.new()
	texture.width = 1
	texture.height = 96
	texture.fill_to = Vector2.DOWN
	texture.gradient = gradient
	return texture

func _tile(parent: Container, heading: String, label: Label, minimum_width: float) -> void:
	var panel := PanelContainer.new()
	panel.custom_minimum_size.x = minimum_width
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var style := _style(Color("#323321"), Color("#81734e"), 16)
	for side in [SIDE_LEFT, SIDE_RIGHT, SIDE_TOP, SIDE_BOTTOM]:
		style.set_content_margin(side, 12)
	panel.add_theme_stylebox_override("panel", style)
	parent.add_child(panel)
	var content := VBoxContainer.new()
	panel.add_child(content)
	var title := Label.new()
	title.text = heading
	title.add_theme_color_override("font_color", GOLD)
	content.add_child(title)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_color_override("font_color", INK)
	content.add_child(label)

func build_details(close: Callable) -> void:
	details_page.add_theme_constant_override("separation", 12)
	var frame := PanelContainer.new()
	var style := _style(Color("#30311f"), Color("#e8c891"), 18)
	for side in [SIDE_LEFT, SIDE_RIGHT, SIDE_TOP, SIDE_BOTTOM]:
		style.set_content_margin(side, 14)
	frame.add_theme_stylebox_override("panel", style)
	details_page.add_child(frame)
	var contents := VBoxContainer.new()
	contents.add_theme_constant_override("separation", 10)
	frame.add_child(contents)
	var header := HBoxContainer.new()
	contents.add_child(header)
	var title := Label.new()
	title.text = "Подробнее"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_color_override("font_color", INK)
	title.add_theme_font_size_override("font_size", 22)
	header.add_child(title)
	var button := Button.new()
	button.text = "×"
	button.pressed.connect(close)
	header.add_child(button)
	var tiles := HBoxContainer.new()
	tiles.add_theme_constant_override("separation", 12)
	contents.add_child(tiles)
	_tile(tiles, "⚡ Энергия", detail_energy, 270)
	_tile(tiles, "Комфорт", detail_comfort, 270)
	history.text = "Предметы ещё не использованы."
	_tile(contents, "Активные эффекты", detail_effects, 0)
	effects_box = detail_effects.get_parent().get_parent()
	effects_box.hide()
	_tile(contents, "Использованные предметы", history, 0)
