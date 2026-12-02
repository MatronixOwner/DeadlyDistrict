extends SceneTree
## AABB каждого меша в glb.

func _init() -> void:
	var doc := GLTFDocument.new()
	var st := GLTFState.new()
	var err := doc.append_from_file(OS.get_cmdline_user_args()[0], st)
	if err != OK:
		print("не читается ", err)
		quit(1)
		return
	var m := doc.generate_scene(st)
	root.add_child(m)
	for mi: MeshInstance3D in m.find_children("*", "MeshInstance3D", true, false):
		var aabb := mi.get_aabb()
		print("%s: %s  центр %s" % [mi.name, aabb.size.snapped(Vector3.ONE * 0.01), (aabb.get_center()).snapped(Vector3.ONE * 0.01)])
	quit(0)
