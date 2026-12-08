extends Node3D

const PlayerStats = preload("res://player_stats.gd")
const PlayerStatsHud = preload("res://player_stats_hud.gd")
const WaterRules = preload("res://water_rules.gd")
const Player = preload("res://player.gd")
const PauseMenu = preload("res://pause_menu.gd")
const Atmosphere = preload("res://atmosphere.gd")

const Valley = preload("res://valley.gd")
const Room = preload("res://room.gd")
const EntryMenu = preload("res://entry_menu.gd")
const Workshop = preload("res://workshop.gd")
const WeatherHud = preload("res://weather_hud.gd")

@export var player_model: PackedScene

const Footprints := preload("res://footprints.gd")
var footprints := Footprints.new()
var water_reflection := preload("res://water_reflection.gd").new()
var terrain: Node3D
var stream_elapsed := 0.0
var zone_wind := AudioStreamPlayer.new()
var player_stats := PlayerStats.new()
var fireflies := preload("res://firefly_swarm.gd").new()
var status := preload("res://status_effects.gd").new()
var exposure_clock := 0.0
var local_wetness := 0.0
var storm_comfort_time := 0.0
var stats_hud := PlayerStatsHud.new()
var water_rules := WaterRules.new()
var player := Player.new()
var atmosphere := Atmosphere.new()
var room := Room.new()
var workshop := Workshop.new()
var entry_menu := EntryMenu.new()
var joining_location := false
var pending_location := 1
var last_online_location := 1
var returning_to_server := false
var test_badge := PanelContainer.new()
var pause_menu := PauseMenu.new()
var in_workshop := false
var workshop_spawn := Vector3.ZERO
var location := Label.new()
var hud := PanelContainer.new()
var weather_hud := WeatherHud.new()

func _ready() -> void:
	add_child(water_reflection)
	add_child(fireflies)
	for action in [&"ui_accept", &"ui_select"]:
		for binding in InputMap.action_get_events(action):
			if binding is InputEventKey and KEY_SPACE in [binding.keycode, binding.physical_keycode]:
				InputMap.action_erase_event(action, binding)
	add_child(footprints)
	player.footprints = footprints
	add_child(zone_wind)
	zone_wind.stream = preload("res://assets/workshop-wind.wav")
	zone_wind.volume_db = -60.0
	get_window().title = "Wanderpaws"
	Input.set_custom_mouse_cursor(preload("res://assets/paw-cursor.svg"), Input.CURSOR_ARROW, Vector2(10, 12))
	Input.set_custom_mouse_cursor(preload("res://assets/paw-cursor.svg"), Input.CURSOR_POINTING_HAND, Vector2(10, 12))
	add_child(water_rules)
	water_rules.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(player_stats)
	player.stats = player_stats
	player.water_rules = water_rules
	player.name = "CatPlayer"
	player.player_model = player_model
	player.spawn_yaw = PI
	add_child(player)
	atmosphere.name = "Atmosphere"
	atmosphere.player = player
	add_child(atmosphere)
	_hud(atmosphere.label)
	var weather_layer := CanvasLayer.new()
	weather_layer.layer = 2
	add_child(weather_layer)
	weather_hud.atmosphere = atmosphere
	weather_layer.add_child(weather_hud)
	_build_test_badge(weather_layer)
	stats_hud.stats = player_stats
	stats_hud.status = status
	stats_hud.room = room
	var stats_layer := CanvasLayer.new()
	stats_layer.layer = 12
	add_child(stats_layer)
	stats_layer.add_child(stats_hud)
	room.name = "Room"
	room.player = player
	room.workshop = workshop
	room.atmosphere = atmosphere
	room.map_received.connect(_online)
	add_child(room)
	room.inventory.opened_changed.connect(func(open: bool) -> void: weather_layer.visible = not open)
	workshop.layout_changed.connect(_rebuild_workshop)
	workshop.environment_changed.connect(_apply_workshop_environment)
	workshop.weather_test.connect(func(lightning: bool) -> void:
		if workshop.active:
			if lightning: atmosphere.preview_lightning()
			else: atmosphere.preview_gust())
	workshop.editing_changed.connect(_editing_changed)
	workshop.server_return_requested.connect(_return_to_server)
	add_child(workshop)
	_show_offline_valley()
	pause_menu.player = player
	pause_menu.room = room
	pause_menu.stats_hud = stats_hud
	pause_menu.atmosphere = atmosphere
	pause_menu.center_requested.connect(_teleport_center)
	pause_menu.workshop = workshop
	pause_menu.workshop_requested.connect(func() -> void: _enter_location(1))
	pause_menu.editor_requested.connect(_open_editor)
	pause_menu.server_return_requested.connect(_return_to_server)
	pause_menu.entry_requested.connect(_show_entry)
	pause_menu.valley_requested.connect(func() -> void: _enter_location(0))
	pause_menu.main_visibility_changed.connect(func(open: bool) -> void: hud.visible = open)
	add_child(pause_menu)
	pause_menu.overlay.visibility_changed.connect(func() -> void:
		var alpha := 0.0 if pause_menu.overlay.visible and not pause_menu.entry_active else 1.0
		weather_hud.modulate.a = alpha)
	add_child(entry_menu)
	entry_menu.enter_requested.connect(_enter_location)
	entry_menu.cancel_requested.connect(_cancel_location)
	room.location_menu_requested.connect(_show_entry)
	room.connection_status.connect(func(message: String, pending: bool) -> void:
		if joining_location:
			entry_menu.set_connection(message, pending))
	room.connection_interrupted.connect(func() -> void:
		joining_location = true
		_show_entry()
		entry_menu._select(pending_location))
	room.joined.connect(func() -> void:
		last_online_location = 1 if room.session.room_code == Room.Session.SANCTUARY_ROOM else 0
		if joining_location:
			_hide_entry()
			room._update_input())
	entry_menu.editor_requested.connect(func() -> void:
		_hide_entry()
		_open_editor())
	entry_menu.settings_requested.connect(pause_menu.open_entry_settings)
	entry_menu.coat_requested.connect(pause_menu._open_coat)
	pause_menu.coat_editor.closed.connect(func() -> void:
		if entry_menu.visible:
			entry_menu.refresh_character(player.cat_visual))
	_show_entry()

