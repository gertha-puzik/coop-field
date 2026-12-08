extends Node3D

signal grass_build_tick

const MAP_PATH := "res://assets/valley.json"
const TERRAIN_SHADER := preload("res://valley.gdshader")
const TREE := preload("res://assets/tree.obj")
const EnvironmentTools := preload("res://workshop_environment.gd")
const ShorelineMap := preload("res://shoreline_map.gd")
const STONE := preload("res://assets/terrain-stone.jpg")
const GRASS := preload("res://assets/terrain-grass.jpg")
const Packs = preload("res://workshop_packs.gd")
const RENKA := preload("res://assets/renka/toon_realist_water.gdshader")
const Sculpt = preload("res://terrain_sculpt.gd")
const GroundGrass := preload("res://ground_grass.gd")
const ScatterChunks := preload("res://scatter_chunks.gd")
const Physics = preload("res://workshop_physics.gd")
const Kit = preload("res://kit_catalog.gd")
const DEFAULT_MODELS := {"tree": "CommonTree_1", "stone": "Rock_Medium_1", "plant": "Fern_1", "grass": "Grass_Common_Short"}
const MODEL_HEIGHTS := {"Деревья": 5.6, "Камни": 0.5, "Каменные тропы": 0.16, "Трава": 0.32, "Растения": 0.8, "Цветы": 0.45, "Грибы": 0.4}
const WATER_DEPTHS := [0.0, 0.12, 0.25, 0.47, 0.96]
const WATER_INSET := 0.08
const CELL := 1.75
const LIFT := 0.48
const SUBDIVISIONS := 5
const TERRAIN_CHUNK_CELLS := 14
const GROUND_LOAD_RANGE := 44.0
const GROUND_UNLOAD_RANGE := 57.0

var decorative_assets := false
var staged_grass := false
const REFLECTABLE_STONE := preload("res://reflectable_stone.gdshader")
var reflection_materials := {}
var workshop_nodes: Dictionary = {}
var ground_grass := GroundGrass.new()
var scatter_chunks := ScatterChunks.new()
var stream_scatter := false
var ground_chunks: Array[Dictionary] = []
var gameplay_volumes: Array[Node3D] = []
var zone_preview := false
var _object_cache := {}
var _object_index := -1
var map: Dictionary
var paint: Image
var cols: int
var rows: int
var zones: Dictionary = {}
var elevation: Dictionary = {}
var height_samples: Dictionary = {}
var _ground_material: ShaderMaterial
var _surface_mask_image: Image
var _sculpt_preview: Image
var _sculpt_texture: ImageTexture
var water: Dictionary = {}
var water_detail: Dictionary = {}
var _shore_vertices := {}
var _pond_levels := {}
var pond_material: ShaderMaterial
var shoreline := ShorelineMap.new()
var shore_texture: ImageTexture
var water_floor := INF
var _shore_tiles := {}
var _shore_outer := {}
var paths: Dictionary = {}
var _elevation_rects: Dictionary = {}
var _water_rects: Dictionary = {}
var _terrain_centers := PackedFloat32Array()
var _terrain_corners := PackedVector4Array()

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
	height_samples = map.get("height_samples", {})
	water = map.get("water", {})
	water_detail = map.get("water_detail", {})
	paths = map.get("paths", {}) if decorative_assets else {}
	_elevation_rects = _index_rects(elevation)
	_water_rects = _index_rects(water)
	_prepare_water_levels()
	_prepare_rounded_shores()
	_build_terrain()
	if pond_material:
		shore_texture = shoreline.build(self)
		apply_water_style(map.get("environment", {}))
	if _ground_material:
		ground_grass.build(self, _ground_material, staged_grass)
	if not map.get("bare", false):
		_scatter()
	sync_objects(map)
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

var firefly_markers: Array[Node3D] = []

func sync_objects(source: Dictionary) -> void:
	map = source
	var retained := {}
	scatter_chunks.clear()
	workshop_nodes.clear()
	gameplay_volumes.clear()
	firefly_markers.clear()
	var objects: Array = source.get("objects", [])
	for index in range(objects.size()):
		_object_index = index
		var object: Dictionary = objects[index]
		var id := str(object.get("editor_id", "slot:%d" % index))
		var cached: Dictionary = _object_cache.get(id, {})
		var placed: Node3D = cached.get("node")
		var properties := object.duplicate()
		properties.erase("group_id")
		var model := str(object.get("model", DEFAULT_MODELS.get(object.get("kind"), object.get("kind", ""))))
		var physics := Physics.profile(source, object, model)
		properties["_physics"] = physics
		if stream_scatter and ScatterChunks.accepts(model, physics):
			var point := Vector2(float(object.get("x", float(object.c) + 0.5)), float(object.get("y", float(object.r) + 0.5)))
			var angles := Vector3(deg_to_rad(float(object.get("pitch", 0))), 0.0, deg_to_rad(float(object.get("roll", 0))))
			var basis := Basis.from_euler(angles) * Basis(Vector3.UP, deg_to_rad(float(object.get("rot", 0))))
			scatter_chunks.add(model, _point(point, float(object.get("world_y", ground_height(point)))), basis, float(object.get("s", 1.0)), physics.shadow)
			continue
		if not is_instance_valid(placed) or cached.get("data") != properties:
			_remove_workshop_object(placed)
			_add_object(object)
			placed = workshop_nodes.get(index)
			if not is_instance_valid(placed):
				continue
			placed.rotation_degrees.x = float(object.get("pitch", 0))
			placed.rotation_degrees.z = float(object.get("roll", 0))
			if decorative_assets and object.get("kind") not in ["gameplay_zone", "fireflies"]:
				Physics.apply(placed, physics, index)
			cached = {"node": placed, "data": properties.duplicate(true), "index": index}
		elif cached.index != index:
			var bodies := placed.find_children("*", "CollisionObject3D", true, false)
			if placed is CollisionObject3D:
				bodies.append(placed)
			for body: CollisionObject3D in bodies:
				if body.has_meta("workshop_index"):
					body.set_meta("workshop_index", index)
			cached.index = index
		workshop_nodes[index] = placed
		if placed.has_node("FireflyPreview"):
			firefly_markers.append(placed)
		if placed.has_meta("gameplay_zone"):
			placed.get_node("ZonePreview").visible = zone_preview
			gameplay_volumes.append(placed)
		elif placed.has_meta("rain_shelter"):
			gameplay_volumes.append(placed)
		retained[id] = cached
	for id in _object_cache:
		if not retained.has(id):
			_remove_workshop_object(_object_cache[id].node)
	_object_cache = retained

func set_scatter_streaming(enabled: bool) -> void:
	if stream_scatter == enabled:
		return
	stream_scatter = enabled
	sync_objects(map)
	if not enabled:
		for chunk: Dictionary in ground_chunks:
			if not chunk.body.get_parent():
				chunk.surface.add_child(chunk.body)

