extends RefCounted

const FAR := 10000.0
const STEPS := [Vector2i.LEFT, Vector2i.UP, Vector2i(-1, -1), Vector2i(1, -1)]

var planes: Array[Dictionary] = []

func build(terrain: Node3D) -> ImageTexture:
	var grid: Vector2i = Vector2i(terrain.cols, terrain.rows) * terrain.SUBDIVISIONS
	var meters: float = terrain.CELL / terrain.SUBDIVISIONS
	var wet := PackedByteArray()
	var levels := PackedFloat32Array()
	var distance := PackedFloat32Array()
	var nearest_level := PackedFloat32Array()
	wet.resize(grid.x * grid.y)
	levels.resize(wet.size())
	distance.resize(wet.size())
	distance.fill(FAR)
	nearest_level.resize(wet.size())
	var grouped_planes := {}
	for y in grid.y:
		for x in grid.x:
			var point: Vector2 = (Vector2(x, y) + Vector2(0.5, 0.5)) / terrain.SUBDIVISIONS
			if not terrain.supports(point) or terrain._painted_depth(point) == 0:
				continue
			var index: int = y * grid.x + x
			wet[index] = 1
			levels[index] = terrain.water_height(point)
			var band := roundi(levels[index] * 100.0)
			var at: Vector2 = point * float(terrain.CELL)
			var bounds: Rect2 = grouped_planes.get(band, Rect2(at, Vector2.ZERO))
			grouped_planes[band] = bounds.expand(at)
	for band in grouped_planes:
		planes.append({"height": float(band) / 100.0, "bounds": grouped_planes[band]})
	for y in grid.y:
		for x in grid.x:
			var index: int = y * grid.x + x
			if wet[index] != 1:
				continue
			if x == 0 or y == 0 or x == grid.x - 1 or y == grid.y - 1 or wet[index - 1] == 0 or wet[index + 1] == 0 or wet[index - grid.x] == 0 or wet[index + grid.x] == 0:
				distance[index] = 0.0
				nearest_level[index] = levels[index]
	for pass_index in 2:
		var direction := 1 if pass_index == 0 else -1
		var first: Vector2i = Vector2i.ZERO if direction == 1 else grid - Vector2i.ONE
		var end := grid if direction == 1 else -Vector2i.ONE
		for y in range(first.y, end.y, direction):
			for x in range(first.x, end.x, direction):
				var index: int = y * grid.x + x
				for step: Vector2i in STEPS:
					var neighbor := Vector2i(x, y) + step * direction
					if neighbor.x < 0 or neighbor.y < 0 or neighbor.x >= grid.x or neighbor.y >= grid.y:
						continue
					var from: int = neighbor.y * grid.x + neighbor.x
					var candidate := distance[from] + (1.0 if step.x == 0 or step.y == 0 else 1.4142)
					if candidate < distance[index]:
						distance[index] = candidate
						nearest_level[index] = nearest_level[from]
	var image := Image.create_empty(grid.x, grid.y, false, Image.FORMAT_RGBAH)
	for y in grid.y:
		for x in grid.x:
			var index: int = y * grid.x + x
			var wet_cell := wet[index] == 1
			var signed_distance := -(distance[index] + 0.5) * meters if wet_cell else maxf(distance[index] - 0.5, 0.0) * meters
			var level := levels[index] if wet_cell else nearest_level[index]
			image.set_pixel(x, y, Color(clampf(signed_distance, -16.0, 16.0), level, 0, 1))
	return ImageTexture.create_from_image(image)
