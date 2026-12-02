class_name CityBuilder
extends RefCounted
## Строит район по плану: дороги, тротуары, участки, дома, окрестности, воду.
##
## Слои земли нигде не лежат друг на друге: дорога, тротуар и двор — соседние куски одной поверхности
## с общими вершинами на границах.  Разметку рисует шейдер дороги.  Поэтому здесь нечему «мерцать».

const CURB := 0.15                  # высота бордюра
const PARAPET := 0.9

const STYLES := [
	# штукатурка с поясами: центр
	{"mat": "facade_plaster", "bay": 3.2, "fh": 3.3, "gf": 4.4, "ww": 0.42, "wh": 0.56, "style": 2.0,
		"tints": [Color(0.86, 0.78, 0.62), Color(0.78, 0.67, 0.56), Color(0.72, 0.76, 0.70), Color(0.87, 0.84, 0.77),
			Color(0.71, 0.61, 0.53), Color(0.80, 0.72, 0.68)]},
	# кирпич
	{"mat": "facade_brick", "bay": 3.0, "fh": 3.1, "gf": 4.0, "ww": 0.45, "wh": 0.52, "style": 0.0,
		"tints": [Color(1.0, 1.0, 1.0), Color(0.92, 0.88, 0.86), Color(1.05, 0.98, 0.9), Color(0.85, 0.82, 0.8)]},
	# панельные дома
	{"mat": "facade_concrete", "bay": 3.4, "fh": 2.9, "gf": 3.4, "ww": 0.58, "wh": 0.5, "style": 1.0,
		"tints": [Color(0.95, 0.95, 0.93), Color(1.0, 0.97, 0.9), Color(0.86, 0.9, 0.95), Color(0.98, 0.95, 0.85)]},
	# стеклянные башни
	{"mat": "facade_glass", "bay": 1.7, "fh": 3.7, "gf": 5.2, "ww": 0.9, "wh": 0.9, "style": 0.0,
		"tints": [Color(0.16, 0.18, 0.2), Color(0.12, 0.15, 0.17), Color(0.2, 0.2, 0.21)]},
]

var plan: CityPlan
var rng := RandomNumberGenerator.new()
var root: Node3D
var buildings: Array[Dictionary] = []    # {rect, base, top, style, face}
var _ramps := PackedVector3Array()       # скаты бордюров (только для физики)
var stats := {}


func v3(p: Vector2, lift: float = 0.0) -> Vector3:
	return Vector3(p.x, plan.height(p) + lift, p.y)


func build(p_plan: CityPlan, parent: Node) -> Node3D:
	plan = p_plan
	rng.seed = plan.seed * 7919 + 13
	root = Node3D.new()
	root.name = "City"
	parent.add_child(root)
	var mats := Mats.all()

	var g := MeshKit.new()
	_roads(g)
	_blocks(g)
	_outside(g)
	var ground := MeshInstance3D.new()
	ground.name = "Ground"
	ground.mesh = g.build(mats)
	ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF      # земля теней не отбрасывает
	root.add_child(ground)
	var gb := StaticBody3D.new()
	gb.name = "GroundBody"
	var gs := ConcavePolygonShape3D.new()
	# Для физики бордюр — не отвесная ступенька, а короткий скат (см. _kerb_ramp): колесо въезжает на него
	# плавно, как настоящее круглое колесо, а не «прыгает» на пятнадцать сантиметров за один шаг.
	var keys := g.order.filter(func(k: String) -> bool: return k != "curb")
	var solid := g.faces(keys)
	solid.append_array(_ramps)
	gs.set_faces(solid)
	gs.backface_collision = true
	var gc := CollisionShape3D.new()
	gc.shape = gs
	gb.add_child(gc)
	gb.collision_layer = 1
	gb.collision_mask = 0
	root.add_child(gb)

	_buildings(mats)
	_water(mats)
	stats["ground_tris"] = g.faces().size() / 3
	stats["buildings"] = buildings.size()
	return root


