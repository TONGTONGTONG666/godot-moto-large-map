extends CanvasLayer

const Drops = preload("res://assets/weather/visor_raindrops.gdshader")
const RAIN_THRESHOLD := 0.08
const STREAK_SPEED_KPH := 180.0
const GRID := Vector2i(28, 18)

var active_rain: float:
	get: return _active_rain
var streak_level: float:
	get: return _streak_level

var _enabled := true
var _screen: ShaderMaterial
var _pane: MultiMeshInstance2D
var _active_rain := 0.0
var _streak_level := 0.0
var _time := 0.0

func _init() -> void:
	layer = 18
	visible = false

func _ready() -> void:
	var copy := BackBufferCopy.new()
	copy.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT
	add_child(copy)
	_screen = ShaderMaterial.new()
	_screen.shader = Drops
	_pane = MultiMeshInstance2D.new()
	_pane.multimesh = _make_drop_mesh()
	_pane.material = _screen
	add_child(_pane)
	get_viewport().size_changed.connect(_resize_pane)
	_resize_pane()

func set_enabled(enabled: bool) -> void:
	_enabled = enabled
	if not enabled:
		_clear()

func step(delta: float, first_person: bool, rainfall: float, speed_kph: float, under_cover: bool) -> void:
	if not _enabled or not first_person or rainfall < RAIN_THRESHOLD:
		_clear()
		return
	var speed := clampf(speed_kph / STREAK_SPEED_KPH, 0.0, 1.0)
	var target := 0.0 if under_cover else clampf(rainfall, 0.0, 1.0)
	var response := lerpf(0.63, 1.15, speed) if under_cover else 2.4
	_active_rain = move_toward(_active_rain, target, maxf(delta, 0.0) * response)
	if _active_rain <= 0.0:
		_clear()
		return
	_streak_level = smoothstep(0.0, 1.0, speed)
	visible = true
	if _screen != null:
		_time = fposmod(_time + maxf(delta, 0.0) * (1.0 + speed), 256.0)
		_screen.set_shader_parameter(&"rain_intensity", _active_rain)
		_screen.set_shader_parameter(&"speed_norm", speed)
		_screen.set_shader_parameter(&"time_sec", _time)
		_screen.set_shader_parameter(&"streak_strength", _streak_level)

func _clear() -> void:
	visible = false
	_active_rain = 0.0
	_streak_level = 0.0

func _make_drop_mesh() -> MultiMesh:
	var cell := Vector2.ONE / Vector2(GRID)
	var centers := PackedVector2Array()
	for row in GRID.y:
		for column in GRID.x:
			var center := (Vector2(column, row) + Vector2(0.5, 0.5)) * cell
			if center.distance_squared_to(Vector2(0.5, 0.5)) > 0.27 * 0.27:
				centers.append(center)
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	var drops := MultiMesh.new()
	drops.transform_format = MultiMesh.TRANSFORM_2D
	drops.use_custom_data = true
	drops.mesh = quad
	drops.instance_count = centers.size()
	var random := RandomNumberGenerator.new()
	random.seed = 502371
	for index in centers.size():
		var center := centers[index]
		drops.set_instance_transform_2d(index, Transform2D(Vector2(cell.x, 0.0), Vector2(0.0, cell.y), center))
		drops.set_instance_custom_data(index, Color(center.x, center.y, random.randf(), random.randf()))
	return drops

func _resize_pane() -> void:
	var frame := get_viewport().get_visible_rect()
	var aspect := frame.size.x / maxf(frame.size.y, 1.0)
	_pane.position = frame.position
	_pane.scale = frame.size
	_screen.set_shader_parameter(&"view_aspect", aspect)
	_screen.set_shader_parameter(&"cell_aspect", maxf(0.1, aspect * float(GRID.y) / GRID.x))
