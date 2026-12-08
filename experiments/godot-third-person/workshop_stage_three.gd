extends RefCounted

const Physics := preload("res://workshop_physics.gd")
const Kit := preload("res://kit_catalog.gd")
const Rules := preload("res://water_rules.gd")
const Valley := preload("res://valley.gd")
const TEMPLATE_LIMIT := 2 * 1024 * 1024
const TEMPLATE_PATH := "user://workshop-compositions.json"
const SHAPES := ["По умолчанию", "Отключена", "Коробка", "Капсула", "Выпуклая", "Точная сетка"]

var editor: CanvasLayer
var model_controls := VBoxContainer.new()
var scope := OptionButton.new()
var collision := OptionButton.new()
var jump := CheckButton.new()
var shadow := CheckButton.new()
var shelter := CheckButton.new()
var rain_cover := SpinBox.new()
var wind_cover := SpinBox.new()
var audio_cover := SpinBox.new()
var can_dry := CheckButton.new()
var zone_controls := VBoxContainer.new()
var zone_kind := OptionButton.new()
var zone_effect_label: Label
var shelter_effects := VBoxContainer.new()
var shelter_energy := SpinBox.new()
var shelter_comfort := SpinBox.new()
var dimensions: Array[SpinBox] = []
var template_name := LineEdit.new()
var template_picker := OptionButton.new()
var templates := {}
var navigation_preview: MeshInstance3D
var navigation_region: NavigationRegion3D
var navigation_job := 0

func build(host: CanvasLayer, properties: VBoxContainer, panel: VBoxContainer) -> void:
	editor = host
	properties.add_child(model_controls)
	model_controls.hide()
	scope.add_item("У этого объекта")
	scope.add_item("У всех экземпляров модели")
	scope.item_selected.connect(func(_index: int) -> void: sync())
	model_controls.add_child(scope)
	var title := Label.new()
	title.text = "Коллизия"
	model_controls.add_child(title)
	for label in SHAPES:
		collision.add_item(label)
	model_controls.add_child(collision)
	for item in [[jump, "Можно запрыгнуть"], [shadow, "Отбрасывает тень"], [shelter, "Укрытие от дождя"]]:
		item[0].text = item[1]
		model_controls.add_child(item[0])
	editor._button(model_controls, "Применить физику", _save_profile)
	editor._button(model_controls, "Сбросить настройки физики", _reset_profile)

	panel.add_child(zone_controls)
	for label in Physics.ZONE_LABELS:
		zone_kind.add_item(label)
	zone_controls.add_child(zone_kind)
	zone_kind.item_selected.connect(func(_index: int) -> void:
		dimensions[3].set_value_no_signal(1.0)
		shelter_energy.set_value_no_signal(0.0)
		shelter_comfort.set_value_no_signal(0.0)
		_sync_zone_effects())
	for label in ["Ширина, м", "Высота, м", "Длина, м", "Сила эффекта"]:
		var spin := SpinBox.new()
		var effect := dimensions.size() == 3
		editor._number(zone_controls, label, spin, -3.0 if effect else 0.2, 3.0 if effect else 56.0, 0.1, 1.0 if effect else 3.0)
		dimensions.append(spin)
	zone_effect_label = zone_controls.get_child(dimensions[3].get_index() - 1)
	zone_controls.add_child(shelter_effects)
	editor._number(shelter_effects, "Энергия в покое, ед./с", shelter_energy, 0.0, 3.0, 0.1, 0.0)
	editor._number(shelter_effects, "Комфорт, п. п./с", shelter_comfort, -3.0, 3.0, 0.1, 0.0)
	editor._number(shelter_effects, "Защита от дождя, %", rain_cover, 0.0, 100.0, 1.0, 100.0)
	editor._number(shelter_effects, "Защита от ветра, %", wind_cover, 0.0, 100.0, 1.0, 100.0)
	editor._number(shelter_effects, "Приглушение непогоды, %", audio_cover, 0.0, 100.0, 1.0, 100.0)
	can_dry.text = "В укрытии можно высохнуть"
	can_dry.button_pressed = true
	shelter_effects.add_child(can_dry)
	_sync_zone_effects()
	editor._button(zone_controls, "Применить к выбранной зоне", _save_zone)
	zone_controls.hide()

	properties.add_child(HSeparator.new())
	template_name.placeholder_text = "Название шаблона"
	properties.add_child(template_name)
	properties.add_child(template_picker)
	editor._button(properties, "Сохранить выделение как шаблон", _save_template)
	editor._button(properties, "Поставить шаблон в центр обзора", _place_template)
	editor._button(panel, "Запечь и показать навигацию", bake_navigation)
	editor._button(panel, "Скрыть / показать навигацию", _toggle_navigation)
	var file := FileAccess.open(TEMPLATE_PATH, FileAccess.READ)
	if file and file.get_length() <= TEMPLATE_LIMIT:
		var loaded: Variant = JSON.parse_string(file.get_as_text())
		if loaded is Dictionary:
			templates = loaded
	_refresh_templates()

