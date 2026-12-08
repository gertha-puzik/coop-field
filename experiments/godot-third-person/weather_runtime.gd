extends RefCounted

const KINDS := ["sun", "cloud", "rain", "wind", "storm"]
const DEFAULTS := preload("res://weather_defaults.json")
const ORDINARY := [0.12, 0.25, 0.38]
const SHADES := [0.0, 0.32, 0.54, 0.30, 0.82]

var rules: Dictionary = DEFAULTS.data.duplicate()
var previous := 0
var seed := 1
var direction := 0.85
var clock := 0.0
var strength := 0.12
var breeze := Vector2(0.12, 0)
var precipitation := 0.0
var darkness := 0.0
var storm := 0.0
var elapsed := 0.0
var gust := 0.0
var forced_gust := 0.0
var lightning := PackedFloat32Array()
var strike_index := 0
var anchor_start := -1.0

static func index(name: String) -> int:
	var aliases := {"clear": "sun", "cloudy": "cloud"}
	return maxi(0, KINDS.find(aliases.get(name, name)))

func sync(packet: Dictionary, age: float, world_time: float) -> void:
	if packet.get("rules") is Dictionary:
		rules = DEFAULTS.data.duplicate()
		rules.merge(packet.rules, true)
	clock = world_time
	var started := float(packet.get("startedAt", -1))
	if started == anchor_start:
		return
	anchor_start = started
	previous = index(str(packet.get("previous", "sun")))
	seed = int(packet.get("seed", 1))
	direction = float(packet.get("direction", direction))
	lightning = PackedFloat32Array(packet.get("lightning", []))
	strike_index = 0
	while strike_index < lightning.size() and lightning[strike_index] < age - 0.35:
		strike_index += 1

func begin_local(kind: int, before: int, duration: float) -> void:
	anchor_start = -1
	previous = before
	seed = randi_range(1, 1000000)
	strike_index = 0
	lightning.clear()
	if kind == 4:
		var event := randf_range(rules.lightningMin, rules.lightningMax)
		while event < duration:
			lightning.append(event)
			event += randf_range(rules.lightningMin, rules.lightningMax)

func duration(kind: int, ordinary: float) -> float:
	if kind < 3:
		return ordinary
	var key := "wind" if kind == 3 else "storm"
	return randf_range(rules[key + "Min"], rules[key + "Max"])

func roll(previous_kind: int) -> int:
	var ordinary := (100.0 - float(rules.windChance) - float(rules.stormChance)) / 3.0
	var weights := [ordinary, ordinary, ordinary, float(rules.windChance), float(rules.stormChance)]
	weights[previous_kind] = 0.0
	var total := 0.0
	for weight in weights:
		total += weight
	var value := randf() * total
	for i in weights.size():
		if value < weights[i]:
			return i
		value -= weights[i]
	return previous_kind

func _base(kind: int) -> float:
	return ORDINARY[kind] if kind < 3 else float(rules.windBase if kind == 3 else rules.stormBase)

func _rain(kind: int) -> float:
	return float(rules.stormRain if kind == 4 else rules.rainIntensity if kind == 2 else 0.0)

func sample(kind: int, age: float, delta: float, style: Dictionary, manual_allowed := true) -> bool:
	clock += delta
	elapsed = age
	var blend := smoothstep(0.0, float(rules.transition), age)
	var ease := 1.0 - exp(-4.0 * delta)
	darkness = lerpf(darkness, lerpf(SHADES[previous], SHADES[kind], blend), ease)
	precipitation = lerpf(precipitation, lerpf(_rain(previous), _rain(kind), blend) * float(style.get("weather_intensity", 1.0)), ease)
	storm = lerpf(storm, lerpf(float(previous == 4), float(kind == 4), blend) * float(rules.stormIntensity), ease)
	var angle := direction + sin(clock * 0.023) * deg_to_rad(float(rules.directionRate) * 18.0)
	if manual_allowed and style.get("manual_wind", false):
		angle = deg_to_rad(float(style.get("wind_direction", 0.0)))
	var base := lerpf(_base(previous), _base(kind), blend)
	var peak := float(rules.stormPeak if kind == 4 else rules.windPeak if kind == 3 else base)
	var period_key := "storm" if kind == 4 else "wind"
	var low := float(rules[period_key + "GustMin"])
	var high := float(rules[period_key + "GustMax"])
	var period := lerpf(low, high, float(seed % 997) / 996.0)
	var length := lerpf(float(rules[period_key + "GustLengthMin"]), float(rules[period_key + "GustLengthMax"]), float(seed % 307) / 306.0)
	var phase := fposmod(age + float(seed % 127) * 0.1, period + length)
	gust = sin(PI * clampf((phase - period) / length, 0.0, 1.0))
	forced_gust = maxf(0.0, forced_gust - delta)
	gust = maxf(gust, sin(PI * forced_gust / 4.0))
	var goal := base + maxf(0.0, peak - base) * gust * blend
	if manual_allowed and style.get("manual_wind", false):
		goal = float(style.get("wind", 0.45)) + gust * 0.25
	if forced_gust > 0.0:
		goal = maxf(goal, 0.72 * sin(PI * forced_gust / 4.0))
	breeze = breeze.lerp(Vector2.from_angle(angle) * clampf(goal, 0.0, 1.0), ease)
	strength = breeze.length()
	var hit := false
	while strike_index < lightning.size() and lightning[strike_index] <= age:
		hit = hit or age - lightning[strike_index] < 1.5
		strike_index += 1
	return hit
