extends CanvasLayer

signal closed
signal applied(texture: Texture2D)

const Cat := preload("res://cat.gd")
const UV := preload("res://coat_uv.gd")
const IMAGE_SIZE := 1024
const BASE := Color("#f8dca6")

var active := false
var canvas := PanelContainer.new()
var viewport := SubViewport.new()
var view := SubViewportContainer.new()
var camera: Camera3D
var previews: Array[Node3D] = []
var animations: Array[StringName] = []
var pose_buttons: Array[Button] = []
var save_path := ""
var color := ColorPickerButton.new()
var size_box := HSlider.new()
var tool_id := 0
var brush_id := 0
var opacity_box := HSlider.new()
var hardness := HSlider.new()
var symmetry := CheckButton.new()
var texture_view := TextureRect.new()
var guide_view := TextureRect.new()
var uv_mode := false
var stroke_weights: Dictionary = {}
var brush_angle := 0.0
var brush_origin := Vector2i(-1, -1)
var reference := TextureRect.new()
var status := Label.new()
var dialog := FileDialog.new()
var file_action := ""
var original_image: Image
var image: Image
var texture: ImageTexture
var history: Array[Image] = []
var faces := PackedInt32Array()
var vertices := PackedVector3Array()
var uvs := PackedVector2Array()
var uv_islands := PackedInt32Array()
var uv_pixels := PackedInt32Array()
var uv_triangles := PackedInt32Array()
var hit_triangle := -1
var hit_position := Vector3.ZERO
var hit_island := -1
var yaw := 2.35
var pitch := 0.22
var distance := 1.23
var painting := false
var last_point := Vector2.ZERO
var resting := true

func _ready() -> void:
	layer = 16
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(canvas)
	canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	canvas.theme = preload("res://olive_theme.gd").create()
	canvas.add_theme_stylebox_override("panel", _style(Color("#242619"), 14))
	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", 10)
	canvas.add_child(layout)
	var toolbar := HBoxContainer.new()
	layout.add_child(toolbar)
	var title := Label.new()
	title.text = "Редактор окраса"
	title.add_theme_font_size_override("font_size", 26)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	toolbar.add_child(title)
	_button(toolbar, "Отменить", _undo)
	_button(toolbar, "Текстура ↓", func() -> void: _pick("export"))
	_button(toolbar, "Текстура ↑", func() -> void: _pick("import"))
	_button(toolbar, "UV-шаблон ↓", func() -> void: _pick("guide"))
	_button(toolbar, "Сохранить и применить", _save)
	_button(toolbar, "Закрыть", _close)

	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 14)
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	layout.add_child(columns)
	var dock := VBoxContainer.new()
	columns.add_child(dock)
	_icon_choices(dock, ["Кисть", "Ластик", "Пипетка", "Заливка"],
		["toolBrush", "toolEraser", "toolPicker", "toolFill"], false)
	var settings := PanelContainer.new()
	settings.custom_minimum_size.x = 252
	settings.add_theme_stylebox_override("panel", _style(Color("#343620"), 14))
	columns.add_child(settings)
	var options := VBoxContainer.new()
	options.add_theme_constant_override("separation", 8)
	settings.add_child(options)
	_label(options, "Кисть")
	var shapes := HBoxContainer.new()
	options.add_child(shapes)
	_icon_choices(shapes, ["Круглая", "Плоская", "Карандаш", "Спрей"],
		["brushRound", "brushFlat", "brushPencil", "brushSpray"], true)
	color.color = Color("#77482f")
	color.edit_alpha = false
	color.custom_minimum_size.y = 40
	options.add_child(color)
	_label(options, "Размер кисти")
	size_box.min_value = 2
	size_box.max_value = 28
	size_box.step = 1
	size_box.value = 7
	options.add_child(size_box)
	_slider(options, "Непрозрачность", opacity_box, 5, 100, 100)
	_slider(options, "Жёсткость", hardness, 0, 100, 80)
	symmetry.text = "Симметрия модели"
	options.add_child(symmetry)
	_label(options, "Браузерный референс")
	reference.texture = preload("res://assets/coat-reference.png")
	reference.custom_minimum_size.y = 140
	reference.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	reference.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	options.add_child(reference)
	_button(options, "Открыть референс · PNG", func() -> void: _pick("reference"))

	var display := PanelContainer.new()
	display.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	display.add_theme_stylebox_override("panel", _style(Color("#242619"), 4))
	columns.add_child(display)
	view.stretch = true
	view.mouse_filter = Control.MOUSE_FILTER_STOP
	display.add_child(view)
	display.add_child(texture_view)
	texture_view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	texture_view.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	texture_view.gui_input.connect(_view_input)
	texture_view.add_child(guide_view)
	guide_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	guide_view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	guide_view.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	guide_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_view.hide()
	view.add_child(viewport)
	viewport.own_world_3d = true
	viewport.gui_disable_input = true
	view.gui_input.connect(_view_input)
	var footer := HBoxContainer.new()
	layout.add_child(footer)
	status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(status)
	_button(footer, "UV-развёртка", func() -> void: _show_uv(not uv_mode))
	for label in ["Покой", "Ходьба", "Бег", "Сидение", "Плывёт", "На воде"]:
		var slot := pose_buttons.size()
		var button := Button.new()
		button.text = label
		button.toggle_mode = true
		button.pressed.connect(func() -> void: _pose(slot))
		footer.add_child(button)
		pose_buttons.append(button)
	add_child(dialog)
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.filters = PackedStringArray(["*.png ; PNG"])
	dialog.file_selected.connect(_file_selected)
	canvas.hide()

