extends SceneTree
## Отладка скелета: позы костей в покое и в кадре анимации.
##   godot --headless --path . -s tests/skel_debug.gd -- res://модель.gltf [анимация секунда]

func _init() -> void:
	var a := OS.get_cmdline_user_args()
	var inst := (load(a[0]) as PackedScene).instantiate()
	root.add_child(inst)
	var sk := inst.find_child("GeneralSkeleton", true, false) as Skeleton3D
	print("скелет: ", sk.get_bone_count(), " костей; motion_scale ", sk.motion_scale, "; узел ", sk.get_path())
	var names := ["Root", "Hips", "Spine", "UpperChest", "Head", "LeftShoulder", "LeftUpperArm", "LeftLowerArm", "LeftHand",
		"LeftIndexProximal", "LeftIndexDistal", "LeftThumbMetacarpal", "LeftUpperLeg", "LeftLowerLeg", "LeftFoot", "LeftToes"]
	for n: String in names:
		var i := sk.find_bone(n)
		if i < 0:
			print("  нет кости ", n)
			continue
		var g := sk.get_bone_global_rest(i)
		var l := sk.get_bone_rest(i)
		print("  %-20s родитель %-14s мир %s  местн. сдвиг %s  поворот(°) %s" % [n, sk.get_bone_name(sk.get_bone_parent(i)) if sk.get_bone_parent(i) >= 0 else "-",
			str(g.origin.snapped(Vector3.ONE * 0.01)), str(l.origin.snapped(Vector3.ONE * 0.01)), str((g.basis.get_euler() * 57.3).snapped(Vector3.ONE))])
	if a.size() > 2:
		var lib := Human.library()
		var an := lib.get_animation(a[1])
		var kinds := {}
		for t in an.get_track_count():
			var p := String(an.track_get_path(t))
			var ty := an.track_get_type(t)
			kinds[ty] = kinds.get(ty, 0) + 1
			if ty == Animation.TYPE_POSITION_3D:
				print("  дорожка положения: ", p, " ключ0 ", an.track_get_key_value(t, 0))
		print("  дорожек по видам (1 положение, 2 поворот, 3 масштаб): ", kinds)
		var ap := AnimationPlayer.new()
		inst.add_child(ap)
		ap.root_node = NodePath("..")
		ap.add_animation_library("", lib)
		ap.play(a[1])
		ap.seek(float(a[2]), true)
		ap.advance(0.0)
		for n: String in names:
			var i := sk.find_bone(n)
			if i >= 0:
				var g := sk.get_bone_global_pose(i)
				print("  в позе %-18s мир %s  местн. сдвиг %s" % [n, str(g.origin.snapped(Vector3.ONE * 0.01)), str(sk.get_bone_pose_position(i).snapped(Vector3.ONE * 0.01))])
	quit()
