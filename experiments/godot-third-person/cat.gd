extends Node3D

const SwimMotion := preload("res://cat_swim_motion.gd")
const CLIP := &"ArmatureAction"
const JUMP_CLIPS := [
	preload("res://assets/calico/jumpstart.res"),
	preload("res://assets/calico/jumpmiddle.res"),
	preload("res://assets/calico/jumpend.res"),
]
const POSE_LIMIT_MIB := 128
const POSE_LIMIT := POSE_LIMIT_MIB * 1024 * 1024

enum Pose { IDLE, WALK, RUN, SIT, STATIC, TAKEOFF, AIR, LAND, SWIM, SWIM_IDLE }

const POSE_FILES := ["idle", "walk", "run", "sit", "static", "takeoff", "air", "land", "swim", "swim_idle"]
const POSE_DIR := "user://character-poses"
const BUNDLED_POSES := "res://assets/calico"
static var bundled_scenes := {}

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
var swim_poses := {}
var active_pose := Pose.IDLE
var coat_key := ""
var wetness := 0.0
var wet_materials := {}
var applied_coat: Texture2D
var blend_player: AnimationPlayer
var shared_clips: Dictionary = {}
var blend_time := 0.0
var blend_duration := 0.0
var blend_skeleton: Skeleton3D
var blend_from: Array[Transform3D] = []
var walk_rate := 1.0
var mouth_rig: Node3D
var mouth_skeleton: Skeleton3D
var mouth_bone := -1

func _process(delta: float) -> void:
	if not is_instance_valid(blend_player) or not shared_clips.has(active_pose):
		return
	blend_player.advance(delta)
	if blend_time >= blend_duration:
		return
	blend_time = minf(blend_time + delta, blend_duration)
	var weight := smoothstep(0.0, blend_duration, blend_time)
	for i in blend_from.size():
		var start := blend_from[i]
		var target := blend_skeleton.get_bone_pose(i)
		blend_skeleton.set_bone_pose_position(i, start.origin.lerp(target.origin, weight))
		blend_skeleton.set_bone_pose_rotation(i, start.basis.get_rotation_quaternion().slerp(target.basis.get_rotation_quaternion(), weight))
		blend_skeleton.set_bone_pose_scale(i, start.basis.get_scale().lerp(target.basis.get_scale(), weight))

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
	_restore_dry_materials()
	applied_coat = texture
	var material := coat.duplicate() as StandardMaterial3D
	material.albedo_color = Color.WHITE
	material.albedo_texture = texture
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	for rig in [walk_rig, idle_rig, run_rig, sit_rig, static_rig, swim_poses.get(Pose.SWIM, {}).get("rig"), swim_poses.get(Pose.SWIM_IDLE, {}).get("rig")]:
		if is_instance_valid(rig) and not rig.is_queued_for_deletion():
			for mesh: MeshInstance3D in rig.find_children("*", "MeshInstance3D", true, false):
				if not mesh.has_meta("original_coat_material"):
					mesh.set_meta("original_coat_material", [mesh.material_override])
				mesh.material_override = material if texture else mesh.get_meta("original_coat_material")[0]
	set_wetness(wetness * 100.0)

func _restore_dry_materials() -> void:
	for mesh in wet_materials:
		if not is_instance_valid(mesh):
			continue
		var originals: Dictionary = wet_materials[mesh]
		for slot in originals:
			if slot == -1:
				mesh.material_override = originals[slot]
			else:
				mesh.set_surface_override_material(slot, originals[slot])
	wet_materials.clear()

func set_wetness(percent: float) -> void:
	var level := clampf(snappedf(percent, 2.0) / 100.0, 0.0, 1.0)
	if level == wetness and (level == 0.0 or not wet_materials.is_empty()):
		return
	wetness = level
	_restore_dry_materials()
	if level == 0.0:
		return
	for mesh: MeshInstance3D in find_children("*", "MeshInstance3D", true, false):
		if not mesh.mesh or mesh.is_queued_for_deletion():
			continue
		var originals := {}
		if mesh.material_override is StandardMaterial3D:
			originals[-1] = mesh.material_override
			mesh.material_override = _wet_material(mesh.material_override, level)
		elif mesh.material_override == null:
			for slot in mesh.mesh.get_surface_count():
				var material := mesh.get_active_material(slot) as StandardMaterial3D
				if material:
					originals[slot] = mesh.get_surface_override_material(slot)
					mesh.set_surface_override_material(slot, _wet_material(material, level))
		if not originals.is_empty():
			wet_materials[mesh] = originals

