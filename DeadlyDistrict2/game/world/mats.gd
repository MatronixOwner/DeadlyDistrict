class_name Mats
extends RefCounted
## Материалы мира.  Текстуры лежат в assets/textures/<имя>/{albedo,normal,arm}.*; если набора нет,
## материал остаётся одноцветным — игра запускается и без текстур.

const TEX := "res://assets/textures/"

static var _cache := {}
static var _noise: NoiseTexture2D


static func noise() -> NoiseTexture2D:
	if _noise == null:
		var n := FastNoiseLite.new()
		n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		n.frequency = 0.012
		n.fractal_octaves = 4
		_noise = NoiseTexture2D.new()
		_noise.width = 512
		_noise.height = 512
		_noise.seamless = true
		_noise.noise = n
	return _noise


static func tex(set_name: String, map: String) -> Texture2D:
	for ext: String in ["png", "jpg", "webp"]:
		var path := TEX + set_name + "/" + map + "." + ext
		if ResourceLoader.exists(path):
			return load(path)
	return null


static func standard(key: String, set_name: String, color: Color, rough: float, tile: float = 3.0,
		metallic: float = 0.0) -> StandardMaterial3D:
	if _cache.has(key):
		return _cache[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	m.metallic = metallic
	var a := tex(set_name, "albedo")
	if a != null:
		m.albedo_color = Color.WHITE
		m.albedo_texture = a
		var nm := tex(set_name, "normal")
		if nm != null:
			m.normal_enabled = true
			m.normal_texture = nm
		var arm := tex(set_name, "arm")
		if arm != null:
			m.ao_enabled = true
			m.ao_texture = arm
			m.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
			m.roughness_texture = arm
			m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
			m.roughness = 1.0
		m.uv1_triplanar = true
		m.uv1_world_triplanar = true
		m.uv1_scale = Vector3.ONE / tile
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_cache[key] = m
	return m


static func road() -> ShaderMaterial:
	if _cache.has("road"):
		return _cache["road"]
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/road.gdshader")
	m.set_shader_parameter("noise_tex", noise())
	var a := tex("asphalt", "albedo")
	if a != null:
		m.set_shader_parameter("use_textures", true)
		m.set_shader_parameter("albedo_tex", a)
		m.set_shader_parameter("normal_tex", tex("asphalt", "normal"))
		m.set_shader_parameter("arm_tex", tex("asphalt", "arm"))
	_cache["road"] = m
	return m


static func facade(key: String, set_name: String, params: Dictionary = {}) -> ShaderMaterial:
	if _cache.has(key):
		return _cache[key]
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/facade.gdshader")
	var a := tex(set_name, "albedo") if set_name != "" else null
	if a != null:
		m.set_shader_parameter("use_textures", true)
		m.set_shader_parameter("wall_albedo", a)
		m.set_shader_parameter("wall_normal", tex(set_name, "normal"))
		m.set_shader_parameter("wall_arm", tex(set_name, "arm"))
	for k: String in params:
		m.set_shader_parameter(k, params[k])
	_cache[key] = m
	return m


static func water() -> Material:
	if _cache.has("water"):
		return _cache["water"]
	var m: Material
	if ResourceLoader.exists("res://shaders/water.gdshader"):
		var sm := ShaderMaterial.new()
		sm.shader = load("res://shaders/water.gdshader")
		sm.set_shader_parameter("noise_tex", noise())
		m = sm
	else:
		var st := StandardMaterial3D.new()
		st.albedo_color = Color(0.03, 0.09, 0.12)
		st.roughness = 0.06
		m = st
	_cache["water"] = m
	return m


static func all() -> Dictionary:
	## Материалы по именам поверхностей, которые выдаёт CityBuilder.
	# земля за городом: трава, подкрашенная по вершинам (у воды — под песок)
	var terrain := standard("terrain", "grass", Color.WHITE, 0.95, 7.0)
	terrain.vertex_color_use_as_albedo = true
	return {
		"road": road(),
		"sidewalk": standard("sidewalk", "paving", Color(0.52, 0.51, 0.49), 0.85, 2.5),
		"curb": standard("curb", "concrete", Color(0.6, 0.59, 0.57), 0.8, 2.0),
		"lot": standard("lot", "yard", Color(0.2, 0.2, 0.21), 0.9, 4.0),
		"grass": standard("grass", "grass", Color(0.2, 0.33, 0.13), 0.95, 4.0),
		"terrain": terrain,
		"roof": standard("roof", "roof", Color(0.16, 0.16, 0.17), 0.9, 3.0),
		"concrete": standard("concrete", "concrete", Color(0.55, 0.54, 0.52), 0.85, 3.0),
		"metal": standard("metal", "", Color(0.3, 0.31, 0.33), 0.45, 1.0, 0.9),
		"dark": standard("dark", "", Color(0.06, 0.06, 0.07), 0.6),
		"facade_plaster": facade("facade_plaster", "plaster", {"wall_tile": 4.0}),
		"facade_brick": facade("facade_brick", "brick", {"wall_tile": 2.2, "frame_color": Color(0.92, 0.92, 0.9),
			"trim_color": Color(0.78, 0.76, 0.72)}),
		"facade_concrete": facade("facade_concrete", "concrete", {"wall_tile": 3.5}),
		"facade_glass": facade("facade_glass", "", {"glass_wall": 1.0, "frame_color": Color(0.12, 0.13, 0.15),
			"trim_color": Color(0.2, 0.21, 0.23), "plinth_color": Color(0.1, 0.1, 0.11)}),
	}
