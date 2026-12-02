extends Node
## Deadly District 2 — запуск игры и её состояния: меню, игра, пауза.
##
## Ключи (после «--» в командной строке):
##   --shots=ПАПКА     снять кадры из списка --views и выйти (для проверки картинки и для README)
##   --views="имя:час:x,y,z:tx,ty,tz;..."   точки съёмки: время суток, откуда и куда смотреть;
##                     вместо координат можно написать menu, pause, settings или play
##   --frames=N        сколько кадров ждать перед снимком (по умолчанию 12)
##   --preset=0..2     набор качества графики для съёмки (0 — минимум, 2 — ультра)
##   --set=ключ=значение,...   отдельные настройки графики поверх набора (для съёмки)
##   --selftest        проверка без окна: мир строится, герой идёт, машина едет
##   --seed=N          другой вариант района

enum State { MENU, PLAY, PAUSE }

var state := State.MENU
var world: World
var hud: Hud
var menus: Menus
var args := {}
var free_cam: Camera3D
var _menu_angle := 0.6
var _ambience: AudioStreamPlayer
var _scripted := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--"):
			var kv := a.substr(2).split("=", true, 1)
			args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	InputSetup.setup()
	world = World.new()
	world.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(world)
	world.build(int(args.get("seed", "1")))
	Settings.world = world
	free_cam = Camera3D.new()
	free_cam.name = "FreeCamera"
	free_cam.fov = 58.0
	free_cam.near = 0.2
	free_cam.far = 4000.0
	free_cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(free_cam)
	hud = Hud.new()
	hud.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(hud)
	menus = Menus.new()
	add_child(menus)
	_ambience = Sound.player(self, "ambience", true, -16.0)
	menus.start_game.connect(_play)
	menus.resume_game.connect(_play)
	menus.quit_to_menu.connect(_to_menu)
	menus.quit_game.connect(func(): get_tree().quit())
	_scripted = args.has("shots") or args.has("selftest")
	if args.has("preset"):
		Settings.set_preset(int(args["preset"]))
	if args.has("set"):
		# отдельные настройки для съёмки: --set=sdfgi=0,volfog=1
		for kv: String in String(args["set"]).split(",", false):
			var q := kv.split("=")
			if q.size() == 2 and Settings.DEFAULTS.has(q[0]):
				var def: Variant = Settings.DEFAULTS[q[0]]
				Settings.data[q[0]] = (q[1] != "0") if def is bool else (float(q[1]) if def is float else int(q[1]))
	if _scripted:
		Settings.apply()
		if args.has("shots"):
			_shots.call_deferred()
		else:
			_selftest.call_deferred()
		return
	Settings.first_run()
	Settings.apply()
	Settings.apply_window()
	_to_menu()


func _exit_tree() -> void:
	# общие запасы материалов и звуков отпускаются при выходе, чтобы движок не жаловался на «забытые» ресурсы
	Mats._cache.clear()
	Mats._noise = null
	Sound._cache.clear()
	TreeGen._bark = null
	TreeGen._leaf = null
	UiTheme._theme = null
	UiTheme.font_regular = null
	UiTheme.font_bold = null
	UiTheme.font_title = null


# ----------------------------------------------------------------------
# состояния
# ----------------------------------------------------------------------
func _to_menu() -> void:
	state = State.MENU
	get_tree().paused = false
	menus.show_screen("main")
	hud.visible = false
	world.player.control = false
	world.sky.running = false
	world.sky.set_hour(15.6)
	free_cam.make_current()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _play() -> void:
	var from_menu := state == State.MENU
	state = State.PLAY
	get_tree().paused = false
	menus.show_screen("")
	hud.visible = true
	world.player.control = true
	world.rig.cam.make_current()
	if from_menu:
		world.sky.set_hour(9.0)
		world.sky.running = true
		hud.show_hint("WASD — идти, мышь — смотреть, ЛКМ — стрелять, ПКМ — прицел, F — сесть в машину, T — время", 9.0)
	if not _scripted:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		if not _ambience.playing:
			_ambience.play()


