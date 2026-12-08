extends Node3D

var debris := GPUParticles3D.new()
var flash := DirectionalLight3D.new()
var bolt := MeshInstance3D.new()
var thunder := AudioStreamPlayer.new()
var rainfall := AudioStreamPlayer.new()
var intensity := 0.75
var quality := 1
var flash_age := 10.0
var strike_strength := 0.0
var thunder_in := -1.0

func _ready() -> void:
	var particles := ShaderMaterial.new()
	particles.shader = preload("res://weather_debris.gdshader")
	debris.process_material = particles
	debris.amount = 96
	debris.lifetime = 2.8
	debris.local_coords = false
	debris.visibility_aabb = AABB(Vector3(-20, -5, -20), Vector3(40, 12, 40))
	debris.layers = 1 << 19
	debris.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var quad := QuadMesh.new()
	quad.size = Vector2(0.24, 0.24)
	var brush := ShaderMaterial.new()
	brush.shader = preload("res://weather_debris_draw.gdshader")
	quad.material = brush
	debris.draw_pass_1 = quad
	debris.emitting = false
	add_child(debris)
	flash.light_color = Color("#bdccfa")
	flash.light_energy = 0.0
	flash.rotation_degrees = Vector3(-33, -50, 0)
	add_child(flash)
	bolt.layers = 1 << 19
	bolt.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	bolt.mesh = ImmediateMesh.new()
	var bolt_material := StandardMaterial3D.new()
	bolt_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bolt_material.albedo_color = Color("#cee1ff")
	bolt.material_override = bolt_material
	add_child(bolt)
	bolt.hide()
	add_child(thunder)
	add_child(rainfall)
	thunder.stream = preload("res://assets/weather-thunder.wav")
	var rain_loop := preload("res://assets/weather-rain.wav").duplicate() as AudioStreamWAV
	rain_loop.loop_mode = AudioStreamWAV.LOOP_FORWARD
	rain_loop.loop_end = roundi(rain_loop.get_length() * rain_loop.mix_rate)
	rainfall.stream = rain_loop
	rainfall.volume_db = -60.0

func strike(origin: Vector3, heading: float, strength: float) -> void:
	flash_age = 0.0
	strike_strength = strength
	thunder_in = 1.4 + 1.5 * absf(sin(heading))
	if intensity <= 0.0 or strength <= 0.0:
		return
	var away := Vector3(cos(heading), 0.0, sin(heading))
	bolt.global_position = origin + away * 55.0 + Vector3.UP * 14.0
	var line: ImmediateMesh = bolt.mesh
	line.clear_surfaces()
	line.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
	for i in 9:
		line.surface_add_vertex(Vector3(sin(float(i) * 2.15 + heading) * 1.8, 19.0 - float(i) * 2.1, cos(float(i) + heading) * 0.5))
	line.surface_end()

func advance(delta: float, origin: Vector3, wind: float, wet: float, shelter_audio: float) -> void:
	flash_age += delta
	var envelope := maxf(0.0, 1.0 - flash_age / 0.26)
	flash.light_energy = envelope * envelope * intensity * strike_strength * 1.2
	bolt.visible = flash_age < 0.12 and intensity > 0.0 and strike_strength > 0.0
	if thunder_in >= 0.0:
		thunder_in -= delta
		if thunder_in < 0.0:
			thunder.volume_db = -14.0 - shelter_audio * 14.0
			thunder.play()
	debris.global_position = origin + Vector3.UP * 1.2
	debris.emitting = wind > 0.19 and quality > 0
	debris.amount_ratio = 0.48 if quality == 1 else 1.0
	if wet > 0.02 and not rainfall.playing:
		rainfall.play()
	var target := lerpf(-60.0, -16.0, clampf(wet, 0.0, 1.0)) - shelter_audio * 13.0
	rainfall.volume_db = lerpf(rainfall.volume_db, target, 1.0 - exp(-3.0 * delta))
	if wet < 0.01 and rainfall.playing and rainfall.volume_db < -54.0:
		rainfall.stop()
