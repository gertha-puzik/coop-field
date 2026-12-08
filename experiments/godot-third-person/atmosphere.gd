extends Node3D

const RAIN_SHELTERS := 24
const WORKSHOP_SKY := preload("res://workshop_sky.gdshader")
const Packs = preload("res://workshop_packs.gd")
const PHASE_SECONDS := 7.0 * 60.0
const WEATHER_SECONDS := 12.0 * 60.0
const PHASES := ["Утро", "День", "Вечер", "Ночь"]
const WEATHERS := ["Ясно", "Облачно", "Дождь", "Ветрено", "Гроза"]
const TOPS := [Color("#7498b3"), Color("#527eac"), Color("#67618c"), Color("#131c36")]
const HORIZONS := [Color("#f2c5a1"), Color("#cedfe3"), Color("#f3a278"), Color("#3b5279")]
const SUN_COLORS := [Color("#ffe0bd"), Color("#fff4dc"), Color("#ffc69c"), Color("#a2b8e5")]
const LIGHT := [0.58, 0.85, 0.44, 0.12]
const SUN_TILT := [-26.0, -54.0, -19.0, -32.0]
const AMBIENT := [0.42, 0.49, 0.38, 0.28]

var player: Node3D
var wind := preload("res://weather_runtime.gd").new()
var effects := preload("res://weather_fx.gd").new()
var _preview_weather := {}
var clock := 1.5 * PHASE_SECONDS
var weather_elapsed := 0.0
var weather := 0
var room_clock := false
var phase_duration := PHASE_SECONDS
var weather_duration := WEATHER_SECONDS
var _clock_received := 0
var _clock_elapsed := 0.0
var _weather_elapsed_at_anchor := 0.0
var environment := Environment.new()
var sky := ShaderMaterial.new()
var _sky_top := TOPS[1]
var _sky_horizon := HORIZONS[1]
var custom_sky: ShaderMaterial
var source_sky := false
var rain_panel: BoxMesh
var rain_base: Mesh
var rain_material := ShaderMaterial.new()
var rain_shelter_tick := 0.0
var _style_generation := -1
var _workshop_style: Dictionary = {}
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
	sky.shader = WORKSHOP_SKY
	sky.set_shader_parameter("cloud_visibility", 0.0)
	dome.sky_material = sky
	environment.sky = dome
	environment.background_mode = Environment.BG_SKY
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.fog_enabled = true
	environment.fog_sky_affect = 0.0
	holder.environment = environment
	add_child(holder)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 38
	add_child(sun)
	add_child(effects)
	_build_rain()
	_build_clouds()
	_update_visuals(0.0)

func _process(delta: float) -> void:
	_advance(delta)
	_update_visuals(delta)
	var style := _preview_weather if not _preview_weather.is_empty() else _workshop_style
	var hit := wind.sample(weather, weather_elapsed, delta, style, not room_clock)
	RenderingServer.global_shader_parameter_set("weather_wind", Vector3(wind.breeze.x, 0.0, wind.breeze.y))
	for cloud in clouds.get_children():
		cloud.position.x = wrapf(cloud.position.x + delta * wind.breeze.x * 2.6, -48, 114)
		cloud.position.z = wrapf(cloud.position.z + delta * wind.breeze.y * 2.6, -48, 114)
	var origin := player.global_position if is_instance_valid(player) else Vector3.ZERO
	if hit:
		effects.strike(Vector3(20.0, 0.0, 20.0), wind.direction + float(wind.strike_index) * 1.31, wind.storm)
	var audio_cover := float(player.zone_effects.get("weather_audio", 0.0)) if is_instance_valid(player) else 0.0
	effects.advance(delta, origin, wind.strength, wind.precipitation, audio_cover)
	if is_instance_valid(player):
		rain.global_position = origin + Vector3.UP * 5.5
		rain_shelter_tick -= delta
		if rain.emitting and rain_shelter_tick <= 0.0:
			rain_shelter_tick = 0.12
			_update_rain_shelters()

