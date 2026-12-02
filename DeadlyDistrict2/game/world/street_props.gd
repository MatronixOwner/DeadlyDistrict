class_name StreetProps
extends RefCounted
## Улица: фонари (со светом), деревья, урны, гидранты, скамейки, шкафы.
##
## Одинаковые предметы рисуются пачками (MultiMesh), пачки разбиты по клеткам 120 × 120 м — так видеокарта
## получает их за несколько обращений, а то, что вне кадра или слишком далеко, не рисуется вовсе.

const DIR := "res://assets/models/props/"
const CELL := 120.0
const LAMP_SCALE := 1.25
const LAMP_LIGHT_Y := 3.45 * LAMP_SCALE

var plan: CityPlan
var root: Node3D
var body: StaticBody3D
var rng := RandomNumberGenerator.new()
var lights: Array[OmniLight3D] = []
var lamp_points: Array[Vector3] = []
var _glow: Array[StandardMaterial3D] = []
var _batches := {}                  # [имя, клетка] -> Array[Transform3D]
var _meshes := {}
var counts := {}


func build(p_plan: CityPlan, parent: Node3D, buildings: Array[Dictionary]) -> void:
	plan = p_plan
	rng.seed = plan.seed * 104729 + 3
	root = Node3D.new()
	root.name = "Street"
	parent.add_child(root)
	body = StaticBody3D.new()
	body.name = "StreetBody"
	body.collision_layer = 1
	body.collision_mask = 0
	root.add_child(body)
	for f in plan.faces:
		_along(f.poly, f, false)
	if plan.outer != null:
		var o := plan.outer.poly.duplicate()
		o.reverse()
		_along(o, null, true)
	_greens(buildings)
	_outskirts()
	_flush()
	_lights()


func _y(p: Vector2) -> float:
	return plan.height(p) + CityBuilder.CURB


func _along(poly: PackedVector2Array, f: CityPlan.Face, outside: bool) -> void:
	## Обойти бордюр квартала и расставить вдоль него уличную мебель.
	var cum := Geo.cumulative(poly)
	var n := poly.size()
	var total := cum[n - 1] + poly[n - 1].distance_to(poly[0])
	if total < 40.0:
		return
	var closed := poly.duplicate()
	closed.append(poly[0])
	var ccum := Geo.cumulative(closed)
	var island := f != null and f.kind == "island"
	var wide := f != null and f.sidewalk >= 3.9
	var step := 23.0
	var count := maxi(2, int(round(total / step)))
	var phase := rng.randf()
	for i in count:
		var s := total * (i + phase) / count
		var p := Geo.point_at(closed, ccum, s)
		var a := Geo.point_at(closed, ccum, fposmod(s - 3.0, total))
		var b := Geo.point_at(closed, ccum, fposmod(s + 3.0, total))
		var d := (b - a).normalized()
		# на скруглении у перекрёстка ничего не ставим: там переход
		var bend := absf((p - a).normalized().cross((b - p).normalized()))
		if bend > 0.16:
			continue
		var inward := Geo.perp(d) * (-1.0 if outside else 1.0)
		var yaw := atan2(inward.x, inward.y)                # предмет «спиной» к домам, лицом — см. ниже
		var lp := p + inward * 0.75
		_add("lamp", lp, yaw + PI * 0.5, LAMP_SCALE)
		lamp_points.append(Vector3(lp.x, _y(lp) + LAMP_LIGHT_Y, lp.y))
		_cyl(Vector3(lp.x, _y(lp) + 2.0, lp.y), 0.13, 4.0)
		if island:
			continue
		# между фонарями — что-нибудь ещё
		var s2 := s + total / count * 0.5
		var p2 := Geo.point_at(closed, ccum, fposmod(s2, total))
		var a2 := Geo.point_at(closed, ccum, fposmod(s2 - 3.0, total))
		var b2 := Geo.point_at(closed, ccum, fposmod(s2 + 3.0, total))
		var d2 := (b2 - a2).normalized()
		if absf((p2 - a2).normalized().cross((b2 - p2).normalized())) > 0.12:
			continue
		var in2 := Geo.perp(d2) * (-1.0 if outside else 1.0)
		var yaw2 := atan2(in2.x, in2.y)
		var roll := rng.randf()
		if wide and roll < 0.55:
			var tp := p2 + in2 * 1.5
			_tree(tp)
		elif roll < 0.3:
			var q := p2 + in2 * 0.7
			_add("bin", q, rng.randf_range(0.0, TAU), 1.0)
			_box(Vector3(q.x, _y(q) + 0.45, q.y), Vector3(0.6, 0.9, 0.6), 0.0)
			if rng.randf() < 0.35:
				var q2 := q + d2 * 0.75 + in2 * 0.1
				_add("bag", q2, rng.randf_range(0.0, TAU), rng.randf_range(0.9, 1.2))
		elif roll < 0.42:
			var q := p2 + in2 * 0.6
			_add("hydrant", q, yaw2, 1.0)
			_cyl(Vector3(q.x, _y(q) + 0.4, q.y), 0.16, 0.8)
		elif roll < 0.62 and not outside and f != null and f.kind == "block":
			var q := p2 + in2 * (f.sidewalk - 0.55)
			_add("bench", q, yaw2 + PI, 1.25)
			_box(Vector3(q.x, _y(q) + 0.45, q.y), Vector3(1.45, 0.9, 0.6), yaw2)
		elif roll < 0.72 and not outside and f != null and f.kind == "block":
			var q := p2 + in2 * (f.sidewalk - 0.35)
			_add("box", q, yaw2 + PI, 1.0)
			_box(Vector3(q.x, _y(q) + 0.55, q.y), Vector3(0.55, 1.1, 0.45), yaw2)


