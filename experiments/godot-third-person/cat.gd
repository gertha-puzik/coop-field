extends Node3D

const WALK := &"ArmatureAction"

@onready var animator: AnimationPlayer = $Rig/AnimationPlayer
@onready var rig: Node3D = $Rig
@onready var standing: MeshInstance3D = $Standing
var walking := false

func _ready() -> void:
	animator.get_animation(WALK).loop_mode = Animation.LOOP_LINEAR
	for mesh: MeshInstance3D in rig.find_children("*", "MeshInstance3D", true, false):
		mesh.material_override = standing.material_override

func set_walk_speed(speed: float) -> void:
	var moving := speed > (0.12 if walking else 0.22)
	if moving:
		animator.speed_scale = clampf(speed / 3.2, 0.55, 1.7)
	if moving == walking:
		return
	walking = moving
	standing.visible = not walking
	rig.visible = walking
	if walking:
		animator.play(WALK)
		animator.advance(0.0)
	else:
		animator.stop()
