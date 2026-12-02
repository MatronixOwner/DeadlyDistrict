class_name TreeGen
extends RefCounted
## Дерево: ствол и ветви — трубки с корой, крона — плоскости с картинкой облиственной ветки.
## Картинка собрана из отсканированных листьев (tools/make_foliage.py), поэтому дерево выглядит живым,
## а стоит полторы-две тысячи треугольников.

static var _bark: StandardMaterial3D
static var _leaf: StandardMaterial3D


static func bark_material() -> StandardMaterial3D:
	if _bark == null:
		_bark = StandardMaterial3D.new()
		_bark.albedo_color = Color(0.75, 0.7, 0.65)
		_bark.roughness = 0.9
		var a := Mats.tex("bark", "albedo")
		if a != null:
			_bark.albedo_texture = a
			_bark.normal_enabled = true
			_bark.normal_texture = Mats.tex("bark", "normal")
			_bark.roughness_texture = Mats.tex("bark", "arm")
			_bark.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
			_bark.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return _bark


static func leaf_material() -> StandardMaterial3D:
	if _leaf == null:
		_leaf = StandardMaterial3D.new()
		_leaf.albedo_color = Color(0.92, 1.0, 0.86)
		_leaf.roughness = 0.7
		_leaf.cull_mode = BaseMaterial3D.CULL_DISABLED
		_leaf.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		_leaf.alpha_scissor_threshold = 0.35
		_leaf.backlight_enabled = true
		_leaf.backlight = Color(0.22, 0.3, 0.08)
		_leaf.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		var a := Mats.tex("foliage", "albedo")
		if a != null:
			_leaf.albedo_texture = a
		else:
			_leaf.albedo_color = Color(0.2, 0.36, 0.12)
			_leaf.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
	return _leaf


static func make(seed: int, height: float = 8.5, spread: float = 3.2) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var mk := MeshKit.new()
	var crown := Vector3(0.0, height * 0.66, 0.0)
	var trunk_h := height * rng.randf_range(0.3, 0.38)
	var r0 := height * 0.026 + 0.05
	# ствол: до первых ветвей почти прямой, выше — тоньше и с лёгким изгибом
	var lean := Vector3(rng.randf_range(-0.05, 0.05), 0.0, rng.randf_range(-0.05, 0.05))
	var top := Vector3(lean.x * height, height * 0.86, lean.z * height)
	var path := PackedVector3Array()
	var radii := PackedFloat32Array()
	for i in 8:
		var t := i / 7.0
		path.append(Vector3(top.x * t * t, top.y * t, top.z * t * t))
		radii.append(lerpf(r0 * (1.25 if i == 0 else 1.0), r0 * 0.22, t))
	_tube(mk, path, radii, 8)
	# ветви первого порядка — по спирали вокруг ствола
	var n1 := rng.randi_range(6, 8)
	var ang := rng.randf_range(0.0, TAU)
	for b in n1:
		var t := float(b) / (n1 - 1)
		var y := lerpf(trunk_h, height * 0.78, t)
		var base := Vector3(top.x * pow(y / top.y, 2.0), y, top.z * pow(y / top.y, 2.0))
		ang += 2.4 + rng.randf_range(-0.4, 0.4)
		var elev := deg_to_rad(lerpf(28.0, 62.0, t) + rng.randf_range(-8.0, 8.0))
		var dir := Vector3(cos(ang) * cos(elev), sin(elev), sin(ang) * cos(elev))
		var length := spread * lerpf(1.0, 0.55, t) * rng.randf_range(0.85, 1.1)
		var br := r0 * lerpf(0.5, 0.26, t)
		var tip := _branch(mk, rng, base, dir, length, br, 5)
		# ветви второго порядка и листва
		var n2 := rng.randi_range(2, 3)
		for c in n2:
			var u := rng.randf_range(0.4, 0.85)
			var p := base.lerp(tip, u) + Vector3(0.0, 0.12 * length * u * (1.0 - u) * 4.0, 0.0)
			var side := dir.rotated(Vector3.UP, rng.randf_range(0.5, 1.1) * (1.0 if c % 2 == 0 else -1.0))
			side = (side + Vector3(0.0, rng.randf_range(0.1, 0.45), 0.0)).normalized()
			var tip2 := _branch(mk, rng, p, side, length * rng.randf_range(0.4, 0.6), br * 0.45, 3)
			_cluster(mk, rng, tip2, side, crown, height * 0.2)
			_cluster(mk, rng, p.lerp(tip2, 0.55), side, crown, height * 0.17)
		_cluster(mk, rng, tip, dir, crown, height * 0.22)
		_cluster(mk, rng, base.lerp(tip, 0.6), dir, crown, height * 0.2)
	# макушка
	for _k in 4:
		var d := Vector3(rng.randf_range(-0.5, 0.5), 1.0, rng.randf_range(-0.5, 0.5)).normalized()
		_cluster(mk, rng, top + d * rng.randf_range(0.0, 0.6), d, crown, height * 0.22)
	return mk.build({"bark": bark_material(), "leaf": leaf_material()})


