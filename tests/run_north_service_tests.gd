extends SceneTree

const Events = preload("res://scripts/ride_events.gd")
const Motion = preload("res://scripts/ride_motion.gd")
const Response = preload("res://scripts/coast_collision.gd")

var _demo: Node3D
var _bike: CharacterBody3D
var _event: Events
var _response := Response.new()
var _failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	_demo = load("res://ride_demo.tscn").instantiate()
	root.add_child(_demo)
	_demo.set_physics_process(false)
	_bike = _demo.bike
	_event = _demo.ride_event
	_event.record_path = "res://.runtime/tmp/pilot-service-test-%d.cfg" % OS.get_process_id()
	_event.selection = Events.TOUR
	_demo.cycle_event(1)
	_demo.cycle_event(1)
	_check(_event.is_north_service(), "The new job follows the quarry trial in the event selector")
	_demo.activate_event()
	var points: PackedVector3Array = _event.courses[Events.NORTH_SERVICE].points
	var pickup := _event.target()
	_check(_event.active and _event.parking() and not _event.service_loaded,
		"Launching points to the loading bay before showing gates")
	for frame: int in range(5):
		await physics_frame
	await _follow(PackedVector3Array([pickup]), 11.0)
	_check(not _event.service_loaded, "Riding into the loading bay does not skip the stop")
	for frame: int in range(66):
		await _drive(Vector3.ZERO, 0.0)
	_check(_event.service_loaded and not _event.parking() and _event.gate_index == 0,
		"Stopping on the real quay loads the cargo and opens the first gate")

	var start: int = _demo.world.mainland.nearest_index(points, Vector2(pickup.x, pickup.z))
	await _follow(points.slice(start+1), 22.0)
	_check(_event.parking() and _event.gate_index == _event.gate_count(),
		"Riding the actual paved and gravel route reaches all %d gates, got %d at %s" %
		[_event.gate_count(), _event.gate_index, _bike.position])
	for frame: int in range(72):
		await _drive(Vector3.ZERO, 0.0)
	_check(_event.active and _event.stop_hold == 0.0, "Parking nose-in does not unload")

	var berth := _event.berth_pose()
	var outward := -berth.basis.z
	await _turn_on_apron(berth)
	_demo.test_controls = {"throttle":0.0, "front":0.0, "rear":0.0, "clutch":0.0, "steer":0.0, "reverse":false}
	_demo.set_physics_process(true)
	for frame: int in range(24):
		await physics_frame
	_demo.test_controls.reverse = true
	for frame: int in range(270):
		await physics_frame
		if (_bike.position-berth.origin).dot(outward) < .45:
			break
	_demo.test_controls.reverse = false
	for frame: int in range(102):
		await physics_frame
	var stored := ConfigFile.new()
	_check(not _event.active and _event.result.begins_with("勤务完成") and _event.impact_count == 0,
		"Actual reverse can park and unload without hitting the fender (position %s, result %s)" %
		[_bike.position, _event.result])
	_check(stored.load(_event.record_path) == OK and stored.get_value("pilot_supply", "street", 0.0) > 0.0
		and not stored.has_section_key("pilot_supply", "sport"), "The record persists for the selected bike")
	var distance := 0.0
	for index: int in range(1, points.size()):
		distance += points[index-1].distance_to(points[index])
	print("NORTH_SERVICE_CHECK ", JSON.stringify({
		"meters": roundi(distance), "gates":_event.gate_count(), "cargo":_event.cargo,
		"score":_event.result, "failures":_failures,
	}))
	if FileAccess.file_exists(_event.record_path):
		DirAccess.remove_absolute(_event.record_path)
	_demo.queue_free()
	await process_frame
	quit(0 if _failures.is_empty() else 1)

func _turn_on_apron(berth: Transform3D) -> void:
	var motion := Motion.new()
	motion.wheelbase = _demo.profile.wheelbase
	var speed := 5.0
	var delta := 1.0/60.0
	for frame: int in range(100):
		motion.step(delta, -1.0, speed)
	var diameter := 2.0*(speed/3.6)/motion.yaw_rate
	var staging := berth.origin+Vector3.BACK*5.2+Vector3.RIGHT*diameter
	staging.y = _demo.world.height_at(staging.x, staging.z)+.17
	_demo._place_bike(staging, 0.0)
	_response.reset()
	for frame: int in range(24):
		await _drive(Vector3.ZERO, 0.0)
	var yaw := 0.0
	while yaw < PI:
		yaw = minf(PI, yaw+motion.yaw_rate*delta)
		await _drive(Vector3(-sin(yaw),0.0,-cos(yaw)), speed)
		if not _response.last_impact.is_empty():
			_check(false, "Full-lock U-turn hits %s at %s" % [_response.last_impact,_bike.position])
			return
	_check(absf(_bike.position.x-berth.origin.x) < .35 and _bike.is_on_floor(),
		"The apron fits a grounded full-lock U-turn into the reverse approach (position %s)" % _bike.position)

func _follow(points: PackedVector3Array, speed: float) -> void:
	var target := 0
	for frame: int in range(3200):
		var gap := (points[target]-_bike.position).slide(Vector3.UP)
		if gap.length() < (1.3 if target < points.size()-1 else .65):
			if target == points.size()-1:
				return
			target += 1
			gap = (points[target]-_bike.position).slide(Vector3.UP)
		await _drive(gap, speed)
		if not _response.last_impact.is_empty():
			_check(false, "The job route hits an obstacle at %s: %s" % [_bike.position,_response.last_impact])
			return
	_check(false, "The route stalls at %s, aiming for %s" % [_bike.position, points[target]])

func _drive(heading: Vector3, speed: float) -> void:
	await physics_frame
	if not heading.is_zero_approx():
		_bike.rotation.y = atan2(-heading.x, -heading.z)
	var from := _bike.position
	var actual := _response.move(_bike, speed, 0.0, 1.0/60.0)
	_event.advance(1.0/60.0, from, _bike.position, actual, _response.last_impact,
		speed, _bike.is_on_floor(), false, _bike.global_transform)

func _check(valid: bool, message: String) -> void:
	if not valid:
		_failures.append(message)
		push_error(message)
