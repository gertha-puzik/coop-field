extends Node3D

const Player = preload("res://player.gd")
const TREE = preload("res://assets/tree.obj")
const STONE := Color("#8a8e82")
const MEADOW := Color("#7e9c59")

@export var player_model: PackedScene

func _ready() -> void:
	_light_world()
	_box(Vector3(0, -0.275, 0), Vector3(48, 0.55, 46), MEADOW)
	_path()
	_box(Vector3(4.45, 0.92, -4.1), Vector3(5.0, 1.84, 0.70), STONE)
	_box(Vector3(5.92, 0.60, -6.1), Vector3(0.72, 1.20, 3.7), STONE)
	_box(Vector3(-4.7, 0.68, -10.0), Vector3(4.6, 1.36, 4.0), STONE)
	_box(Vector3(-4.7, 0.59, -5.70), Vector3(3.05, 0.18, 4.8), Color("#a6a694"), 0.29)
	_box(Vector3(-5.6, 0.26, -0.85), Vector3(1.7, 0.52, 1.32), STONE)
	for row in [
		[Vector3(4.2, 0, 1.0), 5.8], [Vector3(-4.0, 0, 1.8), 5.2],
		[Vector3(-8.5, 0, -3.4), 6.4], [Vector3(-9.8, 0, -9.8), 5.7],
		[Vector3(8.5, 0, -4.2), 6.2], [Vector3(11, 0, 1.5), 5.4],
		[Vector3(10, 0, -12), 6.8], [Vector3(5, 0, -14), 6.4],
		[Vector3(-3.5, 0, -15), 5.6], [Vector3(-12, 0, 5.8), 5.1],
		[Vector3(13, 0, 7), 5.9], [Vector3(-9.5, 0, 10.6), 6.2],
	]:
		_tree(row[0], row[1])
	_scatter()
	var player := Player.new()
	player.name = "CatPlayer"
	player.player_model = player_model
	player.position = Vector3(0, 0.04, 5.4)
	add_child(player)
	_hud()

func _light_world() -> void:
	var world_environment := WorldEnvironment.new()
	var environment := Environment.new()
	var sky := Sky.new()
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color("#527d99")
	sky_material.sky_horizon_color = Color("#c6dddd")
	sky_material.ground_horizon_color = Color("#cfddc0")
	sky_material.ground_bottom_color = Color("#708650")
	sky.sky_material = sky_material
	environment.sky = sky
	environment.background_mode = Environment.BG_SKY
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("#e8eee0")
	environment.ambient_light_energy = 0.38
	environment.fog_enabled = true
	environment.fog_light_color = Color("#c7ddce")
	environment.fog_density = 0.006
	world_environment.environment = environment
	add_child(world_environment)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48, -38, 0)
	sun.light_color = Color("#fff4d6")
	sun.light_energy = 0.83
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 32
	add_child(sun)

func _box(at: Vector3, size: Vector3, color: Color, incline := 0.0) -> void:
	var body := StaticBody3D.new()
	add_child(body)
	body.position = at
	body.rotation.x = incline
	var shape := BoxShape3D.new()
	shape.size = size
	var collider := CollisionShape3D.new()
	collider.shape = shape
	body.add_child(collider)
	var mesh := BoxMesh.new()
	mesh.size = size
	_mesh(body, mesh, Vector3.ZERO, color)

func _tree(at: Vector3, height: float) -> void:
	var body := StaticBody3D.new()
	add_child(body)
	body.position = at
	var bounds := TREE.get_aabb()
	var scale_factor := height / bounds.size.y
	var node := MeshInstance3D.new()
	node.mesh = TREE
	body.add_child(node)
	node.scale = Vector3.ONE * scale_factor
	node.position = -Vector3(bounds.get_center().x, bounds.position.y, bounds.get_center().z) * scale_factor
	var shape := CylinderShape3D.new()
	shape.radius = 0.43
	shape.height = height * 0.74
	var collider := CollisionShape3D.new()
	collider.shape = shape
	body.add_child(collider)
	collider.position.y = shape.height * 0.5

