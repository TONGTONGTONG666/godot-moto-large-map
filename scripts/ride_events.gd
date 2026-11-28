extends Node3D

const Stunts = preload("res://scripts/ride_stunts.gd")
const Replay = preload("res://scripts/ride_replay.gd")
const Inland = preload("res://scripts/inland_routes.gd")
const North = preload("res://scripts/north_coast_routes.gd")
const EastActivities = preload("res://scripts/east_activities.gd")
const SAVE_PATH := "user://ride-event-records.cfg"
const DELIVERY_BAY := Vector2(361.0, -145.4)
const BAY_SIZE := Vector2(8.0, 3.8)
const SUPPLY_BAY_SIZE := Vector2(4.7, 6.8)
const SERVICE_PICKUP_SIZE := Vector2(3.7, 7.0)
const SERVICE_BAY_SIZE := Vector2(2.8, 5.2)
const SERVICE_STOP_SECONDS := 1.0
const SERVICE_REVERSE_DISTANCE := .5
const SERVICE_ALIGNMENT := .9063 # Within 25 degrees of the exit heading.
const SAMPLE_SECONDS := 1.2
const SAMPLE_BAY_SIZE := Vector2(4.8,7.8)
const GRAVEL_CARGO_SPEED := 50.0
const WHEELIE := 3
const DRIFT := 4
const SUPPLY := 5
const TOUR := 6
const QUARRY_TRIAL := 7
const NORTH_SERVICE := 8
const EAST_FIRST := 9
const CIRCUIT_LAPS := 2
const EVENT_IDS := ["delivery", "coast", "trail", "wheelie", "drift", "south_bay_supply", "tour", "quarry_trial", "pilot_supply"] + EastActivities.IDS
const EVENT_NAMES := ["海岸送件", "西岸计时 · 公路", "西岸计时 · 林道", "特技场 · 翘头", "特技场 · 漂移", "南湾补给", "海岸路书", "采石场计时 · 碎石坡", "灯岬勤务"] + EastActivities.NAMES
const EVENT_HINTS := [
	"沿公路进城，在店门前的蓝色装卸区刹停。",
	"沿西岸铺装道路穿过计时门。",
	"走林道到同一个终点，试试 ADV 或越野车。",
	"稳住油门，挑战单次翘头的距离。",
	"从后刹开始，挑战单次漂移的分数。",
	"从东岸渡口把补给送到南湾鱼市。",
	"到岛上和大陆的地标停车盖章。",
	"沿外圈碎石路过门，先爬坡，再走下坡弯。",
	"从运盐码头取件，送到灯岬引航站。",
] + EastActivities.HINTS

var courses: Array[Dictionary] = []
var selection := 0
var active := false
var result := ""
var result_detail := ""
var impact_count := 0
var cargo := 100.0
var elapsed := 0.0
var penalty := 0.0
var gate_index := 0
var moving := false
var stop_hold := 0.0
var off_route := false
var bike_kind := ""
var records := ConfigFile.new()
var record_path := SAVE_PATH
var stunt_score := 0.0
var stunt_angle := 0.0
var reference: Replay
var split_delta := 0.0
var split_remaining := 0.0
var debrief := ""
var slowest_gate := -1
var comparison: Dictionary = {}
var supply_gravel := false
var jolting := false
var service_loaded := false
var pace_hits := 0
var pace_feedback := ""
var pace_feedback_time := 0.0
var lap_times: Array[float] = []
var _lap_start_score := 0.0
var _lap_splits: Array[float] = []
var _last_lap_splits: Array[float] = []
var _circuit_line: Node3D
var _service_reverse_m := 0.0
var _recording: Replay
var _stunt_started := false
var _settle := 0.0

var _route_grace := 0.0
var _impact_cooldown := 0.0
var _posts: Node3D
var _bays: Dictionary = {}
var _sample_bays: Dictionary = {}
var _supply_courses: Array[Dictionary] = []
var _service_pickup: Node3D
var _label: Label3D
var _blue: StandardMaterial3D
var _chime: AudioStreamPlayer
var _checkpoint_sound: AudioStreamWAV
var _finish_sound: AudioStreamWAV

