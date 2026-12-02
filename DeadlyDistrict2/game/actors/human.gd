class_name Human
extends Node3D
## Человек: модель (MakeHuman) и анимации (Universal Animation Library).
##
## Скелеты людей и набора анимаций при импорте приведены к общему профилю (см. tools/make_bonemaps.gd),
## поэтому один набор анимаций годится всем.  Модель смотрит вдоль +Z.

const PEOPLE := "res://assets/models/people/"
const ANIMS := "res://assets/models/human/ual.gltf"

static var _library: AnimationLibrary

var who := "hero"
var model: Node3D
var skeleton: Skeleton3D
var anim: AnimationPlayer
var current := ""
var gun: Weapon


## Как пистолет лежит в руке — в осях кости RightHand.  Подобрано по снимкам (tools/sandbox/pose.sh … gun).
const GUN_HOLD := Transform3D(Basis(Vector3(0.0, 0.0, 1.0), Vector3(1.0, 0.0, 0.0), Vector3(0.0, 1.0, 0.0)), Vector3(0.0, 0.075, 0.02))


static func library() -> AnimationLibrary:
	## Общий набор анимаций: берётся из сцены набора один раз.
	if _library == null:
		var ps: PackedScene = load(ANIMS)
		var inst := ps.instantiate()
		var ap := inst.find_child("AnimationPlayer", true, false) as AnimationPlayer
		_library = ap.get_animation_library("").duplicate(true)
		for name in _library.get_animation_list():
			var a := _library.get_animation(name)
			if String(name).ends_with("_Loop") or ["Idle", "Walk", "Jog_Fwd", "Sprint", "Driving", "Jump", "Crouch_Idle", "Crouch_Fwd",
					"Pistol_Idle", "Pistol_Aim_Neutral", "Pistol_Aim_Up", "Pistol_Aim_Down", "Idle_Talking", "Sitting_Idle", "Dance"].has(String(name)):
				a.loop_mode = Animation.LOOP_LINEAR
		inst.free()
	return _library


func setup(p_who: String) -> Human:
	who = p_who
	return self


func _ready() -> void:
	var path := PEOPLE + who + "/" + who + ".gltf"
	if not ResourceLoader.exists(path):
		push_warning("нет модели человека: " + path)
		return
	model = (load(path) as PackedScene).instantiate()
	model.name = "Model"
	add_child(model)
	skeleton = model.find_child("GeneralSkeleton", true, false) as Skeleton3D
	anim = AnimationPlayer.new()
	anim.name = "Anim"
	model.add_child(anim)
	anim.root_node = NodePath("..")
	anim.add_animation_library("", library())
	anim.playback_default_blend_time = 0.2
	play("Idle", 0.0)


func play(name: String, blend: float = 0.2, speed: float = 1.0) -> void:
	if anim == null or not anim.has_animation(name):
		return
	if current != name:
		current = name
		anim.play(name, blend)
	anim.speed_scale = speed


func give_gun() -> Weapon:
	## Пистолет в правой руке (привязан к кости — двигается вместе с рукой).
	if gun != null:
		return gun
	gun = Weapon.new()
	gun.name = "Gun"
	var at := BoneAttachment3D.new()
	at.name = "GunAt"
	at.bone_name = "RightHand"
	skeleton.add_child(at)
	at.add_child(gun)
	gun.transform = GUN_HOLD
	return gun


func pose(name: String, at: float) -> void:
	## Застыть в кадре анимации (для съёмки и проверок).
	if anim == null or not anim.has_animation(name):
		return
	current = name
	anim.play(name, 0.0)
	anim.seek(at, true)
	anim.pause()


func locomotion(speed: float, on_floor: bool) -> void:
	## Подобрать анимацию под скорость (м/с).
	if not on_floor:
		play("Jump", 0.15)
	elif speed < 0.25:
		play("Idle", 0.25)
	elif speed < 2.7:
		play("Walk", 0.2, clampf(speed / 1.45, 0.6, 1.7))
	elif speed < 5.4:
		play("Jog_Fwd", 0.2, clampf(speed / 3.6, 0.8, 1.5))
	else:
		play("Sprint", 0.2, clampf(speed / 6.4, 0.85, 1.3))
