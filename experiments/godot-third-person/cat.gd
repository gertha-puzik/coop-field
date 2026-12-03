extends Node3D

const WALK := &"ArmatureAction"

@onready var animator: AnimationPlayer = $Rig/AnimationPlayer
var walking := false

func _ready() -> void:
	animator.get_animation(WALK).loop_mode = Animation.LOOP_LINEAR
	animator.play(WALK)
	animator.seek(0.0, true)
	animator.pause()

func set_walk_speed(speed: float) -> void:
	var moving := speed > (0.12 if walking else 0.22)
	if moving:
		animator.speed_scale = clampf(speed / 1.9, 0.55, 2.6)
		if not walking:
			animator.play(WALK)
	elif walking:
		animator.seek(0.0, true)
		animator.pause()
	walking = moving
