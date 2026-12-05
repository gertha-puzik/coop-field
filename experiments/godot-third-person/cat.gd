extends Node3D

const CLIP := &"ArmatureAction"
const POSE_LIMIT_MIB := 128
const POSE_LIMIT := POSE_LIMIT_MIB * 1024 * 1024

enum Pose { IDLE, WALK, RUN, SIT, STATIC }

const POSE_FILES := ["idle", "walk", "run", "sit", "static"]
const POSE_DIR := "user://character-poses"
const BUNDLED_POSES := "res://assets/calico"

@export var coat: Material
@onready var walk_rig: Node3D = $Rig
@onready var idle_rig: Node3D = $Idle
@onready var walk_player: AnimationPlayer = $Rig/AnimationPlayer
@onready var idle_player: AnimationPlayer = $Idle/AnimationPlayer
var walking := false
var walk_clip := CLIP
var idle_clip := CLIP
var run_rig: Node3D
var run_player: AnimationPlayer
var run_clip: StringName
var sit_rig: Node3D
var sit_player: AnimationPlayer
var sit_clip: StringName
var static_rig: Node3D
var active_pose := Pose.IDLE
var coat_key := ""

func _ready() -> void:
	for rig in [walk_rig, idle_rig]:
		for mesh: MeshInstance3D in rig.find_children("*", "MeshInstance3D", true, false):
			mesh.material_override = coat
	walk_player.get_animation(CLIP).loop_mode = Animation.LOOP_LINEAR
	idle_player.get_animation(CLIP).loop_mode = Animation.LOOP_LINEAR
	idle_player.play(CLIP)
	idle_player.advance(0.0)

func coat_save_path() -> String:
	return "user://cat-coat.png" if coat_key.is_empty() else "user://cat-coat-%s.png" % coat_key

func set_coat_texture(texture: Texture2D) -> void:
	var material := coat.duplicate() as StandardMaterial3D
	material.albedo_color = Color.WHITE
	material.albedo_texture = texture
	for rig in [walk_rig, idle_rig, run_rig, sit_rig, static_rig]:
		if is_instance_valid(rig) and not rig.is_queued_for_deletion():
			for mesh: MeshInstance3D in rig.find_children("*", "MeshInstance3D", true, false):
				if not mesh.has_meta("original_coat_material"):
					mesh.set_meta("original_coat_material", [mesh.material_override])
				mesh.material_override = material if texture else mesh.get_meta("original_coat_material")[0]

func set_walk_speed(speed: float, sprinting := false, sitting := false) -> void:
	walking = speed > (0.12 if walking else 0.22)
	var next := Pose.SIT if sitting and has_sit_pose() else Pose.IDLE
	if walking and next != Pose.SIT:
		next = Pose.RUN if sprinting and run_player != null else Pose.WALK
		var moving_player := run_player if next == Pose.RUN else walk_player
		moving_player.speed_scale = clampf(speed / 3.2, 0.55, 1.7) if next == Pose.WALK else 1.0
	if next == active_pose:
		return
	active_pose = next
	_show_pose()

func has_sit_pose() -> bool:
	return is_instance_valid(sit_player)

func _show_pose() -> void:
	var rigs := [idle_rig, walk_rig, run_rig, sit_rig]
	var players := [idle_player, walk_player, run_player, sit_player]
	var clips := [idle_clip, walk_clip, run_clip, sit_clip]
	for i in rigs.size():
		if rigs[i]:
			rigs[i].visible = i == active_pose
		if players[i] == null:
			continue
		if i == active_pose:
			if not players[i].is_playing():
				players[i].play(clips[i])
				players[i].advance(0.0)
		else:
			players[i].stop()

