extends Node3D

const PHASE_SECONDS := 7.0 * 60.0
const WEATHER_SECONDS := 12.0 * 60.0
const PHASES := ["Утро", "День", "Вечер", "Ночь"]
const WEATHERS := ["Ясно", "Облачно", "Дождь"]
const TOPS := [Color("#7498b3"), Color("#527eac"), Color("#67618c"), Color("#131c36")]
const HORIZONS := [Color("#f2c5a1"), Color("#cedfe3"), Color("#f3a278"), Color("#3b5279")]
const SUN_COLORS := [Color("#ffe0bd"), Color("#fff4dc"), Color("#ffc69c"), Color("#a2b8e5")]
const LIGHT := [0.58, 0.85, 0.44, 0.12]
const SUN_TILT := [-26.0, -54.0, -19.0, -32.0]
const AMBIENT := [0.42, 0.49, 0.38, 0.28]

var player: Node3D
var clock := 1.5 * PHASE_SECONDS
var weather_elapsed := 0.0
var weather := 0
var environment := Environment.new()
var sky := ProceduralSkyMaterial.new()
var sun := DirectionalLight3D.new()
var rain := CPUParticles3D.new()
var label := Label.new()
var clouds := Node3D.new()
var cloud_material := StandardMaterial3D.new()
var _previous_phase := -1
var _previous_weather := -1
var _visual_tick := 0.0
var _previous_remaining := -1

func _ready() -> void:
	var holder := WorldEnvironment.new()
	var dome := Sky.new()
	dome.sky_material = sky
	environment.sky = dome
	environment.background_mode = Environment.BG_SKY
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.fog_enabled = true
	holder.environment = environment
	add_child(holder)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 38
	add_child(sun)
	_build_rain()
	_build_clouds()
	_update_visuals(0.0)

func _process(delta: float) -> void:
	_advance(delta)
	_update_visuals(delta)
	if weather != 0:
		for cloud in clouds.get_children():
			cloud.position.x = wrapf(cloud.position.x + delta * (0.63 if weather == 2 else 0.37), -48, 114)
	if is_instance_valid(player):
		rain.global_position = player.global_position + Vector3.UP * 5.5

func _advance(delta: float) -> void:
	clock = fposmod(clock + delta, PHASE_SECONDS * PHASES.size())
	weather_elapsed += delta
	if weather_elapsed >= WEATHER_SECONDS:
		weather = (weather + randi_range(1, 2)) % WEATHERS.size()
		weather_elapsed = 0.0

func _unhandled_key_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	match event.physical_keycode:
		KEY_F6:
			var next := (floori(clock / PHASE_SECONDS) + 1) % PHASES.size()
			clock = (next + 0.5) * PHASE_SECONDS
		KEY_F7:
			weather = (weather + 1) % WEATHERS.size()
			weather_elapsed = 0.0

func _update_visuals(delta: float) -> void:
	var phase := floori(clock / PHASE_SECONDS)
	var remaining := ceili(WEATHER_SECONDS - weather_elapsed)
	var changed := phase != _previous_phase or weather != _previous_weather
	var first := _previous_phase == -1
	_previous_phase = phase
	_previous_weather = weather
	_visual_tick += delta
	if first or _visual_tick >= 0.05:
		_render(phase, 1.0 if first else 1.0 - exp(-2.3 * _visual_tick))
		_visual_tick = 0.0
	if remaining != _previous_remaining or changed:
		_previous_remaining = remaining
		label.text = "%s · %s · смена погоды через %d:%02d" % [
			PHASES[phase], WEATHERS[weather], floori(float(remaining) / 60.0), remaining % 60]

func _render(phase: int, weight: float) -> void:
	var next := (phase + 1) % PHASES.size()
	# Match the browser cycle: blend into the next phase over the final 30%.
	var mix := smoothstep(0.7, 1.0, fposmod(clock / PHASE_SECONDS, 1.0))
	var shade: float = [0.0, 0.32, 0.54][weather]
	var top: Color = TOPS[phase].lerp(TOPS[next], mix).lerp(Color("#495568"), shade)
	var horizon: Color = HORIZONS[phase].lerp(HORIZONS[next], mix).lerp(Color("#8797a6"), shade)
	sky.sky_top_color = sky.sky_top_color.lerp(top, weight)
	sky.sky_horizon_color = sky.sky_horizon_color.lerp(horizon, weight)
	sky.ground_horizon_color = sky.ground_horizon_color.lerp(horizon, weight)
	sky.ground_bottom_color = sky.ground_bottom_color.lerp(top.darkened(0.4), weight)
	sun.light_color = sun.light_color.lerp(SUN_COLORS[phase].lerp(SUN_COLORS[next], mix), weight)
	sun.light_energy = lerpf(sun.light_energy, lerpf(LIGHT[phase], LIGHT[next], mix) * (1.0 - shade), weight)
	var tilt := lerpf(SUN_TILT[phase], SUN_TILT[next], mix)
	sun.rotation_degrees.x = lerpf(sun.rotation_degrees.x, tilt, weight)
	sun.rotation_degrees.y = -35
	environment.ambient_light_color = environment.ambient_light_color.lerp(horizon.lightened(0.25), weight)
	environment.ambient_light_energy = lerpf(environment.ambient_light_energy, lerpf(AMBIENT[phase], AMBIENT[next], mix), weight)
	environment.fog_light_color = environment.fog_light_color.lerp(horizon, weight)
	environment.fog_density = lerpf(environment.fog_density, 0.003 + shade * 0.019, weight)
	rain.emitting = weather == 2
	for i in range(clouds.get_child_count()):
		clouds.get_child(i).visible = weather == 2 or (weather == 1 and i < 10)
	cloud_material.albedo_color = horizon.lerp(Color("#626d83"), 0.58 if weather == 2 else 0.25)

func _build_rain() -> void:
	rain.amount = 560
	rain.lifetime = 0.85
	rain.local_coords = false
	rain.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	rain.emission_box_extents = Vector3(8, 0.1, 8)
	rain.direction = Vector3(0, -1, 0)
	rain.spread = 4.0
	rain.initial_velocity_min = 8.5
	rain.initial_velocity_max = 12.0
	var drop := BoxMesh.new()
	drop.size = Vector3(0.009, 0.29, 0.009)
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = Color(0.68, 0.81, 0.94, 0.43)
	drop.material = material
	rain.mesh = drop
	rain.emitting = false
	add_child(rain)


func _build_clouds() -> void:
	add_child(clouds)
	cloud_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var lobe := SphereMesh.new()
	lobe.radial_segments = 12
	lobe.rings = 5
	lobe.material = cloud_material
	var random := RandomNumberGenerator.new()
	random.seed = 561
	for i in range(14):
		var cloud := Node3D.new()
		clouds.add_child(cloud)
		cloud.position = Vector3(random.randf_range(-24, 97), random.randf_range(11, 18), random.randf_range(-22, 79))
		for j in range(3):
			var part := MeshInstance3D.new()
			part.mesh = lobe
			part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			cloud.add_child(part)
			part.position = Vector3(j * 3.8, random.randf_range(-0.4, 0.6), random.randf_range(-1.6, 1.6))
			part.scale = Vector3(random.randf_range(5.2, 8.4), random.randf_range(1.25, 2.6), random.randf_range(3.6, 5.7))
