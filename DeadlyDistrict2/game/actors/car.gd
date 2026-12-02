class_name Car
extends VehicleBody3D
## Машина: физика с подвеской на четырёх колёсах, двигатель, тормоза, руль, фары.
##
## Оси машины (так устроен VehicleBody3D): перёд — +Z, левый борт — +X, верх — +Y.
##
## Как устроена управляемость.  Сцепление шин (grip) — это доля веса, которую колесо может передать вбок:
## 1.3 значит «держит до 1,3 g».  У настоящих машин оно около единицы; если поставить вдвое больше
## (как было в версии 0.1), машина в повороте цепляется так сильно, что встаёт на два колеса и подпрыгивает.
## Поэтому сцепление здесь близко к настоящему, а руль на скорости сам поворачивается ровно настолько,
## насколько шины способны удержать машину.

const LAYER_WORLD := 1
const LAYER_PLAYER := 2
const LAYER_CAR := 4
const LAYER_NPC := 8

const MODELS := "res://assets/models/cars/"

## Виды машин.
##   accel — разгон с места, м/с²; top_speed — предельная скорость, м/с; grip — сцепление шин [перед, зад];
##   drive — привод: front, rear или all; stiff — жёсткость подвески; com — высота центра тяжести;
##   seat — где сидит водитель (влево, вверх, вперёд от начала координат модели);
##   head и tail — фары и задние фонари (половина расстояния между ними, высота, вынос вперёд);
##   cabin — верхняя часть кузова для столкновений: [доля длины, сдвиг вперёд в долях длины].
const KINDS := {
	"hatch": {"model": "hatch", "name": "Стриж", "mass": 1180.0, "accel": 5.4, "top_speed": 48.0, "grip": [1.3, 1.4], "drive": "front",
		"seat": Vector3(0.37, 0.24, 0.22), "head": Vector3(0.68, 0.67, 1.9), "tail": Vector3(0.76, 0.91, -1.82)},
	"focus": {"model": "focus", "name": "Фокус", "mass": 1280.0, "accel": 4.7, "top_speed": 44.0, "grip": [1.25, 1.35], "drive": "front",
		"length": 4.06, "width": 1.83, "height": 1.37, "wheelbase": 2.6, "track": 1.46, "wheel_r": 0.30,
		"seat": Vector3(0.37, 0.26, 0.05), "head": Vector3(0.65, 0.62, 1.75), "tail": Vector3(0.7, 0.85, -1.75)},
	"bmw": {"model": "bmw", "name": "БМВ", "mass": 1300.0, "accel": 6.8, "top_speed": 62.0, "grip": [1.55, 1.65], "drive": "rear",
		"length": 4.75, "width": 1.98, "height": 1.45, "wheelbase": 2.69, "track": 1.6, "wheel_r": 0.33,
		"stiff": 52.0, "com": 0.3, "clearance": 0.14, "cabin": [0.45, -0.05],
		"seat": Vector3(0.37, 0.45, 0.0), "head": Vector3(0.72, 0.55, 2.1), "tail": Vector3(0.78, 0.85, -2.15)},
}

## Что есть у любой машины, если в её виде не сказано иначе.
const DEFAULTS := {
	"mass": 1350.0, "length": 4.3, "width": 1.78, "height": 1.42,
	"wheelbase": 2.62, "track": 1.52, "wheel_r": 0.33,
	"accel": 5.0, "top_speed": 47.0, "brake": 11.0, "steer": 0.6,
	"grip": [1.3, 1.4], "drive": "front", "stiff": 42.0, "com": 0.34, "clearance": 0.26,
	"rest": 0.2, "cabin": [0.5, -0.06],
	"color": Color(0.55, 0.06, 0.07), "model": "", "name": "Машина",
	"seat": Vector3(0.36, 0.3, -0.15), "head": Vector3(0.6, 0.7, 2.1), "tail": Vector3(0.6, 0.75, -2.1),
}

