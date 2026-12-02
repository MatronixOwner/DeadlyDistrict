extends SceneTree
## Отладка: дерево узлов импортированной сцены.  godot --headless --path . -s tests/probe_scene.gd -- res://путь

func _init() -> void:
	var path := OS.get_cmdline_user_args()[0]
	var ps: PackedScene = load(path)
	if ps == null:
		print("не загрузилось: ", path)
		quit(1)
		return
	var n := ps.instantiate()
	_dump(n, 0)
	quit()


func _dump(n: Node, depth: int) -> void:
	var extra := ""
	if n is MeshInstance3D:
		var m: Mesh = n.mesh
		var tris := 0
		for s in m.get_surface_count():
			tris += m.surface_get_array_index_len(s) / 3 if m.surface_get_array_index_len(s) > 0 else m.surface_get_array_len(s) / 3
		extra = " tris=%d surfaces=%d aabb=%s" % [tris, m.get_surface_count(), str(m.get_aabb())]
	elif n is Skeleton3D:
		extra = " bones=%d" % n.get_bone_count()
	elif n is AnimationPlayer:
		extra = " anims=%s" % str(n.get_animation_list())
	if n is Node3D and depth < 4:
		extra += " pos=%s scale=%s" % [str(n.position.snapped(Vector3.ONE * 0.001)), str(n.scale.snapped(Vector3.ONE * 0.001))]
	if depth < 5:
		print("  ".repeat(depth), n.name, " [", n.get_class(), "]", extra)
	for c in n.get_children():
		_dump(c, depth + 1)
