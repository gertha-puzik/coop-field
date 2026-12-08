extends RefCounted

# One height sample at each terrain vertex. Heights are offsets in metres so
# old stepped maps retain their layout, while sculpted areas share their edges.
const RAISE := 15
const LOWER := 16
const SMOOTH := 17
const LEVEL := 18
const CLIFF := 19
const NOISE := 21
const ABSOLUTE := 22
const HEIGHT_LIMIT := 12.0

static func key(pixel: Vector2i) -> String:
	return "%d,%d" % [pixel.x, pixel.y]

static func value(samples: Dictionary, pixel: Vector2i) -> float:
	return float(samples.get(key(pixel), 0.0))

static func apply(samples: Dictionary, point: Vector2, subdivisions: int, extent: Vector2i,
		tool: int, radius: float, strength: float, delta: float, level: float, baseline: Callable, preview: Dictionary, softness := 1.0) -> bool:
	var first := Vector2i(((point - Vector2.ONE * radius) * subdivisions).floor()).max(Vector2i.ZERO)
	var last := Vector2i(((point + Vector2.ONE * radius) * subdivisions).ceil()).min(extent * subdivisions)
	var pending := {}
	for y in range(first.y, last.y + 1):
		for x in range(first.x, last.x + 1):
			var pixel := Vector2i(x, y)
			var position := Vector2(pixel) / subdivisions
			var falloff := 1.0 - smoothstep(radius * (1.0 - softness), radius, point.distance_to(position))
			if falloff <= 0.0:
				continue
			var old := value(samples, pixel)
			var change := old
			match tool:
				RAISE, LOWER:
					change += strength * delta * falloff * (1.0 if tool == RAISE else -1.0)
				NOISE:
					var wave := sin(position.x * 76.7 + position.y * 41.3) * cos(position.y * 68.1 - position.x * 25.4)
					change += strength * delta * falloff * wave
				LEVEL, ABSOLUTE:
					change = move_toward(old, level - float(baseline.call(position)), strength * delta * falloff)
				SMOOTH:
					var total := old
					var count := 1
					for offset: Vector2i in [Vector2i.UP, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT]:
						var neighbor := pixel + offset
						if neighbor == neighbor.clamp(Vector2i.ZERO, extent * subdivisions):
							total += value(samples, neighbor)
							count += 1
					change = lerpf(old, total / count, 1.0 - exp(-strength * delta * falloff))
			change = snappedf(clampf(change, -HEIGHT_LIMIT, HEIGHT_LIMIT), 0.0001)
			if not is_equal_approx(old, change):
				pending[pixel] = change
	for pixel: Vector2i in pending:
		var height: float = pending[pixel]
		preview[pixel] = height
		if is_zero_approx(height):
			samples.erase(key(pixel))
		else:
			samples[key(pixel)] = height
	return not pending.is_empty()

static func cliff_outline(width: float) -> PackedVector2Array:
	# Bevel the corners of the plateau in plan while keeping sharp vertical faces.
	var outline := PackedVector2Array([
		Vector2(-0.36, -0.34), Vector2(0.36, -0.34), Vector2(0.50, -0.20), Vector2(0.50, 0.20),
		Vector2(0.36, 0.34), Vector2(-0.36, 0.34), Vector2(-0.50, 0.20), Vector2(-0.50, -0.20)])
	for i in range(outline.size()):
		outline[i] *= width
	return outline

static func import_samples(raw: Variant, extent: Vector2i) -> Variant:
	if not raw is Dictionary or raw.size() > (extent.x + 1) * (extent.y + 1):
		return null
	var samples := {}
	for id: String in raw:
		var parts := id.split(",")
		if parts.size() != 2 or not parts[0].is_valid_int() or not parts[1].is_valid_int():
			return null
		var pixel := Vector2i(int(parts[0]), int(parts[1]))
		var height: Variant = raw[id]
		if id != key(pixel) or pixel != pixel.clamp(Vector2i.ZERO, extent):
			return null
		if not (height is float or height is int) or not is_finite(float(height)) or absf(float(height)) > HEIGHT_LIMIT:
			return null
		if not is_zero_approx(float(height)):
			samples[id] = float(height)
	return samples