func _show_entry() -> void:
	stats_hud.set_details_open(false)
	stats_hud.hide()
	test_badge.hide()
	pause_menu.overlay.hide()
	pause_menu.entry_active = true
	entry_menu.set_open(true)
	entry_menu.refresh_character(player.cat_visual)
	player.jump_requested = false
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _hide_entry() -> void:
	pause_menu.overlay.hide()
	joining_location = false
	entry_menu.set_connection("", false)
	entry_menu.set_open(false)
	pause_menu.entry_active = false
	room.menu_open = false
	get_tree().paused = false
	_sync_test_controls()

func _enter_location(selection: int) -> void:
	var code: String = Room.Session.SANCTUARY_ROOM if selection == 1 else Room.Session.VALLEY_ROOM
	if room.connected and room.session.room_code == code:
		_hide_entry()
		room._update_input()
		return
	pending_location = selection
	_show_entry()
	entry_menu._select(selection)
	joining_location = true
	entry_menu.set_connection("Подключение к Грибному святилищу…" if selection == 1 else "Подключение к Долине…", true)
	room._login(code)

func _cancel_location() -> void:
	joining_location = false
	room.session.disconnect_room()
	entry_menu.set_connection("", false)
	if in_workshop and not workshop.active:
		_hide_entry()
		_editing_changed(false)

func _return_to_server() -> void:
	if not in_workshop:
		return
	if workshop.active:
		returning_to_server = true
		workshop.set_editing(false)
		returning_to_server = false
	_enter_location(last_online_location)

func _open_editor() -> void:
	room.leave_room()
	in_workshop = true
	_rebuild_workshop(workshop.layout)
	workshop.set_editing(true)

func _exit_tree() -> void:
	Input.set_custom_mouse_cursor(null, Input.CURSOR_ARROW)
	Input.set_custom_mouse_cursor(null, Input.CURSOR_POINTING_HAND)

func _replace_map(next: Node3D) -> void:
	footprints.reset()
	get_viewport().use_occlusion_culling = false
	if terrain:
		remove_child(terrain)
		terrain.queue_free()
	terrain = next
	add_child(terrain)
	player.water_map = terrain as Valley