func _path() -> void:
	var points := PackedVector2Array([Vector2(0.4, 17), Vector2(0.2, 10), Vector2(0, 5),
		Vector2(-0.5, 1), Vector2(-0.7, -3), Vector2(0.5, -7), Vector2(1.4, -13), Vector2(1.0, -18)])
	var path := SurfaceTool.new()
	path.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(points.size() - 1):
		var a := points[i]
		var b := points[i + 1]
		var a_half := 1.22 + 0.18 * sin(i)
		var b_half := 1.22 + 0.18 * sin(i + 1)
		var vertices := [Vector3(a.x - a_half, 0.009, a.y), Vector3(a.x + a_half, 0.009, a.y),
			Vector3(b.x + b_half, 0.009, b.y), Vector3(b.x - b_half, 0.009, b.y)]
		for index in [0, 1, 2, 0, 2, 3]:
			path.set_normal(Vector3.UP)
			path.add_vertex(vertices[index])
	var node := _mesh(self, path.commit(), Vector3.ZERO, Color("#b7a571"))
	node.material_override.cull_mode = BaseMaterial3D.CULL_DISABLED

func _scatter() -> void:
	var random := RandomNumberGenerator.new()
	random.seed = 4162
	var grass := PrismMesh.new()
	grass.size = Vector3(0.14, 0.20, 0.14)
	var material := StandardMaterial3D.new()
	material.albedo_color = Color.WHITE
	material.vertex_color_use_as_albedo = true
	grass.material = material
	var blades := MultiMesh.new()
	blades.transform_format = MultiMesh.TRANSFORM_3D
	blades.use_colors = true
	blades.mesh = grass
	blades.instance_count = 700
	for i in range(blades.instance_count):
		var x := random.randf_range(1.9, 16.5) * (-1 if i % 2 == 0 else 1)
		var z := random.randf_range(-16, 14)
		var height := random.randf_range(0.35, 1.2)
		var turn := Basis(Vector3.UP, random.randf_range(0, TAU)).scaled(Vector3(1, height, 1))
		blades.set_instance_transform(i, Transform3D(turn, Vector3(x, 0.09 * height, z)))
		blades.set_instance_color(i, Color("#557945").lerp(Color("#a2ac62"), random.randf()))
	var greenery := MultiMeshInstance3D.new()
	greenery.multimesh = blades
	add_child(greenery)
	for i in range(23):
		var x := random.randf_range(2.8, 16) * (-1 if i % 2 == 0 else 1)
		var z := random.randf_range(-16, 10)
		var rock := SphereMesh.new()
		rock.radial_segments = 6
		rock.rings = 3
		var shape := _mesh(self, rock, Vector3(x, 0.04, z), STONE.lightened(random.randf_range(0, 0.22)))
		shape.scale = Vector3(random.randf_range(0.18, 0.62), 0.25, random.randf_range(0.22, 0.52))

func _mesh(parent: Node3D, mesh: Mesh, at: Vector3, color: Color) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 1.0
	node.mesh = mesh
	node.material_override = material
	parent.add_child(node)
	node.position = at
	return node

func _hud() -> void:
	var overlay := CanvasLayer.new()
	add_child(overlay)
	var panel := PanelContainer.new()
	panel.position = Vector2(18, 18)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var background := StyleBoxFlat.new()
	background.bg_color = Color("#172922dd")
	background.set_corner_radius_all(12)
	background.content_margin_left = 16
	background.content_margin_right = 16
	background.content_margin_top = 12
	background.content_margin_bottom = 12
	panel.add_theme_stylebox_override("panel", background)
	overlay.add_child(panel)
	var text := Label.new()
	text.text = "Долина · прогулка от третьего лица\nWASD — ходьба · Q/E/Z/X — диагонали · Пробел — прыжок\nМышь — обзор · Alt — сохранить направление · Esc — отпустить курсор · R — к началу"
	text.add_theme_font_size_override("font_size", 16)
	panel.add_child(text)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