func _greens(buildings: Array[Dictionary]) -> void:
	## Сад, сквер на площади и дворы.
	for f in plan.faces:
		if f.lots.is_empty():
			continue
		var lot := f.lots[0]
		if f.kind == "park" or f.kind == "island":
			var inner := Geo.inset(lot, 3.5)
			if inner.is_empty():
				continue
			var area := absf(Geo.signed_area(inner[0]))
			var want := int(area / (95.0 if f.kind == "park" else 60.0))
			_scatter(inner[0], want, 6.5, [])
		elif f.kind == "block":
			var rects: Array[PackedVector2Array] = []
			for b in buildings:
				if int(b["face"]) == f.id:
					var grown := Geometry2D.offset_polygon(b["rect"], 3.0)
					if not grown.is_empty():
						rects.append(grown[0])
			var inner := Geo.inset(lot, 4.0)
			if inner.is_empty():
				continue
			_scatter(inner[0], int(absf(Geo.signed_area(inner[0])) / 700.0), 8.0, rects)


func _outskirts() -> void:
	## Рощи за городом: без них район стоял бы посреди голого поля.
	if plan.outer == null:
		return
	var edge := plan.outer.poly
	var made := 0
	var tries := 0
	while made < 46 and tries < 600:
		tries += 1
		var ang := rng.randf_range(0.0, TAU)
		var dir := Vector2(cos(ang), sin(ang))
		var r0 := Geo.ray_hit(edge, Vector2.ZERO, dir)
		if r0 < 0.0:
			continue
		var centre := dir * (r0 + rng.randf_range(22.0, 260.0))
		if plan.coast_y(centre.x) - centre.y < 30.0:
			continue                                    # у воды и в море деревья не растут
		made += 1
		for _k in rng.randi_range(3, 9):
			var p := centre + Vector2(rng.randf_range(-16.0, 16.0), rng.randf_range(-16.0, 16.0))
			if plan.coast_y(p.x) - p.y < 20.0 or Geo.ray_hit(edge, Vector2.ZERO, p.normalized()) + 12.0 > p.length():
				continue
			var variant := rng.randi() % 3
			var s := rng.randf_range(0.9, 1.5)
			var cell := Vector2i(floori(p.x / CELL), floori(p.y / CELL))
			var key := ["tree%d" % variant, cell]
			if not _batches.has(key):
				_batches[key] = []
			var basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3.ONE * s)
			(_batches[key] as Array).append(Transform3D(basis, Vector3(p.x, plan.height(p) - 0.05, p.y)))
			counts["wild"] = int(counts.get("wild", 0)) + 1


func _scatter(poly: PackedVector2Array, want: int, spacing: float, avoid: Array[PackedVector2Array]) -> void:
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for p in poly:
		lo = lo.min(p)
		hi = hi.max(p)
	var placed: Array[Vector2] = []
	var tries := 0
	while placed.size() < want and tries < want * 30:
		tries += 1
		var p := Vector2(rng.randf_range(lo.x, hi.x), rng.randf_range(lo.y, hi.y))
		if not Geo.inside(poly, p):
			continue
		var ok := true
		for q in placed:
			if q.distance_squared_to(p) < spacing * spacing:
				ok = false
				break
		if ok:
			for r in avoid:
				if Geo.inside(r, p):
					ok = false
					break
		if ok:
			placed.append(p)
			_tree(p)


