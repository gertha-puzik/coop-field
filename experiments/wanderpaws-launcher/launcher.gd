extends Control

const Account = preload("res://account.gd")
const Updates = preload("res://updates.gd")
const GOLD := Color("#dbc48d")
const INK := Color("#302718")
const REPO_URL := "https://github.com/gertha-puzik/coop-field"

var account := Account.new()
var account_page := VBoxContainer.new()
var account_badge := Label.new()
var updater := Updates.new()
var rows: Array = []
var select := OptionButton.new()
var news := RichTextLabel.new()
var game_name := Label.new()
var install_state := Label.new()
var progress := ProgressBar.new()
var button: Button
var refresh_button: Button
var active := false
var online := false
var page := ""
var content := VBoxContainer.new()
var nav := VBoxContainer.new()
var play_page := VBoxContainer.new()
var version_page := VBoxContainer.new()
var about_page := VBoxContainer.new()
var versions := VBoxContainer.new()
var heading_font: SystemFont

func _ready() -> void:
	get_window().min_size = Vector2i(960, 660)
	heading_font = SystemFont.new()
	heading_font.font_names = PackedStringArray(["Georgia", "DejaVu Serif", "Noto Serif"])
	_build()
	add_child(updater)
	add_child(account)
	account.restore()
	updater.catalogue_loaded.connect(_catalogue_ready)
	updater.activity.connect(_activity)
	updater.installation_finished.connect(_installation_done)
	var timer := Timer.new()
	add_child(timer)
	timer.timeout.connect(updater.refresh)
	timer.start(120)
	select.item_selected.connect(func(_index: int) -> void: _sync())
	button.pressed.connect(_play_or_install)
	_show_page("Игра")
	updater.refresh()

func _build() -> void:
	var bg := ColorRect.new()
	bg.color = Color("#222518")
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	var shell := PanelContainer.new()
	shell.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shell.offset_left = 13
	shell.offset_top = 13
	shell.offset_right = -13
	shell.offset_bottom = -13
	shell.add_theme_stylebox_override("panel", _box(Color("#292d1d"), Color("#9d8754"), 14, 12))
	add_child(shell)
	var layout := HBoxContainer.new()
	layout.add_theme_constant_override("separation", 17)
	shell.add_child(layout)
	var sidebar := _panel(Color("#26291a"), Color("#41452c"), 13, 14)
	sidebar.custom_minimum_size.x = 202
	layout.add_child(sidebar)
	var rail := VBoxContainer.new()
	rail.add_theme_constant_override("separation", 10)
	sidebar.add_child(rail)
	var logo := _label("✦\nWanderpaws", 25, GOLD, true)
	logo.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rail.add_child(logo)
	var subtitle := _label("ЛАУНЧЕР", 12, Color("#cbbd94"))
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rail.add_child(subtitle)
	var space := Control.new()
	space.custom_minimum_size.y = 22
	rail.add_child(space)
	rail.add_child(nav)
	nav.add_theme_constant_override("separation", 8)
	for title in ["Игра", "Версии", "Аккаунт", "О проекте"]:
		var item := _button(title, Color("#303521"), GOLD)
		item.alignment = HORIZONTAL_ALIGNMENT_LEFT
		item.pressed.connect(_show_page.bind(title))
		nav.add_child(item)
	var grow := Control.new()
	grow.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rail.add_child(grow)
	rail.add_child(account_badge)
	account_badge.text = "Без аккаунта"
	account_badge.add_theme_color_override("font_color", GOLD)
	var project_link := _button("Сайт Элизии ↗", Color("#303521"), GOLD)
	project_link.pressed.connect(func() -> void: OS.shell_open("https://phainonsmilk.ru/"))
	rail.add_child(project_link)

	layout.add_child(content)
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 12)
	for view in [play_page, version_page, about_page, account_page]:
		content.add_child(view)
		view.size_flags_vertical = Control.SIZE_EXPAND_FILL
		view.add_theme_constant_override("separation", 12)
	_build_play()
	_build_versions()
	_build_about()
	_build_account()
	_build_status()

func _animate_menu_art(art: AtlasTexture, clock: Timer) -> void:
	clock.timeout.connect(func() -> void:
		var current := floori(art.region.position.x / 220.0) + floori(art.region.position.y / 169.0) * 6
		var frame := (current + 1) % 29
		art.region.position = Vector2((frame % 6) * 220, floori(frame / 6.0) * 169))
	play_page.visibility_changed.connect(func() -> void:
		clock.paused = not play_page.is_visible_in_tree())

