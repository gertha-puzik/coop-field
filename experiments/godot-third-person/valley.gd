extends Node3D

const MAP_PATH := "res://assets/valley.json"
const TERRAIN_SHADER := preload("res://valley.gdshader")
const TREE := preload("res://assets/tree.obj")
const GRASS := preload("res://assets/grass-ground.png")
const Kit = preload("res://kit_catalog.gd")
const DEFAULT_MODELS := {"tree": "CommonTree_1", "stone": "Rock_Medium_1", "plant": "Fern_1", "grass": "Grass_Common_Short"}
const MODEL_HEIGHTS := {"Деревья": 5.6, "Камни": 0.5, "Каменные тропы": 0.16, "Трава": 0.32, "Растения": 0.8, "Цветы": 0.45, "Грибы": 0.4}
const CELL := 1.75
const LIFT := 0.48
const SUBDIVISIONS := 5

var decorative_assets := false
var map: Dictionary
var paint: Image
var cols: int
var rows: int
var zones: Dictionary = {}
var elevation: Dictionary = {}
var water: Dictionary = {}
var paths: Dictionary = {}
var _elevation_rects: Dictionary = {}
var _water_rects: Dictionary = {}

func build(source: Dictionary = {}) -> Vector3:
	map = JSON.parse_string(FileAccess.get_file_as_string(MAP_PATH)) if source.is_empty() else source
	cols = int(map.cols)
	rows = int(map.rows)
	var raw_paint := str(map.get("paint", ""))
	if not raw_paint.is_empty():
		var image := Image.new()
		if image.load_png_from_buffer(Marshalls.base64_to_raw(raw_paint)) == OK:
			paint = image
	for zone in map.get("zones", []):
		for row in range(int(zone.r0), int(zone.r1) + 1):
			for column in range(int(zone.c0), int(zone.c1) + 1):
				zones[Vector2i(column, row)] = zone.kind
	elevation = map.get("elev", {})
	water = map.get("water", {})
	paths = map.get("paths", {}) if decorative_assets else {}
	_elevation_rects = _index_rects(elevation)
	_water_rects = _index_rects(water)
	_build_terrain()
	_scatter()
	for object in map.get("objects", []):
		_add_object(object)
	var spawns: Array = map.get("spawns", []).duplicate()
	spawns.reverse() # Begin at the archived spawn nearest the raised terrain.
	for spawn in spawns:
		var at := Vector2(float(spawn.c) + 0.5, float(spawn.r) + 0.5)
		if _has_ground(at):
			if source.is_empty():
				_add_training_props(at)
			return position_at(at)
	for row in range(rows):
		for column in range(cols):
			var at := Vector2(column + 0.5, row + 0.5)
			if _has_ground(at):
				return position_at(at)
	return Vector3(0, 1, 0)

func position_at(point: Vector2) -> Vector3:
	return _point(point, _level(point, elevation) * LIFT + 0.04)

func supports(point: Vector2) -> bool:
	var subcell := (point * SUBDIVISIONS).floor() + Vector2(0.5, 0.5)
	return _has_ground(subcell / SUBDIVISIONS)

func _index_rects(values: Dictionary) -> Dictionary:
	var index: Dictionary = {}
	for key in values:
		var parts := str(key).split_floats(",")
		if parts.size() != 4:
			continue
		var rect := Rect2(parts[0], parts[1], parts[2], parts[3])
		for y in range(maxi(0, floori(rect.position.y)), mini(rows, ceili(rect.end.y))):
			for x in range(maxi(0, floori(rect.position.x)), mini(cols, ceili(rect.end.x))):
				var cell := Vector2i(x, y)
				if not index.has(cell):
					index[cell] = []
				index[cell].append([rect, float(values[key])])
	return index

func _has_ground(point: Vector2) -> bool:
	var cell := Vector2i(point.floor())
	if cell.x < 0 or cell.y < 0 or cell.x >= cols or cell.y >= rows:
		return false
	if paint == null:
		return zones.has(cell)
	var uv := point / Vector2(cols, rows)
	var pixel := Vector2i(uv * Vector2(paint.get_size()))
	return paint.get_pixelv(pixel).a >= 0.5