func _tree(p: Vector2) -> void:
	var variant := rng.randi() % 3
	var s := rng.randf_range(0.82, 1.2)
	_add("tree%d" % variant, p, rng.randf_range(0.0, TAU), s, -0.05)
	_cyl(Vector3(p.x, _y(p) + 1.5, p.y), 0.24 * s, 3.0)


# ----------------------------------------------------------------------
func _add(name: String, p: Vector2, yaw: float, scale: float, sink: float = 0.0) -> void:
	var cell := Vector2i(floori(p.x / CELL), floori(p.y / CELL))
	var key := [name, cell]
	if not _batches.has(key):
		_batches[key] = []
	var basis := Basis(Vector3.UP, yaw).scaled(Vector3.ONE * scale)
	(_batches[key] as Array).append(Transform3D(basis, Vector3(p.x, _y(p) + sink, p.y)))
	counts[name] = int(counts.get(name, 0)) + 1


func _mesh(name: String) -> Mesh:
	if _meshes.has(name):
		return _meshes[name]
	var mesh: Mesh = null
	if name.begins_with("tree"):
		var v := int(name.substr(4))
		mesh = TreeGen.make(100 + v * 17, [8.0, 9.5, 7.0][v], [3.0, 3.6, 2.7][v])
	else:
		var path := DIR + name + "/" + name + ".gltf"
		if ResourceLoader.exists(path):
			var inst := (load(path) as PackedScene).instantiate()
			var mi := inst.find_child("*", true, false) as MeshInstance3D
			for n in inst.find_children("*", "MeshInstance3D", true, false):
				mi = n as MeshInstance3D
				break
			if mi != null:
				mesh = mi.mesh
				if name == "lamp":
					_lamp_glow(mesh)
			inst.free()
	_meshes[name] = mesh
	return mesh


func _lamp_glow(mesh: Mesh) -> void:
	## Стёкла и лампа фонаря светятся ночью: их материалы запоминаются, яркость ставит update().
	for i in mesh.get_surface_count():
		var m := mesh.surface_get_material(i) as StandardMaterial3D
		if m == null:
			continue
		var nm := m.resource_name.to_lower()
		if nm.contains("bulb") or nm.contains("glass"):
			m.emission_enabled = true
			m.emission = Color(1.0, 0.78, 0.5)
			m.emission_energy_multiplier = 0.0
			_glow.append(m)


func _flush() -> void:
	for key: Array in _batches:
		var name: String = key[0]
		var mesh := _mesh(name)
		if mesh == null:
			continue
		var list: Array = _batches[key]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		mm.instance_count = list.size()
		for i in list.size():
			mm.set_instance_transform(i, list[i])
		var mi := MultiMeshInstance3D.new()
		mi.name = "%s_%d_%d" % [name, (key[1] as Vector2i).x, (key[1] as Vector2i).y]
		mi.multimesh = mm
		var is_tree := name.begins_with("tree")
		mi.visibility_range_end = 900.0 if is_tree else (420.0 if name == "lamp" else 170.0)
		mi.visibility_range_end_margin = 20.0
		mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
		if not is_tree and name != "lamp" and name != "bench":
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(mi)


func _lights() -> void:
	for p in lamp_points:
		var l := OmniLight3D.new()
		l.position = p
		l.omni_range = 17.0
		l.omni_attenuation = 1.1
		l.light_color = Color(1.0, 0.8, 0.56)
		l.light_energy = 0.0
		l.light_specular = 0.6
		l.shadow_enabled = false
		l.distance_fade_enabled = true
		l.distance_fade_begin = 70.0
		l.distance_fade_length = 20.0
		l.visible = false
		l.light_bake_mode = Light3D.BAKE_DISABLED
		root.add_child(l)
		lights.append(l)


func update(night: float, reach: float) -> void:
	## Ночь: фонари загораются.  reach — на каком расстоянии от камеры они светят по-настоящему.
	var on := night > 0.12
	var e := smoothstep(0.12, 0.6, night)
	for l in lights:
		l.visible = on
		l.light_energy = 3.2 * e
		l.distance_fade_begin = reach
		l.distance_fade_length = reach * 0.3
	for m in _glow:
		m.emission_energy_multiplier = 7.0 * e


func _cyl(at: Vector3, radius: float, height: float) -> void:
	var s := CylinderShape3D.new()
	s.radius = radius
	s.height = height
	var cs := CollisionShape3D.new()
	cs.shape = s
	cs.position = at
	body.add_child(cs)


func _box(at: Vector3, size: Vector3, yaw: float) -> void:
	var s := BoxShape3D.new()
	s.size = size
	var cs := CollisionShape3D.new()
	cs.shape = s
	cs.transform = Transform3D(Basis(Vector3.UP, yaw), at)
	body.add_child(cs)