# ----------------------------------------------------------------------
# дороги
# ----------------------------------------------------------------------
func _roads(mk: MeshKit) -> void:
	for e in plan.edges:
		var n := e.centre.size()
		var kind := 1.0                         # 1 — с «зебрами» и стоп-линиями
		if e.kind == "ring":
			kind = 0.0
		var c0 := Color(e.lanes, 1.0 if e.oneway else 0.0, e.hw, kind)
		var total := e.dist[n - 1] - e.dist[0]
		var li := PackedInt32Array()
		var ri := PackedInt32Array()
		for i in n:
			var d0 := e.dist[i] - e.dist[0]
			var second := Vector2(d0, total - d0)
			ri.append(mk.vertex("road", v3(e.right[i]), Vector3.UP, Vector2(-e.hw, e.dist[i]), second, Color.WHITE, Vector3.RIGHT, c0))
			li.append(mk.vertex("road", v3(e.left[i]), Vector3.UP, Vector2(e.hw, e.dist[i]), second, Color.WHITE, Vector3.RIGHT, c0))
		for i in n - 1:
			mk.plan_tri("road", ri[i], ri[i + 1], li[i + 1])
			mk.plan_tri("road", ri[i], li[i + 1], li[i])
	for nd in plan.nodes:
		var poly := plan.junction_polygon(nd)
		if poly.size() < 3 or absf(Geo.signed_area(poly)) < 0.5:
			continue
		var none := Color(0, 0, 0, 0)
		var c := mk.vertex("road", v3(nd.pos), Vector3.UP, Vector2.ZERO, Vector2.ZERO, Color.WHITE, Vector3.RIGHT, none)
		var ids := PackedInt32Array()
		for p in poly:
			ids.append(mk.vertex("road", v3(p), Vector3.UP, Vector2.ZERO, Vector2.ZERO, Color.WHITE, Vector3.RIGHT, none))
		for i in poly.size():
			mk.plan_tri("road", c, ids[i], ids[(i + 1) % poly.size()])


# ----------------------------------------------------------------------
# кварталы: бордюр, тротуар, участок
# ----------------------------------------------------------------------
const KERB_RAMP := 0.32             # ширина ската бордюра для физики, м


func _kerb_ramp(poly: PackedVector2Array) -> void:
	## Скат вдоль бордюра: от дороги (в KERB_RAMP метрах от бордюра) до верха бордюра.
	## Контур обходится так, что дорога — справа по ходу.
	var n := poly.size()
	if n < 3:
		return
	var low := PackedVector3Array()
	var high := PackedVector3Array()
	for i in n:
		var p := poly[i]
		var d0 := (p - poly[(i + n - 1) % n]).normalized()
		var d1 := (poly[(i + 1) % n] - p).normalized()
		var n0 := Vector2(d0.y, -d0.x)
		var n1 := Vector2(d1.y, -d1.x)
		var m := n0 + n1
		if m.length() < 1e-3:
			m = n1
		m = m.normalized()
		var q := p + m * (KERB_RAMP / maxf(m.dot(n1), 0.5))        # на углах скат не рвётся: точки сдвинуты по биссектрисе
		high.append(Vector3(p.x, plan.height(p) + CURB, p.y))
		low.append(Vector3(q.x, plan.height(q) - 0.012, q.y))
	for i in n:
		var j := (i + 1) % n
		_ramps.append_array([low[i], high[i], high[j], low[i], high[j], low[j]])


