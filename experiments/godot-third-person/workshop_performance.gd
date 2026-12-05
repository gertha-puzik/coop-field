extends RefCounted

var panel := VBoxContainer.new()
var summary := Label.new()
var runtime := PanelContainer.new()
var hud := Label.new()
var optimization := CheckButton.new()
var overlay := CheckButton.new()
var editor: CanvasLayer
var elapsed := 0.5

func build(host: CanvasLayer, inspector: Control) -> void:
	editor = host
	inspector.add_child(panel)
	panel.hide()
	var title := Label.new()
	title.text = "Производительность"
	panel.add_child(title)
	panel.add_child(summary)
	summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	optimization.text = "Оптимизация карты"
	optimization.button_pressed = true
	panel.add_child(optimization)
	overlay.text = "Показатели в режиме игрока"
	overlay.button_pressed = true
	panel.add_child(overlay)
	editor._button(panel, "Тестировать", func() -> void: editor.set_editing(false))
	var hint := Label.new()
	hint.text = "Сравните один маршрут с оптимизацией и без неё. Счётчики рендера относятся ко всему кадру."
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	panel.add_child(hint)
	editor.add_child(runtime)
	runtime.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	runtime.offset_left = 14.0
	runtime.offset_top = 16.0
	runtime.mouse_filter = Control.MOUSE_FILTER_IGNORE
	runtime.add_theme_stylebox_override("panel", preload("res://olive_theme.gd").box(Color("#242719e8"), Color("#95865a"), 10, 12))
	runtime.add_child(hud)
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	runtime.hide()

func tick(delta: float, in_player_mode: bool) -> void:
	runtime.visible = in_player_mode and overlay.button_pressed and panel.visible
	if (not editor.active or not panel.visible) and not runtime.visible:
		return
	elapsed += delta
	if elapsed < 0.5 or not is_instance_valid(editor.terrain):
		return
	elapsed = 0.0
	var terrain: Node3D = editor.terrain
	var bodies := 0
	for body: StaticBody3D in terrain.find_children("*", "StaticBody3D", true, false):
		if (body.collision_layer & 33) != 0:
			bodies += 1
	var viewport := editor.get_viewport()
	var triangles := viewport.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME)
	var draws := viewport.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME)
	var chunks: RefCounted = terrain.scatter_chunks
	var ground_active := 0
	for chunk in terrain.ground_chunks:
		ground_active += int(chunk.body.is_inside_tree())
	var reading := "%d FPS\nОбъекты карты  %d\nТреугольники кадра  %d\nВызовы отрисовки  %d\nФизические тела карты  %d\nКоллизии рельефа  %d / %d\nЧанки декора  %d / %d\nMultiMesh  %d · экземпляров  %d" % [
		Engine.get_frames_per_second(), editor.layout.objects.size(), triangles, draws, bodies,
		ground_active, terrain.ground_chunks.size(), chunks.loaded.size(), chunks.records.size(), chunks.batch_count, chunks.instance_count]
	summary.text = reading
	hud.text = reading