func _pause() -> void:
	state = State.PAUSE
	get_tree().paused = true
	menus.show_screen("pause")
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _unhandled_input(ev: InputEvent) -> void:
	if _scripted:
		return
	if ev.is_action_pressed("pause"):
		if state == State.PLAY:
			_pause()
		elif state == State.PAUSE:
			if menus.current == "settings":
				Settings.save_file()
				menus.show_screen("pause")
			else:
				_play()
		elif state == State.MENU and menus.current == "settings":
			Settings.save_file()
			menus.show_screen("main")
		get_viewport().set_input_as_handled()
	elif state == State.PLAY:
		if ev.is_action_pressed("interact"):
			interact()
		elif ev.is_action_pressed("shoot"):
			world.player.shoot(world.rig.cam)
		elif ev.is_action_pressed("aim"):
			world.player.set_aim(not world.player.aiming)
		elif ev.is_action_released("aim"):
			world.player.set_aim(false)
		elif ev.is_action_pressed("reload"):
			world.player.reload()
		elif ev.is_action_pressed("time_forward"):
			world.sky.set_hour(fposmod(world.sky.hour + 1.0, 24.0))


func interact() -> void:
	if world.player.in_car != null:
		var car := world.player.in_car as Car
		if car.speed_kmh() > 12.0:
			hud.show_hint("Сначала остановитесь", 2.0)
		elif not world.leave_car():
			hud.show_hint("Здесь не выйти: мешает препятствие", 2.0)
	else:
		var car := world.nearest_car(world.player.global_position + Vector3(0.0, 0.9, 0.0), 1.9)
		if car != null and car.speed_kmh() < 10.0:
			world.enter_car(car)
			hud.show_hint("W / S — газ и тормоз, A / D — руль, пробел — ручник, H — фары, F — выйти", 6.0)


func _process(delta: float) -> void:
	if state == State.MENU:
		# главное меню: камера медленно облетает площадь
		_menu_angle += delta * 0.035
		var c := Vector3(0.0, world.ground(0.0, 0.0), 0.0)
		var p := c + Vector3(cos(_menu_angle) * 150.0, 46.0, sin(_menu_angle) * 150.0)
		free_cam.look_at_from_position(p, c + Vector3(0.0, 14.0, 0.0))
	elif state == State.PLAY:
		hud.set_clock(world.sky.clock())
		var car := world.player.in_car as Car
		hud.set_speed(car.speed_kmh() if car != null else 0.0, car != null)
		hud.set_place(world.place_name(world.player.global_position))
		hud.set_gun(world.player.has_gun and car == null)
		hud.set_ammo(world.player.visual.gun.ammo, world.player.visual.gun.reserve)
		world.rig.aim = world.player.aiming and car == null
		if car == null and hud._hint_t <= 0.0:
			var near := world.nearest_car(world.player.global_position + Vector3(0.0, 0.9, 0.0), 1.9)
			hud.hint.text = "F — сесть за руль" if near != null else ""