var driver: Player = null
var kind := ""
var spec := DEFAULTS.duplicate(true)
var model: Node3D = null
var centre := Vector3.ZERO          # середина кузова (в осях машины): модели не обязаны быть отцентрованы
var _wheel_pos := {}                # имя колеса -> где оно стоит в модели
var _wheel_mesh := {}               # колесо подвески -> его видимая часть
var _wheel_lift := {}               # колесо подвески -> на сколько приподнять видимую часть
var _mount := {}                    # колесо подвески -> высота точки крепления
var _ticks := 60.0
var _gravity := 9.8
var _tc := 1.0                      # «антипробуксовка»: доля тяги, которую сейчас можно дать колёсам
var _settle := 1.6                  # секунд до «заморозки» машины без водителя
var wheels: Array[VehicleWheel3D] = []
var front: Array[VehicleWheel3D] = []
var rear: Array[VehicleWheel3D] = []
var forward_speed := 0.0            # м/с вдоль машины (назад — отрицательная)
var lights_on := false
var _steer := 0.0
var _head: Array[SpotLight3D] = []
var _lamp_mat: StandardMaterial3D
var _tail_mat: StandardMaterial3D
var _braking := false
var _engine: AudioStreamPlayer3D
var _skid: AudioStreamPlayer3D
var _horn: AudioStreamPlayer3D
var _throttle := 0.0


func setup(p_kind: String = "", p_spec: Dictionary = {}) -> Car:
	kind = p_kind
	if KINDS.has(p_kind):
		for k: String in KINDS[p_kind]:
			spec[k] = KINDS[p_kind][k]
	for k: String in p_spec:
		spec[k] = p_spec[k]
	return self


func _ready() -> void:
	collision_layer = LAYER_CAR
	collision_mask = LAYER_WORLD | LAYER_PLAYER | LAYER_CAR | LAYER_NPC
	_ticks = float(Engine.physics_ticks_per_second)
	_gravity = float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))
	mass = spec["mass"]
	# Сопротивление движению считает сама машина (см. «накат» ниже).  Общее для всех тел «трение о воздух»
	# из настроек проекта здесь отключено: оно растёт вместе со скоростью и не давало разогнаться выше ста.
	linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	linear_damp = 0.0
	angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	angular_damp = 0.3
	continuous_cd = true
	_load_model()
	var length: float = spec["length"]
	var height: float = spec["height"]
	var clear: float = spec["clearance"]
	var cabin: Array = spec["cabin"]
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0.0, spec["com"], centre.z + 0.04 * length)
	_wheels()
	var width: float = spec["width"]
	# корпус для физики: низ и кабина
	var body_h := height - clear
	var low := BoxShape3D.new()
	low.size = Vector3(width, body_h * 0.5, length)
	var c1 := CollisionShape3D.new()
	c1.shape = low
	c1.position = Vector3(0.0, clear + body_h * 0.25, centre.z)
	add_child(c1)
	var top := BoxShape3D.new()
	top.size = Vector3(width * 0.84, body_h * 0.46, length * float(cabin[0]))
	var c2 := CollisionShape3D.new()
	c2.shape = top
	c2.position = Vector3(0.0, clear + body_h * 0.5 + body_h * 0.23, centre.z + length * float(cabin[1]))
	add_child(c2)
	_visual()
	_lights()
	_engine = Sound.player3d(self, "engine", true, -6.0, 90.0)
	_skid = Sound.player3d(self, "skid", true, -8.0, 70.0)
	_horn = Sound.player3d(self, "horn", false, -2.0, 120.0)
	contact_monitor = true
	max_contacts_reported = 3
	body_entered.connect(_on_hit)


