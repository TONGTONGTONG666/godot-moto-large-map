extends RefCounted
const TireDynamics = preload("res://scripts/ride_dynamics.gd")
const TownRoutes = preload("res://scripts/town_routes.gd")

const PAD := TownRoutes.PAD
const DRIFT_CENTER := Vector2(350.0, -55.0)
const RUN_SECONDS := 20.0

var pitch := 0.0
var pitch_velocity := 0.0
var preload_amount := 0.0
var slip := 0.0
var rear_scrub := 0.0
var sliding := false
var lifting := false
var _slip_velocity := 0.0
var _slide_side := 0.0
var _centered_time := 0.0

static func contains(point: Vector3) -> bool:
	return PAD.has_point(Vector2(point.x, point.z))

func step(delta: float, controls: Dictionary, speed: float, gear: int, grounded: bool,
		wheelie_input: bool, lift_scale: float, loose: float, road_pitch: float, at_pad: bool,
		front_unload: float, rear_grip: float, rear_use: float, surface_state: Vector2) -> void:
	var grade_support := 1.0 - smoothstep(.17, .43, absf(road_pitch))
	var power_lift := smoothstep(.36, .70, front_unload) * smoothstep(.83, .99, controls.throttle)
	_step_lift(delta, controls, speed, gear, grounded and (wheelie_input or power_lift > .001),
		lift_scale * (1.0 if wheelie_input else power_lift * .29), loose, grade_support, front_unload, rear_grip)
	_step_slide(delta, controls, speed, grounded and pitch < .052, loose, grade_support, at_pad, rear_use, surface_state, lift_scale)

func _step_lift(delta: float, controls: Dictionary, speed: float, gear: int, requested: bool,
		scale: float, loose: float, grade_support: float, front_unload: float, rear_grip: float) -> void:
	var throttle: float = controls.throttle
	var brakes := maxf(controls.rear, controls.front * 1.9)
	var balancing := pitch > .052
	var can_lift: bool = requested and gear in [1, 2] and speed >= (9.0 if balancing else 11.5) \
		and speed <= (86.0 if balancing else 67.0) and grade_support > .14 and rear_grip > 2.2 \
		and absf(controls.steer) < .61 and controls.clutch < .30 and absf(slip) < .055
	var effort := smoothstep(lerpf(.42, .55, loose), .94, throttle)
	var drive := smoothstep(.02, .39, front_unload)
	var braked := smoothstep(.055, .37, brakes)
	var load := effort * (1.0 - braked) if can_lift else 0.0
	# A brief load into the rear spring precedes rotation about the rear contact.
	preload_amount = move_toward(preload_amount, load, delta * (5.8 if load > preload_amount else 9.0))
	var support := grade_support * lerpf(.65, 1.0, smoothstep(2.2, 7.6, rear_grip))
	var speed_support := lerpf(.80, 1.0, smoothstep(11.5, 19.0, speed)) * (1.0 - smoothstep(71.0, 86.0, speed))
	var target := deg_to_rad(34.0) * scale * support * speed_support * pow(preload_amount, 1.28) \
		* lerpf(.70, 1.06, drive) if can_lift else 0.0
	lifting = target > .045 and brakes < .28
	var spring := lerpf(92.0, 240.0, braked) if target < pitch else 92.0
	var damping := lerpf(16.0, 27.0, braked)
	pitch_velocity += ((target - pitch) * spring - pitch_velocity * damping) * delta
	pitch = minf(pitch + pitch_velocity * delta, deg_to_rad(39.0))
	if pitch <= 0.0 or (target < .001 and pitch < .0015 and absf(pitch_velocity) < .035):
		pitch = 0.0
		pitch_velocity = 0.0

