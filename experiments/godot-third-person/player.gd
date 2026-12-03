extends CharacterBody3D

const Cat = preload("res://cat.tscn")
const WALK_SPEED := 4.4
const ACCELERATION := 17.0
const BRAKING := 22.0
const SENSITIVITY := 0.0026
const CAMERA_MASK := 1
const GRAVITY := 19.0
const JUMP_SPEED := 5.8
const COLLIDER_CENTER := 0.56

@export var player_model: PackedScene
var spawn_yaw := 0.0
var visual := Node3D.new()
var yaw := Node3D.new()
var pitch := Node3D.new()
var arm := SpringArm3D.new()
var camera := Camera3D.new()
var collider := CollisionShape3D.new()
var last_direction := Vector3.ZERO
var jump_requested := false
var facing := 0.0
var support_normal := Vector3.UP
var cat_visual: Node3D
var home := Vector3.ZERO
var input_blocked := false
var local_respawn := true

func _ready() -> void:
	home = position
	collision_layer = 2
	collision_mask = CAMERA_MASK
	floor_snap_length = 0.26
	floor_max_angle = deg_to_rad(46)
	floor_constant_speed = true
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.36
	capsule.height = 1.12
	collider.shape = capsule
	collider.position.y = COLLIDER_CENTER
	add_child(collider)
	add_child(visual)
	var model := player_model if player_model else Cat
	cat_visual = model.instantiate()
	visual.add_child(cat_visual)
	yaw.position = Vector3(0, 1.19, 0)
	add_child(yaw)
	yaw.rotation.y = spawn_yaw
	facing = spawn_yaw
	visual.rotation.y = facing
	yaw.add_child(pitch)
	pitch.rotation.x = deg_to_rad(-14)
	pitch.add_child(arm)
	arm.spring_length = 4.9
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
				if local_respawn:
					_respawn()
			KEY_SPACE:
				if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
					jump_requested = true
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		yaw.rotate_y(-event.screen_relative.x * SENSITIVITY)
		pitch.rotation.x = clampf(pitch.rotation.x - event.screen_relative.y * SENSITIVITY,
			deg_to_rad(-57), deg_to_rad(33))

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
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
	var input := _controls() if not input_blocked and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED else Vector2.ZERO
	var free_look := Input.is_physical_key_pressed(KEY_ALT)
	_walk(input, delta, free_look)
	if position.y < -10 and local_respawn:
		_respawn()

func _walk(input: Vector2, delta: float, free_look: bool) -> void:
	var wants_motion := input != Vector2.ZERO
	var direction := Vector3.ZERO
	if wants_motion:
		if not free_look or last_direction == Vector3.ZERO:
			last_direction = Vector3(input.x, 0, input.y).rotated(Vector3.UP, yaw.rotation.y)
		direction = last_direction
	var planar := Vector2(velocity.x, velocity.z)
	planar = planar.move_toward(Vector2(direction.x, direction.z) * WALK_SPEED,
		(ACCELERATION if wants_motion else BRAKING) * delta)
	velocity.x = planar.x
	velocity.z = planar.y
	if jump_requested and is_on_floor():
		velocity.y = JUMP_SPEED
	elif not is_on_floor():
		velocity.y -= GRAVITY * delta
	jump_requested = false
	move_and_slide()
	_align_to_surface(delta)
	var actual := get_real_velocity()
	var actual_speed := Vector2(actual.x, actual.z).length()
	if cat_visual.has_method("set_walk_speed"):
		cat_visual.set_walk_speed(actual_speed if is_on_floor() else 0.0)
	if actual_speed > 0.15:
		var target := atan2(-actual.x, -actual.z)
		facing = lerp_angle(facing, target, 1.0 - exp(-15.0 * delta))
	visual.quaternion = Quaternion(Vector3.UP, support_normal) * Quaternion(Vector3.UP, facing)

func _align_to_surface(delta: float) -> void:
	var normal := get_floor_normal() if is_on_floor() else Vector3.UP
	support_normal = support_normal.lerp(normal, 1.0 - exp(-20.0 * delta)).normalized()
	collider.quaternion = Quaternion(Vector3.UP, support_normal)
	# Keep the bottom of the capsule at the character origin as it tilts.
	collider.position = support_normal * COLLIDER_CENTER

func _respawn() -> void:
	position = home
	reset_physics_interpolation()
	velocity = Vector3.ZERO
	jump_requested = false
	last_direction = Vector3.ZERO
	facing = spawn_yaw
	support_normal = Vector3.UP
	collider.quaternion = Quaternion.IDENTITY
	collider.position = Vector3.UP * COLLIDER_CENTER
	visual.rotation = Vector3(0, facing, 0)
