extends Node3D

const CLIP := &"ArmatureAction"

@export var coat: Material
@onready var walk_rig: Node3D = $Rig
@onready var idle_rig: Node3D = $Idle
@onready var walk_player: AnimationPlayer = $Rig/AnimationPlayer
@onready var idle_player: AnimationPlayer = $Idle/AnimationPlayer
var walking := false
var walk_clip := CLIP
var idle_clip := CLIP

func _ready() -> void:
	for rig in [walk_rig, idle_rig]:
		for mesh: MeshInstance3D in rig.find_children("*", "MeshInstance3D", true, false):
			mesh.material_override = coat
	walk_player.get_animation(CLIP).loop_mode = Animation.LOOP_LINEAR
	idle_player.get_animation(CLIP).loop_mode = Animation.LOOP_LINEAR
	idle_player.play(CLIP)
	idle_player.advance(0.0)

func set_coat_texture(texture: Texture2D) -> void:
	var material := coat.duplicate() as StandardMaterial3D
	material.albedo_color = Color.WHITE
	material.albedo_texture = texture
	for path in ["Rig", "Idle"]:
		var rig := get_node_or_null(path)
		if rig and not rig.is_queued_for_deletion():
			for mesh: MeshInstance3D in rig.find_children("*", "MeshInstance3D", true, false):
				mesh.material_override = material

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
	if inactive:
		inactive.stop()
	if active:
		active.play(walk_clip if walking else idle_clip)
		active.advance(0.0)

func replace_pose(path: String, for_walk: bool) -> String:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() > 24 * 1024 * 1024:
		return "Не удалось прочитать GLB до 24 МБ."
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	if document.append_from_buffer(file.get_buffer(file.get_length()), "", state) != OK:
		return "Godot не смог открыть GLB."
	var model := document.generate_scene(state) as Node3D
	if model == null:
		return "В GLB нет сцены."
	add_child(model)
	var bounds := AABB()
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		var relative := model.global_transform.affine_inverse() * mesh.global_transform
		var box := relative * mesh.get_aabb()
		bounds = bounds.merge(box) if bounds.has_volume() else box
	if bounds.size.y <= 0.001:
		model.queue_free()
		return "В GLB нет пригодной модели кота."
	var animation: AnimationPlayer
	var key: StringName
	for candidate: AnimationPlayer in model.find_children("*", "AnimationPlayer", true, false):
		for clip in candidate.get_animation_list():
			if clip != "RESET" and (not for_walk or candidate.get_animation(clip).length > 0.01):
				animation = candidate
				key = clip
				break
		if animation:
			break
	if animation == null and for_walk:
		model.queue_free()
		return "Файл ходьбы должен содержать полноценный анимационный цикл."
	var factor := 0.46 / bounds.size.y
	model.scale = Vector3.ONE * factor
	model.rotation.y = PI
	model.position = Vector3(bounds.get_center().x, -bounds.position.y, bounds.get_center().z) * factor
	if for_walk:
		walk_rig.queue_free()
		walk_rig = model
		walk_player = animation
		walk_clip = key
	else:
		idle_rig.queue_free()
		idle_rig = model
		idle_player = animation
		idle_clip = key
	if animation:
		animation.get_animation(key).loop_mode = Animation.LOOP_LINEAR
	model.visible = for_walk == walking
	if model.visible and animation:
		animation.play(key)
		animation.advance(0.0)
	return "Поза ходьбы применена." if for_walk else "Поза покоя применена."
