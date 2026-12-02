class_name Car
extends VehicleBody3D
## Легковая машина: физика с подвеской на четырёх колёсах, двигатель, тормоза, руль, фары.
##
## Оси машины (так устроен VehicleBody3D): перёд — +Z, левый борт — +X, верх — +Y.

const LAYER_WORLD := 1
const LAYER_PLAYER := 2
const LAYER_CAR := 4

const MODELS := "res://assets/models/cars/"

## Виды машин.  seat — где сидит водитель (влево, вверх, вперёд от середины машины на земле);
## head и tail — фары и задние фонари (половина расстояния между ними, высота, вынос от середины).
const KINDS := {
	"hatch": {"model": "hatch", "name": "Стриж", "mass": 1280.0, "wheel_r": 0.32, "force": 4700.0, "top_speed": 50.0,
		"seat": Vector3(0.37, 0.02, 0.3), "head": Vector3(0.68, 0.67, 1.9), "tail": Vector3(0.76, 0.91, -1.82)},
}

var driver: Player = null
var kind := ""
var spec := {
	"mass": 1350.0, "length": 4.3, "width": 1.78, "height": 1.42,
	"wheelbase": 2.62, "track": 1.52, "wheel_r": 0.33,
	"force": 4300.0, "top_speed": 47.0, "brake": 85.0, "steer": 0.6,
	"color": Color(0.55, 0.06, 0.07), "model": "", "name": "Машина",
	"seat": Vector3(0.36, 0.3, -0.15), "head": Vector3(0.6, 0.7, 2.1), "tail": Vector3(0.6, 0.75, -2.1),
}
var model: Node3D = null
var _wheel_pos := {}                # имя колеса -> где оно стоит в модели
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
	collision_mask = LAYER_WORLD | LAYER_PLAYER | LAYER_CAR
	mass = spec["mass"]
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0.0, 0.38, 0.05)
	linear_damp = 0.02
	angular_damp = 0.25
	continuous_cd = true
	_load_model()
	var length: float = spec["length"]
	var width: float = spec["width"]
	var height: float = spec["height"]
	# корпус для физики: низ и кабина
	var low := BoxShape3D.new()
	low.size = Vector3(width, height * 0.5, length)
	var c1 := CollisionShape3D.new()
	c1.shape = low
	c1.position = Vector3(0.0, 0.28 + height * 0.25, 0.0)
	add_child(c1)
	var top := BoxShape3D.new()
	top.size = Vector3(width * 0.84, height * 0.42, length * 0.5)
	var c2 := CollisionShape3D.new()
	c2.shape = top
	c2.position = Vector3(0.0, 0.28 + height * 0.5 + height * 0.21, -length * 0.06)
	add_child(c2)
	_wheels()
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
	for zi in 2:
		for xi in 2:
			var w := VehicleWheel3D.new()
			var is_front := zi == 0
			w.name = "Wheel%s%s" % ["F" if is_front else "R", "L" if xi == 0 else "R"]
			w.position = Vector3(tr * 0.5 * (1.0 if xi == 0 else -1.0), r + 0.24, wb * 0.5 * (1.0 if is_front else -1.0))
			if _wheel_pos.has(String(w.name)):
				# подвеска в покое просаживается на десять сантиметров: точка крепления — выше оси колеса модели
				var wp: Vector3 = _wheel_pos[String(w.name)]
				w.position = Vector3(wp.x, wp.y + 0.1, wp.z)
			w.wheel_radius = r
			w.wheel_rest_length = 0.2
			w.suspension_travel = 0.22
			w.suspension_stiffness = 42.0
			w.damping_compression = 2.4
			w.damping_relaxation = 3.7
			w.suspension_max_force = 24000.0
			w.wheel_friction_slip = 2.4 if is_front else 2.2
			w.wheel_roll_influence = 0.22
			w.use_as_steering = is_front
			w.use_as_traction = is_front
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
	var body := model.find_child("Body", true, false) as MeshInstance3D
	if body != null:
		var box := body.mesh.get_aabb()
		spec["length"] = box.size.z
		spec["width"] = minf(box.size.x, 1.95)
		spec["height"] = box.end.y - 0.28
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
			q.position = Vector3(width * 0.34 * side, 0.7, (length * 0.5 + 0.005) * (1.0 if is_front else -1.0))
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
	var force: float = spec["force"]
	var top: float = spec["top_speed"]
	var eng := 0.0
	var brk := 0.0
	if throttle > 0.01:
		if forward_speed < -0.8:
			brk = throttle                              # едем назад, жмём «вперёд» — сначала тормозим
		else:
			eng = force * throttle * clampf(1.0 - speed / top, 0.0, 1.0)
			eng *= 1.0 + 0.35 * (1.0 - smoothstep(0.0, 12.0, speed))    # с места — бодрее
	if brake_in > 0.01:
		if forward_speed > 0.8:
			brk = maxf(brk, brake_in)
		else:
			eng = -force * 0.55 * brake_in * clampf(1.0 - speed / 14.0, 0.0, 1.0)   # задний ход
	if driver == null:
		brk = 0.35                                      # машина без водителя стоит на передаче
	engine_force = eng
	brake = brk * float(spec["brake"])
	for w in rear:
		w.brake = (float(spec["brake"]) * 1.6) if hand else 0.0
		w.wheel_friction_slip = 1.15 if hand else 2.2   # ручник: задние колёса скользят
	var limit := lerpf(float(spec["steer"]), 0.085, smoothstep(2.0, 40.0, speed))
	_steer = move_toward(_steer, steer_in * limit, (2.6 if absf(steer_in) > 0.01 else 3.6) * delta)
	steering = _steer
	_sounds(throttle, hand)
	var braking := brk > 0.05 or hand
	if braking != _braking:
		_braking = braking
		_update_tail()


func speed_kmh() -> float:
	return absf(forward_speed) * 3.6


func door_point(left: bool = true) -> Vector3:
	## Где встаёт человек у двери (левая — водительская).
	var side := 1.0 if left else -1.0
	return global_transform * Vector3((float(spec["width"]) * 0.5 + 0.65) * side, 0.25, 0.1)


func seat_transform() -> Transform3D:
	## Место водителя (в осях машины).
	return Transform3D(Basis.IDENTITY, spec["seat"])
