class_name Car
extends VehicleBody3D
## Легковая машина: физика с подвеской на четырёх колёсах, двигатель, тормоза, руль, фары.
##
## Оси машины (так устроен VehicleBody3D): перёд — +Z, левый борт — +X, верх — +Y.

const LAYER_WORLD := 1
const LAYER_PLAYER := 2
const LAYER_CAR := 4

var driver: Player = null
var spec := {
	"mass": 1350.0, "length": 4.3, "width": 1.78, "height": 1.42,
	"wheelbase": 2.62, "track": 1.52, "wheel_r": 0.33,
	"force": 4300.0, "top_speed": 47.0, "brake": 85.0, "steer": 0.6,
	"color": Color(0.55, 0.06, 0.07), "model": "",
}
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


func setup(p_spec: Dictionary = {}) -> Car:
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


func _visual() -> void:
	var path: String = spec["model"]
	if path != "" and ResourceLoader.exists(path):
		var ps: PackedScene = load(path)
		var model := ps.instantiate()
		model.name = "Model"
		add_child(model)
		# колёса модели переезжают на подвеску
		for w in wheels:
			var src := model.find_child(String(w.name), true, false) as Node3D
			if src != null:
				src.get_parent().remove_child(src)
				w.add_child(src)
				src.transform = Transform3D.IDENTITY
		return
	_placeholder()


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
	for side: float in [1.0, -1.0]:
		var sl := SpotLight3D.new()
		sl.position = Vector3(width * 0.34 * side, 0.68, length * 0.5 + 0.02)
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
			q.name = "LampPlaceholder"
			q.visible = spec["model"] == ""
			add_child(q)


func set_lights(on: bool) -> void:
	lights_on = on
	for sl in _head:
		sl.visible = on
	_lamp_mat.emission_energy_multiplier = 6.0 if on else 0.0
	_update_tail()


func _update_tail() -> void:
	_tail_mat.emission_energy_multiplier = 5.0 if _braking else (1.2 if lights_on else 0.0)


func _physics_process(delta: float) -> void:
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
