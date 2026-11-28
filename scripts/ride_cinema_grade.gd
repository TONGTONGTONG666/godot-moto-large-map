extends RefCounted

const SIZE := 17
const AURORA := 5
const CLEAN := 7
const IDS := ["imax", "gt", "horizon", "storm", "chrome", "aurora", "tokyo", "agx"]
const NAMES := ["IMAX 史诗海岸", "GT 海岸德味大片", "地平线黄金落日", "北欧暗黑风暴",
	"富士 Classic Chrome", "极光星海之夜", "东京湾宽银幕霓虹", "原版纯净 AgX"]
const MONTEREY_LOOKS := [4, 2, 3]
const MONTEREY_NAMES := ["白天 · 自然纪实", "黄昏 · 地平线暖阳", "夜晚 · 冷湿柏油"]

# 顺序为日间阴影、夜间阴影、高光偏色，以及对比、饱和、植被校色。
const PALETTES := [
	[Vector3(-.047,.002,.055), Vector3(-.046,.030,.087), Vector3(.102,.044,-.066), Vector3(.19,1.05,.85)],
	[Vector3(-.042,.020,.043), Vector3(-.041,.024,.055), Vector3(.052,.031,-.022), Vector3(.32,.96,.92)],
	[Vector3(-.071,.002,.103), Vector3(.039,-.018,.109), Vector3(.169,.060,-.133), Vector3(.21,1.13,.70)],
	[Vector3(-.054,.003,.074), Vector3(-.047,.020,.085), Vector3(-.024,.008,.055), Vector3(.34,.71,.75)],
	[Vector3(-.038,.042,.031), Vector3(-.022,.039,.043), Vector3(.062,.035,-.031), Vector3(.10,.91,.36)],
	[Vector3(-.035,.036,.050), Vector3(-.034,.053,.070), Vector3(.031,-.009,.080), Vector3(.08,1.06,0)],
	[Vector3(-.066,.054,.061), Vector3(-.084,.069,.081), Vector3(.134,.044,-.090), Vector3(.23,1.09,.64)],
]
# 分别为日光束、夜间横向炫光和胶片溢光的峰值。
const OPTICS := [Vector3(.135,0,.145), Vector3(0,0,.05), Vector3(0,0,.15),
	Vector3(0,0,.04), Vector3(0,0,.075), Vector3(0,0,.085), Vector3(0,.32,.10), Vector3.ZERO]
# 面镜折射、日间鬼影与高速径向模糊的风格峰值。
const RIDE_OPTICS := [Vector3(.90,.039,.83), Vector3(.70,0,.60), Vector3(.84,.074,1.0),
	Vector3(.94,0,.55), Vector3(.66,0,.48), Vector3(.78,0,.60), Vector3(.80,0,.74), Vector3.ZERO]
# 依次叠加到天气时钟的亮度、已有辉光强度及雾光冷暖。
const LIGHTING := [Vector3(.008,.012,.018), Vector3(-.008,0,.004), Vector3(.014,.029,.044),
	Vector3(-.012,-.008,-.025), Vector3(.009,.005,.008), Vector3(.008,.006,-.016),
	Vector3(.004,.021,.012), Vector3.ZERO]

var index := 0
var _layer: CanvasLayer
var _finish: ShaderMaterial
var _luts: Array[ImageTexture3D] = []
var _last_mix := Vector2(-1,-1)
var _last_ray := -1.0
var _last_flare := 0.0
var _rain := 0.0
var _blur := 0.0
var _travel := Vector3.ZERO
var _sky: ShaderMaterial
var _sky_parameter: StringName
var _sky_default := 0.0
var _sky_inherited := false
var _sky_peak := 1.0
var _sky_mix := 0.0

func bind_sky(material: ShaderMaterial) -> void:
	if _sky != null and _sky_mix > 0.0:
		_sky.set_shader_parameter(_sky_parameter, null if _sky_inherited else _sky_default)
	_sky = null
	_sky_mix = 0.0
	if material == null or material.shader == null:
		return
	var parameters := material.shader.get_shader_uniform_list()
	for candidate: StringName in [&"aurora_boost", &"aurora_strength"]:
		for parameter in parameters:
			if parameter.name != candidate or parameter.type != TYPE_FLOAT:
				continue
			var initial: Variant = material.get_shader_parameter(candidate)
			_sky_inherited = initial == null
			if _sky_inherited:
				initial = RenderingServer.shader_get_parameter_default(material.shader.get_rid(), candidate)
			_sky = material
			_sky_parameter = candidate
			_sky_default = initial if initial is float else 0.0
			_sky_peak = maxf(1.0, _sky_default)
			if parameter.hint == PROPERTY_HINT_RANGE:
				_sky_peak = maxf(_sky_default, String(parameter.hint_string).get_slice(",", 1).to_float())
			return