func setup(world: Node3D, coast_spawn: Vector3, testing: bool) -> void:
	if testing:
		record_path = ""
	else:
		records.load(record_path)
	var entrance_x: float = world.Layout.road_point(asin(-140.0/555.0)).x
	var entrance := Vector3(entrance_x, 0, -140)
	var delivery_route := _coast_section(world.curve, coast_spawn, entrance)
	var delivery_gates := _gates(delivery_route, 30.0, 13.0)
	var city_route := PackedVector3Array([
		delivery_route[-1], Vector3(entrance_x-15.0, 0, -140),
		Vector3(380, 0, -140), Vector3(374, 0, -141), Vector3(DELIVERY_BAY.x, 0, DELIVERY_BAY.y),
	])
	for index: int in range(city_route.size()):
		var point := city_route[index]
		point.y = world.height_at(point.x, point.z)
		city_route[index] = point
	delivery_gates.append(_gate(city_route[1], Vector3.LEFT, 4.4))
	delivery_route.append_array(city_route.slice(1))
	courses.append({"points": delivery_route, "gates": delivery_gates, "bay_size": BAY_SIZE})

	var start := Vector3(-360, 0, -320)
	var finish := Vector3(-360, 0, 320)
	var coast_route := _coast_section(world.curve, start, finish)
	var dirt: PackedVector3Array = world.routes[world.trail_index].points
	var trail_route := _coast_section(world.curve, start, dirt[0])
	trail_route.append_array(dirt)
	trail_route.append_array(_coast_section(world.curve, dirt[-1], finish))
	for points: PackedVector3Array in [coast_route, trail_route]:
		var gates := _gates(points, 30.0, 12.0, 4.4 if courses.size() == 1 else 3.6)
		gates.append(_gate(points[-1], points[-1]-points[-3], 4.4))
		courses.append({"points": points, "gates": gates})

	_blue = StandardMaterial3D.new()
	_blue.albedo_color = Color("#55d6ff")
	_blue.emission_enabled = true
	_blue.emission = Color("#2fb8f1")
	_blue.emission_energy_multiplier = 0.6
	Stunts.build_pad(world)
	for x: float in [246.0, 271.0]:
		var mark := Vector3(x, world.height_at(x, -56.0), -56.0)
		courses.append({"points": PackedVector3Array([mark]), "gates": []})
	for gravel: bool in [false, true]:
		var points: PackedVector3Array = world.mainland.supply_route(gravel)
		var gates := _gates(points, 54.0, 24.0, 4.1)
		var access: PackedVector3Array = world.mainland.supply_access
		gates.append(_gate(access[0], access[1]-access[0], 4.1))
		var length := 0.0
		for index: int in range(1, points.size()):
			length += points[index-1].distance_to(points[index])
		_supply_courses.append({"points": points, "gates": gates, "bay_size": SUPPLY_BAY_SIZE, "length": length})
	courses.append(_supply_courses[0])
	courses.append({"points":PackedVector3Array([coast_spawn]),"gates":[]})
	var rim: PackedVector3Array = world.mainland.inland.roads[Inland.QUARRY].points
	var quarry_course := rim.slice(4,rim.size()-4)
	for index: int in range(quarry_course.size()):
		var point := quarry_course[index]
		point.y = world.height_at(point.x,point.z)
		quarry_course[index] = point
	var quarry_gates := _gates(quarry_course,39.0,16.0,3.65)
	quarry_gates.append(_gate(quarry_course[-1],quarry_course[-1]-quarry_course[-3],3.65))
	courses.append({"points":quarry_course,"gates":quarry_gates})
	var north: North = world.mainland.north
	var service_course := north.service_path.duplicate()
	for index: int in range(service_course.size()):
		var at := service_course[index]
		service_course[index].y = world.height_at(at.x, at.z)
	var service_gates := _gates(service_course, 38.0, 28.0, 3.3)
	var entrance_mark := north.service_apron[1]
	entrance_mark.y = world.height_at(entrance_mark.x, entrance_mark.z)
	service_gates.append(_gate(entrance_mark, entrance_mark-north.service_apron[0], 3.55))
	courses.append({"points":service_course, "gates":service_gates})
	_add_east_courses(world)
	_posts = Node3D.new()
	add_child(_posts)
	for side: float in [-1.0, 1.0]:
		var post := _box(_posts, Vector3(.18, 1.8, .18), Vector3(side, .9, 0), _blue)
		post.name = "Left" if side < 0.0 else "Right"
	_label = Label3D.new()
	_label.font = SystemFont.new()
	_label.font.font_names = PackedStringArray(["Microsoft YaHei UI", "Microsoft YaHei"])
	_label.font_size = 42
	_label.pixel_size = .012
	_label.outline_size = 8
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	add_child(_label)
	var apron_material: StandardMaterial3D = world.mats.asphalt.duplicate()
	_bays[0] = _make_bay(world, Transform3D(Basis.IDENTITY, city_route[-1]+Vector3.UP*.055),
		BAY_SIZE, apron_material)
	var access: PackedVector3Array = world.mainland.supply_access
	var point := access[-1]
	point.y = world.height_at(point.x,point.z)
	var facing := (point-access[-2]).slide(Vector3.UP).normalized()
	_bays[SUPPLY] = _make_bay(world, Transform3D(Basis.looking_at(facing),point), SUPPLY_BAY_SIZE)
	var pickup := North.SERVICE_PICKUP
	pickup.y = world.height_at(pickup.x, pickup.z)
	_service_pickup = _make_bay(world, Transform3D(Basis.looking_at(Vector3.RIGHT), pickup), SERVICE_PICKUP_SIZE)
	var berth := North.SERVICE_BERTH
	berth.y = world.height_at(berth.x, berth.z)
	_bays[NORTH_SERVICE] = _make_bay(world, Transform3D(Basis.looking_at(Vector3.BACK), berth), SERVICE_BAY_SIZE)
	_chime = AudioStreamPlayer.new()
	_chime.volume_db = -13.0
	add_child(_chime)
	_checkpoint_sound = _make_chime([660.0, 880.0])
	_finish_sound = _make_chime([660.0, 880.0, 1100.0])
	_update_marker()

