extends SceneTree
## Проверка машины на ровной площадке: разгон, резкий поворот, «змейка», наезд на бордюр.
##   godot --headless --path . -s tests/car_test.gd [-- вид_машины]
## Печатает, насколько машину подбрасывает и кренит.  Ровная площадка — чтобы отделить поведение самой
## машины от неровностей города.

var car: Car
var driver: Player
var rows: Array[String] = []


func _initialize() -> void:
	InputSetup.setup()
	var ground := StaticBody3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(2000, 1, 2000)
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.position.y = -0.5
	ground.add_child(cs)
	# бордюр высотой 15 см поперёк пути (как в городе) — далеко впереди, для отдельной проверки
	var kerb := BoxShape3D.new()
	kerb.size = Vector3(60, 0.15, 6)
	var kc := CollisionShape3D.new()
	kc.shape = kerb
	kc.position = Vector3(500, 0.075, 0)
	ground.add_child(kc)
	root.add_child(ground)
	driver = Player.new()
	root.add_child(driver)
	_run.call_deferred()


func _spawn(kind: String, at: Vector3, yaw: float) -> void:
	if car != null:
		car.queue_free()
	car = Car.new().setup(kind)
	root.add_child(car)
	car.global_transform = Transform3D(Basis(Vector3.UP, yaw), at)
	car.driver = driver
	driver.in_car = car
	driver.control = true
	driver.set_hidden(true)             # как в игре: севший за руль герой не сталкивается с машиной


func _release() -> void:
	for a: String in ["accelerate", "brake", "steer_left", "steer_right", "handbrake"]:
		Input.action_release(a)


func _measure(label: String, frames: int, steer: Callable) -> void:
	var y0 := car.global_position.y
	var max_up := 0.0
	var max_down := 0.0
	var max_vy := 0.0
	var max_roll := 0.0
	var max_pitch := 0.0
	var air := 0
	var all_air := 0
	var lat := 0.0
	var prev_v := car.linear_velocity
	for i in frames:
		steer.call(i)
		await physics_frame
		var y := car.global_position.y - y0
		max_up = maxf(max_up, y)
		max_down = minf(max_down, y)
		max_vy = maxf(max_vy, absf(car.linear_velocity.y))
		var up := car.global_transform.basis.y
		max_roll = maxf(max_roll, absf(asin(clampf(car.global_transform.basis.x.y, -1.0, 1.0))))
		max_pitch = maxf(max_pitch, absf(asin(clampf(car.global_transform.basis.z.y, -1.0, 1.0))))
		var n := 0
		for w in car.wheels:
			if not w.is_in_contact():
				n += 1
		if n > 0:
			air += 1
		if n == 4:
			all_air += 1
		var acc := (car.linear_velocity - prev_v) * 60.0
		prev_v = car.linear_velocity
		lat = maxf(lat, absf(acc.dot(car.global_transform.basis.x)))
		if up.y < 0.3:
			rows.append("  %-34s ПЕРЕВЕРНУЛАСЬ на кадре %d" % [label, i])
			return
	rows.append("  %-34s вверх %+.2f м, вниз %+.2f м, |vy| %.2f м/с, крен %4.1f°, тангаж %4.1f°, кадров с колесом в воздухе %3d (все четыре %3d), бок. ускорение %.1f g, скорость %.0f км/ч" % [
		label, max_up, max_down, max_vy, rad_to_deg(max_roll), rad_to_deg(max_pitch), air, all_air, lat / 9.8, car.speed_kmh()])


func _accelerate_to(kmh: float) -> void:
	_release()
	Input.action_press("accelerate")
	for i in 1200:
		await physics_frame
		if car.speed_kmh() >= kmh:
			break
	Input.action_release("accelerate")


func _run() -> void:
	var kind := "hatch"
	var a := OS.get_cmdline_user_args()
	if a.size() > 0:
		kind = a[0]
	for _i in 5:
		await physics_frame
	print("машина: ", kind)
	_spawn(kind, Vector3(0, 0.05, 0), 0.0)
	for _i in 90:
		await physics_frame
	rows.append("  в покое: высота %.3f, колёса на земле: %s, радиус %.2f, база %.2f, колея %.2f, размер %.2f x %.2f x %.2f, подъём колёс %s" % [car.global_position.y,
		str(car.wheels.map(func(w): return w.is_in_contact())), float(car.spec["wheel_r"]), float(car.spec["wheelbase"]), float(car.spec["track"]),
		float(car.spec["length"]), float(car.spec["width"]), float(car.spec["height"]), str(car.wheels.map(func(w): return snappedf(float(car._wheel_lift[w]), 0.001)))])
	# разгон: время до 100 км/ч и предельная скорость
	_spawn(kind, Vector3(-300, 0.05, -900), 0.0)
	for _i in 60:
		await physics_frame
	Input.action_press("accelerate")
	var t100 := -1.0
	var t60 := -1.0
	for i in 60 * 40:
		await physics_frame
		if t60 < 0.0 and car.speed_kmh() >= 60.0:
			t60 = i / 60.0
		if t100 < 0.0 and car.speed_kmh() >= 100.0:
			t100 = i / 60.0
		if i == 60 * 25:
			rows.append("  разгон: до 60 км/ч за %.1f с, до 100 км/ч за %.1f с, за 25 с — %.0f км/ч" % [t60, t100, car.speed_kmh()])
			break
	Input.action_release("accelerate")
	Input.action_press("brake")
	var v0 := car.speed_kmh()
	var p0 := car.global_position
	for i in 600:
		await physics_frame
		if car.speed_kmh() < 2.0:
			rows.append("  торможение с %.0f км/ч: %.1f с, %.0f м" % [v0, i / 60.0, car.global_position.distance_to(p0)])
			break
	Input.action_release("brake")
	await _measure("стоит на месте 2 с", 120, func(_i): pass)
	for kmh: float in [30.0, 50.0, 80.0, 110.0]:
		_spawn(kind, Vector3(0, 0.05, 0), 0.0)
		for _i in 60:
			await physics_frame
		await _accelerate_to(kmh)
		await _measure("руль до упора влево на %d км/ч" % int(kmh), 180, func(_i): Input.action_press("steer_left"))
		_release()
	for kmh: float in [50.0, 80.0]:
		_spawn(kind, Vector3(0, 0.05, 0), 0.0)
		for _i in 60:
			await physics_frame
		await _accelerate_to(kmh)
		await _measure("«змейка» на %d км/ч" % int(kmh), 300, func(i):
			_release()
			Input.action_press("accelerate", 0.5)
			Input.action_press("steer_left" if (i / 40) % 2 == 0 else "steer_right"))
		_release()
	for kmh: float in [50.0]:
		_spawn(kind, Vector3(0, 0.05, 0), 0.0)
		for _i in 60:
			await physics_frame
		await _accelerate_to(kmh)
		await _measure("ручник в повороте на %d км/ч" % int(kmh), 150, func(_i):
			Input.action_press("steer_left")
			Input.action_press("handbrake"))
		_release()
	# бордюр: машина едет на него под углом
	for kmh: float in [30.0, 60.0]:
		_spawn(kind, Vector3(500.0 + (4.0 if kmh < 40 else -4.0), 0.05, -40.0 if kmh < 40 else -75.0), deg_to_rad(12.0))
		for _i in 60:
			await physics_frame
		await _accelerate_to(kmh)
		await _measure("через бордюр 15 см на %d км/ч" % int(kmh), 240, func(_i): Input.action_press("accelerate", 0.3))
		_release()
	for r in rows:
		print(r)
	quit()
