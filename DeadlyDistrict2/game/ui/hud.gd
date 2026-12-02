class_name Hud
extends CanvasLayer
## Экран во время игры: часы, подсказка, скорость, счётчик кадров.

var fps: Label
var clock: Label
var hint: Label
var speed: Label
var place: Label
var ammo: Label
var cross: Control
var _fps_t := 0.0
var _hint_t := 0.0


func _ready() -> void:
	layer = 5
	var root := Control.new()
	root.name = "Root"
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = UiTheme.theme()
	add_child(root)
	fps = _corner(root, Control.PRESET_TOP_RIGHT, Vector2(-32, 24), 24, Color(0.6, 1.0, 0.6))
	fps.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	clock = _corner(root, Control.PRESET_BOTTOM_LEFT, Vector2(36, -84), 38, UiTheme.TEXT, UiTheme.font_title)
	clock.grow_vertical = Control.GROW_DIRECTION_BEGIN
	place = _corner(root, Control.PRESET_BOTTOM_LEFT, Vector2(36, -40), 22, UiTheme.DIM)
	place.grow_vertical = Control.GROW_DIRECTION_BEGIN
	speed = _corner(root, Control.PRESET_BOTTOM_RIGHT, Vector2(-36, -84), 44, UiTheme.TEXT, UiTheme.font_title)
	speed.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	speed.grow_vertical = Control.GROW_DIRECTION_BEGIN
	hint = _corner(root, Control.PRESET_CENTER_BOTTOM, Vector2(0, -150), 26, UiTheme.TEXT)
	hint.grow_horizontal = Control.GROW_DIRECTION_BOTH
	hint.grow_vertical = Control.GROW_DIRECTION_BEGIN
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ammo = _corner(root, Control.PRESET_BOTTOM_RIGHT, Vector2(-36, -136), 30, UiTheme.TEXT, UiTheme.font_title)
	ammo.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	ammo.grow_vertical = Control.GROW_DIRECTION_BEGIN
	ammo.visible = false
	cross = Control.new()
	cross.set_anchors_preset(Control.PRESET_FULL_RECT)
	cross.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cross.draw.connect(_draw_cross)
	root.add_child(cross)
	cross.visible = false
	root.resized.connect(cross.queue_redraw)


func _draw_cross() -> void:
	var c := cross.size * 0.5
	for dir: Vector2 in [Vector2.RIGHT, Vector2.LEFT, Vector2.DOWN, Vector2.UP]:
		cross.draw_line(c, c + dir * 13.0, Color(1.0, 1.0, 1.0, 0.9), 2.0)
	cross.draw_arc(c, 2.5, 0.0, TAU, 16, Color(1.0, 1.0, 1.0, 0.9), 2.0)


func set_gun(on: bool) -> void:
	cross.visible = on
	ammo.visible = on


func _corner(root: Control, preset: int, offset: Vector2, size: int, color: Color, font: FontFile = null) -> Label:
	var l := UiTheme.label("", size, color, font)
	l.set_anchors_preset(preset as Control.LayoutPreset)
	l.position = offset
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.75))
	l.add_theme_constant_override("shadow_offset_x", 2)
	l.add_theme_constant_override("shadow_offset_y", 2)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(l)
	return l


func _process(delta: float) -> void:
	_fps_t -= delta
	if _fps_t <= 0.0:
		_fps_t = 0.25
		fps.visible = bool(Settings.get_value("show_fps"))
		if fps.visible:
			fps.text = "%d кадр/с" % int(Engine.get_frames_per_second())
	if _hint_t > 0.0:
		_hint_t -= delta
		if _hint_t <= 0.0:
			hint.text = ""


func set_clock(text: String) -> void:
	clock.text = text


func set_place(text: String) -> void:
	place.text = text


func set_speed(kmh: float, shown: bool) -> void:
	speed.visible = shown
	if shown:
		speed.text = "%d км/ч" % int(round(kmh))


func set_ammo(in_mag: int, reserve: int) -> void:
	if ammo != null:
		ammo.text = "%d / %d" % [in_mag, reserve]


func show_hint(text: String, seconds: float = 0.0) -> void:
	hint.text = text
	_hint_t = seconds