func sync_room(anchor: Dictionary) -> void:
	if not anchor.has("t") or not anchor.has("cs"):
		return
	room_clock = true
	phase_duration = maxf(1.0, float(anchor.get("pl", 420000)) / 1000.0)
	weather_duration = maxf(1.0, float(anchor.get("wl", 720000)) / 1000.0)
	_clock_elapsed = (float(anchor.t) - float(anchor.cs)) / 1000.0
	_weather_elapsed_at_anchor = (float(anchor.t) - float(anchor.get("ws", anchor.t))) / 1000.0
	_clock_received = Time.get_ticks_msec()
	_preview_weather.clear()
	var native: Dictionary = anchor.get("nativeWeather", {})
	var next_weather := wind.index(str(native.get("kind", anchor.get("w", "sun"))))
	if not native.is_empty():
		wind.sync(native, _weather_elapsed_at_anchor, float(anchor.t) / 1000.0)
	elif weather != next_weather:
		wind.begin_local(next_weather, weather, weather_duration)
	weather = next_weather
	_advance(0.0)

func set_preview(phase: int, kind: int) -> void:
	clock = (clampi(phase, 0, 3) + 0.5) * phase_duration
	var target := clampi(kind, 0, 4)
	weather_duration = wind.duration(target, WEATHER_SECONDS)
	wind.begin_local(target, weather, weather_duration)
	weather = target
	weather_elapsed = 0.0
	_render(floori(clock / phase_duration), 1.0)

func use_local_clock() -> void:
	room_clock = false
	phase_duration = PHASE_SECONDS
	weather_duration = WEATHER_SECONDS
	clock = 1.5 * PHASE_SECONDS
	wind.begin_local(0, weather, WEATHER_SECONDS)
	weather = 0
	weather_elapsed = 0.0

func _advance(delta: float) -> void:
	if room_clock:
		var elapsed := (Time.get_ticks_msec() - _clock_received) / 1000.0
		clock = fposmod(_clock_elapsed + elapsed, phase_duration * PHASES.size())
		weather_elapsed = _weather_elapsed_at_anchor + elapsed
		return
	if not _workshop_style.get("fixed_time", false):
		clock = fposmod(clock + delta, PHASE_SECONDS * PHASES.size())
	weather_elapsed += delta
	if weather_elapsed >= weather_duration and not _workshop_style.get("fixed_time", false):
		_change_local_weather(wind.roll(weather))

func _change_local_weather(target: int) -> void:
	weather_duration = wind.duration(target, WEATHER_SECONDS)
	wind.begin_local(target, weather, weather_duration)
	weather = target
	weather_elapsed = 0.0

func preview_gust() -> void:
	if not room_clock:
		wind.forced_gust = 4.0

func preview_lightning() -> void:
	if not room_clock:
		if weather != 4:
			_change_local_weather(4)
		effects.strike(player.global_position if is_instance_valid(player) else Vector3.ZERO, wind.direction, 1.0)

func _unhandled_key_input(event: InputEvent) -> void:
	if room_clock or not event is InputEventKey or not event.pressed or event.echo:
		return
	match event.physical_keycode:
		KEY_F6:
			var next := (floori(clock / phase_duration) + 1) % PHASES.size()
			clock = (next + 0.5) * PHASE_SECONDS
		KEY_F7:
			_change_local_weather((weather + 1) % WEATHERS.size())

func _update_visuals(delta: float) -> void:
	var phase := floori(clock / phase_duration)
	var remaining := maxi(0, ceili(weather_duration - weather_elapsed))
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

var firefly_night := 0.0

