class_name World
extends Node3D
## Мир игры: район, небо, герой, транспорт.

const CAR_COLORS: Array[Color] = [Color(0.55, 0.06, 0.07), Color(0.08, 0.1, 0.16), Color(0.75, 0.76, 0.78),
	Color(0.05, 0.05, 0.055), Color(0.16, 0.26, 0.42), Color(0.5, 0.5, 0.52), Color(0.82, 0.8, 0.74),
	Color(0.12, 0.3, 0.2), Color(0.62, 0.38, 0.1)]

var plan := CityPlan.new()
var builder := CityBuilder.new()
var street := StreetProps.new()
var sky: DayNight
var city: Node3D
var player: Player
var rig: CameraRig
var cars: Array[Car] = []
var npcs: Array[Npc] = []              # прохожие
var test_path := PackedVector3Array()   # путь вдоль дороги от первой машины (для проверки)
var test_route := PackedVector3Array()  # длинный путь по улицам от первой машины, через перекрёстки (для проверки)
var build_ms := 0
var rng := RandomNumberGenerator.new()


func build(seed: int = 1) -> void:
	name = "World"
	var t0 := Time.get_ticks_msec()
	rng.seed = seed * 31 + 7
	plan.generate(seed)
	sky = DayNight.new()
	add_child(sky)
	city = builder.build(plan, self)
	street.build(plan, city, builder.buildings)
	sky.hour_changed.connect(_on_hour)
	_on_hour(sky.hour)
	player = Player.new()
	add_child(player)
	var sp := spawn_point()
	player.teleport(sp.origin, sp.basis.get_euler().y)
	rig = CameraRig.new()
	add_child(rig)
	rig.follow(player, false)
	rig.yaw = sp.basis.get_euler().y + PI
	_park_cars()
	spawn_people()
	build_ms = Time.get_ticks_msec() - t0
	print("DD2 мир: %s; домов %d, машин %d, прохожих %d, фонарей %d, деревьев %d; построен за %d мс" % [plan.describe(), builder.buildings.size(),
		cars.size(), npcs.size(), street.lights.size(), int(street.counts.get("tree0", 0)) + int(street.counts.get("tree1", 0)) + int(street.counts.get("tree2", 0)), build_ms])


func _on_hour(_h: float) -> void:
	street.update(sky.night, [38.0, 70.0, 115.0][clampi(int(Settings.get_value("lights")), 0, 2)])


func ground(x: float, z: float) -> float:
	## Высота дороги в точке мира.
	return plan.height(Vector2(x, z))


func spawn_point() -> Transform3D:
	## Где появляется герой: тротуар проспекта у площади, лицом к центру.
	var e := plan.edges[0]
	for cand in plan.edges:
		if cand.kind == "avenue":
			e = cand
			break
	var i := mini(5, e.centre.size() - 1)
	var out := (e.left[i] - e.centre[i]).normalized()
	var p := e.left[i] + out * 2.0
	var pos := Vector3(p.x, plan.height(p) + CityBuilder.CURB + 0.05, p.y)
	var to_centre := (-p).normalized()
	return Transform3D(Basis(Vector3.UP, atan2(to_centre.x, to_centre.y)), pos)


func road_slot(e: CityPlan.REdge, i: int, lane_from_kerb: float = 1.35) -> Transform3D:
	## Место у правого бордюра (по ходу от a к b) в точке i ребра: машина стоит вдоль дороги.
	var j := clampi(i, 0, e.centre.size() - 2)
	var d := (e.centre[j + 1] - e.centre[j]).normalized()
	var p := e.centre[j] + Geo.perp(d) * (e.hw - lane_from_kerb)      # на плане «влево» — на местности вправо по ходу
	var pos := Vector3(p.x, plan.height(p) + 0.03, p.y)        # сразу на колёсах: машине не нужно «падать» на дорогу
	return Transform3D(Basis(Vector3.UP, atan2(d.x, d.y)), pos)


func lane_path(e: CityPlan.REdge, from_i: int, lane_from_kerb: float = 1.35) -> PackedVector3Array:
	## Точки вдоль правого края дороги от места from_i до конца ребра (по ним едет проверка).
	var out := PackedVector3Array()
	for j in range(from_i, e.centre.size() - 1):
		out.append(road_slot(e, j, lane_from_kerb).origin)
	return out


