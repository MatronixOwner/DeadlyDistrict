extends SceneTree
## Карты костей для переноса анимаций (Godot: «retargeting»).
##
##   godot --headless --path . -s tools/make_bonemaps.gd
##
## У набора анимаций (Universal Animation Library) и у людей из MakeHuman скелеты устроены одинаково, но кости
## названы по-разному и по-разному повёрнуты.  Godot при импорте приводит оба скелета к общему «человеческому»
## профилю — для этого ему нужна таблица «кость профиля -> кость модели».  Этот скрипт пишет две такие таблицы
## в assets/models/human/.  Они указаны в файлах .import моделей (см. tools/fix_imports.py).

const FINGERS := {"Thumb": ["Metacarpal", "Proximal", "Distal"], "Index": ["Proximal", "Intermediate", "Distal"],
	"Middle": ["Proximal", "Intermediate", "Distal"], "Ring": ["Proximal", "Intermediate", "Distal"],
	"Little": ["Proximal", "Intermediate", "Distal"]}


func _init() -> void:
	# Universal Animation Library: имена в духе Rigify
	var ual := {"Root": "root", "Hips": "DEF-hips", "Spine": "DEF-spine.001", "Chest": "DEF-spine.002",
		"UpperChest": "DEF-spine.003", "Neck": "DEF-neck", "Head": "DEF-head"}
	var ual_f := {"Thumb": "thumb", "Index": "f_index", "Middle": "f_middle", "Ring": "f_ring", "Little": "f_pinky"}
	for side: Array in [["Left", "L"], ["Right", "R"]]:
		var s: String = side[0]
		var l: String = side[1]
		ual[s + "Shoulder"] = "DEF-shoulder." + l
		ual[s + "UpperArm"] = "DEF-upper_arm." + l
		ual[s + "LowerArm"] = "DEF-forearm." + l
		ual[s + "Hand"] = "DEF-hand." + l
		ual[s + "UpperLeg"] = "DEF-thigh." + l
		ual[s + "LowerLeg"] = "DEF-shin." + l
		ual[s + "Foot"] = "DEF-foot." + l
		ual[s + "Toes"] = "DEF-toe." + l
		for f: String in FINGERS:
			for k in 3:
				ual[s + f + FINGERS[f][k]] = "DEF-%s.0%d.%s" % [ual_f[f], k + 1, l]
	_save(ual, "res://assets/models/human/bonemap_ual.tres")
	# MakeHuman, скелет «game_engine»: имена в духе Unreal
	var mh := {"Root": "Root", "Hips": "pelvis", "Spine": "spine_01", "Chest": "spine_02", "UpperChest": "spine_03",
		"Neck": "neck_01", "Head": "head"}
	var mh_f := {"Thumb": "thumb", "Index": "index", "Middle": "middle", "Ring": "ring", "Little": "pinky"}
	for side: Array in [["Left", "l"], ["Right", "r"]]:
		var s: String = side[0]
		var l: String = side[1]
		mh[s + "Shoulder"] = "clavicle_" + l
		mh[s + "UpperArm"] = "upperarm_" + l
		mh[s + "LowerArm"] = "lowerarm_" + l
		mh[s + "Hand"] = "hand_" + l
		mh[s + "UpperLeg"] = "thigh_" + l
		mh[s + "LowerLeg"] = "calf_" + l
		mh[s + "Foot"] = "foot_" + l
		mh[s + "Toes"] = "ball_" + l
		for f: String in FINGERS:
			for k in 3:
				mh[s + f + FINGERS[f][k]] = "%s_0%d_%s" % [mh_f[f], k + 1, l]
	_save(mh, "res://assets/models/human/bonemap_mh.tres")
	quit()


func _save(map: Dictionary, path: String) -> void:
	var bm := BoneMap.new()
	bm.profile = SkeletonProfileHumanoid.new()
	var n := 0
	for i in bm.profile.bone_size:
		var pb := bm.profile.get_bone_name(i)
		if map.has(pb):
			bm.set_skeleton_bone_name(pb, map[pb])
			n += 1
	var err := ResourceSaver.save(bm, path)
	print(path, ": костей ", n, " из ", bm.profile.bone_size, ", ошибка ", err)