# ----------------------------------------------------------------------
# съёмка и проверка
# ----------------------------------------------------------------------
func _shots() -> void:
	var dir: String = args["shots"]
	DirAccess.make_dir_recursive_absolute(dir)
	var frames := int(args.get("frames", "12"))
	var views: String = args.get("views", "")
	if views == "":
		views = "top:13:0,640,1:0,0,0;plaza:13:70,16,60:0,4,0;street:16.5:150,7.5,-18:40,6,-8"
	_play()
	world.sky.running = false
	hud.visible = false
	for v in views.split(";", false):
		var p := v.split(":")
		if p.size() < 3:
			continue
		if state == State.MENU and p[2] != "menu":
			_play()                                     # иначе камеру продолжит водить главное меню
			world.sky.running = false
		world.sky.set_hour(float(p[1]))
		menus.show_screen("")
		hud.visible = false
		if p[2] == "menu":
			_to_menu()
			world.sky.set_hour(float(p[1]))
		elif p[2] == "pause" or p[2] == "settings":
			world.rig.cam.make_current()
			hud.visible = true
			menus.show_screen(p[2])
		elif p[2] == "play":
			world.rig.cam.make_current()
			world.rig.aim = false
			hud.visible = true
			hud.set_clock(world.sky.clock())
			hud.set_place(world.place_name(world.player.global_position))
		elif p[2] == "aim":
			# прицеливание: камера за плечом, пистолет поднят
			world.rig.cam.make_current()
			world.rig.aim = true
			world.rig.pitch = -0.12
			world.player.set_aim(true)
			hud.visible = true
			hud.set_clock(world.sky.clock())
			hud.set_place(world.place_name(world.player.global_position))
		elif p[2] == "car":
			# машина крупным планом: три четверти спереди-слева
			var car := world.cars[0]
			var off := _vec(p[3]) if p.size() > 3 else Vector3(3.4, 1.5, 4.8)
			free_cam.make_current()
			free_cam.look_at_from_position(car.global_transform * off, car.global_position + Vector3(0.0, 0.7, 0.0))
		elif p[2] == "driver":
			# водитель в машине данного вида сбоку: проверка посадки (driver:bmw, driver:hatch)
			var kind: String = p[3] if p.size() > 3 else "hatch"
			var old := world.cars[0]
			var xf := old.global_transform
			world.cars.erase(old)
			old.queue_free()
			for _i in 5:
				await get_tree().process_frame
			var dcar := world.add_car(xf, {"color": world.CAR_COLORS[0]}, kind)
			for _i in 40:
				await get_tree().physics_frame
			world.enter_car(dcar)
			free_cam.make_current()
			var seat: Vector3 = dcar.spec["seat"]
			free_cam.look_at_from_position(dcar.global_transform * Vector3(4.6, 1.0, seat.z), dcar.global_transform * Vector3(0.0, 0.8, seat.z))
		elif p[2] == "drive":
			if world.player.in_car == null:
				world.enter_car(world.cars[0])
			world.rig.cam.make_current()
			world.rig.yaw = world.cars[0].rotation.y + PI
			hud.visible = true
			hud.set_clock(world.sky.clock())
			hud.set_speed(0.0, true)
			hud.set_place(world.place_name(world.player.global_position))
		else:
			var from := _vec(p[2])
			var to := _vec(p[3])
			var up := Vector3.UP
			if absf((to - from).normalized().y) > 0.98:
				up = Vector3(0, 0, -1)
			free_cam.make_current()
			free_cam.look_at_from_position(from, to, up)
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


func _steer_along(car: Car, path: PackedVector3Array) -> void:
	## Рулить к точке пути метрах в десяти впереди машины.
	if path.is_empty():
		return
	var pos := car.global_position
	var fwd := car.global_transform.basis.z
	var best := path[path.size() - 1]
	for p in path:
		if (p - pos).dot(fwd) > 9.0:
			best = p
			break
	var to := best - pos
	var side := to.normalized().dot(car.global_transform.basis.x)       # влево — положительное
	Input.action_release("steer_left")
	Input.action_release("steer_right")
	if side > 0.02:
		Input.action_press("steer_left", clampf(side * 3.0, 0.0, 1.0))
	elif side < -0.02:
		Input.action_press("steer_right", clampf(-side * 3.0, 0.0, 1.0))


