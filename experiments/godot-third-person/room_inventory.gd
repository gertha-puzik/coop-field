extends Control

signal opened_changed(open: bool)

const Olive := preload("res://olive_theme.gd")
const Visuals := preload("res://room_item_visuals.gd")
const Slot := preload("res://inventory_slot.gd")
const Paw := preload("res://assets/footprint-paw.svg")
const ROOT := "/cfg/inventory"
const ERRORS := {
	"weight_limit": "Превышен допустимый вес.", "no_free_slot": "В сумке нет свободного места.",
	"mouth_full": "В пасти уже есть предмет.", "empty_mouth": "Пасть пуста.",
	"too_far": "Подойди ближе.",
	"not_on_field": "Дождись входа в Долину.", "stale_inventory": "Инвентарь обновился. Повтори действие.",
	"not_consumable": "Этот предмет нельзя использовать.", "stats_full": "Энергия и комфорт уже полные.",
	"slot_occupied": "В этом слоте лежит другой предмет.", "item_gone": "Предмет уже подобрали.", "stack_full": "Стопка заполнена.", "auth_required": "Сессия истекла. Войди заново в лаунчере.",
}
var room: CanvasLayer
var visuals := Visuals.new()
var fetch := HTTPRequest.new()
var mutate := HTTPRequest.new()
var timer := Timer.new()
var inventory := {}
var field := {}
var definitions := {}
var character := ""
var source := {}
var slots := {"bag": [], "hotbar": []}
var hotbar := HBoxContainer.new()
var hotbar_frame := PanelContainer.new()
var panel := PanelContainer.new()
var weight := Label.new()
var hotbar_weight := Label.new()
var weight_meter := ProgressBar.new()
var backdrop := Control.new()
var context := PopupMenu.new()
var menu_item := {}
var mouth_slot := Slot.new()
var held_badge := Slot.new()
var mouth_proxy := Slot.new()
var mouth_row := HBoxContainer.new()
var mouth_status := HBoxContainer.new()
var hint := Label.new()
var notice := Label.new()
var mouth_text := Label.new()
var heading: Label
var heading_font: Font
var mouth_caption := Label.new()
var offer_popup := PanelContainer.new()
var offer_caption := Label.new()
var incoming_offer := {}
var status_ttl := 0.0
var render_elapsed := 0.0
var active_slot := 0
var next_inventory := 0
var fetch_path := ""
var submitting := false
var submitted_action := ""
var target := ""

func build(host: CanvasLayer) -> void:
	room = host
	theme = Olive.create()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for request in [fetch, mutate]:
		request.max_redirects = 0
		request.timeout = 6.0
		request.body_size_limit = 4 * 1024 * 1024
		add_child(request)
	add_child(visuals)
	add_child(timer)
	timer.wait_time = 0.6
	timer.timeout.connect(_poll)
	fetch.request_completed.connect(_received)
	mutate.request_completed.connect(_committed)

	_build_backdrop()
	_build_hotbar()
	_build_panel()
	_build_offer_popup()
	context.theme = theme
	context.add_theme_stylebox_override("panel", _frame(Color("#35361b"), Color("#a09249"), 14, 8))
	context.add_theme_font_size_override("font_size", 18)
	context.add_theme_constant_override("v_separation", 12)
	context.id_pressed.connect(_run_context_action)
	add_child(context)
	_wire_slot(mouth_proxy, {"area": "mouth", "index": 0}, Vector2(44, 44), true)
	add_child(mouth_proxy)
	mouth_proxy.hit_proxy = true
	mouth_proxy.flat = true
	mouth_proxy.focus_mode = Control.FOCUS_NONE
	mouth_proxy.hide()
	panel.hide()
	hide()

func _frame(fill: Color, edge: Color, radius: int, margin: int) -> StyleBoxFlat:
	var style := Olive.box(fill, edge, radius, margin)
	style.set_border_width_all(2)
	style.shadow_color = Color("#11140a95")
	style.shadow_size = 6
	return style

func _build_backdrop() -> void:
	add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	var capture := BackBufferCopy.new()
	capture.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT
	backdrop.add_child(capture)
	var tint := ColorRect.new()
	var shader := ShaderMaterial.new()
	shader.shader = preload("res://inventory_blur.gdshader")
	tint.material = shader
	tint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	backdrop.add_child(tint)
	tint.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.hide()