func _selected() -> Dictionary:
	return editor.layout.objects[editor.selected_index] if editor.selected_index >= 0 else {}

func _model(object: Dictionary) -> String:
	return str(object.get("model", Valley.DEFAULT_MODELS.get(object.get("kind"), object.get("kind", ""))))

func sync() -> void:
	var object := _selected()
	var volume: bool = object.get("kind") == "gameplay_zone"
	model_controls.visible = not object.is_empty() and not volume
	zone_controls.visible = volume or editor._tool() == editor.ZONE_TOOL
	if volume:
		var zone := Physics.clean_zone(object.zone)
		zone_kind.select(Physics.ZONES.find(zone.type))
		_sync_zone_effects()
		for i in dimensions.size():
			dimensions[i].set_value_no_signal(zone[["width", "height", "length", "strength"][i]])
		shelter_energy.set_value_no_signal(zone.get("energy_rate", 0.0))
		shelter_comfort.set_value_no_signal(zone.get("comfort_rate", 0.0))
		rain_cover.set_value_no_signal(float(zone.rain_cover) * 100.0 if zone.has("rain_cover") else 100.0)
		wind_cover.set_value_no_signal(float(zone.wind_cover) * 100.0 if zone.has("wind_cover") else 100.0)
		audio_cover.set_value_no_signal(float(zone.weather_audio) * 100.0 if zone.has("weather_audio") else 100.0)
		can_dry.set_pressed_no_signal(bool(zone.get("can_dry", true)))
	_sync_zone_effects()
	if not model_controls.visible:
		return
	var settings := Physics.profile(editor.layout, object if scope.selected == 0 else {}, _model(object))
	collision.select(Physics.COLLISIONS.find(settings.collision))
	jump.set_pressed_no_signal(settings.jump)
	shadow.set_pressed_no_signal(settings.shadow)
	shelter.set_pressed_no_signal(settings.shelter)

func _save_profile() -> void:
	_write_profile({"collision": Physics.COLLISIONS[collision.selected], "jump": jump.button_pressed,
		"shadow": shadow.button_pressed, "shelter": shelter.button_pressed})

func _reset_profile() -> void:
	_write_profile({})

func _write_profile(settings: Dictionary) -> void:
	var object := _selected()
	if object.is_empty() or object.get("kind") == "gameplay_zone":
		return
	editor._remember()
	if scope.selected == 0:
		object.physics = settings
	else:
		if not editor.layout.has("physics_models"):
			editor.layout.physics_models = {}
		editor.layout.physics_models[_model(object)] = settings
	editor._objects_edited()
	editor._select_primary(editor.selected_index)

func _sync_zone_effects() -> void:
	var kind: String = Physics.ZONES[zone_kind.selected]
	var labels := {"comfort": "Комфорт, п. п./с", "rest": "Энергия в покое, ед./с", "sound": "Интенсивность ветра", "camera": "Дистанция камеры (1 = +20%)"}
	zone_effect_label.text = labels.get(kind, "")
	zone_effect_label.visible = labels.has(kind)
	dimensions[3].visible = zone_effect_label.visible
	dimensions[3].min_value = 0.0 if kind in ["rest", "sound"] else -3.0
	shelter_effects.visible = kind == "shelter"