func _add_east_courses(world: Node3D) -> void:
	for course: Dictionary in EastActivities.build(world):
		var index := courses.size()
		var points: PackedVector3Array = course.points
		var turns: Dictionary = course.get("turns", {})
		var gates := _gates(points,course.spacing,22.0,course.width,turns)
		if course.rule == "cargo":
			var facing := (points[-1]-points[-2]).slide(Vector3.UP).normalized()
			_bays[index] = _make_bay(world, Transform3D(Basis.looking_at(facing),points[-1]),course.bay_size)
		else:
			var finish_direction := points[1]-points[-2] if course.rule == "circuit" else points[-1]-points[-3]
			gates.append(_gate(points[-1],finish_direction,course.width))
			if course.rule == "circuit":
				_circuit_line = _make_circuit_line(world, gates[-1])
		if course.rule == "survey":
			var sample_locations := [gates.size()/3,gates.size()-1]
			if gates.size() > 8:
				sample_locations.insert(1,2*gates.size()/3)
			var bays := {}
			for gate_index: int in sample_locations:
				var gate := gates[gate_index]
				bays[gate_index] = _make_bay(world,
					Transform3D(Basis.looking_at(gate.forward),gate.position), SAMPLE_BAY_SIZE)
			_sample_bays[index] = bays
		course.gates = gates
		courses.append(course)

func _make_circuit_line(world: Node3D, gate: Dictionary) -> Node3D:
	var line := Node3D.new()
	line.name = "CircuitStartFinish"
	add_child(line)
	line.transform = Transform3D(Basis.looking_at(gate.forward), gate.position)
	# Drape each painted corner to keep the markings above the sloped asphalt.
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tile_width: float = gate.half_width*.25
	var depth := .85
	for row: int in range(2):
		for column: int in range(row,8,2):
			var x := (column-4.0)*tile_width
			var z := (row-1.0)*depth
			var corners := [
				Vector3(x,0,z),Vector3(x+tile_width,0,z),
				Vector3(x,0,z+depth),Vector3(x+tile_width,0,z+depth),
			]
			for corner: int in [0,1,2,1,3,2]:
				var at := line.to_global(corners[corner])
				at.y = world.height_at(at.x,at.z)+.155
				surface.add_vertex(line.to_local(at))
	surface.generate_normals()
	var paint := MeshInstance3D.new()
	paint.mesh = surface.commit()
	paint.material_override = world.mats.white
	paint.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	line.add_child(paint)
	return line

func _make_bay(world: Node3D, frame: Transform3D, size: Vector2, apron: Material = null) -> Node3D:
	var bay := Node3D.new()
	bay.transform = frame
	add_child(bay)
	if apron != null:
		_box(bay, Vector3(size.x+.5, .035, size.y+.35), Vector3(0, -.015, 0), apron)
	for side: float in [-1.0, 1.0]:
		if apron != null:
			_box(bay, Vector3(size.x, .025, .14), Vector3(0, 0, side*size.y*.5), _blue)
			_box(bay, Vector3(.14, .025, size.y), Vector3(side*size.x*.5, 0, 0), _blue)
			continue
		# Match the visible box to the grade of the delivery pullout.
		for axis: Vector2 in [Vector2.RIGHT,Vector2.DOWN]:
			var half_length := axis.dot(size)*.5
			var outward := axis.orthogonal()*axis.orthogonal().abs().dot(size)*side*.5
			for step: int in range(ceili(half_length*2.0)):
				var count := ceili(half_length*2.0)
				var middle := -half_length+(step+.5)*half_length*2.0/count
				var offset := axis*middle+outward
				var at: Vector3 = frame*Vector3(offset.x,0,offset.y)
				at.y = world.height_at(at.x,at.z)+.132
				var dimensions := axis*half_length*2.0/count+axis.orthogonal().abs()*.12
				_box(bay,Vector3(dimensions.x,.025,dimensions.y),bay.to_local(at),_blue)
	return bay

func cycle_supply_route() -> void:
	if selection != SUPPLY or active:
		return
	supply_gravel = not supply_gravel
	courses[SUPPLY] = _supply_courses[int(supply_gravel)]
	result = ""
	result_detail = ""

func supply_route_name() -> String:
	return "风电碎石线" if supply_gravel else "海岸铺装线"

func cycle(direction: int) -> void:
	if active or courses.is_empty():
		return
	selection = posmod(selection+direction, EVENT_IDS.size())
	result = ""
	result_detail = ""
	debrief = ""
	slowest_gate = -1