func _wet_material(original: StandardMaterial3D, level: float) -> StandardMaterial3D:
	var material := original.duplicate() as StandardMaterial3D
	material.roughness = lerpf(original.roughness, 0.27, level)
	material.metallic_specular = lerpf(original.metallic_specular, 0.65, level)
	material.albedo_color = original.albedo_color.darkened(level * 0.12)
	return material

func set_walk_speed(speed: float, sprinting := false, sitting := false, jump_phase := 0, swim_state := 0) -> void:
	walking = speed > (0.12 if walking else 0.22)
	var next := Pose.SIT if sitting and has_sit_pose() else Pose.IDLE
	if walking and next != Pose.SIT:
		next = Pose.RUN if sprinting and run_player != null else Pose.WALK
		if next == Pose.WALK:
			walk_rate = clampf(speed / 3.2, 0.55, 1.7)
			walk_player.speed_scale = walk_rate
	if swim_state > 0:
		var stroke := Pose.SWIM if swim_state == 1 else Pose.SWIM_IDLE
		if swim_poses.has(stroke) or shared_clips.has(stroke):
			next = stroke
	elif jump_phase > 0 and shared_clips.has(Pose.TAKEOFF + jump_phase - 1):
		next = Pose.TAKEOFF + jump_phase - 1
	if is_instance_valid(blend_player) and next == active_pose:
		blend_player.speed_scale = walk_rate if next == Pose.WALK else 1.0
	if next == active_pose:
		return
	var previous := active_pose
	active_pose = next
	_show_pose(previous)

func has_sit_pose() -> bool:
	return is_instance_valid(sit_player)

func _show_pose(previous := -1) -> void:
	var rigs := [idle_rig, walk_rig, run_rig, sit_rig]
	var players := [idle_player, walk_player, run_player, sit_player]
	var clips := [idle_clip, walk_clip, run_clip, sit_clip]
	var shared := shared_clips.has(active_pose)
	if is_instance_valid(blend_player) and not shared:
		blend_player.stop(true)
	for i in rigs.size():
		if rigs[i]:
			rigs[i].visible = i == (Pose.IDLE if shared else active_pose)
		if players[i] == null:
			continue
		if i == active_pose and not shared:
			if not players[i].is_playing():
				players[i].play(clips[i])
				players[i].advance(0.0)
		else:
			players[i].stop(true)
	for pose in swim_poses:
		var entry: Dictionary = swim_poses[pose]
		entry.rig.visible = pose == active_pose and not shared
		if entry.rig.visible:
			if not entry.player.is_playing():
				entry.player.play(entry.clip)
				entry.player.advance(0.0)
		else:
			entry.player.stop(true)
	if shared:
		_play_shared(previous)

func _play_shared(previous: int) -> void:
	var same_rig := shared_clips.has(previous)
	var phase := 0.0
	if same_rig and previous in [Pose.WALK, Pose.RUN] and active_pose in [Pose.WALK, Pose.RUN]:
		phase = fposmod(blend_player.current_animation_position / blend_player.current_animation_length, 1.0)
	blend_from.clear()
	blend_time = 0.0
	blend_duration = 0.0
	if same_rig:
		if active_pose == Pose.AIR:
			blend_duration = 0.14
		elif active_pose == Pose.LAND:
			blend_duration = 0.16
		elif previous in [Pose.TAKEOFF, Pose.AIR, Pose.LAND] or active_pose == Pose.TAKEOFF:
			blend_duration = 0.12
		else:
			blend_duration = 0.3 if previous == Pose.SIT or active_pose == Pose.SIT else 0.2
		for i in blend_skeleton.get_bone_count():
			blend_from.append(blend_skeleton.get_bone_pose(i))
	blend_player.speed_scale = walk_rate if active_pose == Pose.WALK else 1.0
	blend_player.play(shared_clips[active_pose])
	if phase > 0.0:
		blend_player.seek(phase * blend_player.current_animation_length)
	# Sample the current pose without moving past the phase on the first frame.
	if not same_rig:
		blend_player.advance(0.0)