func _blocks(mk: MeshKit) -> void:
	for f in plan.faces:
		var poly := f.poly
		var n := poly.size()
		_kerb_ramp(poly)
		for i in n:
			var p := poly[i]
			var q := poly[(i + 1) % n]
			var hp := plan.height(p)
			var hq := plan.height(q)
			mk.wall("curb", p, q, hp - 0.08, hp + CURB, hq - 0.08, hq + CURB)
		if f.lots.size() == 1:
			var lot := f.lots[0]
			_ring(mk, "sidewalk", poly, lot, CURB, CURB)
			if f.kind == "park" or f.kind == "island":
				_fill(mk, "grass", lot, CURB)
			else:
				# у домов — та же плитка, что на тротуаре (дома стоят по ломаной, а тротуар изогнут: между
				# ними остаётся клин); во дворе, в глубине квартала, — асфальт
				var yard := Geo.inset(lot, 3.0)
				if yard.size() == 1:
					_ring(mk, "sidewalk", lot, yard[0], CURB, CURB)
					_fill(mk, "lot", yard[0], CURB)
				else:
					_fill(mk, "sidewalk", lot, CURB)
		else:
			_fill(mk, "sidewalk", poly, CURB)


func _ring(mk: MeshKit, key: String, outer: PackedVector2Array, inner: PackedVector2Array, lift_o: float, lift_i: float) -> void:
	var idx := Geo.zip_rings(outer, inner)
	var ids := PackedInt32Array()
	for p in outer:
		ids.append(mk.vertex(key, v3(p, lift_o), Vector3.UP, p))
	for p in inner:
		ids.append(mk.vertex(key, v3(p, lift_i), Vector3.UP, p))
	var k := 0
	while k + 2 < idx.size():
		mk.plan_tri(key, ids[idx[k]], ids[idx[k + 1]], ids[idx[k + 2]])
		k += 3


func _fill(mk: MeshKit, key: String, poly: PackedVector2Array, lift: float, grid: float = 9.0) -> void:
	## Многоугольник с точками внутри (сеткой): поверхность следует рельефу, а не тянется плоскостью
	## от края до края.
	var pts := poly.duplicate()
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for p in poly:
		lo = lo.min(p)
		hi = hi.max(p)
	var inner := Geo.inset(poly, grid * 0.45)
	var x := lo.x + grid * 0.5
	while x < hi.x:
		var y := lo.y + grid * 0.5
		while y < hi.y:
			var p := Vector2(x, y)
			for ip in inner:
				if Geo.inside(ip, p):
					pts.append(p)
					break
			y += grid
		x += grid
	var idx := Geometry2D.triangulate_delaunay(pts)
	var ids := PackedInt32Array()
	for p in pts:
		ids.append(mk.vertex(key, v3(p, lift), Vector3.UP, p))
	var k := 0
	while k + 2 < idx.size():
		var a := pts[idx[k]]
		var b := pts[idx[k + 1]]
		var c := pts[idx[k + 2]]
		k += 3
		if not Geo.inside(poly, (a + b + c) / 3.0):
			continue
		if (b - a).cross(c - a) > 0.0:
			mk.plan_tri(key, ids[idx[k - 3]], ids[idx[k - 2]], ids[idx[k - 1]])
		else:
			mk.plan_tri(key, ids[idx[k - 3]], ids[idx[k - 1]], ids[idx[k - 2]])