func _wheels() -> void:
	var r: float = spec["wheel_r"]
	var wb: float = spec["wheelbase"]
	var tr: float = spec["track"]
	var rest: float = spec["rest"]
	var stiff: float = spec["stiff"]
	var grip: Array = spec["grip"]
	var drive: String = spec["drive"]
	var places := {}
	for zi in 2:
		for xi in 2:
			var wn := "Wheel%s%s" % ["F" if zi == 0 else "R", "L" if xi == 0 else "R"]
			places[wn] = Vector3(tr * 0.5 * (1.0 if xi == 0 else -1.0), r, centre.z + wb * 0.5 * (1.0 if zi == 0 else -1.0))
			if _wheel_pos.has(wn):
				places[wn] = _wheel_pos[wn]
	var zf: float = (places["WheelFL"] as Vector3).z
	var zr: float = (places["WheelRL"] as Vector3).z
	spec["wheelbase"] = zf - zr
	spec["track"] = absf((places["WheelFL"] as Vector3).x - (places["WheelFR"] as Vector3).x)
	if model != null:
		spec["width"] = minf(float(spec["width"]), float(spec["track"]) + 0.3)      # кузов без зеркал
	# доля веса на передней оси — по тому, где центр тяжести между осями
	var share_f := clampf((center_of_mass.z - zr) / maxf(zf - zr, 0.5), 0.25, 0.75)
	for wn: String in ["WheelFL", "WheelFR", "WheelRL", "WheelRR"]:
		var is_front := wn.begins_with("WheelF")
		var w := VehicleWheel3D.new()
		w.name = wn
		var at: Vector3 = places[wn]
		# Высота точки крепления подвески подобрана так, чтобы машина под своим весом встала на ту высоту,
		# на которой её нарисовал автор модели.  Формула повторяет расчёт движка: луч колеса начинается на
		# радиус выше точки крепления, а длина подвески считается от доли пройденного лучом пути.
		var sag := (share_f if is_front else 1.0 - share_f) * _gravity / (2.0 * stiff)
		var mount := (rest + r - sag) * (rest + 2.0 * r) / (rest + r) - r
		w.position = Vector3(at.x, at.y - r + mount, at.z)
		_mount[w] = w.position.y
		_wheel_lift[w] = 0.0
		w.wheel_radius = r
		w.wheel_rest_length = rest
		w.suspension_travel = rest * 0.95
		w.suspension_stiffness = stiff
		# гашение колебаний: доли от «критического» (при нём машина возвращается на место без качаний)
		w.damping_compression = 0.38 * sqrt(stiff)
		w.damping_relaxation = 0.6 * sqrt(stiff)
		w.suspension_max_force = mass * _gravity * 1.6
		w.wheel_friction_slip = float(grip[0]) if is_front else float(grip[1])
		w.wheel_roll_influence = 0.22
		w.use_as_steering = is_front
		w.use_as_traction = drive == "all" or (drive == "front") == is_front
		add_child(w)
		wheels.append(w)
		if is_front:
			front.append(w)
		else:
			rear.append(w)


func _load_model() -> void:
	## Модель машины: размеры кузова и места колёс берутся из неё.
	var id: String = spec["model"]
	var path := MODELS + id + "/" + id + ".glb"
	if id == "" or not ResourceLoader.exists(path):
		return
	var ps: PackedScene = load(path)
	model = ps.instantiate()
	model.name = "Model"
	add_child(model)
	for wn: String in ["WheelFL", "WheelFR", "WheelRL", "WheelRR"]:
		var w := model.find_child(wn, true, false) as Node3D
		if w != null:
			_wheel_pos[wn] = w.position
			# радиус колеса — по его видимой части
			var wm := (w if w is MeshInstance3D else w.find_child("*", true, false)) as MeshInstance3D
			if wm != null and wm.mesh != null and not KINDS.get(kind, {}).has("wheel_r"):
				var wb := wm.mesh.get_aabb()
				spec["wheel_r"] = maxf(wb.size.y, wb.size.z) * 0.5
	var body := model.find_child("Body", true, false) as MeshInstance3D
	if body != null:
		var box := body.transform * body.mesh.get_aabb()
		spec["length"] = box.size.z
		spec["width"] = box.size.x          # с зеркалами; для столкновений ширина уточняется по колее (см. _wheels)
		spec["height"] = box.end.y
		centre = Vector3(0.0, box.get_center().y, box.get_center().z)
	_materials()


func _materials() -> void:
	var id: String = spec["model"]
	var dir := MODELS + id + "/"
	var paint := StandardMaterial3D.new()
	paint.albedo_color = spec["color"]
	paint.metallic = 0.55
	paint.roughness = 0.3
	paint.clearcoat_enabled = true
	paint.clearcoat = 1.0
	paint.clearcoat_roughness = 0.06
	if ResourceLoader.exists(dir + "body_ao.png"):
		paint.albedo_texture = load(dir + "body_ao.png")
	var inner := StandardMaterial3D.new()
	inner.albedo_color = Color(0.9, 0.9, 0.9)
	inner.roughness = 0.6
	if ResourceLoader.exists(dir + "interior.png"):
		inner.albedo_texture = load(dir + "interior.png")
	var glass := StandardMaterial3D.new()
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.albedo_color = Color(0.03, 0.045, 0.05, 0.5)
	glass.roughness = 0.03
	glass.metallic = 0.2
	glass.cull_mode = BaseMaterial3D.CULL_DISABLED
	var tyre := StandardMaterial3D.new()
	tyre.albedo_color = Color(0.85, 0.85, 0.85)
	tyre.roughness = 0.55
	if ResourceLoader.exists(dir + "wheel.png"):
		tyre.albedo_texture = load(dir + "wheel.png")
	var by_name := {"body": paint, "interior": inner, "glass": glass, "wheel": tyre}
	for n in model.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		for i in mi.mesh.get_surface_count():
			var src := mi.mesh.surface_get_material(i)
			var key := src.resource_name if src != null else ""
			if by_name.has(key):
				mi.set_surface_override_material(i, by_name[key])
		if mi.name == "Glass":
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _visual() -> void:
	if model == null:
		_placeholder()
		return
	# колёса модели переезжают на подвеску: их крутит и поднимает физика
	for w in wheels:
		var src := model.find_child(String(w.name), true, false) as Node3D
		if src != null:
			var basis := src.transform.basis
			src.get_parent().remove_child(src)
			w.add_child(src)
			src.transform = Transform3D(basis, Vector3.ZERO)
			_wheel_mesh[w] = src


