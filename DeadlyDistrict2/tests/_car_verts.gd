extends SceneTree
## Вершины меша Body из glb: сколько, границы, «лишние» копии.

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
		var mesh := mi.mesh
		var vtx := 0
		var mn := Vector3(1e9, 1e9, 1e9)
		var mx := -mn
		var wide := 0
		for s in mesh.get_surface_count():
			var arrays := mesh.surface_get_arrays(s)
			var pts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			vtx += pts.size()
			for v in pts:
				mn = mn.min(v)
				mx = mx.max(v)
				if absf(v.x) > 1.1:
					wide += 1
		print("%s: вершин %d, min %s max %s, широких %d" % [mi.name, vtx, mn.snapped(Vector3.ONE * 0.01), mx.snapped(Vector3.ONE * 0.01), wide])
	quit(0)