# ----------------------------------------------------------------------
# снаружи района: внешний тротуар и земля до горизонта
# ----------------------------------------------------------------------
func _outside(mk: MeshKit) -> void:
	if plan.outer == null:
		return
	_kerb_ramp(plan.outer.poly)                 # обход по часовой: дорога (район) — справа по ходу
	var o := plan.outer.poly.duplicate()
	o.reverse()                                 # теперь против часовой: район — слева по ходу
	var n := o.size()
	for i in n:
		var p := o[i]
		var q := o[(i + 1) % n]
		var hp := plan.height(p)
		var hq := plan.height(q)
		mk.wall("curb", q, p, hq - 0.08, hq + CURB, hp - 0.08, hp + CURB)     # лицом к дороге, то есть внутрь
	var o2 := PackedVector2Array()
	var best := 0.0
	for cand: PackedVector2Array in Geometry2D.offset_polygon(o, 4.0, Geometry2D.JOIN_ROUND):
		var a := absf(Geo.signed_area(cand))
		if a > best:
			best = a
			o2 = Geo.ccw(cand)
	if o2.is_empty():
		return
	_ring(mk, "sidewalk", o2, o, CURB, CURB)
	# земля кольцами от тротуара наружу
	var offs: Array[float] = [0.0, 4.0, 8.0, 12.0, 16.0, 20.0, 25.0, 31.0, 38.0, 48.0, 62.0, 85.0, 130.0, 220.0, 420.0, 900.0, 2200.0]
	var m := o2.size()
	var ids: Array[PackedInt32Array] = []
	for i in m:
		var dir := o2[i].normalized()
		var col := PackedInt32Array()
		for k in offs.size():
			var p := o2[i] + dir * offs[k]
			var h := land_height(p) + CURB * maxf(0.0, 1.0 - offs[k] / 5.0)
			var sand := 1.0 - smoothstep(0.6, 2.0, h)
			# цвет умножается на текстуру травы: 1 — трава как есть, у воды — выгоревшая, под песок
			var color := Color(0.92, 0.98, 0.9).lerp(Color(1.7, 1.45, 1.0), sand)
			col.append(mk.vertex("terrain", Vector3(p.x, h, p.y), Vector3.UP, p, Vector2.ZERO, color))
		ids.append(col)
	for i in m:
		var a := ids[i]
		var b := ids[(i + 1) % m]
		for k in offs.size() - 1:
			# a — текущий луч, b — следующий против часовой; наружу — вправо по ходу
			mk.plan_tri("terrain", a[k], a[k + 1], b[k + 1])
			mk.plan_tri("terrain", a[k], b[k + 1], b[k])


func land_height(p: Vector2) -> float:
	## Высота за пределами района: то же, что в городе, плюс холмы вдали от берега.
	var h := plan.height(p)
	var d := plan.coast_y(p.x) - p.y
	var r := p.length()
	var hills := smoothstep(520.0, 1800.0, r) * smoothstep(60.0, 500.0, d)
	h += hills * (55.0 + 45.0 * sin(atan2(p.y, p.x) * 3.0 + 1.0) + 25.0 * sin(p.x * 0.004) * cos(p.y * 0.005))
	return h


# ----------------------------------------------------------------------
# дома
# ----------------------------------------------------------------------
func _buildings(mats: Dictionary) -> void:
	var mk := MeshKit.new()
	var body := StaticBody3D.new()
	body.name = "BuildingsBody"
	body.collision_layer = 1
	body.collision_mask = 0
	var occ := Node3D.new()
	occ.name = "Occluders"
	for f in plan.faces:
		if f.kind != "block":
			continue
		for lot in f.lots:
			_lot(mk, body, occ, f, lot)
	var mi := MeshInstance3D.new()
	mi.name = "Buildings"
	mi.mesh = mk.build(mats)
	root.add_child(mi)
	root.add_child(body)
	root.add_child(occ)


func _zone(f: CityPlan.Face) -> Dictionary:
	## Какие дома в квартале: стиль, этажность, витрины.
	var ang := fposmod(rad_to_deg(atan2(f.centre.y, f.centre.x)), 360.0)
	if f.ring == 0:
		return {"styles": [0, 0, 1], "floors": [5, 7], "shops": 0.9, "depth": [13.0, 16.0], "gap": 0.0}
	if f.ring == 1:
		return {"styles": [0, 1, 1, 2], "floors": [4, 9], "shops": 0.6, "depth": [12.0, 16.0], "gap": 0.25}
	# внешний пояс: у восточного проспекта — деловой квартал с башнями, в остальных — жилые дома
	if ang < 40.0 or ang > 330.0:
		return {"styles": [3, 3, 2], "floors": [14, 30], "shops": 0.5, "depth": [18.0, 26.0], "gap": 0.6}
	return {"styles": [2, 2, 1], "floors": [8, 14], "shops": 0.3, "depth": [12.0, 15.0], "gap": 0.5}