func _render(phase: int, weight: float) -> void:
	var next := (phase + 1) % PHASES.size()
	# Match the browser cycle: blend into the next phase over the final 30%.
	var mix := smoothstep(0.7, 1.0, fposmod(clock / phase_duration, 1.0))
	var shade: float = wind.darkness
	var top: Color = TOPS[phase].lerp(TOPS[next], mix).lerp(Color("#495568"), shade)
	var horizon: Color = HORIZONS[phase].lerp(HORIZONS[next], mix).lerp(Color("#8797a6"), shade)
	var sky_tint := Color(_workshop_style.get("sky_tint", "#ffffff"))
	_sky_top = _sky_top.lerp(top * sky_tint, weight)
	_sky_horizon = _sky_horizon.lerp(horizon * sky_tint, weight)
	sun.light_color = sun.light_color.lerp(SUN_COLORS[phase].lerp(SUN_COLORS[next], mix) * Color(_workshop_style.get("sun_color", "#ffffff")), weight)
	sun.light_energy = lerpf(sun.light_energy, lerpf(LIGHT[phase], LIGHT[next], mix) * (1.0 - shade) * float(_workshop_style.get("sun_power", 1.0)), weight)
	var tilt := lerpf(SUN_TILT[phase], SUN_TILT[next], mix) + float(_workshop_style.get("sun_pitch", 0.0))
	sun.rotation_degrees.x = lerpf(sun.rotation_degrees.x, tilt, weight)
	sun.rotation_degrees.y = float(_workshop_style.get("sun_azimuth", -35.0))
	environment.ambient_light_color = environment.ambient_light_color.lerp(horizon.lightened(0.25), weight)
	environment.ambient_light_energy = lerpf(environment.ambient_light_energy, lerpf(AMBIENT[phase], AMBIENT[next], mix) * (1.0 - wind.storm * 0.38), weight)
	environment.fog_light_color = environment.fog_light_color.lerp(horizon * Color(_workshop_style.get("fog_color", "#ffffff")), weight)
	environment.fog_density = lerpf(environment.fog_density, (0.003 + shade * 0.019 + wind.storm * 0.024) * float(_workshop_style.get("fog", 1.0)), weight)
	var cycle := (clock / phase_duration - 1.5) * PI / 2.0
	var daylight := cos(cycle)
	var night := smoothstep(0.1, 0.85, -daylight)
	# Finish the fade before the room clock rolls over to morning.
	var night_progress := clock / phase_duration - 3.0
	firefly_night = smoothstep(0.0, 0.16, night_progress) * (1.0 - smoothstep(0.74, 1.0, night_progress))
	if source_sky:
		var disc := Vector3(sin(cycle), maxf(0.11, absf(daylight) * 0.75), -0.95).normalized()
		custom_sky.set_shader_parameter("day_night_mix", daylight)
		custom_sky.set_shader_parameter("disc_direction", disc)
		custom_sky.set_shader_parameter("cloud_density", 0.28 + shade * 2.3)
	else:
		var material := custom_sky if custom_sky else sky
		material.set_shader_parameter("zenith", _sky_top)
		material.set_shader_parameter("horizon_color", _sky_horizon)
		material.set_shader_parameter("disc_direction", sun.transform.basis.z.normalized())
		material.set_shader_parameter("sun_color", sun.light_color)
		material.set_shader_parameter("night", night)
		material.set_shader_parameter("cloud_density", 0.22 + shade * 1.4)
	var rainfall := clampf(wind.precipitation * float(_workshop_style.get("rain_amount", 1.0)), 0.0, 1.0)
	var drops := maxi(1, roundi((420 if effects.quality == 1 else 860) * float(_workshop_style.get("rain_amount", 1.0))))
	if rain.amount != drops:
		rain.amount = drops
	rain.emitting = rainfall > 0.02 and effects.quality > 0
	rain.direction = Vector3(wind.breeze.x * 0.55, -1.0, wind.breeze.y * 0.55).normalized()
	rain_material.set_shader_parameter("drop_color", Color(0.68, 0.81, 0.94, rainfall * (0.48 + wind.storm * 0.28)))
	for i in range(clouds.get_child_count()):
		clouds.get_child(i).visible = custom_sky == null and shade > 0.05
	cloud_material.albedo_color = horizon.lerp(Color("#414a62"), shade)