func _style(shade: Color, margin: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = shade
	style.border_color = Color("#82744a")
	style.set_border_width_all(1)
	style.set_corner_radius_all(9)
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		style.set_content_margin(side, margin)
	return style

func _label(parent: Container, caption: String) -> void:
	var item := Label.new()
	item.text = caption
	parent.add_child(item)

func _button(parent: Container, caption: String, action: Callable) -> void:
	var button := Button.new()
	button.text = caption
	button.pressed.connect(action)
	parent.add_child(button)

func _slider(parent: Container, label: String, slider: HSlider, low: int, high: int, value: int) -> void:
	var title := Label.new()
	title.text = "%s · %d%%" % [label, value]
	parent.add_child(title)
	slider.min_value = low
	slider.max_value = high
	slider.step = 1
	slider.value = value
	slider.value_changed.connect(func(amount: float) -> void: title.text = "%s · %d%%" % [label, int(amount)])
	parent.add_child(slider)

func _icon_choices(parent: Container, captions: Array, icons: Array, is_brush: bool) -> void:
	var group := ButtonGroup.new()
	for i in range(captions.size()):
		var item := Button.new()
		item.icon = load("res://assets/coat-tools/%s.svg" % icons[i])
		item.tooltip_text = captions[i]
		item.custom_minimum_size = Vector2(42, 42)
		item.toggle_mode = true
		item.button_group = group
		item.button_pressed = i == 0
		item.add_theme_stylebox_override("pressed", _style(Color("#624c39"), 6))
		item.pressed.connect(func() -> void:
			if is_brush:
				brush_id = i
			else:
				tool_id = i)
		parent.add_child(item)

func _show_uv(enabled: bool) -> void:
	uv_mode = enabled
	if enabled:
		_pose(Cat.Pose.IDLE)
		guide_view.texture = ImageTexture.create_from_image(UV.island_guide(uv_pixels, IMAGE_SIZE))
	texture_view.texture = texture
	texture_view.visible = enabled
	view.visible = not enabled
	if enabled:
		status.text = "UV-развёртка · рисуй внутри контуров или скачай шаблон."

func _uv_at(point: Vector2) -> Vector2:
	if not uv_mode:
		return _pick_uv(point)
	var dimensions := Vector2(image.get_size())
	var extent := dimensions * minf(texture_view.size.x / dimensions.x, texture_view.size.y / dimensions.y)
	var uv := (point - (texture_view.size - extent) * 0.5) / extent
	hit_island = _island_at(_pixel(uv)) if Rect2(Vector2.ZERO, Vector2.ONE).has_point(uv) else -1
	return uv if hit_island >= 0 else Vector2(-1, -1)

static func saved_image(path: String) -> Image:
	return Image.load_from_file(path) if FileAccess.file_exists(path) else null

static func game_texture(source: Image) -> ImageTexture:
	var mipmapped := source.duplicate() as Image
	mipmapped.generate_mipmaps()
	return ImageTexture.create_from_image(mipmapped)

func open(model: Node3D) -> void:
	if active:
		return
	active = true
	painting = false
	resting = true
	history.clear()
	uv_mode = false
	texture_view.hide()
	view.show()
	save_path = model.coat_save_path()
	uv_pixels.clear()
	original_image = _prepare_texture(_base_image(model.idle_rig))
	var saved := saved_image(save_path)
	image = _prepare_texture(saved) if saved and not saved.is_empty() else original_image.duplicate()
	texture = ImageTexture.create_from_image(image)
	_build_preview(model)
	canvas.show()
	status.text = "ЛКМ — кисть · ПКМ — вращение · Колесо — масштаб"
	viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE

func _prepare_texture(source: Image) -> Image:
	source.convert(Image.FORMAT_RGBA8)
	source.clear_mipmaps()
	if source.get_size() != Vector2i(IMAGE_SIZE, IMAGE_SIZE):
		source.resize(IMAGE_SIZE, IMAGE_SIZE, Image.INTERPOLATE_LANCZOS)
	return source

func _base_image(rig: Node3D) -> Image:
	for mesh: MeshInstance3D in rig.find_children("*", "MeshInstance3D", true, false):
		if mesh.mesh == null:
			continue
		for surface in mesh.mesh.get_surface_count():
			var material := mesh.get_active_material(surface) as StandardMaterial3D
			if mesh.has_meta("original_coat_material"):
				material = mesh.get_meta("original_coat_material")[0] as StandardMaterial3D
				if material == null:
					material = mesh.get_surface_override_material(surface) as StandardMaterial3D
				if material == null:
					material = mesh.mesh.surface_get_material(surface) as StandardMaterial3D
			if material and material.albedo_texture:
				var source := material.albedo_texture.get_image()
				if source and not source.is_empty():
					if source.is_compressed() and source.decompress() != OK:
						continue
					return source
	var base := Image.create_empty(IMAGE_SIZE, IMAGE_SIZE, false, Image.FORMAT_RGBA8)
	base.fill(BASE)
	return base

func _build_preview(model: Node3D) -> void:
	var holder := WorldEnvironment.new()
	holder.name = "PreviewEnvironment"
	holder.environment = Environment.new()
	holder.environment.background_mode = Environment.BG_COLOR
	holder.environment.background_color = Color("#464a33")
	holder.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	holder.environment.ambient_light_color = Color("#fff1de")
	holder.environment.ambient_light_energy = 0.78
	viewport.add_child(holder)
	previews.clear()
	animations.assign([model.idle_clip, model.walk_clip, model.run_clip, model.sit_clip])
	var sources := [model.idle_rig, model.walk_rig, model.run_rig, model.sit_rig]
	for i in sources.size():
		pose_buttons[i].disabled = not is_instance_valid(sources[i])
		previews.append(null if pose_buttons[i].disabled else sources[i].duplicate(0) as Node3D)
	for pose in [Cat.Pose.SWIM, Cat.Pose.SWIM_IDLE]:
		var entry: Dictionary = model.swim_poses.get(pose, {})
		var imported := not entry.is_empty()
		var shared: bool = model.shared_clips.has(pose)
		var preview: Node3D
		var clip: StringName = &""
		if imported:
			preview = entry.rig.duplicate(0) as Node3D
			clip = entry.clip
		elif shared:
			preview = model.idle_rig.duplicate(0) as Node3D
			var animation := preview.find_children("*", "AnimationPlayer", true, false)[0] as AnimationPlayer
			var library := AnimationLibrary.new()
			library.add_animation(&"cycle", model.blend_player.get_animation(model.shared_clips[pose]))
			animation.add_animation_library(&"swim_preview", library)
			clip = &"swim_preview/cycle"
		pose_buttons[previews.size()].disabled = preview == null
		previews.append(preview)
		animations.append(clip)
	var material := StandardMaterial3D.new()
	material.albedo_texture = texture
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	material.roughness = 0.92
	for rig in previews:
		if not rig:
			continue
		viewport.add_child(rig)
		for mesh: MeshInstance3D in rig.find_children("*", "MeshInstance3D", true, false):
			mesh.material_override = material
	camera = Camera3D.new()
	viewport.add_child(camera)
	camera.current = true
	camera.fov = 40
	camera.near = 0.02
	_orbit()
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-48, -40, 0)
	light.light_energy = 1.05
	viewport.add_child(light)
	_pose(Cat.Pose.IDLE)