func update_scatter_streaming(point: Vector3) -> void:
	if not stream_scatter:
		return
	var at := Vector2(point.x, point.z)
	for chunk: Dictionary in ground_chunks:
		var area: Rect2 = chunk.area
		var distance := at.distance_to(at.clamp(area.position, area.end))
		var body: StaticBody3D = chunk.body
		if body.get_parent():
			if distance > GROUND_UNLOAD_RANGE:
				chunk.surface.remove_child(body)
		elif distance <= GROUND_LOAD_RANGE:
			chunk.surface.add_child(body)
	scatter_chunks.update(point, self, MODEL_HEIGHTS)

func set_zone_preview(enabled: bool) -> void:
	zone_preview = enabled
	apply_trail_samples(map.get("trail_samples", {}))
	for marker in firefly_markers:
		marker.get_node("FireflyPreview").visible = enabled
	for volume in gameplay_volumes:
		if volume.has_node("ZonePreview"):
			volume.get_node("ZonePreview").visible = enabled

func is_trail(point: Vector2) -> bool:
	var tile := Vector2i((point * SUBDIVISIONS).floor())
	return map.get("trail_samples", {}).has("%d,%d" % [tile.x, tile.y])

func apply_trail_samples(samples: Dictionary) -> void:
	if not _ground_material:
		return
	_ground_material.set_shader_parameter("trail_preview", zone_preview and not samples.is_empty())
	if not zone_preview or samples.is_empty():
		return
	var size := Vector2i(cols, rows) * SUBDIVISIONS
	var mask := Image.create_empty(size.x, size.y, false, Image.FORMAT_R8)
	for key: String in samples:
		var pos := key.split(",")
		mask.set_pixel(int(pos[0]), int(pos[1]), Color.WHITE)
	_ground_material.set_shader_parameter("trail_mask", ImageTexture.create_from_image(mask))

func gameplay_at(point: Vector3) -> Dictionary:
	var result := {}
	for volume in gameplay_volumes:
		var local := volume.to_local(point)
		if volume.has_meta("rain_shelter") and volume.get_meta("rain_shelter").has_point(local):
			_add_cover(result, volume.get_meta("weather_cover", {}))
		if not volume.has_meta("zone_bounds") or not volume.get_meta("zone_bounds").has_point(local):
			continue
		var zone: Dictionary = volume.get_meta("gameplay_zone")
		result[zone.type] = zone.strength
		if zone.type == "shelter":
			_add_cover(result, zone)
			result.shelter_energy = zone.get("energy_rate", 0.0)
			result.shelter_comfort = zone.get("comfort_rate", 0.0)
	return result

func _add_cover(result: Dictionary, cover: Dictionary) -> void:
	result.shelter = true
	result.rain_cover = maxf(float(result.get("rain_cover", 0.0)), float(cover.get("rain_cover", 1.0)))
	result.wind_cover = maxf(float(result.get("wind_cover", 0.0)), float(cover.get("wind_cover", 0.75)))
	result.weather_audio = maxf(float(result.get("weather_audio", 0.0)), float(cover.get("weather_audio", 0.65)))
	result.can_dry = bool(result.get("can_dry", false)) or bool(cover.get("can_dry", true))

func _remove_workshop_object(node: Node3D) -> void:
	if is_instance_valid(node):
		node.get_parent().remove_child(node)
		node.queue_free()

func position_at(point: Vector2) -> Vector3:
	return _point(point, ground_height(point) + 0.04)

func ground_height(point: Vector2) -> float:
	var tile := Vector2i((point * SUBDIVISIONS).floor())
	var center := (Vector2(tile) + Vector2(0.5, 0.5)) / SUBDIVISIONS
	var extent := Vector2i(cols, rows) * SUBDIVISIONS
	if not _terrain_centers.is_empty() and Rect2i(Vector2i.ZERO, extent).has_point(tile):
		var index := tile.y * extent.x + tile.x
		var middle := _terrain_centers[index]
		if is_finite(middle):
			var local := point * SUBDIVISIONS - Vector2(tile) - Vector2(0.5, 0.5)
			var span := 2.0 * maxf(absf(local.x), absf(local.y))
			if span < 0.00001:
				return middle
			var edge := local / span
			var corner := _terrain_corners[index]
			var border: float
			if absf(local.y) >= absf(local.x):
				border = lerpf(corner.x, corner.y, edge.x + 0.5) if local.y <= 0.0 else lerpf(corner.w, corner.z, edge.x + 0.5)
			else:
				border = lerpf(corner.x, corner.w, edge.y + 0.5) if local.x <= 0.0 else lerpf(corner.y, corner.z, edge.y + 0.5)
			return lerpf(middle, border, span)

	var base := _bed_height(center)
	var local := (point - center) * SUBDIVISIONS
	var edge_weight := clampf(2.0 * maxf(absf(local.x), absf(local.y)), 0.0, 1.0)
	var middle := _centre_height(center, base)
	if edge_weight < 0.00001:
		return middle
	var edge := local / edge_weight
	var anchor := center + edge / SUBDIVISIONS
	var along_x := absf(local.y) >= absf(local.x)
	var axis := Vector2.RIGHT if along_x else Vector2.DOWN
	var fraction := edge.x + 0.5 if along_x else edge.y + 0.5
	var first := anchor - axis * fraction / SUBDIVISIONS
	var corners := _ground_corners([first, first + axis / SUBDIVISIONS], center, base)
	return lerpf(middle, lerpf(corners[0], corners[1], fraction), edge_weight)

func legacy_height(point: Vector2) -> float:
	var cell := (point * SUBDIVISIONS).floor() / SUBDIVISIONS
	return _bed_height(cell + Vector2.ONE * (0.5 / SUBDIVISIONS))

func _centre_offset(center: Vector2) -> float:
	if height_samples.is_empty():
		return 0.0
	var pixel := Vector2i((center * SUBDIVISIONS).floor())
	return (Sculpt.value(height_samples, pixel) + Sculpt.value(height_samples, pixel + Vector2i.RIGHT)
		+ Sculpt.value(height_samples, pixel + Vector2i.ONE) + Sculpt.value(height_samples, pixel + Vector2i.DOWN)) * 0.25

func _centre_height(center: Vector2, base: float) -> float:
	var middle := base + _centre_offset(center)
	var tile := Vector2i((center * SUBDIVISIONS).floor())
	if _shore_tiles.has(tile) and _painted_depth(center) == 0:
		return maxf(middle, water_height(center) + 0.02)
	return middle

