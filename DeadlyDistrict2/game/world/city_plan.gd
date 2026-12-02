class_name CityPlan
extends RefCounted
## План района: дороги как граф с кривыми рёбрами, перекрёстки, кварталы.
##
## Район не клетчатый по построению: от круглой площади в середине расходятся лучи-проспекты под разными
## углами, их пересекают неровные кольцевые улицы, а с юга всё это срезано набережной, которая повторяет
## изгиб берега.  Кварталы получаются как грани графа — такими, какими их вырезали дороги.
##
## Координаты плана: x — восток, y — юг (в мире это ось Z).  См. Geo.

const ROUNDABOUT_R := 30.0          # радиус кольца на площади (по оси проезжей части)
const SEA_GAP := 24.0               # от оси набережной до воды
const STEP := 3.0                   # шаг разбиения дорог, м


class RNode:
	var id := 0
	var pos := Vector2.ZERO
	var edges: Array[int] = []      # рёбра, по углу исходящего направления против часовой
	var dirs: Array[Vector2] = []   # исходящие направления (в том же порядке)
	var corners: Array = []         # corners[i] — угол между edges[i] и edges[i + 1]: точки от первого ко второму
	var label := ""


class REdge:
	var id := 0
	var a := 0
	var b := 0
	var hw := 3.75                  # половина ширины проезжей части
	var lanes := 2
	var oneway := false
	var kind := "street"            # avenue | street | ring | boulevard
	var name := ""
	var sidewalk := 3.0
	var pts := PackedVector2Array() # ось от a к b
	var cum := PackedFloat32Array()
	var length := 0.0
	var trim_a := 0.0               # сколько от узла занято перекрёстком
	var trim_b := 0.0
	var centre := PackedVector2Array()  # ось между перекрёстками (по ней строится полотно)
	var left := PackedVector2Array()    # левый край полотна (в тех же точках)
	var right := PackedVector2Array()
	var dist := PackedFloat32Array()    # расстояние вдоль оси от узла a


class Face:
	var id := 0
	var poly := PackedVector2Array()    # край проезжей части вокруг квартала, против часовой
	var edges: Array[int] = []
	var kind := "block"                 # block | island | park | outer
	var centre := Vector2.ZERO
	var area := 0.0
	var sidewalk := 3.0
	var ring := 0                       # пояс: 0 — у площади, 1 — средний, 2 — внешний
	var lots: Array[PackedVector2Array] = []    # участки внутри тротуара


var nodes: Array[RNode] = []
var edges: Array[REdge] = []
var faces: Array[Face] = []
var outer: Face = null                  # «внешняя грань»: всё, что снаружи района (обход по часовой)
var seed := 1
var rng := RandomNumberGenerator.new()
var _phase: Array[float] = []


# ----------------------------------------------------------------------
# форма района
# ----------------------------------------------------------------------
func coast_y(x: float) -> float:
	## Линия воды: южнее (y больше) — море.
	return 262.0 + 20.0 * sin(x / 150.0 + 0.7) + 9.0 * sin(x / 61.0 + 2.0)


func ring_r(k: int, th: float) -> float:
	## Кольцевые улицы — не окружности: радиус «гуляет» с углом.
	if k == 1:
		return 112.0 + 9.0 * sin(2.0 * th + _phase[0]) + 5.0 * sin(5.0 * th + _phase[1])
	if k == 2:
		return 208.0 + 13.0 * sin(3.0 * th + _phase[2]) + 6.0 * sin(7.0 * th + _phase[3])
	return 312.0 + 15.0 * sin(2.0 * th + _phase[4]) + 7.0 * sin(5.0 * th + _phase[5])


func _emb_r(th: float) -> float:
	## Расстояние от центра до оси набережной по лучу th (INF, если луч к морю не выходит).
	var s := sin(th)
	if s < 0.25:
		return INF
	var c := cos(th)
	var lo := 40.0
	var hi := 700.0
	if lo * s - (coast_y(lo * c) - SEA_GAP) > 0.0 or hi * s - (coast_y(hi * c) - SEA_GAP) < 0.0:
		return INF
	for _i in 40:
		var mid := (lo + hi) * 0.5
		if mid * s - (coast_y(mid * c) - SEA_GAP) > 0.0:
			hi = mid
		else:
			lo = mid
	return (lo + hi) * 0.5


func outer_r(th: float) -> float:
	## Внешний бульвар: на севере — третье кольцо, на юге — набережная; переход между ними плавный.
	var a := ring_r(3, th)
	var b := _emb_r(th)
	if b == INF:
		return a
	var k := 36.0
	var h := clampf(0.5 + 0.5 * (b - a) / k, 0.0, 1.0)
	return lerpf(b, a, h) - k * h * (1.0 - h)


