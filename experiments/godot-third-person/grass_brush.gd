extends RefCounted

const TOOL := 28
const LIMITS := [1.0, 1.0, 1.0, 1.25, 2.0, 1.0]

static func paint(samples: Dictionary, point: Vector2, subdivisions: int, size: Vector2i,
		radius: float, strength: float, softness: float, settings: Array, surface_gradient: Callable, slope_degrees: float) -> bool:
	var first := Vector2i(((point - Vector2.ONE * radius) * subdivisions).floor()).max(Vector2i.ZERO)
	var last := Vector2i(((point + Vector2.ONE * radius) * subdivisions).ceil()).min(size * subdivisions)
	var maximum_grade := tan(deg_to_rad(slope_degrees))
	var changed := false
	for y in range(first.y, last.y + 1):
		for x in range(first.x, last.x + 1):
			var sample := Vector2(x, y) / subdivisions
			var fraction := sample.distance_to(point) / radius
			if fraction >= 1.0:
				continue
			var weight := clampf(strength * (1.0 - smoothstep(1.0 - softness, 1.0, fraction)), 0, 1)
			if settings[5] > 0.0:
				var gradient: Vector2 = surface_gradient.call(sample)
				if gradient.length() > maximum_grade + 0.00001:
					continue
			var key := "%d,%d" % [x, y]
			var previous: Array = samples.get(key, [0, 0, 0, 0, 0, 0])
			var opacity := snappedf(lerpf(previous[5], settings[5], weight), 0.001)
			if is_zero_approx(opacity):
				changed = samples.erase(key) or changed
				continue
			var next := previous.duplicate()
			var mix_amount := clampf(settings[5] * weight / opacity, 0, 1)
			for index in 5:
				next[index] = snappedf(lerpf(previous[index], settings[index], mix_amount), 0.001)
			next[5] = opacity
			if next != previous:
				samples[key] = next
				changed = true
	return changed

static func validate(raw: Variant, extent: Vector2i) -> Variant:
	if not raw is Dictionary or raw.size() > (extent.x + 1) * (extent.y + 1):
		return null
	for key: String in raw:
		var parts := key.split(",")
		if parts.size() != 2 or not parts[0].is_valid_int() or not parts[1].is_valid_int():
			return null
		var point := Vector2i(int(parts[0]), int(parts[1]))
		if key != "%d,%d" % [point.x, point.y] or point != point.clamp(Vector2i.ZERO, extent):
			return null
		var weights: Variant = raw[key]
		if not weights is Array or weights.size() != LIMITS.size():
			return null
		for index in LIMITS.size():
			var value: Variant = weights[index]
			if not (value is float or value is int) or not is_finite(float(value)) or value < 0 or value > LIMITS[index]:
				return null
	return raw