func launch(kind: String) -> Transform3D:
	if courses.is_empty():
		return Transform3D.IDENTITY
	comparison = {}
	var course := courses[selection]
	var points: PackedVector3Array = course.points
	var origin: Vector3 = course.get("spawn", points[0])
	var forward := Vector3.RIGHT if is_stunt() else (points[2]-origin).slide(Vector3.UP).normalized()
	var spawn := origin if is_stunt() else origin+forward.cross(Vector3.UP)*1.1
	bike_kind = kind
	active = true
	result = ""
	result_detail = ""
	moving = false
	elapsed = 0.0
	penalty = 0.0
	cargo = 100.0
	impact_count = 0
	gate_index = 0
	stop_hold = 0.0
	service_loaded = false
	pace_hits = 0
	pace_feedback = ""
	pace_feedback_time = 0.0
	lap_times.clear()
	_lap_start_score = 0.0
	_lap_splits.clear()
	_last_lap_splits.clear()
	_service_reverse_m = 0.0
	off_route = false
	jolting = false
	stunt_score = 0.0
	stunt_angle = 0.0
	_stunt_started = false
	_settle = 0.0
	_route_grace = 0.0
	_impact_cooldown = 0.0
	split_remaining = 0.0
	debrief = ""
	slowest_gate = -1
	_recording = Replay.new() if is_time_trial() else null
	reference = _load_replay(kind)
	_update_marker()
	return Transform3D(Basis.looking_at(forward), spawn+Vector3.UP*.13)

func cancel(text: String = "") -> void:
	comparison = {}
	active = false
	result = text
	result_detail = ""
	debrief = ""
	slowest_gate = -1
	split_remaining = 0.0
	_recording = null
	reference = null
	_update_marker()

func record_start(pose: Transform3D) -> void:
	if _recording != null:
		_recording.record(0.0, pose, 0.0, 0.0)

func advance(delta: float, previous: Vector3, current: Vector3, speed: float, impact: String,
		speed_before: float, floor_contact: bool, sound: bool,
		pose := Transform3D.IDENTITY, steering := 0.0, rough_surface := false, reversing := false) -> void:
	if not active or is_stunt():
		return
	var course := courses[selection]
	var circuit: bool = course.get("rule") == "circuit"
	if circuit and not moving:
		var crossing := _cross_fraction(course.gates[-1], previous, current)
		if crossing >= 0.0 and not reversing:
			moving = true
			elapsed = delta*(1.0-crossing)
			_play(_checkpoint_sound, sound)
			_update_marker()
		return
	moving = moving or speed > (.45 if is_north_service() else 2.0)
	if not moving:
		return
	elapsed += delta
	split_remaining = maxf(0.0, split_remaining-delta)
	pace_feedback_time = maxf(0.0,pace_feedback_time-delta)
	_impact_cooldown = maxf(0.0, _impact_cooldown-delta)
	if not impact.is_empty() and _impact_cooldown <= 0.0:
		if speed_before >= 10.0:
			if impact.begins_with("撞倒轻型"):
				_register_impact(8.0)
			elif impact.begins_with("护栏擦碰"):
				_register_impact(10.0)
			elif speed_before-speed >= 4.0:
				_register_impact(22.0)
		elif is_north_service() and service_loaded and parking() and speed_before-speed > 1.0:
			_register_impact(5.0)

	off_route = _path_distance(Vector2(current.x, current.z), course.points) > 7.0
	if off_route:
		_route_grace += delta
		if _route_grace > .65:
			penalty += delta*4.0
	else:
		_route_grace = 0.0
	var carries_supply: bool = selection == SUPPLY or (is_north_service() and service_loaded) or course.get("rule") == "cargo"
	var cargo_limit: float = course.get("cargo_speed", GRAVEL_CARGO_SPEED)
	jolting = carries_supply and rough_surface and floor_contact and speed > cargo_limit
	if jolting:
		var damage := delta*4.5*smoothstep(cargo_limit,cargo_limit+22.0,speed)
		cargo = maxf(0.0,cargo-damage)
		penalty += damage*.6

	if is_north_service() and parking():
		_service_stop(delta, previous, current, speed, floor_contact, pose, reversing, sound)
		return
	if sampling():
		if _hold_in_bay(current,speed,floor_contact,SAMPLE_BAY_SIZE):
			stop_hold += delta
			if stop_hold >= SAMPLE_SECONDS:
				stop_hold = 0.0
				_complete_gate(sound)
		else:
			stop_hold = 0.0
		return
	if gate_index < course.gates.size():
		var crossing := _cross_fraction(course.gates[gate_index], previous, current)
		var crossed := crossing >= 0.0 and not (circuit and reversing)
		if _recording != null:
			_recording.record(elapsed, pose, steering, speed, crossed)
		if crossed:
			if is_pace():
				_score_pace(speed)
			_complete_gate(sound, delta*(1.0-crossing) if circuit else 0.0)
		return
	if _hold_in_bay(current,speed,floor_contact,course.bay_size):
		stop_hold += delta
		if stop_hold >= parking_seconds():
			_finish(sound)
	else:
		stop_hold = 0.0