func _show_offline_valley() -> void:
	atmosphere.set_workshop_style({})
	in_workshop = false
	_sync_test_controls()
	var valley := Valley.new()
	_replace_map(valley)
	player.spawn_yaw = PI
	player.terrain_step = Valley.LIFT
	player.relocate(valley.build(), true)
	room.terrain = valley
	location.text = "Долина · офлайн"
	weather_hud.set_place("Долина")

func _online(map: Dictionary, caption: String) -> void:
	player.camera.make_current()
	var sanctuary: bool = map.get("sanctuary", false)
	atmosphere.set_workshop_style(map.get("environment", {}) if sanctuary else {})
	in_workshop = false
	_sync_test_controls()
	var valley := Valley.new()
	_replace_map(valley)
	valley.decorative_assets = sanctuary
	valley.stream_scatter = sanctuary
	player.terrain_step = Valley.LIFT
	player.relocate(valley.build(map), false)
	room.terrain = valley
	location.text = caption + " · онлайн"
	weather_hud.set_place(caption)

func _update_effects(delta: float) -> void:
	if not terrain is Valley or workshop.active or entry_menu.visible:
		return
	var point := Vector2(player.position.x, player.position.z) / Valley.CELL
	status.trail = player.is_on_floor() and player.water_depth == 0 and terrain.is_trail(point)
	status.shelter = player.sheltered
	var sand: bool = player.is_on_floor() and terrain.footprint_surface(point) == "sand"
	status.exposure = player.immersion
	status.weather_now = atmosphere.weather
	status.on_sand = sand
	var wind = atmosphere.wind
	var weather: int = atmosphere.weather
	var rain_cover := float(player.zone_effects.get("rain_cover", 0.0))
	var wind_cover := float(player.zone_effects.get("wind_cover", 0.0))
	status.drying_allowed = not status.shelter or bool(player.zone_effects.get("can_dry", true))
	var wet_weather: bool = weather == 2 and float(wind.rules.rainIntensity) > 0.0 or weather == 4 and float(wind.rules.stormRain) > 0.0
	status.storm_wet = float(wind.rules.stormWet) if weather == 4 else 1.0
	status.rain_exposure = (1.0 - rain_cover) if wet_weather else 0.0
	status.weather_comfort = float(wind.rules.stormComfort) * status.rain_exposure * 60.0 / float(wind.rules.stormComfortInterval) if weather == 4 else 0.0
	var motion := Vector2(player.velocity.x, player.velocity.z)
	var alignment := motion.normalized().dot(wind.breeze.normalized()) if motion.length_squared() > 0.09 else 0.0
	var limit := float(wind.rules.stormTailwind if weather == 4 else wind.rules.tailwind) if alignment >= 0.0 else float(wind.rules.stormHeadwind if weather == 4 else wind.rules.headwind)
	var peak := float(wind.rules.stormPeak if weather == 4 else wind.rules.windPeak)
	var relative_strength := clampf(wind.strength / maxf(0.001, peak), 0.0, 1.0)
	var wind_speed := alignment * relative_strength * (1.0 - wind_cover) * limit if weather in [3, 4] else 0.0
	status.apply_wind(wind_speed, float(wind.rules.windDry) * (1.0 - wind_cover) if weather == 3 else 0.0, delta)
	if room.connected:
		exposure_clock -= delta
		if exposure_clock <= 0.0:
			exposure_clock = 1.0
			room.session.send_event(Room.NATIVE_VIEW, {"type": "exposure", "immersion": player.immersion, "shelter": status.shelter, "sand": sand, "rainProtection": rain_cover, "canDry": status.drying_allowed, "windProtection": wind_cover})
		if player.immersion > 0.0 and status.rain_exposure <= 0.0:
			status.rain_source = false
		elif status.rain_exposure > 0.0:
			status.rain_source = true
		status.wet = room.online_wet
		status.nugget_until = room.nugget_until
	else:
		status.wet = local_wetness
		status.nugget_until = 0
		status.local_wet(delta, player.immersion, weather, sand, status.rain_exposure * status.storm_wet)
		if status.weather_comfort > 0.0:
			storm_comfort_time += delta * status.rain_exposure
			if storm_comfort_time >= float(wind.rules.stormComfortInterval):
				storm_comfort_time -= float(wind.rules.stormComfortInterval)
				player_stats.tick_zone(1.0, -float(wind.rules.stormComfort), 0.0)
		else:
			storm_comfort_time = 0.0
		local_wetness = status.wet
	player.status_speed = 1.0 + status.modifier() / 100.0
	player_stats.recovery_factor = 1.0 - status.stage() * float(status.rules.wetRecovery) / 100.0
	player_stats.comfort_penalty = status.stage() * float(status.rules.wetComfort)
	if player.cat_visual.has_method("set_wetness"):
		player.cat_visual.set_wetness(status.wet)

