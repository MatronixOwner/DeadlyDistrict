extends Node
## Настройки игры: хранение, наборы качества графики, применение к движку.
##
## Наборы: «Минимум» — для слабых компьютеров и встроенных видеокарт, «Среднее» — обычный игровой
## компьютер, «Ультра» — всё включено.  Стоит изменить любую настройку графики руками — набор
## называется «Пользовательские».

signal changed

const PATH := "user://settings.cfg"

const PRESET_MIN := 0
const PRESET_MED := 1
const PRESET_ULTRA := 2
const PRESET_CUSTOM := 3
const PRESET_NAMES: Array[String] = ["Минимум", "Среднее", "Ультра", "Пользовательские"]
const FPS_LIMITS: Array[int] = [60, 120, 180, 240]

const AA_NAMES: Array[String] = ["Выкл", "FXAA", "SMAA", "TAA", "MSAA 2×", "MSAA 4×"]
const LEVEL4: Array[String] = ["Выкл", "Низкие", "Средние", "Высокие"]
const LEVEL3: Array[String] = ["Низкое", "Среднее", "Высокое"]
const DIST_NAMES: Array[String] = ["Близко", "Средне", "Далеко"]
const WINDOW_NAMES: Array[String] = ["Во весь экран", "Окно", "Полный экран (монопольный)"]
const SCALE_VALUES: Array[float] = [0.5, 0.67, 0.75, 0.85, 1.0]

const DEFAULTS := {
	"gfx_preset": PRESET_MED,
	"render_scale": 4,          # номер в SCALE_VALUES
	"aa": 2,
	"shadows": 2,
	"ssao": 1,                  # 0 выкл, 1 среднее, 2 высокое
	"ssil": false,
	"ssr": false,
	"sdfgi": false,
	"volfog": false,
	"glow": true,
	"texture_filter": 1,        # анизотропная фильтрация: 0 — 2×, 1 — 8×, 2 — 16×
	"draw_distance": 1,
	"lights": 1,                # сколько фонарей светит по-настоящему: 0 мало, 1 средне, 2 много
	"fps_limit": 60,
	"show_fps": false,
	"vsync": true,
	"window_mode": 0,
	"mouse_sens": 1.0,
	"invert_y": false,
	"volume": 0.8,
	"first_run": true,
}

const GFX_KEYS: Array[String] = ["render_scale", "aa", "shadows", "ssao", "ssil", "ssr", "sdfgi", "volfog", "glow",
	"texture_filter", "draw_distance", "lights"]

const PRESETS := {
	PRESET_MIN: {"render_scale": 2, "aa": 1, "shadows": 1, "ssao": 0, "ssil": false, "ssr": false, "sdfgi": false,
		"volfog": false, "glow": false, "texture_filter": 0, "draw_distance": 0, "lights": 0},
	PRESET_MED: {"render_scale": 4, "aa": 2, "shadows": 2, "ssao": 1, "ssil": false, "ssr": false, "sdfgi": false,
		"volfog": false, "glow": true, "texture_filter": 1, "draw_distance": 1, "lights": 1},
	PRESET_ULTRA: {"render_scale": 4, "aa": 3, "shadows": 3, "ssao": 2, "ssil": true, "ssr": true, "sdfgi": true,
		"volfog": true, "glow": true, "texture_filter": 2, "draw_distance": 2, "lights": 2},
}

var data := {}
var world: Node = null              # мир, к которому применяются настройки окружения (ставит main.gd)


func _ready() -> void:
	load_file()


func get_value(key: String) -> Variant:
	return data.get(key, DEFAULTS.get(key))


func set_value(key: String, value: Variant) -> void:
	data[key] = value
	if GFX_KEYS.has(key):
		data["gfx_preset"] = detect_preset()
	apply()
	changed.emit()


func set_preset(p: int) -> void:
	if PRESETS.has(p):
		for k: String in PRESETS[p]:
			data[k] = PRESETS[p][k]
	data["gfx_preset"] = p
	apply()
	changed.emit()


func detect_preset() -> int:
	for p: int in PRESETS:
		var same := true
		for k: String in PRESETS[p]:
			if get_value(k) != PRESETS[p][k]:
				same = false
				break
		if same:
			return p
	return PRESET_CUSTOM


func load_file() -> void:
	data = DEFAULTS.duplicate()
	var cf := ConfigFile.new()
	if cf.load(PATH) == OK:
		for k: String in DEFAULTS:
			if cf.has_section_key("settings", k):
				var v: Variant = cf.get_value("settings", k)
				if typeof(v) == typeof(DEFAULTS[k]):
					data[k] = v
	if not FPS_LIMITS.has(int(data["fps_limit"])):
		data["fps_limit"] = 60


func save_file() -> void:
	var cf := ConfigFile.new()
	for k: String in data:
		cf.set_value("settings", k, data[k])
	cf.save(PATH)