func polar(r: float, th: float) -> Vector2:
	return Vector2(cos(th), sin(th)) * r


func height(p: Vector2) -> float:
	## Высота земли над морем (уровень моря — 0).  Город полого поднимается от набережной вглубь
	## и слегка «дышит» — улицы не лежат в одной плоскости.
	var d := coast_y(p.x) - p.y         # расстояние от линии воды вглубь суши
	if d < 8.0:
		return lerpf(-6.0, 2.2, smoothstep(-30.0, 8.0, d))
	var base := 2.2 + 6.5 * smoothstep(20.0, 520.0, d)
	var und := 1.3 * sin(p.x * 0.012 + 0.5) * cos(p.y * 0.010 - 0.8) * smoothstep(40.0, 200.0, d)
	return base + und


# ----------------------------------------------------------------------
# построение
# ----------------------------------------------------------------------
func generate(p_seed: int = 1) -> void:
	seed = p_seed
	rng.seed = p_seed
	nodes.clear()
	edges.clear()
	faces.clear()
	_phase.clear()
	for _i in 6:
		_phase.append(rng.randf_range(0.0, TAU))
	# лучи: пять проспектов от площади и пять улиц, которые начинаются от первого кольца
	var main_deg: Array[float] = [-10.0, 62.0, 140.0, 212.0, 285.0]
	var rad: Array = []                 # {th, main}
	for i in main_deg.size():
		var a := deg_to_rad(main_deg[i] + rng.randf_range(-3.0, 3.0))
		rad.append({"th": a, "main": true})
	for i in main_deg.size():
		var a0: float = rad[i]["th"]
		var a1: float = rad[(i + 1) % main_deg.size()]["th"]
		if a1 < a0:
			a1 += TAU
		rad.append({"th": lerpf(a0, a1, rng.randf_range(0.44, 0.56)), "main": false})
	rad.sort_custom(func(p, q): return fposmod(p["th"], TAU) < fposmod(q["th"], TAU))
	# узлы на каждом луче: [кольцо на площади], первое кольцо, второе кольцо, внешний бульвар
	var grid: Array = []                # на луч: {0: id, 1: id, 2: id, 3: id}
	for j in rad.size():
		var th: float = rad[j]["th"]
		var out_r := outer_r(th)
		var ids := {}
		if rad[j]["main"]:
			ids[0] = _node(polar(ROUNDABOUT_R, th), "r0")
		if ring_r(1, th) < out_r - 60.0:
			ids[1] = _node(polar(ring_r(1, th), th), "r1")
		if ring_r(2, th) < out_r - 60.0:
			ids[2] = _node(polar(ring_r(2, th), th), "r2")
		ids[3] = _node(polar(out_r, th), "r3")
		grid.append(ids)
	# рёбра вдоль лучей
	for j in rad.size():
		var ids: Dictionary = grid[j]
		var keys: Array = ids.keys()
		keys.sort()
		for q in keys.size() - 1:
			var main: bool = rad[j]["main"]
			var na: int = ids[keys[q]]
			var nb: int = ids[keys[q + 1]]
			var e := _edge(na, nb, _bent(nodes[na].pos, nodes[nb].pos, rng.randf_range(-0.035, 0.035)))
			if main:
				e.kind = "avenue"
				e.hw = 7.0
				e.lanes = 4
				e.sidewalk = 4.0
			else:
				e.kind = "street"
				e.hw = 3.75
				e.lanes = 2
				e.sidewalk = 3.0
	# рёбра вдоль колец
	var n := rad.size()
	for k in 4:
		for j in n:
			var j2 := (j + 1) % n
			# кольцо на площади соединяет соседние проспекты, минуя улицы между ними
			if k == 0:
				if not grid[j].has(0):
					continue
				j2 = (j + 1) % n
				while not grid[j2].has(0):
					j2 = (j2 + 1) % n
			if not grid[j].has(k) or not grid[j2].has(k):
				continue
			var th0: float = rad[j]["th"]
			var th1: float = rad[j2]["th"]
			if th1 <= th0:
				th1 += TAU
			var pts := PackedVector2Array()
			var steps := maxi(4, int((th1 - th0) * (ROUNDABOUT_R if k == 0 else ring_r(k, th0)) / 4.0))
			for q in steps + 1:
				var th := lerpf(th0, th1, float(q) / steps)
				var r := ROUNDABOUT_R
				if k == 3:
					r = outer_r(th)
				elif k > 0:
					r = ring_r(k, th)
				pts.append(polar(r, th))
			var e := _edge(grid[j][k], grid[j2][k], pts)
			if k == 0:
				e.kind = "ring"
				e.hw = 5.5
				e.lanes = 2
				e.oneway = true
				e.sidewalk = 4.0
			elif k == 3:
				e.kind = "boulevard"
				e.hw = 6.5
				e.lanes = 4
				e.sidewalk = 4.0
			else:
				e.kind = "street"
				e.hw = 4.5 if k == 1 else 3.75
				e.lanes = 2
				e.sidewalk = 3.0
	_finish()


