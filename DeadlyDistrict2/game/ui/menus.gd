class_name Menus
extends CanvasLayer
## Меню: главное, пауза, настройки.

signal start_game
signal resume_game
signal quit_to_menu
signal quit_game

var root: Control
var screens := {}
var current := ""
var _back_to := "main"
var _rows := {}                     # ключ настройки -> элемент управления
var _preset: OptionButton
var _updating := false
var shade: ColorRect


func _ready() -> void:
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS
	root = Control.new()
	root.name = "Root"
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.theme = UiTheme.theme()
	add_child(root)
	shade = ColorRect.new()
	shade.color = Color(0.0, 0.0, 0.0, 0.42)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(shade)
	_main()
	_pause()
	_settings()
	Settings.changed.connect(_refresh)
	show_screen("")


func show_screen(name: String) -> void:
	current = name
	root.visible = name != ""
	for k: String in screens:
		(screens[k] as Control).visible = k == name
	if name != "":
		var first := (screens[name] as Control).find_next_valid_focus()
		if first != null:
			first.grab_focus.call_deferred()
	if name == "settings":
		_refresh()


func open_settings(back_to: String) -> void:
	_back_to = back_to
	show_screen("settings")


func _column(name: String, width: float, left: float) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.name = name
	panel.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	panel.position = Vector2(left, 0.0)
	panel.custom_minimum_size = Vector2(width, 0.0)
	root.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	panel.add_child(box)
	screens[name] = panel
	return box


func _title(box: VBoxContainer, big: String, small: String = "") -> void:
	var t := UiTheme.label(big, 76, Color.WHITE, UiTheme.font_title)
	box.add_child(t)
	if small != "":
		var s := UiTheme.label(small, 22, UiTheme.DIM)
		box.add_child(s)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 18)
	box.add_child(gap)


func _button(box: Container, text: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size = Vector2(0, 56)
	b.pressed.connect(action)
	box.add_child(b)
	return b


func _main() -> void:
	var box := _column("main", 600.0, 110.0)
	var logo := HBoxContainer.new()
	logo.add_theme_constant_override("separation", 18)
	logo.add_child(UiTheme.label("DEADLY DISTRICT", 74, Color.WHITE, UiTheme.font_title))
	logo.add_child(UiTheme.label("2", 74, UiTheme.ACCENT, UiTheme.font_title))
	box.add_child(logo)
	box.add_child(UiTheme.label("Гиблый район. Вторая часть — ранняя версия %s" % ProjectSettings.get_setting("application/config/version"), 20, UiTheme.DIM))
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 24)
	box.add_child(gap)
	_button(box, "Играть", func(): start_game.emit())
	_button(box, "Настройки", func(): open_settings("main"))
	_button(box, "Выход", func(): quit_game.emit())


func _pause() -> void:
	var box := _column("pause", 520.0, 110.0)
	_title(box, "ПАУЗА")
	_button(box, "Продолжить", func(): resume_game.emit())
	_button(box, "Настройки", func(): open_settings("pause"))
	_button(box, "В главное меню", func(): quit_to_menu.emit())
	_button(box, "Выход из игры", func(): quit_game.emit())


