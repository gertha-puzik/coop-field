extends CanvasLayer

signal closed
signal applied(texture: Texture2D)

const Cat := preload("res://cat.tscn")
const IMAGE_SIZE := 512
const SAVE_PATH := "user://cat-coat.png"
const BASE := Color("#f8dca6")

var active := false
var canvas := PanelContainer.new()
var viewport := SubViewport.new()
var view := SubViewportContainer.new()
var camera: Camera3D
var preview: Node3D
var color := ColorPickerButton.new()
var size_box := HSlider.new()
var tool := OptionButton.new()
var reference := TextureRect.new()
var status := Label.new()
var dialog := FileDialog.new()
var file_action := ""
var image: Image
var texture: ImageTexture
var history: Array[Image] = []
var baked: ArrayMesh
var faces := PackedInt32Array()
var vertices := PackedVector3Array()
var uvs := PackedVector2Array()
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
	canvas.add_theme_stylebox_override("panel", _style(Color("#22202a"), 14))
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
	_button(toolbar, "Экспорт PNG", func() -> void: _pick("export"))
	_button(toolbar, "Сохранить и применить", _save)
	_button(toolbar, "Закрыть", _close)

	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 14)
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	layout.add_child(columns)
	var settings := PanelContainer.new()
	settings.custom_minimum_size.x = 252
	settings.add_theme_stylebox_override("panel", _style(Color("#2d2937"), 14))
	columns.add_child(settings)
	var options := VBoxContainer.new()
	options.add_theme_constant_override("separation", 8)
	settings.add_child(options)
	_label(options, "Инструмент")
	for caption in ["Кисть", "Ластик", "Пипетка"]:
		tool.add_item(caption)
	options.add_child(tool)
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
	_button(options, "Залить основным цветом", _fill)
	_label(options, "Браузерный референс")
	reference.texture = preload("res://assets/coat-reference.png")
	reference.custom_minimum_size.y = 140
	reference.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	reference.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	options.add_child(reference)
	_button(options, "Открыть референс · PNG", func() -> void: _pick("reference"))

	var display := PanelContainer.new()
	display.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	display.add_theme_stylebox_override("panel", _style(Color("#151921"), 4))
	columns.add_child(display)
	view.stretch = true
	view.mouse_filter = Control.MOUSE_FILTER_STOP
	display.add_child(view)
	view.add_child(viewport)
	viewport.own_world_3d = true
	viewport.gui_disable_input = true
	view.gui_input.connect(_view_input)
	var footer := HBoxContainer.new()
	layout.add_child(footer)
	status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(status)
	_button(footer, "Стоит", func() -> void: _pose(false))
	_button(footer, "Ходит", func() -> void: _pose(true))
	add_child(dialog)
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.filters = PackedStringArray(["*.png ; PNG"])
	dialog.file_selected.connect(_file_selected)
	canvas.hide()

