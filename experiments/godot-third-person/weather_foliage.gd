extends RefCounted

const SHADE := preload("res://weather_foliage.gdshader")
static var batches := {}

static func apply(node: MeshInstance3D, amplitude: float) -> void:
	var mesh := node.mesh
	if not mesh:
		return
	var bounds := mesh.get_aabb()
	var override := node.material_override
	node.extra_cull_margin = maxf(node.extra_cull_margin, amplitude)
	for index in mesh.get_surface_count():
		var native := (override if override else node.get_active_material(index)) as StandardMaterial3D
		if not native:
			continue
		var key := [native, bounds.position.y, bounds.size.y, amplitude]
		if not batches.has(key):
			var shader := ShaderMaterial.new()
			shader.shader = SHADE
			if native.albedo_texture:
				shader.set_shader_parameter("leaf_color", native.albedo_texture)
			shader.set_shader_parameter("tint", native.albedo_color)
			shader.set_shader_parameter("roughness", native.roughness)
			shader.set_shader_parameter("has_normal", native.normal_enabled)
			if native.normal_enabled:
				shader.set_shader_parameter("leaf_normal", native.normal_texture)
			shader.set_shader_parameter("cutoff", native.alpha_scissor_threshold if native.transparency else 0.01)
			shader.set_shader_parameter("heights", Vector2(bounds.position.y, bounds.size.y))
			shader.set_shader_parameter("sway", amplitude)
			batches[key] = shader
		node.material_override = null
		node.set_surface_override_material(index, batches[key])