const NPC_KINDS := ["suit", "student", "denim", "office", "worker"]


func spawn_people() -> void:
	## Прохожие на тротуарах: каждый ходит по своему кольцу вокруг квартала.
	if npcs.size() > 0:
		return
	var cand: Array[CityPlan.Face] = []
	for f in plan.faces:
		if f.kind != "outer" and not f.lots.is_empty():
			cand.append(f)
	for i in NPC_KINDS.size():
		if cand.is_empty():
			break
		var f := cand[(i * 7 + 3) % cand.size()]
		var ring := _sidewalk_loop(f)
		if ring.size() < 4:
			continue
		var npc := Npc.new().setup(NPC_KINDS[i], ring, 1)
		npc.position = ring[1]
		add_child(npc)
		npcs.append(npc)


func _sidewalk_loop(f: CityPlan.Face) -> PackedVector3Array:
	## Кольцо для прогулок: внутри тротуара, вдоль края квартала.
	var rings := Geo.inset(f.poly, f.sidewalk * 0.45)
	var best := PackedVector2Array()
	var best_area := 0.0
	for r in rings:
		var a := absf(Geo.signed_area(r))
		if a > best_area:
			best_area = a
			best = r
	if best.size() < 4:
		return []
	var out := PackedVector3Array()
	for p in best:
		out.append(Vector3(p.x, plan.height(p) + 0.06, p.y))
	return out


func route(e: CityPlan.REdge, from_i: int, length: float, right_of_centre: float = 0.0) -> PackedVector3Array:
	## Путь по улицам: от точки from_i ребра e в сторону его конца и дальше, через перекрёстки
	## (на каждом — по возможности прямо), пока не наберётся length метров.
	## По умолчанию — по самой середине улицы: у бордюров стоят припаркованные машины.
	var out := PackedVector3Array()
	var total := 0.0
	var forward := true
	var i := from_i
	var guard := 0
	while total < length and guard < 60:
		guard += 1
		var n := e.centre.size()
		var last := Vector2.ZERO
		while i >= 0 and i < n:
			var j := clampi(i, 0, n - 2)
			var d := (e.centre[j + 1] - e.centre[j]).normalized() * (1.0 if forward else -1.0)
			var p := e.centre[i] + Geo.perp(d) * minf(right_of_centre, e.hw - 1.2)
			var v := Vector3(p.x, plan.height(p) + 0.03, p.y)
			if not out.is_empty():
				total += out[out.size() - 1].distance_to(v)
			out.append(v)
			last = d
			i += 1 if forward else -1
		# перекрёсток: дальше — по ребру, которое меньше всего отклоняется от нашего направления
		var node := plan.nodes[e.b if forward else e.a]
		var best: CityPlan.REdge = null
		var best_dot := -2.0
		for k in node.edges.size():
			var cand := plan.edges[node.edges[k]]
			if cand == e or cand.centre.size() < 4:
				continue
			var dot := node.dirs[k].dot(last)
			if dot > best_dot:
				best_dot = dot
				best = cand
		if best == null:
			break
		forward = best.a == node.id
		e = best
		i = 0 if forward else e.centre.size() - 1
	return out


func add_car(xf: Transform3D, spec: Dictionary = {}, kind: String = "hatch") -> Car:
	var car := Car.new().setup(kind, spec)
	add_child(car)
	car.global_transform = xf
	car.reset_physics_interpolation()
	cars.append(car)
	return car


func _park_cars() -> void:
	# одна машина — рядом с героем (знакомый «Стриж»), остальные — вдоль улиц, вперемешку
	var kinds: Array[String] = ["hatch", "focus", "bmw"]
	var first := true
	for e in plan.edges:
		if e.kind == "ring" or e.centre.size() < 14:
			continue
		if not first and rng.randf() > 0.45:
			continue
		var i := 7 if first else rng.randi_range(6, e.centre.size() - 7)
		var kind: String = "hatch" if first else kinds[rng.randi() % kinds.size()]
		add_car(road_slot(e, i), {"color": CAR_COLORS[rng.randi() % CAR_COLORS.size()]}, kind)
		if first:
			test_path = lane_path(e, i)
			test_route = route(e, i, 900.0)
		first = false
		if cars.size() >= 14:
			break