func _step_slide(delta: float, controls: Dictionary, speed: float, planted: bool, loose: float,
		grade_support: float, at_pad: bool, rear_use: float, surface_state: Vector2, agility: float) -> void:
	var steer: float = controls.steer
	var throttle: float = controls.throttle
	var rear: float = controls.rear
	var wet := clampf(surface_state.x + surface_state.y * .65, 0.0, 1.0)
	var sliding_surface := clampf(loose * .75 + wet * .58, 0.0, 1.0)
	var min_slide_speed := lerpf(24.0, 19.0, loose)
	var can_slide: bool = planted and speed >= min_slide_speed - (4.5 if sliding else 0.0) \
		and speed <= 85.0 and grade_support > .22 and controls.front < .22
	var brake_entry := rear >= lerpf(.40, .28, sliding_surface) and throttle >= .14
	var power_entry := throttle > .79 and sliding_surface > .30 and absf(steer) > .53
	var entry := rear_use >= lerpf(.86, .75, sliding_surface) and absf(steer) >= .36 and (brake_entry or power_entry)
	if not sliding and can_slide and entry and absf(slip) < .065:
		_slide_side = signf(steer)
		sliding = true
	var countersteer := maxf(0.0, -steer * _slide_side)
	# The rear stays out while the front points into the direction of travel.
	# An opposite steering input tightens the slip without instantly flipping sides.
	_centered_time = _centered_time + delta if absf(steer) <= .13 else 0.0
	sliding = sliding and can_slide and throttle >= .18 and _centered_time < .145
	var target := 0.0
	if sliding:
		var load := maxf(maxf(rear * .88, throttle), smoothstep(.63, 1.26, rear_use))
		var angle := lerpf(11.0, 34.0, smoothstep(.14, .89, absf(steer))) * lerpf(.67, 1.0, load)
		var catch := smoothstep(.04, .83, countersteer)
		angle = lerpf(angle, lerpf(7.0, 18.0, throttle), catch * .91)
		var support := lerpf(1.0, 1.17, wet) if at_pad else lerpf(.76, 1.07, sliding_surface) * grade_support
		var reserve_weight := lerpf(.77, 1.04, smoothstep(.58, 1.25, rear_use))
		var release := smoothstep(.15, .45, throttle) * (1.0 - smoothstep(.06, .30, rear) * (1.0 - smoothstep(.30, .58, rear)) * .28)
		target = _slide_side * deg_to_rad(angle) * support * reserve_weight * release * lerpf(.88, 1.03, smoothstep(.66, 1.16, agility))
	var spring := 88.0 if sliding else lerpf(64.0, 40.0, sliding_surface) + countersteer * 10.0
	var damping := 16.0 if sliding else lerpf(14.4, 12.3, sliding_surface)
	_slip_velocity += ((target - slip) * spring - _slip_velocity * damping) * delta
	slip = clampf(slip + _slip_velocity * delta, -.64, .64)
	if not sliding and (slip * _slide_side < 0.0 or (absf(slip) < .003 and absf(_slip_velocity) < .04)):
		slip = 0.0
		_slip_velocity = 0.0
		_slide_side = 0.0
	var scrub_target := smoothstep(.036, .30, absf(slip))
	rear_scrub = lerpf(rear_scrub, scrub_target if planted else 0.0,
		1.0 - exp(-delta * (12.0 if sliding else 8.0)))

func control_lean(request: float) -> float:
	var recovery := smoothstep(.04, .24, absf(slip))
	var turning_input := maxf(request * _slide_side, .22)
	return lerpf(request, _slide_side * turning_input, recovery * .84) \
		* (1.0 - smoothstep(.0, .37, pitch) * .74)

func fork_angle(rolling_angle: float) -> float:
	var weight := smoothstep(.035, .22, absf(slip)) * .94
	return lerpf(rolling_angle, clampf(slip * .62, -.29, .29), weight)

func reset() -> void:
	pitch = 0.0
	pitch_velocity = 0.0
	preload_amount = 0.0
	slip = 0.0
	rear_scrub = 0.0
	_slip_velocity = 0.0
	_slide_side = 0.0
	_centered_time = 0.0
	sliding = false
	lifting = false

