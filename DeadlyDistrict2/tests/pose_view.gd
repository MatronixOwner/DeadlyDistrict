extends Node3D
## Отладка: человек в нескольких позах одной картинкой.
##   godot --path . res://tests/pose_view.tscn -- OUT.png ЧЕЛОВЕК анимация@секунда [анимация@секунда ...]
## ЧЕЛОВЕК — имя папки в assets/models/people.  Добавьте «side», чтобы снять сбоку.

var frames := 0
var out := ""


func _ready() -> void:
	var a := OS.get_cmdline_user_args()
	out = a[0]
	var who := a[1]
	var side := a.has("side")
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.34, 0.36, 0.4)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.7, 0.72, 0.76)
	env.ambient_light_energy = 0.8
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-45, 150 if not side else 60, 0)
	sun.light_energy = 1.5
	sun.shadow_enabled = true
	add_child(sun)
	var floor_mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(40, 40)
	floor_mi.mesh = pm
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color(0.45, 0.46, 0.48)
	floor_mi.material_override = fm
	add_child(floor_mi)
	var lib := Human.library()
	var specs: Array[String] = []
	for i in range(2, a.size()):
		if a[i] != "side" and a[i] != "face" and a[i] != "gun":
			specs.append(a[i])
	if specs.is_empty():
		specs.append("Idle@0.5")
	var n := specs.size()
	for i in n:
		var spec := specs[i]
		var person := who
		if spec.contains("/"):
			person = spec.get_slice("/", 0)
			spec = spec.get_slice("/", 1)
		var q := spec.split("@")
		var h := Human.new()
		h.setup(person)
		add_child(h)
		h.position = Vector3((i - (n - 1) * 0.5) * 1.5, 0.0, 0.0)
		if side:
			h.rotation.y = PI * 0.5
		if q[0] == "rest":
			h.anim.stop()
			h.skeleton.reset_bone_poses()
		else:
			h.pose(q[0], float(q[1]) if q.size() > 1 else 0.0)
		if a.has("gun"):
			h.give_gun()
		if i == 0:
			print("анимаций в наборе: ", lib.get_animation_list().size(), "; дорожка: ", lib.get_animation("Walk").track_get_path(0) if lib.has_animation("Walk") else "?")
	var cam := Camera3D.new()
	cam.fov = 30.0
	add_child(cam)
	var dist := maxf(4.4, n * 1.5 / (2.0 * tan(deg_to_rad(15.0)) * 1.6))
	if a.has("face"):
		cam.fov = 12.0
		cam.look_at_from_position(Vector3(0.0, 1.62, dist + 1.0), Vector3(0.0, 1.55, 0.0))
	else:
		cam.look_at_from_position(Vector3(0.0, 1.25, dist + 1.0), Vector3(0.0, 0.92, 0.0))
	cam.make_current()


func _process(_dt: float) -> void:
	frames += 1
	if frames == 8:
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(out)
		print("картинка ", out)
		get_tree().quit()
