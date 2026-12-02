extends SceneTree
func _init() -> void:
	var a := OS.get_cmdline_user_args()
	var lib := Human.library()
	var an := lib.get_animation(a[1])
	var tracks := []
	for t in an.get_track_count():
		if an.track_get_type(t) == Animation.TYPE_ROTATION_3D:
			tracks.append(String(an.track_get_path(t)).get_slice(":", 1))
	print("дорожки поворота: ", tracks)
	for path: String in [a[0], "res://assets/models/human/ual.gltf"]:
		var inst := (load(path) as PackedScene).instantiate()
		root.add_child(inst)
		var sk := inst.find_child("GeneralSkeleton", true, false) as Skeleton3D
		var bones := []
		for i in sk.get_bone_count():
			bones.append(sk.get_bone_name(i))
		print(path.get_file(), " кости: ", bones)
		var ap := inst.find_child("AnimationPlayer", true, false) as AnimationPlayer
		if ap == null:
			ap = AnimationPlayer.new()
			inst.add_child(ap)
			ap.root_node = NodePath("..")
			ap.add_animation_library("", lib)
		ap.play(a[1])
		ap.seek(0.5, true)
		ap.advance(0.0)
		for n: String in ["Hips", "LeftUpperArm", "LeftLowerArm", "LeftHand", "LeftUpperLeg"]:
			var i := sk.find_bone(n)
			var rest := sk.get_bone_rest(i).basis.get_rotation_quaternion()
			var pose := sk.get_bone_pose_rotation(i)
			print("   %-14s покой %s  поза %s  мир %s" % [n, str(rest), str(pose), str(sk.get_bone_global_pose(i).origin.snapped(Vector3.ONE * 0.01))])
	quit()
