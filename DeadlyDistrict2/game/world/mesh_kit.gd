class_name MeshKit
extends RefCounted
## Сборщик сеток: копит треугольники по материалам и отдаёт одну ArrayMesh.
##
## Порядок обхода: у Godot лицевая сторона — та, с которой вершины идут по часовой.  Чтобы не думать об этом
## в каждом месте, здесь два правила:
##   * quad() и tri() получают углы ПРОТИВ часовой, если смотреть с лицевой стороны (как в учебниках);
##   * плоские многоугольники плана (x, y) -> мир (x, высота, z = y) с обходом против часовой НА ПЛАНЕ
##     смотрят лицом вверх — их треугольники кладутся как есть (plan_tri).

class Surf:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var t := PackedFloat32Array()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var c := PackedColorArray()
	var c0 := PackedFloat32Array()
	var c1 := PackedFloat32Array()
	var i := PackedInt32Array()


var surfaces := {}                  # имя -> Surf
var order: Array[String] = []


func _surf(key: String) -> Surf:
	var s: Surf = surfaces.get(key)
	if s == null:
		s = Surf.new()
		surfaces[key] = s
		order.append(key)
	return s


func vertex(key: String, p: Vector3, n: Vector3, uv: Vector2 = Vector2.ZERO, uv2: Vector2 = Vector2.ZERO,
		color: Color = Color.WHITE, tangent: Vector3 = Vector3.RIGHT, c0: Color = Color(0, 0, 0, 0),
		c1: Color = Color(0, 0, 0, 0)) -> int:
	var s := _surf(key)
	var idx := s.v.size()
	s.v.append(p)
	s.n.append(n)
	s.t.append(tangent.x)
	s.t.append(tangent.y)
	s.t.append(tangent.z)
	s.t.append(1.0)
	s.uv.append(uv)
	s.uv2.append(uv2)
	s.c.append(color)
	s.c0.append(c0.r)
	s.c0.append(c0.g)
	s.c0.append(c0.b)
	s.c0.append(c0.a)
	s.c1.append(c1.r)
	s.c1.append(c1.g)
	s.c1.append(c1.b)
	s.c1.append(c1.a)
	return idx


func plan_tri(key: String, a: int, b: int, c: int) -> void:
	## Треугольник из уже добавленных вершин; обход — как на плане (против часовой = лицом вверх).
	var s := _surf(key)
	s.i.append(a)
	s.i.append(b)
	s.i.append(c)


func tri(key: String, a: int, b: int, c: int) -> void:
	## Треугольник из уже добавленных вершин; углы против часовой, если смотреть с лица.
	var s := _surf(key)
	s.i.append(a)
	s.i.append(c)
	s.i.append(b)


func quad(key: String, p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, n: Vector3,
		uv0: Vector2 = Vector2.ZERO, uv1: Vector2 = Vector2.ZERO, uv2_: Vector2 = Vector2.ZERO, uv3: Vector2 = Vector2.ZERO,
		color: Color = Color.WHITE, tangent: Vector3 = Vector3.RIGHT, c0: Color = Color(0, 0, 0, 0),
		c1: Color = Color(0, 0, 0, 0), second_uv: Vector2 = Vector2.ZERO) -> void:
	## Четырёхугольник; углы против часовой, если смотреть с лица: низ-лево, низ-право, верх-право, верх-лево.
	var a := vertex(key, p0, n, uv0, second_uv, color, tangent, c0, c1)
	var b := vertex(key, p1, n, uv1, second_uv, color, tangent, c0, c1)
	var c := vertex(key, p2, n, uv2_, second_uv, color, tangent, c0, c1)
	var d := vertex(key, p3, n, uv3, second_uv, color, tangent, c0, c1)
	tri(key, a, b, c)
	tri(key, a, c, d)


func wall(key: String, p: Vector2, q: Vector2, y0p: float, y1p: float, y0q: float, y1q: float,
		color: Color = Color.WHITE, uv_scale: float = 1.0, c0: Color = Color(0, 0, 0, 0),
		c1: Color = Color(0, 0, 0, 0), second_uv: Vector2 = Vector2.ZERO, u0: float = 0.0, v_base: float = 0.0) -> void:
	## Вертикальная стенка над отрезком плана p -> q, лицом ВПРАВО по ходу (наружу у контура, обходимого против
	## часовой).  u растёт слева направо, если смотреть на стенку с лица; v — высота от v_base.
	var d := q - p
	var length := d.length()
	if length < 1e-4:
		return
	d /= length
	var n := Vector3(d.y, 0.0, -d.x)
	var tangent := Vector3(-d.x, 0.0, -d.y)
	var bl := Vector3(q.x, y0q, q.y)        # слева с лица — конец отрезка
	var br := Vector3(p.x, y0p, p.y)
	var tr := Vector3(p.x, y1p, p.y)
	var tl := Vector3(q.x, y1q, q.y)
	quad(key, bl, br, tr, tl, n,
		Vector2(u0, y0q - v_base) * uv_scale, Vector2(u0 + length, y0p - v_base) * uv_scale,
		Vector2(u0 + length, y1p - v_base) * uv_scale, Vector2(u0, y1q - v_base) * uv_scale,
		color, tangent, c0, c1, second_uv)