func _build_play() -> void:
	var hero := PanelContainer.new()
	hero.custom_minimum_size.y = 290
	hero.size_flags_vertical = Control.SIZE_EXPAND_FILL
	hero.clip_contents = true
	hero.add_theme_stylebox_override("panel", _box(Color("#49513a"), GOLD, 13, 0))
	play_page.add_child(hero)
	var art := TextureRect.new()
	var frame := AtlasTexture.new()
	frame.atlas = preload("res://assets/menu-animation.webp")
	frame.region = Rect2(0, 0, 220, 169)
	frame.filter_clip = true
	art.texture = frame
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hero.add_child(art)
	var clock := Timer.new()
	clock.wait_time = 0.1
	clock.autostart = true
	art.add_child(clock)
	_animate_menu_art(frame, clock)

	var cards := HBoxContainer.new()
	cards.add_theme_constant_override("separation", 12)
	play_page.add_child(cards)
	var version := _card(cards, "Версия игры")
	version.add_child(select)
	select.custom_minimum_size = Vector2(250, 44)
	_style_button(select, Color("#f3e8cd"), INK)
	version.add_child(game_name)
	game_name.add_theme_font_size_override("font_size", 14)
	game_name.add_theme_color_override("font_color", INK)
	game_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	refresh_button = _button("Проверить обновления", Color("#dfd1a8"), INK)
	refresh_button.pressed.connect(func() -> void:
		if not active:
			install_state.text = "Проверяем обновления…"
		updater.refresh())
	version.add_child(refresh_button)
	var notes := _card(cards, "О сборке")
	news.custom_minimum_size = Vector2(0, 99)
	news.add_theme_color_override("default_color", INK)
	news.add_theme_font_size_override("normal_font_size", 15)
	notes.add_child(news)

func _build_versions() -> void:
	var card := _panel(Color("#ebddbe"), Color("#bca16f"), 13, 17)
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	version_page.add_child(card)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	card.add_child(column)
	column.add_child(_label("Доступные версии", 28, INK, true))
	var list := ScrollContainer.new()
	list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(list)
	list.add_child(versions)
	versions.size_flags_horizontal = Control.SIZE_EXPAND_FILL

func _build_about() -> void:
	var card := _panel(Color("#ebddbe"), Color("#bca16f"), 13, 17)
	about_page.add_child(card)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	card.add_child(column)
	column.add_child(_label("Wanderpaws", 32, INK, true))
	var info := _label("Здесь можно установить пробную сборку Долины и переключиться на предыдущую версию. Игра хранится на этом компьютере.", 17, INK)
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(info)
	var link := _button("Релизы проекта ↗", Color("#dfd1a8"), INK)
	link.pressed.connect(func() -> void: OS.shell_open(REPO_URL + "/releases"))
	column.add_child(link)
	var publish := _button("Опубликовать сборку на GitHub ↗", Color("#dfd1a8"), INK)
	publish.pressed.connect(func() -> void: OS.shell_open(REPO_URL + "/releases/new"))
	column.add_child(publish)

func _build_account() -> void:
	var card := _card(account_page, "Аккаунт Wanderpaws")
	var login_input := LineEdit.new()
	login_input.placeholder_text = "Логин от браузерной игры"
	card.add_child(login_input)
	var password := LineEdit.new()
	password.placeholder_text = "Пароль"
	password.secret = true
	card.add_child(password)
	var enter := _button("Войти на этом устройстве", Color("#5e6138"), GOLD)
	var sign_out := _button("Выйти", Color("#303521"), GOLD)
	var message := Label.new()
	message.add_theme_color_override("font_color", INK)
	message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	card.add_child(enter)
	card.add_child(sign_out)
	card.add_child(message)
	sign_out.hide()
	enter.pressed.connect(func() -> void:
		if login_input.text.strip_edges().is_empty() or password.text.is_empty():
			message.text = "Введите логин и пароль."
			return
		account.login(login_input.text, password.text)
		password.clear())
	password.text_submitted.connect(func(_value: String) -> void: enter.pressed.emit())
	sign_out.pressed.connect(account.logout)
	account.changed.connect(func(name_text: String, text: String) -> void:
		message.text = text
		account_badge.text = "Без аккаунта" if name_text.is_empty() else name_text
		sign_out.visible = not name_text.is_empty()
		if not name_text.is_empty():
			login_input.text = name_text)

func _build_status() -> void:
	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", 12)
	content.add_child(bottom)
	var bar := _panel(Color("#333722"), Color("#877444"), 13, 13)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom.add_child(bar)
	var line := VBoxContainer.new()
	bar.add_child(line)
	install_state.text = "Загружаем список сборок…"
	install_state.add_theme_color_override("font_color", Color("#f0e8d0"))
	line.add_child(install_state)
	progress.custom_minimum_size.y = 9
	progress.show_percentage = false
	progress.max_value = 1
	progress.add_theme_stylebox_override("background", _box(Color("#53513a"), Color.TRANSPARENT, 5, 0))
	progress.add_theme_stylebox_override("fill", _box(Color("#c4ca82"), Color.TRANSPARENT, 5, 0))
	line.add_child(progress)
	button = _button("Установить", Color("#c4ca82"), Color("#293019"))
	button.custom_minimum_size = Vector2(188, 62)
	button.add_theme_font_size_override("font_size", 22)
	button.disabled = true
	bottom.add_child(button)