func _placeholder() -> void:
	## Запасной кузов из простых форм — на случай, если модели нет.
	var length: float = spec["length"]
	var width: float = spec["width"]
	var height: float = spec["height"]
	var paint := StandardMaterial3D.new()
	paint.albedo_color = spec["color"]
	paint.metallic = 0.6
	paint.roughness = 0.32
	paint.clearcoat_enabled = true
	paint.clearcoat = 1.0
	paint.clearcoat_roughness = 0.08
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(0.03, 0.04, 0.05)
	glass.roughness = 0.05
	glass.metallic = 0.3
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.03, 0.03, 0.035)
	dark.roughness = 0.7
	var body := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(width, height * 0.46, length)
	body.mesh = bm
	body.material_override = paint
	body.position.y = 0.3 + height * 0.23
	add_child(body)
	var cabin := MeshInstance3D.new()
	var cm := BoxMesh.new()
	cm.size = Vector3(width * 0.86, height * 0.4, length * 0.5)
	cabin.mesh = cm
	cabin.material_override = glass
	cabin.position = Vector3(0.0, 0.3 + height * 0.46 + height * 0.2, -length * 0.06)
	add_child(cabin)
	var roof := MeshInstance3D.new()
	var rm := BoxMesh.new()
	rm.size = Vector3(width * 0.88, 0.05, length * 0.46)
	roof.mesh = rm
	roof.material_override = paint
	roof.position = Vector3(0.0, 0.3 + height * 0.86 + 0.02, -length * 0.06)
	add_child(roof)
	for w in wheels:
		var wm := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = spec["wheel_r"]
		cyl.bottom_radius = spec["wheel_r"]
		cyl.height = 0.22
		cyl.radial_segments = 20
		wm.mesh = cyl
		wm.material_override = dark
		wm.rotation.z = PI * 0.5
		w.add_child(wm)


func _lights() -> void:
	var length: float = spec["length"]
	var width: float = spec["width"]
	_lamp_mat = StandardMaterial3D.new()
	_lamp_mat.albedo_color = Color(0.9, 0.9, 0.85)
	_lamp_mat.emission_enabled = true
	_lamp_mat.emission = Color(1.0, 0.95, 0.85)
	_lamp_mat.emission_energy_multiplier = 0.0
	_tail_mat = StandardMaterial3D.new()
	_tail_mat.albedo_color = Color(0.35, 0.02, 0.02)
	_tail_mat.emission_enabled = true
	_tail_mat.emission = Color(1.0, 0.06, 0.03)
	_tail_mat.emission_energy_multiplier = 0.0
	var head: Vector3 = spec["head"]
	var tail: Vector3 = spec["tail"]
	for side: float in [1.0, -1.0]:
		var sl := SpotLight3D.new()
		sl.position = Vector3(head.x * side, head.y, head.z + 0.05)
		sl.rotation = Vector3(deg_to_rad(-7.0), PI, 0.0)         # прожектор светит вдоль -Z; разворачиваем вперёд и чуть вниз
		sl.spot_range = 46.0
		sl.spot_angle = 34.0
		sl.spot_attenuation = 1.2
		sl.light_energy = 6.0
		sl.light_color = Color(1.0, 0.96, 0.88)
		sl.shadow_enabled = false
		sl.visible = false
		sl.distance_fade_enabled = true
		sl.distance_fade_begin = 90.0
		sl.distance_fade_length = 20.0
		add_child(sl)
		_head.append(sl)
		for is_front: bool in [true, false]:
			var q := MeshInstance3D.new()
			var b := BoxMesh.new()
			b.size = Vector3(0.36, 0.13, 0.05)
			q.mesh = b
			q.material_override = _lamp_mat if is_front else _tail_mat
			q.position = Vector3(width * 0.34 * side, 0.7, centre.z + (length * 0.5 + 0.005) * (1.0 if is_front else -1.0))
			q.name = "Lamp"
			q.visible = model == null            # у модели свои фары и фонари: накладки нужны только запасному кузову
			add_child(q)


