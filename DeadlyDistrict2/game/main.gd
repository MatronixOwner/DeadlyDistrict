extends Node
## Deadly District 2 — запуск игры.
##
## Ключи (после «--» в командной строке):
##   --shots=ПАПКА     снять кадры из списка --views и выйти (для проверки картинки и для README)
##   --views="имя:час:x,y,z:tx,ty,tz;..."   точки съёмки: время суток, откуда и куда смотреть
##   --frames=N        сколько кадров ждать перед снимком (по умолчанию 20)
##   --selftest        проверка без окна: мир строится, герой ходит, машина едет

var world: World
var args := {}
var cam: Camera3D


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--"):
			var kv := a.substr(2).split("=", true, 1)
			args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	world = World.new()
	add_child(world)
	world.build(int(args.get("seed", "1")))
	cam = Camera3D.new()
	cam.name = "ShotCamera"
	cam.fov = 60.0
	cam.far = 4000.0
	cam.near = 0.2
	add_child(cam)
	cam.make_current()
	if args.has("shots"):
		_shots.call_deferred()
	else:
		var sp := world.spawn_point()
		cam.look_at_from_position(sp.origin + Vector3(6.0, 4.0, 6.0), sp.origin + Vector3(0.0, 1.0, 0.0))


func _shots() -> void:
	var dir: String = args["shots"]
	DirAccess.make_dir_recursive_absolute(dir)
	var frames := int(args.get("frames", "20"))
	var views: String = args.get("views", "")
	if views == "":
		views = "top:13:0,620,1:0,0,0;plaza:13:60,14,60:0,3,0;street:16.5:120,7,20:30,4,5"
	world.sky.running = false
	for v in views.split(";", false):
		var p := v.split(":")
		if p.size() < 4:
			continue
		var from := _vec(p[2])
		var to := _vec(p[3])
		world.sky.set_hour(float(p[1]))
		var up := Vector3.UP
		if absf((to - from).normalized().y) > 0.98:
			up = Vector3(0, 0, -1)
		cam.look_at_from_position(from, to, up)
		for _i in frames:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		var path := dir.path_join(p[0] + ".png")
		img.save_png(path)
		print("кадр ", path, " ", img.get_size())
	get_tree().quit()


func _vec(s: String) -> Vector3:
	var q := s.split(",")
	return Vector3(float(q[0]), float(q[1]), float(q[2]))