func guess_preset() -> int:
	## Набор для первого запуска — по видеокарте.
	var name := RenderingServer.get_video_adapter_name().to_lower()
	var kind := RenderingServer.get_video_adapter_type()
	if name.contains("llvmpipe") or name.contains("swiftshader") or name.contains("basic render") or kind == RenderingDevice.DEVICE_TYPE_CPU:
		return PRESET_MIN
	if kind == RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU:
		return PRESET_MIN
	var rx := RegEx.new()
	rx.compile("rtx|rx\\s*(6[6-9]|7[6-9]|9\\d)\\d\\d|arc\\s*[ab]\\d|gtx\\s*(1080|1660|1070)")
	if rx.search(name) != null:
		return PRESET_ULTRA
	return PRESET_MED


func first_run() -> void:
	if not bool(get_value("first_run")):
		return
	data["first_run"] = false
	set_preset(guess_preset())
	var hz := DisplayServer.screen_get_refresh_rate()
	var limit := FPS_LIMITS[FPS_LIMITS.size() - 1]
	for n in FPS_LIMITS:
		if n >= hz - 1.0:
			limit = n
			break
	data["fps_limit"] = limit
	save_file()


# ----------------------------------------------------------------------
# применение
# ----------------------------------------------------------------------
func apply() -> void:
	var vp := get_viewport()
	if vp == null:
		return
	var headless := DisplayServer.get_name() == "headless"
	# кадры
	var vsync := bool(get_value("vsync"))
	var limit := int(get_value("fps_limit"))
	if not headless:
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if vsync else DisplayServer.VSYNC_DISABLED)
		var hz := DisplayServer.screen_get_refresh_rate()
		# Синхронизация с экраном и так держит частоту экрана.  Второй ограничитель на ту же частоту
		# только сбивал бы шаг кадров, поэтому он включается, лишь когда предел ниже частоты экрана.
		Engine.max_fps = 0 if (vsync and hz > 1.0 and limit >= hz - 1.0) else limit
	# картинка
	var aa := int(get_value("aa"))
	vp.msaa_3d = Viewport.MSAA_4X if aa == 5 else (Viewport.MSAA_2X if aa == 4 else Viewport.MSAA_DISABLED)
	vp.use_taa = aa == 3
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if aa == 1 else (Viewport.SCREEN_SPACE_AA_SMAA if aa == 2 else Viewport.SCREEN_SPACE_AA_DISABLED)
	var scale := SCALE_VALUES[clampi(int(get_value("render_scale")), 0, SCALE_VALUES.size() - 1)]
	vp.scaling_3d_scale = scale
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR if scale < 0.99 else Viewport.SCALING_3D_MODE_BILINEAR
	vp.anisotropic_filtering_level = [Viewport.ANISOTROPY_2X, Viewport.ANISOTROPY_8X, Viewport.ANISOTROPY_16X][clampi(int(get_value("texture_filter")), 0, 2)]
	vp.use_occlusion_culling = true
	var dist := clampi(int(get_value("draw_distance")), 0, 2)
	vp.mesh_lod_threshold = [3.0, 1.5, 1.0][dist]
	# тени
	var sh := clampi(int(get_value("shadows")), 0, 3)
	RenderingServer.directional_shadow_atlas_set_size([1024, 2048, 4096, 8192][sh], true)
	RenderingServer.directional_soft_shadow_filter_set_quality([RenderingServer.SHADOW_QUALITY_HARD,
		RenderingServer.SHADOW_QUALITY_SOFT_LOW, RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM,
		RenderingServer.SHADOW_QUALITY_SOFT_HIGH][sh])
	RenderingServer.positional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_LOW if sh < 3 else RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM)
	var ao := clampi(int(get_value("ssao")), 0, 2)
	RenderingServer.environment_set_ssao_quality(RenderingServer.ENV_SSAO_QUALITY_MEDIUM if ao < 2 else RenderingServer.ENV_SSAO_QUALITY_HIGH,
		true, 0.5, 2, 50.0, 300.0)
	RenderingServer.environment_set_volumetric_fog_volume_size(64, 64)
	RenderingServer.environment_set_volumetric_fog_filter_active(true)
	if world != null and world.has_method("apply_settings"):
		world.apply_settings()
	AudioServer.set_bus_volume_db(0, linear_to_db(clampf(float(get_value("volume")), 0.0001, 1.0)))


func apply_window() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var mode := int(get_value("window_mode"))
	var want := DisplayServer.WINDOW_MODE_FULLSCREEN
	if mode == 1:
		want = DisplayServer.WINDOW_MODE_WINDOWED
	elif mode == 2:
		want = DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN
	if DisplayServer.window_get_mode() != want:
		DisplayServer.window_set_mode(want)