func _drive_route(car: Car, path: PackedVector3Array, cruise: float, max_frames: int) -> Dictionary:
	## Проехать по пути (как это сделал бы игрок: газ, тормоз, руль) и записать, как вела себя машина:
	## отрывалась ли от дороги, теряли ли колёса опору, во что врезалась.
	var res := {"dist": 0.0, "max_gap": 0.0, "min_gap": 0.0, "air": 0, "all_air": 0, "hits": 0, "max_roll": 0.0, "max_kmh": 0.0, "max_vy": 0.0, "done": false, "frames": 0}
	var hits := [0]
	var on_hit := func(b: Node):
		hits[0] += 1
		if args.has("verbose"):
			print("  столкновение: ", b.name, " (", b.get_class(), ") в точке ", car.global_position.snapped(Vector3.ONE * 0.1), ", скорость ", snappedf(car.speed_kmh(), 1.0), " км/ч")
	car.body_entered.connect(on_hit)
	var next := 0
	var prev := car.global_position
	var base_gap := car.global_position.y - world.ground(car.global_position.x, car.global_position.z)
	for f in max_frames:
		var pos := car.global_position
		var fwd := car.global_transform.basis.z
		# ближайшая точка пути, которая ещё впереди
		while next < path.size() - 1 and (path[next] - pos).dot(fwd) < 2.0 and path[next].distance_to(pos) < 25.0:
			next += 1
		if next >= path.size() - 1:
			res["done"] = true
			break
		# смотрим вперёд тем дальше, чем быстрее едем
		var look := next
		var reach := 7.0 + absf(car.forward_speed) * 0.55
		while look < path.size() - 1 and path[look].distance_to(pos) < reach:
			look += 1
		var to := (path[look] - pos)
		to.y = 0.0
		var side := to.normalized().dot(car.global_transform.basis.x)          # влево — положительное
		# насколько круто путь поворачивает впереди: по нему выбирается скорость
		var far := mini(look + 6, path.size() - 1)
		var bend := absf((path[far] - path[look]).normalized().dot(car.global_transform.basis.x))
		var want := lerpf(cruise, 7.5, clampf(maxf(absf(side), bend) * 2.2, 0.0, 1.0))
		Input.action_release("steer_left")
		Input.action_release("steer_right")
		Input.action_release("accelerate")
		Input.action_release("brake")
		if side > 0.01:
			Input.action_press("steer_left", clampf(side * 4.0, 0.0, 1.0))
		elif side < -0.01:
			Input.action_press("steer_right", clampf(-side * 4.0, 0.0, 1.0))
		if car.forward_speed < want - 0.5:
			Input.action_press("accelerate", 1.0)
		elif car.forward_speed > want + 1.5:
			Input.action_press("brake", clampf((car.forward_speed - want) * 0.25, 0.2, 1.0))
		await get_tree().physics_frame
		res["frames"] = f + 1
		res["dist"] += car.global_position.distance_to(prev)
		prev = car.global_position
		var gap := car.global_position.y - world.ground(car.global_position.x, car.global_position.z) - base_gap
		res["max_gap"] = maxf(res["max_gap"], gap)
		res["min_gap"] = minf(res["min_gap"], gap)
		res["max_kmh"] = maxf(res["max_kmh"], car.speed_kmh())
		res["max_roll"] = maxf(res["max_roll"], absf(rad_to_deg(asin(clampf(car.global_transform.basis.x.y, -1.0, 1.0)))))
		var n := 0
		for w in car.wheels:
			if not w.is_in_contact():
				n += 1
		if n > 0:
			res["air"] += 1
			if args.has("verbose"):
				print("  кадр %d: колёс без опоры %d, точка %s, %.0f км/ч, над дорогой %+.3f, крен %.1f°, руль %.2f, точка пути %d" % [f, n,
					str(car.global_position.snapped(Vector3.ONE * 0.1)), car.speed_kmh(), gap, rad_to_deg(asin(clampf(car.global_transform.basis.x.y, -1.0, 1.0))), car.steering, next])
		if n == 4:
			res["all_air"] += 1
		if args.has("verbose") and f % 60 == 0:
			print("  t=%2d с: путь %.0f м, %.0f км/ч, над дорогой %+.3f м, крен %.1f°, точка пути %d из %d" % [f / 60, res["dist"], car.speed_kmh(), gap,
				rad_to_deg(asin(clampf(car.global_transform.basis.x.y, -1.0, 1.0))), next, path.size()])
	for a: String in ["steer_left", "steer_right", "accelerate", "brake"]:
		Input.action_release(a)
	car.body_entered.disconnect(on_hit)
	res["hits"] = hits[0]
	return res