func _lot(mk: MeshKit, body: StaticBody3D, occ: Node3D, f: CityPlan.Face, lot: PackedVector2Array) -> void:
	var z := _zone(f)
	var poly := Geo.simplify(Geo.ccw(lot), 1.0)
	var n := poly.size()
	var placed: Array[PackedVector2Array] = []
	for i in n:
		var a := poly[i]
		var b := poly[(i + 1) % n]
		var seg := b - a
		var length := seg.length()
		if length < 13.0:
			continue
		var d := seg / length
		var inward := Geo.perp(d)
		var t := rng.randf_range(0.3, 1.5)
		var tries := 0
		while t < length - 10.0 and tries < 60:
			tries += 1
			var style_i: int = z["styles"][rng.randi() % (z["styles"] as Array).size()]
			var tower := style_i == 3
			var w := rng.randf_range(22.0, 34.0) if tower else rng.randf_range(15.0, 32.0)
			w = minf(w, length - t - 0.3)
			if w < 11.0:
				break
			var depth := rng.randf_range(z["depth"][0], z["depth"][1])
			var p0 := a + d * t + inward * 0.05
			var rect := PackedVector2Array([p0, p0 + d * w, p0 + d * w + inward * depth, p0 + inward * depth])
			if not _fits(rect, lot, placed):
				# не помещается по глубине — пробуем мельче, потом сдвигаемся
				depth = 10.5
				rect = PackedVector2Array([p0, p0 + d * w, p0 + d * w + inward * depth, p0 + inward * depth])
				if not _fits(rect, lot, placed):
					t += 3.0
					continue
			placed.append(rect)
			var floors := rng.randi_range(z["floors"][0], z["floors"][1])
			_building(mk, body, occ, rect, STYLES[style_i], floors, rng.randf() < float(z["shops"]), f)
			t += w
			if rng.randf() < float(z["gap"]):
				t += rng.randf_range(3.0, 9.0)


func _fits(rect: PackedVector2Array, lot: PackedVector2Array, placed: Array[PackedVector2Array]) -> bool:
	var c := (rect[0] + rect[2]) * 0.5
	for i in 4:
		var p := rect[i]
		var q := rect[(i + 1) % 4]
		if not Geo.inside(lot, p.lerp(c, 0.02)) or not Geo.inside(lot, ((p + q) * 0.5).lerp(c, 0.02)):
			return false
	var shrunk := PackedVector2Array()
	for p in rect:
		shrunk.append(p.lerp(c, 0.03))
	for other in placed:
		if not Geometry2D.intersect_polygons(shrunk, other).is_empty():
			return false
	return true