func _settings() -> void:
	var box := _column("settings", 980.0, 110.0)
	box.add_theme_constant_override("separation", 6)
	_title(box, "НАСТРОЙКИ")
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 640)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 4)
	scroll.add_child(list)

	_header(list, "Графика")
	_preset = _option(list, "Набор качества", Settings.PRESET_NAMES, func(i: int): if i < Settings.PRESET_CUSTOM: Settings.set_preset(i))
	_row_option(list, "render_scale", "Разрешение рендера", ["50 %", "67 %", "75 %", "85 %", "100 %"])
	_row_option(list, "aa", "Сглаживание", Settings.AA_NAMES)
	_row_option(list, "shadows", "Тени", Settings.LEVEL4)
	_row_option(list, "ssao", "Затенение в углах (SSAO)", ["Выкл", "Среднее", "Высокое"])
	_row_check(list, "ssil", "Отражённый свет вблизи (SSIL)")
	_row_check(list, "ssr", "Отражения на мокром и глянцевом (SSR)")
	_row_check(list, "sdfgi", "Глобальное освещение (SDFGI)")
	_row_check(list, "volfog", "Объёмный туман и лучи света")
	_row_check(list, "glow", "Свечение ярких мест")
	_row_option(list, "texture_filter", "Чёткость текстур вдали", Settings.LEVEL3)
	_row_option(list, "draw_distance", "Дальность прорисовки", Settings.DIST_NAMES)
	_row_option(list, "lights", "Свет фонарей", ["Мало", "Средне", "Много"])

	_header(list, "Кадры и экран")
	var fps_names: Array[String] = []
	for n in Settings.FPS_LIMITS:
		fps_names.append("%d кадров/с" % n)
	_rows["fps_limit"] = _option(list, "Ограничение частоты кадров", fps_names, func(i: int): Settings.set_value("fps_limit", Settings.FPS_LIMITS[i]))
	_row_check(list, "show_fps", "Показывать частоту кадров")
	_row_check(list, "vsync", "Вертикальная синхронизация")
	_rows["window_mode"] = _option(list, "Режим экрана", Settings.WINDOW_NAMES, func(i: int):
		Settings.set_value("window_mode", i)
		Settings.apply_window())

	_header(list, "Управление и звук")
	_row_slider(list, "mouse_sens", "Чувствительность мыши", 0.3, 2.5)
	_row_check(list, "invert_y", "Перевернуть мышь по вертикали")
	_row_slider(list, "volume", "Громкость", 0.0, 1.0)

	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 10)
	box.add_child(gap)
	_button(box, "Назад", func():
		Settings.save_file()
		show_screen(_back_to))


func _header(list: VBoxContainer, text: String) -> void:
	var l := UiTheme.label(text.to_upper(), 22, UiTheme.ACCENT, UiTheme.font_bold)
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_top", 14)
	m.add_theme_constant_override("margin_bottom", 2)
	m.add_child(l)
	list.add_child(m)


func _row(list: VBoxContainer, text: String, control: Control) -> void:
	var h := HBoxContainer.new()
	var l := UiTheme.label(text, 24)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(l)
	control.custom_minimum_size = Vector2(330, 44)
	h.add_child(control)
	list.add_child(h)


func _option(list: VBoxContainer, text: String, names: Array[String], on_pick: Callable) -> OptionButton:
	var ob := OptionButton.new()
	for n in names:
		ob.add_item(n)
	ob.item_selected.connect(func(i: int):
		if not _updating:
			on_pick.call(i))
	_row(list, text, ob)
	return ob


func _row_option(list: VBoxContainer, key: String, text: String, names: Array[String]) -> void:
	_rows[key] = _option(list, text, names, func(i: int): Settings.set_value(key, i))


func _row_check(list: VBoxContainer, key: String, text: String) -> void:
	var cb := CheckButton.new()
	cb.toggled.connect(func(on: bool):
		if not _updating:
			Settings.set_value(key, on))
	_row(list, text, cb)
	_rows[key] = cb


func _row_slider(list: VBoxContainer, key: String, text: String, lo: float, hi: float) -> void:
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = 0.05
	s.value_changed.connect(func(v: float):
		if not _updating:
			Settings.set_value(key, v))
	_row(list, text, s)
	_rows[key] = s


func _refresh() -> void:
	_updating = true
	_preset.select(int(Settings.get_value("gfx_preset")))
	for key: String in _rows:
		var c: Control = _rows[key]
		var v: Variant = Settings.get_value(key)
		if key == "fps_limit":
			(c as OptionButton).select(maxi(0, Settings.FPS_LIMITS.find(int(v))))
		elif c is OptionButton:
			(c as OptionButton).select(int(v))
		elif c is CheckButton:
			(c as CheckButton).set_pressed_no_signal(bool(v))
		elif c is HSlider:
			(c as HSlider).set_value_no_signal(float(v))
	_updating = false
