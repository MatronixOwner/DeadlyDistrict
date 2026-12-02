class_name Geo
extends RefCounted
## Геометрия на плане города.
##
## План — обычная плоскость (x, y): x — восток, y — юг (в мире это ось Z).  Все «налево» и «против часовой»
## здесь — в смысле этой плоскости с осью y вверх; на местности, если смотреть сверху, они зеркальны.


static func perp(d: Vector2) -> Vector2:
	## Влево от направления d.
	return Vector2(-d.y, d.x)


static func cumulative(pts: PackedVector2Array) -> PackedFloat32Array:
	var cum := PackedFloat32Array()
	cum.resize(pts.size())
	var s := 0.0
	for i in pts.size():
		if i > 0:
			s += pts[i].distance_to(pts[i - 1])
		cum[i] = s
	return cum


static func point_at(pts: PackedVector2Array, cum: PackedFloat32Array, s: float) -> Vector2:
	var n := pts.size()
	if s <= 0.0:
		return pts[0] + (pts[1] - pts[0]).normalized() * s
	if s >= cum[n - 1]:
		return pts[n - 1] + (pts[n - 1] - pts[n - 2]).normalized() * (s - cum[n - 1])
	var i := _seg(cum, s)
	var t := (s - cum[i]) / maxf(cum[i + 1] - cum[i], 1e-6)
	return pts[i].lerp(pts[i + 1], t)


static func dir_at(pts: PackedVector2Array, cum: PackedFloat32Array, s: float) -> Vector2:
	## Направление ломаной в точке s — сглаженное: на стыках отрезков оно не прыгает.
	var n := pts.size()
	var total := cum[n - 1]
	var a := point_at(pts, cum, clampf(s - 1.0, 0.0, total))
	var b := point_at(pts, cum, clampf(s + 1.0, 0.0, total))
	var d := b - a
	if d.length_squared() < 1e-8:
		return (pts[n - 1] - pts[0]).normalized()
	return d.normalized()


static func _seg(cum: PackedFloat32Array, s: float) -> int:
	var lo := 0
	var hi := cum.size() - 2
	while lo < hi:
		var mid := (lo + hi + 1) >> 1
		if cum[mid] <= s:
			lo = mid
		else:
			hi = mid - 1
	return lo


static func resample(pts: PackedVector2Array, step: float) -> PackedVector2Array:
	## Ломаная с равным шагом (примерно step), концы сохраняются.
	var cum := cumulative(pts)
	var total := cum[cum.size() - 1]
	var n := maxi(1, int(round(total / step)))
	var out := PackedVector2Array()
	for i in n + 1:
		out.append(point_at(pts, cum, total * i / n))
	return out


static func signed_area(poly: PackedVector2Array) -> float:
	var a := 0.0
	var n := poly.size()
	for i in n:
		var p := poly[i]
		var q := poly[(i + 1) % n]
		a += p.x * q.y - q.x * p.y
	return a * 0.5


static func centroid(poly: PackedVector2Array) -> Vector2:
	var c := Vector2.ZERO
	for p in poly:
		c += p
	return c / maxf(1.0, poly.size())


static func ccw(poly: PackedVector2Array) -> PackedVector2Array:
	## Тот же многоугольник с обходом против часовой.
	if signed_area(poly) < 0.0:
		var r := poly.duplicate()
		r.reverse()
		return r
	return poly


static func dedupe(poly: PackedVector2Array, eps: float = 0.02) -> PackedVector2Array:
	## Без точек-двойников (в том числе на стыке конца с началом).
	var out := PackedVector2Array()
	for p in poly:
		if out.is_empty() or out[out.size() - 1].distance_to(p) > eps:
			out.append(p)
	while out.size() > 1 and out[0].distance_to(out[out.size() - 1]) <= eps:
		out.remove_at(out.size() - 1)
	return out


