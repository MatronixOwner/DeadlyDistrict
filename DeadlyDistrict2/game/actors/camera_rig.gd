class_name CameraRig
extends Node3D
## Камера от третьего лица: вращается мышью вокруг цели, не проходит сквозь стены,
## за рулём сама встаёт позади машины.

var target: Node3D
var yaw := 0.0
var pitch := -0.18
var cam: Camera3D
var arm: SpringArm3D
var car_mode := false
var aim := false
var _idle := 9.0                    # секунд с последнего движения мыши
var _dist := 4.2
var _height := 1.55
var _side := 0.45


func _ready() -> void:
	name = "CameraRig"
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF     # камеру двигаем сами, каждый кадр
	arm = SpringArm3D.new()
	arm.name = "Arm"
	arm.collision_mask = 1
	arm.margin = 0.2
	var probe := SphereShape3D.new()
	probe.radius = 0.22
	arm.shape = probe
	arm.spring_length = _dist
	add_child(arm)
	cam = Camera3D.new()
	cam.name = "Camera"
	cam.fov = 62.0
	cam.near = 0.12
	cam.far = 3500.0
	arm.add_child(cam)


func follow(node: Node3D, as_car: bool) -> void:
	target = node
	car_mode = as_car
	arm.clear_excluded_objects()
	if node is CollisionObject3D:
		arm.add_excluded_object((node as CollisionObject3D).get_rid())
	_idle = 9.0


func _unhandled_input(ev: InputEvent) -> void:
	if ev is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var mm := ev as InputEventMouseMotion
		var sens := 0.0022 * float(Settings.get_value("mouse_sens"))
		yaw -= mm.relative.x * sens
		pitch -= mm.relative.y * sens * (-1.0 if bool(Settings.get_value("invert_y")) else 1.0)
		pitch = clampf(pitch, -1.25, 0.7)
		_idle = 0.0


func _process(delta: float) -> void:
	if target == null or not is_instance_valid(target):
		return
	var look := Input.get_vector("look_left", "look_right", "look_up", "look_down")
	if look.length() > 0.05:
		yaw -= look.x * 2.6 * delta
		pitch = clampf(pitch - look.y * 1.8 * delta, -1.25, 0.7)
		_idle = 0.0
	_idle += delta
	var t := target.get_global_transform_interpolated()
	var want_dist := 6.6 if car_mode else (2.3 if aim else 4.2)
	var want_h := 1.45 if car_mode else (1.52 if aim else 1.55)
	var want_side := 0.0 if car_mode else (0.6 if aim else 0.45)
	var k := 1.0 - exp(-6.0 * delta)
	_dist = lerpf(_dist, want_dist, k)
	_height = lerpf(_height, want_h, k)
	_side = lerpf(_side, want_side, k)
	if car_mode and _idle > 1.2 and target is RigidBody3D:
		# за рулём камера сама поворачивается по ходу машины
		var v := (target as RigidBody3D).linear_velocity
		var hv := Vector2(v.x, v.z)
		if hv.length() > 2.0:
			var want := atan2(-hv.x, -hv.y)
			yaw = lerp_angle(yaw, want, 1.0 - exp(-2.4 * delta))
			pitch = lerpf(pitch, -0.2, 1.0 - exp(-1.5 * delta))
	cam.fov = lerpf(cam.fov, 50.0 if (aim and not car_mode) else 62.0, 1.0 - exp(-9.0 * delta))
	global_position = t.origin + Vector3(0.0, _height, 0.0)
	rotation = Vector3(pitch, yaw, 0.0)
	arm.position = Vector3(_side, 0.0, 0.0)
	arm.spring_length = _dist
	if target is Player:
		(target as Player).look_yaw = yaw
		(target as Player).aim_pitch = pitch
