extends Node3D
## Кадры новых мокап-анимаций: ходьба, бег, спринт, прыжок.
##   godot --path . res://tests/pose_mocap.tscn -- КАТАЛОГ

var shots := [
	["Walk", 0.15], ["Walk", 0.45], ["Walk", 0.8],
	["Jog_Fwd", 0.15], ["Jog_Fwd", 0.45],
	["Sprint", 0.15], ["Sprint", 0.45],
	["Jump", 0.2], ["Jump", 0.45],
]
var i := 0
var t := 0.0
var out_dir := "/tmp/w2/mocap_shots"
var ap: AnimationPlayer
var model: Node3D


func _ready() -> void:
	var a := OS.get_cmdline_user_args()
	if a.size() > 0:
		out_dir = a[0]
	DirAccess.make_dir_recursive_absolute(out_dir)
	var ps: PackedScene = load("res://assets/models/human/ual.gltf")
	model = ps.instantiate()
	add_child(model)
	ap = model.find_child("AnimationPlayer", true, false)
	var cam := Camera3D.new()
	cam.position = Vector3(2.6, 1.5, 3.2)
	cam.look_at_from_position(cam.position, Vector3(0, 0.9, 0))
	add_child(cam)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 35, 0)
	sun.light_energy = 1.5
	add_child(sun)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.4, 0.45, 0.5)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.7, 0.72, 0.75)
	env.ambient_light_energy = 0.8
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	# разметка: сетка и ось «вперёд»
	var im := ImmediateMesh.new()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	im.surface_begin(Mesh.PRIMITIVE_LINES, mat)
	for k in range(-2, 3):
		im.surface_add_vertex(Vector3(k * 0.5, 0, -1.5))
		im.surface_add_vertex(Vector3(k * 0.5, 0, 1.5))
		im.surface_add_vertex(Vector3(-1.5, 0, k * 0.5))
		im.surface_add_vertex(Vector3(1.5, 0, k * 0.5))
	im.surface_end()
	var mi := MeshInstance3D.new()
	mi.mesh = im
	add_child(mi)


func _process(dt: float) -> void:
	t += dt
	if t < 0.3:
		return
	t = 0.0
	if i >= shots.size():
		await RenderingServer.frame_post_draw
		get_tree().quit()
		return
	var s: Array = shots[i]
	if ap.has_animation(s[0]):
		ap.play(s[0], 0.0)
		ap.seek(float(s[1]), true)
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var path := "%s/%s_%02d.png" % [out_dir, s[0], i]
	img.save_png(path)
	print("кадр ", path)
	i += 1