func _node(pos: Vector2, label: String) -> int:
	var nd := RNode.new()
	nd.id = nodes.size()
	nd.pos = pos
	nd.label = label
	nodes.append(nd)
	return nd.id


func _edge(a: int, b: int, pts: PackedVector2Array) -> REdge:
	var e := REdge.new()
	e.id = edges.size()
	e.a = a
	e.b = b
	e.pts = Geo.resample(pts, 2.0)
	e.pts[0] = nodes[a].pos
	e.pts[e.pts.size() - 1] = nodes[b].pos
	e.cum = Geo.cumulative(e.pts)
	e.length = e.cum[e.cum.size() - 1]
	edges.append(e)
	nodes[a].edges.append(e.id)
	nodes[b].edges.append(e.id)
	return e


func _bent(a: Vector2, b: Vector2, k: float) -> PackedVector2Array:
	## Почти прямая от a до b: середина отведена в сторону на долю k длины.
	var out := PackedVector2Array()
	var d := b - a
	var side := Geo.perp(d.normalized()) * d.length() * k
	var steps := maxi(2, int(d.length() / 6.0))
	for i in steps + 1:
		var t := float(i) / steps
		out.append(a + d * t + side * sin(PI * t))
	return out


func out_dir(e: REdge, node_id: int) -> Vector2:
	## Направление ребра от узла (по первым метрам).
	var reach := minf(8.0, e.length * 0.3)
	if node_id == e.a:
		return (Geo.point_at(e.pts, e.cum, reach) - e.pts[0]).normalized()
	return (Geo.point_at(e.pts, e.cum, e.length - reach) - e.pts[e.pts.size() - 1]).normalized()


func _finish() -> void:
	# рёбра у каждого узла — по углу
	for nd in nodes:
		var order: Array = []
		for eid in nd.edges:
			var d := out_dir(edges[eid], nd.id)
			order.append([atan2(d.y, d.x), eid, d])
		order.sort_custom(func(p, q): return p[0] < q[0])
		nd.edges.clear()
		nd.dirs.clear()
		for o in order:
			nd.edges.append(o[1])
			nd.dirs.append(o[2])
	_corners()
	_ribbons()
	_faces()


func _corners() -> void:
	## Углы кварталов у каждого перекрёстка: где сходятся края двух соседних дорог и как они скруглены.
	var trims := {}                     # [edge, node] -> отступ
	for nd in nodes:
		var m := nd.edges.size()
		nd.corners.clear()
		for i in m:
			var e1 := edges[nd.edges[i]]
			var e2 := edges[nd.edges[(i + 1) % m]]
			var d1 := nd.dirs[i]
			var d2 := nd.dirs[(i + 1) % m]
			var w := fposmod(atan2(d1.cross(d2), d1.dot(d2)), TAU)
			if m == 1:
				w = TAU
			var p1 := nd.pos + Geo.perp(d1) * e1.hw        # край первой дороги (её левая сторона)
			var p2 := nd.pos - Geo.perp(d2) * e2.hw        # край второй (её правая сторона)
			var pts := PackedVector2Array()
			var s1 := 0.0
			var s2 := 0.0
			if absf(w - PI) < 0.2 or m == 1:
				# дорога идёт почти прямо: угла нет, края просто стыкуются
				pts.append(p1)
				if p1.distance_to(p2) > 0.05:
					pts.append(p2)
			else:
				var den := d1.cross(d2)
				var r := p2 - p1
				var s := r.cross(d2) / den
				var t := r.cross(d1) / den
				var p := p1 + d1 * s
				if w < PI:
					# выпуклый угол квартала: скругляем
					var rc := 6.0 if (e1.kind != "street" or e2.kind != "street") else 4.5
					var tl := rc / tan(w * 0.5)
					tl = minf(tl, 11.0)
					tl = minf(tl, minf(e1.length, e2.length) * 0.42 - maxf(s, t))
					tl = maxf(tl, 0.5)
					var t1 := p + d1 * tl
					var t2 := p + d2 * tl
					var segs := 6
					for q in segs + 1:
						var u := float(q) / segs
						pts.append(t1.lerp(p, u).lerp(p.lerp(t2, u), u))
					s1 = s + tl
					s2 = t + tl
				else:
					# вогнутый угол: края сходятся в одной точке
					pts.append(p)
			nd.corners.append(pts)
			var k1 := [e1.id, nd.id]
			var k2 := [e2.id, nd.id]
			trims[k1] = maxf(trims.get(k1, 0.0), s1)
			trims[k2] = maxf(trims.get(k2, 0.0), s2)
	for e in edges:
		e.trim_a = clampf(trims.get([e.id, e.a], 0.0), 0.0, e.length * 0.45)
		e.trim_b = clampf(trims.get([e.id, e.b], 0.0), 0.0, e.length * 0.45)