func zone_settings() -> Dictionary:
	var settings := {"type": Physics.ZONES[zone_kind.selected], "width": dimensions[0].value,
		"height": dimensions[1].value, "length": dimensions[2].value, "strength": dimensions[3].value}
	if settings.type == "shelter":
		settings.energy_rate = shelter_energy.value
		settings.comfort_rate = shelter_comfort.value
		settings.rain_cover = rain_cover.value / 100.0
		settings.wind_cover = wind_cover.value / 100.0
		settings.weather_audio = audio_cover.value / 100.0
		settings.can_dry = can_dry.button_pressed
	return settings

func add_zone(point: Vector2) -> void:
	if editor.layout.objects.size() >= editor.MAX_OBJECTS:
		return
	editor._remember()
	editor.layout.objects.append({"kind": "gameplay_zone", "x": point.x, "y": point.y,
		"c": floori(point.x), "r": floori(point.y), "zone": zone_settings()})
	editor._objects_edited()
	editor.mode.select(editor.mode.get_item_index(3))
	editor._select_object(editor.layout.objects.size() - 1)

func _save_zone() -> void:
	var object := _selected()
	if object.get("kind") != "gameplay_zone":
		return
	editor._remember()
	object.zone = zone_settings()
	editor._objects_edited()
	editor._select_primary(editor.selected_index)

func _refresh_templates(preferred := "") -> void:
	template_picker.clear()
	for title in templates:
		template_picker.add_item(title)
		if title == preferred:
			template_picker.select(template_picker.item_count - 1)

func _save_template() -> void:
	var caption := template_name.text.strip_edges().left(60)
	if caption.is_empty() or editor.selected_indices.is_empty():
		editor.note.text = "Выделите объекты и введите название шаблона."
		return
	var anchor := Vector3.ZERO
	var base_height := INF
	for index: int in editor.selected_indices:
		var position: Vector3 = editor.terrain.workshop_nodes[index].position
		anchor += position
		base_height = minf(base_height, position.y)
	anchor /= editor.selected_indices.size()
	anchor.y = base_height
	var entries := []
	for index: int in editor.selected_indices:
		var object: Dictionary = editor.layout.objects[index].duplicate(true)
		var offset: Vector3 = editor.terrain.workshop_nodes[index].position - anchor
		object.erase("editor_id")
		object.erase("group_id")
		object.erase("cliff_base")
		object.physics = Physics.profile(editor.layout, object, _model(object))
		entries.append({"object": object, "offset": [offset.x, offset.y, offset.z]})
	var next := templates.duplicate()
	next[caption] = entries
	var content := JSON.stringify(next)
	if content.to_utf8_buffer().size() > TEMPLATE_LIMIT:
		editor.note.text = "Достигнут предел библиотеки шаблонов."
		return
	var staged := TEMPLATE_PATH + ".new"
	var file := FileAccess.open(staged, FileAccess.WRITE)
	if file == null or not file.store_string(content):
		editor.note.text = "Не удалось записать шаблон."
		return
	file.close()
	if DirAccess.rename_absolute(staged, TEMPLATE_PATH) != OK:
		editor.note.text = "Не удалось сохранить шаблон."
		return
	templates = next
	_refresh_templates(caption)
	editor.note.text = "Шаблон сохранён: " + caption

func _place_template() -> void:
	if template_picker.selected < 0:
		return
	var entries: Variant = templates.get(template_picker.get_item_text(template_picker.selected))
	if not entries is Array or entries.is_empty() or editor.layout.objects.size() + entries.size() > editor.MAX_OBJECTS:
		return
	var center := Vector2(editor.orbit_center.x, editor.orbit_center.z) / Valley.CELL
	center = center.clamp(Vector2.ZERO, Vector2(editor._map_size()) - Vector2.ONE * 0.01)
	var at: Vector3 = editor.terrain.position_at(center)
	var group: String = editor._new_id() if entries.size() > 1 else ""
	var added: Array[Dictionary] = []
	for entry in entries:
		if not entry is Dictionary or not entry.get("object") is Dictionary or not entry.get("offset") is Array or entry.offset.size() != 3:
			return
		var offset := Vector3(float(entry.offset[0]), float(entry.offset[1]), float(entry.offset[2]))
		var point := center + Vector2(offset.x, offset.z) / Valley.CELL
		if not editor._valid_point(point.x, point.y) or not is_finite(offset.y):
			editor.note.text = "Шаблон не помещается в выбранной части карты."
			return
		var object: Dictionary = entry.object.duplicate(true)
		object.editor_id = editor._new_id()
		object.group_id = group
		object.world_y = clampf(at.y + offset.y, -64.0, 64.0)
		editor._set_object_point(object, point)
		added.append(object)
	editor._remember()
	var first: int = editor.layout.objects.size()
	editor.layout.objects.append_array(added)
	editor._objects_edited()
	editor._select_object(first)
	editor.note.text = "Шаблон размещён."

