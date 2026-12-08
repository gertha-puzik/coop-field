extends Node

const ScatterWindow := preload("res://scatter_window.gd")
const OMIT_LAYERS := ScatterWindow.OVERLAY_LAYER | (1 << 18) | (1 << 19)
const REFRESH_INTERVAL := 1.0 / 15.0
const RIPPLE_LIFETIME := 0.95
const MAX_RIPPLES := 8

var viewport := SubViewport.new()
var camera := Camera3D.new()
var target: Node3D
var elapsed := REFRESH_INTERVAL
var ripples := PackedVector4Array()
var last_step := Vector2.INF
var last_view := Transform3D.IDENTITY
var last_projection := Projection()
var last_plane := INF
var wind_uv_offset := Vector2.ZERO

func _ready() -> void:
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	viewport.gui_disable_input = true
	viewport.positional_shadow_atlas_size = 0
	add_child(viewport)
	camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	viewport.add_child(camera)
	camera.make_current()
	ripples.resize(MAX_RIPPLES)

func update_water(terrain: Node3D, player: Node3D, source: Camera3D, raining: bool, editor: bool, delta: float, reflections_allowed := true, ambient_energy := 0.45, precipitation := 0.65, breeze := Vector2.ZERO) -> void:
	if target != terrain:
		target = terrain
		ripples.fill(Vector4(0.0, 0.0, 0.0, RIPPLE_LIFETIME))
		last_step = Vector2.INF
		elapsed = REFRESH_INTERVAL
	if not is_instance_valid(terrain) or not terrain.pond_material or source == null:
		return
	var water: ShaderMaterial = terrain.pond_material
	# Integrate the changing wind so a gust cannot jump to a new wave phase.
	wind_uv_offset = (wind_uv_offset + breeze.limit_length() * (0.003 * delta)).posmod(1.0)
	water.set_shader_parameter("wind_uv_offset", wind_uv_offset)
	water.set_shader_parameter("rain_ripples", raining)
	water.set_shader_parameter("weather_rain", clampf(precipitation, 0.0, 1.0))
	water.set_shader_parameter("water_scene_light", clampf(ambient_energy * 1.6, 0.23, 1.0))
	for index in MAX_RIPPLES:
		ripples[index].w = minf(RIPPLE_LIFETIME, ripples[index].w + delta)
	if player.water_depth > 0 and not editor:
		var at := Vector2(player.global_position.x, player.global_position.z)
		if at.distance_to(last_step) >= 0.34:
			var height: float = terrain.water_height(at / terrain.CELL)
			ripples.remove_at(MAX_RIPPLES - 1)
			ripples.insert(0, Vector4(at.x, at.y, height, 0.0))
			last_step = at
	else:
		last_step = Vector2.INF
	water.set_shader_parameter("player_ripples", ripples)
	var quality := int(terrain.map.get("environment", {}).get("water_reflection", 1))
	var plane := _nearby_plane(terrain, source) if quality > 0 and reflections_allowed else INF
	var enabled := not is_inf(plane)
	water.set_shader_parameter("reflection_enabled", enabled)
	terrain._ground_material.set_shader_parameter("reflection_clip", enabled)
	if not enabled:
		if not is_inf(last_plane):
			for material: ShaderMaterial in terrain.reflection_materials.values():
				material.set_shader_parameter("reflection_clip", false)
		last_plane = INF
		return
	elapsed += delta
	var actual := source.get_camera_transform()
	if source.physics_interpolation_mode != Node.PHYSICS_INTERPOLATION_MODE_OFF:
		actual = source.get_global_transform_interpolated()
		actual.origin += actual.basis.x * source.h_offset + actual.basis.y * source.v_offset
	var projection := source.get_camera_projection()
	if elapsed < REFRESH_INTERVAL and actual.is_equal_approx(last_view) and projection == last_projection and is_equal_approx(plane, last_plane):
		return
	elapsed = 0.0
	last_view = actual
	last_projection = projection
	last_plane = plane
	viewport.world_3d = source.get_world_3d()
	var resolution := 1024 if quality == 2 else 512
	var frame_size := source.get_viewport().get_visible_rect().size
	var aspect := frame_size.x / maxf(frame_size.y, 1.0)
	viewport.size = Vector2i(resolution, maxi(1, roundi(resolution / aspect))) if aspect >= 1.0 else Vector2i(maxi(1, roundi(resolution * aspect)), resolution)
	camera.cull_mask = source.cull_mask & ~OMIT_LAYERS
	camera.projection = source.projection
	camera.keep_aspect = source.keep_aspect
	camera.size = source.size
	camera.fov = source.fov
	camera.near = source.near
	camera.far = source.far
	camera.frustum_offset = source.frustum_offset
	var mirrored := Vector3(actual.origin.x, 2.0 * plane - actual.origin.y, actual.origin.z)
	var forward := (-actual.basis.z).bounce(Vector3.UP)
	var up := actual.basis.y.bounce(Vector3.UP)
	camera.global_transform = Transform3D(Basis.looking_at(forward, up), mirrored)
	var matrix := camera.get_camera_projection() * Projection(camera.get_camera_transform().affine_inverse())
	water.set_shader_parameter("reflection_texture", viewport.get_texture())
	water.set_shader_parameter("reflection_projection", matrix)
	water.set_shader_parameter("reflection_height", plane)
	terrain._ground_material.set_shader_parameter("reflection_eye", mirrored)
	terrain._ground_material.set_shader_parameter("reflection_plane", plane)
	for material: ShaderMaterial in terrain.reflection_materials.values():
		material.set_shader_parameter("reflection_eye", mirrored)
		material.set_shader_parameter("reflection_plane", plane)
		material.set_shader_parameter("reflection_clip", true)
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE

func _nearby_plane(terrain: Node3D, source: Camera3D) -> float:
	var ray := -source.global_basis.z
	var eye := source.get_camera_transform().origin
	var best := 32.0 * 32.0
	var result := INF
	for entry: Dictionary in terrain.shoreline.planes:
		if eye.y <= entry.height + 0.07:
			continue
		var distance_to_plane: float = (entry.height - eye.y) / ray.y if ray.y < -0.07 else 12.0
		var focus := eye + ray * clampf(distance_to_plane, 0.0, 70.0)
		var point := Vector2(focus.x, focus.z)
		var area: Rect2 = entry.bounds
		var distance := point.distance_squared_to(point.clamp(area.position, area.end))
		if distance < best:
			result = entry.height
			best = distance
	return result