func _aim_at(head: Vector3) -> void:
	## Навести камеру на точку и дождаться, пока она действительно смотрит туда
	## (камера догоняет героя с плаванием, поэтому одной установки мало).
	var rig := world.rig
	for _i in 40:
		var d := (head - rig.cam.global_position).normalized()
		if rad_to_deg(d.angle_to(-rig.cam.global_transform.basis.z)) < 0.8:
			return
		rig.yaw = atan2(-d.x, -d.z)
		rig.pitch = asin(clampf(d.y, -0.99, 0.99))
		for _f in 2:
			await get_tree().physics_frame


func _selftest() -> void:
	## Проверка без окна: герой идёт по тротуару, садится в машину, машина едет и тормозит.
	if args.has("drive"):
		_play()
		world.sky.running = false
		for _i in 30:
			await get_tree().physics_frame
		world.enter_car(world.cars[0])
		var r := await _drive_route(world.cars[0], world.test_route, float(args.get("cruise", "16")), 60 * 150)
		print("проезд по городу: ", r)
		get_tree().quit()
		return
	var fails: Array[String] = []
	_play()
	world.sky.running = false
	var pl := world.player
	for _i in 30:
		await get_tree().physics_frame
	var p0 := pl.global_position
	if not pl.is_on_floor():
		fails.append("герой не стоит на земле: y=%.2f" % p0.y)
	Input.action_press("move_forward")
	for _i in 120:
		await get_tree().physics_frame
	Input.action_release("move_forward")
	var walked := pl.global_position.distance_to(p0)
	if walked < 5.0:
		fails.append("герой прошёл %.2f м за 2 с" % walked)
	if absf(pl.global_position.y - world.ground(pl.global_position.x, pl.global_position.z)) > 0.6:
		fails.append("герой не на уровне земли: y=%.2f" % pl.global_position.y)
	# машина
	var car := world.cars[0]
	pl.teleport(car.door_point(true))
	for _i in 20:
		await get_tree().physics_frame
	interact()
	if pl.in_car != car:
		fails.append("герой не сел в машину")
	var c0 := car.global_position
	if args.has("verbose"):
		car.body_entered.connect(func(b: Node): print("  столкновение с ", b.name, " на ", car.global_position.distance_to(c0), " м, скорость ", car.forward_speed))
	Input.action_press("accelerate")
	var hits := [0]
	car.contact_monitor = true
	car.max_contacts_reported = 4
	car.body_entered.connect(func(_b: Node): hits[0] += 1)
	for _i in 150:
		await get_tree().physics_frame
		_steer_along(car, world.test_path)
		if args.has("verbose") and _i % 30 == 0:
			print("  кадр %d: путь %.1f м, скорость %.1f м/с, высота над дорогой %.2f" % [_i, car.global_position.distance_to(c0), car.forward_speed,
				car.global_position.y - world.ground(car.global_position.x, car.global_position.z)])
	Input.action_release("accelerate")
	Input.action_release("steer_left")
	Input.action_release("steer_right")
	var drove := car.global_position.distance_to(c0)
	var top := car.speed_kmh()
	if drove < 15.0:
		fails.append("машина проехала %.1f м за 2,5 с" % drove)
	if hits[0] > 0:
		fails.append("машина, которую ведут вдоль дороги, во что-то врезалась (%d раз)" % hits[0])
	if car.forward_speed < 3.0:
		fails.append("машина едет не вперёд: %.1f м/с" % car.forward_speed)
	Input.action_press("brake")
	var yaw0 := car.rotation.y
	var stop_frames := 0
	for _i in 300:
		await get_tree().physics_frame
		stop_frames += 1
		if car.forward_speed < 0.5:
			break
	Input.action_release("brake")
	if args.has("verbose"):
		print("  торможение: %d кадров, скорость %.2f м/с, поворот %.2f рад, крен %.2f, y %.2f" % [stop_frames, car.forward_speed,
			angle_difference(yaw0, car.rotation.y), car.rotation.z, car.global_position.y - world.ground(car.global_position.x, car.global_position.z)])
	if car.speed_kmh() > 8.0:
		fails.append("машина не остановилась: %.0f км/ч" % car.speed_kmh())
	for _i in 30:
		await get_tree().physics_frame
	interact()
	if pl.in_car != null:
		fails.append("герой не вышел из машины")
	# все виды машин: разгон по прямой на пустыре за районом
	for kind in ["hatch", "bmw"]:
		var origin := Vector3(60.0, 0.0, 480.0)
		origin.y = world.ground(origin.x, origin.z)
		var c := world.add_car(Transform3D(Basis.IDENTITY, origin), {"color": Color(0.75, 0.75, 0.78)}, kind)
		c.driver = pl                     # без водителя машина «паркуется» и не едет
		pl.in_car = c
		pl.set_hidden(true)
		for _i in 30:                      # осесть на подвеске
			await get_tree().physics_frame
		var k0 := c.global_position
		var roll := 0.0
		var air := 0
		Input.action_press("accelerate")
		for _i in 240:
			await get_tree().physics_frame
			roll = maxf(roll, absf(rad_to_deg(asin(clampf(c.global_transform.basis.x.y, -1.0, 1.0)))))
			var n := 0
			for w in c.wheels:
				if not w.is_in_contact():
					n += 1
			if n == 4:
				air += 1
		Input.action_release("accelerate")
		var d := c.global_position.distance_to(k0)
		print("  машина %s: %.1f м за 4 с, крен %.1f°, в воздухе %d кадров" % [kind, d, roll, air])
		if d < 25.0:
			fails.append("%s проехала %.1f м за 4 с" % [kind, d])
		if roll > 12.0:
			fails.append("%s кренилась на %.1f°" % [kind, roll])
		if air > 5:
			fails.append("%s %d кадров висела в воздухе всеми колёсами" % [kind, air])
		c.driver = null
		pl.in_car = null
		pl.set_hidden(false)
		world.cars.erase(c)
		c.queue_free()
		for _i in 10:
			await get_tree().physics_frame
	# прохожие: ходят и реагируют на выстрелы
	world.spawn_people()
	for _i in 90:
		await get_tree().physics_frame
	if world.npcs.size() != world.NPC_KINDS.size():
		fails.append("прохожих %d вместо %d" % [world.npcs.size(), world.NPC_KINDS.size()])
	if not world.npcs.is_empty():
		var npc: Npc = world.npcs[0]
		if args.has("verbose"):
			for n in world.npcs:
				print("  прохожий %s в %s, кольцо от %s" % [n.visual.who, n.global_position.snapped(Vector3.ONE * 0.1), n.route[0].snapped(Vector3.ONE * 0.1)])
		var np0 := npc.global_position
		for _i in 150:
			await get_tree().physics_frame
			if npc.dead:
				break
		if not npc.dead and npc.global_position.distance_to(np0) < 2.0:
			fails.append("прохожий не ходит: %.1f м за 2,5 с" % npc.global_position.distance_to(np0))
		# выстрел: герой целится из камеры, два попадания убивают.  Прохожего на время проверки останавливаем
		# и переносим на пустырь за районом: у него на маршруте бордюры и углы кварталов, из-за них прицел
		# цепляет край тротуара.  Там ровное пустое место, стреляем с четырёх сторон.
		pl.set_aim(true)
		var npc_speed: float = npc.speed
		npc.speed = 0.0
		var spot := Vector3(60.0, 0.0, 470.0)
		spot.y = world.ground(spot.x, spot.z)
		npc.global_position = spot
		var ok_hit := false
		for attempt in 4:
			var off: Vector3 = [Vector3(0.0, 0.0, 2.6), Vector3(2.2, 0.0, 1.4), Vector3(-2.2, 0.0, 1.4), Vector3(0.0, 0.0, -2.6)][attempt]
			pl.teleport(npc.global_position + off + Vector3(0.0, 0.1, 0.0))
			for _i in 45:
				await get_tree().physics_frame
			await _aim_at(npc.global_position + Vector3(0.0, 1.25, 0.0))
			var cam := world.rig.cam
			var ray := PhysicsRayQueryParameters3D.create(cam.global_position,
				npc.global_position + Vector3(0.0, 1.3, 0.0), 1 | 4 | 8, [pl.get_rid()])
			var pre: Dictionary = world.get_world_3d().direct_space_state.intersect_ray(ray)
			if pre.is_empty() or pre.collider == npc:
				ok_hit = true
				break
		if not ok_hit:
			fails.append("между героем и прохожим что-то мешает")
		var ammo0: int = pl.visual.gun.ammo
		if not pl.shoot(world.rig.cam):
			fails.append("выстрел не состоялся")
		await get_tree().physics_frame
		await get_tree().physics_frame
		if pl.visual.gun.ammo != ammo0 - 1:
			fails.append("патроны не потрачены: %d -> %d" % [ammo0, pl.visual.gun.ammo])
		if npc.dead:
			fails.append("прохожий умер с одного попадания (здоровья меньше 2)")
		elif npc.hp >= 2:
			fails.append("попадание не засчитано")
		for _i in 45:                      # отшатнулся, осел — прицел заново
			await get_tree().physics_frame
		await _aim_at(npc.global_position + Vector3(0.0, 1.15, 0.0))
		pl.shoot(world.rig.cam)
		await get_tree().physics_frame
		await get_tree().physics_frame
		if not npc.dead:
			fails.append("прохожий не умер после двух попаданий")
		# перезарядка
		pl.visual.gun.ammo = 0
		pl.reload()
		for _i in 110:
			await get_tree().physics_frame
		if pl.visual.gun.ammo != 12:
			fails.append("после перезарядки %d патронов" % pl.visual.gun.ammo)
		npc.speed = npc_speed
		pl.set_aim(false)
	# настройки: каждый набор и каждое значение каждой настройки применяются без ошибок,
	# а меню настроек показывает то, что записано
	var keep := Settings.data.duplicate()
	var tried := 0
	menus.open_settings("pause")
	for p in [Settings.PRESET_MIN, Settings.PRESET_MED, Settings.PRESET_ULTRA]:
		Settings.set_preset(p)
		tried += 1
		if Settings.detect_preset() != p or int(Settings.get_value("gfx_preset")) != p:
			fails.append("набор %s не распознан после установки" % Settings.PRESET_NAMES[p])
		if menus._preset.selected != p:
			fails.append("меню показывает не тот набор: %d вместо %d" % [menus._preset.selected, p])
		await get_tree().process_frame
	for key: String in Settings.DEFAULTS:
		var def: Variant = Settings.DEFAULTS[key]
		var values: Array = []
		if def is bool:
			values = [true, false]
		elif key == "fps_limit":
			values = Settings.FPS_LIMITS.duplicate()
		elif def is int:
			values = [0, 1, 2, 3, 4, 5]
		elif def is float:
			values = [0.3, 1.0]
		for v: Variant in values:
			if def is int and key != "fps_limit" and menus._rows.has(key) and v >= (menus._rows[key] as OptionButton).item_count:
				continue
			if key == "gfx_preset" or key == "first_run" or key == "window_mode":
				continue
			Settings.set_value(key, v)
			tried += 1
		await get_tree().process_frame
	Settings.set_value("aa", 4)
	if int(Settings.get_value("gfx_preset")) != Settings.PRESET_CUSTOM:
		fails.append("после ручной правки набор не стал «Пользовательские»")
	Settings.data = keep
	Settings.apply()
	menus.show_screen("")
	for limit in Settings.FPS_LIMITS:
		if not [60, 120, 180, 240].has(limit):
			fails.append("лишний предел кадров: %d" % limit)
	print("проверка: прошёл %.1f м; проехал %.1f м, разгон до %.0f км/ч; настроек перебрано %d; ошибок %d" % [walked, drove, top, tried, fails.size()])
	for f in fails:
		print("  ОШИБКА: ", f)
	print("SELFTEST OK" if fails.is_empty() else "SELFTEST FAILED")
	get_tree().quit(0 if fails.is_empty() else 1)