func _hold_in_bay(at: Vector3, speed: float, grounded: bool, size: Vector2) -> bool:
	if speed >= 2.0 or not grounded:
		return false
	var offset := _parking_bay().to_local(at)
	return absf(offset.x) <= size.x*.5 and absf(offset.z) <= size.y*.5 and absf(offset.y) < 1.8

func _complete_gate(sound: bool, frame_left: float = 0.0) -> void:
	gate_index += 1
	if is_circuit():
		_score_circuit_gate(sound, frame_left)
		return
	if _recording != null:
		_recording.checkpoints.append(elapsed+penalty)
		if reference != null:
			split_delta = elapsed+penalty-reference.checkpoints[gate_index-1]
			split_remaining = 3.5
		var splits: PackedFloat32Array = comparison.get("splits", PackedFloat32Array())
		if gate_index <= splits.size():
			split_delta = elapsed + penalty - splits[gate_index-1]
			split_remaining = 3.5
	if gate_index == gate_count() and not is_delivery():
		_finish(sound)
	else:
		_play(_checkpoint_sound, sound)
		_update_marker()

func _score_circuit_gate(sound: bool, frame_left: float) -> void:
	var score := elapsed+penalty-frame_left
	var split := score-_lap_start_score
	_lap_splits.append(split)
	if not _last_lap_splits.is_empty():
		split_delta = split-_last_lap_splits[gate_index-1]
		split_remaining = 4.0
	if gate_index == gate_count():
		lap_times.append(split)
		if lap_times.size() == CIRCUIT_LAPS:
			elapsed -= frame_left
			_finish(sound)
			return
		_last_lap_splits.assign(_lap_splits)
		_lap_splits.clear()
		_lap_start_score = score
		gate_index = 0
	_play(_checkpoint_sound, sound)
	_update_marker()

func current_lap_time() -> float:
	return elapsed+penalty-_lap_start_score

func _score_pace(speed: float) -> void:
	var band := speed_band()
	if speed >= band.x and speed <= band.y:
		pace_hits += 1
		pace_feedback = "达标 · %d km/h" % roundi(speed)
	else:
		var difference := maxf(band.x-speed,speed-band.y)
		var extra := 3.0+minf(5.0,difference*.16)
		penalty += extra
		pace_feedback = "%s · %d km/h  +%.1f 秒" % [
			"过快" if speed > band.y else "过慢",roundi(speed),extra]
	pace_feedback_time = 2.5

func _service_stop(delta: float, previous: Vector3, current: Vector3, speed: float,
		grounded: bool, pose: Transform3D, reversing: bool, sound: bool) -> void:
	var bay := _parking_bay()
	var local := bay.to_local(current)
	var size := SERVICE_BAY_SIZE if service_loaded else SERVICE_PICKUP_SIZE
	var inside := absf(local.x) <= size.x*.5 and absf(local.z) <= size.y*.5 and absf(local.y) < 1.5
	var ready := inside and grounded and speed < .45
	if service_loaded:
		var facing := (-pose.basis.z).slide(Vector3.UP).normalized()
		var outward := -bay.basis.z
		var aligned := facing.dot(outward) >= SERVICE_ALIGNMENT
		# Measure real backward travel inside the box, including the case where the
		# rider releases reverse before the final parking hold is complete.
		if not inside or not aligned:
			_service_reverse_m = 0.0
		elif grounded and reversing:
			_service_reverse_m += maxf(0.0, (previous-current).dot(outward))
		var angle_x := absf(facing.dot(bay.basis.x))
		var angle_z := absf(facing.dot(outward))
		var half_width := .275*angle_z + .875*angle_x
		var half_length := .875*angle_z + .275*angle_x
		ready = ready and aligned and _service_reverse_m >= SERVICE_REVERSE_DISTANCE \
			and absf(local.x)+half_width <= size.x*.5 and absf(local.z)+half_length <= size.y*.5
	stop_hold = stop_hold+delta if ready else 0.0
	if stop_hold < SERVICE_STOP_SECONDS:
		return
	if service_loaded:
		_finish(sound)
	else:
		service_loaded = true
		stop_hold = 0.0
		_play(_checkpoint_sound, sound)
		_update_marker()

func _parking_bay() -> Node3D:
	if sampling():
		return _sample_bays[selection][gate_index]
	return _service_pickup if is_north_service() and not service_loaded else _bays[selection]

func berth_pose() -> Transform3D:
	return _bays[NORTH_SERVICE].global_transform

func parking_seconds() -> float:
	if sampling():
		return SAMPLE_SECONDS
	return SERVICE_STOP_SECONDS if is_north_service() else .8

func target() -> Vector3:
	if courses.is_empty():
		return Vector3.ZERO
	var course: Dictionary = courses[selection]
	if is_circuit() and not moving:
		return course.gates[-1].position
	if parking():
		return _parking_bay().position
	if course.gates.is_empty():
		return course.points[0]
	if gate_index < course.gates.size():
		return course.gates[gate_index].position
	return course.gates[-1].position

func gate_count() -> int:
	return 0 if courses.is_empty() else courses[selection].gates.size()