func _ground_corners(corners: Array, center: Vector2, base: float) -> Array:
	var wet := _painted_depth(center) > 0
	var heights := _shore_heights(corners, center, base) if wet else []
	if not wet:
		heights.resize(corners.size())
		heights.fill(base)
	if height_samples.is_empty() and _shore_vertices.is_empty():
		return heights
	for index in range(corners.size()):
		var vertex: Vector2 = corners[index]
		var pixel := Vector2i((vertex * SUBDIVISIONS).round())
		var delta := Sculpt.value(height_samples, pixel) if not height_samples.is_empty() else 0.0
		if _shore_vertices.has(pixel):
			var level := water_height(center)
			var offset: float = _shore_vertices[pixel]
			heights[index] = level + offset + delta
			if offset > 0.0:
				heights[index] = maxf(heights[index], level + 0.02)
		elif not wet and _shore_outer.has(pixel):
			heights[index] = maxf(base + delta, water_height(center) + 0.02)
		elif delta != 0.0:
			var rim := _pond_rim(vertex)
			heights[index] = maxf(heights[index] + delta, rim) if not wet or heights[index] > base else heights[index] + delta
	return heights

func _prepare_rounded_shores() -> void:
	if not decorative_assets or (water.is_empty() and water_detail.is_empty()):
		return
	var wet_counts := {}
	var offsets := [Vector2i.ZERO, Vector2i.RIGHT, Vector2i.ONE, Vector2i.DOWN]
	for row in range(rows * SUBDIVISIONS):
		for column in range(cols * SUBDIVISIONS):
			var tile := Vector2i(column, row)
			var center := (Vector2(tile) + Vector2(0.5, 0.5)) / SUBDIVISIONS
			if _painted_depth(center) > 0 and _has_ground(center):
				water_floor = minf(water_floor, water_height(center))
				for offset: Vector2i in offsets:
					var corner := tile + offset
					wet_counts[corner] = int(wet_counts.get(corner, 0)) + 1
	# Blend the four incident tiles at shared vertices, then intersect each ground
	# triangle with the water plane. Both sides use the same shoreline vertices.
	for corner: Vector2i in wet_counts:
		var count: int = wet_counts[corner]
		if count == 4:
			continue
		var coverage := float(count) * 4.0
		for offset: Vector2i in [Vector2i.UP, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT]:
			coverage += float(wet_counts.get(corner + offset, 0))
		_shore_vertices[corner] = (16.0 - coverage) * 0.009
		for offset: Vector2i in offsets:
			_shore_tiles[corner - offset] = true
	for tile: Vector2i in _shore_tiles:
		var center := (Vector2(tile) + Vector2(0.5, 0.5)) / SUBDIVISIONS
		if _painted_depth(center) == 0:
			for offset: Vector2i in offsets:
				_shore_outer[tile + offset] = true

func _pond_rim(vertex: Vector2) -> float:
	if water.is_empty() and water_detail.is_empty():
		return -INF
	var half := 0.5 / SUBDIVISIONS
	var level := -INF
	var has_dry := false
	for direction: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		var point := vertex + direction * half
		if _has_ground(point):
			if _painted_depth(point) > 0:
				level = maxf(level, water_height(point) + 0.02)
			else:
				has_dry = true
	return level if has_dry else -INF

func _bed_height(point: Vector2) -> float:
	var depth := _painted_depth(point)
	return water_height(point) - WATER_DEPTHS[depth] if depth > 0 else _level(point, elevation) * LIFT

func water_height(point: Vector2) -> float:
	return _level(point, elevation) * LIFT - WATER_INSET + float(_pond_levels.get(Vector2i((point * SUBDIVISIONS).floor()), 0.0))

func surface_gradient(point: Vector2) -> Vector2:
	var step := 0.12
	return Vector2(ground_height(point + Vector2.RIGHT * step) - ground_height(point - Vector2.RIGHT * step),
		ground_height(point + Vector2.DOWN * step) - ground_height(point - Vector2.DOWN * step)) / (2.0 * step * CELL)

func is_near_water(point: Vector2, radius: float) -> bool:
	for index in range(8):
		if depth_at(point + Vector2.from_angle(index * TAU / 8.0) * radius) > 0:
			return true
	return depth_at(point) > 0

func pond_component(point: Vector2, edited_depths: Dictionary = {}) -> Dictionary:
	var start := Vector2i((point * SUBDIVISIONS).floor())
	var result := {}
	if _edited_depth(start, point, edited_depths) == 0:
		return result
	var queue: Array[Vector2i] = [start]
	result[start] = true
	var index := 0
	while index < queue.size():
		var tile := queue[index]
		index += 1
		for direction: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			var next := tile + direction
			var position := (Vector2(next) + Vector2(0.5, 0.5)) / SUBDIVISIONS
			if not result.has(next) and _has_ground(position) and _edited_depth(next, position, edited_depths) > 0:
				result[next] = true
				queue.append(next)
	return result

func _edited_depth(tile: Vector2i, point: Vector2, edited_depths: Dictionary) -> int:
	if not edited_depths.is_empty():
		var key := "%d,%d" % [tile.x, tile.y]
		if edited_depths.has(key):
			return int(edited_depths[key])
	return _painted_depth(point)

func water_levels_after_erase(detail: Dictionary) -> Dictionary:
	var levels := {}
	for key: String in map.get("pond_levels", {}):
		var parts := key.split(",")
		var start := (Vector2(float(parts[0]), float(parts[1])) + Vector2.ONE * 0.5) / SUBDIVISIONS
		var remaining := pond_component(start)
		for tile: Vector2i in remaining.keys():
			if detail.get("%d,%d" % [tile.x, tile.y], -1) == 0:
				remaining.erase(tile)
		while not remaining.is_empty():
			var tile: Vector2i = remaining.keys()[0]
			var point := (Vector2(tile) + Vector2.ONE * 0.5) / SUBDIVISIONS
			var component := pond_component(point, detail)
			levels["%d,%d" % [tile.x, tile.y]] = map.pond_levels[key]
			for member in component:
				remaining.erase(member)
	return levels

func _prepare_water_levels() -> void:
	var assigned := {}
	for id: String in map.get("pond_levels", {}):
		var parts := id.split(",")
		var start := Vector2i(int(parts[0]), int(parts[1]))
		if assigned.has(start):
			continue
		var point := (Vector2(start) + Vector2(0.5, 0.5)) / SUBDIVISIONS
		var offset: float = map.pond_levels[id]
		for tile: Vector2i in pond_component(point):
			assigned[tile] = true
			_pond_levels[tile] = offset
			for around: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT,
					Vector2i(-1, -1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(1, 1)]:
				var neighbor := (Vector2(tile + around) + Vector2(0.5, 0.5)) / SUBDIVISIONS
				if _painted_depth(neighbor) == 0:
					_pond_levels[tile + around] = offset

func depth_at(point: Vector2) -> int:
	var depth := _painted_depth(point)
	if depth == 0 and _shore_tiles.has(Vector2i((point * SUBDIVISIONS).floor())) and _has_ground(point):
		return 1 if ground_height(point) < water_height(point) else 0
	return depth

func _painted_depth(point: Vector2) -> int:
	var tile := Vector2i((point * SUBDIVISIONS).floor())
	var detail: Variant = water_detail.get("%d,%d" % [tile.x, tile.y]) if not water_detail.is_empty() else null
	var center := (Vector2(tile) + Vector2(0.5, 0.5)) / SUBDIVISIONS
	return int(detail) if detail != null else clampi(roundi(_level(center, water)), 0, 4)