func step_sky(delta: float) -> void:
	var target := 1.0 if index == AURORA else 0.0
	if _sky == null or _sky_mix == target:
		return
	_sky_mix = move_toward(_sky_mix, target, delta * 1.8)
	var value := lerpf(_sky_default, _sky_peak, smoothstep(0, 1, _sky_mix))
	_sky.set_shader_parameter(_sky_parameter, null if _sky_inherited and _sky_mix == 0.0 else value)

func resolve(value: Variant) -> int:
	if value is int:
		return value if value >= 0 and value <= CLEAN else -1
	if value is String or value is StringName:
		var found := IDS.find(String(value).to_lower())
		return found if found >= 0 else NAMES.find(String(value))
	return -1

func setup(parent: Node) -> void:
	if DisplayServer.get_name() == "headless":
		return
	for style in CLEAN:
		_luts.append(_make_lut(style, false))
		_luts.append(_make_lut(style, true))
	_finish = ShaderMaterial.new()
	_finish.shader = preload("res://scripts/cinema_optics.gdshader")
	_layer = CanvasLayer.new()
	_layer.name = "CinemaOptics"
	_layer.layer = -1
	parent.add_child(_layer)
	var screen := ColorRect.new()
	screen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen.material = _finish
	_layer.add_child(screen)
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	select(index)

func release() -> void:
	bind_sky(null)
	if _finish != null:
		_finish.set_shader_parameter("day_lut", null)
		_finish.set_shader_parameter("night_lut", null)
	_luts.clear()

func select(style: int, overlay_open := false) -> void:
	index = style
	if _layer == null:
		return
	set_overlay(overlay_open)
	if index == CLEAN:
		return
	_finish.set_shader_parameter("day_lut", _luts[2 * index])
	_finish.set_shader_parameter("night_lut", _luts[2 * index + 1])
	_finish.set_shader_parameter("halation_strength", OPTICS[index].z)
	_finish.set_shader_parameter("halation_tint", Vector3(.59,.79,1.0) if index == AURORA else Vector3(1.0,.29,.095))
	_finish.set_shader_parameter("god_ray_strength", 0.0)
	_last_ray = 0.0
	_last_mix = Vector2(-1,-1)

func set_overlay(open: bool) -> void:
	if _layer != null:
		_layer.visible = not open and index != CLEAN
		if not _layer.visible:
			_rain = 0.0
			_blur = 0.0
			_last_flare = 0.0
			_finish.set_shader_parameter("visor_rain", 0.0)
			_finish.set_shader_parameter("speed_blur", 0.0)
			_finish.set_shader_parameter("flare_strength", 0.0)

static func lut_mix(night: float, cloud: float) -> float:
	return night + (1.0 - night) * cloud * .16

static func project_sun(camera: Camera3D, sun: Vector3, strength: float) -> Vector3:
	var view := camera.get_camera_transform()
	if strength <= .001 or -view.basis.z.dot(sun) <= .01:
		return Vector3.ZERO
	var frame := camera.get_viewport().get_visible_rect()
	var at := camera.unproject_position(view.origin + sun * 1000.0)
	var uv := (at - frame.position) / frame.size
	var margin := minf(minf(uv.x, 1.0 - uv.x), minf(uv.y, 1.0 - uv.y))
	return Vector3(uv.x, uv.y, strength * smoothstep(0.0, .10, margin))

