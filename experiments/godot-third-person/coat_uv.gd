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

static func guide(faces: PackedInt32Array, uvs: PackedVector2Array, side: int) -> Image:
	var result := Image.create_empty(side, side, false, Image.FORMAT_RGBA8)
	for i in range(0, faces.size(), 3):
		for j in range(3):
			var first := uvs[faces[i + j]] * (side - 1)
			var second := uvs[faces[i + (j + 1) % 3]] * (side - 1)
			var length := maxi(1, ceili(first.distance_to(second)))
			for fraction in range(length + 1):
				var pixel := Vector2i(first.lerp(second, float(fraction) / length).round())
				if Rect2i(0, 0, side, side).has_point(pixel):
					result.set_pixelv(pixel, Color("#dda969"))
	return result
