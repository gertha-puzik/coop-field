extends CharacterBody3D

const Cat = preload("res://cat.tscn")
const WALK_SPEED := 4.4
const ACCELERATION := 17.0
const BRAKING := 22.0
const SENSITIVITY := 0.0026
const CAMERA_MASK := 1
const GRAVITY := 19.0

@export var player_model: PackedScene
var visual := Node3D.new()
var yaw := Node3D.new()
var pitch := Node3D.new()
var arm := SpringArm3D.new()
var camera := Camera3D.new()
var heading_on_start := 0.0
var moving := false
var home := Vector3.ZERO

func _ready() -> void:
	home = position
	collision_layer = 2
	collision_mask = CAMERA_MASK
	floor_snap_length = 0.26
	floor_max_angle = deg_to_rad(46)
	var collider := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.36
	capsule.height = 1.12
	collider.shape = capsule
	collider.position.y = 0.56
	add_child(collider)
	add_child(visual)
	var model := player_model if player_model else Cat
	visual.add_child(model.instantiate())
	yaw.position = Vector3(0, 1.19, 0)
	add_child(yaw)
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

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_ESCAPE:
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
				get_viewport().set_input_as_handled()
			KEY_R:
				_respawn()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		yaw.rotate_y(-event.screen_relative.x * SENSITIVITY)
		pitch.rotation.x = clampf(pitch.rotation.x - event.screen_relative.y * SENSITIVITY,
			deg_to_rad(-57), deg_to_rad(33))

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		moving = false

func _controls() -> Vector2:
	var horizontal := int(Input.is_physical_key_pressed(KEY_D)) - int(Input.is_physical_key_pressed(KEY_A))
	var vertical := int(Input.is_physical_key_pressed(KEY_S)) - int(Input.is_physical_key_pressed(KEY_W))
	horizontal += int(Input.is_physical_key_pressed(KEY_E)) + int(Input.is_physical_key_pressed(KEY_X))
	horizontal -= int(Input.is_physical_key_pressed(KEY_Q)) + int(Input.is_physical_key_pressed(KEY_Z))
	vertical += int(Input.is_physical_key_pressed(KEY_Z)) + int(Input.is_physical_key_pressed(KEY_X))
	vertical -= int(Input.is_physical_key_pressed(KEY_Q)) + int(Input.is_physical_key_pressed(KEY_E))
	return Vector2(clampi(horizontal, -1, 1), clampi(vertical, -1, 1)).normalized()

func _physics_process(delta: float) -> void:
	var input := _controls() if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED else Vector2.ZERO
	_walk(input, delta)
	if position.y < -10:
		_respawn()

func _walk(input: Vector2, delta: float) -> void:
	var wants_motion := input != Vector2.ZERO
	if wants_motion and not moving:
		heading_on_start = yaw.rotation.y
	moving = wants_motion
	var direction := Vector3(input.x, 0, input.y).rotated(Vector3.UP, heading_on_start)
	var planar := Vector2(velocity.x, velocity.z)
	planar = planar.move_toward(Vector2(direction.x, direction.z) * WALK_SPEED,
		(ACCELERATION if wants_motion else BRAKING) * delta)
	velocity.x = planar.x
	velocity.z = planar.y
	if not is_on_floor():
		velocity.y -= GRAVITY * delta
	move_and_slide()
	var actual := get_real_velocity()
	var actual_speed := Vector2(actual.x, actual.z).length()
	if actual_speed > 0.15:
		var target := atan2(-actual.x, -actual.z)
		visual.rotation.y = lerp_angle(visual.rotation.y, target, 1.0 - exp(-15.0 * delta))

func _respawn() -> void:
	position = home
	reset_physics_interpolation()
	velocity = Vector3.ZERO
	moving = false
