extends CharacterBody3D

const WaterRules = preload("res://water_rules.gd")
const PlayerStats = preload("res://player_stats.gd")
const Valley = preload("res://valley.gd")
const Cat = preload("res://cat.tscn")
const CatMotion = preload("res://cat.gd")
const BASE_SPEED := 4.4
const WALK_FACTOR := 0.40
const RUN_FACTOR := 0.75
const ACCELERATION := 17.0
const BRAKING := 22.0
const SPRINT_COAST_BRAKING := 11.0
const TURN_LEAN := 0.14
const RUN_TURN_LEAN := 0.35
const SENSITIVITY := 0.0026
const CAMERA_MASK := 1
const GRAVITY := 19.0
const JUMP_SPEED := 5.8
const FALL_ANIMATION_DELAY := 0.075
const MIN_ZOOM := 2.2
const MAX_ZOOM := 10.0
const COLLIDER_CENTER := 0.56
const COLLIDER_RADIUS := 0.36

@export var player_model: PackedScene
var spawn_yaw := 0.0
var visual := Node3D.new()
var yaw := Node3D.new()
var pitch := Node3D.new()
var arm := SpringArm3D.new()
var camera := Camera3D.new()
var collider := CollisionShape3D.new()
var jump_requested := false
var request_online_jump: Callable
var online_jump_approved := false
var airborne_jump := false
var facing := 0.0
var support_normal := Vector3.UP
var cat_visual: Node3D
var home := Vector3.ZERO
var input_blocked := false
var _cursor_released_by_alt := false
var local_respawn := true
var target_zoom := 3.35
var terrain_step := 0.0
var footprints: MultiMeshInstance3D
var water_map: Valley
var water_rules: WaterRules
var water_depth := 0
var immersion := 0.0
var status_speed := 1.0
var swimming := false
var running := false
var land_skill := 1.0
var swim_skill := 1.0
var online_can_sprint := true
var coasting := false
var roll := 0.0
var sheltered := false
var zone_effects := {}
var jump_phase := 0
var jump_phase_left := 0.0
var falling_seconds := 0.0
var sitting := false
var stats: PlayerStats

func _ready() -> void:
	home = position
	collision_layer = 2
	collision_mask = CAMERA_MASK | 32
	floor_snap_length = 0.26
	floor_max_angle = deg_to_rad(46)
	floor_constant_speed = true
	var capsule := CapsuleShape3D.new()
	capsule.radius = COLLIDER_RADIUS
	capsule.height = 1.12
	collider.shape = capsule
	collider.position.y = COLLIDER_CENTER
	add_child(collider)
	add_child(visual)
	var model := player_model if player_model else Cat
	cat_visual = model.instantiate()
	visual.add_child(cat_visual)
	if cat_visual.has_method("load_player_poses"):
		cat_visual.load_player_poses()
	yaw.position = Vector3(0, 0.32, 0)
	add_child(yaw)
	yaw.rotation.y = spawn_yaw
	facing = spawn_yaw
	visual.rotation.y = facing
	yaw.add_child(pitch)
	pitch.rotation.x = deg_to_rad(-10)
	pitch.add_child(arm)
	arm.spring_length = target_zoom
	arm.margin = 0.12
	arm.collision_mask = CAMERA_MASK
	var camera_probe := SphereShape3D.new()
	camera_probe.radius = 0.20
	arm.shape = camera_probe
	arm.add_excluded_object(get_rid())
	arm.add_child(camera)
	camera.fov = 67.0
	camera.near = 0.06
	camera.current = true

func relocate(point: Vector3, can_respawn: bool) -> void:
	home = point
	yaw.rotation.y = spawn_yaw
	local_respawn = can_respawn
	_respawn()