static func simplify(poly: PackedVector2Array, tol: float) -> PackedVector2Array:
	## Замкнутый многоугольник без точек, лежащих почти на прямой между соседями (допуск tol, м).
	var pts := poly.duplicate()
	var changed := true
	while changed and pts.size() > 4:
		changed = false
		var i := 0
		while i < pts.size() and pts.size() > 4:
			var a := pts[(i - 1 + pts.size()) % pts.size()]
			var b := pts[i]
			var c := pts[(i + 1) % pts.size()]
			var ac := c - a
			var d := absf(ac.cross(b - a)) / maxf(ac.length(), 1e-6)
			if d < tol and (b - a).dot(c - b) > 0.0:
				pts.remove_at(i)
				changed = true
			else:
				i += 1
	return pts


static func inset(poly: PackedVector2Array, d: float) -> Array[PackedVector2Array]:
	## Многоугольник, сжатый внутрь на d метров (может распасться на несколько или исчезнуть).
	var res: Array[PackedVector2Array] = []
	for p: PackedVector2Array in Geometry2D.offset_polygon(poly, -d, Geometry2D.JOIN_ROUND):
		if p.size() >= 3 and not Geometry2D.is_polygon_clockwise(p):
			res.append(p)
	return res


static func triangulate(poly: PackedVector2Array) -> PackedInt32Array:
	## Треугольники простого многоугольника; обход каждого — против часовой на плане.
	var idx := Geometry2D.triangulate_polygon(poly)
	var i := 0
	while i + 2 < idx.size():
		var a := poly[idx[i]]
		var b := poly[idx[i + 1]]
		var c := poly[idx[i + 2]]
		if (b - a).cross(c - a) < 0.0:
			var t := idx[i + 1]
			idx[i + 1] = idx[i + 2]
			idx[i + 2] = t
		i += 3
	return idx


static func zip_rings(outer: PackedVector2Array, inner: PackedVector2Array) -> PackedInt32Array:
	## Лента треугольников между двумя замкнутыми контурами (оба против часовой, внутренний — внутри внешнего).
	## Индексы: 0..n-1 — точки внешнего, n..n+m-1 — внутреннего.
	var n := outer.size()
	var m := inner.size()
	var out := PackedInt32Array()
	if n < 3 or m < 3:
		return out
	# начало: ближайшая к outer[0] точка внутреннего контура
	var j0 := 0
	var best := INF
	for j in m:
		var d := outer[0].distance_squared_to(inner[j])
		if d < best:
			best = d
			j0 = j
	var i := 0
	var j := 0
	while i < n or j < m:
		var a := outer[i % n]
		var b := inner[(j0 + j) % m]
		var a2 := outer[(i + 1) % n]
		var b2 := inner[(j0 + j + 1) % m]
		var step_outer: bool
		if i >= n:
			step_outer = false
		elif j >= m:
			step_outer = true
		else:
			step_outer = a2.distance_squared_to(b) <= b2.distance_squared_to(a)
		if step_outer:
			# внешний контур идёт против часовой, внутренний слева от него
			out.append(i % n)
			out.append((i + 1) % n)
			out.append(n + (j0 + j) % m)
			i += 1
		else:
			out.append(i % n)
			out.append(n + (j0 + j + 1) % m)
			out.append(n + (j0 + j) % m)
			j += 1
	return out


static func inside(poly: PackedVector2Array, p: Vector2) -> bool:
	return Geometry2D.is_point_in_polygon(p, poly)


static func ray_hit(poly: PackedVector2Array, from: Vector2, dir: Vector2) -> float:
	## Самое дальнее пересечение луча с контуром (расстояние) или -1.
	var best := -1.0
	var n := poly.size()
	for i in n:
		var a := poly[i]
		var b := poly[(i + 1) % n]
		var e := b - a
		var den := dir.cross(e)
		if absf(den) < 1e-9:
			continue
		var t := (a - from).cross(e) / den
		var u := (a - from).cross(dir) / den
		if t >= 0.0 and u >= 0.0 and u <= 1.0 and t > best:
			best = t
	return best