func _build_shared_poses() -> void:
	if is_instance_valid(blend_player):
		blend_player.stop(true)
		remove_child(blend_player)
		blend_player.queue_free()
		blend_player = null
	shared_clips.clear()
	blend_duration = 0.0
	blend_from.clear()
	if idle_player == null:
		return
	var root := idle_player.get_node_or_null(idle_player.root_node)
	if root == null:
		return
	var skeletons := idle_rig.find_children("*", "Skeleton3D", true, false)
	if skeletons.size() != 1:
		return
	blend_skeleton = skeletons[0]
	var library := AnimationLibrary.new()
	var players := [idle_player, walk_player, run_player, sit_player]
	var clips := [idle_clip, walk_clip, run_clip, sit_clip]
	for i in players.size():
		var source: AnimationPlayer = players[i]
		if not source:
			continue
		var clip := source.get_animation(clips[i])
		if clip and _compatible_clip(source, clip, root) and (i == Pose.IDLE or _matching_model([walk_rig, run_rig, sit_rig][i - 1])):
			var key: StringName = POSE_FILES[i]
			library.add_animation(key, clip)
			shared_clips[i] = key
	if not shared_clips.has(Pose.IDLE) or shared_clips.size() < 2:
		shared_clips.clear()
		return
	_add_jump_animations(library)
	for pose in [Pose.SWIM, Pose.SWIM_IDLE]:
		var key: StringName = POSE_FILES[pose]
		if swim_poses.has(pose):
			var entry: Dictionary = swim_poses[pose]
			var clip: Animation = entry.player.get_animation(entry.clip)
			if not _compatible_clip(entry.player, clip, root) or not _matching_model(entry.rig):
				continue
			library.add_animation(key, clip)
		elif coat_key == "calico":
			library.add_animation(key, SwimMotion.build(idle_player.get_animation(idle_clip), blend_skeleton, pose == Pose.SWIM))
		else:
			continue
		shared_clips[pose] = key
	blend_player = AnimationPlayer.new()
	blend_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	blend_player.root_node = NodePath("../" + str(get_path_to(root)))
	blend_player.add_animation_library(&"", library)
	add_child(blend_player)

func _add_jump_animations(library: AnimationLibrary) -> void:
	if coat_key != "calico":
		return
	for phase in JUMP_CLIPS.size():
		var key: StringName = [&"takeoff", &"air", &"land"][phase]
		library.add_animation(key, JUMP_CLIPS[phase])
		shared_clips[Pose.TAKEOFF + phase] = key

func _matching_model(rig: Node3D) -> bool:
	var base := idle_rig.find_children("*", "MeshInstance3D", true, false)
	var other := rig.find_children("*", "MeshInstance3D", true, false)
	if base.size() != other.size():
		return false
	for i in base.size():
		var first: Mesh = base[i].mesh
		var second: Mesh = other[i].mesh
		if first == null or second == null or first.get_surface_count() != second.get_surface_count():
			return false
		for surface in first.get_surface_count():
			var a := first.surface_get_arrays(surface)
			var b := second.surface_get_arrays(surface)
			if a[Mesh.ARRAY_VERTEX] != b[Mesh.ARRAY_VERTEX] or a[Mesh.ARRAY_INDEX] != b[Mesh.ARRAY_INDEX]:
				return false
	return true

func _compatible_clip(source: AnimationPlayer, clip: Animation, target_root: Node) -> bool:
	var source_root := source.get_node_or_null(source.root_node)
	if source_root == null:
		return false
	for i in clip.get_track_count():
		if clip.track_get_type(i) not in [Animation.TYPE_POSITION_3D, Animation.TYPE_ROTATION_3D, Animation.TYPE_SCALE_3D]:
			return false
		var path := clip.track_get_path(i)
		var target := target_root.get_node_or_null(NodePath(path.get_concatenated_names()))
		var origin := source_root.get_node_or_null(NodePath(path.get_concatenated_names())) as Skeleton3D
		if target != blend_skeleton or origin == null or path.get_subname_count() != 1:
			return false
		var name := path.get_subname(0)
		var target_bone := blend_skeleton.find_bone(name)
		var origin_bone := origin.find_bone(name)
		if target_bone < 0 or origin_bone < 0 or not blend_skeleton.get_bone_rest(target_bone).is_equal_approx(origin.get_bone_rest(origin_bone)):
			return false
	return clip.get_track_count() > 0