func _process(delta: float) -> void:
	workshop.performance_tools.tick(delta, in_workshop and not workshop.active and not pause_menu.overlay.visible and not entry_menu.visible)
	stream_elapsed += delta
	if not workshop.active and stream_elapsed >= 0.2 and terrain is Valley and terrain.stream_scatter:
		stream_elapsed = 0.0
		terrain.update_scatter_streaming(player.global_position)
	if terrain is Valley:
		if workshop.active:
			var camera: Camera3D = workshop.camera
			var pivot: Vector3 = workshop.orbit_center
			var center := get_viewport().get_visible_rect().size * 0.5
			var origin := camera.project_ray_origin(center)
			var ray := camera.project_ray_normal(center)
			if ray.y < -0.001:
				pivot = origin + ray * maxf(0.0, (pivot.y - origin.y) / ray.y)
			var distance := clampf(camera.size * 0.78, 34.0, 62.0) if camera.projection == Camera3D.PROJECTION_ORTHOGONAL else 34.0
			terrain.ground_grass.set_editor_view(Vector2(pivot.x, pivot.z), distance)
		water_reflection.update_water(terrain, player, get_viewport().get_camera_3d(), atmosphere.wind.precipitation > 0.025, workshop.active, delta, workshop.active or pause_menu.water_reflections.button_pressed, atmosphere.environment.ambient_light_energy, atmosphere.wind.precipitation, atmosphere.wind.breeze)
		terrain.ground_grass.update_contact(player.global_position, not workshop.active and player.is_on_floor() and not player.swimming, delta)
	fireflies.update_swarms(terrain if terrain is Valley else null, workshop.orbit_center if workshop.active else player.global_position, atmosphere.firefly_night, delta)
	var wind: float = atmosphere.wind.strength * (1.0 - float(player.zone_effects.get("weather_audio", 0.0)) * 0.85)
	if not workshop.active and terrain is Valley and (in_workshop or terrain.map.get("sanctuary", false)):
		wind = maxf(wind, maxf(float(terrain.map.get("environment", {}).get("wind_audio", 0.0)), float(player.zone_effects.get("sound", 0.0))))
	if wind > 0.025 and not zone_wind.playing:
		zone_wind.play()
	zone_wind.volume_db = lerpf(zone_wind.volume_db, lerpf(-60.0, -19.0, clampf(wind, 0.0, 1.0)), 1.0 - exp(-5.0 * delta))
	if wind <= 0.025 and zone_wind.playing and zone_wind.volume_db < -55.0:
		zone_wind.stop()
	_update_effects(delta)
	stats_hud.visible = not workshop.active and not pause_menu.coat_editor.active and not entry_menu.visible
	pause_menu.action_rail.visible = stats_hud.visible and not pause_menu.overlay.visible and not room.inventory.panel.visible and not stats_hud.details_page.visible
	pause_menu.inventory_shortcut.disabled = not room.connected

func _rebuild_workshop(layout: Dictionary) -> void:
	workshop.stage_three.invalidate_navigation()
	var valley := Valley.new()
	_replace_map(valley)
	valley.decorative_assets = true
	valley.staged_grass = true
	workshop_spawn = valley.build(layout)
	workshop.terrain = valley
	valley.set_zone_preview(workshop.active)
	atmosphere.set_workshop_style(layout.get("environment", {}))
	player.terrain_step = Valley.LIFT
	location.text = "Грибное святилище · локальный тест"
	weather_hud.set_place("Грибное святилище")

