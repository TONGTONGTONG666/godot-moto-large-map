extends Control

var raw_point: Vector2 = Vector2.ZERO
var target: Vector2 = Vector2.ZERO
var show_target: bool = false
var path_points: Array[Vector2] = []
var envelope: Array[float] = []
var steer_deadzone: float = 0.08
var rear_deadzone: float = 0.15
var center_point: Vector2 = Vector2.ZERO
var rear_enabled: bool = true
var sample_clock: float = 0.0
const CYAN: Color = Color("#48d9c9")
const MUTED: Color = Color("#60758c")
const ORANGE: Color = Color("#ffb26b")

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(400, 300)
	envelope.resize(72)
	envelope.fill(0.0)

func add_sample(point: Vector2, delta: float) -> void:
	raw_point = point
	sample_clock += delta
	if sample_clock > 1.0 / 60.0:
		sample_clock -= 1.0 / 60.0
		path_points.append(point)
		if path_points.size() > 180:
			path_points.pop_front()
		if point.length() > 0.05:
			var sector: int = posmod(int(round(point.angle() / TAU * 72.0)), 72)
			envelope[sector] = maxf(envelope[sector], point.length())
	queue_redraw()

func clear_history() -> void:
	path_points.clear()
	envelope.fill(0.0)
	queue_redraw()

func _draw() -> void:
	var origin: Vector2 = size * 0.5
	var radius: float = minf(size.x - 110.0, size.y - 50.0) * 0.5
	var box: Rect2 = Rect2(origin - Vector2.ONE * radius, Vector2.ONE * radius * 2.0)
	draw_rect(box, Color("#101c2a"), true)
	for index: int in range(-4, 5):
		var offset: float = float(index) / 4.0 * radius
		draw_line(origin + Vector2(offset, -radius), origin + Vector2(offset, radius), Color("#203144"), 1.0)
		draw_line(origin + Vector2(-radius, offset), origin + Vector2(radius, offset), Color("#203144"), 1.0)
	draw_rect(box, Color("#3c5269"), false, 1.0)
	draw_arc(origin, radius, 0.0, TAU, 96, MUTED, 1.3, true)
	# Only a reference circle: not an assumption that the actual gate is circular.
	var negative_x: float = (center_point.x - steer_deadzone * (1.0 + center_point.x)) * radius
	var positive_x: float = (center_point.x + steer_deadzone * (1.0 - center_point.x)) * radius
	draw_rect(Rect2(origin + Vector2(negative_x, -radius), Vector2(positive_x - negative_x, radius * 2.0)), Color(0.2, 0.5, 0.6, 0.10), true)
	if rear_enabled:
		var threshold_y: float = origin.y + (center_point.y + rear_deadzone * (1.0 - center_point.y)) * radius
		draw_line(Vector2(origin.x - radius, threshold_y), Vector2(origin.x + radius, threshold_y), ORANGE.darkened(0.35), 1.5)
	for index: int in range(72):
		if envelope[index] <= 0.05:
			continue
		var angle: float = float(index) / 72.0 * TAU
		draw_circle(origin + Vector2(cos(angle), sin(angle)) * envelope[index] * radius, 2.0, Color("#42675f"))
	if path_points.size() > 1:
		for index: int in range(1, path_points.size()):
			var alpha: float = float(index) / float(path_points.size()) * 0.65
			draw_line(origin + path_points[index - 1] * radius, origin + path_points[index] * radius, Color(CYAN, alpha), 1.5, true)
	draw_line(origin + Vector2(-radius, 0), origin + Vector2(radius, 0), MUTED, 1.0)
	draw_line(origin + Vector2(0, -radius), origin + Vector2(0, radius), MUTED, 1.0)
	draw_circle(origin + center_point * radius, 4.0, ORANGE)
	if show_target:
		var target_position: Vector2 = origin + target * radius
		draw_circle(target_position, radius * 0.12, Color(ORANGE, 0.09))
		draw_arc(target_position, radius * 0.12, 0.0, TAU, 32, ORANGE, 1.5, true)
	var point: Vector2 = origin + raw_point * radius
	draw_line(origin, point, Color(CYAN, 0.4), 1.5)
	draw_circle(point, 10.0, Color(CYAN, 0.12))
	draw_circle(point, 5.0, CYAN)