func set_workshop_style(style: Dictionary) -> void:
	if style == _workshop_style and _style_generation == Packs.generation:
		return
	var previous := _workshop_style
	_workshop_style = style.duplicate()
	sun.shadow_enabled = style.get("shadows", true)
	sun.directional_shadow_max_distance = float(style.get("shadow_distance", 38.0))
	rain.direction = Vector3(float(style.get("wind", 0.0)) * 0.22, -1.0, 0.0).normalized()
	environment.adjustment_brightness = float(style.get("brightness", 1.0))
	environment.adjustment_contrast = float(style.get("contrast", 1.0))
	environment.adjustment_saturation = float(style.get("saturation", 1.0))
	environment.adjustment_enabled = environment.adjustment_brightness != 1.0 or environment.adjustment_contrast != 1.0 or environment.adjustment_saturation != 1.0
	_style_generation = Packs.generation
	if style.has("phase") and style.phase != previous.get("phase", -1):
		clock = (float(style.phase) + 0.5) * phase_duration
	if not room_clock and style.has("weather") and style.weather != previous.get("weather", -1):
		_change_local_weather(clampi(int(style.weather), 0, 4))
	var wants_sky := int(style.get("sky", 0)) == 1
	custom_sky = Packs.material("sky.gdshader", "shader_type sky") if wants_sky else null
	source_sky = custom_sky != null
	if source_sky:
		var index := int(style.get("cloud", 0)) + 1
		custom_sky.set_shader_parameter("use_directional_light", false)
		custom_sky.set_shader_parameter("cloud_tex_01", Packs.cloud_texture(index))
		custom_sky.set_shader_parameter("cloud_tex_02", Packs.cloud_texture(index % 7 + 1))
		custom_sky.set_shader_parameter("night_noise_01", Packs.cloud_texture(3))
		custom_sky.set_shader_parameter("night_noise_02", Packs.cloud_texture(7))
	elif wants_sky:
		custom_sky = ShaderMaterial.new()
		custom_sky.shader = WORKSHOP_SKY
		custom_sky.set_shader_parameter("cloud_style", float(style.get("cloud", 0)))
	environment.sky.sky_material = custom_sky if custom_sky else sky
	var wide_drops := int(style.get("rain", 0)) == 1
	rain.mesh = rain_panel if wide_drops else rain_base
	rain_material.set_shader_parameter("fade_near_camera", wide_drops)
	rain_material.set_shader_parameter("drop_color", Color(0.68, 0.81, 0.94, 0.36 if wide_drops else 0.43))
	_render(floori(clock / phase_duration), 1.0)

func _build_rain() -> void:
	rain.layers = 1 << 19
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
	rain_material.shader = preload("res://shelter_rain.gdshader")
	drop.material = rain_material
	rain_base = drop
	rain_panel = BoxMesh.new()
	rain_panel.size = Vector3(0.035, 0.40, 0.035)
	rain_panel.material = rain_material
	rain.mesh = rain_base
	rain.emitting = false
	add_child(rain)


func _update_rain_shelters() -> void:
	var map: Node3D = player.water_map
	var candidates := []
	if is_instance_valid(map):
		for volume: Node3D in map.gameplay_volumes:
			var bounds: AABB
			if volume.has_meta("rain_shelter"):
				bounds = volume.get_meta("rain_shelter")
			elif volume.get_meta("gameplay_zone", {}).get("type") == "shelter":
				bounds = volume.get_meta("zone_bounds")
			else:
				continue
			if not bounds.has_volume():
				continue
			var world_bounds: AABB = volume.global_transform * bounds
			if world_bounds.grow(12.0).has_point(player.global_position):
				candidates.append([world_bounds.get_center().distance_squared_to(player.global_position), volume, bounds,
					float(volume.get_meta("weather_cover", volume.get_meta("gameplay_zone", {})).get("rain_cover", 1.0))])
	candidates.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var x := PackedVector4Array()
	var y := PackedVector4Array()
	var z := PackedVector4Array()
	var cover := PackedFloat32Array()
	cover.resize(RAIN_SHELTERS)
	x.resize(RAIN_SHELTERS)
	y.resize(RAIN_SHELTERS)
	z.resize(RAIN_SHELTERS)
	var count := mini(RAIN_SHELTERS, candidates.size())
	for index in count:
		var volume: Node3D = candidates[index][1]
		var bounds: AABB = candidates[index][2]
		cover[index] = candidates[index][3]
		var inverse := volume.global_transform.affine_inverse()
		var origin := inverse.origin - bounds.get_center()
		var scale := Vector3(2.0, 2.0, 2.0) / bounds.size
		x[index] = Vector4(inverse.basis.x.x, inverse.basis.y.x, inverse.basis.z.x, origin.x) * scale.x
		y[index] = Vector4(inverse.basis.x.y, inverse.basis.y.y, inverse.basis.z.y, origin.y) * scale.y
		z[index] = Vector4(inverse.basis.x.z, inverse.basis.y.z, inverse.basis.z.z, origin.z) * scale.z
	rain_material.set_shader_parameter("shelter_count", count)
	rain_material.set_shader_parameter("shelter_x", x)
	rain_material.set_shader_parameter("shelter_y", y)
	rain_material.set_shader_parameter("shelter_z", z)
	rain_material.set_shader_parameter("shelter_cover", cover)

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
