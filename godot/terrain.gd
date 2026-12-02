extends Node3D

const LIFT := 0.32
const GREEN := Color("#61784d")
const BATTLE := Color("#a08b53")
const WATER := Color("#48788e")
const PAINT_SHADER := preload("res://terrain.gdshader")

var dimensions := Vector2.ZERO
var paint: Image
var passages: Array = []
var ground: Dictionary = {}
var battle_cells: Dictionary = {}
var material: ShaderMaterial
var _levels: Dictionary = {}
var _rects: Dictionary = {}
var _water: Dictionary = {}
var _water_rects: Dictionary = {}
var _blocked: Dictionary = {}

func rebuild(map: Dictionary, origin: String, assets: Node) -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	dimensions = Vector2(map.cols, map.rows)
	passages = map.get("passages", [])
	paint = null
	var encoded := str(map.get("paint", ""))
	if not encoded.is_empty():
		var image := Image.new()
		if image.load_png_from_buffer(Marshalls.base64_to_raw(encoded)) == OK:
			paint = image
	_levels = map.get("elev", {})
	_water = map.get("water", {})
	_rects = _index(_levels)
	_water_rects = _index(_water)
	ground.clear()
	battle_cells.clear()
	_blocked.clear()
	for zone in map.get("zones", []):
		for row in range(int(zone.r0), int(zone.r1) + 1):
			for column in range(int(zone.c0), int(zone.c1) + 1):
				var cell := Vector2i(column, row)
				ground[cell] = BATTLE if zone.kind == "cells" else GREEN
				if zone.kind == "cells":
					battle_cells[cell] = true
	for object in map.get("objects", []):
		var cell := Vector2i(int(object.c), int(object.r))
		match object.kind:
			"dirt", "ground", "entry", "path":
				ground[cell] = Color("#8e7957")
				if object.kind == "entry":
					battle_cells[cell] = true
			"battle":
				ground[cell] = BATTLE
				battle_cells[cell] = true
			"tree":
				_blocked[cell] = true
	if paint != null:
		for row in range(int(dimensions.y)):
			for column in range(int(dimensions.x)):
				var cell := Vector2i(column, row)
				if not ground.has(cell):
					ground[cell] = GREEN
	_build_mesh()
	for object in map.get("objects", []):
		if object.kind in ["tree", "plant", "stone"]:
			_add_decoration(object, origin, assets)

func _index(values: Dictionary) -> Dictionary:
	var index: Dictionary = {}
	for key: String in values:
		var parts := key.split_floats(",")
		if parts.size() != 4 or parts[2] <= 0 or parts[3] <= 0:
			continue
		var rect := Rect2(parts[0], parts[1], parts[2], parts[3])
		for y in range(floori(rect.position.y), ceili(rect.end.y)):
			for x in range(floori(rect.position.x), ceili(rect.end.x)):
				var cell := Vector2i(x, y)
				if not index.has(cell):
					index[cell] = []
				index[cell].append([rect, float(values[key])])
	return index

func _value(point: Vector2, cells: Dictionary, rects: Dictionary) -> float:
	var cell := Vector2i(floori(point.x), floori(point.y))
	var overrides: Array = rects.get(cell, [])
	for i in range(overrides.size() - 1, -1, -1):
		if overrides[i][0].has_point(point):
			return overrides[i][1]
	return float(cells.get("%d,%d" % [cell.x, cell.y], 0))

func height_at(point: Vector2) -> float:
	return _value(point, _levels, _rects) * LIFT

func supports(point: Vector2) -> bool:
	var cell := Vector2i(floori(point.x), floori(point.y))
	if not ground.has(cell) or _blocked.has(cell):
		return false
	if paint == null:
		return true
	var uv := point / dimensions
	var px := Vector2i(uv * Vector2(paint.get_size())).clamp(Vector2i.ZERO, paint.get_size() - Vector2i.ONE)
	return paint.get_pixelv(px).a >= 0.5