func box(key: String, centre: Vector3, size: Vector3, yaw: float = 0.0, color: Color = Color.WHITE,
		uv_scale: float = 1.0, bottom: bool = false) -> void:
	## Ящик, повёрнутый вокруг вертикали; верх и стенки (низ — по просьбе).
	var hx := size.x * 0.5
	var hz := size.z * 0.5
	var c := cos(yaw)
	var s := sin(yaw)
	var pts: Array[Vector2] = []
	# против часовой на плане
	for o: Vector2 in [Vector2(-hx, -hz), Vector2(hx, -hz), Vector2(hx, hz), Vector2(-hx, hz)]:
		pts.append(Vector2(centre.x + o.x * c - o.y * s, centre.z + o.x * s + o.y * c))
	var y0 := centre.y - size.y * 0.5
	var y1 := centre.y + size.y * 0.5
	for i in 4:
		wall(key, pts[i], pts[(i + 1) % 4], y0, y1, y0, y1, color, uv_scale)
	var up := Vector3.UP
	var a := vertex(key, Vector3(pts[0].x, y1, pts[0].y), up, pts[0] * uv_scale, Vector2.ZERO, color)
	var b := vertex(key, Vector3(pts[1].x, y1, pts[1].y), up, pts[1] * uv_scale, Vector2.ZERO, color)
	var cc := vertex(key, Vector3(pts[2].x, y1, pts[2].y), up, pts[2] * uv_scale, Vector2.ZERO, color)
	var d := vertex(key, Vector3(pts[3].x, y1, pts[3].y), up, pts[3] * uv_scale, Vector2.ZERO, color)
	plan_tri(key, a, b, cc)
	plan_tri(key, a, cc, d)
	if bottom:
		var dn := Vector3.DOWN
		a = vertex(key, Vector3(pts[0].x, y0, pts[0].y), dn, pts[0] * uv_scale, Vector2.ZERO, color)
		b = vertex(key, Vector3(pts[1].x, y0, pts[1].y), dn, pts[1] * uv_scale, Vector2.ZERO, color)
		cc = vertex(key, Vector3(pts[2].x, y0, pts[2].y), dn, pts[2] * uv_scale, Vector2.ZERO, color)
		d = vertex(key, Vector3(pts[3].x, y0, pts[3].y), dn, pts[3] * uv_scale, Vector2.ZERO, color)
		plan_tri(key, a, cc, b)
		plan_tri(key, a, d, cc)


func count(key: String) -> int:
	return _surf(key).v.size()


func is_empty() -> bool:
	for key in order:
		if not (surfaces[key] as Surf).i.is_empty():
			return false
	return true


func build(materials: Dictionary = {}) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	for key in order:
		var s: Surf = surfaces[key]
		if s.i.is_empty():
			continue
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = s.v
		arr[Mesh.ARRAY_NORMAL] = s.n
		arr[Mesh.ARRAY_TANGENT] = s.t
		arr[Mesh.ARRAY_TEX_UV] = s.uv
		arr[Mesh.ARRAY_TEX_UV2] = s.uv2
		arr[Mesh.ARRAY_COLOR] = s.c
		arr[Mesh.ARRAY_CUSTOM0] = s.c0
		arr[Mesh.ARRAY_CUSTOM1] = s.c1
		arr[Mesh.ARRAY_INDEX] = s.i
		var flags := (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT) \
				| (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT)
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, flags)
		var mat: Material = materials.get(key)
		if mat != null:
			mesh.surface_set_material(mesh.get_surface_count() - 1, mat)
		mesh.surface_set_name(mesh.get_surface_count() - 1, key)
	return mesh


func faces(keys: Array = []) -> PackedVector3Array:
	## Треугольники для физики (все поверхности или только названные).
	var out := PackedVector3Array()
	for key in order:
		if not keys.is_empty() and not keys.has(key):
			continue
		var s: Surf = surfaces[key]
		for i in s.i:
			out.append(s.v[i])
	return out