func _close() -> void:
	if not active:
		return
	active = false
	painting = false
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	canvas.hide()
	for child in viewport.get_children():
		viewport.remove_child(child)
		child.queue_free()
	closed.emit()

func _unhandled_key_input(event: InputEvent) -> void:
	if active and event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_ESCAPE:
			_close()
			get_viewport().set_input_as_handled()
		elif event.ctrl_pressed and event.physical_keycode == KEY_Z:
			_undo()
			get_viewport().set_input_as_handled()

func _orbit() -> void:
	var target := Vector3(0, 0.23, 0)
	camera.position = target + Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * distance
	camera.look_at(target)

func _pose(slot: int) -> void:
	if not is_instance_valid(previews[slot]):
		return
	resting = slot == Cat.Pose.IDLE
	painting = false
	if not resting and uv_mode:
		_show_uv(false)
	for i in previews.size():
		pose_buttons[i].set_pressed_no_signal(i == slot)
		var rig := previews[i]
		if not rig:
			continue
		rig.visible = i == slot
		for player: AnimationPlayer in rig.find_children("*", "AnimationPlayer", true, false):
			if i == slot and player.has_animation(animations[i]):
				player.stop()
				player.play(animations[i])
				player.advance(0.0)
				if resting:
					player.pause()
			else:
				player.stop()
	if not resting:
		status.text = "Примерка анимации. Выберите «Покой», чтобы рисовать."
		return
	var idle_preview := previews[Cat.Pose.IDLE]
	for skeleton: Skeleton3D in idle_preview.find_children("*", "Skeleton3D", true, false):
		skeleton.force_update_all_bone_transforms()
	vertices.clear()
	uvs.clear()
	faces.clear()
	for mesh: MeshInstance3D in idle_preview.find_children("*", "MeshInstance3D", true, false):
		_add_paint_surfaces(mesh)
	if uv_pixels.is_empty():
		uv_islands = UV.islands(faces, uvs, vertices)
		uv_pixels = UV.island_pixels(faces, uvs, uv_islands, IMAGE_SIZE, uv_triangles)
	status.text = "ЛКМ — кисть · ПКМ — вращение · Колесо — масштаб" if not faces.is_empty() else "В этой модели нет UV-развёртки для рисования."