func _build_hotbar() -> void:
	var dock := CenterContainer.new()
	add_child(dock)
	dock.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dock.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	dock.grow_vertical = Control.GROW_DIRECTION_BEGIN
	dock.offset_bottom = -14
	hotbar_frame.add_theme_stylebox_override("panel", _frame(Color("#2d2f1af5"), Color("#a29250"), 21, 10))
	dock.add_child(hotbar_frame)
	var contents := VBoxContainer.new()
	contents.add_theme_constant_override("separation", 6)
	hotbar_frame.add_child(contents)
	for label in [hint, notice]:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.add_theme_font_size_override("font_size", 13)
		contents.add_child(label)
		label.hide()
	contents.add_child(mouth_row)
	_wire_slot(held_badge, {"area": "mouth", "index": 0}, Vector2(39, 37), true)
	mouth_row.add_child(held_badge)
	mouth_row.add_child(mouth_text)
	mouth_text.add_theme_font_size_override("font_size", 14)
	mouth_row.hide()
	contents.add_child(hotbar)
	hotbar.add_theme_constant_override("separation", 8)
	for index in 5:
		_slot(hotbar, "hotbar", index)
	hotbar_weight.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hotbar_weight.add_theme_font_size_override("font_size", 13)
	contents.add_child(hotbar_weight)

func _build_panel() -> void:
	var center := CenterContainer.new()
	add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.offset_bottom = -90
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(panel)
	panel.add_theme_stylebox_override("panel", _frame(Color("#303219fa"), Color("#a09249"), 27, 20))
	panel.draw.connect(_draw_panel_leaves)
	var contents := VBoxContainer.new()
	contents.add_theme_constant_override("separation", 14)
	panel.add_child(contents)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 11)
	contents.add_child(header)
	var emblem := TextureRect.new()
	emblem.texture = Paw
	emblem.modulate = Olive.GOLD
	emblem.custom_minimum_size = Vector2(34, 34)
	emblem.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	emblem.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	header.add_child(emblem)
	var title := Label.new()
	title.text = "Инвентарь"
	var serif := SystemFont.new()
	serif.font_names = PackedStringArray(["Georgia", "DejaVu Serif", "Times New Roman"])
	serif.font_weight = 700
	heading = title
	heading_font = serif
	set_pobeda_enabled(false)
	title.add_theme_font_size_override("font_size", 34)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	var meter_frame := PanelContainer.new()
	meter_frame.add_theme_stylebox_override("panel", _frame(Color("#2b2e19"), Color("#867d40"), 18, 8))
	var meter_row := HBoxContainer.new()
	meter_row.add_theme_constant_override("separation", 10)
	meter_frame.add_child(meter_row)
	meter_row.add_child(weight)
	weight_meter.show_percentage = false
	weight_meter.custom_minimum_size = Vector2(142, 15)
	weight_meter.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	weight_meter.add_theme_stylebox_override("background", Olive.box(Color("#252814"), Color("#756d37"), 8, 0))
	weight_meter.add_theme_stylebox_override("fill", Olive.box(Color("#9bab43"), Color("#bcc864"), 8, 0))
	meter_row.add_child(weight_meter)
	header.add_child(meter_frame)
	_button(header, "✕", func() -> void: toggle(false))
	var well := PanelContainer.new()
	well.add_theme_stylebox_override("panel", _frame(Color("#292c17"), Color("#82763d"), 21, 13))
	contents.add_child(well)
	var bag := GridContainer.new()
	bag.columns = 5
	bag.add_theme_constant_override("h_separation", 10)
	bag.add_theme_constant_override("v_separation", 10)
	well.add_child(bag)
	for index in 10:
		_slot(bag, "bag", index)
	contents.add_child(mouth_status)
	_wire_slot(mouth_slot, {"area": "mouth", "index": 0}, Vector2(45, 41), true)
	mouth_status.add_child(mouth_slot)
	mouth_status.add_child(mouth_caption)
	mouth_caption.text = "В пасти пусто"

func set_pobeda_enabled(enabled: bool) -> void:
	if is_instance_valid(heading):
		heading.add_theme_font_override("font", ThemeDB.get_default_theme().default_font if enabled else heading_font)