func _ribbons() -> void:
	## Полотно каждой дороги между перекрёстками: ось и оба края в одних и тех же точках.
	for e in edges:
		var s0 := e.trim_a
		var s1 := e.length - e.trim_b
		var n := maxi(1, int(ceil((s1 - s0) / STEP)))
		e.centre.clear()
		e.left.clear()
		e.right.clear()
		e.dist.clear()
		for i in n + 1:
			var s := lerpf(s0, s1, float(i) / n)
			var c := Geo.point_at(e.pts, e.cum, s)
			var d := Geo.dir_at(e.pts, e.cum, s)
			if i == 0:
				# концы — строго по направлению, от которого считался перекрёсток: стык без щелей
				d = out_dir(e, e.a)
				c = nodes[e.a].pos + d * s0
			elif i == n:
				d = -out_dir(e, e.b)
				c = nodes[e.b].pos - d * e.trim_b
			e.centre.append(c)
			e.left.append(c + Geo.perp(d) * e.hw)
			e.right.append(c - Geo.perp(d) * e.hw)
			e.dist.append(s)


func junction_polygon(nd: RNode) -> PackedVector2Array:
	## Площадка перекрёстка (проезжая часть), против часовой.
	var poly := PackedVector2Array()
	var m := nd.edges.size()
	for i in m:
		var e := edges[nd.edges[i]]
		if e.a == nd.id:
			poly.append(e.right[0])
			poly.append(e.left[0])
		else:
			var last := e.centre.size() - 1
			poly.append(e.left[last])
			poly.append(e.right[last])
		poly.append_array(nd.corners[i])
	return Geo.dedupe(poly)


func _faces() -> void:
	## Грани графа: кварталы (обход против часовой) и одна внешняя грань (по часовой).
	faces.clear()
	outer = null
	var seen := {}
	for e0 in edges:
		for fwd0: bool in [true, false]:
			if seen.has([e0.id, fwd0]):
				continue
			var poly := PackedVector2Array()
			var ids: Array[int] = []
			var e := e0
			var fwd := fwd0
			var guard := 0
			while not seen.has([e.id, fwd]) and guard < 10000:
				guard += 1
				seen[[e.id, fwd]] = true
				ids.append(e.id)
				# грань — слева по ходу
				if fwd:
					poly.append_array(e.left)
				else:
					var r := e.right.duplicate()
					r.reverse()
					poly.append_array(r)
				var nd := nodes[e.b if fwd else e.a]
				var i := nd.edges.find(e.id)
				var m := nd.edges.size()
				var prev := (i - 1 + m) % m         # сосед по часовой: по нему грань уходит от узла
				var corner: PackedVector2Array = nd.corners[prev].duplicate()
				corner.reverse()
				poly.append_array(corner)
				e = edges[nd.edges[prev]]
				fwd = e.a == nd.id
			var f := Face.new()
			f.poly = Geo.dedupe(poly)
			f.edges = ids
			f.area = Geo.signed_area(f.poly)
			f.centre = Geo.centroid(f.poly)
			f.sidewalk = 3.0
			for id in ids:
				f.sidewalk = maxf(f.sidewalk, edges[id].sidewalk) if ids.size() < 4 else f.sidewalk
			if f.area < 0.0:
				f.kind = "outer"
				outer = f
				continue
			var rr := f.centre.length()
			if rr < ROUNDABOUT_R * 0.6:
				f.kind = "island"
				f.sidewalk = 2.0
			else:
				f.ring = 0 if rr < 95.0 else (1 if rr < 190.0 else 2)
			f.id = faces.size()
			faces.append(f)
	# один квартал среднего пояса — городской сад
	var best: Face = null
	for f in faces:
		if f.kind == "block" and f.ring == 1:
			var a := fposmod(atan2(f.centre.y, f.centre.x), TAU)
			if best == null or absf(a - deg_to_rad(248.0)) < absf(fposmod(atan2(best.centre.y, best.centre.x), TAU) - deg_to_rad(248.0)):
				best = f
	if best != null:
		best.kind = "park"
	for f in faces:
		f.lots = Geo.inset(f.poly, f.sidewalk)


func describe() -> String:
	var kinds := {}
	for f in faces:
		kinds[f.kind] = kinds.get(f.kind, 0) + 1
	var total := 0.0
	for e in edges:
		total += e.length
	return "узлов %d, дорог %d (%.1f км), кварталов %d %s" % [nodes.size(), edges.size(), total / 1000.0, faces.size(), str(kinds)]