func load_player_poses(include_local := true) -> void:
	for pose: Pose in [Pose.IDLE, Pose.WALK, Pose.RUN, Pose.SIT, Pose.STATIC, Pose.SWIM, Pose.SWIM_IDLE]:
		var local_path := _pose_path(pose)
		if include_local and FileAccess.file_exists(local_path) and _replace_pose(local_path, pose, false).is_empty():
			continue
		var bundled := BUNDLED_POSES.path_join(POSE_FILES[pose] + ".bin")
		if FileAccess.file_exists(bundled):
			var error := _replace_pose(bundled, pose, false)
			if not error.is_empty():
				push_warning(error)

	_build_shared_poses()
	_show_pose()

func _pose_path(pose: Pose) -> String:
	return POSE_DIR.path_join(POSE_FILES[pose] + ".glb")

func import_pose(path: String, pose: Pose) -> String:
	var error := _replace_pose(path, pose, true)
	if not error.is_empty():
		return error
	_build_shared_poses()
	_show_pose()
	if applied_coat:
		set_coat_texture(applied_coat)
	return "Файл применён и сохранён на этом устройстве."

func _replace_pose(path: String, pose: Pose, save: bool) -> String:
	var bundled := not save and path.begins_with(BUNDLED_POSES + "/")
	var model: Node3D
	var bytes := PackedByteArray()
	if bundled_scenes.has(path) and bundled:
		model = bundled_scenes[path].instantiate()
	else:
		var file := FileAccess.open(path, FileAccess.READ)
		if file == null:
			return "Не удалось открыть файл GLB."
		if file.get_length() > POSE_LIMIT:
			return "Размер GLB %.1f МиБ. Предел импорта — %d МиБ." % [file.get_length() / 1048576.0, POSE_LIMIT_MIB]
		var document := GLTFDocument.new()
		var state := GLTFState.new()
		bytes = file.get_buffer(file.get_length())
		if document.append_from_buffer(bytes, "", state) != OK:
			return "Godot не смог открыть GLB."
		model = document.generate_scene(state) as Node3D
		if model == null:
			return "В GLB нет сцены."
		if bundled:
			var packed := PackedScene.new()
			if packed.pack(model) == OK:
				bundled_scenes[path] = packed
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
		Pose.SWIM, Pose.SWIM_IDLE:
			if swim_poses.has(pose):
				var previous: Node3D = swim_poses[pose].rig
				previous.hide()
				previous.queue_free()
			swim_poses[pose] = {"rig": model, "player": animation, "clip": key}
		Pose.STATIC:
			if static_rig:
				static_rig.hide()
				static_rig.queue_free()
			static_rig = model
			static_rig.hide()
	if animation and pose != Pose.STATIC:
		animation.get_animation(key).loop_mode = Animation.LOOP_NONE if pose == Pose.SIT else Animation.LOOP_LINEAR
	model.hide()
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

func mouth_point() -> Vector3:
	var rig: Node3D = idle_rig
	if not shared_clips.has(active_pose):
		match active_pose:
			Pose.WALK: rig = walk_rig
			Pose.RUN: rig = run_rig
			Pose.SIT: rig = sit_rig
			Pose.SWIM, Pose.SWIM_IDLE: rig = swim_poses.get(active_pose, {}).get("rig", idle_rig)
	if is_instance_valid(rig) and rig != mouth_rig:
		mouth_rig = rig
		var skeletons := rig.find_children("*", "Skeleton3D", true, false)
		mouth_skeleton = skeletons[0] if not skeletons.is_empty() else null
		mouth_bone = mouth_skeleton.find_bone("head_01") if mouth_skeleton else -1
		if mouth_bone < 0 and mouth_skeleton:
			mouth_bone = mouth_skeleton.find_bone("head")
	if is_instance_valid(mouth_skeleton) and mouth_bone >= 0:
		var pose := mouth_skeleton.get_bone_global_pose(mouth_bone)
		return mouth_skeleton.to_global(pose.origin) - global_basis.z.normalized() * 0.035
	return to_global(Vector3(0.0, 0.34, -0.3))
