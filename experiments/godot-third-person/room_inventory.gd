extends Control

const Olive := preload("res://olive_theme.gd")
const Visuals := preload("res://room_item_visuals.gd")
const ROOT := "/cfg/inventory"
const ERRORS := {
	"weight_limit": "Превышен допустимый вес.", "no_free_slot": "В сумке нет свободного места.",
	"mouth_full": "В пасти уже есть предмет.", "empty_mouth": "Пасть пуста.",
	"too_far": "Подойди ближе.", "item_gone": "Предмет уже подобрали.",
	"not_on_field": "Дождись входа в Долину.", "stale_inventory": "Инвентарь обновился. Повтори действие.",
	"not_consumable": "Этот предмет нельзя использовать.", "stats_full": "Энергия и комфорт уже полные.",
	"stack_full": "Стопка заполнена.", "auth_required": "Сессия истекла. Войди заново в лаунчере.",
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
var panel := PanelContainer.new()
var weight := Label.new()
var hint := Label.new()
var notice := Label.new()
var mouth_text := Label.new()
var offers := HBoxContainer.new()
var status_ttl := 0.0
var render_elapsed := 0.0
var active_slot := 0
var next_inventory := 0
var fetch_path := ""
var submitting := false
var target := ""
var last_offer := ""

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

	var bottom := VBoxContainer.new()
	var center := CenterContainer.new()
	add_child(center)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	center.offset_top = -111
	center.offset_bottom = -12
	center.add_child(bottom)
	bottom.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for label in [hint, notice]:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		bottom.add_child(label)
	bottom.add_child(hotbar)
	for index in 5:
		_slot(hotbar, "hotbar", index)
	var inventory_center := CenterContainer.new()
	add_child(inventory_center)
	inventory_center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	inventory_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inventory_center.add_child(panel)
	panel.custom_minimum_size.x = 540
	var contents := VBoxContainer.new()
	panel.add_child(contents)
	var title := Label.new()
	title.text = "Инвентарь"
	contents.add_child(title)
	contents.add_child(weight)
	var bag := GridContainer.new()
	bag.columns = 5
	contents.add_child(bag)
	for index in 10:
		_slot(bag, "bag", index)
	contents.add_child(mouth_text)
	var actions := HFlowContainer.new()
	contents.add_child(actions)
	_button(actions, "Использовать", func() -> void: _use(_selected()))
	_button(actions, "Переместить в другой раздел", func() -> void: _move_quick())
	_button(actions, "Положить на землю", func() -> void: _drop())
	_button(actions, "Из пасти в сумку", func() -> void: _world_action({"action": "stash", "to": {"area": "bag"}}))
	_button(actions, "Выпустить из пасти", func() -> void: _world_action({"action": "release"}))
	_button(actions, "Предложить предмет", _offer)
	_button(actions, "Закрыть · B", func() -> void: toggle(false))
	contents.add_child(offers)
	panel.hide()
	hide()

func _button(parent: Container, caption: String, action: Callable) -> void:
	var button := Button.new()
	button.text = caption
	button.pressed.connect(action)
	parent.add_child(button)

func _slot(parent: Container, area: String, index: int) -> void:
	var button := Button.new()
	button.custom_minimum_size = Vector2(84, 51)
	button.add_theme_constant_override("icon_max_width", 30)
	button.clip_text = true
	button.pressed.connect(func() -> void: _choose_slot(area, index))
	parent.add_child(button)
	slots[area].append(button)

func start() -> void:
	visuals.origin = room.session.server_origin
	show()
	notice.text = ""
	hint.text = ""
	active_slot = 0
	_refresh_slots()
	timer.start()
	_poll()

func stop() -> void:
	timer.stop()
	fetch.cancel_request()
	mutate.cancel_request()
	submitting = false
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
	panel.hide()
	hide()

func toggle(open: bool) -> void:
	panel.visible = open
	source.clear()
	room._update_input()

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
	if int(data.get("version", -1)) < int(inventory.get("version", -1)):
		return
	inventory = data
	character = str(data.characterId)
	definitions.clear()
	for item: Dictionary in data.get("items", []):
		definitions[str(item.id)] = item
	weight.text = "Вес %.2f / %.2f" % [float(data.weight), float(data.maxWeight)]

func _post(endpoint: String, data: Dictionary) -> void:
	if submitting or character.is_empty() or not room.connected:
		return
	data.characterId = character
	data.catId = int(room.own_id)
	data.version = int(inventory.version)
	submitting = room.session.inventory_request(mutate, ROOT + endpoint, HTTPClient.METHOD_POST, data) == OK
	if not submitting:
		_status("Не удалось отправить действие.")

func _world_action(data: Dictionary) -> void:
	if not field.is_empty():
		_post("/world", data)

func _committed(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	submitting = false
	if not room.connected:
		return
	var data: Variant = JSON.parse_string(body.get_string_from_utf8()) if result == HTTPRequest.RESULT_SUCCESS else null
	if code == 200 and data is Dictionary and data.get("ok") == true:
		if data.get("inventory") is Dictionary:
			_apply_inventory(data.inventory)
		source.clear()
		_status("Готово.")
	else:
		next_inventory = 0
		_status(ERRORS.get(str(data.get("reason", "")) if data is Dictionary else "", "Действие не выполнено."))
	_poll()

func _status(text: String) -> void:
	notice.text = text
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

func _selected() -> Dictionary:
	return source if not source.is_empty() else {"area": "hotbar", "index": active_slot}

func _move_quick() -> void:
	if _stack(_selected()) != null:
		_post("/move", {"from": _selected(), "quick": true})

func _use(slot: Dictionary) -> void:
	var stack: Variant = _stack(slot)
	if stack != null:
		_post("/use", {"from": slot, "itemId": stack.itemId})

func _drop() -> void:
	var slot := _selected()
	var stack: Variant = _stack(slot)
	for actor: Dictionary in field.get("players", []):
		if str(actor.id) == room.own_id and stack != null:
			_world_action({"action": "drop", "from": slot, "x": actor.x, "y": actor.y, "expectedItemId": stack.itemId})
			return

func _offer() -> void:
	var nearest: Dictionary = {}
	var best := 1.5
	var point: Vector2 = Vector2(room.player.position.x, room.player.position.z) / room.terrain.CELL
	for actor: Dictionary in field.get("players", []):
		var distance := point.distance_to(Vector2(float(actor.x), float(actor.y)))
		if str(actor.id) != room.own_id and distance < best:
			best = distance
			nearest = actor
	if nearest.is_empty():
		_status("Рядом нет другого персонажа.")
	else:
		_world_action({"action": "offer", "targetId": int(nearest.id)})

func _refresh_offers(list: Array) -> void:
	var offer: Dictionary = {} if list.is_empty() else list[0]
	var id := str(offer.get("id", ""))
	if id == last_offer:
		return
	last_offer = id
	for child in offers.get_children():
		offers.remove_child(child)
		child.queue_free()
	if id.is_empty():
		return
	_status("%s предлагает предмет. Открой инвентарь." % offer.get("name", "Игрок"))
	_button(offers, "Принять", func() -> void: _world_action({"action": "accept", "offerId": id}))
	_button(offers, "Отклонить", func() -> void: _world_action({"action": "cancel", "offerId": id}))

func _process(delta: float) -> void:
	if not visible or not room.connected:
		return
	status_ttl -= delta
	if status_ttl <= 0.0:
		notice.text = ""
	render_elapsed += delta
	if render_elapsed < 0.12:
		return
	render_elapsed = 0.0
	var rows: Array = field.get("ground", [])
	visuals.sync(rows, field.get("players", []), definitions, room)
	_update_target(rows)
	var mouth: Variant = inventory.get("mouth")
	mouth_text.text = "В пасти: %s" % (definitions.get(str(mouth.itemId), {}).get("name", "предмет") if mouth is Dictionary else "пусто")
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

func _refresh_slots() -> void:
	for area: String in slots:
		if area == "bag" and not panel.visible:
			continue
		for index in slots[area].size():
			var button: Button = slots[area][index]
			var slot := {"area": area, "index": index}
			var stack: Variant = _stack(slot)
			var item: Dictionary = definitions.get(str(stack.itemId), {}) if stack != null else {}
			var selected: bool = source == slot or (source.is_empty() and area == "hotbar" and index == active_slot)
			var prefix := "%d  " % (index + 1) if area == "hotbar" else ""
			button.text = prefix + ("×%d" % int(stack.quantity) if stack != null else "·")
			button.tooltip_text = "%s · вес %.2f" % [item.get("name", "Предмет"), float(item.get("weight", 0.0))] if stack != null else ""
			button.icon = visuals.texture_for(str(item.get("sprite", "")))
			button.modulate = Color("#fff0a3") if selected else Color.WHITE