static func paint_water(detail: Dictionary, outline: PackedVector2Array, depth: int, size: Vector2i, source: Node3D = null) -> bool:
	if outline.size() < 3:
		return false
	# Round corners before rasterizing the contour, including eraser strokes.
	var rounded := outline
	for _pass_index in 3:
		var smoothed := PackedVector2Array()
		for index in rounded.size():
			var start := rounded[index]
			var finish := rounded[(index + 1) % rounded.size()]
			smoothed.append(start.lerp(finish, 0.25))
			smoothed.append(start.lerp(finish, 0.75))
		rounded = smoothed
	var bounds := Rect2(rounded[0], Vector2.ZERO)
	for point in rounded:
		bounds = bounds.expand(point)
	var first := maxi(0, floori(bounds.position.y * SUBDIVISIONS))
	var end := mini(size.y * SUBDIVISIONS, ceili(bounds.end.y * SUBDIVISIONS))
	var changed := false
	for y in range(first, end):
		var sample_y := (float(y) + 0.5) / SUBDIVISIONS
		var crossings := PackedFloat32Array()
		for index in rounded.size():
			var start := rounded[index]
			var finish := rounded[(index + 1) % rounded.size()]
			if (start.y > sample_y) != (finish.y > sample_y):
				crossings.append(lerpf(start.x, finish.x, (sample_y - start.y) / (finish.y - start.y)))
		crossings.sort()
		for index in range(0, crossings.size() - 1, 2):
			var left := maxi(0, ceili(crossings[index] * SUBDIVISIONS - 0.5))
			var right := mini(size.x * SUBDIVISIONS, ceili(crossings[index + 1] * SUBDIVISIONS - 0.5))
			for x in range(left, right):
				var key := "%d,%d" % [x, y]
				var previous := int(detail.get(key, 0))
				if source != null and not detail.has(key):
					previous = source._painted_depth(Vector2((float(x) + 0.5) / SUBDIVISIONS, sample_y))
				var next := 0 if depth == 0 else maxi(previous, depth)
				if previous != next:
					detail[key] = next
					changed = true
	return changed

func _shore_heights(corners: Array, center: Vector2, bed: float) -> Array:
	var quarter := 0.5 / SUBDIVISIONS
	var heights := []
	for corner: Vector2 in corners:
		var total := 0.0
		var count := 0
		for offset: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
			var sample := corner + offset * quarter
			if not _has_ground(sample):
				continue
			if not decorative_assets:
				if _painted_depth(sample) == 0:
					total = _level(center, elevation) * LIFT
					count = 1
					break
				continue
			total += _bed_height(sample)
			count += 1
		heights.append(total / count if count > 0 else bed)
	return heights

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
	var width := cols * SUBDIVISIONS
	var height := rows * SUBDIVISIONS
	var heights := PackedFloat32Array()
	heights.resize(width * height)
	heights.fill(-INF)
	_terrain_centers.resize(width * height)
	_terrain_centers.fill(-INF)
	_terrain_corners.resize(width * height)
	var step := 1.0 / SUBDIVISIONS
	for row in range(height):
		for column in range(width):
			var center := Vector2(column + 0.5, row + 0.5) * step
			if _has_ground(center):
				var index := row * width + column
				var base := _bed_height(center)
				heights[index] = base
				_terrain_centers[index] = _centre_height(center, base)
				var a := Vector2(column, row) * step
				var b := a + Vector2.ONE * step
				var corner := _ground_corners([a, Vector2(b.x, a.y), b, Vector2(a.x, b.y)], center, base)
				_terrain_corners[index] = Vector4(corner[0], corner[1], corner[2], corner[3])
	var material := ShaderMaterial.new()
	material.shader = TERRAIN_SHADER
	material.set_shader_parameter("painted", paint != null)
	material.set_shader_parameter("grass", GRASS)
	material.set_shader_parameter("dirt_tile", preload("res://assets/terrain-soil.jpg"))
	material.set_shader_parameter("stony_dirt_tile", preload("res://assets/terrain-soil-stony.jpg"))
	material.set_shader_parameter("sand_tile", preload("res://assets/terrain-sand.jpg"))
	material.set_shader_parameter("stone_tile", STONE)
	if paint != null:
		paint.generate_mipmaps()
		material.set_shader_parameter("map_paint", ImageTexture.create_from_image(paint))
	_ground_material = material
	apply_surface_samples(map.get("surface_samples", {}))
	var span := TERRAIN_CHUNK_CELLS * SUBDIVISIONS if decorative_assets and (cols > 30 or rows > 30) else maxi(width, height)
	for row in range(0, height, span):
		for column in range(0, width, span):
			var area := Rect2i(column, row, mini(span, width - column), mini(span, height - row))
			_build_ground_chunk(area, heights, width, height)