func nearest_car(pos: Vector3, reach: float) -> Car:
	var best: Car = null
	var bd := reach
	for c in cars:
		var d := c.distance_to(pos)
		if d < bd:
			bd = d
			best = c
	return best


func enter_car(car: Car) -> void:
	player.in_car = car
	player.set_hidden(true)
	car.driver = player
	car.wake()
	# герой садится за руль: его фигура переезжает в машину
	player.visual.reparent(car, false)
	player.visual.transform = car.seat_transform()
	player.visual.visible = true
	player.visual.play("Driving", 0.0)
	rig.follow(car, true)
	_door(car)


func leave_car() -> bool:
	var car := player.in_car as Car
	if car == null:
		return false
	var space := get_world_3d().direct_space_state
	for left: bool in [true, false]:
		var p := car.door_point(left)
		var q := PhysicsShapeQueryParameters3D.new()
		var cap := CapsuleShape3D.new()
		cap.radius = Player.RADIUS
		cap.height = Player.HEIGHT
		q.shape = cap
		q.transform = Transform3D(Basis.IDENTITY, p + Vector3(0.0, Player.HEIGHT * 0.5 + 0.15, 0.0))
		q.collision_mask = 1 | 4
		q.exclude = [car.get_rid()]
		if space.intersect_shape(q, 1).is_empty():
			car.driver = null
			car.wake()
			player.in_car = null
			player.visual.reparent(player, false)
			player.visual.transform = Transform3D.IDENTITY
			player.set_hidden(false)
			player.teleport(p, car.rotation.y)
			rig.follow(player, false)
			_door(car)
			return true
	return false


func _door(car: Car) -> void:
	var p := Sound.player3d(car, "door", false, -6.0, 40.0)
	p.finished.connect(p.queue_free)
	p.play()


func place_name(pos: Vector3) -> String:
	var p := Vector2(pos.x, pos.z)
	var r := p.length()
	if r < 62.0:
		return "Круглая площадь"
	if p.y > plan.coast_y(pos.x) - 75.0:
		return "Набережная"
	for f in plan.faces:
		if f.kind == "park" and Geo.inside(f.poly, p):
			return "Городской сад"
	if r < 130.0:
		return "Старый центр"
	var ang := fposmod(rad_to_deg(atan2(p.y, p.x)), 360.0)
	if r > 215.0 and (ang < 40.0 or ang > 330.0):
		return "Деловой квартал"
	if r < 230.0:
		return "Кольцевая улица"
	return "Бульварное кольцо"


func apply_settings() -> void:
	## Настройки графики, которые относятся к миру: окружение, тени, дальность.
	var env := sky.env
	var ao := int(Settings.get_value("ssao"))
	env.ssao_enabled = ao > 0
	env.ssao_radius = 1.4
	env.ssao_intensity = 2.2
	env.ssao_power = 1.6
	env.ssil_enabled = bool(Settings.get_value("ssil"))
	env.ssil_radius = 5.0
	env.ssr_enabled = bool(Settings.get_value("ssr"))
	env.ssr_max_steps = 56
	env.sdfgi_enabled = bool(Settings.get_value("sdfgi"))
	env.sdfgi_cascades = 6
	env.sdfgi_min_cell_size = 0.4
	env.sdfgi_use_occlusion = true
	env.sdfgi_read_sky_light = true
	env.sdfgi_y_scale = Environment.SDFGI_Y_SCALE_75_PERCENT
	env.volumetric_fog_enabled = bool(Settings.get_value("volfog"))
	env.volumetric_fog_density = 0.005
	env.volumetric_fog_anisotropy = 0.55
	env.volumetric_fog_length = 220.0
	env.volumetric_fog_gi_inject = 0.6
	env.volumetric_fog_ambient_inject = 0.25
	env.glow_enabled = bool(Settings.get_value("glow"))
	var sh := clampi(int(Settings.get_value("shadows")), 0, 3)
	sky.shadows = sh > 0
	sky.sun.shadow_enabled = sh > 0 and sky.sun.visible
	sky.sun.directional_shadow_max_distance = [80.0, 110.0, 200.0, 320.0][sh]
	sky.sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS if sh == 1 else DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	var dist := clampi(int(Settings.get_value("draw_distance")), 0, 2)
	rig.cam.far = [900.0, 1800.0, 3500.0][dist]
	_on_hour(sky.hour)
	env.fog_density = [0.0019, 0.0011, 0.0007][dist]
