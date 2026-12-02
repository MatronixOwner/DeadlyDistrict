class_name World
extends Node3D
## Мир игры: район, небо, герой, транспорт.

var plan := CityPlan.new()
var builder := CityBuilder.new()
var sky: DayNight
var city: Node3D
var build_ms := 0


func build(seed: int = 1) -> void:
	name = "World"
	var t0 := Time.get_ticks_msec()
	plan.generate(seed)
	sky = DayNight.new()
	add_child(sky)
	city = builder.build(plan, self)
	build_ms = Time.get_ticks_msec() - t0
	print("DD2 мир: %s; домов %d; построен за %d мс" % [plan.describe(), builder.buildings.size(), build_ms])


func ground(x: float, z: float) -> float:
	## Высота земли (дороги) в точке мира.
	return plan.height(Vector2(x, z))


func spawn_point() -> Transform3D:
	## Где появляется герой: тротуар у площади, лицом к центру.
	var e := plan.edges[0]
	for cand in plan.edges:
		if cand.kind == "avenue":
			e = cand
			break
	var i := mini(4, e.centre.size() - 1)
	var p := e.right[i] + (e.right[i] - e.centre[i]).normalized() * 2.0
	var pos := Vector3(p.x, plan.height(p) + CityBuilder.CURB + 0.05, p.y)
	return Transform3D(Basis.IDENTITY, pos)