func _build_ground_chunk(region: Rect2i, heights: PackedFloat32Array, width: int, height: int) -> void:
	var terrain := SurfaceTool.new()
	terrain.begin(Mesh.PRIMITIVE_TRIANGLES)
	var pond := SurfaceTool.new()
	pond.begin(Mesh.PRIMITIVE_TRIANGLES)
	var style: Dictionary = map.get("environment", {})
	var water_count := 0
	var step := 1.0 / SUBDIVISIONS
	for row in range(region.position.y, region.end.y):
		for column in range(region.position.x, region.end.x):
			var h := heights[row * width + column]
			if is_inf(h):
				continue
			var a := Vector2(column, row) * step
			var b := a + Vector2.ONE * step
			var corners := [a, Vector2(b.x, a.y), b, Vector2(a.x, b.y)]
			var center := (a + b) * 0.5
			var cell := Vector2i(center.floor())
			var path := paths.has("%d,%d" % [cell.x, cell.y])
			var depth := _painted_depth(center)
			var rounded := _shore_tiles.has(Vector2i(column, row))
			var has_grass: bool = zones.get(cell) != "cells" and not path
			var grassy := has_grass and depth == 0
			var tint := Color("#728446") if grassy else Color("#a18d57")
			var cached := _terrain_corners[row * width + column]
			var corner_heights := [cached.x, cached.y, cached.z, cached.w]
			var middle := _terrain_centers[row * width + column]
			if depth > 0 or rounded:
				var level := water_height(center)
				for edge in range(4):
					var next := (edge + 1) % 4
					var triangle := [_point(center, middle), _point(corners[edge], corner_heights[edge]), _point(corners[next], corner_heights[next])]
					if rounded:
						_triangle(terrain, triangle, Color("#a18d57"), 0.0, has_grass, Vector2.INF, level)
					else:
						_triangle(terrain, triangle, tint, 0.0)
					water_count += _water_triangle(pond, triangle, level, rounded)
			elif not is_equal_approx(corner_heights.min(), corner_heights.max()):
				for edge in range(4):
					var next := (edge + 1) % 4
					var triangle := [_point(center, middle), _point(corners[edge], corner_heights[edge]), _point(corners[next], corner_heights[next])]
					_triangle(terrain, triangle, tint, 0.0, grassy, center)
			else:
				_quad(terrain, corners, corner_heights, Vector3.UP, tint, 0.0, grassy)
			for edge in range(4):
				var offset: Vector2i = [Vector2i.UP, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT][edge]
				var adjacent := Vector2i(column, row) + offset
				var next_height := -INF
				if adjacent.x >= 0 and adjacent.y >= 0 and adjacent.x < width and adjacent.y < height:
					next_height = heights[adjacent.y * width + adjacent.x]
				var next := (edge + 1) % 4
				var start: Vector2 = corners[edge]
				var end: Vector2 = corners[next]
				var lower := [next_height, next_height]
				if is_inf(next_height):
					lower = [minf(-0.35, h - 0.25), minf(-0.35, h - 0.25)]
				else:
					var adjacent_heights := _terrain_corners[adjacent.y * width + adjacent.x]
					lower = [adjacent_heights[(edge + 3) % 4], adjacent_heights[(edge + 2) % 4]]
				var upper_a: float = corner_heights[edge]
				var upper_b: float = corner_heights[next]
				if lower[0] < upper_a - 0.001 or lower[1] < upper_b - 0.001:
					_quad(terrain, [start, start, end, end],
						[upper_a, minf(lower[0], upper_a), minf(lower[1], upper_b), upper_b],
						Vector3(offset.x, 0, offset.y), tint.darkened(0.35), 1.0)

	var mesh := terrain.commit()
	if not mesh:
		return
	var surface := _mesh(self, mesh, Vector3.ZERO, _ground_material)
	surface.create_trimesh_collision()
	if surface.get_child_count() > 0:
		var ground_body := surface.get_child(0) as StaticBody3D
		ground_body.collision_layer |= 16
		var meters := CELL / SUBDIVISIONS
		ground_chunks.append({"surface": surface, "body": ground_body,
			"area": Rect2(Vector2(region.position) * meters, Vector2(region.size) * meters)})
	if water_count <= 0:
		return
	var pond_mesh := pond.commit()
	if not pond_mesh or pond_mesh.get_surface_count() == 0:
		return
	if not pond_material:
		pond_material = _water_material()
		apply_water_style(style)
	var pond_surface := _mesh(self, pond_mesh, Vector3.ZERO, pond_material)
	pond_surface.layers = 1 << 18
	pond_surface.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _process(_delta: float) -> void:
	if ground_grass.building:
		grass_build_tick.emit()

func _exit_tree() -> void:
	ground_grass.build_cancelled = true
	if ground_grass.building:
		grass_build_tick.emit()
	for chunk: Dictionary in ground_chunks:
		if is_instance_valid(chunk.body) and not chunk.body.get_parent():
			chunk.body.free()

func apply_surface_samples(samples: Dictionary) -> void:
	if not _ground_material:
		return
	_ground_material.set_shader_parameter("auto_stone", bool(map.get("auto_stone", false)))
	_ground_material.set_shader_parameter("surface_painted", not samples.is_empty())
	if samples.is_empty():
		_surface_mask_image = null
		ground_grass.sync_surface(_ground_material)
		return
	var size := Vector2i(cols, rows) * SUBDIVISIONS + Vector2i.ONE
	var image := Image.create_empty(size.x, size.y, false, Image.FORMAT_RGBA8)
	image.fill(Color(0, 0, 0, 0))
	for id: String in samples:
		var parts := id.split(",")
		var weights: Array = samples[id]
		image.set_pixel(int(parts[0]), int(parts[1]), Color(weights[0], weights[1], weights[2], weights[3]))
	_surface_mask_image = image
	_ground_material.set_shader_parameter("surface_masks", ImageTexture.create_from_image(image))
	_ground_material.set_shader_parameter("surface_size", Vector2(size))
	ground_grass.sync_surface(_ground_material)

func footprint_surface(point: Vector2) -> String:
	if not supports(point) or depth_at(point) > 0:
		return ""
	var cell := Vector2i(point.floor())
	var soil := 1.0 if paths.has("%d,%d" % [cell.x, cell.y]) else 0.0
	var sand := 0.0
	if paint:
		var pixel := Vector2i(point / Vector2(cols, rows) * Vector2(paint.get_size())).clamp(Vector2i.ZERO, paint.get_size() - Vector2i.ONE)
		var tint := paint.get_pixelv(pixel)
		if tint.a > 0.5 and tint.r - tint.g > 0.04 and tint.r > tint.b * 1.15:
			sand = 1.0 if tint.r > 0.58 else 0.0
			soil = 1.0 - sand
	if _surface_mask_image:
		var p := point * SUBDIVISIONS
		var first := Vector2i(p.floor()).clamp(Vector2i.ZERO, _surface_mask_image.get_size() - Vector2i.ONE)
		var last := (first + Vector2i.ONE).min(_surface_mask_image.get_size() - Vector2i.ONE)
		var mix_x := fposmod(p.x, 1.0)
		var mix_y := fposmod(p.y, 1.0)
		var top := _surface_mask_image.get_pixelv(first).lerp(_surface_mask_image.get_pixel(last.x, first.y), mix_x)
		var bottom := _surface_mask_image.get_pixel(first.x, last.y).lerp(_surface_mask_image.get_pixelv(last), mix_x)
		var mask := top.lerp(bottom, mix_y)
		var base := 1.0 - clampf(mask.r + mask.g + mask.b + mask.a, 0.0, 1.0)
		soil = soil * base + mask.g
		sand = sand * base + mask.b
	if maxf(sand, soil) < 0.5:
		return ""
	return "sand" if sand > soil else "dirt"

func preview_sculpt(pending: Dictionary) -> void:
	if pending.is_empty() or not _ground_material:
		return
	if not _sculpt_preview:
		var size := Vector2i(cols, rows) * SUBDIVISIONS + Vector2i.ONE
		_sculpt_preview = Image.create_empty(size.x, size.y, false, Image.FORMAT_RF)
		_sculpt_texture = ImageTexture.create_from_image(_sculpt_preview)
		_ground_material.set_shader_parameter("sculpt_preview", _sculpt_texture)
		_ground_material.set_shader_parameter("sculpt_size", Vector2(size))
		_ground_material.set_shader_parameter("show_sculpt_preview", true)
	for pixel: Vector2i in pending:
		var offset: float = float(pending[pixel]) - Sculpt.value(height_samples, pixel)
		_sculpt_preview.set_pixelv(pixel, Color(offset, 0.0, 0.0))
	_sculpt_texture.update(_sculpt_preview)

func clear_sculpt_preview() -> void:
	if _sculpt_preview:
		_ground_material.set_shader_parameter("show_sculpt_preview", false)
		_sculpt_preview = null
		_sculpt_texture = null

func _water_material() -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = RENKA
	material.set_shader_parameter("refraction_strength", 0.0)
	material.set_shader_parameter("foam_distance", 0.075)
	material.set_shader_parameter("foam_noise_texture", _water_noise(false))
	material.set_shader_parameter("wave_noise_texture", _water_noise(true))
	return material

