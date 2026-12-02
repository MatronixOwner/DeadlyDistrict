class_name Player
extends CharacterBody3D
## Герой: ходьба, бег, прыжок.  Движение — относительно камеры.

const WALK := 1.7
const JOG := 4.0
const SPRINT := 6.8
const JUMP := 4.8
const GRAVITY := 15.0
const RADIUS := 0.32
const HEIGHT := 1.78

var visual: Human
var look_yaw := 0.0                 # куда смотрит камера (ставит CameraRig)
var facing := 0.0                   # куда повёрнут герой
var in_car: Node3D = null
var control := true
var speed_h := 0.0
var has_gun := false
var aiming := false
var aim_pitch := 0.0                # наклон камеры при прицеливании (задаёт camera_rig)
var _shoot_t := 0.0
var _reload_t := 0.0
var _stride := 0.0
var _step: AudioStreamPlayer3D


func _ready() -> void:
	name = "Player"
	collision_layer = 2
	collision_mask = 1 | 4
	floor_snap_length = 0.35
	floor_max_angle = deg_to_rad(50.0)
	var shape := CapsuleShape3D.new()
	shape.radius = RADIUS
	shape.height = HEIGHT
	var cs := CollisionShape3D.new()
	cs.name = "Shape"
	cs.shape = shape
	cs.position.y = HEIGHT * 0.5
	add_child(cs)
	visual = Human.new().setup("hero")
	visual.name = "Visual"
	add_child(visual)
	give_gun()
	_step = Sound.player3d(self, "step", false, -10.0, 30.0)


func give_gun() -> void:
	## Пистолет всегда с героем.
	if has_gun or visual == null:
		return
	has_gun = true
	visual.give_gun()


func set_aim(on: bool) -> void:
	aiming = on and has_gun and in_car == null


func can_shoot() -> bool:
	return has_gun and in_car == null and _shoot_t <= 0.0 and _reload_t <= 0.0


func shoot(cam: Camera3D) -> bool:
	## Выстрел «лучом» из камеры через центр экрана.  true — стрельба состоялась.
	if not can_shoot() or visual.gun == null:
		return false
	var g := visual.gun
	if g.ammo <= 0:
		_shoot_t = 0.25
		Sound.one_shot(self, "click", -4.0, 30.0, 1.35)      # пустой щелчок
		return false
	g.ammo -= 1
	_shoot_t = 0.15
	g.kick()
	Sound.one_shot(self, "shot", 1.5, 170.0)
	var from := cam.global_position
	var dir := -cam.global_transform.basis.z
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * Weapon.RANGE, 1 | 4 | 8, [get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	var end := from + dir * Weapon.RANGE
	if hit:
		end = hit.position
		var c: Object = hit.collider
		if c is Node and (c as Node).has_method("shot"):
			(c as Node).call("shot", hit.position, dir)
		Weapon.impact(hit.position)
	Weapon.tracer(g.muzzle(), end)
	return true


func reload() -> void:
	## Перезарядка: обойма на 12 патронов.
	if not has_gun or in_car != null or _reload_t > 0.0 or visual.gun == null:
		return
	var g := visual.gun
	if g.ammo >= 12 or g.reserve <= 0:
		return
	_reload_t = 1.25
	visual.play("Pistol_Reload", 0.1)
	Sound.one_shot(self, "click", -8.0, 25.0)
	await get_tree().create_timer(1.25).timeout
	if not has_gun:
		return
	var need := 12 - g.ammo
	var take := mini(need, g.reserve)
	g.ammo += take
	g.reserve -= take
	_reload_t = 0.0


func _physics_process(delta: float) -> void:
	if in_car != null:
		global_position = in_car.global_position
		velocity = Vector3.ZERO
		if visual.gun != null:
			visual.gun.visible = false
		aiming = false
		return
	if visual.gun != null:
		visual.gun.visible = true
	_shoot_t = maxf(_shoot_t - delta, 0.0)
	var iv := Vector2.ZERO
	if control:
		iv = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var fwd := Vector3(-sin(look_yaw), 0.0, -cos(look_yaw))
	var right := Vector3(cos(look_yaw), 0.0, -sin(look_yaw))
	var dir := right * iv.x - fwd * iv.y
	var want := JOG
	if control and Input.is_action_pressed("sprint"):
		want = SPRINT
	elif control and Input.is_action_pressed("walk"):
		want = WALK
	var target := dir * want
	var floor := is_on_floor()
	var accel := 26.0 if floor else 5.0
	var hv := Vector3(velocity.x, 0.0, velocity.z).move_toward(target, accel * delta)
	velocity.x = hv.x
	velocity.z = hv.z
	if floor:
		if control and Input.is_action_just_pressed("jump"):
			velocity.y = JUMP
			visual.play("Jump_Start", 0.1)
		elif velocity.y < 0.0:
			velocity.y = 0.0
	else:
		velocity.y -= GRAVITY * delta
	move_and_slide()
	speed_h = Vector2(velocity.x, velocity.z).length()
	# шаги: чем быстрее идём, тем длиннее шаг
	if is_on_floor() and speed_h > 0.5:
		_stride += speed_h * delta
		var stride_len := lerpf(0.72, 1.25, clampf((speed_h - 1.5) / 5.0, 0.0, 1.0))
		if _stride >= stride_len:
			_stride = 0.0
			_step.pitch_scale = randf_range(0.9, 1.12)
			_step.play()
	if speed_h > 0.35:
		facing = lerp_angle(facing, atan2(velocity.x, velocity.z), 1.0 - exp(-12.0 * delta))
	if aiming:
		facing = look_yaw                       # целимся: корпус смотрит туда, куда камера
	visual.rotation.y = facing
	if has_gun and speed_h <= 0.35 and is_on_floor():
		# стоит: держит пистолет; ствол следит за наклоном камеры
		if aiming:
			visual.play("Pistol_Aim_Up" if aim_pitch > 0.3 else ("Pistol_Aim_Down" if aim_pitch < -0.3 else "Pistol_Aim_Neutral"), 0.2)
		else:
			visual.play("Pistol_Idle", 0.2)
	elif is_on_floor() or velocity.y < -1.5 or visual.current != "Jump_Start":
		visual.locomotion(speed_h, is_on_floor())


func teleport(pos: Vector3, yaw: float = 0.0) -> void:
	global_position = pos
	velocity = Vector3.ZERO
	facing = yaw
	if visual != null:
		visual.rotation.y = yaw
	reset_physics_interpolation()


func set_hidden(hidden: bool) -> void:
	visual.visible = not hidden
	collision_layer = 0 if hidden else 2
	collision_mask = 0 if hidden else (1 | 4)
