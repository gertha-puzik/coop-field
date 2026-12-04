extends RefCounted

const DIRECTORY := "user://workshop-packs"
const EMBERSET_SHA := "c9fc626161676004d29559d8b6c2a3a20ce0a598e38777c2010d1304ac9439af"
const EMBERSET_ROOT := "emberset-world-sample/addons/emberset/"
const EFFECTS := {
	"Emberset_Fireflies": ["Светлячки", "ambient/fireflies_medium.tscn"],
	"Emberset_Leaves": ["Осенние листья", "foliage/falling_leaves_autumn_medium.tscn"],
	"Emberset_Light": ["Луч света", "light/window_light_medium.tscn"],
	"Emberset_Splash": ["Всплеск воды", "water/splash_small.tscn"],
}
const PARTICLE_FILES := ["fx_particle.gdshaderinc", "fx_particle_mix.gdshader", "fx_particle_add.gdshader", "fx_particle_soft.gdshader"]
const FILES := {
	"GrassShader_Demo/addons/grass_shader/grass.gdshader": "grass.gdshader",
	"GrassShader_Demo/addons/grass_shader/textures/cards/grass_round.png": "grass_round.png",
	"emberset-world-sample/addons/emberset/shaders/fx_weather.gdshader": "rain.gdshader",
	"SourceCode/shader/main.gdshader": "sky.gdshader",
	"SourceCode/textures/clouds/clouds_01.tres": "clouds_01.tres",
	"SourceCode/textures/clouds/clouds_02.tres": "clouds_02.tres",
	"SourceCode/textures/clouds/clouds_03.tres": "clouds_03.tres",
	"SourceCode/textures/clouds/clouds_04.tres": "clouds_04.tres",
	"SourceCode/textures/clouds/clouds_05.tres": "clouds_05.tres",
	"SourceCode/textures/clouds/clouds_06.tres": "clouds_06.tres",
	"SourceCode/textures/clouds/clouds_07.tres": "clouds_07.tres",
}

static var generation := 0
static var _materials: Dictionary = {}
static var _clouds: Dictionary = {}

static func import_archive(path: String) -> int:
	var reader := ZIPReader.new()
	if reader.open(path) != OK:
		return 0
	DirAccess.make_dir_recursive_absolute(DIRECTORY)
	var imported := 0
	for entry: String in FILES:
		if not reader.file_exists(entry):
			continue
		var bytes := reader.read_file(entry)
		if bytes.is_empty() or bytes.size() > 512 * 1024:
			continue
		var file := FileAccess.open(DIRECTORY.path_join(FILES[entry]), FileAccess.WRITE)
		if file and file.store_buffer(bytes):
			imported += 1
	if reader.file_exists(EMBERSET_ROOT + "effects/ambient/fireflies_medium.tscn") and FileAccess.get_sha256(path) == EMBERSET_SHA:
		imported += _import_effects(reader)
	reader.close()
	if imported:
		generation += 1
		_materials.clear()
		_clouds.clear()
	return imported

static func _import_effects(reader: ZIPReader) -> int:
	var root := DIRECTORY.path_join("emberset")
	DirAccess.make_dir_recursive_absolute(root)
	for shader in PARTICLE_FILES:
		var file := FileAccess.open(root.path_join(shader), FileAccess.WRITE)
		if file:
			file.store_buffer(reader.read_file(EMBERSET_ROOT + "shaders/" + shader))
	var count := 0
	for effect_id in EFFECTS:
		var source := reader.read_file(EMBERSET_ROOT + "effects/" + EFFECTS[effect_id][1]).get_string_from_utf8()
		var clean := PackedStringArray()
		var node := false
		for line in source.split("\n"):
			if line.begins_with("[node"):
				node = true
			if "type=\"Script\"" in line or "type=\"Texture2D\"" in line or line.begins_with("script =") or line.begins_with("shader_parameter/noise = ExtResource"):
				continue
			if node and (line.begins_with("duration =") or line.begins_with("auto_free =") or line.begins_with("one_shot =")):
				continue
			clean.append(line.replace("res://addons/emberset/shaders/", root + "/").replace("shader_parameter/fade = null", "shader_parameter/fade = 1.0"))
		var file := FileAccess.open(root.path_join(effect_id + ".tscn"), FileAccess.WRITE)
		if file and file.store_string("\n".join(clean)):
			count += 1
	return count

static func effect(id: String) -> PackedScene:
	var path := DIRECTORY.path_join("emberset").path_join(id + ".tscn")
	return load(path) as PackedScene if EFFECTS.has(id) and FileAccess.file_exists(path) else null

static func material(name: String, marker: String) -> ShaderMaterial:
	if _materials.has(name):
		return _materials[name]
	var path := DIRECTORY.path_join(name)
	if not FileAccess.file_exists(path):
		return null
	var source := FileAccess.get_file_as_string(path)
	if not source.contains(marker) or source.contains("#include"):
		return null
	if name == "sky.gdshader" and source.contains("sun_distance") and source.contains("moon_distance"):
		source = source.replace("shader_type sky;", "shader_type sky;\nuniform vec3 disc_direction = vec3(0.4, 0.6, -0.7);")
		source = source.replace("distance(EYEDIR, LIGHT0_DIRECTION)", "distance(EYEDIR, disc_direction)")
		source = source.replace("distance(EYEDIR, -LIGHT0_DIRECTION)", "distance(EYEDIR, disc_direction)")
		source = source.replace("if(use_directional_light) {", "if (EYEDIR.y > -0.05) {")
		source = source.replace("sun * clamp", "sun * smoothstep(-0.05, 0.20, blend) * clamp")
		source = source.replace("moon * clamp", "moon * (1.0 - smoothstep(-0.25, 0.05, blend)) * clamp")
	var shader := Shader.new()
	shader.code = source
	var result := ShaderMaterial.new()
	result.shader = shader
	_materials[name] = result
	return result

static func cloud_texture(index: int) -> NoiseTexture2D:
	if _clouds.has(index):
		return _clouds[index]
	var path := DIRECTORY.path_join("clouds_%02d.tres" % index)
	if not FileAccess.file_exists(path):
		return null
	# Read only numeric noise settings. Imported archives never register Resources or scripts.
	var noise := FastNoiseLite.new()
	for line in FileAccess.get_file_as_string(path).split("\n"):
		var fields := line.split(" = ", true, 1)
		if fields.size() != 2 or not fields[1].is_valid_float():
			continue
		match fields[0]:
			"seed": noise.seed = int(fields[1])
			"noise_type": noise.noise_type = clampi(int(fields[1]), 0, 5)
			"frequency": noise.frequency = clampf(float(fields[1]), 0.001, 1.0)
			"fractal_octaves": noise.fractal_octaves = clampi(int(fields[1]), 1, 8)
	var texture := NoiseTexture2D.new()
	texture.width = 512
	texture.height = 512
	texture.seamless = true
	texture.noise = noise
	_clouds[index] = texture
	return texture