func apply_water_style(style: Dictionary) -> void:
	if not pond_material:
		return
	var tint := Color(style.get("water_tint", "#ffffff"))
	var clear := decorative_assets and int(style.get("water", 0)) == 1
	pond_material.set_shader_parameter("shallow_color", (Color(0.20, 0.47, 0.48, 0.42) if clear else Color(0.29, 0.48, 0.56, 0.78)) * tint)
	pond_material.set_shader_parameter("deep_color", Color(0.06, 0.19, 0.16, 0.92) * tint)
	pond_material.set_shader_parameter("caustic_strength", 0.32 if clear else 0.0)
	_ground_material.set_shader_parameter("riverbed_shading", clear and shore_texture != null)
	pond_material.set_shader_parameter("normal_strength", 0.55 * float(style.get("wave_scale", 1.0)))
	pond_material.set_shader_parameter("wave_speed", Vector2(0.025, 0.018) * (0.75 + float(style.get("wind", 0.45)) * 0.55))
	for material in [pond_material, _ground_material]:
		material.set_shader_parameter("shore_enabled", shore_texture != null and style.get("shore_enabled", true))
		if shore_texture:
			material.set_shader_parameter("shore_map", shore_texture)
		for key in ["shore_height", "shore_speed", "shore_width", "shore_spacing", "shore_foam"]:
			material.set_shader_parameter(key, style.get(key, EnvironmentTools.WATER_VALUES[key][1]))

func _water_noise(normal: bool) -> NoiseTexture2D:
	var texture := NoiseTexture2D.new()
	texture.width = 128
	texture.height = 128
	texture.seamless = true
	texture.as_normal_map = normal
	texture.noise = FastNoiseLite.new()
	return texture

func _quad(builder: SurfaceTool, corners: Array, heights: Array, normal: Vector3, color: Color, tint_weight: float, grassy := false) -> void:
	for index in [0, 1, 2, 0, 2, 3]:
		var point: Vector2 = corners[index]
		builder.set_uv(point / Vector2(cols, rows))
		builder.set_normal(normal)
		builder.set_uv2(Vector2(float(grassy), 0.0))
		builder.set_color(Color(color.r, color.g, color.b, tint_weight))
		builder.add_vertex(_point(point, heights[index]))

func _triangle(builder: SurfaceTool, triangle: Array, color: Color, tint_weight: float, grassy := false,
		smooth_center := Vector2.INF, bank_level := INF) -> void:
	var normal: Vector3 = (triangle[2] - triangle[0]).cross(triangle[1] - triangle[0]).normalized()
	for vertex: Vector3 in triangle:
		builder.set_uv(Vector2(vertex.x / (CELL * cols), vertex.z / (CELL * rows)))
		if smooth_center != Vector2.INF:
			var sample := Vector2(vertex.x, vertex.z) / CELL
			builder.set_normal(_sculpt_normal(sample))
		else:
			builder.set_normal(normal)
		var coverage := float(grassy)
		var tint := color
		if not is_inf(bank_level) and grassy:
			coverage = smoothstep(bank_level - 0.09, bank_level + WATER_INSET, vertex.y)
			tint = color.lerp(Color("#728446"), coverage)
		builder.set_uv2(Vector2(coverage, 0.0))
		builder.set_color(Color(tint.r, tint.g, tint.b, tint_weight))
		builder.add_vertex(vertex)

func _sculpt_normal(point: Vector2) -> Vector3:
	var radius := 0.5 / SUBDIVISIONS
	var a := (point - Vector2.RIGHT * radius).clamp(Vector2.ZERO, Vector2(cols, rows))
	var b := (point + Vector2.RIGHT * radius).clamp(Vector2.ZERO, Vector2(cols, rows))
	var c := (point - Vector2.DOWN * radius).clamp(Vector2.ZERO, Vector2(cols, rows))
	var d := (point + Vector2.DOWN * radius).clamp(Vector2.ZERO, Vector2(cols, rows))
	# Only the continuous layer contributes to shading, so legacy cliff faces stay sharp.
	var dx := _sample_offset(b) - _sample_offset(a)
	var dz := _sample_offset(d) - _sample_offset(c)
	return Vector3(-dx, 2.0 * radius * CELL, -dz).normalized()

func _sample_offset(point: Vector2) -> float:
	var pixel := Vector2i((point * SUBDIVISIONS).floor())
	var fraction := point * SUBDIVISIONS - Vector2(pixel)
	return lerpf(
		lerpf(Sculpt.value(height_samples, pixel), Sculpt.value(height_samples, pixel + Vector2i.RIGHT), fraction.x),
		lerpf(Sculpt.value(height_samples, pixel + Vector2i.DOWN), Sculpt.value(height_samples, pixel + Vector2i.ONE), fraction.x),
		fraction.y)

func _water_triangle(builder: SurfaceTool, ground: Array, level: float, extend_bank: bool) -> int:
	# Beyond this height no crest can cover the ground. Use the same triangles
	# for the actual shoreline and its small extension beneath the bank.
	var flooded := _clip_under_level(ground, level + 0.16) if extend_bank else _clip_under_level(ground, level)
	for index in range(1, flooded.size() - 1):
		for vertex: Vector3 in [flooded[0], flooded[index], flooded[index + 1]]:
			builder.set_uv(Vector2(vertex.x / (CELL * cols), vertex.z / (CELL * rows)))
			builder.set_uv2(Vector2(0.0, maxf(0.0, level - vertex.y)))
			builder.set_normal(Vector3.UP)
			builder.add_vertex(Vector3(vertex.x, level, vertex.z))
	return maxi(0, flooded.size() - 2)

func _clip_under_level(ground: Array, level: float) -> Array[Vector3]:
	var outline: Array[Vector3] = []
	for index in range(3):
		var first: Vector3 = ground[index]
		var second: Vector3 = ground[(index + 1) % 3]
		if first.y <= level:
			outline.append(first)
		if (first.y < level and second.y > level) or (first.y > level and second.y < level):
			outline.append(first.lerp(second, (level - first.y) / (second.y - first.y)))
	return outline

func _scatter() -> void:
	var random := RandomNumberGenerator.new()
	random.seed = 4162
	var grass := _archive_grass_mesh()
	var rock := SphereMesh.new()
	rock.radial_segments = 6
	rock.rings = 3
	rock.height = 0.5
	rock.material = _reflectable_stone("scatter", Color("#a6a592"))
	var plants: Array[Transform3D] = []
	var stones: Array[Transform3D] = []
	for i in range(clampi(cols * rows * 3, 350, 5000)):
		var point := Vector2(random.randf() * cols, random.randf() * rows)
		if not supports(point) or zones.get(Vector2i(point.floor())) == "cells" or depth_at(point) > 0 or paths.has("%d,%d" % [floori(point.x), floori(point.y)]):
			continue
		var height := random.randf_range(0.5, 1.2)
		var at := position_at(point)
		var turn := Basis(Vector3.UP, random.randf_range(0, TAU))
		if i % 19 == 0:
			stones.append(Transform3D(turn.scaled(Vector3(0.31, 0.39, 0.27) * height), at))
		elif grass:
			at.y += 0.07 * height
			plants.append(Transform3D(turn.scaled(Vector3(1, height, 1)), at))
	if grass:
		_add_scatter(grass, plants, true, random)
	_add_scatter(rock, stones, false, random)