func _apply_workshop_environment(style: Dictionary, restart_clock: bool) -> void:
	atmosphere.set_workshop_style(style)
	if restart_clock:
		atmosphere.set_preview(int(style.get("phase", floori(atmosphere.clock / atmosphere.phase_duration))), int(style.get("weather", atmosphere.weather)))
	if terrain is Valley:
		terrain.apply_water_style(style)
		terrain.ground_grass.apply_style(style)

func _editing_changed(enabled: bool) -> void:
	if enabled:
		footprints.reset()
	weather_hud.visible = not enabled
	player.input_blocked = enabled
	player.set_physics_process(not enabled)
	room.set_process_unhandled_input(not enabled)
	room.set_process_input(not enabled)
	_sync_test_controls()
	if not enabled:
		player.camera.make_current()
		if terrain is Valley:
			terrain.ground_grass.set_editor_view(Vector2.INF, 0.0)
		if not returning_to_server:
			player.relocate(workshop_spawn, true)
	if returning_to_server:
		return
	if terrain is Valley and in_workshop:
		var optimized := not enabled and workshop.performance_tools.optimization.button_pressed
		terrain.set_scatter_streaming(optimized)
		get_viewport().use_occlusion_culling = optimized and not terrain.find_children("CliffOccluder", "OccluderInstance3D", true, false).is_empty()
		if not enabled:
			terrain.update_scatter_streaming(player.global_position)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if enabled else Input.MOUSE_MODE_CAPTURED

func _unhandled_key_input(event: InputEvent) -> void:
	if in_workshop and not workshop.active and event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_F8:
		workshop.set_editing(true)
		get_viewport().set_input_as_handled()

func _teleport_center() -> void:
	var point := Vector3(0, 0.05, 0)
	if terrain is Valley:
		var center := Vector2(terrain.cols, terrain.rows) * 0.5
		var nearest := INF
		for row in range(terrain.rows):
			for column in range(terrain.cols):
				var cell := Vector2(column + 0.5, row + 0.5)
				var distance := center.distance_squared_to(cell)
				if distance < nearest and terrain.supports(cell):
					nearest = distance
					point = terrain.position_at(cell)
	if terrain is Valley:
		terrain.update_scatter_streaming(point)
	player.relocate(point, true)

func _sync_test_controls() -> void:
	var testing := in_workshop and not workshop.active
	test_badge.visible = testing and not entry_menu.visible and not returning_to_server
	if is_instance_valid(pause_menu.return_server_button):
		pause_menu.return_server_button.visible = testing

func _build_test_badge(layer: CanvasLayer) -> void:
	var theme := preload("res://olive_theme.gd")
	layer.add_child(test_badge)
	test_badge.position = Vector2(18, 18)
	test_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	test_badge.add_theme_stylebox_override("panel", theme.box(Color("#323421ed"), theme.GOLD, 11, 10))
	var caption := Label.new()
	caption.text = "Тест карты · локальный режим"
	caption.add_theme_color_override("font_color", theme.GOLD)
	caption.add_theme_font_size_override("font_size", 17)
	caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	test_badge.add_child(caption)
	test_badge.hide()

func _hud(weather_label: Label) -> void:
	var overlay := CanvasLayer.new()
	overlay.layer = 11
	add_child(overlay)
	var panel := hud
	panel.hide()
	panel.position = Vector2(18, 18)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var background := StyleBoxFlat.new()
	background.bg_color = Color("#172922dd")
	background.set_corner_radius_all(12)
	background.content_margin_left = 16
	background.content_margin_right = 16
	background.content_margin_top = 12
	background.content_margin_bottom = 12
	panel.add_theme_stylebox_override("panel", background)
	overlay.add_child(panel)
	var text := Label.new()
	text.text = "WASD и Q/E/Z/X · Shift — бег · Пробел — прыжок\nМышь — обзор · Alt (удерж.) — курсор · R — сесть/встать · Home — к началу\nКолесо — масштаб · F3 — характеристики · T — навыки · Enter — чат · Esc — меню"
	text.add_theme_font_size_override("font_size", 16)
	var column := VBoxContainer.new()
	panel.add_child(column)
	column.add_child(location)
	column.add_child(text)
	column.add_child(weather_label)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
