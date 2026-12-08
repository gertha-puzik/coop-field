extends RefCounted

const Sculpt = preload("res://terrain_sculpt.gd")
const LINE := Color("#ffd484")

static func draw(overlay: Control, camera: Camera3D, terrain: Node3D, cursor: Vector2, extent: Vector2,
		cell_size: float, radius: float, width: float, height: float, angle: float, stamp: bool) -> void:
	var screen := PackedVector2Array()
	var rim := PackedVector3Array()
	var outline := Sculpt.cliff_outline(width) if stamp else PackedVector2Array()
	var count := outline.size() if stamp else 40
	var cap: float = terrain.ground_height(cursor)
	for index in range(count):
		var offset := outline[index].rotated(-angle) if stamp else Vector2.from_angle(TAU * index / count) * radius
		var point := cursor + offset / cell_size
		if not stamp:
			point = point.clamp(Vector2.ZERO, extent - Vector2.ONE * 0.001)
		var vertex: Vector3 = terrain.position_at(point)
		cap = maxf(cap, vertex.y - 0.04)
		rim.append(vertex)
		screen.append(camera.unproject_position(vertex))
	screen.append(screen[0])
	overlay.draw_polyline(screen, LINE, 2.0, true)
	if stamp:
		var top := PackedVector2Array()
		for index in range(rim.size()):
			var corner := rim[index]
			corner.y = cap + height
			var point := camera.unproject_position(corner)
			top.append(point)
			overlay.draw_line(screen[index], point, Color("#ffd484a0"), 1.0, true)
		top.append(top[0])
		overlay.draw_polyline(top, LINE, 2.0, true)