func invalidate_navigation() -> void:
	navigation_job += 1
	if is_instance_valid(navigation_region):
		navigation_region.queue_free()
	navigation_preview = null
	navigation_region = null

func _toggle_navigation() -> void:
	if is_instance_valid(navigation_preview):
		navigation_preview.visible = not navigation_preview.visible

func bake_navigation() -> void:
	if not is_instance_valid(editor.terrain):
		return
	invalidate_navigation()
	var mesh := NavigationMesh.new()
	mesh.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	mesh.geometry_collision_mask = Physics.PHYSICAL
	mesh.cell_size = 0.25
	mesh.cell_height = 0.25
	mesh.agent_radius = 0.5
	mesh.agent_height = 1.25
	mesh.agent_max_slope = 46.0
	mesh.agent_max_climb = 0.5
	var source := NavigationMeshSourceGeometryData3D.new()
	NavigationServer3D.parse_source_geometry_data(mesh, source, editor.terrain)
	_exclude_deep_water(source)
	var job := navigation_job
	editor.note.text = "Запекается навигационная сетка…"
	NavigationServer3D.bake_from_source_geometry_data_async(mesh, source, func() -> void:
		if job == navigation_job and is_instance_valid(editor) and is_instance_valid(editor.terrain):
			_show_navigation(mesh))

func _show_navigation(mesh: NavigationMesh) -> void:
	navigation_region = NavigationRegion3D.new()
	navigation_region.navigation_mesh = mesh
	editor.terrain.add_child(navigation_region)
	navigation_preview = MeshInstance3D.new()
	navigation_region.add_child(navigation_preview)
	var vertices := mesh.get_vertices()
	var visual := SurfaceTool.new()
	visual.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in mesh.get_polygon_count():
		var polygon := mesh.get_polygon(i)
		for j in range(1, polygon.size() - 1):
			for vertex: int in [polygon[0], polygon[j], polygon[j + 1]]:
				visual.add_vertex(vertices[vertex] + Vector3.UP * 0.045)
	if mesh.get_polygon_count() > 0:
		navigation_preview.mesh = visual.commit()
	var material := StandardMaterial3D.new()
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color(0.2, 0.82, 0.66, 0.46)
	navigation_preview.visible = editor.active
	navigation_preview.material_override = material
	navigation_preview.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	editor.note.text = "Навигационная сетка: %d полигонов." % mesh.get_polygon_count()

func _exclude_deep_water(source: NavigationMeshSourceGeometryData3D) -> void:
	var terrain: Valley = editor.terrain
	if terrain.water.is_empty() and terrain.water_detail.is_empty():
		return
	var size: Vector2i = editor._map_size() * Valley.SUBDIVISIONS
	var cell := Valley.CELL / Valley.SUBDIVISIONS
	var world := editor.get_parent()
	var threshold := int(world.water_rules.values.swimDepth) if "water_rules" in world else int(Rules.DEFAULTS.swimDepth)
	for z in size.y:
		var first := -1
		for x in size.x + 1:
			var deep := x < size.x and terrain.depth_at(Vector2(x + 0.5, z + 0.5) / Valley.SUBDIVISIONS) >= threshold
			if deep and first < 0:
				first = x
			elif not deep and first >= 0:
				var outline := PackedVector3Array([Vector3(first * cell, -64.0, z * cell), Vector3(x * cell, -64.0, z * cell),
					Vector3(x * cell, -64.0, (z + 1) * cell), Vector3(first * cell, -64.0, (z + 1) * cell)])
				source.add_projected_obstruction(outline, -64.0, 128.0, true)
				first = -1
