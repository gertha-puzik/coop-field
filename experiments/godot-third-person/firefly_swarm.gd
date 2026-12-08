extends Node3D
## Stable nearby swarms with GPU-animated sprites and ground-only light.

const MAX_SWARMS := 4
const DOTS := 7
const GOLD := Color("#e9f081")
const VIEW_DISTANCE := 24.0
const FADE_SECONDS := 0.5

var swarms: Array[MultiMeshInstance3D] = []
var strengths := PackedFloat32Array()
var anchors := PackedVector3Array()
var ground_heights := PackedFloat32Array()
var ground_spots := PackedVector4Array()
var sample_in := 0.0
var nearby := PackedVector3Array()
var previous_terrain: Node3D

func _ready() -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2(0.25, 0.25)
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.mesh = quad
	batch.instance_count = DOTS
	batch.custom_aabb = AABB(Vector3(-1.5, 0.0, -1.5), Vector3(3.0, 1.55, 3.0))
	for dot in DOTS:
		batch.set_instance_transform(dot, Transform3D.IDENTITY)
	for index in MAX_SWARMS:
		var swarm := MultiMeshInstance3D.new()
		swarm.layers = 1 << 19
		swarm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		swarm.multimesh = batch
		var material := ShaderMaterial.new()
		material.shader = preload("res://firefly_halo.gdshader")
		swarm.material_override = material
		add_child(swarm)
		swarm.hide()
		swarms.append(swarm)
	anchors.resize(MAX_SWARMS)
	anchors.fill(Vector3.INF)
	strengths.resize(MAX_SWARMS)
	ground_spots.resize(MAX_SWARMS)
	ground_heights.resize(MAX_SWARMS)

func update_swarms(terrain: Node3D, viewer: Vector3, night: float, delta: float) -> void:
	var spots_changed := terrain != previous_terrain
	if spots_changed:
		anchors.fill(Vector3.INF)
		strengths.fill(0.0)
		nearby.clear()
		sample_in = 0.0
		previous_terrain = terrain
	sample_in -= delta
	if not is_instance_valid(terrain) or night <= 0.01:
		nearby.clear()
		sample_in = 0.0
	elif sample_in <= 0.0:
		sample_in = 0.3
		nearby = _nearby(terrain, viewer)
	# Existing positions keep their slots when the distance ranking changes.
	# A replacement can only take the slot after its previous occupant fades.
	for index in MAX_SWARMS:
		var at := anchors[index]
		var goal := 0.0
		if nearby.has(at):
			goal = night * (1.0 - smoothstep(15.0, VIEW_DISTANCE, viewer.distance_to(at)))
		var strength := move_toward(strengths[index], goal, delta / FADE_SECONDS)
		strengths[index] = strength
		if strength <= 0.0 and not nearby.has(at):
			anchors[index] = Vector3.INF
	for at in nearby:
		if anchors.has(at):
			continue
		var slot := anchors.find(Vector3.INF)
		if slot == -1:
			break
		anchors[slot] = at
		ground_heights[slot] = terrain.ground_height(Vector2(at.x, at.z) / terrain.CELL)
	for index in MAX_SWARMS:
		var at := anchors[index]
		var strength := strengths[index]
		var swarm := swarms[index]
		swarm.visible = strength > 0.001
		var spot := Vector4.ZERO
		if swarm.visible:
			swarm.global_position = at
			swarm.material_override.set_shader_parameter("strength", strength)
			spot = Vector4(at.x, ground_heights[index], at.z, strength)
		if ground_spots[index] != spot:
			spots_changed = true
			ground_spots[index] = spot
	if is_instance_valid(terrain) and terrain._ground_material:
		var ground: ShaderMaterial = terrain._ground_material
		var glowing := strengths.count(0.0) != MAX_SWARMS
		if glowing and spots_changed:
			ground.set_shader_parameter("firefly_spots", ground_spots)
		if ground.get_shader_parameter("firefly_glow") != glowing:
			ground.set_shader_parameter("firefly_glow", glowing)

func _nearby(terrain: Node3D, viewer: Vector3) -> PackedVector3Array:
	var points: Array[Vector3] = []
	for marker: Node3D in terrain.firefly_markers:
		if viewer.distance_squared_to(marker.global_position) < VIEW_DISTANCE * VIEW_DISTANCE:
			points.append(marker.global_position)
	if terrain.firefly_markers.is_empty():
		var point: Vector2 = Vector2(viewer.x, viewer.z) / terrain.CELL
		var center := Vector2i((point / 5.0).floor())
		for z in range(center.y - 1, center.y + 2):
			for x in range(center.x - 1, center.x + 2):
				var seed := hash(Vector2i(x, z))
				var cell := Vector2(x, z) * 5.0 + Vector2(1.0 + float(seed & 31) / 12.0, 1.0 + float((seed >> 5) & 31) / 12.0)
				if terrain.supports(cell) and terrain.depth_at(cell) == 0:
					var position: Vector3 = terrain.position_at(cell)
					if viewer.distance_squared_to(position) < VIEW_DISTANCE * VIEW_DISTANCE:
						points.append(position)
	points.sort_custom(func(a: Vector3, b: Vector3) -> bool:
		var distance_a := viewer.distance_to(a) - (1.5 if anchors.has(a) else 0.0)
		var distance_b := viewer.distance_to(b) - (1.5 if anchors.has(b) else 0.0)
		return distance_a < distance_b)
	points.resize(mini(MAX_SWARMS, points.size()))
	return PackedVector3Array(points)

static func place_marker(parent: Node3D, at: Vector3, index: int, editor: bool) -> StaticBody3D:
	var marker := StaticBody3D.new()
	marker.collision_layer = 8
	marker.collision_mask = 0
	marker.set_meta("workshop_index", index)
	parent.add_child(marker)
	marker.position = at
	var collider := CollisionShape3D.new()
	var shape := SphereShape3D.new()
	shape.radius = 0.35
	collider.shape = shape
	collider.position.y = 0.4
	marker.add_child(collider)
	var label := Label3D.new()
	label.name = "FireflyPreview"
	label.text = "✦"
	label.modulate = GOLD
	label.font_size = 52
	label.position.y = 0.4
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.layers = 1 << 19
	label.visible = editor
	marker.add_child(label)
	return marker