func _unhandled_input(event: InputEvent) -> void:
	if input_blocked:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_R:
				if sitting:
					sitting = false
				elif is_on_floor() and not swimming and cat_visual.has_method("has_sit_pose") and cat_visual.has_sit_pose():
					sitting = true
			KEY_HOME:
				if local_respawn:
					_respawn()
			KEY_SPACE:
				if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED or _cursor_released_by_alt:
					jump_requested = true
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT and not Input.is_physical_key_pressed(KEY_ALT):
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		elif event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN] and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			var direction := -1.0 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0
			target_zoom = clampf(target_zoom * pow(1.15, direction * maxf(1.0, event.factor)), MIN_ZOOM, MAX_ZOOM)
	elif event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and not Input.is_physical_key_pressed(KEY_ALT):
		yaw.rotate_y(-event.screen_relative.x * SENSITIVITY)
		pitch.rotation.x = clampf(pitch.rotation.x - event.screen_relative.y * SENSITIVITY,
			deg_to_rad(-57), deg_to_rad(33))

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_cursor_released_by_alt = false
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		jump_requested = false

func _controls() -> Vector2:
	var horizontal := int(Input.is_physical_key_pressed(KEY_D)) - int(Input.is_physical_key_pressed(KEY_A))
	var vertical := int(Input.is_physical_key_pressed(KEY_S)) - int(Input.is_physical_key_pressed(KEY_W))
	horizontal += int(Input.is_physical_key_pressed(KEY_E)) + int(Input.is_physical_key_pressed(KEY_X))
	horizontal -= int(Input.is_physical_key_pressed(KEY_Q)) + int(Input.is_physical_key_pressed(KEY_Z))
	vertical += int(Input.is_physical_key_pressed(KEY_Z)) + int(Input.is_physical_key_pressed(KEY_X))
	vertical -= int(Input.is_physical_key_pressed(KEY_Q)) + int(Input.is_physical_key_pressed(KEY_E))
	return Vector2(clampi(horizontal, -1, 1), clampi(vertical, -1, 1)).normalized()

func _physics_process(delta: float) -> void:
	zone_effects = water_map.gameplay_at(global_position + Vector3.UP * 0.2) if is_instance_valid(water_map) else {}
	sheltered = zone_effects.has("shelter")
	var zoom := target_zoom * clampf(1.0 + float(zone_effects.get("camera", 0.0)) * 0.2, 0.55, 1.5)
	arm.spring_length = lerpf(arm.spring_length, zoom, 1.0 - exp(-13.0 * delta))
	_update_alt_cursor(Input.is_physical_key_pressed(KEY_ALT))
	var controlling := not input_blocked and (Input.mouse_mode == Input.MOUSE_MODE_CAPTURED or _cursor_released_by_alt)
	var input := _controls() if controlling else Vector2.ZERO
	_walk(input, delta, Input.is_physical_key_pressed(KEY_SHIFT))
	if position.y < -10 and local_respawn:
		_respawn()

func _update_alt_cursor(held: bool) -> void:
	if input_blocked or not get_window().has_focus():
		_cursor_released_by_alt = false
		return
	if held and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_cursor_released_by_alt = true
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif not held and _cursor_released_by_alt:
		_cursor_released_by_alt = false
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func movement_speed_factor(depth: int) -> float:
	var water_factor := water_rules.speed_factor(depth) if water_rules else 1.0
	var skill := 1.0 if local_respawn else (land_skill if depth == 0 else (swim_skill if depth == 4 else 1.0))
	return (RUN_FACTOR if running else WALK_FACTOR) * water_factor * skill * status_speed