static func build_pad(world: Node3D) -> void:
	# Follow the ground under the paint. The terrain stays the only collision
	# surface, so crossing the edge of the pad cannot catch the chassis.
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	append_patch(surface, world, PAD, .055)
	var pavement := add_mesh(world, surface, world.mats.asphalt, "StuntPadAsphalt")
	pavement.set_meta("practice_circle_center", DRIFT_CENTER)
	var border := world.mats.white.duplicate() as StandardMaterial3D
	border.albedo_color = Color("#c4bfb0")
	var start_paint := border.duplicate() as StandardMaterial3D
	start_paint.albedo_color = Color("#d5af5d")
	world.mats.practice_border = border
	world.mats.practice_start = start_paint
	var lines := SurfaceTool.new()
	lines.begin(Mesh.PRIMITIVE_TRIANGLES)
	for z: float in [PAD.position.y+.8, PAD.end.y-1.0]:
		append_patch(lines, world, Rect2(PAD.position.x+1.0, z, PAD.size.x-2.0, .20), .083)
	for x: float in [PAD.position.x+1.0, PAD.end.x-1.2]:
		append_patch(lines, world, Rect2(x, PAD.position.y+.8, .20, PAD.size.y-1.6), .083)
	for x: int in range(244, 373, 8):
		if x < 329 or x > 371:
			append_patch(lines, world, Rect2(x, -56.0, 3.0, .17), .083)
	for radius: float in [11.0, 19.0]:
		paint_circle(lines, world, DRIFT_CENTER, radius)
	for z: float in [-80.0, -73.0]:
		for x: int in range(252, 302, 5):
			append_patch(lines, world, Rect2(x, z, 2.2, .17), .083)
	add_mesh(world, lines, border, "StuntPadLines")
	lines = SurfaceTool.new()
	lines.begin(Mesh.PRIMITIVE_TRIANGLES)
	for p: Vector2 in [Vector2(246, -56), Vector2(271, -56)]:
		append_patch(lines, world, Rect2(p.x, p.y-3.0, .30, 6.0), .093)
	add_mesh(world, lines, start_paint, "StuntPadStartLines")

static func paint_circle(surface: SurfaceTool, world: Node3D, center: Vector2, radius: float) -> void:
	for i: int in range(96):
		if i % 12 >= 9:
			continue
		var a := Vector2.from_angle(TAU*i/96.0)
		var b := Vector2.from_angle(TAU*(i+1)/96.0)
		var corners: Array[Vector2] = [center+a*(radius-.08), center+b*(radius-.08),
			center+a*(radius+.08), center+b*(radius+.08)]
		for j: int in [0, 2, 1, 1, 2, 3]:
			var at := corners[j]
			surface.add_vertex(Vector3(at.x, world.height_at(at.x, at.y)+.084, at.y))

static func append_patch(surface: SurfaceTool, world: Node3D, rect: Rect2, lift: float) -> void:
	var columns := ceili(rect.size.x)
	var rows := ceili(rect.size.y)
	var step := rect.size / Vector2(columns, rows)
	for row: int in range(rows):
		for column: int in range(columns):
			var origin := rect.position + Vector2(column, row)*step
			var corners: Array[Vector2] = [origin, origin+Vector2(0, step.y), origin+step, origin+Vector2(step.x, 0)]
			var sampled: Array[Vector3] = []
			for p: Vector2 in corners:
				sampled.append(Vector3(p.x, world.height_at(p.x, p.y)+lift, p.y))
			for i: int in [0, 2, 1, 0, 3, 2]:
				surface.set_uv(corners[i]/4.0)
				surface.add_vertex(sampled[i])

static func add_mesh(world: Node3D, surface: SurfaceTool, material: Material, mesh_name: String) -> MeshInstance3D:
	surface.generate_normals()
	surface.index()
	var mesh := MeshInstance3D.new()
	mesh.name = mesh_name
	mesh.mesh = surface.commit()
	mesh.material_override = material
	world.add_child(mesh)
	if mesh_name == "StuntPadAsphalt":
		TireDynamics.add_tire_surface(mesh, false)
	return mesh
