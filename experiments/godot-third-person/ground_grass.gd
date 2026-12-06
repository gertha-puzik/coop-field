extends RefCounted

const SHADER := preload("res://assets/stylized_grass/grass.gdshader")
const STEP := 0.26
const DEFAULT_HEIGHT := 0.5
const DEFAULT_DENSITY := 1.0
const DEFAULT_BEND := 0.65
const CONTACT_COUNT := 4
const CONTACT_INTERVAL := 0.10
const CONTACT_LIFETIME := 0.40
const CHUNK := 10.0
const FADE_START := 16.0
const FADE_END := 34.0
const SCENES := ["res://assets/stylized_grass/grass.glb", "res://assets/stylized_grass/grass2.glb"]

var material := ShaderMaterial.new()
var paint_size := Vector2i.ZERO
var terrain_material: ShaderMaterial
var color_texture: ImageTexture
var settings_texture: ImageTexture
var density := DEFAULT_DENSITY
var painted := false
var patches: Array[MultiMeshInstance3D] = []
var editor_focus := Vector2.INF
var editor_range := 0.0
var contacts: Array[Vector3] = []
var contact_ages := PackedFloat32Array()
var shader_contacts := PackedVector4Array()
var contact_elapsed := CONTACT_INTERVAL
var bend_strength := DEFAULT_BEND
var build_cancelled := false
var building := false

