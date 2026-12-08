extends PopupPanel

const Valley := preload("res://valley.gd")
const Olive := preload("res://olive_theme.gd")
const Kit := preload("res://kit_catalog.gd")
# Keep preview geometry separate from grass and weather on layer 20.
const OVERLAY_LAYER := 1 << 17

var editor: CanvasLayer
var brush: VBoxContainer
var viewport := SubViewport.new()
var camera := Camera3D.new()
var preview_root: Node3D
var preview_objects: Array = []
var center := Vector2.INF
var timer := Timer.new()
var counts := Label.new()

func build(host: CanvasLayer, settings: VBoxContainer) -> void:
	editor = host
	brush = settings
	title = "Scatter Brush"
	wrap_controls = false
	var frame := PanelContainer.new()
	add_child(frame)
	frame.theme = Olive.create()
	frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	frame.add_theme_stylebox_override("panel", Olive.box(Color("#252919"), Color("#a8995b"), 9, 14))
	var column := VBoxContainer.new()
	frame.add_child(column)
	var heading := HBoxContainer.new()
	column.add_child(heading)
	var heading_text := Label.new()
	heading_text.text = "Scatter Brush · кисть расстановки"
	heading_text.add_theme_font_size_override("font_size", 19)
	heading_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_child(heading_text)
	editor._button(heading, "Вернуться к карте", hide)
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 14)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(body)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size.x = 320
	body.add_child(scroll)
	brush.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(brush)
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(right)
	var view := SubViewportContainer.new()
	view.stretch = true
	view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	view.mouse_default_cursor_shape = Control.CURSOR_CROSS
	right.add_child(view)
	view.add_child(viewport)
	viewport.gui_disable_input = true
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	viewport.add_child(camera)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.far = 165.0
	camera.current = true
	view.gui_input.connect(_pick_center)
	var hint := Label.new()
	hint.text = "ЛКМ — перенести центр кисти.\nПредпросмотр карту не меняет."
	hint.clip_text = true
	right.add_child(counts)
	right.add_child(hint)
	add_child(timer)
	timer.one_shot = true
	timer.wait_time = 0.09
	timer.timeout.connect(_refresh)
	brush.preview_changed.connect(schedule)
	popup_hide.connect(_clear_preview)
	close_requested.connect(hide)

func open_at(point: Vector2) -> void:
	if not is_instance_valid(editor.terrain):
		return
	center = point.clamp(Vector2.ZERO, Vector2(editor._map_size()) - Vector2.ONE * 0.01)
	var screen := Vector2i(editor.get_viewport().get_visible_rect().size)
	var extent := Vector2i(mini(1000, screen.x - 32), mini(690, screen.y - 32))
	popup_centered(extent)
	schedule()

func schedule() -> void:
	if visible:
		timer.start()

func _clear_preview() -> void:
	timer.stop()
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	preview_objects.clear()
	_remove_root()

func _remove_root() -> void:
	if is_instance_valid(preview_root):
		if preview_root.get_parent():
			preview_root.get_parent().remove_child(preview_root)
		preview_root.queue_free()
	preview_root = null

func _pick_center(event: InputEvent) -> void:
	if not event is InputEventMouseButton or not event.pressed or event.button_index != MOUSE_BUTTON_LEFT:
		return
	var origin := camera.project_ray_origin(event.position)
	var ray := camera.project_ray_normal(event.position)
	var query := PhysicsRayQueryParameters3D.create(origin, origin + ray * camera.far, 16)
	var hit := camera.get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty():
		center = Vector2(hit.position.x, hit.position.z) / Valley.CELL
		schedule()

func _refresh() -> void:
	if not visible or not is_instance_valid(editor.terrain):
		return
	var terrain: Valley = editor.terrain
	viewport.world_3d = terrain.get_world_3d()
	camera.environment = editor.camera.environment
	var at := terrain.position_at(center)
	var radius: float = brush.radius.value
	camera.size = maxf(7.0, radius * 2.55 + 2.8)
	_remove_root()
	preview_root = Node3D.new()
	terrain.add_child(preview_root)
	preview_objects = brush.sample(terrain, center, editor.layout.objects, brush.seed_value)
	var bounds := _draw_models(terrain)
	var distance := 72.0
	if bounds.size.length() > camera.size:
		# Include the brush footprint when zooming out for oversized models.
		bounds = bounds.merge(AABB(at - Vector3(radius, 0, radius), Vector3(radius * 2, 0, radius * 2)))
		at = bounds.get_center()
		camera.size = maxf(camera.size, bounds.size.length() * 1.1)
		distance = maxf(distance, camera.size)
	camera.far = maxf(165.0, distance + camera.size)
	camera.position = at + Vector3(0.52, 1.1, 0.80).normalized() * distance
	camera.look_at(at)
	camera.reset_physics_interpolation()
	_draw_radius(terrain, radius)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS

func _draw_models(terrain: Valley) -> AABB:
	var bounds := AABB()
	var groups := {}
	for object: Dictionary in preview_objects:
		var id: String = object.model
		if not groups.has(id):
			groups[id] = []
		var transform := Transform3D(Basis(Vector3.UP, deg_to_rad(object.rot)).scaled(Vector3.ONE * object.s),
			terrain.position_at(Vector2(object.x, object.y)))
		groups[id].append(transform)
	for id: String in groups:
		var pieces: Array = terrain.scatter_chunks._model(id, terrain, Valley.MODEL_HEIGHTS)
		for piece in pieces:
			var batch := MultiMesh.new()
			batch.transform_format = MultiMesh.TRANSFORM_3D
			batch.mesh = piece.mesh
			batch.instance_count = groups[id].size()
			var mesh_bounds: AABB = piece.mesh.get_aabb()
			for i in batch.instance_count:
				var transform: Transform3D = groups[id][i] * piece.transform
				batch.set_instance_transform(i, transform)
				var instance_bounds := transform * mesh_bounds
				bounds = bounds.merge(instance_bounds) if bounds.has_surface() else instance_bounds
			var node := MultiMeshInstance3D.new()
			node.layers = OVERLAY_LAYER
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			node.material_override = piece.material
			node.multimesh = batch
			preview_root.add_child(node)
	var parts := PackedStringArray()
	for id: String in groups:
		parts.append("%s × %d" % [Kit.caption(id), groups[id].size()])
	counts.tooltip_text = ", ".join(parts)
	counts.text = "Объекты в предпросмотре: %d" % preview_objects.size() if not parts.is_empty() else "Фильтры не пропустили объекты."
	counts.clip_text = true
	return bounds

func _draw_radius(terrain: Valley, radius: float) -> void:
	var line := ImmediateMesh.new()
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color("#ffdc88")
	line.surface_begin(Mesh.PRIMITIVE_LINE_STRIP, material)
	for i in 97:
		var sample := center + Vector2.from_angle(TAU * i / 96.0) * (radius / Valley.CELL)
		var at := terrain.position_at(sample)
		if terrain.depth_at(sample) > 0:
			at.y = maxf(at.y, terrain.water_height(sample))
		line.surface_add_vertex(at + Vector3.UP * 0.09)
	line.surface_end()
	var marker := MeshInstance3D.new()
	marker.mesh = line
	marker.layers = OVERLAY_LAYER
	marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	preview_root.add_child(marker)