func _level(point: Vector2, data: Dictionary) -> float:
	var cell := Vector2i(point.floor())
	var index := _elevation_rects if is_same(data, elevation) else _water_rects
	var overrides: Array = index.get(cell, [])
	for i in range(overrides.size() - 1, -1, -1):
		if overrides[i][0].has_point(point):
			return overrides[i][1]
	return float(data.get("%d,%d" % [cell.x, cell.y], 0))

func _point(point: Vector2, height: float) -> Vector3:
	return Vector3(point.x * CELL, height, point.y * CELL)

func _build_terrain() -> void:
	var terrain := SurfaceTool.new()
	terrain.begin(Mesh.PRIMITIVE_TRIANGLES)
	var pond := SurfaceTool.new()
	pond.begin(Mesh.PRIMITIVE_TRIANGLES)
	var width := cols * SUBDIVISIONS
	var height := rows * SUBDIVISIONS
	var heights := PackedFloat32Array()
	heights.resize(width * height)
	heights.fill(-1.0)
	var water_count := 0
	var step := 1.0 / SUBDIVISIONS
	for row in range(height):
		for column in range(width):
			var center := Vector2(column + 0.5, row + 0.5) * step
			if _has_ground(center):
				heights[row * width + column] = _level(center, elevation) * LIFT
	for row in range(height):
		for column in range(width):
			var h := heights[row * width + column]
			if h < 0.0:
				continue
			var a := Vector2(column, row) * step
			var b := a + Vector2.ONE * step
			var corners := [a, Vector2(b.x, a.y), b, Vector2(a.x, b.y)]
			var center := (a + b) * 0.5
			var cell := Vector2i(center.floor())
			var path := paths.has("%d,%d" % [cell.x, cell.y])
			var grassy: bool = zones.get(cell) != "cells" and not path
			var tint := Color("#728446") if grassy else Color("#a18d57")
			_quad(terrain, corners, [h, h, h, h], Vector3.UP, tint, 0.0, grassy)
			if _level(center, water) > 0:
				_quad(pond, corners, [h + 0.03, h + 0.03, h + 0.03, h + 0.03], Vector3.UP, Color("#497690"), 1.0)
				water_count += 1
			for edge in range(4):
				var offset: Vector2i = [Vector2i.UP, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT][edge]
				var adjacent := Vector2i(column, row) + offset
				var next_height := -1.0
				if adjacent.x >= 0 and adjacent.y >= 0 and adjacent.x < width and adjacent.y < height:
					next_height = heights[adjacent.y * width + adjacent.x]
				if next_height < 0.0:
					next_height = -0.35
				if next_height < h - 0.001:
					var start: Vector2 = corners[edge]
					var end: Vector2 = corners[(edge + 1) % 4]
					_quad(terrain, [start, start, end, end], [h, next_height, next_height, h],
						Vector3(offset.x, 0, offset.y), tint.darkened(0.35), 1.0)

	var mesh := terrain.commit()
	if mesh == null:
		return
	var surface := MeshInstance3D.new()
	surface.mesh = mesh
	var material := ShaderMaterial.new()
	material.shader = TERRAIN_SHADER
	material.set_shader_parameter("painted", paint != null)
	material.set_shader_parameter("grass", GRASS)
	if paint != null:
		paint.generate_mipmaps()
		material.set_shader_parameter("map_paint", ImageTexture.create_from_image(paint))
	surface.material_override = material
	add_child(surface)
	surface.create_trimesh_collision()
	if water_count > 0:
		var water_material := StandardMaterial3D.new()
		water_material.albedo_color = Color("#497690")
		water_material.roughness = 0.22
		water_material.cull_mode = BaseMaterial3D.CULL_DISABLED
		_mesh(self, pond.commit(), Vector3.ZERO, water_material)

