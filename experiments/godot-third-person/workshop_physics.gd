extends RefCounted

const Kit := preload("res://kit_catalog.gd")

const COLLISIONS := ["auto", "none", "box", "capsule", "convex", "mesh"]
const ZONES := ["shelter", "comfort", "rest", "blocked", "sound", "camera"]
const ZONE_LABELS := ["Укрытие", "Комфорт", "Отдых", "Запретная", "Звук · ветер", "Камера"]
const ZONE_COLORS := [Color.SKY_BLUE, Color.PALE_GREEN, Color.KHAKI, Color.SALMON, Color.PLUM, Color.LIGHT_BLUE]
const PHYSICAL := 1
const PICK := 8
const JUMP_BARRIER := 32

static func clean_profile(raw: Variant) -> Dictionary:
	if not raw is Dictionary:
		return {}
	var result := {}
	if raw.get("collision") in COLLISIONS:
		result.collision = raw.collision
	for key in ["jump", "shadow", "shelter"]:
		if raw.get(key) is bool:
			result[key] = raw[key]
	return result

static func clean_zone(raw: Variant) -> Dictionary:
	if not raw is Dictionary or raw.get("type") not in ZONES:
		return {}
	var result := {"type": raw.type}
	for key in ["width", "height", "length", "strength"]:
		var value: Variant = raw.get(key, 3.0 if key != "strength" else 1.0)
		if not (value is float or value is int) or not is_finite(float(value)):
			return {}
		result[key] = clampf(float(value), 0.2, 56.0) if key != "strength" else clampf(float(value), -3.0, 3.0)
	if result.type == "shelter":
		for property in ["rain_cover", "wind_cover", "weather_audio"]:
			var protection: Variant = raw.get(property, 1.0)
			if not (protection is float or protection is int) or not is_finite(float(protection)):
				return {}
			result[property] = clampf(float(protection), 0.0, 1.0)
		result.can_dry = bool(raw.get("can_dry", true))
		for key in ["energy_rate", "comfort_rate"]:
			var value: Variant = raw.get(key, 0.0)
			if not (value is float or value is int) or not is_finite(float(value)):
				return {}
			result[key] = clampf(float(value), 0.0 if key == "energy_rate" else -3.0, 3.0)
	return result

static func profile(layout: Dictionary, object: Dictionary, model: String) -> Dictionary:
	var settings := {"collision": "auto", "jump": true, "shadow": true, "shelter": false}
	if object.get("scatter", false) == true and Kit.MODELS.get(model) == "Камни":
		settings.collision = "convex"
	settings.merge(clean_profile(layout.get("physics_models", {}).get(model)), true)
	settings.merge(clean_profile(object.get("physics")), true)
	return settings

static func _meshes(root: Node3D) -> Array[Node]:
	return root.find_children("*", "MeshInstance3D", true, false)

static func bounds_of(root: Node3D, meshes: Array[Node]) -> AABB:
	var bounds := AABB()
	for mesh: MeshInstance3D in meshes:
		if not mesh.mesh:
			continue
		var box := (root.global_transform.affine_inverse() * mesh.global_transform) * mesh.get_aabb()
		bounds = bounds.merge(box) if bounds.has_volume() else box
	return bounds

static func _collider(body: StaticBody3D, shape: Shape3D, center := Vector3.ZERO) -> void:
	var collider := CollisionShape3D.new()
	collider.shape = shape
	body.add_child(collider)
	collider.position = center

static func _body(root: Node3D, layer: int, index: int) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = layer
	body.collision_mask = 0
	body.set_meta("workshop_index", index)
	root.add_child(body)
	return body

static func _box(body: StaticBody3D, bounds: AABB) -> void:
	var box := BoxShape3D.new()
	box.size = bounds.size.max(Vector3.ONE * 0.08)
	_collider(body, box, bounds.get_center())

static func apply(root: Node3D, settings: Dictionary, index: int) -> void:
	var meshes := _meshes(root)
	var bounds := bounds_of(root, meshes)
	if not bounds.has_volume():
		return
	var bodies := root.find_children("*", "StaticBody3D", true, false)
	if root is StaticBody3D:
		bodies.append(root)
	var kind: String = settings.collision
	var solid := false
	for body: StaticBody3D in bodies:
		if kind == "auto":
			solid = solid or (body.collision_layer & PHYSICAL) != 0
		else:
			body.collision_layer &= ~(PHYSICAL | PICK)
	for mesh: MeshInstance3D in meshes:
		if not settings.shadow:
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if kind == "none":
		_box(_body(root, PICK, index), bounds)
	elif kind != "auto":
		var body := _body(root, PHYSICAL | PICK, index)
		solid = true
		match kind:
			"box":
				_box(body, bounds)
			"capsule":
				var capsule := CapsuleShape3D.new()
				capsule.radius = maxf(0.04, minf(bounds.size.x, minf(bounds.size.z, bounds.size.y)) * 0.5)
				capsule.height = maxf(capsule.radius * 2.0, bounds.size.y)
				_collider(body, capsule, bounds.get_center())
			_:
				var points := PackedVector3Array()
				for mesh: MeshInstance3D in meshes:
					if not mesh.mesh:
						continue
					var transform := root.global_transform.affine_inverse() * mesh.global_transform
					points.append_array(transform * mesh.mesh.get_faces())
				if points.size() < 4:
					_box(body, bounds)
				elif kind == "convex":
					var convex := ConvexPolygonShape3D.new()
					convex.points = points
					_collider(body, convex)
				else:
					var concave := ConcavePolygonShape3D.new()
					concave.set_faces(points)
					concave.backface_collision = true
					_collider(body, concave)
	if solid and not settings.jump:
		var top := bounds.end.y
		var footprint := Vector3(bounds.size.x * 0.95, 1.8, bounds.size.z * 0.95)
		_box(_body(root, JUMP_BARRIER, index), AABB(Vector3(bounds.get_center().x - footprint.x * 0.5, top, bounds.get_center().z - footprint.z * 0.5), footprint))
	if settings.shelter:
		root.set_meta("rain_shelter", AABB(Vector3(bounds.position.x, 0.0, bounds.position.z), Vector3(bounds.size.x, maxf(2.0, bounds.end.y), bounds.size.z)))

static func make_zone(parent: Node3D, zone: Dictionary, at: Vector3, index: int) -> Node3D:
	var root := Node3D.new()
	parent.add_child(root)
	root.position = at
	var size := Vector3(zone.width, zone.height, zone.length)
	var bounds := AABB(Vector3(-size.x * 0.5, 0, -size.z * 0.5), size)
	root.set_meta("gameplay_zone", zone)
	root.set_meta("zone_bounds", bounds)
	_box(_body(root, PICK | (PHYSICAL if zone.type == "blocked" else 0), index), bounds)
	var visual := MeshInstance3D.new()
	visual.name = "ZonePreview"
	var box := BoxMesh.new()
	box.size = size
	visual.mesh = box
	var material := StandardMaterial3D.new()
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color(ZONE_COLORS[ZONES.find(zone.type)], 0.27)
	visual.material_override = material
	visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(visual)
	visual.position = bounds.get_center()
	visual.hide()
	return root