func step(camera: Camera3D, night: float, cloud: float, sun: Vector3, third_person: bool,
		rainfall: float, speed_kph: float, lean: float, delta: float) -> void:
	if _layer == null or not _layer.visible:
		return
	var blend := Vector2(lut_mix(night, cloud), night)
	if blend != _last_mix:
		_finish.set_shader_parameter("grade_mix", blend.x)
		_finish.set_shader_parameter("night_level", night)
		_finish.set_shader_parameter("anamorphic_strength", OPTICS[index].y * night)
		_last_mix = blend
	var peaks: Vector3 = RIDE_OPTICS[index]
	var rain_target := peaks.x * smoothstep(.08, .70, rainfall) if not third_person else 0.0
	var rain := move_toward(_rain, rain_target, delta * 1.8) if rain_target > 0.0 else 0.0
	if rain != _rain:
		_finish.set_shader_parameter("visor_rain", rain)
		_rain = rain
	if rain > .001:
		var wind := smoothstep(0, 180, speed_kph)
		var crossflow := sin(lean) * .54
		_travel = (_travel + Vector3(crossflow, .27 + .28 * wind, 1.55 * wind) * delta).posmod(128.0)
		_finish.set_shader_parameter("visor_travel", _travel)
		_finish.set_shader_parameter("visor_wind", wind)
		_finish.set_shader_parameter("visor_crossflow", crossflow)
	var speed_blur := smoothstep(52.0, 168.0, speed_kph)
	# 淡入区抑制低速下不可见的采样，追尾视角保留较晚的起效速度。
	var response := smoothstep(55.0, 64.0, speed_kph) * 1.12 if not third_person \
		else smoothstep(65.0, 79.0, speed_kph)
	var blur := minf(1.0, peaks.z * speed_blur * response)
	if blur != _blur:
		_finish.set_shader_parameter("speed_blur", blur)
		_blur = blur
	var daylight := (1.0 - night) * (1.0 - cloud)
	var ray: float = daylight * OPTICS[index].x
	var flare := peaks.y * daylight if rainfall <= 0.0 and night == 0.0 else 0.0
	var shaft := Vector3.ZERO
	if maxf(ray, flare) > .001:
		shaft = project_sun(camera, sun, 1.0)
	ray *= shaft.z
	flare *= shaft.z
	if maxf(ray, flare) > .001:
		_finish.set_shader_parameter("sun_uv", Vector2(shaft.x, shaft.y))
	if ray != _last_ray:
		_finish.set_shader_parameter("god_ray_strength", ray)
		_last_ray = ray
	if flare != _last_flare:
		_finish.set_shader_parameter("flare_strength", flare)
		_last_flare = flare

func _make_lut(style: int, night: bool) -> ImageTexture3D:
	var palette: Array = PALETTES[style]
	var shadow: Vector3 = palette[1 if night else 0]
	var light: Vector3 = palette[2]
	var curve: Vector3 = palette[3]
	var slices: Array[Image] = []
	for blue in SIZE:
		var slice := Image.create_empty(SIZE, SIZE, false, Image.FORMAT_RGBA8)
		for green in SIZE:
			for red in SIZE:
				var rgb := Vector3(red, green, blue) / float(SIZE - 1)
				var luma := rgb.dot(Vector3(.2126,.7152,.0722))
				var warm := smoothstep(.02, .35, rgb.x - rgb.z)
				var foliage := maxf(0, minf(rgb.y - rgb.z, rgb.y - rgb.x + .08)) * curve.z
				var sat := curve.y + (.44 * warm if style == 3 else 0.0)
				var result := Vector3.ONE * luma + (rgb - Vector3.ONE * luma) * sat
				if style == AURORA:
					var emerald := maxf(0.0, rgb.y - maxf(rgb.x, rgb.z))
					var violet := maxf(0.0, minf(rgb.x, rgb.z) - rgb.y)
					result += Vector3(-.045,.048,.075) * emerald + Vector3(.11,-.018,.065) * violet
				result += Vector3(.10,-.24,-.11) * foliage
				var contrast := (luma - .5) * luma * (1.0 - luma) * curve.x * 3.0
				var toe := (.032 if night else .012) * (1.0 - luma) * (1.0 - luma)
				result += Vector3.ONE * (contrast + toe)
				result += shadow * (1.0 - smoothstep(.16,.65,luma)) * smoothstep(0,.17,luma)
				var shoulder := smoothstep(.34,.86,luma) * (1.0 - .76 * smoothstep(.86,1.0,luma))
				result += light * shoulder * (1.0 - .9 * warm if style == 3 else 1.0)
				slice.set_pixel(red, green, Color(result.x, result.y, result.z).clamp())
		slices.append(slice)
	var lut := ImageTexture3D.new()
	var error := lut.create(Image.FORMAT_RGBA8, SIZE, SIZE, SIZE, false, slices)
	if error != OK:
		push_error("电影 LUT 创建失败 · %s" % error_string(error))
	return lut
