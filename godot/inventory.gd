extends PanelContainer

var session: Node
var cat_id := ""
var character_id := ""
var _snapshot: Dictionary = {}
var _source: Dictionary = {}
var _busy := false
var _generation := 0
var _status := Label.new()
var _slots := ItemList.new()
var _title := Label.new()
var _stats := Label.new()
var _timer := Timer.new()

func _ready() -> void:
	var column := VBoxContainer.new()
	add_child(column)
	column.add_child(_title)
	column.add_child(_stats)
	column.add_child(_slots)
	_slots.custom_minimum_size = Vector2(290, 220)
	_slots.item_selected.connect(_select_slot)
	var actions := HBoxContainer.new()
	column.add_child(actions)
	var use := Button.new()
	use.text = "Использовать"
	use.pressed.connect(_consume)
	actions.add_child(use)
	var cancel := Button.new()
	cancel.text = "Сбросить выбор"
	cancel.pressed.connect(_clear_selection)
	actions.add_child(cancel)
	column.add_child(_status)
	add_child(_timer)
	_timer.timeout.connect(_refresh_stats)
	_timer.start(2.5)
	hide()

func set_actor(new_cat_id: String) -> void:
	_generation += 1
	cat_id = new_cat_id
	character_id = session.character_id
	_busy = false
	_snapshot.clear()
	_clear_selection()
	_refresh()

func toggle() -> void:
	visible = not visible
	if visible:
		_refresh()

func _refresh() -> void:
	if character_id.is_empty() or _busy:
		return
	var generation := _generation
	_stats.text = ""
	_status.text = "Загрузка…"
	_busy = true
	session.request_json("/cfg/inventory?characterId=" + character_id.uri_encode(), {},
		func(row: Dictionary) -> void:
			if _generation != generation:
				return
			_busy = false
			if row.get("inventory") is Dictionary:
				_snapshot = row.inventory
				_render()
				_status.text = ""
			else:
				_status.text = "Инвентарь недоступен."
	)
	_refresh_stats()

func _refresh_stats() -> void:
	if not visible or character_id.is_empty():
		return
	var generation := _generation
	var query := "?characterId=" + character_id.uri_encode() + "&catId=" + cat_id.uri_encode()
	session.request_json("/cfg/inventory/stats" + query, {}, func(row: Dictionary) -> void:
		if _generation != generation or not row.get("stats") is Dictionary:
			return
		var stats: Dictionary = row.stats
		_stats.text = "Энергия %s / %s · Комфорт %s" % [
			stats.get("energy", 0), stats.get("maxEnergy", 0), stats.get("comfort", 0)]
	)

func item_name(id: String) -> String:
	for item in _snapshot.get("items", []):
		if str(item.id) == id:
			return str(item.name)
	return id

func world_action(action: Dictionary, after: Callable) -> void:
	if _busy or _snapshot.is_empty() or cat_id.is_empty():
		return
	action["catId"] = int(cat_id)
	_mutate("/cfg/inventory/world", action, after)

func _render() -> void:
	_slots.clear()
	_title.text = "Инвентарь · %s / %s" % [_snapshot.get("weight", 0), _snapshot.get("maxWeight", 0)]
	var names: Dictionary = {}
	for item in _snapshot.get("items", []):
		names[str(item.id)] = str(item.name)
	for area in ["hotbar", "bag"]:
		var stacks: Array = _snapshot.get(area, [])
		for index in range(stacks.size()):
			var stack: Variant = stacks[index]
			var area_name := "Хотбар" if area == "hotbar" else "Сумка"
			var label := "Пусто"
			if stack is Dictionary:
				label = "%s ×%s" % [names.get(str(stack.itemId), stack.itemId), stack.quantity]
			var entry := _slots.add_item("%s %d · %s" % [area_name, index + 1, label])
			_slots.set_item_metadata(entry, {"area": area, "index": index})

func _clear_selection() -> void:
	_source.clear()
	_slots.deselect_all()
	_status.text = ""

func _select_slot(index: int) -> void:
	if _busy or _snapshot.is_empty():
		return
	var slot: Dictionary = _slots.get_item_metadata(index)
	if _source.is_empty():
		if _snapshot[slot.area][slot.index] is Dictionary:
			_source = slot.duplicate()
			_status.text = "Выберите слот назначения или используйте предмет."
		return
	if slot != _source:
		_mutate("/cfg/inventory/move", {"from": _source.duplicate(), "to": slot})
	else:
		_clear_selection()

func _consume() -> void:
	if _busy or _source.is_empty():
		return
	var stack: Variant = _snapshot[_source.area][_source.index]
	if stack is Dictionary:
		_mutate("/cfg/inventory/use", {"from": _source.duplicate(), "itemId": stack.itemId})

func _mutate(path: String, payload: Dictionary, after := Callable()) -> void:
	var generation := _generation
	payload["characterId"] = character_id
	payload["version"] = _snapshot.version
	_busy = true
	_clear_selection()
	session.request_json(path, payload, func(row: Dictionary) -> void:
		if _generation != generation:
			return
		_busy = false
		if row.get("inventory") is Dictionary:
			_snapshot = row.inventory
			_render()
			_refresh_stats()
			if after.is_valid():
				after.call()
		elif row.get("reason") == "stale_inventory":
			_refresh()
		else:
			_status.text = "Действие не выполнено (%s)." % row.get("reason", "offline")
	)