func build(terrain: Node3D, ground: ShaderMaterial, staged := false) -> void:
	terrain_material = ground
	shader_contacts.resize(CONTACT_COUNT)
	var meshes: Array[Mesh] = []
	var bounds: Array[AABB] = []
	for path in SCENES:
		var scene := load(path) as PackedScene
		if not scene:
			continue
		var model := scene.instantiate()
		var parts := model.find_children("*", "MeshInstance3D", true, false)
		if not parts.is_empty() and parts[0].mesh:
			meshes.append(parts[0].mesh)
			bounds.append(parts[0].mesh.get_aabb())
		model.free()
	if meshes.is_empty():
		return
	material.shader = SHADER
	var dimensions := Vector2(terrain.cols, terrain.rows) * float(terrain.CELL)
	material.set_shader_parameter("map_size", dimensions)
	paint_size = Vector2i(terrain.cols, terrain.rows) * terrain.SUBDIVISIONS + Vector2i.ONE
	material.set_shader_parameter("paint_size", Vector2(paint_size))
	terrain_material.set_shader_parameter("grass_paint_size", Vector2(paint_size))
	set_paint(terrain.map.get("grass_samples", {}), terrain.map.get("grass_erase_samples", {}))
	material.set_shader_parameter("fade_start", FADE_START)
	material.set_shader_parameter("fade_end", FADE_END)
	var noise := NoiseTexture2D.new()
	noise.width = 64
	noise.height = 64
	noise.seamless = true
	noise.noise = FastNoiseLite.new()
	material.set_shader_parameter("noise", noise)
	apply_style(terrain.map.get("environment", {}))
	sync_surface(ground)
	var random := RandomNumberGenerator.new()
	random.seed = 786235
	var groups := {}
	building = staged
	var deadline := Time.get_ticks_usec() + 5500
	for z in ceili(dimensions.y * 2.0 / STEP):
		if staged and Time.get_ticks_usec() >= deadline:
			await terrain.grass_build_tick
			if build_cancelled or not is_instance_valid(terrain) or not terrain.is_inside_tree():
				building = false
				return
			deadline = Time.get_ticks_usec() + 5500
		var tier := z % 2
		for x in ceili(dimensions.x / STEP):
			var point: Vector2 = (Vector2(x + tier * 0.5, z * 0.5) + Vector2(random.randf_range(0.22, 0.78), random.randf_range(0.22, 0.78))) * (STEP / terrain.CELL)
			if not terrain.supports(point) or terrain.depth_at(point) > 0:
				continue
			var cell := Vector2i(point.floor())
			var base := 0.0 if terrain.zones.get(cell) == "cells" or terrain.paths.has("%d,%d" % [cell.x, cell.y]) else 1.0
			if terrain.paint and base > 0.0:
				var paint: Image = terrain.paint
				var pixel := Vector2i(point / Vector2(terrain.cols, terrain.rows) * Vector2(paint.get_size())).clamp(Vector2i.ZERO, paint.get_size() - Vector2i.ONE)
				var color := paint.get_pixelv(pixel)
				base *= smoothstep(-0.02, 0.07, color.g - color.r)
			# The grid keeps coverage even while each tuft varies in position, size and rotation.
			var variant := 0 if meshes.size() == 1 or random.randf() < 0.30 else 1
			var scale := random.randf_range(0.29, 0.46) / bounds[variant].size.y
			var basis := Basis(Vector3.UP, random.randf() * TAU).scaled(Vector3(1.34, 1.0, 1.34) * scale)
			var at := Vector3(point.x * terrain.CELL, terrain.ground_height(point) - 0.012, point.y * terrain.CELL)
			var origin := Vector3(bounds[variant].get_center().x, bounds[variant].position.y, bounds[variant].get_center().z)
			var key := Vector3i(floori(at.x / CHUNK), variant + tier * meshes.size(), floori(at.z / CHUNK))
			if not groups.has(key):
				groups[key] = []
			var gradient: Vector2 = terrain.surface_gradient(point)
			var normal_y := 1.0 / sqrt(1.0 + gradient.length_squared())
			groups[key].append([Transform3D(basis, at - basis * origin), Color(base, normal_y, tier + random.randf(), bounds[variant].size.y)])
	for key: Vector3i in groups:
		if staged and Time.get_ticks_usec() >= deadline:
			await terrain.grass_build_tick
			if build_cancelled or not is_instance_valid(terrain) or not terrain.is_inside_tree():
				building = false
				return
			deadline = Time.get_ticks_usec() + 5500
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.use_custom_data = true
		batch.mesh = meshes[key.y % meshes.size()]
		batch.instance_count = groups[key].size()
		for i in batch.instance_count:
			batch.set_instance_transform(i, groups[key][i][0])
			batch.set_instance_custom_data(i, groups[key][i][1])
		var patch := MultiMeshInstance3D.new()
		patch.name = "GroundGrass"
		patch.multimesh = batch
		patch.material_override = material
		patch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var bounds_box := batch.get_aabb()
		var radius := bounds_box.size.length() * 0.5 + 1.0
		patch.set_meta("range_radius", radius)
		patch.set_meta("grass_center", Vector2(bounds_box.get_center().x, bounds_box.get_center().z))
		patch.set_meta("extra_density", key.y >= meshes.size())
		patch.visibility_range_end = FADE_END + radius if editor_focus == Vector2.INF else 0.0
		patch.set_layer_mask_value(20, true)
		patch.set_layer_mask_value(1, false)
		_sync_patch(patch)
		terrain.add_child(patch)
		patches.append(patch)
	_sync_patch_visibility()
	building = false

func set_editor_view(focus: Vector2, distance: float) -> void:
	if not material.shader or (editor_focus == focus and is_equal_approx(editor_range, distance)):
		return
	var editing := focus != Vector2.INF
	var changed_mode := editing != (editor_focus != Vector2.INF)
	editor_focus = focus
	editor_range = distance
	material.set_shader_parameter("grass_editor_view", editing)
	if editing:
		material.set_shader_parameter("grass_editor_focus", focus)
		material.set_shader_parameter("grass_editor_end", distance)
	if changed_mode:
		for patch in patches:
			patch.visibility_range_end = 0.0 if editing else FADE_END + float(patch.get_meta("range_radius"))
	_sync_patch_visibility()

func _sync_patch_visibility() -> void:
	for patch in patches:
		_sync_patch(patch)

func _sync_patch(patch: MultiMeshInstance3D) -> void:
	var available := not bool(patch.get_meta("extra_density")) or painted or density > 1.0
	if editor_focus != Vector2.INF:
		var center: Vector2 = patch.get_meta("grass_center")
		available = available and center.distance_to(editor_focus) <= editor_range + float(patch.get_meta("range_radius"))
	patch.visible = available