func _draw_panel_leaves() -> void:
	_draw_branch(Vector2(6, panel.size.y - 9), Vector2(0.66, -1.0))
	_draw_branch(Vector2(panel.size.x - 6, panel.size.y - 9), Vector2(-0.66, -1.0))
	_draw_branch(Vector2(5, 14), Vector2(0.9, -0.6))

func _draw_branch(base: Vector2, direction: Vector2) -> void:
	var axis := direction.normalized()
	var across := axis.orthogonal()
	panel.draw_line(base, base + axis * 42, Color("#8b803d"), 1.5, true)
	for index in 5:
		var root_point := base + axis * (6 + index * 7)
		var sign_value := -1.0 if index % 2 else 1.0
		var tip := root_point + axis * 13 + across * sign_value * 13
		var middle := root_point.lerp(tip, 0.5)
		var rib := (tip - root_point).normalized().orthogonal()
		var leaf := PackedVector2Array([root_point, middle - rib * 4, tip, middle + rib * 4])
		panel.draw_colored_polygon(leaf, Color("#918440") if index % 2 else Color("#6c6d32"))
		panel.draw_line(root_point, tip, Color("#a59952"), 0.8, true)

func _button(parent: Container, caption: String, action: Callable) -> void:
	var button := Button.new()
	button.text = caption
	button.pressed.connect(action)
	parent.add_child(button)

func _wire_slot(button: Button, slot: Dictionary, size_hint: Vector2, compact: bool) -> void:
	button.configure(size_hint, compact)
	button.data = slot
	button.set_meta("inventory_ui", self)
	button.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			_open_context(slot)
			button.accept_event())

func _slot(parent: Container, area: String, index: int) -> void:
	var button := Slot.new()
	var compact := area == "hotbar"
	_wire_slot(button, {"area": area, "index": index}, Vector2(69, 62) if compact else Vector2(122, 96), compact)
	if compact:
		button.key_badge = str(index + 1)
	button.pressed.connect(func() -> void: _choose_slot(area, index))
	parent.add_child(button)
	slots[area].append(button)

func start() -> void:
	visuals.origin = room.session.server_origin
	show()
	notice.text = ""
	notice.hide()
	hint.text = ""
	hint.hide()
	active_slot = 0
	_refresh_slots()
	timer.start()
	_poll()

func stop() -> void:
	timer.stop()
	fetch.cancel_request()
	mutate.cancel_request()
	submitting = false
	submitted_action = ""
	inventory.clear()
	field.clear()
	definitions.clear()
	character = ""
	source.clear()
	target = ""
	_refresh_offers([])
	next_inventory = 0
	fetch_path = ""
	visuals.clear()
	_set_open(false)
	hide()

func toggle(open: bool) -> void:
	_set_open(open)
	room._update_input()

func _set_open(open: bool) -> void:
	panel.visible = open
	backdrop.visible = open
	hint.visible = not open and not hint.text.is_empty()
	context.hide()
	source.clear()
	opened_changed.emit(open)

func handle_key(key: int) -> bool:
	if key == KEY_B:
		toggle(not panel.visible)
	elif key == KEY_ESCAPE and panel.visible:
		toggle(false)
	elif key in [KEY_F, KEY_G] and not panel.visible:
		_update_target(field.get("ground", []))
		if target.is_empty():
			_status("Рядом нет предмета.")
		else:
			_world_action({"action": "take" if key == KEY_F else "mouth", "id": target})
	elif key >= KEY_1 and key <= KEY_5:
		active_slot = key - KEY_1
		source.clear()
	else:
		return false
	return true

func _poll() -> void:
	if not room.connected or not fetch_path.is_empty() or submitting:
		return
	var now := Time.get_ticks_msec()
	var world := not character.is_empty() and now < next_inventory
	fetch_path = ROOT + ("/world" if world else "")
	if not character.is_empty():
		fetch_path += "?characterId=" + character.uri_encode() + "&catId=" + room.own_id
	if room.session.inventory_request(fetch, fetch_path) != OK:
		fetch_path = ""
		_status("Инвентарь пока недоступен.")