func _style(shade: Color, margin: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = shade
	style.border_color = Color("#645365")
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

static func saved_image() -> Image:
	return Image.load_from_file(SAVE_PATH) if FileAccess.file_exists(SAVE_PATH) else null

static func game_texture(source: Image) -> ImageTexture:
	var mipmapped := source.duplicate() as Image
	mipmapped.generate_mipmaps()
	return ImageTexture.create_from_image(mipmapped)

func open() -> void:
	if active:
		return
	active = true
	painting = false
	resting = true
	history.clear()
	image = saved_image()
	if image == null or image.is_empty():
		image = Image.create_empty(IMAGE_SIZE, IMAGE_SIZE, false, Image.FORMAT_RGBA8)
		image.fill(BASE)
	else:
		image.convert(Image.FORMAT_RGBA8)
	texture = ImageTexture.create_from_image(image)
	_build_preview()
	canvas.show()
	status.text = "ЛКМ — кисть · ПКМ — вращение · Колесо — масштаб"
	viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE

func _build_preview() -> void:
	var holder := WorldEnvironment.new()
	holder.name = "PreviewEnvironment"
	holder.environment = Environment.new()
	holder.environment.background_mode = Environment.BG_COLOR
	holder.environment.background_color = Color("#3b4354")
	holder.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	holder.environment.ambient_light_color = Color("#fff1de")
	holder.environment.ambient_light_energy = 0.78
	viewport.add_child(holder)
	preview = Cat.instantiate()
	viewport.add_child(preview)
	preview.set_coat_texture(texture)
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
	_pose(false)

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

func _pose(walk: bool) -> void:
	resting = not walk
	painting = false
	preview.set_walk_speed(3.2 if walk else 0.0)
	if resting:
		preview.idle_player.seek(0.0, true)
		preview.idle_player.pause()
		for skeleton: Skeleton3D in preview.idle_rig.find_children("*", "Skeleton3D", true, false):
			skeleton.force_update_all_bone_transforms()
		var mesh := preview.idle_rig.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
		baked = mesh.bake_mesh_from_current_skeleton_pose()
		var data := baked.surface_get_arrays(0)
		vertices = data[Mesh.ARRAY_VERTEX]
		uvs = data[Mesh.ARRAY_TEX_UV]
		faces = data[Mesh.ARRAY_INDEX]
		for i in range(vertices.size()):
			vertices[i] = mesh.global_transform * vertices[i]
		status.text = "ЛКМ — кисть · ПКМ — вращение · Колесо — масштаб"
	else:
		status.text = "Примерка в движении. Нажмите «Стоит», чтобы продолжить рисовать."

func _view_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		if event.button_mask & MOUSE_BUTTON_MASK_RIGHT:
			yaw -= event.relative.x * 0.01
			pitch = clampf(pitch + event.relative.y * 0.01, -1.45, 1.45)
			_orbit()
			painting = false
		elif painting and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
			_draw_segment(last_point, event.position)
			last_point = event.position
	elif event is InputEventMouseButton:
		if event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			distance = clampf(distance * (0.9 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.1), 0.55, 3.0)
			_orbit()
		elif event.button_index == MOUSE_BUTTON_LEFT:
			painting = event.pressed and resting
			if not painting:
				return
			var hit := _pick_uv(event.position)
			if hit.x < 0:
				painting = false
				return
			if tool.selected == 2:
				color.color = image.get_pixelv(_pixel(hit))
				tool.select(0)
				painting = false
				return
			_remember()
			last_point = event.position
			_draw_segment(last_point, last_point)

func _pixel(uv: Vector2) -> Vector2i:
	return Vector2i(uv * Vector2(image.get_size())).clamp(Vector2i.ZERO, image.get_size() - Vector2i.ONE)

func _draw_segment(start: Vector2, end: Vector2) -> void:
	var samples := maxi(1, ceili(start.distance_to(end) / 1.5))
	for i in range(samples + 1):
		var uv := _pick_uv(start.lerp(end, float(i) / samples))
		if uv.x >= 0:
			_stamp(_pixel(uv))
	texture.update(image)

func _stamp(at: Vector2i) -> void:
	var radius := int(size_box.value)
	var paint := BASE if tool.selected == 1 else color.color
	var bounds := Rect2i(Vector2i.ZERO, image.get_size())
	for y in range(-radius, radius + 1):
		for x in range(-radius, radius + 1):
			var delta := Vector2i(x, y)
			if delta.length_squared() <= radius * radius and bounds.has_point(at + delta):
				image.set_pixelv(at + delta, paint)

func _pick_uv(point: Vector2) -> Vector2:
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
	image.fill(color.color)
	texture.update(image)

func _save() -> void:
	var path := SAVE_PATH + ".new.png"
	if image.save_png(path) != OK or DirAccess.rename_absolute(path, SAVE_PATH) != OK:
		status.text = "Не удалось сохранить окрас."
		return
	applied.emit(game_texture(image))
	status.text = "Окрас сохранён и применён к твоему коту."

func _pick(action: String) -> void:
	file_action = action
	dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE if action == "export" else FileDialog.FILE_MODE_OPEN_FILE
	if action == "export":
		dialog.current_file = "wanderpaws-coat.png"
	dialog.popup_centered_ratio(0.64)

func _file_selected(path: String) -> void:
	if file_action == "export":
		if not path.to_lower().ends_with(".png"):
			path += ".png"
		status.text = "Текстура экспортирована." if image.save_png(path) == OK else "Не удалось экспортировать текстуру."
		return
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() > 8 * 1024 * 1024:
		status.text = "Выбери PNG до 8 МБ."
		return
	var picture := Image.new()
	if picture.load_png_from_buffer(file.get_buffer(file.get_length())) != OK:
		status.text = "Не удалось открыть PNG."
		return
	reference.texture = ImageTexture.create_from_image(picture)