func load_player_poses() -> void:
	for pose: Pose in [Pose.IDLE, Pose.WALK, Pose.RUN, Pose.SIT, Pose.STATIC]:
		var local_path := _pose_path(pose)
		if FileAccess.file_exists(local_path) and _replace_pose(local_path, pose, false).is_empty():
			continue
		var bundled := BUNDLED_POSES.path_join(POSE_FILES[pose] + ".bin")
		if FileAccess.file_exists(bundled):
			var error := _replace_pose(bundled, pose, false)
			if not error.is_empty():
				push_warning(error)

func _pose_path(pose: Pose) -> String:
	return POSE_DIR.path_join(POSE_FILES[pose] + ".glb")

func import_pose(path: String, pose: Pose) -> String:
	var error := _replace_pose(path, pose, true)
	return error if not error.is_empty() else "Файл применён и сохранён на этом устройстве."

func _replace_pose(path: String, pose: Pose, save: bool) -> String:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return "Не удалось открыть файл GLB."
	if file.get_length() > POSE_LIMIT:
		return "Размер GLB %.1f МиБ. Предел импорта — %d МиБ." % [file.get_length() / 1048576.0, POSE_LIMIT_MIB]
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	var bytes := file.get_buffer(file.get_length())
	if document.append_from_buffer(bytes, "", state) != OK:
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
			if clip != "RESET" and candidate.get_animation(clip).length > 0.01:
				if animation == null:
					animation = candidate
					key = clip
				if clip.to_lower() in ["cat_" + POSE_FILES[pose], POSE_FILES[pose]]:
					animation = candidate
					key = clip
					break
	if animation == null and pose not in [Pose.IDLE, Pose.STATIC]:
		model.queue_free()
		return "Файл движения должен содержать полноценный анимационный цикл."
	if save and _save_pose(bytes, pose) != OK:
		model.queue_free()
		return "Не удалось сохранить GLB на устройстве."
	var factor := 0.46 / bounds.size.y
	model.scale = Vector3.ONE * factor
	model.rotation.y = PI
	model.position = Vector3(bounds.get_center().x, -bounds.position.y, bounds.get_center().z) * factor
	match pose:
		Pose.IDLE:
			idle_rig.hide()
			idle_rig.queue_free()
			idle_rig = model
			if path == BUNDLED_POSES.path_join("idle.bin"):
				coat_key = "calico"
			else:
				var digest := HashingContext.new()
				digest.start(HashingContext.HASH_SHA256)
				digest.update(bytes)
				coat_key = digest.finish().hex_encode()
			idle_player = animation
			idle_clip = key
		Pose.WALK:
			walk_rig.hide()
			walk_rig.queue_free()
			walk_rig = model
			walk_player = animation
			walk_clip = key
		Pose.RUN:
			if run_rig:
				run_rig.hide()
				run_rig.queue_free()
			run_rig = model
			run_player = animation
			run_clip = key
		Pose.SIT:
			if sit_rig:
				sit_rig.hide()
				sit_rig.queue_free()
			sit_rig = model
			sit_player = animation
			sit_clip = key
		Pose.STATIC:
			if static_rig:
				static_rig.hide()
				static_rig.queue_free()
			static_rig = model
			static_rig.hide()
	if animation and pose != Pose.STATIC:
		animation.get_animation(key).loop_mode = Animation.LOOP_NONE if pose == Pose.SIT else Animation.LOOP_LINEAR
	_show_pose()
	return ""

func _save_pose(bytes: PackedByteArray, pose: Pose) -> Error:
	var directory := ProjectSettings.globalize_path(POSE_DIR)
	var result := DirAccess.make_dir_recursive_absolute(directory)
	if result != OK:
		return result
	var target := ProjectSettings.globalize_path(_pose_path(pose))
	var pending := target + ".tmp"
	var file := FileAccess.open(pending, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	if not file.store_buffer(bytes):
		result = file.get_error()
	file.close()
	if result == OK:
		result = DirAccess.rename_absolute(pending, target)
	if result != OK:
		DirAccess.remove_absolute(pending)
	return result