func _archive_grass_mesh() -> Mesh:
	if decorative_assets and int(map.get("environment", {}).get("grass", 0)) == 1:
		var material := Packs.material("grass.gdshader", "card_height")
		if material:
			var image := Image.load_from_file(Packs.DIRECTORY.path_join("grass_round.png"))
			if image and not image.is_empty():
				material.set_shader_parameter("card_texture", ImageTexture.create_from_image(image))
				material.set_shader_parameter("card_3d", false)
				material.set_shader_parameter("card_height", 0.21)
				material.set_shader_parameter("card_width", 0.22)
				material.set_shader_parameter("base_color", Color("#889955"))
				material.set_shader_parameter("shade_color", Color("#596b39"))
				material.set_shader_parameter("highlight_color", Color("#a7b66e"))
				var card := SurfaceTool.new()
				card.begin(Mesh.PRIMITIVE_TRIANGLES)
				for uv in [Vector2(0, 0), Vector2(1, 0), Vector2(0, 1), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]:
					card.set_uv(uv)
					card.set_normal(Vector3.UP)
					card.add_vertex(Vector3(uv.x - 0.5, uv.y, 0))
				card.set_material(material)
				return card.commit()
	return null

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
	var at := _point(point, float(object.get("world_y", ground_height(point))))
	var size := float(object.get("s", 1.0))
	var kind := str(object.get("kind", ""))
	var model_id := str(object.get("model", DEFAULT_MODELS.get(kind, "")))
	if decorative_assets and Packs.EFFECTS.has(model_id):
		_add_kit_effect(model_id, at, size, float(object.get("rot", 0)))
		return
	if decorative_assets and Kit.MODELS.has(model_id):
		_add_kit_model(model_id, at, size, float(object.get("rot", 0)))
		return
	match kind:
		"fireflies":
			workshop_nodes[_object_index] = preload("res://firefly_swarm.gd").place_marker(self, at, _object_index, zone_preview)
		"gameplay_zone":
			var zone := Physics.clean_zone(object.get("zone"))
			if not zone.is_empty():
				var volume := Physics.make_zone(self, zone, at, _object_index)
				volume.rotation_degrees.y = float(object.get("rot", 0))
				workshop_nodes[_object_index] = volume
		"cave", "rock_arch":
			_add_rock_shelter(kind == "cave", at, size, float(object.get("rot", 0)))
		"cliff":
			_add_cliff(object, point)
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
			preload("res://weather_foliage.gd").apply(tree, 0.36)
			tree.scale = Vector3.ONE * factor
			tree.rotation_degrees.y = float(object.get("rot", 0))
		"stone":
			var body := _prop_collision(at, 0.48 * size, 0.5 * size)
			var rock := SphereMesh.new()
			rock.radial_segments = 7
			rock.rings = 4
			_mesh(body, rock, Vector3.UP * 0.23 * size, _reflectable_stone("plain", Color("#858b80"))).scale = Vector3(1.0, 0.55, 0.9) * size
		"plant":
			var plant := PrismMesh.new()
			plant.size = Vector3(0.26, 0.39, 0.21) * size
			var shrub := _mesh(self, plant, at + Vector3.UP * plant.size.y * 0.5, _material(Color("#65824d")))
			preload("res://weather_foliage.gd").apply(shrub, 0.18)
		"waterfall":
			var sheet := PlaneMesh.new()
			sheet.size = Vector2(0.9, 1.2) * size
			var front := _mesh(self, sheet, at + Vector3.UP * 0.6 * size, _material(Color("#71a7bd")))
			front.rotation_degrees = Vector3(90, float(object.get("rot", 0)), 0)

func _stone_object_surface() -> ShaderMaterial:
	return _reflectable_stone("shelter", Color.WHITE, STONE, 0.92, true)

func _reflectable_stone(key: Variant, color: Color, texture: Texture2D = null, roughness := 0.85, triplanar := false) -> ShaderMaterial:
	if not reflection_materials.has(key):
		var material := ShaderMaterial.new()
		material.shader = REFLECTABLE_STONE
		material.set_shader_parameter("stone_color", color)
		if texture:
			material.set_shader_parameter("stone_texture", texture)
		material.set_shader_parameter("stone_roughness", roughness)
		material.set_shader_parameter("world_triplanar", triplanar)
		reflection_materials[key] = material
	return reflection_materials[key]

func _add_rock_shelter(cave: bool, at: Vector3, factor: float, angle: float) -> void:
	var root := StaticBody3D.new()
	root.collision_layer = 1 | 8
	root.set_meta("workshop_index", _object_index)
	add_child(root)
	root.position = at
	root.rotation_degrees.y = angle
	workshop_nodes[_object_index] = root
	root.set_meta("weather_cover", {"wind_cover": 1.0 if cave else 0.5, "weather_audio": 1.0 if cave else 0.5})
	root.set_meta("rain_shelter", AABB(Vector3(-0.65, 0.0, -1.18) * factor, Vector3(1.30, 1.7, 2.28) * factor))
	var stones := [
		[Vector3(-1.18, 0.94, 0), Vector3(1.05, 2.0, 2.4), 0.10],
		[Vector3(1.18, 0.94, 0), Vector3(1.05, 2.0, 2.4), -0.10],
		[Vector3(0, 2.07, 0), Vector3(3.3, 0.85, 2.55), -0.04],
	]
	if cave:
		stones.append([Vector3(0, 0.92, 1.0), Vector3(1.8, 2.0, 0.7), 0.0])
	for i in range(stones.size()):
		var dimensions: Vector3 = stones[i][1] * factor
		var rock := _shelter_stone(dimensions, i)
		var node := _mesh(root, rock, stones[i][0] * factor, _stone_object_surface())
		node.rotation.z = stones[i][2]
		var collider := CollisionShape3D.new()
		collider.shape = rock.create_convex_shape()
		root.add_child(collider)
		collider.transform = node.transform