func _build_mesh() -> void:
	var mesh := SurfaceTool.new()
	mesh.begin(Mesh.PRIMITIVE_TRIANGLES)
	var count := 0
	for cell: Vector2i in ground:
		var xs: Array[float] = [float(cell.x), float(cell.x + 1)]
		var ys: Array[float] = [float(cell.y), float(cell.y + 1)]
		for index in [_rects, _water_rects]:
			for y in range(cell.y - 1, cell.y + 2):
				for x in range(cell.x - 1, cell.x + 2):
					for entry in index.get(Vector2i(x, y), []):
						var rect: Rect2 = entry[0]
						for v in [rect.position.x, rect.end.x]:
							if v > cell.x and v < cell.x + 1 and v not in xs:
								xs.append(v)
						for v in [rect.position.y, rect.end.y]:
							if v > cell.y and v < cell.y + 1 and v not in ys:
								ys.append(v)
		xs.sort()
		ys.sort()
		for j in range(ys.size() - 1):
			for i in range(xs.size() - 1):
				var a := Vector2(xs[i], ys[j])
				var b := Vector2(xs[i + 1], ys[j + 1])
				var center := (a + b) * 0.5
				var height := height_at(center)
				var tint: Color = ground[cell]
				var depth := _value(center, _water, _water_rects)
				if depth > 0:
					tint = WATER
					height += 0.025
				var corners := [a, Vector2(b.x, a.y), b, Vector2(a.x, b.y)]
				_quad(mesh, corners, [height, height, height, height], tint, depth > 0)
				count += 1
				for edge in range(4):
					var start: Vector2 = corners[edge]
					var end: Vector2 = corners[(edge + 1) % 4]
					var edge_vector := end - start
					var offset := Vector2(edge_vector.y, -edge_vector.x).normalized() * 0.00001
					var neighbor := height_at((start + end) * 0.5 + offset)
					if neighbor < height - 0.03:
						_quad(mesh, [start, end, end, start],
							[height, height, neighbor, neighbor], tint.darkened(0.32), true)
	if count == 0:
		return
	var instance := MeshInstance3D.new()
	instance.mesh = mesh.commit()
	material = ShaderMaterial.new()
	material.shader = PAINT_SHADER
	material.set_shader_parameter("painted", paint != null)
	if paint != null:
		material.set_shader_parameter("map_paint", ImageTexture.create_from_image(paint))
	instance.material_override = material
	add_child(instance)

func _quad(mesh: SurfaceTool, points: Array, heights: Array, tint: Color, use_tint: bool) -> void:
	for i in [0, 1, 2, 0, 2, 3]:
		var point: Vector2 = points[i]
		mesh.set_uv(point / dimensions)
		mesh.set_color(Color(tint.r, tint.g, tint.b, 1.0 if use_tint else 0.0))
		mesh.add_vertex(Vector3(point.x, heights[i], point.y))

func _add_decoration(object: Dictionary, origin: String, assets: Node) -> void:
	var kind := str(object.kind)
	var id := str(object.get("spr", kind))
	var anchor := Vector2(float(object.get("x", float(object.c) + 0.5)),
		float(object.get("y", float(object.r) + 0.5)))
	var sprite := Sprite3D.new()
	sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	sprite.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	sprite.flip_h = bool(object.get("mir", 0))
	sprite.rotation.z = deg_to_rad(-float(object.get("rot", 0)))
	add_child(sprite)
	sprite.position = Vector3(anchor.x, height_at(anchor), anchor.y)
	var scale_factor := float(object.get("s", 1))
	var height := (2.8 if kind == "tree" else 0.75) * scale_factor
	assets.load_texture(origin, ["/cfg/tex-file/" + id + ".png", "/tex/" + id + ".png"], sprite,
		func(texture: Texture2D, target: Sprite3D) -> void:
			target.texture = texture
			target.pixel_size = height / float(texture.get_height())
			target.offset.y = texture.get_height() * 0.5
	)
