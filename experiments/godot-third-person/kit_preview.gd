extends RefCounted

static func add_to(button: Button, model_id: String) -> void:
	var scene := load("res://assets/megakit/%s.gltf" % model_id) as PackedScene
	if not scene:
		return
	var viewport := SubViewport.new()
	viewport.size = Vector2i(48, 48)
	viewport.own_world_3d = true
	viewport.transparent_bg = true
	button.add_child(viewport)
	var prop := scene.instantiate() as Node3D
	viewport.add_child(prop)
	var bounds := AABB()
	for node: MeshInstance3D in prop.find_children("*", "MeshInstance3D", true, false):
		var box := node.global_transform * node.get_aabb()
		bounds = bounds.merge(box) if bounds.has_volume() else box
	var distance := maxf(bounds.size.length(), 0.01)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = distance * 1.04
	camera.far = maxf(100, distance * 5.0)
	viewport.add_child(camera)
	camera.position = bounds.get_center() + Vector3(1, 0.65, 1.5).normalized() * distance * 2.0
	camera.look_at(bounds.get_center())
	camera.current = true
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-50, -35, 0)
	key.light_energy = 1.25
	viewport.add_child(key)
	var holder := WorldEnvironment.new()
	holder.environment = Environment.new()
	holder.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	holder.environment.ambient_light_color = Color.WHITE
	holder.environment.ambient_light_energy = 0.6
	viewport.add_child(holder)
	button.icon = viewport.get_texture()
	button.expand_icon = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