func _walk(input: Vector2, delta: float, run_requested := false) -> void:
	var wants_motion := input != Vector2.ZERO
	var local_stats := stats if local_respawn else null
	if local_stats and wants_motion:
		local_stats.note_activity()
	if local_stats and not (wants_motion and run_requested):
		local_stats.sprint_refused = false
	var was_running := running
	running = wants_motion and run_requested and (local_stats.can_run(delta) if local_stats else online_can_sprint)
	var direction := Vector3(input.x, 0, input.y).rotated(Vector3.UP, yaw.rotation.y)
	var point := Vector2(position.x, position.z) / Valley.CELL
	var current_depth := water_map.depth_at(point) if is_instance_valid(water_map) else 0
	var bed := water_map.ground_height(point) if current_depth > 0 else INF
	var surface := water_map.water_height(point) if current_depth > 0 else -INF
	var submerged := current_depth > 0 and bed < surface and position.y <= surface + 0.08
	var was_swimming := swimming
	water_depth = current_depth if submerged else 0
	immersion = clampf((surface - position.y) / 0.46, 0.0, 1.0) if submerged else 0.0
	swimming = submerged and WaterRules.should_swim(surface, bed, position.y, was_swimming)
	if local_stats:
		var comfort_rate := float(zone_effects.get("comfort", 0.0)) + float(zone_effects.get("shelter_comfort", 0.0))
		var rest_rate := maxf(float(zone_effects.get("rest", 0.0)), float(zone_effects.get("shelter_energy", 0.0)))
		local_stats.tick_zone(delta, comfort_rate, rest_rate if not wants_motion and not swimming and is_on_floor() else 0.0)
	if local_stats and water_rules:
		local_stats.tick_water(delta, water_depth, water_rules.values)
	var factor := movement_speed_factor(water_depth)
	var planar := Vector2(velocity.x, velocity.z)
	var desired := Vector2(direction.x, direction.z) * BASE_SPEED * factor
	var continuing_forward := wants_motion and desired.normalized().dot(planar.normalized()) > 0.9
	var above_target := planar.length() > desired.length() + 0.14
	coasting = not running and (was_running or coasting) and above_target and (not wants_motion or continuing_forward) and not swimming and not input_blocked and is_on_floor()
	var response := SPRINT_COAST_BRAKING if coasting else (ACCELERATION if wants_motion else BRAKING)
	planar = planar.move_toward(desired, response * delta)
	velocity.x = planar.x
	velocity.z = planar.y
	if swimming:
		var target_height := water_rules.float_height(surface, bed, water_depth) if water_rules else maxf(bed, surface - WaterRules.SWIM_FLOAT_HEIGHT)
		velocity.y = clampf((target_height - position.y) * 7.0, -2.0, 2.5)
	elif is_on_floor() and water_depth <= 1 and _try_jump(local_stats):
		jump_phase = 1
		jump_phase_left = CatMotion.JUMP_CLIPS[0].length
		velocity.y = sqrt(2.0 * GRAVITY * terrain_step * 2.0) + GRAVITY / Engine.physics_ticks_per_second if terrain_step > 0.0 else JUMP_SPEED
		airborne_jump = true
	elif not is_on_floor():
		velocity.y -= GRAVITY * delta
	jump_requested = false
	online_jump_approved = false
	var before := global_position
	var motion := Vector3(planar.x, 0, planar.y) * delta
	var stepped := terrain_step > 0.0 and (is_on_floor() or swimming or was_swimming) and velocity.y <= 0.0 and _step_up(motion)
	move_and_slide()
	if is_on_floor() or swimming:
		airborne_jump = false
	if stepped:
		apply_floor_snap()
	_align_to_surface(delta)
	var actual := (global_position - before) / delta
	var actual_speed := Vector2(actual.x, actual.z).length()
	if wants_motion or not is_on_floor() or swimming:
		sitting = false
	_update_jump_pose(delta)
	if cat_visual.has_method("set_walk_speed"):
		cat_visual.set_walk_speed(actual_speed if is_on_floor() and not swimming else 0.0, running or coasting and actual_speed > BASE_SPEED * WALK_FACTOR, sitting, jump_phase, (1 if wants_motion else 2) if swimming else 0)
	var lean_target := 0.0
	if actual_speed > 0.15:
		var target := atan2(-actual.x, -actual.z)
		if is_on_floor() and not swimming:
			var sprinting := running or coasting and actual_speed > BASE_SPEED * WALK_FACTOR
			var limit := RUN_TURN_LEAN if sprinting else TURN_LEAN
			var sensitivity := 0.46 if sprinting else 0.7
			lean_target = clampf(angle_difference(facing, target) / sensitivity, -1.0, 1.0) * limit * minf(actual_speed / 1.8, 1.0)
		facing = lerp_angle(facing, target, 1.0 - exp(-15.0 * delta))
	roll = lerpf(roll, lean_target, 1.0 - exp(-(16.0 if running and not is_zero_approx(lean_target) else 11.0) * delta))
	visual.quaternion = Quaternion(Vector3.UP, support_normal) * Quaternion(Vector3.UP, facing) * Quaternion(Vector3.BACK, roll)
	if is_instance_valid(footprints):
		var stride := actual_speed * delta if is_on_floor() and water_depth == 0 and actual_speed > 0.16 else 0.0
		footprints.observe(water_map, global_position, facing, stride)

