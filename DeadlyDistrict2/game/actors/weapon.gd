class_name Weapon
extends Node3D
## Пистолет: модель в руке (как он привязан — см. Human.give_gun), выстрел «лучом»,
## вспышка у дульного среза, затвор отдаёт назад.  Ствол модели смотрит вдоль +Z.

const MODEL := "res://assets/models/weapons/pistol/pistol.glb"
const RANGE := 90.0

var ammo := 12
var reserve := 36

var _slide: Node3D
var _slide_base := Vector3.ZERO
var _flash: OmniLight3D


func _ready() -> void:
	var ps: PackedScene = load(MODEL)
	var model: Node3D = ps.instantiate()
	add_child(model)
	_slide = model.find_child("service_pistol_slide_a", true, false) as Node3D
	if _slide != null:
		_slide_base = _slide.position
	_flash = OmniLight3D.new()
	_flash.light_color = Color(1.0, 0.82, 0.45)
	_flash.omni_range = 4.5
	_flash.shadow_enabled = false
	_flash.light_energy = 0.0
	add_child(_flash)


func muzzle() -> Vector3:
	return to_global(Vector3(0.0, 0.058, 0.185))


func kick() -> void:
	## Выстрел: затвор назад, вспышка; всё гаснет за десятую долю секунды.
	_flash.light_energy = 6.0
	var tw := create_tween()
	tw.tween_property(_flash, "light_energy", 0.0, 0.07)
	if _slide != null:
		_slide.position = _slide_base + Vector3(0.0, 0.0, -0.042)
		var t2 := create_tween()
		t2.tween_property(_slide, "position", _slide_base, 0.1)


static func tracer(from: Vector3, to: Vector3) -> void:
	## Тонкий трассер: линия от дула до места попадания, тает за 70 мс.
	var im := ImmediateMesh.new()
	im.surface_begin(Mesh.PRIMITIVE_LINES)
	im.surface_add_vertex(from)
	im.surface_add_vertex(to)
	im.surface_end()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(1.0, 0.9, 0.55, 0.8)
	var mi := MeshInstance3D.new()
	mi.mesh = im
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.current_scene == null:
		return
	tree.current_scene.add_child(mi)
	var tw := mi.create_tween()
	tw.tween_property(mat, "albedo_color:a", 0.0, 0.07)
	tw.tween_callback(mi.queue_free)


static func impact(pos: Vector3) -> void:
	## Вспышка в месте попадания (по стене, машине, прохожему).
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.8, 0.5)
	light.omni_range = 2.5
	light.shadow_enabled = false
	light.light_energy = 2.2
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.current_scene == null:
		return
	tree.current_scene.add_child(light)
	light.global_position = pos + Vector3(0.0, 0.03, 0.0)
	var tw := light.create_tween()
	tw.tween_property(light, "light_energy", 0.0, 0.09)
	tw.tween_callback(light.queue_free)