func _catalogue_ready(releases: Array, connected: bool) -> void:
	var old_tag := str(rows[select.selected].tag) if select.selected >= 0 and select.selected < rows.size() else ""
	# Keep an explicit selection, but advance automatically when following the latest release.
	var following_latest := select.selected <= 0
	online = connected
	rows = releases
	select.clear()
	var chosen := 0
	for i in range(rows.size()):
		select.add_item("v%s%s" % [rows[i].version, " · последняя" if i == 0 else ""])
		if not following_latest and rows[i].tag == old_tag:
			chosen = i
	if not rows.is_empty():
		select.select(chosen)
	_sync()

func _sync() -> void:
	button.disabled = active or rows.is_empty()
	select.disabled = active or rows.is_empty()
	for child in versions.get_children():
		versions.remove_child(child)
		child.queue_free()
	for i in range(rows.size()):
		var item := _button("v%s  ·  %s" % [rows[i].version, "Установлена" if updater.is_installed(rows[i]) else "Доступна"], Color("#f4e8cc"), INK)
		item.disabled = active
		item.pressed.connect(func() -> void:
			select.select(i)
			_sync()
			_show_page("Игра"))
		versions.add_child(item)
	if rows.is_empty():
		game_name.text = "Нет доступных версий."
		news.text = ""
		install_state.text = "Каталог пуст." if online else "Не удалось получить список сборок."
		return
	var row: Dictionary = rows[select.selected]
	var installed: bool = updater.is_installed(row)
	game_name.text = "%s · %.1f МБ" % ["Установлена" if installed else "Можно установить", row.size / 1048576.0]
	news.text = ("%s\n%s" % [row.date, row.notes]).strip_edges()
	button.text = "Играть" if installed else "Установить"
	if not active:
		progress.value = 1.0 if installed else 0.0
		install_state.text = ("Готово к запуску." if installed else "Выбрана версия v%s." % row.version) if online else "Офлайн · список из последней проверки."

func _play_or_install() -> void:
	if active or rows.is_empty():
		return
	var row: Dictionary = rows[select.selected]
	if OS.get_name() != "Windows":
		install_state.text = "Эта сборка игры предназначена для Windows x64."
		return
	if updater.is_installed(row):
		var exe: String = updater.install_folder(row).path_join(Updates.EXE_NAME)
		var pid := OS.create_process(ProjectSettings.globalize_path(exe), PackedStringArray())
		install_state.text = "Игра запущена." if pid > 0 else "Не удалось запустить игру."
	else:
		active = true
		_sync()
		updater.install(row)

func _activity(message: String, fraction: float) -> void:
	install_state.text = message
	progress.value = fraction

func _installation_done(error: String) -> void:
	active = false
	_sync()
	if not error.is_empty():
		install_state.text = error

func _show_page(title: String) -> void:
	page = title
	play_page.visible = title == "Игра"
	version_page.visible = title == "Версии"
	about_page.visible = title == "О проекте"
	account_page.visible = title == "Аккаунт"
	for child in nav.get_children():
		_style_button(child, Color("#5e6138") if child.text == page else Color("#303521"), GOLD)

func _card(parent: Control, name_text: String) -> VBoxContainer:
	var panel := _panel(Color("#ebddbe"), Color("#bca16f"), 13, 13)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	panel.add_child(column)
	column.add_child(_label(name_text, 22, INK, true))
	return column

func _panel(color: Color, border: Color, radius: int, margin: int) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _box(color, border, radius, margin))
	return panel

func _label(value: String, size: int, color: Color, serif := false) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_color_override("font_color", color)
	label.add_theme_font_size_override("font_size", size)
	if serif:
		label.add_theme_font_override("font", heading_font)
	return label

func _button(value: String, color: Color, text_color: Color) -> Button:
	var item := Button.new()
	item.text = value
	item.custom_minimum_size.y = 43
	_style_button(item, color, text_color)
	return item

func _style_button(item: Button, color: Color, text_color: Color) -> void:
	for state in ["normal", "hover", "pressed", "disabled"]:
		var fill := color
		match state:
			"hover": fill = color.lightened(0.1)
			"pressed": fill = color.darkened(0.1)
			"disabled": fill = color.lerp(Color("#777463"), 0.35)
		item.add_theme_stylebox_override(state, _box(fill, Color("#a08e5a"), 9, 9))
	item.add_theme_stylebox_override("focus", _box(Color.TRANSPARENT, Color("#b69c57"), 9, 0))
	for key in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_disabled_color"]:
		item.add_theme_color_override(key, text_color)
	item.add_theme_font_size_override("font_size", 16)

func _box(fill: Color, border: Color, radius: int, margin: int) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = border
	box.set_border_width_all(1)
	box.set_corner_radius_all(radius)
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		box.set_content_margin(side, margin)
	return box