func objective() -> String:
	if is_circuit():
		if not moving:
			return "穿过方格线开始计时"
		if gate_index == gate_count()-1:
			return "冲线完赛" if lap_times.size()+1 == CIRCUIT_LAPS else "第一圈冲线"
		var gate: Dictionary = courses[selection].gates[gate_index]
		return gate.get("turn", "蓝门 %d / %d" % [gate_index+1, gate_count()])
	if sampling():
		return "停稳记录 · %.1f / %.1f 秒" % [stop_hold,SAMPLE_SECONDS] if stop_hold > 0.0 else "在蓝框内停车记录"
	if is_pace():
		return "速度门 %d / %d" % [gate_index+1,gate_count()]
	if is_north_service():
		if not service_loaded:
			return "码头装货 · 在蓝框停稳"
		if parking():
			return "在蓝框倒车入位" if stop_hold <= 0.0 else "保持停车 · 正在卸货"
		if gate_index == gate_count()-1:
			return "驶入引航站泊车场"
	if parking():
		return "在蓝框内停稳签收"
	if gate_index == gate_count()-1:
		if selection == SUPPLY:
			return "转入鱼市收货区"
		return "左转进城" if selection == 0 else "终点"
	return "检查点 %d / %d" % [gate_index+1, gate_count()]

func best_for(kind: String) -> float:
	return float(records.get_value(_best_section(), kind, 0.0))

func recommend_trial(at: Vector3, previous_bike: String) -> Dictionary:
	var chosen := {}
	var best_rank := INF
	for index in courses.size():
		if index not in [1, 2, QUARRY_TRIAL] and courses[index].get("rule") != "trial":
			continue
		var section: String = EVENT_IDS[index]
		var reference_bike := previous_bike
		var best := float(records.get_value(section, reference_bike, 0.0))
		if best <= 0 and records.has_section(section):
			for key in records.get_section_keys(section):
				var seconds := float(records.get_value(section, key))
				if seconds > 0 and (best <= 0 or seconds < best):
					best = seconds
					reference_bike = key
		var distance := at.distance_to(courses[index].points[0])
		var rank := distance if best > 0.0 else distance + 1000000.0
		if rank < best_rank:
			best_rank = rank
			chosen = {"index":index,"best":best,"bike":reference_bike,"title":EVENT_NAMES[index]}
	return chosen

func best_lap_for(kind: String) -> float:
	return float(records.get_value(_best_section()+"_lap", kind, 0.0))

func _best_section() -> String:
	return EVENT_IDS[selection]+"_gravel" if selection == SUPPLY and supply_gravel else EVENT_IDS[selection]

func is_delivery() -> bool:
	return not courses.is_empty() and (selection == 0 or selection == SUPPLY or is_north_service() or courses[selection].get("rule") == "cargo")

func parking() -> bool:
	if sampling():
		return true
	if is_north_service() and not service_loaded:
		return true
	return is_delivery() and gate_index == gate_count()

func is_north_service() -> bool:
	return selection == NORTH_SERVICE

func sampling() -> bool:
	return _sample_bays.has(selection) and _sample_bays[selection].has(gate_index)

func is_pace() -> bool:
	return not courses.is_empty() and courses[selection].get("rule") == "pace"

func is_circuit() -> bool:
	return not courses.is_empty() and courses[selection].get("rule") == "circuit"

func speed_band() -> Vector2i:
	return Vector2i.ZERO if courses.is_empty() else courses[selection].get("band",Vector2i.ZERO)

func is_time_trial() -> bool:
	return not courses.is_empty() and (selection == 1 or selection == 2 or selection == QUARRY_TRIAL or courses[selection].get("rule") == "trial")

func _replay_section() -> String:
	return "replay_"+EVENT_IDS[selection]

func _load_replay(kind: String) -> Replay:
	if not is_time_trial():
		return null
	var data = records.get_value(_replay_section(), kind, {})
	var replay := Replay.new()
	return replay if data is Dictionary and not data.is_empty() and replay.decode(data, gate_count()) else null

func is_stunt() -> bool:
	return selection == WHEELIE or selection == DRIFT

func is_tour() -> bool:
	return selection == TOUR

func advance_stunt(delta: float, current: Vector3, speed: float, distance: float, grounded: bool, impact: String, stunt, sound: bool) -> void:
	if not active or not is_stunt():
		return
	if not impact.is_empty() or not Stunts.contains(current):
		cancel("发生碰撞 · 本次无成绩" if not impact.is_empty() else "驶出白线 · 本次无成绩")
		return
	moving = moving or speed > 2.0
	if moving:
		elapsed += delta
	var wheelie := selection == WHEELIE
	stunt_angle = rad_to_deg(stunt.pitch if wheelie else absf(stunt.slip))
	var in_action: bool = stunt.lifting if wheelie else stunt.sliding
	if grounded and in_action and stunt_angle >= (8.0 if wheelie else 10.0):
		_stunt_started = true
		stunt_score += distance if wheelie else distance * stunt_angle * .8
	if _stunt_started and grounded and not in_action and stunt_angle < 4.0:
		_settle += delta
	else:
		_settle = 0.0
	if _settle >= .18:
		var best := best_for(bike_kind)
		var new_record := stunt_score > best
		if new_record:
			_save_best(stunt_score)
		result = "稳稳落地" if wheelie else "漂移完成"
		result += "  %s" % format_stunt(stunt_score)
		result_detail = "本车型新纪录" if new_record else "本车型最佳  "+format_stunt(best)
		active = false
		_play(_finish_sound, sound)
		_update_marker()
	elif elapsed >= Stunts.RUN_SECONDS:
		cancel("时间到 · 按 A 可以重试")

