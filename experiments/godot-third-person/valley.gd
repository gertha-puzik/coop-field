extends Node3D

const MAP_PATH := "res://assets/valley.json"
const TERRAIN_SHADER := preload("res://valley.gdshader")
const TREE := preload("res://assets/tree.obj")
const CELL := 1.75
const LIFT := 0.48
const SUBDIVISIONS := 5

var map: Dictionary
var paint: Image
var cols: int
var rows: int
var zones: Dictionary = {}
var elevation: Dictionary = {}
var water: Dictionary = {}

func build() -> Vector3:
	map = JSON.parse_string(FileAccess.get_file_as_string(MAP_PATH))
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
	_build_terrain()
	for object in map.get("objects", []):
		_add_object(object)
	var spawns: Array = map.get("spawns", []).duplicate()
	spawns.reverse() # Begin at the archived spawn nearest the raised terrain.
	for spawn in spawns:
		var at := Vector2(float(spawn.c) + 0.5, float(spawn.r) + 0.5)
		if _has_ground(at):
			return _point(at, _level(at, elevation) * LIFT + 0.04)
	return Vector3(0, 1, 0)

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
	return float(data.get("%d,%d" % [floori(point.x), floori(point.y)], 0))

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
			var tint := Color("#a18d57") if zones.get(Vector2i(center.floor())) == "cells" else Color("#728446")
			_quad(terrain, corners, [h, h, h, h], Vector3.UP, tint, 0.0)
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
	var surface := MeshInstance3D.new()
	surface.mesh = mesh
	var material := ShaderMaterial.new()
	material.shader = TERRAIN_SHADER
	material.set_shader_parameter("painted", paint != null)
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

func _quad(builder: SurfaceTool, corners: Array, heights: Array, normal: Vector3, color: Color, tint_weight: float) -> void:
	for index in [0, 1, 2, 0, 2, 3]:
		var point: Vector2 = corners[index]
		builder.set_uv(point / Vector2(cols, rows))
		builder.set_normal(normal)
		builder.set_color(Color(color.r, color.g, color.b, tint_weight))
		builder.add_vertex(_point(point, heights[index]))

func _add_object(object: Dictionary) -> void:
	var point := Vector2(float(object.get("x", float(object.c) + 0.5)), float(object.get("y", float(object.r) + 0.5)))
	var at := _point(point, _level(point, elevation) * LIFT)
	var size := float(object.get("s", 1.0))
	match object.kind:
		"entry":
			var arrow := SurfaceTool.new()
			arrow.begin(Mesh.PRIMITIVE_TRIANGLES)
			for vertex in [Vector3(0, 0, -0.40), Vector3(0.34, 0, 0.32), Vector3(-0.34, 0, 0.32)]:
				arrow.set_normal(Vector3.UP)
				arrow.add_vertex(vertex)
			var marker := _mesh(self, arrow.commit(), at + Vector3.UP * 0.025, _material(Color("#efdd9b")))
			marker.name = "Entry_" + str(object.id)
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
			var body := _prop_collision(at, 0.48 * size, 0.55 * size)
			var rock := SphereMesh.new()
			rock.radial_segments = 7
			rock.rings = 4
			_mesh(body, rock, Vector3.UP * 0.21 * size, _material(Color("#858b80"))).scale = Vector3(1.0, 0.55, 0.9) * size
		"plant":
			var plant := PrismMesh.new()
			plant.size = Vector3(0.26, 0.39, 0.21) * size
			_mesh(self, plant, at + Vector3.UP * plant.size.y * 0.5, _material(Color("#65824d")))
		"waterfall":
			var sheet := PlaneMesh.new()
			sheet.size = Vector2(0.9, 1.2) * size
			var front := _mesh(self, sheet, at + Vector3.UP * 0.6 * size, _material(Color("#71a7bd")))
			front.rotation_degrees = Vector3(90, float(object.get("rot", 0)), 0)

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
