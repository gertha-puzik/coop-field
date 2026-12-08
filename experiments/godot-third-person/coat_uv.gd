extends RefCounted

static func weights(point: Vector3, a: Vector3, b: Vector3, c: Vector3) -> Vector3:
	var ab := b - a
	var ac := c - a
	var offset := point - a
	var d00 := ab.dot(ab)
	var d01 := ab.dot(ac)
	var d11 := ac.dot(ac)
	var determinant := d00 * d11 - d01 * d01
	if absf(determinant) < 0.00000000000001:
		return Vector3(-1.0, -1.0, -1.0)
	var u := (d11 * offset.dot(ab) - d01 * offset.dot(ac)) / determinant
	var v := (d00 * offset.dot(ac) - d01 * offset.dot(ab)) / determinant
	return Vector3(1.0 - u - v, u, v)

static func inside(bary: Vector3) -> bool:
	return minf(bary.x, minf(bary.y, bary.z)) >= -0.0001

static func point_at(uv: Vector2, faces: PackedInt32Array, uvs: PackedVector2Array, vertices: PackedVector3Array) -> Variant:
	for i in range(0, faces.size(), 3):
		var a := uvs[faces[i]]
		var b := uvs[faces[i + 1]]
		var c := uvs[faces[i + 2]]
		var bary := weights(Vector3(uv.x, uv.y, 0), Vector3(a.x, a.y, 0), Vector3(b.x, b.y, 0), Vector3(c.x, c.y, 0))
		if inside(bary):
			return vertices[faces[i]] * bary.x + vertices[faces[i + 1]] * bary.y + vertices[faces[i + 2]] * bary.z
	return null

static func mirror(point: Vector3, faces: PackedInt32Array, uvs: PackedVector2Array, vertices: PackedVector3Array) -> Vector2:
	var reflected := Vector3(-point.x, point.y, point.z)
	var best_uv := Vector2(-1, -1)
	var distance := INF
	for i in range(0, faces.size(), 3):
		var a := vertices[faces[i]]
		var b := vertices[faces[i + 1]]
		var c := vertices[faces[i + 2]]
		if absf(point.x) > 0.012 and signf(a.x + b.x + c.x) != signf(reflected.x):
			continue
		var bary := weights(reflected, a, b, c)
		var projected := a * bary.x + b * bary.y + c * bary.z
		if not inside(bary):
			for edge in [[a, b], [b, c], [c, a]]:
				var candidate := Geometry3D.get_closest_point_to_segment(reflected, edge[0], edge[1])
				if reflected.distance_squared_to(candidate) < reflected.distance_squared_to(projected) or not inside(bary):
					projected = candidate
					bary = weights(candidate, a, b, c)
		var error := reflected.distance_squared_to(projected)
		if error < distance and inside(bary):
			distance = error
			best_uv = uvs[faces[i]] * bary.x + uvs[faces[i + 1]] * bary.y + uvs[faces[i + 2]] * bary.z
	return best_uv

# Adjacent triangles share an island only across the same surface edge.
static func islands(faces: PackedInt32Array, uvs: PackedVector2Array, vertices: PackedVector3Array) -> PackedInt32Array:
	var parent := PackedInt32Array()
	parent.resize(faces.size() / 3)
	var edges := {}
	var corners := PackedStringArray()
	corners.resize(uvs.size())
	for i in uvs.size():
		corners[i] = "%s/%s" % [Vector3i((vertices[i] * 100000.0).round()), Vector2i((uvs[i] * 1000000.0).round())]
	for triangle in parent.size():
		parent[triangle] = triangle
		for side in 3:
			var a := corners[faces[triangle * 3 + side]]
			var b := corners[faces[triangle * 3 + (side + 1) % 3]]
			var edge := a + "|" + b if a < b else b + "|" + a
			if edges.has(edge):
				parent[_island_root(parent, triangle)] = _island_root(parent, edges[edge])
			else:
				edges[edge] = triangle
	for triangle in parent.size():
		parent[triangle] = _island_root(parent, triangle)
	return parent

static func _island_root(parent: PackedInt32Array, triangle: int) -> int:
	while parent[triangle] != triangle:
		triangle = parent[triangle]
	return triangle

static func island_pixels(faces: PackedInt32Array, uvs: PackedVector2Array, groups: PackedInt32Array, side: int, triangles: PackedInt32Array) -> PackedInt32Array:
	var pixels := PackedInt32Array()
	pixels.resize(side * side)
	pixels.fill(-1)
	triangles.resize(pixels.size())
	triangles.fill(-1)
	var interior := PackedByteArray()
	interior.resize(pixels.size())
	for triangle in groups.size():
		var a := uvs[faces[triangle * 3]] * side
		var b := uvs[faces[triangle * 3 + 1]] * side
		var c := uvs[faces[triangle * 3 + 2]] * side
		var lower := Vector2i(a.min(b).min(c).floor()).clamp(Vector2i.ZERO, Vector2i.ONE * (side - 1))
		var upper := Vector2i(a.max(b).max(c).ceil()).clamp(Vector2i.ZERO, Vector2i.ONE * (side - 1))
		var denominator := (b - a).cross(c - a)
		if absf(denominator) < 0.00001:
			continue
		var island := groups[triangle]
		for y in range(lower.y, upper.y + 1):
			for x in range(lower.x, upper.x + 1):
				var v := Vector2(x + 0.5, y + 0.5) - a
				var left := v.cross(c - a) / denominator
				var right := (b - a).cross(v) / denominator
				var edge := minf(left, minf(right, 1.0 - left - right))
				if edge < -0.00001:
					continue
				var index := y * side + x
				var inside_triangle := edge > 0.00001
				if pixels[index] != -1 and pixels[index] != island or inside_triangle and interior[index] != 0:
					pixels[index] = -2
					triangles[index] = -1
				elif triangles[index] < 0 or inside_triangle:
					pixels[index] = island
					triangles[index] = triangle
					interior[index] = int(inside_triangle)
	return pixels

static func island_guide(pixels: PackedInt32Array, side: int) -> Image:
	var result := Image.create_empty(side, side, false, Image.FORMAT_RGBA8)
	for y in side:
		for x in side:
			var index := y * side + x
			var island := pixels[index]
			if island < 0:
				continue
			if x == 0 or x == side - 1 or y == 0 or y == side - 1 or pixels[index - 1] != island or pixels[index + 1] != island or pixels[index - side] != island or pixels[index + side] != island:
				result.set_pixel(x, y, Color("#dda969"))
	return result
