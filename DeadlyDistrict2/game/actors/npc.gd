class_name Npc
extends CharacterBody3D
## Прохожий: ходит по тротуару по своему кольцу, реагирует на выстрелы.
## Столкновения только с землёй: людей, машины и дома прохожий не замечает (так дешевле).

const GRAVITY := 15.0

var visual: Human
var route := PackedVector3Array()   # точки по тротуару (замкнутый круг)
var at := 1
var hp := 2
var dead := false
var speed := 1.2
var _dir := Vector3.ZERO
var _hit_t := 0.0


func setup(who: String, path: PackedVector3Array, from: int = 1) -> Npc:
	name = "Npc_" + who
	route = path
	at = clampi(from, 0, maxi(path.size() - 1, 0))
	var v := Human.new().setup(who)
	v.name = "Visual"
	visual = v
	add_child(v)
	if route.size() >= 2:
		_dir = (route[at] - route[at - 1]).normalized()
	return self


func _ready() -> void:
	collision_layer = 8
	collision_mask = 1
	floor_snap_length = 0.35
	floor_max_angle = deg_to_rad(50.0)
	var shape := CapsuleShape3D.new()
	shape.radius = 0.3
	shape.height = 1.75
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.position.y = 0.875
	add_child(cs)


func _physics_process(delta: float) -> void:
	if dead:
		if not is_on_floor():
			velocity.x = 0.0
			velocity.z = 0.0
			velocity.y -= GRAVITY * delta
			move_and_slide()
		return
	if _hit_t > 0.0:
		# отшатнулся от выстрела, осаживается
		_hit_t -= delta
		if not is_on_floor():
			velocity.y -= GRAVITY * delta
		move_and_slide()
		if _hit_t <= 0.0:
			velocity.x = 0.0
			velocity.z = 0.0
		return
	if route.size() < 2:
		visual.play("Idle", 0.3)
		return
	var target := route[at]
	var d2 := target - global_position
	d2.y = 0.0
	if d2.length() < 0.9:
		at = (at + 1) % route.size()
		target = route[at]
		d2 = target - global_position
		d2.y = 0.0
	_dir = d2.normalized()
	velocity.x = _dir.x * speed
	velocity.z = _dir.z * speed
	if not is_on_floor():
		velocity.y -= GRAVITY * delta
	move_and_slide()
	visual.rotation.y = lerp_angle(visual.rotation.y, atan2(_dir.x, _dir.z), 1.0 - exp(-9.0 * delta))
	visual.locomotion(speed, is_on_floor())


func shot(at_pos: Vector3, dir: Vector3) -> void:
	## В него попали.
	if dead:
		return
	hp -= 1
	if hp <= 0:
		dead = true
		collision_layer = 0       # тело на земле больше не преграда для пуль
		visual.play("Death01", 0.05)
		velocity = Vector3.ZERO
		return
	_hit_t = 0.45
	visual.play("Hit_Chest", 0.05)
	var push := Vector3(dir.x, 0.0, dir.z).normalized()
	velocity = push * 2.4
	velocity.y = 0.6
	visual.rotation.y = atan2(push.x, push.z)      # развернуться лицом к стрелку