func _quad(builder: SurfaceTool, corners: Array, heights: Array, normal: Vector3, color: Color, tint_weight: float, grassy := false) -> void:
	for index in [0, 1, 2, 0, 2, 3]:
		var point: Vector2 = corners[index]
		builder.set_uv(point / Vector2(cols, rows))
		builder.set_normal(normal)
		builder.set_uv2(Vector2(float(grassy), 0.0))
		builder.set_color(Color(color.r, color.g, color.b, tint_weight))
		builder.add_vertex(_point(point, heights[index]))

func _scatter() -> void:
	var random := RandomNumberGenerator.new()
	random.seed = 4162
	var grass := PrismMesh.new()
	grass.size = Vector3(0.14, 0.20, 0.14)
	var green := _material(Color.WHITE)
	green.vertex_color_use_as_albedo = true
	grass.material = green
	var rock := SphereMesh.new()
	rock.radial_segments = 6
	rock.rings = 3
	rock.height = 0.5
	rock.material = _material(Color("#a6a592"))
	var plants: Array[Transform3D] = []
	var stones: Array[Transform3D] = []
	for i in range(clampi(cols * rows * 3, 350, 5000)):
		var point := Vector2(random.randf() * cols, random.randf() * rows)
		if not supports(point) or zones.get(Vector2i(point.floor())) == "cells" or _level(point, water) > 0 or paths.has("%d,%d" % [floori(point.x), floori(point.y)]):
			continue
		var height := random.randf_range(0.5, 1.2)
		var at := position_at(point)
		var turn := Basis(Vector3.UP, random.randf_range(0, TAU))
		if i % 19 == 0:
			stones.append(Transform3D(turn.scaled(Vector3(0.31, 0.39, 0.27) * height), at))
		else:
			at.y += 0.07 * height
			plants.append(Transform3D(turn.scaled(Vector3(1, height, 1)), at))
	_add_scatter(grass, plants, true, random)
	_add_scatter(rock, stones, false, random)

func _add_scatter(mesh: Mesh, transforms: Array[Transform3D], colored: bool, random: RandomNumberGenerator) -> void:
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_colors = colored
	batch.mesh = mesh
	batch.instance_count = transforms.size()
	for i in range(transforms.size()):
		batch.set_instance_transform(i, transforms[i])
		if colored:
			batch.set_instance_color(i, Color("#557945").lerp(Color("#a2ac62"), random.randf()))
	var patch := MultiMeshInstance3D.new()
	patch.multimesh = batch
	patch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(patch)

func _add_training_props(origin: Vector2) -> void:
	for offset in [Vector2(-2, 0), Vector2(2, -1), Vector2(-3, -2), Vector2(3, 2),
			Vector2(-2, 2), Vector2(1, 3)]:
		var point: Vector2 = origin + offset
		if supports(point):
			_add_object({"kind": "tree", "c": floori(point.x), "r": floori(point.y),
				"x": point.x, "y": point.y, "s": 0.82})
	for offset in [Vector2(0, -2), Vector2(0, -3.2), Vector2(1, -3.8)]:
		var point: Vector2 = origin + offset
		if supports(point):
			_add_object({"kind": "stone", "c": floori(point.x), "r": floori(point.y),
				"x": point.x, "y": point.y, "s": 1.4})