func _received(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	var was_world := fetch_path.begins_with(ROOT + "/world")
	fetch_path = ""
	if not room.connected:
		return
	var data: Variant = JSON.parse_string(body.get_string_from_utf8()) if result == HTTPRequest.RESULT_SUCCESS else null
	if code != 200 or not data is Dictionary:
		if not was_world:
			_status(ERRORS.get(str(data.get("reason", "")) if data is Dictionary else "", "Не удалось обновить инвентарь."))
		return
	if data.get("inventory") is Dictionary:
		_apply_inventory(data.inventory)
		next_inventory = Time.get_ticks_msec() + 2700
	elif data.get("world") is Dictionary:
		field = data.world if str(data.world.get("selfId", "")) == room.own_id and data.world.get("room") else {}
		_refresh_offers(field.get("offers", []))

func _apply_inventory(data: Dictionary) -> void:
	var version := int(data.get("version", -1))
	var previous := int(inventory.get("version", -1))
	if version < previous:
		return
	if version != previous:
		source.clear()
	inventory = data
	character = str(data.characterId)
	definitions.clear()
	for item: Dictionary in data.get("items", []):
		definitions[str(item.id)] = item
	weight.text = "Вес %.2f / %.2f" % [float(data.weight), float(data.maxWeight)]
	hotbar_weight.text = weight.text
	weight_meter.max_value = maxf(1.0, float(data.maxWeight))
	weight_meter.value = float(data.weight)

func _post(endpoint: String, data: Dictionary) -> void:
	if submitting or character.is_empty() or not room.connected:
		return
	data.characterId = character
	data.catId = int(room.own_id)
	data.version = int(inventory.version)
	submitted_action = str(data.get("action", ""))
	submitting = room.session.inventory_request(mutate, ROOT + endpoint, HTTPClient.METHOD_POST, data) == OK
	if not submitting:
		_status("Не удалось отправить действие.")

func _world_action(data: Dictionary) -> void:
	if not field.is_empty():
		_post("/world", data)
	else:
		_status("Дождись синхронизации с Долиной.")

func _committed(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	submitting = false
	if not room.connected:
		return
	var data: Variant = JSON.parse_string(body.get_string_from_utf8()) if result == HTTPRequest.RESULT_SUCCESS else null
	if code == 200 and data is Dictionary and data.get("ok") == true:
		if data.get("inventory") is Dictionary:
			_apply_inventory(data.inventory)
		if submitted_action in ["accept", "cancel"]:
			_refresh_offers([])
		source.clear()
		_status("Готово.")
	else:
		next_inventory = 0
		var reason := str(data.get("reason", "")) if data is Dictionary else ""
		if submitted_action == "hold" and reason in ["item_gone", "invalid_action"]:
			_status("«Взять в пасть» из слота станет доступно после обновления сервера.")
		else:
			_status(ERRORS.get(reason, "Действие не выполнено."))
	submitted_action = ""
	_poll()

func _status(text: String) -> void:
	notice.text = text
	notice.visible = not text.is_empty()
	status_ttl = 3.0

func _choose_slot(area: String, index: int) -> void:
	var to := {"area": area, "index": index}
	if area == "hotbar":
		active_slot = index
	if not panel.visible:
		return
	if not source.is_empty() and source != to:
		_post("/move", {"from": source, "to": to})
	else:
		source = to if _stack(to) != null and source != to else {}

func _stack(slot: Dictionary) -> Variant:
	var rows: Array = inventory.get(slot.area, [])
	return rows[slot.index] if int(slot.index) < rows.size() else null

func _slot_item(slot: Dictionary) -> Variant:
	return inventory.get("mouth") if slot.area == "mouth" else _stack(slot)

func _drag_payload(slot: Dictionary) -> Dictionary:
	var stack: Variant = _slot_item(slot)
	if submitting or stack == null or (slot.area != "mouth" and not panel.visible):
		return {}
	return {"inventory": get_instance_id(), "from": slot, "item": str(stack.itemId), "version": int(inventory.version)}

func _can_drop(payload: Variant, to: Dictionary) -> bool:
	if submitting or not payload is Dictionary or payload.get("inventory") != get_instance_id() or payload.from == to or to.area == "mouth":
		return false
	return payload.version == int(inventory.get("version", -1)) and (panel.visible or payload.from.area == "mouth")

func _drop_on(payload: Dictionary, to: Dictionary) -> void:
	if not _can_drop(payload, to):
		return
	if payload.from.area == "mouth":
		_world_action({"action": "stash", "to": to, "expectedItemId": payload.item})
	else:
		_post("/move", {"from": payload.from, "to": to})

func _open_context(slot: Dictionary) -> void:
	var stack: Variant = _slot_item(slot)
	if stack == null or submitting or (not panel.visible and Input.mouse_mode != Input.MOUSE_MODE_VISIBLE):
		return
	var item: Dictionary = definitions.get(str(stack.itemId), {})
	menu_item = {"slot": slot, "id": str(stack.itemId), "version": int(inventory.version)}
	context.clear()
	if slot.area == "mouth":
		context.add_item("Выпустить из пасти", 3)
		context.add_item("Предложить другому игроку", 4)
	else:
		context.add_item("Использовать", 0)
		context.set_item_disabled(0, float(item.get("energyRestore", 0)) <= 0.0 and float(item.get("comfortRestore", 0)) <= 0.0)
		context.add_item("Взять в пасть", 1)
		context.set_item_disabled(1, inventory.get("mouth") != null)
		context.add_item("Положить на землю", 2)
	context.position = Vector2i(get_global_mouse_position())
	context.reset_size()
	context.popup()

func _run_context_action(action: int) -> void:
	if int(inventory.get("version", -1)) != menu_item.version:
		_status("Предмет изменился. Открой меню ещё раз.")
		return
	var slot: Dictionary = menu_item.slot
	var item_id: String = menu_item.id
	match action:
		0: _post("/use", {"from": slot, "itemId": item_id})
		1: _world_action({"action": "hold", "from": slot, "expectedItemId": item_id})
		2:
			for actor: Dictionary in field.get("players", []):
				if str(actor.id) == room.own_id:
					_world_action({"action": "drop", "from": slot, "x": actor.x, "y": actor.y, "expectedItemId": item_id})
					return
		3: _world_action({"action": "release", "expectedItemId": item_id})
		4: _offer()

func _offer() -> void:
	var nearest: Dictionary = {}
	var best := 1.5
	var point: Vector2 = Vector2(room.player.position.x, room.player.position.z) / room.terrain.CELL
	for actor: Dictionary in field.get("players", []):
		if str(actor.id) == room.own_id or actor.get("x") == null or actor.get("y") == null:
			continue
		var distance := point.distance_to(Vector2(float(actor.x), float(actor.y)))
		if distance < best:
			best = distance
			nearest = actor
	if nearest.is_empty():
		_status("Рядом нет другого персонажа.")
	else:
		_world_action({"action": "offer", "targetId": int(nearest.id)})

func _build_offer_popup() -> void:
	offer_popup.add_theme_stylebox_override("panel", _frame(Color("#333720f5"), Olive.GOLD, 12, 9))
	offer_popup.custom_minimum_size.x = 260
	add_child(offer_popup)
	var content := VBoxContainer.new()
	offer_popup.add_child(content)
	content.add_child(offer_caption)
	offer_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	offer_caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var actions := HBoxContainer.new()
	actions.alignment = BoxContainer.ALIGNMENT_CENTER
	content.add_child(actions)
	_button(actions, "Принять", _answer_offer.bind("accept"))
	_button(actions, "Отклонить", _answer_offer.bind("cancel"))
	for button: Button in actions.get_children():
		button.focus_mode = Control.FOCUS_NONE
	var tip := Label.new()
	tip.text = "Alt — показать курсор"
	tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tip.add_theme_font_size_override("font_size", 12)
	content.add_child(tip)
	offer_popup.hide()

func _answer_offer(action: String) -> void:
	if not incoming_offer.is_empty() and not submitting:
		_world_action({"action": action, "offerId": incoming_offer.id})

func _refresh_offers(list: Array) -> void:
	incoming_offer = {} if list.is_empty() else list[0]
	if not incoming_offer.is_empty():
		var item: Dictionary = definitions.get(str(incoming_offer.get("itemId", "")), {})
		offer_caption.text = "%s хочет передать вам предмет «%s»" % [
			incoming_offer.get("name", "Игрок"), incoming_offer.get("itemName", item.get("name", "Предмет"))]
	else:
		offer_popup.hide()

func _position_offer() -> void:
	var camera := get_viewport().get_camera_3d()
	var peer: Node3D = room.peers.get(str(incoming_offer.get("fromId", "")))
	offer_popup.visible = not panel.visible and not room.menu_open and not submitting and is_instance_valid(peer) and camera != null
	if not offer_popup.visible:
		return
	var nameplate := peer.get_node_or_null("Nameplate") as Node3D
	var anchor := nameplate.global_position + Vector3.UP * 0.22 if nameplate else peer.global_position + Vector3.UP
	var screen := camera.unproject_position(anchor)
	var viewport := get_viewport_rect()
	offer_popup.visible = not camera.is_position_behind(anchor) and viewport.has_point(screen)
	offer_popup.position = (screen - Vector2(offer_popup.size.x * 0.5, offer_popup.size.y)).clamp(
		Vector2(8, 8), viewport.size - offer_popup.size - Vector2(8, 8))

func _process(delta: float) -> void:
	if not visible or not room.connected:
		return
	status_ttl -= delta
	if status_ttl <= 0.0:
		notice.hide()
	render_elapsed += delta
	_position_mouth_proxy()
	_position_offer()
	if render_elapsed < 0.12:
		return
	render_elapsed = 0.0
	var rows: Array = field.get("ground", [])
	visuals.sync(rows, field.get("players", []), definitions, room)
	if not panel.visible:
		_update_target(rows)
	hint.visible = not panel.visible and not hint.text.is_empty()
	var mouth: Variant = inventory.get("mouth")
	var held: Dictionary = definitions.get(str(mouth.itemId), {}) if mouth is Dictionary else {}
	var texture := visuals.texture_for(str(held.get("sprite", "")))
	mouth_text.text = "В пасти: %s" % held.get("name", "предмет") if mouth is Dictionary else "В пасти пусто"
	mouth_caption.text = mouth_text.text
	mouth_slot.update_item(texture, "", false)
	held_badge.update_item(texture, "", false)
	mouth_proxy.update_item(texture, "", false)
	mouth_row.visible = mouth is Dictionary and not panel.visible
	mouth_slot.tooltip_text = "Перетащи в слот" if mouth is Dictionary else ""
	held_badge.tooltip_text = mouth_slot.tooltip_text
	_refresh_slots()

func _update_target(rows: Array) -> void:
	var point: Vector2 = Vector2(room.player.position.x, room.player.position.z) / room.terrain.CELL
	var closest := 70.0
	target = ""
	hint.text = ""
	for row: Dictionary in rows:
		var position := Vector2(float(row.x), float(row.y))
		var distance := ((position - point) * Vector2(100.0, 150.0)).length()
		if distance <= closest and room.terrain.supports(position) and absf(room.player.position.y - visuals.surface_position(room.terrain, position).y) < 0.65:
			closest = distance
			target = str(row.id)
			hint.text = "%s · F в сумку · G в пасть" % definitions.get(str(row.itemId), {}).get("name", "Предмет")

func _position_mouth_proxy() -> void:
	var camera := get_viewport().get_camera_3d()
	var sprite: Sprite3D = visuals.mouths.get(room.own_id)
	mouth_proxy.visible = not panel.visible and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE and is_instance_valid(sprite) and camera != null and not camera.is_position_behind(sprite.global_position)
	if mouth_proxy.visible:
		mouth_proxy.position = camera.unproject_position(sprite.global_position) - mouth_proxy.size * 0.5

func _refresh_slots() -> void:
	for area: String in slots:
		if area == "bag" and not panel.visible:
			continue
		for index in slots[area].size():
			var button: Slot = slots[area][index]
			var slot := {"area": area, "index": index}
			var stack: Variant = _stack(slot)
			var item: Dictionary = definitions.get(str(stack.itemId), {}) if stack != null else {}
			var selected: bool = source == slot or (source.is_empty() and area == "hotbar" and index == active_slot)
			button.tooltip_text = "%s · вес %.2f" % [item.get("name", "Предмет"), float(item.get("weight", 0.0))] if stack != null else ""
			button.update_item(visuals.texture_for(str(item.get("sprite", ""))), "×%d" % int(stack.quantity) if stack != null else "", selected)