static func _branch(mk: MeshKit, rng: RandomNumberGenerator, base: Vector3, dir: Vector3, length: float, radius: float, segs: int) -> Vector3:
	var path := PackedVector3Array()
	var radii := PackedFloat32Array()
	var p := base
	var d := dir
	for i in segs + 1:
		var t := float(i) / segs
		path.append(p)
		radii.append(lerpf(radius, radius * 0.18, t))
		# ветка плавно загибается вверх и слегка «гуляет»
		d = (d + Vector3(rng.randf_range(-0.12, 0.12), 0.1, rng.randf_range(-0.12, 0.12))).normalized()
		p += d * (length / segs)
	_tube(mk, path, radii, 5)
	return path[path.size() - 1]


static func _tube(mk: MeshKit, path: PackedVector3Array, radii: PackedFloat32Array, sides: int) -> void:
	var rings: Array[PackedInt32Array] = []
	var v := 0.0
	for i in path.size():
		var a := path[maxi(i - 1, 0)]
		var b := path[mini(i + 1, path.size() - 1)]
		var axis := (b - a).normalized()
		var ref := Vector3.RIGHT if absf(axis.x) < 0.9 else Vector3.FORWARD
		var x := axis.cross(ref).normalized()
		var z := axis.cross(x).normalized()
		if i > 0:
			v += path[i].distance_to(path[i - 1])
		var ring := PackedInt32Array()
		for s in sides + 1:
			var ang := TAU * s / sides
			var n := x * cos(ang) + z * sin(ang)
			ring.append(mk.vertex("bark", path[i] + n * radii[i], n, Vector2(float(s) / sides * 2.0, v * 0.7), Vector2.ZERO,
				Color.WHITE, axis))
		rings.append(ring)
	for i in path.size() - 1:
		for s in sides:
			var a0 := rings[i][s]
			var a1 := rings[i][s + 1]
			var b0 := rings[i + 1][s]
			var b1 := rings[i + 1][s + 1]
			mk.tri("bark", a0, b1, a1)
			mk.tri("bark", a0, b0, b1)


static func _cluster(mk: MeshKit, rng: RandomNumberGenerator, at: Vector3, dir: Vector3, crown: Vector3, size: float) -> void:
	## Пучок листвы: две-три плоскости с картинкой ветки, растущие из точки at вдоль dir.
	var n := 2 if rng.randf() < 0.5 else 3
	for k in n:
		var d := (dir + Vector3(rng.randf_range(-0.5, 0.5), rng.randf_range(-0.15, 0.5), rng.randf_range(-0.5, 0.5))).normalized()
		var s := size * rng.randf_range(0.85, 1.25)
		var ref := Vector3.UP if absf(d.y) < 0.9 else Vector3.RIGHT
		var w := d.cross(ref).normalized().rotated(d, PI * k / n + rng.randf_range(-0.3, 0.3))
		# основание ветки на картинке — внизу посередине
		var p0 := at - w * s * 0.5
		var p1 := at + w * s * 0.5
		var p2 := p1 + d * s
		var p3 := p0 + d * s
		var corners := [p0, p1, p2, p3]
		var uvs := [Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0)]
		var ids := PackedInt32Array()
		for c in 4:
			# нормали смотрят от середины кроны наружу: листва освещена как объём, а не как набор плоскостей
			var nrm := ((corners[c] as Vector3) - crown).normalized().lerp(Vector3.UP, 0.25).normalized()
			ids.append(mk.vertex("leaf", corners[c], nrm, uvs[c], Vector2.ZERO, Color.WHITE, w))
		mk.tri("leaf", ids[0], ids[1], ids[2])
		mk.tri("leaf", ids[0], ids[2], ids[3])