func _building(mk: MeshKit, body: StaticBody3D, occ: Node3D, rect: PackedVector2Array, st: Dictionary,
		floors: int, shops: bool, f: CityPlan.Face) -> void:
	var key: String = st["mat"]
	var tints: Array = st["tints"]
	var tint: Color = tints[rng.randi() % tints.size()]
	tint = tint.lerp(Color(rng.randf(), rng.randf(), rng.randf()), 0.06)
	var fh: float = st["fh"]
	var gf: float = st["gf"]
	var seed := rng.randf() * 100.0
	var g0 := INF
	var g1 := -INF
	for p in rect:
		var h := plan.height(p)
		g0 = minf(g0, h)
		g1 = maxf(g1, h)
	# пол первого этажа — на уровне тротуара у фасада
	var base := maxf(plan.height(rect[0]), plan.height(rect[1])) + CURB
	var bottom := g0 - 0.6
	var height := gf + fh * floors + PARAPET
	var top := base + height
	var c0 := Color(st["bay"], fh, gf, seed)
	for i in 4:
		var p := rect[i]
		var q := rect[(i + 1) % 4]
		var front := i == 0
		var c1 := Color(st["ww"], st["wh"], st["style"], 1.0 if (shops and front) else 0.0)
		mk.wall(key, p, q, bottom, top, bottom, top, tint, 1.0, c0, c1, Vector2(p.distance_to(q), height), 0.0, base)
	# крыша: парапет с внутренней стороны, сама кровля ниже края стены
	var c := (rect[0] + rect[2]) * 0.5
	var inner := PackedVector2Array()
	for p in rect:
		var dir := (c - p)
		inner.append(p + dir.normalized() * 0.5)
	var roof_y := top - PARAPET + 0.15
	for i in 4:
		var p := rect[i]
		var q := rect[(i + 1) % 4]
		var pi := inner[i]
		var qi := inner[(i + 1) % 4]
		# верх парапета
		var a := mk.vertex("concrete", Vector3(p.x, top, p.y), Vector3.UP, p)
		var b := mk.vertex("concrete", Vector3(q.x, top, q.y), Vector3.UP, q)
		var cc := mk.vertex("concrete", Vector3(qi.x, top, qi.y), Vector3.UP, qi)
		var dd := mk.vertex("concrete", Vector3(pi.x, top, pi.y), Vector3.UP, pi)
		mk.plan_tri("concrete", a, b, cc)
		mk.plan_tri("concrete", a, cc, dd)
		mk.wall("concrete", qi, pi, roof_y, top, roof_y, top)          # внутренняя сторона, лицом к кровле
	var r0 := mk.vertex("roof", Vector3(inner[0].x, roof_y, inner[0].y), Vector3.UP, inner[0])
	var r1 := mk.vertex("roof", Vector3(inner[1].x, roof_y, inner[1].y), Vector3.UP, inner[1])
	var r2 := mk.vertex("roof", Vector3(inner[2].x, roof_y, inner[2].y), Vector3.UP, inner[2])
	var r3 := mk.vertex("roof", Vector3(inner[3].x, roof_y, inner[3].y), Vector3.UP, inner[3])
	mk.plan_tri("roof", r0, r1, r2)
	mk.plan_tri("roof", r0, r2, r3)
	# надстройки на крыше: выход с лестницы, вентиляция
	var d := (rect[1] - rect[0]).normalized()
	var yaw := atan2(d.y, d.x)
	var w := rect[0].distance_to(rect[1])
	var dep := rect[1].distance_to(rect[2])
	var inw := Geo.perp(d)
	var hut := rect[0] + d * (w * rng.randf_range(0.25, 0.75)) + inw * (dep * rng.randf_range(0.35, 0.65))
	mk.box("concrete", Vector3(hut.x, roof_y + 1.3, hut.y), Vector3(3.2, 2.6, 2.6), yaw, Color.WHITE)
	for _k in rng.randi_range(1, 4):
		var u := rect[0] + d * (w * rng.randf_range(0.12, 0.88)) + inw * (dep * rng.randf_range(0.2, 0.8))
		if u.distance_to(hut) > 3.5:
			mk.box("metal", Vector3(u.x, roof_y + 0.5, u.y), Vector3(1.6, 1.0, 1.1), yaw + rng.randf_range(-0.1, 0.1), Color.WHITE)
	# физика и заслон для отсечения невидимого
	var basis := Basis(Vector3(d.x, 0.0, d.y), Vector3.UP, Vector3(inw.x, 0.0, inw.y))
	var origin := Vector3(c.x, (bottom + top) * 0.5, c.y)
	var shape := BoxShape3D.new()
	shape.size = Vector3(w, top - bottom, dep)
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.transform = Transform3D(basis, origin)
	body.add_child(cs)
	var bo := BoxOccluder3D.new()
	bo.size = Vector3(w - 0.6, top - bottom - 0.6, dep - 0.6)
	var oi := OccluderInstance3D.new()
	oi.occluder = bo
	oi.transform = Transform3D(basis, origin)
	occ.add_child(oi)
	buildings.append({"rect": rect, "base": base, "top": top, "face": f.id, "style": key, "floors": floors, "shops": shops})


# ----------------------------------------------------------------------
# вода
# ----------------------------------------------------------------------
func _water(mats: Dictionary) -> void:
	var pm := PlaneMesh.new()
	pm.size = Vector2(9000.0, 9000.0)
	pm.subdivide_width = 8
	pm.subdivide_depth = 8
	var mi := MeshInstance3D.new()
	mi.name = "Sea"
	mi.mesh = pm
	mi.material_override = Mats.water()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)
