class_name HumanVisual
extends Node3D
## Человек: модель со скелетом и анимации (набор Universal Animation Library, CC0).
## Модель смотрит вдоль +Z; поворот «лицом по ходу» задаёт владелец через rotation.y.

const SCENE := "res://assets/models/human/ual.gltf"

var model: Node3D
var anim: AnimationPlayer
var skeleton: Skeleton3D
var current := ""


func _ready() -> void:
	var ps: PackedScene = load(SCENE)
	if ps == null:
		return
	model = ps.instantiate()
	add_child(model)
	anim = model.find_child("AnimationPlayer", true, false) as AnimationPlayer
	skeleton = model.find_child("Skeleton3D", true, false) as Skeleton3D
	var mesh := model.find_child("Mannequin", true, false) as MeshInstance3D
	if mesh != null:
		# манекен в спокойных тонах: тёмная «куртка», суставы темнее
		var main := StandardMaterial3D.new()
		main.albedo_color = Color(0.2, 0.22, 0.25)
		main.roughness = 0.75
		var joints := StandardMaterial3D.new()
		joints.albedo_color = Color(0.07, 0.07, 0.08)
		joints.roughness = 0.5
		mesh.set_surface_override_material(0, main)
		if mesh.mesh.get_surface_count() > 1:
			mesh.set_surface_override_material(1, joints)
	play("Idle", 0.0)


func play(name: String, blend: float = 0.2, speed: float = 1.0) -> void:
	if anim == null or not anim.has_animation(name):
		return
	if current != name:
		current = name
		anim.play(name, blend)
	anim.speed_scale = speed


func locomotion(speed: float, on_floor: bool) -> void:
	## Подобрать анимацию под скорость (м/с).
	if not on_floor:
		play("Jump", 0.15)
	elif speed < 0.25:
		play("Idle", 0.25)
	elif speed < 2.7:
		play("Walk", 0.2, clampf(speed / 1.39, 0.6, 1.7))
	elif speed < 5.4:
		play("Jog_Fwd", 0.2, clampf(speed / 2.75, 0.8, 1.8))
	else:
		play("Sprint", 0.2, clampf(speed / 2.75, 0.85, 2.2))
