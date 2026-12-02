extends Node3D

var session: Node
var terrain: Node3D
var inventory: Control
var cat_id := ""
var _generation := 0
var _loading := false
var _ground: Array = []
var _mouth: Variant
var _markers: Dictionary = {}

func _ready() -> void:
	var poll := Timer.new()
	add_child(poll)
	poll.timeout.connect(_refresh)
	poll.start(0.75)

func set_actor(id: String) -> void:
	_generation += 1
	cat_id = id
	_loading = false
	_ground = []
	_mouth = null
	_update_markers()
	_refresh()

func _refresh() -> void:
	if cat_id.is_empty() or _loading or session.character_id.is_empty():
		return
	var generation := _generation
	_loading = true
	var query := "?characterId=" + str(session.character_id).uri_encode() + "&catId=" + cat_id.uri_encode()
	session.request_json("/cfg/inventory/world" + query, {}, func(row: Dictionary) -> void:
		if generation != _generation:
			return
		_loading = false
		if row.get("world") is Dictionary:
			_ground = row.world.get("ground", [])
			_mouth = row.world.get("mouth")
			_update_markers()
	)

func _update_markers() -> void:
	var seen: Dictionary = {}
	for row in _ground:
		var id := str(row.id)
		seen[id] = true
		if _markers.has(id):
			continue
		var point := Vector2(float(row.x), float(row.y))
		var marker := Label3D.new()
		marker.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		marker.text = "◆ " + inventory.item_name(str(row.itemId))
		marker.pixel_size = 0.005
		marker.modulate = Color("#ffe9ae")
		add_child(marker)
		marker.position = Vector3(point.x, terrain.height_at(point) + 0.30, point.y)
		_markers[id] = marker
	for id in _markers.keys():
		if not seen.has(id):
			_markers[id].queue_free()
			_markers.erase(id)

func interact(point: Vector2, to_inventory: bool) -> void:
	if not to_inventory and _mouth is Dictionary:
		inventory.world_action({"action": "release", "expectedItemId": _mouth.itemId}, _refresh)
		return
	var closest: Dictionary = {}
	var distance := 70.0
	for row in _ground:
		var delta := Vector2((float(row.x) - point.x) * 100.0, (float(row.y) - point.y) * 150.0)
		if delta.length() <= distance:
			closest = row
			distance = delta.length()
	if not closest.is_empty():
		inventory.world_action({"action": "take" if to_inventory else "mouth", "id": closest.id}, _refresh)
