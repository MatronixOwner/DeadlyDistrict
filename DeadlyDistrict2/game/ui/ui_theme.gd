class_name UiTheme
extends RefCounted
## Оформление меню и экрана: шрифты, цвета, кнопки.

const ACCENT := Color(0.95, 0.71, 0.2)
const TEXT := Color(0.93, 0.93, 0.92)
const DIM := Color(0.62, 0.64, 0.68)
const PANEL := Color(0.05, 0.055, 0.07, 0.88)

static var _theme: Theme
static var font_regular: FontFile
static var font_bold: FontFile
static var font_title: FontFile


static func _font(path: String) -> FontFile:
	if ResourceLoader.exists(path):
		return load(path)
	return null


static func theme() -> Theme:
	if _theme != null:
		return _theme
	font_regular = _font("res://assets/fonts/Inter-Medium.ttf")
	font_bold = _font("res://assets/fonts/Inter-Bold.ttf")
	font_title = _font("res://assets/fonts/Oswald-Bold.ttf")
	var t := Theme.new()
	if font_regular != null:
		t.default_font = font_regular
	t.default_font_size = 26
	for cls: String in ["Button", "OptionButton", "CheckButton"]:
		t.set_color("font_color", cls, TEXT)
		t.set_color("font_hover_color", cls, Color.WHITE)
		t.set_color("font_focus_color", cls, Color.WHITE)
		t.set_color("font_pressed_color", cls, ACCENT)
		t.set_color("font_disabled_color", cls, DIM)
		t.set_stylebox("normal", cls, _box(Color(1, 1, 1, 0.04)))
		t.set_stylebox("hover", cls, _box(Color(1, 1, 1, 0.12)))
		t.set_stylebox("pressed", cls, _box(Color(1, 1, 1, 0.18)))
		t.set_stylebox("focus", cls, _box(Color(ACCENT, 0.22), ACCENT))
		t.set_stylebox("disabled", cls, _box(Color(1, 1, 1, 0.02)))
	t.set_color("font_color", "Label", TEXT)
	t.set_stylebox("panel", "PanelContainer", _box(PANEL, Color(1, 1, 1, 0.06), 14, 28))
	t.set_stylebox("panel", "PopupMenu", _box(Color(0.07, 0.075, 0.09, 0.98), Color(1, 1, 1, 0.1), 8, 8))
	t.set_color("font_color", "PopupMenu", TEXT)
	t.set_color("font_hover_color", "PopupMenu", ACCENT)
	t.set_font_size("font_size", "PopupMenu", 24)
	_theme = t
	return t


static func _box(bg: Color, border: Color = Color(0, 0, 0, 0), radius: int = 8, margin: int = 12) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(radius)
	s.content_margin_left = margin + 6
	s.content_margin_right = margin + 6
	s.content_margin_top = margin * 0.6
	s.content_margin_bottom = margin * 0.6
	if border.a > 0.0:
		s.border_color = border
		s.set_border_width_all(2)
	return s


static func label(text: String, size: int = 26, color: Color = TEXT, font: FontFile = null) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if font != null:
		l.add_theme_font_override("font", font)
	return l
