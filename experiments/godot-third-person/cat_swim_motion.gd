extends RefCounted

# Water cycles for the bundled Calico rig until a custom GLB is imported.
static func build(idle: Animation, skeleton: Skeleton3D, moving: bool) -> Animation:
	var animation := idle.duplicate() as Animation
	var duration := 1.08 if moving else 1.62
	animation.length = duration
	animation.loop_mode = Animation.LOOP_LINEAR
	for track in animation.get_track_count():
		var path := animation.track_get_path(track)
		if path.get_subname_count() != 1:
			continue
		var name := String(path.get_subname(0))
		var lower := name.to_lower()
		var type := animation.track_get_type(track)
		if type == Animation.TYPE_POSITION_3D and lower == "hips":
			var base := idle.position_track_interpolate(track, 0.0)
			_clear_keys(animation, track)
			for frame in 17:
				var angle := TAU * frame / 16.0
				animation.track_insert_key(track, duration * frame / 16.0,
					base + Vector3.UP * (0.034 if moving else 0.025) * sin(angle * 2.0))
			continue
		if type != Animation.TYPE_ROTATION_3D or not lower.begins_with("front") and not lower.begins_with("rear"):
			continue
		var bone := skeleton.find_bone(name)
		if bone < 0:
			continue
		var axis := (skeleton.get_bone_global_rest(bone).basis.inverse() * Vector3.RIGHT).normalized()
		var base := idle.rotation_track_interpolate(track, 0.0)
		var phase := (PI if lower.ends_with(".r") else 0.0) + (PI * 0.55 if lower.begins_with("rear") else 0.0)
		var upper := "upr" in lower
		var sweep := (0.55 if upper else 0.28) * (1.0 if moving else 0.62)
		var curl := 0.29 if upper else -0.25
		_clear_keys(animation, track)
		for frame in 17:
			var angle := TAU * frame / 16.0 + phase
			var paddle := sin(angle) + (0.23 if upper else -0.19) * sin(angle * 2.0)
			animation.track_insert_key(track, duration * frame / 16.0,
				base * Quaternion(axis, curl + sweep * paddle))
	return animation

static func _clear_keys(animation: Animation, track: int) -> void:
	for key in range(animation.track_get_key_count(track) - 1, -1, -1):
		animation.track_remove_key(track, key)