func set_paint(samples: Dictionary, erasures := {}) -> void:
	if paint_size == Vector2i.ZERO:
		return
	painted = not samples.is_empty() or not erasures.is_empty()
	material.set_shader_parameter("manual_grass", painted)
	terrain_material.set_shader_parameter("grass_tint_enabled", not samples.is_empty())
	_sync_patch_visibility()
	if not painted:
		return
	var colors := Image.create_empty(paint_size.x, paint_size.y, false, Image.FORMAT_RGBA8)
	var settings := Image.create_empty(paint_size.x, paint_size.y, false, Image.FORMAT_RGBA8)
	for key: String in samples:
		var parts := key.split(",")
		var at := Vector2i(int(parts[0]), int(parts[1]))
		var value: Array = samples[key]
		var alpha: float = value[5]
		colors.set_pixelv(at, Color(value[0] * alpha, value[1] * alpha, value[2] * alpha, alpha))
		settings.set_pixelv(at, Color(value[3] * alpha / 1.25, value[4] * alpha / 2.0, 0, 1))
	for key: String in erasures:
		var parts := key.split(",")
		var at := Vector2i(int(parts[0]), int(parts[1]))
		var parameters := settings.get_pixelv(at)
		parameters.b = erasures[key]
		settings.set_pixelv(at, parameters)
	if color_texture:
		color_texture.update(colors)
		settings_texture.update(settings)
	else:
		color_texture = ImageTexture.create_from_image(colors)
		settings_texture = ImageTexture.create_from_image(settings)
		material.set_shader_parameter("grass_colors", color_texture)
		terrain_material.set_shader_parameter("grass_tint_masks", color_texture)
		material.set_shader_parameter("grass_settings", settings_texture)

func sync_surface(ground: ShaderMaterial) -> void:
	if not material.shader:
		return
	for key in ["surface_painted", "auto_stone", "surface_masks", "surface_size"]:
		var value: Variant = ground.get_shader_parameter(key)
		if value != null:
			material.set_shader_parameter(key, value)

func apply_style(style: Dictionary) -> void:
	if not material.shader:
		return
	bend_strength = float(style.get("grass_bend", DEFAULT_BEND))
	material.set_shader_parameter("wind", float(style.get("wind", 0.45)))
	material.set_shader_parameter("grass_height", float(style.get("grass_height", DEFAULT_HEIGHT)))
	density = float(style.get("grass_density", DEFAULT_DENSITY))
	material.set_shader_parameter("grass_density", density)
	_sync_patch_visibility()
	material.set_shader_parameter("bend_strength", bend_strength)
	if bend_strength <= 0.0:
		contacts.clear()
		contact_ages.clear()

func update_contact(point: Vector3, grounded: bool, delta: float) -> void:
	if not material.shader or bend_strength <= 0.0:
		return
	contact_elapsed += delta
	for index in range(contacts.size() - 1, -1, -1):
		contact_ages[index] += delta
		if contact_ages[index] >= CONTACT_LIFETIME:
			contacts.remove_at(index)
			contact_ages.remove_at(index)
	if grounded and contact_elapsed >= CONTACT_INTERVAL:
		contacts.push_front(point)
		contact_ages.insert(0, 0.0)
		if contacts.size() >= CONTACT_COUNT:
			contacts.pop_back()
			contact_ages.remove_at(contact_ages.size() - 1)
		contact_elapsed = 0.0
	for index in CONTACT_COUNT:
		shader_contacts[index] = Vector4.ZERO
	var count := contacts.size()
	for index in count:
		var at := contacts[index]
		var weight := 1.0 - smoothstep(0.0, CONTACT_LIFETIME, contact_ages[index])
		shader_contacts[index] = Vector4(at.x, at.y, at.z, weight)
	if grounded:
		shader_contacts[count] = Vector4(point.x, point.y, point.z, 1.0)
		count += 1
	material.set_shader_parameter("contact_count", count)
	material.set_shader_parameter("grass_contacts", shader_contacts)
