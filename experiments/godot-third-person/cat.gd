extends Node3D

const CLIP := &"ArmatureAction"

@export var coat: Material
@onready var walk_rig: Node3D = $Rig
@onready var idle_rig: Node3D = $Idle
@onready var walk_player: AnimationPlayer = $Rig/AnimationPlayer
@onready var idle_player: AnimationPlayer = $Idle/AnimationPlayer
var walking := false

func _ready() -> void:
	for rig in [walk_rig, idle_rig]:
		for mesh: MeshInstance3D in rig.find_children("*", "MeshInstance3D", true, false):
			mesh.material_override = coat
	walk_player.get_animation(CLIP).loop_mode = Animation.LOOP_LINEAR
	idle_player.get_animation(CLIP).loop_mode = Animation.LOOP_LINEAR
	idle_player.play(CLIP)
	idle_player.advance(0.0)

func set_walk_speed(speed: float) -> void:
	var moving := speed > (0.12 if walking else 0.22)
	if moving:
		walk_player.speed_scale = clampf(speed / 3.2, 0.55, 1.7)
	if moving == walking:
		return
	walking = moving
	idle_rig.visible = not walking
	walk_rig.visible = walking
	var active := walk_player if walking else idle_player
	var inactive := idle_player if walking else walk_player
	inactive.stop()
	active.play(CLIP)
	active.advance(0.0)
