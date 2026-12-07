extends Node3D
## A small reusable pool, with one unshadowed light per visible swarm.

const MAX_SWARMS := 4
const DOTS := 7
const GOLD := Color("#e9f081")
const VIEW_DISTANCE := 24.0

var swarms: Array[Node3D] = []
var lights: Array[OmniLight3D] = []
var dots: Array[MultiMesh] = []
var halos: Array[MultiMesh] = []
var elapsed := 0.0
var sample_in := 0.0
var anchors := PackedVector3Array()
var previous_terrain: Node3D

func _ready() -> void:
	var core := SphereMesh.new()
	core.radius = 0.028
	core.height = 0.056
	core.radial_segments = 6
	core.rings = 3
	var glow := StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.albedo_color = GOLD
	glow.vertex_color_use_as_albedo = true
	core.material = glow
	var halo := QuadMesh.new()
	halo.size = Vector2(0.34, 0.34)
	var haze := ShaderMaterial.new()
	haze.shader = preload("res://firefly_halo.gdshader")
	halo.material = haze
	for index in MAX_SWARMS:
		var swarm := Node3D.new()
		add_child(swarm)
		swarms.append(swarm)
		swarm.hide()
		dots.append(_particles(swarm, core))
		halos.append(_particles(swarm, halo))
		var light := OmniLight3D.new()
		light.light_color = GOLD
		light.omni_range = 2.5
		light.omni_attenuation = 1.65
		light.position.y = 0.75
		swarm.add_child(light)
		lights.append(light)

func _particles(swarm: Node3D, mesh: Mesh) -> MultiMesh:
	var body := MultiMeshInstance3D.new()
	body.layers = 1 << 19
	body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_colors = true
	batch.mesh = mesh
	batch.instance_count = DOTS
	batch.custom_aabb = AABB(Vector3(-1.7, 0.0, -1.7), Vector3(3.4, 1.8, 3.4))
	body.multimesh = batch
	swarm.add_child(body)
	return batch

func update_swarms(terrain: Node3D, viewer: Vector3, night: float, delta: float) -> void:
	elapsed += delta
	sample_in -= delta
	if terrain == null or night < 0.025:
		for swarm in swarms:
			swarm.hide()
		previous_terrain = null
		return
	if terrain != previous_terrain or sample_in <= 0.0:
		previous_terrain = terrain
		sample_in = 0.3
		anchors = _nearby(terrain, viewer)
	for index in MAX_SWARMS:
		var swarm := swarms[index]
		swarm.visible = index < anchors.size()
		if not swarm.visible:
			continue
		swarm.global_position = anchors[index]
		var phase := fposmod(anchors[index].x * 4.7 + anchors[index].z * 8.3, TAU)
		var strength := night * (1.0 - smoothstep(15.0, VIEW_DISTANCE, viewer.distance_to(anchors[index])))
		lights[index].light_energy = strength * (0.17 + 0.05 * sin(elapsed * 1.8 + phase))
		for dot in DOTS:
			var t := elapsed + dot * 1.73 + phase
			var radius := 0.42 + dot * 0.13
			var flutter := Vector3(cos(t * 0.77) * radius, 0.5 + 0.27 * sin(t * 1.15) + dot * 0.085, sin(t * 0.6) * radius)
			var pulse := strength * smoothstep(-0.45, 0.95, sin(t * (1.2 + dot * 0.13)))
			var scale := Basis.from_scale(Vector3.ONE * maxf(0.001, sqrt(pulse)))
			dots[index].set_instance_transform(dot, Transform3D(scale, flutter))
			dots[index].set_instance_color(dot, Color(pulse, pulse, pulse))
			halos[index].set_instance_transform(dot, Transform3D(Basis.IDENTITY, flutter))
			halos[index].set_instance_color(dot, Color(pulse, pulse, pulse))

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
		return viewer.distance_squared_to(a) < viewer.distance_squared_to(b))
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