func set_lights(on: bool) -> void:
	lights_on = on
	for sl in _head:
		sl.visible = on
	_lamp_mat.emission_energy_multiplier = 6.0 if on else 0.0
	_update_tail()


func _update_tail() -> void:
	_tail_mat.emission_energy_multiplier = 5.0 if _braking else (1.2 if lights_on else 0.0)


func wake() -> void:
	freeze = false
	_settle = 1.6


func _on_hit(_other: Node) -> void:
	# удар: чем быстрее ехали, тем громче
	var v := linear_velocity.length()
	if v > 3.0:
		var p := Sound.player3d(self, "crash1", false, clampf(-14.0 + v * 0.7, -14.0, 2.0), 90.0)
		p.pitch_scale = randf_range(0.85, 1.15)
		p.finished.connect(p.queue_free)
		p.play()


func _sounds(throttle: float, hand: bool) -> void:
	var on := driver != null
	if on and not _engine.playing:
		_engine.play()
	elif not on and _engine.playing:
		_engine.stop()
	if on:
		_throttle = lerpf(_throttle, throttle, 0.12)
		var top: float = spec["top_speed"]
		# «передачи»: тон растёт с разгоном и падает при переключении
		var gear := clampf(absf(forward_speed) / top * 5.0, 0.0, 4.999)
		var rev := fposmod(gear, 1.0) if absf(forward_speed) > 1.0 else 0.0
		_engine.pitch_scale = 0.62 + rev * 0.75 + _throttle * 0.25 + floorf(gear) * 0.06
		_engine.volume_db = lerpf(-13.0, -4.0, clampf(_throttle + absf(forward_speed) / top * 0.6, 0.0, 1.0))
	var sliding := hand and absf(forward_speed) > 6.0
	if sliding and not _skid.playing:
		_skid.play()
	elif not sliding and _skid.playing:
		_skid.stop()


func _physics_process(delta: float) -> void:
	if driver == null:
		# машина без водителя, постояв, «замирает»: стоящие у обочин машины не нагружают физику
		if not freeze:
			_settle -= delta
			if _settle <= 0.0 and linear_velocity.length() < 0.15:
				freeze = true
		if freeze:
			if _engine.playing:
				_engine.stop()
			return
	var fwd := global_transform.basis.z
	forward_speed = linear_velocity.dot(fwd)
	var throttle := 0.0
	var brake_in := 0.0
	var steer_in := 0.0
	var hand := false
	if driver != null and driver.control:
		throttle = Input.get_action_strength("accelerate")
		brake_in = Input.get_action_strength("brake")
		steer_in = Input.get_axis("steer_right", "steer_left")
		hand = Input.is_action_pressed("handbrake")
		if Input.is_action_just_pressed("headlights"):
			set_lights(not lights_on)
		if Input.is_action_just_pressed("horn"):
			_horn.play()
	var speed := absf(forward_speed)
	var accel: float = spec["accel"]
	var top: float = spec["top_speed"]
	var grip: Array = spec["grip"]
	var eng := 0.0                  # ускорение от двигателя, м/с²
	var brk := 0.0                  # замедление от тормозов, м/с²
	if throttle > 0.01:
		if forward_speed < -0.8:
			brk = throttle * float(spec["brake"])       # едем назад, жмём «вперёд» — сначала тормозим
		else:
			eng = accel * throttle * clampf(1.0 - speed / top, 0.0, 1.0)
			eng *= 1.0 + 0.3 * (1.0 - smoothstep(0.0, 12.0, speed))     # с места — бодрее
	if brake_in > 0.01:
		if forward_speed > 0.8:
			brk = maxf(brk, brake_in * float(spec["brake"]))
		else:
			eng = -accel * 0.6 * brake_in * clampf(1.0 - speed / 14.0, 0.0, 1.0)    # задний ход
	if driver == null:
		brk = 3.0                                       # машина без водителя стоит на передаче
	elif absf(eng) < 0.01 and brk < 0.01:
		brk = 0.35 + 0.0007 * speed * speed             # накат: машину понемногу тормозят воздух и двигатель
	# «антипробуксовка»: если ведущие колёса сорвались в скольжение, тяга убавляется, пока они не зацепятся
	var slip := 1.0
	var driven := 0
	for w in wheels:
		if w.use_as_traction:
			driven += 1
			if w.is_in_contact():
				slip = minf(slip, w.get_skidinfo())
	_tc = move_toward(_tc, clampf(slip * 1.25, 0.3, 1.0), (3.0 if slip < _tc else 1.5) * delta)
	engine_force = eng * _tc * mass / float(maxi(driven, 1))
	# тормоза: сила на колесо задаётся как толчок за один шаг физики; на передние колёса — 60 %
	var brake_all := brk * mass / _ticks
	for w in front:
		w.brake = brake_all * 0.3
	for w in rear:
		w.brake = (float(spec["brake"]) * 1.5 * mass / _ticks * 0.5) if hand else brake_all * 0.2
		w.wheel_friction_slip = float(grip[1]) * (0.42 if hand else 1.0)    # ручник: задние колёса скользят
	# Руль.  На скорости колёса поворачиваются не до упора, а настолько, насколько шины способны удержать
	# машину (и чуть больше — чтобы её можно было «пересилить» и пустить в занос).
	var hold := 1.12 * float(grip[0]) * _gravity
	var limit := minf(float(spec["steer"]), atan(float(spec["wheelbase"]) * hold / maxf(speed * speed, 1.0)))
	var rate := maxf(limit * 5.0, 0.5)
	_steer = move_toward(_steer, steer_in * limit, rate * (1.0 if absf(steer_in) > 0.01 else 1.4) * delta)
	_steer = clampf(_steer, -limit, limit)
	steering = _steer
	_wheel_lifts()
	_sounds(throttle, hand)
	var braking := (brk > 0.6 and driver != null) or hand
	if braking != _braking:
		_braking = braking
		_update_tail()


