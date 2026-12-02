class_name DayNight
extends Node3D
## Небо, солнце, луна и вся «атмосфера» кадра: время суток меняет свет, туман, выдержку и огни города.

signal hour_changed(hour: float)

var hour := 13.0                    # время суток, часы
var speed := 1.0 / 60.0             # игровых часов в секунду (сутки за 24 минуты)
var running := true

var env := Environment.new()
var sky_mat := ShaderMaterial.new()
var sun := DirectionalLight3D.new()
var moon := DirectionalLight3D.new()
var world_env := WorldEnvironment.new()
var night := 0.0                    # 0 — день, 1 — ночь
var cloud_cover := 0.42
var shadows := true                 # включены ли тени в настройках


func _ready() -> void:
	name = "DayNight"
	var sky := Sky.new()
	sky_mat.shader = load("res://shaders/sky.gdshader")
	sky_mat.set_shader_parameter("cloud_noise", Mats.noise())
	sky.sky_material = sky_mat
	sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	sky.radiance_size = Sky.RADIANCE_SIZE_256
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_white = 6.0
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_density = 0.0009
	env.fog_aerial_perspective = 0.6
	env.fog_sky_affect = 0.0
	env.fog_sun_scatter = 0.15
	env.glow_enabled = true
	env.glow_intensity = 0.5
	env.glow_bloom = 0.04
	env.glow_hdr_threshold = 1.1
	world_env.environment = env
	add_child(world_env)

	sun.name = "Sun"
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_max_distance = 260.0
	sun.directional_shadow_blend_splits = true
	sun.directional_shadow_fade_start = 0.85
	sun.shadow_bias = 0.06
	sun.shadow_normal_bias = 1.6
	sun.light_angular_distance = 0.6
	sun.light_bake_mode = Light3D.BAKE_DYNAMIC
	add_child(sun)
	moon.name = "Moon"
	moon.shadow_enabled = false
	moon.light_color = Color(0.62, 0.72, 1.0)
	moon.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_AND_SKY
	add_child(moon)
	set_hour(hour)


func _process(delta: float) -> void:
	if running:
		set_hour(fposmod(hour + delta * speed, 24.0))


func sun_dir(h: float) -> Vector3:
	## Направление на солнце.  Восход в 6 на востоке, полдень на юге, закат в 18 на западе.
	var az := PI * (h - 6.0) / 12.0
	var alt := deg_to_rad(58.0) * sin(az)
	return Vector3(cos(az) * cos(alt), sin(alt), sin(az) * cos(alt)).normalized()


func set_hour(h: float) -> void:
	hour = h
	var sd := sun_dir(h)
	var alt := rad_to_deg(asin(clampf(sd.y, -1.0, 1.0)))
	night = smoothstep(3.0, -7.0, alt)
	var day := smoothstep(-3.0, 9.0, alt)
	var low := 1.0 - smoothstep(0.0, 28.0, alt)        # солнце у горизонта: свет тёплый

	if sd.y > -0.12:
		sun.look_at_from_position(sd * 100.0, Vector3.ZERO, Vector3.UP if absf(sd.y) < 0.99 else Vector3.RIGHT)
	sun.light_energy = 2.6 * day
	sun.light_color = Color(1.0, 0.96, 0.9).lerp(Color(1.0, 0.56, 0.3), low)
	sun.visible = day > 0.002
	sun.shadow_enabled = shadows and sun.visible
	var md := (-sd + Vector3(0.25, 0.5, 0.1)).normalized()
	if md.y < 0.15:
		md.y = 0.15
		md = md.normalized()
	moon.look_at_from_position(md * 100.0, Vector3.ZERO, Vector3.UP)
	moon.light_energy = 0.16 * night
	moon.visible = night > 0.01

	var top_day := Color(0.18, 0.36, 0.66)
	var hor_day := Color(0.62, 0.74, 0.86)
	var top_set := Color(0.22, 0.27, 0.48)
	var hor_set := Color(0.95, 0.56, 0.32)
	var top_night := Color(0.012, 0.016, 0.034)
	var hor_night := Color(0.035, 0.045, 0.075)
	var top := top_day.lerp(top_set, low * day).lerp(top_night, night)
	var hor := hor_day.lerp(hor_set, low * day).lerp(hor_night, night)
	sky_mat.set_shader_parameter("zenith", top)
	sky_mat.set_shader_parameter("horizon", hor)
	sky_mat.set_shader_parameter("ground", hor.lerp(Color(0.05, 0.05, 0.05), 0.6))
	sky_mat.set_shader_parameter("night", night)
	sky_mat.set_shader_parameter("cloud_cover", cloud_cover)
	var lit := Color(1.0, 0.98, 0.95).lerp(Color(1.0, 0.72, 0.5), low * day).lerp(Color(0.1, 0.12, 0.18), night)
	var shade := Color(0.6, 0.66, 0.76).lerp(Color(0.42, 0.36, 0.45), low * day).lerp(Color(0.03, 0.035, 0.055), night)
	sky_mat.set_shader_parameter("cloud_lit", lit)
	sky_mat.set_shader_parameter("cloud_shade", shade)
	env.fog_light_color = hor.lerp(top, 0.3)
	env.fog_light_energy = lerpf(1.0, 0.25, night)
	env.ambient_light_energy = lerpf(0.75, 1.0, night)
	env.background_energy_multiplier = 1.0
	env.tonemap_exposure = lerpf(0.82, 1.15, night)
	RenderingServer.global_shader_parameter_set("dd_night", night)
	hour_changed.emit(hour)


func clock() -> String:
	return "%02d:%02d" % [int(hour), int(fposmod(hour, 1.0) * 60.0)]
