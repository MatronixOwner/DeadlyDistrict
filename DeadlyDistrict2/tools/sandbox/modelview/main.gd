extends Node3D
## Просмотр модели (.glb / .gltf): три четверти, сбоку, спереди, сверху — одной картинкой, с сеткой в метр.
##   godot --path tools/sandbox/modelview -- МОДЕЛЬ.glb КАРТИНКА.png [анимация]

var model: Node3D
var cams: Array[Camera3D] = []
var frames := 0
var out := ""


func _ready() -> void:
	var a := OS.get_cmdline_user_args()
	out = a[1]
	var doc := GLTFDocument.new()
	var st := GLTFState.new()
	var err := doc.append_from_file(a[0], st)
	if err != OK:
		print("не читается: ", a[0], " ", err)
		get_tree().quit(1)
		return
	model = doc.generate_scene(st)
	add_child(model)
	var box := _aabb(model, Transform3D.IDENTITY)
	print("модель ", a[0].get_file(), ": размер ", box.size.snapped(Vector3.ONE * 0.01), ", низ y=", snappedf(box.position.y, 0.01),
		", центр ", box.get_center().snapped(Vector3.ONE * 0.01))
	_tree(model, 0)
	if a.size() > 2:
		var ap := model.find_child("AnimationPlayer", true, false) as AnimationPlayer
		if ap != null and ap.has_animation(a[2]):
			ap.play(a[2])
			ap.seek(float(a[3]) if a.size() > 3 else 0.3, true)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.32, 0.34, 0.38)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.6, 0.62, 0.66)
	env.ambient_light_energy = 0.9
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 35, 0)
	sun.light_energy = 1.6
	add_child(sun)
	# сетка: линии через метр, ось +Z красная (перёд машины и человека), +X зелёная
	var im := ImmediateMesh.new()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	im.surface_begin(Mesh.PRIMITIVE_LINES, mat)
	for i in range(-6, 7):
		var c := Color(0.5, 0.5, 0.5)
		im.surface_set_color(c)
		im.surface_add_vertex(Vector3(i, 0, -6))
		im.surface_set_color(c)
		im.surface_add_vertex(Vector3(i, 0, 6))
		im.surface_set_color(c)
		im.surface_add_vertex(Vector3(-6, 0, i))
		im.surface_set_color(c)
		im.surface_add_vertex(Vector3(6, 0, i))
	im.surface_set_color(Color.RED)
	im.surface_add_vertex(Vector3.ZERO)
	im.surface_set_color(Color.RED)
	im.surface_add_vertex(Vector3(0, 0, 4))
	im.surface_set_color(Color.GREEN)
	im.surface_add_vertex(Vector3.ZERO)
	im.surface_set_color(Color.GREEN)
	im.surface_add_vertex(Vector3(3, 0, 0))
	im.surface_end()
	var grid := MeshInstance3D.new()
	grid.mesh = im
	add_child(grid)
	var c := box.get_center()
	var r := maxf(box.size.length() * 0.62, 0.5)
	var views := [
		[c + Vector3(1.0, 0.55, 1.2).normalized() * r * 2.4, false],
		[c + Vector3(r * 3.0, 0, 0), true],
		[c + Vector3(0, 0, r * 3.0), true],
		[c + Vector3(0, r * 3.0, 0.001), true],
	]
	var vp_size := Vector2i(800, 450)
	for i in 4:
		var sv := SubViewport.new()
		sv.size = vp_size
		sv.own_world_3d = false
		sv.world_3d = get_world_3d()
		sv.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		sv.msaa_3d = Viewport.MSAA_4X
		var cam := Camera3D.new()
		if views[i][1]:
			cam.projection = Camera3D.PROJECTION_ORTHOGONAL
			cam.size = r * 1.9
		cam.near = 0.05
		cam.far = 100.0
		sv.add_child(cam)
		add_child(sv)
		var up := Vector3.UP if i != 3 else Vector3(0, 0, -1)
		cam.look_at_from_position(views[i][0], c, up)
		var tr := TextureRect.new()
		tr.texture = sv.get_texture()
		tr.position = Vector2((i % 2) * 800, (i / 2) * 450)
		add_child(tr)


func _aabb(n: Node, xf: Transform3D) -> AABB:
	var box := AABB()
	var has := false
	var t := xf
	if n is Node3D:
		t = xf * (n as Node3D).transform
	if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
		box = t * (n as MeshInstance3D).mesh.get_aabb()
		has = true
	for ch in n.get_children():
		var b := _aabb(ch, t)
		if b.size != Vector3.ZERO:
			box = b if not has else box.merge(b)
			has = true
	return box


func _tree(n: Node, depth: int) -> void:
	if depth > 3:
		return
	var extra := ""
	if n is MeshInstance3D:
		var m := (n as MeshInstance3D).mesh
		var tris := 0
		var names := []
		for s in m.get_surface_count():
			tris += m.surface_get_array_index_len(s) / 3
			var mt := m.surface_get_material(s)
			names.append(mt.resource_name if mt != null else "-")
		extra = " tris=%d mats=%s" % [tris, str(names)]
	if n is Node3D:
		extra += " pos=%s" % str((n as Node3D).position.snapped(Vector3.ONE * 0.01))
	print("  ".repeat(depth + 1), n.name, " [", n.get_class(), "]", extra)
	for ch in n.get_children():
		_tree(ch, depth + 1)


func _process(_dt: float) -> void:
	frames += 1
	if frames == 6:
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(out)
		print("картинка ", out)
		get_tree().quit()
