extends PanelContainer

const Olive := preload("res://olive_theme.gd")
var channel := "global"
var logs := {"global": [], "near": []}
var seen := {}
var log := RichTextLabel.new()
var message := LineEdit.new()
var tabs := {}
var resize_start := Vector2.ZERO
var resize_size := Vector2.ZERO
var resizing := false

func build(send: Callable) -> void:
	theme = Olive.create()
	add_theme_stylebox_override("panel", Olive.box(Color("#292c1aef"), Color("#a89154"), 16, 9))
	set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	offset_left = 18
	offset_right = 427
	offset_top = -240
	offset_bottom = -18
	var box := VBoxContainer.new()
	add_child(box)
	var bar := HBoxContainer.new()
	box.add_child(bar)
	for pair in [["global", "Глобал"], ["near", "Рядом"]]:
		var toggle := Button.new()
		toggle.toggle_mode = true
		toggle.focus_mode = Control.FOCUS_NONE
		toggle.text = pair[1]
		toggle.pressed.connect(_select.bind(pair[0]))
		bar.add_child(toggle)
		tabs[pair[0]] = toggle
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(spacer)
	var grip := Button.new()
	grip.text = "↗"
	grip.focus_mode = Control.FOCUS_NONE
	grip.tooltip_text = "Потяни, чтобы изменить размер чата"
	grip.mouse_default_cursor_shape = Control.CURSOR_FDIAGSIZE
	grip.gui_input.connect(_resize_chat)
	bar.add_child(grip)
	log.scroll_following = true
	log.size_flags_vertical = Control.SIZE_EXPAND_FILL
	log.custom_minimum_size.y = 75
	box.add_child(log)
	var row := HBoxContainer.new()
	box.add_child(row)
	message.placeholder_text = "Введите сообщение…"
	message.max_length = 300
	message.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(message)
	var button := Button.new()
	button.text = "➤"
	button.tooltip_text = "Отправить сообщение"
	button.pressed.connect(func() -> void: send.call(message.text))
	row.add_child(button)
	message.text_submitted.connect(send)
	_select(channel)

func _select(value: String) -> void:
	channel = value
	for key in tabs:
		tabs[key].set_pressed_no_signal(key == value)
	_render()

func append(row: Dictionary, known_login := "") -> void:
	var key := "global" if row.get("channel") == "global" else "near"
	var identity := "%s:%s:%s" % [key, "" if key == "global" else str(row.get("room", "")), str(row.get("seq", ""))]
	if row.has("seq") and seen.has(identity):
		return
	seen[identity] = true
	if seen.size() > 300:
		seen.erase(seen.keys()[0])
	var nickname := str(row.get("login", "")).strip_edges()
	var account := str(row.get("accountLogin", known_login)).strip_edges()
	var author := nickname if account.is_empty() else account
	if not account.is_empty() and not nickname.is_empty():
		author = "%s - %s" % [account, nickname]
	var clock := ""
	if row.has("ts"):
		var seconds := int(row.ts) / 1000.0
		var local := Time.get_datetime_dict_from_unix_time(int(seconds) + int(Time.get_time_zone_from_system().bias) * 60)
		clock = "[%02d:%02d] " % [local.hour, local.minute]
	append_line("%s%s: %s" % [clock, author, row.get("text", "")], key)

func append_line(line: String, target := "") -> void:
	var key := channel if target.is_empty() else target
	logs[key].append(line)
	if logs[key].size() > 60:
		logs[key].pop_front()
	if key == channel:
		_render()

func reset() -> void:
	for key in logs:
		logs[key].clear()
	seen.clear()
	message.clear()
	message.release_focus()
	_render()

func _render() -> void:
	log.text = "Пока нет сообщений…" if logs[channel].is_empty() else "\n".join(logs[channel])

func _resize_chat(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		resizing = event.pressed
		resize_start = get_global_mouse_position()
		resize_size = size
	elif event is InputEventMouseMotion and resizing:
		if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			resizing = false
			return
		var delta := get_global_mouse_position() - resize_start
		var viewport_size := get_viewport_rect().size
		offset_right = offset_left + clampf(resize_size.x + delta.x, 305.0, maxf(305.0, viewport_size.x * 0.46))
		offset_top = offset_bottom - clampf(resize_size.y - delta.y, 176.0, maxf(176.0, viewport_size.y * 0.6))