func _try_jump(local_stats: PlayerStats) -> bool:
	if input_blocked:
		return false
	if local_respawn:
		return jump_requested and (not local_stats or local_stats.can_jump())
	if jump_requested and not online_jump_approved and request_online_jump.is_valid():
		request_online_jump.call()
	return online_jump_approved

func _update_jump_pose(delta: float) -> void:
	if swimming:
		jump_phase = 0
		jump_phase_left = 0.0
		falling_seconds = 0.0
		return
	var grounded := is_on_floor()
	var dropping := not grounded and velocity.y < 0.0
	falling_seconds = falling_seconds + delta if dropping else 0.0
	jump_phase_left = maxf(0.0, jump_phase_left - delta)
	if jump_phase in [1, 2] and grounded:
		jump_phase = 3
		jump_phase_left = CatMotion.JUMP_CLIPS[2].length
	elif jump_phase == 1 and is_zero_approx(jump_phase_left):
		jump_phase = 2
	elif jump_phase in [0, 3] and falling_seconds >= FALL_ANIMATION_DELAY:
		jump_phase = 2
		jump_phase_left = 0.0
	elif jump_phase == 3 and is_zero_approx(jump_phase_left):
		jump_phase = 0

func _step_up(motion: Vector3) -> bool:
	if motion.length_squared() < 0.000001 or not test_move(global_transform, motion):
		return false
	var raised := global_transform
	var lift := Vector3.UP * (terrain_step + 0.035)
	if test_move(raised, lift):
		return false
	raised.origin += lift
	var probe := motion + motion.normalized() * COLLIDER_RADIUS
	if test_move(raised, probe):
		return false
	raised.origin += probe
	var floor_hit := KinematicCollision3D.new()
	if not test_move(raised, -lift - Vector3.UP * 0.06, floor_hit):
		return false
	var rise := raised.origin.y + floor_hit.get_travel().y - global_position.y
	if rise < 0.01 or rise > terrain_step + 0.025 or floor_hit.get_normal().y < cos(floor_max_angle):
		return false
	global_position.y = raised.origin.y + floor_hit.get_travel().y + 0.003
	return true

func _align_to_surface(delta: float) -> void:
	var normal := get_floor_normal() if is_on_floor() and not swimming else Vector3.UP
	var angle := Vector3.UP.angle_to(normal)
	if angle > deg_to_rad(12.0):
		normal = Vector3.UP.slerp(normal, deg_to_rad(12.0) / angle)
	support_normal = support_normal.slerp(normal, 1.0 - exp(-8.0 * delta)).normalized()

func _respawn() -> void:
	if stats:
		stats.water_seconds = 0.0
	running = false
	coasting = false
	roll = 0.0
	jump_phase = 0
	jump_phase_left = 0.0
	falling_seconds = 0.0
	sitting = false
	water_depth = 0
	swimming = false
	position = home
	reset_physics_interpolation()
	velocity = Vector3.ZERO
	jump_requested = false
	online_jump_approved = false
	airborne_jump = false
	facing = spawn_yaw
	support_normal = Vector3.UP
	visual.rotation = Vector3(0, facing, 0)
