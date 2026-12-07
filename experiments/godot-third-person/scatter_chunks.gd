extends RefCounted

const Kit := preload("res://kit_catalog.gd")
const Physics := preload("res://workshop_physics.gd")
const SIZE := 18.0
const LOAD_RANGE := 42.0
const UNLOAD_RANGE := 53.0
const VISIBLE_RANGE := 38.0
const GROUPS := ["Трава", "Растения", "Цветы", "Грибы"]

var records := {}
var loaded := {}
var cached_models := {}
var batch_count := 0
var instance_count := 0

static func accepts(model: String, physics: Dictionary) -> bool:
	return Kit.MODELS.get(model) in GROUPS and physics.collision in ["auto", "none"] and not physics.shelter

func clear() -> void:
	for key in loaded.keys():
		_unload(key)
	records.clear()

func add(model: String, at: Vector3, basis: Basis, scale_factor: float, shadow: bool) -> void:
	var key := Vector2i(Vector2(at.x, at.z) / SIZE)
	if not records.has(key):
		records[key] = {}
	var groups: Dictionary = records[key]
	var group := model + ("+" if shadow else "-")
	if not groups.has(group):
		groups[group] = {"model": model, "shadow": shadow, "transforms": []}
	groups[group].transforms.append(Transform3D(basis.scaled(Vector3.ONE * scale_factor), at))

func update(center: Vector3, terrain: Node3D, heights: Dictionary) -> void:
	var camera := Vector2(center.x, center.z)
	for key: Vector2i in loaded.keys():
		if _distance(camera, key) > UNLOAD_RANGE:
			_unload(key)
	var pending: Array[Vector2i] = []
	for key: Vector2i in records:
		if not loaded.has(key) and _distance(camera, key) <= LOAD_RANGE:
			pending.append(key)
	pending.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return _distance(camera, a) < _distance(camera, b))
	for i in mini(3, pending.size()):
		_load(pending[i], terrain, heights)

func _distance(point: Vector2, key: Vector2i) -> float:
	var start := Vector2(key) * SIZE
	return point.distance_to(point.clamp(start, start + Vector2.ONE * SIZE))

func _load(key: Vector2i, terrain: Node3D, heights: Dictionary) -> void:
	var root := Node3D.new()
	terrain.add_child(root)
	var counts := Vector2i.ZERO
	for group: Dictionary in records[key].values():
		var pieces := _model(group.model, terrain, heights)
		for piece: Dictionary in pieces:
			var batch := MultiMesh.new()
			batch.transform_format = MultiMesh.TRANSFORM_3D
			batch.mesh = piece.mesh
			batch.instance_count = group.transforms.size()
			for i in batch.instance_count:
				batch.set_instance_transform(i, group.transforms[i] * piece.transform)
			var node := MultiMeshInstance3D.new()
			node.multimesh = batch
			node.material_override = piece.material
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if group.shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			node.lod_bias = 0.75
			node.visibility_range_end = VISIBLE_RANGE
			node.visibility_range_end_margin = 4.0
			root.add_child(node)
			counts.x += 1
		if not pieces.is_empty():
			counts.y += group.transforms.size()
	loaded[key] = {"root": root, "count": counts}
	batch_count += counts.x
	instance_count += counts.y

func _unload(key: Vector2i) -> void:
	var entry: Dictionary = loaded[key]
	var root: Node3D = entry.root
	if is_instance_valid(root):
		root.get_parent().remove_child(root)
		root.queue_free()
	batch_count -= entry.count.x
	instance_count -= entry.count.y
	loaded.erase(key)

func _model(id: String, terrain: Node3D, heights: Dictionary) -> Array:
	if cached_models.has(id):
		return cached_models[id]
	var scene := load("res://assets/megakit/%s.gltf" % id) as PackedScene
	var pieces := []
	if not scene:
		return pieces
	var model := scene.instantiate() as Node3D
	terrain.add_child(model)
	var parts := model.find_children("*", "MeshInstance3D", true, false)
	var bounds := Physics.bounds_of(model, parts)
	if bounds.size.y > 0.0:
		var factor: float = heights[Kit.MODELS[id]] / bounds.size.y
		var normalize := Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * factor),
			-Vector3(bounds.get_center().x, bounds.position.y, bounds.get_center().z) * factor)
		var inverse := model.global_transform.affine_inverse()
		for part: MeshInstance3D in parts:
			if part.mesh:
				var material := part.material_override
				if part.mesh.get_surface_count() == 1 and Kit.MODELS[id] != "Грибы":
					preload("res://weather_foliage.gd").apply(part, 0.22)
					material = part.get_active_material(0)
				pieces.append({"mesh": part.mesh, "material": material,
					"transform": normalize * inverse * part.global_transform})
	terrain.remove_child(model)
	model.free()
	cached_models[id] = pieces
	return pieces
