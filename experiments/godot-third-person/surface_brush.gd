extends RefCounted

const TOOL := 23
const COLORS := ["Трава", "Земля", "Песок", "Камень"]

static func paint(samples: Dictionary, point: Vector2, subdivisions: int, size: Vector2i,
		channel: int, radius: float, amount: float, softness: float) -> bool:
	var first := Vector2i(((point - Vector2.ONE * radius) * subdivisions).floor()).max(Vector2i.ZERO)
	var last := Vector2i(((point + Vector2.ONE * radius) * subdivisions).ceil()).min(size * subdivisions)
	var changed := false
	for y in range(first.y, last.y + 1):
		for x in range(first.x, last.x + 1):
			var fraction := (Vector2(x, y) / subdivisions).distance_to(point) / radius
			if fraction >= 1.0:
				continue
			var influence := clampf(amount * (1.0 - smoothstep(1.0 - softness, 1.0, fraction)), 0, 1)
			var id := "%d,%d" % [x, y]
			var current: Array = samples.get(id, [0.0, 0.0, 0.0, 0.0])
			if float(current[channel]) >= 0.999:
				continue
			var next := []
			for i in range(4):
				next.append(snappedf(lerpf(float(current[i]), float(i == channel), influence), 0.001))
			if current != next:
				samples[id] = next
				changed = true
	return changed

static func validate(raw: Variant, extent: Vector2i) -> Variant:
	if not raw is Dictionary or raw.size() > (extent.x + 1) * (extent.y + 1):
		return null
	for id: String in raw:
		var parts := id.split(",")
		if parts.size() != 2 or not parts[0].is_valid_int() or not parts[1].is_valid_int():
			return null
		var pixel := Vector2i(int(parts[0]), int(parts[1]))
		if pixel != pixel.clamp(Vector2i.ZERO, extent):
			return null
		var weights: Variant = raw[id]
		if not weights is Array or weights.size() != 4:
			return null
		for value in weights:
			if not (value is int or value is float) or not is_finite(float(value)) or value < 0 or value > 1:
				return null
	return raw
