extends RefCounted

const RIDGE_THRESHOLD := 0.85

static func mesh_for(shape: Shape3D) -> ArrayMesh:
	if not shape is ConcavePolygonShape3D:
		return shape.get_debug_mesh()
	var faces := (shape as ConcavePolygonShape3D).get_faces()
	var edges := {}
	for index in range(0, faces.size(), 3):
		var vertices := [faces[index], faces[index + 1], faces[index + 2]]
		var normal: Vector3 = (vertices[1] - vertices[0]).cross(vertices[2] - vertices[0]).normalized()
		if normal.is_zero_approx():
			continue
		for side in range(3):
			var a: Vector3 = vertices[side].snapped(Vector3.ONE * 0.0001)
			var b: Vector3 = vertices[(side + 1) % 3].snapped(Vector3.ONE * 0.0001)
			var edge := [a, b] if a < b else [b, a]
			if edges.has(edge):
				var incidence: Array = edges[edge]
				incidence[1] = incidence[1] or (incidence[0] as Vector3).dot(normal) < RIDGE_THRESHOLD
				incidence[2] += 1
			else:
				edges[edge] = [normal, false, 1]
	var lines := PackedVector3Array()
	for edge: Array in edges:
		var incidence: Array = edges[edge]
		if incidence[1] or incidence[2] == 1:
			lines.append(edge[0])
			lines.append(edge[1])
	if lines.is_empty():
		return shape.get_debug_mesh()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = lines
	var result := ArrayMesh.new()
	result.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arrays)
	return result
