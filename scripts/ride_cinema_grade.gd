extends RefCounted

const SIZE := 17
const CLEAN := 6
const IDS := ["imax", "gt", "horizon", "storm", "chrome", "tokyo", "agx"]
const NAMES := ["IMAX 史诗海岸", "GT 海岸德味大片", "地平线黄金落日", "北欧暗黑风暴",
	"富士 Classic Chrome", "东京湾宽银幕霓虹", "原版纯净 AgX"]

# 顺序为日间阴影、夜间阴影、高光偏色，以及对比、饱和、植被校色。
const PALETTES := [
	[Vector3(-.047,.002,.055), Vector3(-.046,.030,.087), Vector3(.102,.044,-.066), Vector3(.19,1.05,.85)],
	[Vector3(-.042,.020,.043), Vector3(-.041,.024,.055), Vector3(.052,.031,-.022), Vector3(.32,.96,.92)],
	[Vector3(-.071,.002,.103), Vector3(.039,-.018,.109), Vector3(.169,.060,-.133), Vector3(.21,1.13,.70)],
	[Vector3(-.054,.003,.074), Vector3(-.047,.020,.085), Vector3(-.024,.008,.055), Vector3(.34,.71,.75)],
	[Vector3(-.038,.042,.031), Vector3(-.022,.039,.043), Vector3(.062,.035,-.031), Vector3(.10,.91,.36)],
	[Vector3(-.066,.054,.061), Vector3(-.084,.069,.081), Vector3(.134,.044,-.090), Vector3(.23,1.09,.64)],
]
# 分别为日光束、夜间横向炫光和胶片溢光的峰值。
const OPTICS := [Vector3(.19,0,.19), Vector3(0,0,.05), Vector3(0,0,.15),
	Vector3(0,0,.04), Vector3(0,0,.075), Vector3(0,.32,.10), Vector3.ZERO]
# 依次叠加到天气时钟的亮度、已有辉光强度及雾光冷暖。
const LIGHTING := [Vector3(.008,.012,.018), Vector3(-.008,0,.004), Vector3(.014,.029,.044),
	Vector3(-.012,-.008,-.025), Vector3(.009,.005,.008), Vector3(.004,.021,.012), Vector3.ZERO]

var index := 0
var _layer: CanvasLayer
var _finish: ShaderMaterial
var _luts: Array[ImageTexture3D] = []
var _last_mix := Vector2(-1,-1)
var _last_ray := -1.0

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
	_finish.set_shader_parameter("god_ray_strength", 0.0)
	_last_ray = 0.0
	_last_mix = Vector2(-1,-1)

func set_overlay(open: bool) -> void:
	if _layer != null:
		_layer.visible = not open and index != CLEAN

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

func step(camera: Camera3D, night: float, cloud: float, sun: Vector3) -> void:
	if _layer == null or not _layer.visible:
		return
	var blend := Vector2(lut_mix(night, cloud), night)
	if blend != _last_mix:
		_finish.set_shader_parameter("grade_mix", blend.x)
		_finish.set_shader_parameter("night_level", night)
		_finish.set_shader_parameter("anamorphic_strength", OPTICS[index].y * night)
		_last_mix = blend
	if OPTICS[index].x <= 0.0:
		return
	var shaft := project_sun(camera, sun, OPTICS[index].x * (1.0 - night) * (1.0 - cloud))
	if shaft.z > .001:
		_finish.set_shader_parameter("sun_uv", Vector2(shaft.x, shaft.y))
	if shaft.z != _last_ray:
		_finish.set_shader_parameter("god_ray_strength", shaft.z)
		_last_ray = shaft.z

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