func _wheel_lifts() -> void:
	## Движок ставит колесо чуть ниже, чем оно должно стоять (длину подвески он считает от доли пути луча,
	## а луч начинается выше точки крепления), и шина на глаз уходит в асфальт на три-четыре сантиметра.
	## Здесь считается, на сколько видимую часть колеса нужно приподнять.
	var r: float = spec["wheel_r"]
	var rest: float = spec["rest"]
	var xf := global_transform
	for w in wheels:
		var lift := 0.0
		if w.is_in_contact():
			var hard := xf * Vector3(w.position.x, _mount[w], w.position.z)
			var depth := (hard - w.get_contact_point()).dot(xf.basis.y)        # от точки крепления до дороги
			lift = clampf(r * (rest + r - depth) / (rest + 2.0 * r), 0.0, 0.12)
		_wheel_lift[w] = lerpf(_wheel_lift[w], lift, 0.35)


func _process(_delta: float) -> void:
	if freeze and _wheel_mesh.is_empty():
		return
	var up := get_global_transform_interpolated().basis.y
	for w: VehicleWheel3D in _wheel_mesh:
		# колесо вращается вокруг своей оси, поэтому «вверх» для его видимой части каждый кадр своё
		(_wheel_mesh[w] as Node3D).position = w.get_global_transform_interpolated().basis.inverse() * (up * float(_wheel_lift[w]))


func speed_kmh() -> float:
	return absf(forward_speed) * 3.6


func half_size() -> Vector3:
	return Vector3(float(spec["width"]) * 0.5, float(spec["height"]) * 0.5, float(spec["length"]) * 0.5)


func distance_to(pos: Vector3) -> float:
	## Расстояние от точки до кузова (а не до середины машины: фургон длиннее легковой).
	var q := global_transform.affine_inverse() * pos - Vector3(0.0, float(spec["height"]) * 0.5, centre.z)
	var h := half_size()
	var d := Vector3(maxf(absf(q.x) - h.x, 0.0), maxf(absf(q.y) - h.y, 0.0), maxf(absf(q.z) - h.z, 0.0))
	return d.length()


func door_point(left: bool = true) -> Vector3:
	## Где встаёт человек у двери (левая — водительская).
	var side := 1.0 if left else -1.0
	var seat: Vector3 = spec["seat"]
	return global_transform * Vector3((float(spec["width"]) * 0.5 + 0.65) * side, 0.25, seat.z - 0.15)


func seat_transform() -> Transform3D:
	## Место водителя (в осях машины).
	return Transform3D(Basis.IDENTITY, spec["seat"])