func _add_paint_surfaces(mesh: MeshInstance3D) -> void:
	if mesh.mesh == null:
		return
	var shape: Mesh = mesh.mesh
	if DisplayServer.get_name() != "headless" and mesh.get_skin_reference():
		var baked := mesh.bake_mesh_from_current_skeleton_pose()
		if baked:
			shape = baked
	for surface in shape.get_surface_count():
		if shape is ArrayMesh and shape.surface_get_primitive_type(surface) != Mesh.PRIMITIVE_TRIANGLES:
			continue
		var data := shape.surface_get_arrays(surface)
		if data[Mesh.ARRAY_TEX_UV] == null or data[Mesh.ARRAY_TEX_UV].is_empty():
			continue
		var offset := vertices.size()
		var points: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
		for point in points:
			vertices.append(mesh.global_transform * point)
		uvs.append_array(data[Mesh.ARRAY_TEX_UV])
		var indices: PackedInt32Array = data[Mesh.ARRAY_INDEX] if data[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		if indices.is_empty():
			for i in points.size():
				faces.append(offset + i)
		else:
			for index in indices:
				faces.append(offset + index)

func _view_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		if not uv_mode and event.button_mask & MOUSE_BUTTON_MASK_RIGHT:
			yaw -= event.relative.x * 0.01
			pitch = clampf(pitch + event.relative.y * 0.01, -1.45, 1.45)
			_orbit()
			painting = false
		elif painting and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
			_draw_segment(last_point, event.position)
			last_point = event.position
	elif event is InputEventMouseButton:
		if not uv_mode and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			distance = clampf(distance * (0.9 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.1), 0.55, 3.0)
			_orbit()
		elif event.button_index == MOUSE_BUTTON_LEFT:
			painting = event.pressed and resting
			if not painting:
				return
			var hit := _uv_at(event.position)
			if hit.x < 0:
				painting = false
				return
			if tool_id == 2:
				color.color = image.get_pixelv(_pixel(hit))
				painting = false
				return
			if tool_id == 3:
				_fill()
				painting = false
				return
			_remember()
			stroke_weights.clear()
			brush_origin = Vector2i(-1, -1)
			last_point = event.position
			_draw_segment(last_point, last_point)

func _pixel(uv: Vector2) -> Vector2i:
	return Vector2i(uv * Vector2(image.get_size())).clamp(Vector2i.ZERO, image.get_size() - Vector2i.ONE)

func _draw_segment(start: Vector2, end: Vector2) -> void:
	var samples := clampi(ceili(start.distance_to(end) / 1.5), 1, 160)
	for i in range(samples + 1):
		var uv := _uv_at(start.lerp(end, float(i) / samples))
		if uv.x < 0:
			continue
		var pixel := _pixel(uv)
		var movement := pixel - brush_origin
		if brush_origin.x >= 0 and movement.length_squared() > 0 and movement.length_squared() < 290:
			brush_angle = Vector2(movement).angle()
		brush_origin = pixel
		_stamp(pixel, brush_angle, hit_island, hit_triangle if not uv_mode else -1, hit_position)
		if symmetry.button_pressed:
			var point: Variant = UV.point_at(uv, faces, uvs, vertices) if uv_mode else hit_position
			if point != null:
				var opposite := UV.mirror(point, faces, uvs, vertices)
				if opposite.x >= 0:
					var mirrored := _pixel(opposite)
					var triangle := uv_triangles[mirrored.y * IMAGE_SIZE + mirrored.x]
					var mirror_point := _surface_point(opposite, triangle) if triangle >= 0 else Vector3.ZERO
					_stamp(mirrored, -brush_angle, _island_at(mirrored), triangle if not uv_mode else -1, mirror_point)
	texture.update(image)

func _island_at(pixel: Vector2i) -> int:
	return uv_pixels[pixel.y * IMAGE_SIZE + pixel.x] if not uv_pixels.is_empty() else -1

func _surface_point(uv: Vector2, triangle: int) -> Vector3:
	var a := faces[triangle * 3]
	var b := faces[triangle * 3 + 1]
	var c := faces[triangle * 3 + 2]
	var bary := UV.weights(Vector3(uv.x, uv.y, 0), Vector3(uvs[a].x, uvs[a].y, 0),
		Vector3(uvs[b].x, uvs[b].y, 0), Vector3(uvs[c].x, uvs[c].y, 0))
	return vertices[a] * bary.x + vertices[b] * bary.y + vertices[c] * bary.z

func _surface_radius(triangle: int, radius: int) -> float:
	var a := faces[triangle * 3]
	var b := faces[triangle * 3 + 1]
	var c := faces[triangle * 3 + 2]
	var scale := (vertices[a].distance_to(vertices[b]) + vertices[a].distance_to(vertices[c])) / maxf(0.0001, uvs[a].distance_to(uvs[b]) + uvs[a].distance_to(uvs[c]))
	return clampf(scale * float(radius + 1) / IMAGE_SIZE * 1.6, 0.004, 0.045)

func _stamp(at: Vector2i, angle: float, island: int, triangle := -1, anchor := Vector3.ZERO) -> void:
	if island < 0:
		return
	var radius := int(size_box.value)
	var bounds := Rect2i(Vector2i.ZERO, image.get_size())
	var baseline: Image = history[-1]
	var fixed := hardness.value / 100.0
	var surface_radius := _surface_radius(triangle, radius) if triangle >= 0 else 0.0
	for y in range(-radius, radius + 1):
		for x in range(-radius, radius + 1):
			var delta := Vector2i(x, y)
			var pixel := at + delta
			if not bounds.has_point(pixel) or _island_at(pixel) != island:
				continue
			var distance := Vector2(delta).length() / radius
			var grain := 1.0
			if tool_id == 0:
				match brush_id:
					1:
						var flat := Vector2(delta).rotated(-angle)
						distance = Vector2(flat.x, flat.y * 2.7).length() / radius
					2:
						distance *= 1.65
						grain = 0.4 + fposmod(float(hash(pixel)), 101.0) / 168.0
					3:
						grain = 0.38 if fposmod(float(hash(pixel)), 17.0) < 3.0 else 0.0
			if distance > 1.0:
				continue
			if triangle >= 0:
				var target := uv_triangles[pixel.y * IMAGE_SIZE + pixel.x]
				var position := _surface_point((Vector2(pixel) + Vector2(0.5, 0.5)) / IMAGE_SIZE, target)
				if position.distance_squared_to(anchor) > surface_radius * surface_radius:
					continue
			var edge := 1.0 - smoothstep(minf(0.995, fixed), 1.0, distance)
			var strength := opacity_box.value / 100.0 * edge * grain
			if strength > float(stroke_weights.get(pixel, 0.0)):
				stroke_weights[pixel] = strength
				var paint := original_image.get_pixelv(pixel) if tool_id == 1 else color.color
				image.set_pixelv(pixel, baseline.get_pixelv(pixel).lerp(paint, strength))

func _pick_uv(point: Vector2) -> Vector2:
	hit_island = -1
	hit_triangle = -1
	var origin := camera.project_ray_origin(point)
	var ray := camera.project_ray_normal(point)
	var closest := INF
	var uv := Vector2(-1, -1)
	for i in range(0, faces.size(), 3):
		var a := vertices[faces[i]]
		var b := vertices[faces[i + 1]]
		var c := vertices[faces[i + 2]]
		var hit: Variant = Geometry3D.ray_intersects_triangle(origin, ray, a, b, c)
		if hit == null:
			continue
		var depth := origin.distance_squared_to(hit)
		if depth >= closest:
			continue
		var ab := b - a
		var ac := c - a
		var offset: Vector3 = hit - a
		var d00 := ab.dot(ab)
		var d01 := ab.dot(ac)
		var d11 := ac.dot(ac)
		var determinant := d00 * d11 - d01 * d01
		if absf(determinant) < 0.000000000001:
			continue
		var v := (d11 * offset.dot(ab) - d01 * offset.dot(ac)) / determinant
		var w := (d00 * offset.dot(ac) - d01 * offset.dot(ab)) / determinant
		uv = uvs[faces[i]] * (1.0 - v - w) + uvs[faces[i + 1]] * v + uvs[faces[i + 2]] * w
		hit_triangle = i / 3
		hit_island = uv_islands[hit_triangle]
		hit_position = hit
		closest = depth
	return uv

func _remember() -> void:
	history.append(image.duplicate())
	if history.size() > 16:
		history.pop_front()

func _undo() -> void:
	if history.is_empty():
		return
	image = history.pop_back()
	texture.update(image)

func _fill() -> void:
	_remember()
	var amount := opacity_box.value * 0.01
	if amount >= 1.0:
		image.fill(color.color)
	else:
		for y in range(image.get_height()):
			for x in range(image.get_width()):
				image.set_pixel(x, y, image.get_pixel(x, y).lerp(color.color, amount))
	texture.update(image)

func _save() -> void:
	var path := save_path + ".new.png"
	if image.save_png(path) != OK or DirAccess.rename_absolute(path, save_path) != OK:
		status.text = "Не удалось сохранить окрас."
		return
	applied.emit(game_texture(image))
	status.text = "Окрас сохранён и применён к твоему коту."

func _pick(action: String) -> void:
	file_action = action
	dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE if action in ["export", "guide"] else FileDialog.FILE_MODE_OPEN_FILE
	if action in ["export", "guide"]:
		dialog.current_file = "wanderpaws-uv.png" if action == "guide" else "wanderpaws-coat.png"
	dialog.popup_centered_ratio(0.64)

func _file_selected(path: String) -> void:
	if file_action in ["export", "guide"]:
		if not path.to_lower().ends_with(".png"):
			path += ".png"
		var output := UV.island_guide(uv_pixels, IMAGE_SIZE) if file_action == "guide" else image
		status.text = "PNG экспортирован." if output.save_png(path) == OK else "Не удалось экспортировать текстуру."
		return
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() > 8 * 1024 * 1024:
		status.text = "Выбери PNG до 8 МБ."
		return
	var picture := Image.new()
	if picture.load_png_from_buffer(file.get_buffer(file.get_length())) != OK:
		status.text = "Не удалось открыть PNG."
		return
	if file_action == "import":
		if picture.get_size() not in [Vector2i(512, 512), Vector2i(IMAGE_SIZE, IMAGE_SIZE)]:
			status.text = "Для окраса нужен квадратный PNG 512 × 512 или 1024 × 1024."
			return
		_remember()
		picture = _prepare_texture(picture)
		image = original_image.duplicate()
		image.blend_rect(picture, Rect2i(Vector2i.ZERO, picture.get_size()), Vector2i.ZERO)
		texture.update(image)
		status.text = "Окрас загружен. Нажми «Сохранить и применить»."
	else:
		reference.texture = ImageTexture.create_from_image(picture)