func _shelter_stone(size: Vector3, salt: int) -> ArrayMesh:
	var outline := Sculpt.cliff_outline(1.0)
	var low: Array[Vector3] = []
	var rim: Array[Vector3] = []
	var crown: Array[Vector3] = []
	for i in range(outline.size()):
		var point := Vector3(outline[i].x * size.x, 0.0, outline[i].y * size.z / 0.68)
		low.append(point * 0.83 - Vector3.UP * size.y * 0.5)
		rim.append(point + Vector3.UP * size.y * (0.17 + 0.06 * sin(float(i + salt))))
		crown.append(point * (0.69 + 0.12 * cos(float(i + salt))) + Vector3.UP * size.y * 0.5)
	var builder := SurfaceTool.new()
	builder.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(outline.size()):
		var j := (i + 1) % outline.size()
		_triangle(builder, [Vector3.UP * size.y * 0.5, crown[i], crown[j]], Color.WHITE, 1.0)
		_triangle(builder, [Vector3.DOWN * size.y * 0.5, low[j], low[i]], Color.WHITE, 1.0)
		for section in [[crown, rim], [rim, low]]:
			_triangle(builder, [section[0][i], section[1][i], section[1][j]], Color.WHITE, 1.0)
			_triangle(builder, [section[0][i], section[1][j], section[0][j]], Color.WHITE, 1.0)
	return builder.commit()

func _add_cliff(object: Dictionary, point: Vector2) -> void:
	var scale_factor := float(object.get("s", 1.0))
	var width := float(object.get("width", 5.0)) * scale_factor
	var cliff_height := float(object.get("height", 1.8)) * scale_factor
	var outline := Sculpt.cliff_outline(width)
	var angle := deg_to_rad(float(object.get("rot", 0.0)))
	var foundation := ground_height(point)
	var bottom := foundation
	for index in range(outline.size()):
		outline[index] = point + outline[index].rotated(-angle) / CELL
		var level := ground_height(outline[index])
		foundation = maxf(foundation, level)
		bottom = minf(bottom, level)
	# Anchor legacy stamps to the terrain once, before any later sculpting.
	var anchor := float(object.get("cliff_base", foundation))
	object.cliff_base = anchor
	var top := anchor + cliff_height
	bottom = minf(anchor, bottom) - 0.25
	var placement := float(object.get("world_y", anchor))
	top += placement - anchor
	bottom += placement - anchor
	var builder := SurfaceTool.new()
	builder.begin(Mesh.PRIMITIVE_TRIANGLES)
	for index in range(outline.size()):
		var a := outline[index]
		var b := outline[(index + 1) % outline.size()]
		_triangle(builder, [_point(point, top), _point(a, top), _point(b, top)], Color.WHITE, 1.0)
		var edge := b - a
		var side := Vector2(edge.y, -edge.x).normalized()
		_quad(builder, [a, a, b, b], [top, bottom, bottom, top], Vector3(side.x, 0.0, side.y), Color.WHITE, 1.0)
	var mesh := builder.commit()
	var host := StaticBody3D.new()
	host.collision_layer = 1 | 8
	host.set_meta("workshop_index", _object_index)
	add_child(host)
	host.position = _point(point, placement)
	var surface := _mesh(host, mesh, -host.position, _stone_object_surface())
	var shape := mesh.create_trimesh_shape()
	shape.backface_collision = true
	var collision := CollisionShape3D.new()
	collision.shape = shape
	host.add_child(collision)
	collision.position = surface.position
	workshop_nodes[_object_index] = host
	if width >= 6.0 and cliff_height >= 2.2:
		var occluder := OccluderInstance3D.new()
		occluder.name = "CliffOccluder"
		var box := BoxOccluder3D.new()
		# This box fits inside the bevelled plateau and stays below its top.
		box.size = Vector3(width * 0.66, cliff_height * 0.9, width * 0.60)
		occluder.occluder = box
		host.add_child(occluder)
		occluder.position.y = cliff_height * 0.5
		occluder.rotation.y = angle

func _add_kit_model(model_id: String, at: Vector3, size: float, angle: float) -> void:
	var group: String = Kit.MODELS[model_id]
	var container: Node3D
	if group == "Деревья":
		container = _prop_collision(at, 0.42 * size, 4.0 * size)
	else:
		container = StaticBody3D.new() if group in ["Камни", "Каменные тропы"] else Node3D.new()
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
	if group in ["Деревья", "Растения", "Цветы", "Трава"]:
		for part: MeshInstance3D in meshes:
			preload("res://weather_foliage.gd").apply(part, 0.38 if group == "Деревья" else 0.22)
	if group == "Деревья":
		container.set_meta("rain_shelter", AABB(Vector3(-1.6, 0, -1.6) * size, Vector3(3.2, 3.6, 3.2) * size))
		container.set_meta("weather_cover", {"rain_cover": 0.45, "wind_cover": 0.4, "weather_audio": 0.25})
	model.scale = Vector3.ONE * factor
	model.position = -Vector3(bounds.get_center().x, bounds.position.y, bounds.get_center().z) * factor
	workshop_nodes[_object_index] = container
	if container is StaticBody3D:
		container.set_meta("workshop_index", _object_index)
		container.collision_layer |= 8
	if group in ["Камни", "Каменные тропы"]:
		for mesh: MeshInstance3D in meshes:
			for index in mesh.mesh.get_surface_count():
				var source := mesh.get_active_material(index) as StandardMaterial3D
				if source and source.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED:
					mesh.set_surface_override_material(index, _reflectable_stone(
						source, source.albedo_color, source.albedo_texture, source.roughness))
			var surface := mesh.mesh.get_faces()
			var local := container.global_transform.affine_inverse() * mesh.global_transform
			for i in range(surface.size()):
				surface[i] = local * surface[i]
			var shape := ConcavePolygonShape3D.new()
			shape.set_faces(surface)
			shape.backface_collision = true
			var collider := CollisionShape3D.new()
			collider.shape = shape
			container.add_child(collider)

	else:
		var pick := StaticBody3D.new()
		pick.collision_layer = 8
		pick.collision_mask = 0
		pick.set_meta("workshop_index", _object_index)
		visual.add_child(pick)
		var box := BoxShape3D.new()
		box.size = (bounds.size * factor).max(Vector3.ONE * 0.13)
		var collider := CollisionShape3D.new()
		collider.shape = box
		pick.add_child(collider)
		collider.position.y = box.size.y * 0.5

func _add_kit_effect(id: String, at: Vector3, size: float, angle: float) -> void:
	var host := Node3D.new()
	add_child(host)
	host.position = at
	workshop_nodes[_object_index] = host
	var selector := StaticBody3D.new()
	selector.collision_layer = 8
	selector.collision_mask = 0
	selector.set_meta("workshop_index", _object_index)
	host.add_child(selector)
	var collider := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(0.6, 1.0, 0.6)
	collider.position.y = 0.45
	collider.shape = shape
	selector.add_child(collider)
	var scene := Packs.effect(id)
	if scene == null:
		_mesh(host, SphereMesh.new(), Vector3.UP * 0.25, _material(Color("#a87bc8"))).scale = Vector3.ONE * 0.36
		return
	var effect := scene.instantiate() as Node3D
	effect.rotation_degrees.y = angle
	host.add_child(effect)
	for particle: GPUParticles3D in effect.find_children("*", "GPUParticles3D", true, false):
		particle.one_shot = false
		particle.amount_ratio = clampf(size * 0.7, 0.1, 1.0)
		particle.emitting = true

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