func format_stunt(score: float) -> String:
	return "%.1f 米" % score if selection == WHEELIE else "%d 分" % roundi(score)

func stunt_instruction() -> String:
	if _stunt_started:
		if selection == WHEELIE:
			return "稳住油门 · 轻点后刹可压回前轮" if stunt_angle >= 8.0 else "平稳落地后结算"
		return "轻打反方向接住车尾 · 收油回正"
	if selection == WHEELIE:
		return "1–2 挡 · 按住 R3 / G 加油"
	return "约 30 km/h · 左杆斜下 + RT"

func _register_impact(damage: float) -> void:
	impact_count += 1
	if is_delivery() and (not is_north_service() or service_loaded):
		cargo = maxf(0.0, cargo-damage)
	penalty += damage*.5
	_impact_cooldown = .8

func _finish(sound: bool) -> void:
	var score := elapsed+penalty
	var best := best_for(bike_kind)
	var new_record := best == 0.0 or score < best
	var saved_ghost := false
	if _recording != null:
		_update_debrief()
		# A legacy best time can be faster than the first run with a recording.
		if elapsed <= Replay.MAX_SECONDS and (reference == null or score < reference.score):
			_recording.score = score
			records.set_value(_replay_section(), bike_kind, _recording.encode())
			saved_ghost = true
		if reference == null and saved_ghost:
			debrief = "已录下影子 · 下次起步一起跑"
	var new_lap_record := false
	if is_circuit():
		var fastest: float = lap_times.min()
		var best_lap := best_lap_for(bike_kind)
		new_lap_record = best_lap == 0.0 or fastest < best_lap
		if new_lap_record:
			records.set_value(_best_section()+"_lap", bike_kind, fastest)
		result_detail = "第 1 圈 %s  ·  第 2 圈 %s" % [
			format_time(lap_times[0]),format_time(lap_times[1])]
		debrief = "最快圈 %s%s" % [format_time(fastest)," · 单圈新纪录" if new_lap_record else ""]
	if new_record:
		_save_best(score)
	elif saved_ghost or new_lap_record:
		save_records()
	var suffix := " · 新纪录" if new_record else " · 个人最佳 %s" % format_time(best)
	var completion := "勤务完成" if is_north_service() else ("已签收" if is_delivery() else "已完赛")
	result = "%s  %s%s" % [completion, format_time(score), suffix]
	var condition := "货况 %d%%" % roundi(cargo) if is_delivery() else "碰撞 %d 次" % impact_count
	if is_pace():
		condition = "达标 %d / %d 门" % [pace_hits,gate_count()]
	elif courses[selection].get("rule") == "survey":
		condition = "已记录 %d 处" % _sample_bays[selection].size()
	if not is_circuit():
		result_detail = "用时 %s  +%.1f 秒  ·  %s" % [format_time(elapsed), penalty, condition]
	if not comparison.is_empty():
		debrief = ("相对旧纪录 %+.2f 秒" % (score - float(comparison.best)) if comparison.best > 0 else "首次试跑 · 已建立用时基准")
		result_detail = str(comparison.change)
	active = false
	_recording = null
	reference = null
	_play(_finish_sound, sound)
	_update_marker()

func _update_debrief() -> void:
	if reference == null:
		return
	var previous_delta := 0.0
	var largest_loss := 0.05
	for index: int in range(gate_count()):
		var accumulated := _recording.checkpoints[index]-reference.checkpoints[index]
		var segment_loss := accumulated-previous_delta
		if segment_loss > largest_loss:
			largest_loss = segment_loss
			slowest_gate = index
		previous_delta = accumulated
	if slowest_gate >= 0:
		debrief = "第 %d 段丢时最多  +%.2f 秒" % [slowest_gate+1, largest_loss]
	elif previous_delta < -.05:
		debrief = "全程比影子快 %.2f 秒" % -previous_delta

func _save_best(score: float) -> void:
	records.set_value(_best_section(), bike_kind, score)
	save_records()

func save_records() -> void:
	if not record_path.is_empty():
		var temporary := record_path+".%d.tmp" % OS.get_process_id()
		var error := records.save(temporary)
		if error == OK:
			error = DirAccess.rename_absolute(temporary, record_path)
		if error != OK:
			push_warning("Could not save ride records: %s" % error_string(error))

