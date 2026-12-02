extends Node3D
## Рендер машины из проекта (импортированный glb): три четверти, сбоку, спереди, сверху.
##   godot --path . res://tests/car_view.tscn -- КАРТИНКА.png путь/к/glb.glb

var frames := 0


func _ready() -> void:
	var a := OS.get_cmdline_user_args()
	var ps: PackedScene = load(a[1])
	var model: Node3D = ps.instantiate()
	add_child(model)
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
	var box := _aabb(model, Transform3D.IDENTITY)
	print("модель ", a[1].get_file(), ": размер ", box.size.snapped(Vector3.ONE * 0.01), ", низ y=", snappedf(box.position.y, 0.01))
	var c := box.get_center()
	var r := maxf(box.size.length() * 0.62, 0.5)
	var views := [
		[c + Vector3(1.0, 0.55, 1.2).normalized() * r * 2.2, false],
		[c + Vector3(r * 3.0, 0, 0), true],
		[c + Vector3(0, 0, r * 3.0), true],
		[c + Vector3(0, r * 3.0, 0.001), true],
	]
	for i in 4:
		var sv := SubViewport.new()
		sv.size = Vector2i(600, 340)
		sv.render_target_update_mode = SubViewport.UPDATE_ALWAYS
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
		tr.position = Vector2((i % 2) * 600, (i / 2) * 340)
		add_child(tr)


func _process(_dt: float) -> void:
	frames += 1
	if frames == 8:
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(OS.get_cmdline_user_args()[0])
		print("картинка ", OS.get_cmdline_user_args()[0])
		get_tree().quit()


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