func _add_object(object: Dictionary) -> void:
	var point := Vector2(float(object.get("x", float(object.get("c", 0)) + 0.5)), float(object.get("y", float(object.get("r", 0)) + 0.5)))
	var at := _point(point, _level(point, elevation) * LIFT)
	var size := float(object.get("s", 1.0))
	var kind := str(object.get("kind", ""))
	var model_id := str(object.get("model", DEFAULT_MODELS.get(kind, "")))
	if decorative_assets and Kit.MODELS.has(model_id):
		_add_kit_model(model_id, at, size, float(object.get("rot", 0)))
		return
	match kind:
		"entry":
			var arrow := SurfaceTool.new()
			arrow.begin(Mesh.PRIMITIVE_TRIANGLES)
			for vertex in [Vector3(0, 0, -0.40), Vector3(0.34, 0, 0.32), Vector3(-0.34, 0, 0.32)]:
				arrow.set_normal(Vector3.UP)
				arrow.add_vertex(vertex)
			var marker := _mesh(self, arrow.commit(), at + Vector3.UP * 0.025, _material(Color("#efdd9b")))
			marker.name = "Entry_" + str(object.get("id", ""))
			var directions := {"up": 0, "right": -90, "down": 180, "left": 90}
			marker.rotation_degrees.y = float(directions.get(object.get("dir"), 0))
		"tree":
			var body := _prop_collision(at, 0.42 * size, 4.0 * size)
			var bounds := TREE.get_aabb()
			var factor := 5.6 * size / bounds.size.y
			var tree := _mesh(body, TREE, -Vector3(bounds.get_center().x, bounds.position.y, bounds.get_center().z) * factor)
			tree.scale = Vector3.ONE * factor
			tree.rotation_degrees.y = float(object.get("rot", 0))
		"stone":
			var body := _prop_collision(at, 0.48 * size, 0.5 * size)
			var rock := SphereMesh.new()
			rock.radial_segments = 7
			rock.rings = 4
			_mesh(body, rock, Vector3.UP * 0.23 * size, _material(Color("#858b80"))).scale = Vector3(1.0, 0.55, 0.9) * size
		"plant":
			var plant := PrismMesh.new()
			plant.size = Vector3(0.26, 0.39, 0.21) * size
			_mesh(self, plant, at + Vector3.UP * plant.size.y * 0.5, _material(Color("#65824d")))
		"waterfall":
			var sheet := PlaneMesh.new()
			sheet.size = Vector2(0.9, 1.2) * size
			var front := _mesh(self, sheet, at + Vector3.UP * 0.6 * size, _material(Color("#71a7bd")))
			front.rotation_degrees = Vector3(90, float(object.get("rot", 0)), 0)

func _add_kit_model(model_id: String, at: Vector3, size: float, angle: float) -> void:
	var group: String = Kit.MODELS[model_id]
	var container: Node3D
	if group == "Деревья":
		container = _prop_collision(at, 0.42 * size, 4.0 * size)
	else:
		container = StaticBody3D.new() if model_id.begins_with("Rock_Medium") else Node3D.new()
		add_child(container)
		container.position = at
	var scene := load("res://assets/megakit/%s.gltf" % model_id) as PackedScene
	if scene == null:
		return
	var visual := Node3D.new()
	container.add_child(visual)
	visual.rotation_degrees.y = angle
	var model := scene.instantiate() as Node3D
	visual.add_child(model)
	var bounds := AABB()
	var meshes := model.find_children("*", "MeshInstance3D", true, false)
	for mesh: MeshInstance3D in meshes:
		var relative := model.global_transform.affine_inverse() * mesh.global_transform
		var box := relative * mesh.get_aabb()
		bounds = bounds.merge(box) if bounds.has_volume() else box
	if bounds.size.y <= 0.0:
		return
	var factor: float = MODEL_HEIGHTS[group] * size / bounds.size.y
	model.scale = Vector3.ONE * factor
	model.position = -Vector3(bounds.get_center().x, bounds.position.y, bounds.get_center().z) * factor
	if container is StaticBody3D and group == "Камни":
		for mesh: MeshInstance3D in meshes:
			var surface := mesh.mesh.get_faces()
			var local := container.global_transform.affine_inverse() * mesh.global_transform
			for i in range(surface.size()):
				surface[i] = local * surface[i]
			var shape := ConcavePolygonShape3D.new()
			shape.set_faces(surface)
			var collider := CollisionShape3D.new()
			collider.shape = shape
			container.add_child(collider)

func _prop_collision(at: Vector3, radius: float, height: float) -> StaticBody3D:
	var body := StaticBody3D.new()
	add_child(body)
	body.position = at
	var collider := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = radius
	shape.height = height
	collider.shape = shape
	collider.position.y = height * 0.5
	body.add_child(collider)
	return body

func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.85
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	return material

func _mesh(parent: Node3D, mesh: Mesh, at: Vector3, material: Material = null) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	parent.add_child(instance)
	instance.position = at
	return instance