func _update_marker() -> void:
	if _posts == null:
		return
	var at_bay := active and parking()
	if _circuit_line != null:
		_circuit_line.visible = active and is_circuit()
	_posts.visible = active and not at_bay and not is_stunt()
	_service_pickup.visible = at_bay and is_north_service() and not service_loaded
	for event: int in _bays:
		_bays[event].visible = at_bay and event == selection and not _service_pickup.visible and not sampling()
	for event: int in _sample_bays:
		for point_index: int in _sample_bays[event]:
			_sample_bays[event][point_index].visible = active and event == selection and point_index == gate_index
	_label.visible = active and not is_stunt()
	if not _label.visible:
		return
	var point := target()
	_label.position = point+Vector3.UP*2.4
	if at_bay:
		if sampling():
			_label.text = "巡检点 · 停稳记录"
		elif is_north_service():
			_label.text = "车头朝出口 · 倒车入位" if service_loaded else "取件区 · 停稳装货"
		else:
			_label.text = "装卸区 · 停稳签收"
		return
	var gates: Array = courses[selection].gates
	var gate: Dictionary = gates[-1] if is_circuit() and not moving else gates[gate_index]
	_posts.position = point
	_posts.basis = Basis.looking_at(gate.forward)
	_posts.get_node("Left").position.x = -gate.half_width
	_posts.get_node("Right").position.x = gate.half_width
	_label.text = "%d–%d km/h" % [speed_band().x,speed_band().y] if is_pace() else objective()

func _play(stream: AudioStreamWAV, sound: bool) -> void:
	if sound:
		_chime.stream = stream
		_chime.play()

func stop_audio() -> void:
	if _chime != null:
		_chime.stop()

static func format_time(seconds: float) -> String:
	var tenths := roundi(seconds*10.0)
	return "%02d:%04.1f" % [floori(tenths/600.0), float(tenths%600)/10.0]

static func _coast_section(curve: Curve3D, from: Vector3, to: Vector3) -> PackedVector3Array:
	from.y = curve.get_closest_point(from).y
	to.y = curve.get_closest_point(to).y
	var start := curve.get_closest_offset(from)
	var length := curve.get_baked_length()
	var span := wrapf(curve.get_closest_offset(to)-start, -length*.5, length*.5)
	var steps := maxi(2, ceili(absf(span)/2.0))
	var points := PackedVector3Array()
	for index: int in range(steps+1):
		points.append(curve.sample_baked(fposmod(start+span*float(index)/steps, length)))
	return points

static func _gates(points: PackedVector3Array, spacing: float, end_margin: float, half_width: float = 4.4,
		turns: Dictionary = {}) -> Array[Dictionary]:
	var gates: Array[Dictionary] = []
	var distance := 0.0
	for index: int in range(1, points.size()-1):
		distance += points[index].distance_to(points[index-1])
		if turns.has(index) or (distance >= spacing and points[index].distance_to(points[-1]) >= end_margin):
			var gate := _gate(points[index], points[index+1]-points[index-1], half_width)
			if turns.has(index):
				gate.turn = turns[index]
			gates.append(gate)
			distance = 0.0
	return gates

static func _gate(point: Vector3, direction: Vector3, half_width: float) -> Dictionary:
	return {"position": point, "forward": direction.slide(Vector3.UP).normalized(), "half_width": half_width}

static func _cross_fraction(gate: Dictionary, previous: Vector3, current: Vector3) -> float:
	var start: Vector3 = previous-gate.position
	var end: Vector3 = current-gate.position
	var before: float = start.dot(gate.forward)
	var after: float = end.dot(gate.forward)
	if before >= 0.0 or after < 0.0:
		return -1.0
	var fraction := -before/(after-before)
	var crossing := start.lerp(end, fraction)
	var right: Vector3 = gate.forward.cross(Vector3.UP)
	return fraction if absf(crossing.dot(right)) <= gate.half_width and absf(crossing.y) < 2.5 else -1.0

static func _path_distance(point: Vector2, path: PackedVector3Array) -> float:
	var nearest := INF
	for index: int in range(1, path.size()):
		var start := Vector2(path[index-1].x, path[index-1].z)
		var end := Vector2(path[index].x, path[index].z)
		var closest := Geometry2D.get_closest_point_to_segment(point, start, end)
		nearest = minf(nearest, point.distance_squared_to(closest))
		if nearest <= 16.0:
			break
	return sqrt(nearest)

static func _box(parent: Node3D, size: Vector3, at: Vector3, material: Material) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	node.mesh = mesh
	node.position = at
	node.material_override = material
	parent.add_child(node)
	return node

static func _make_chime(notes: Array[float]) -> AudioStreamWAV:
	var data := PackedByteArray()
	var rate := 22050
	var note_samples := 1650
	data.resize(notes.size()*note_samples*2)
	for note: int in range(notes.size()):
		for sample: int in range(note_samples):
			var fade := minf(float(sample)/90.0, 1.0)*pow(1.0-float(sample)/note_samples, 1.3)
			var amplitude := sin(TAU*notes[note]*sample/rate)*fade
			data.encode_s16(2*(note*note_samples+sample), roundi(amplitude*16000))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = rate
	stream.data = data
	return stream
