extends SceneTree

const Events = preload("res://scripts/ride_events.gd")
const SpeedTraps = preload("res://scripts/ride_speed_traps.gd")
const Response = preload("res://scripts/coast_collision.gd")
const DELTA := 1.0/60.0
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var demo = load("res://ride_demo.tscn").instantiate()
	root.add_child(demo)
	var events: Events = demo.ride_event
	events.record_path = "res://.runtime/tmp/free-ride-challenges-%d.cfg" % OS.get_process_id()
	var speeds := await _check_speed_traps(demo,events)
	demo.set_physics_process(false)
	await _ride_circuit(demo,events)
	var saved := ConfigFile.new()
	check(saved.load(events.record_path) == OK, "Free ride and circuit results share the same readable save")
	events.records = saved
	for marker: Dictionary in demo.speed_traps.locations:
		check(demo.speed_traps.best_for(marker,"street") == speeds.get(marker.id,0),
			"Speed for %s survives loading from disk" % marker.title)
	var total := events.best_for("street")
	var fastest := events.best_lap_for("street")
	if events.lap_times.size() == 2:
		check(is_equal_approx(total, events.lap_times[0]+events.lap_times[1])
			and is_equal_approx(fastest,events.lap_times[1]), "Best total and best lap reload independently")
		check(events.best_for("sport") == 0.0 and events.best_lap_for("sport") == 0.0,
			"Circuit records are separated by bike")
	demo.retry_trial()
	check(events.active and not events.moving and events.elapsed == 0.0
		and events.gate_index == 0 and events.lap_times.is_empty() and events.split_remaining == 0.0,
		"One key resets the circuit and clears the previous-lap comparison")
	demo.activate_event()
	check(not events.active and events.best_for("street") == total, "Aborted run keeps the saved record")
	DirAccess.remove_absolute(events.record_path)
	print("RIDE_CHALLENGES_CHECK ",JSON.stringify({"speeds":speeds,"best_lap":fastest,"two_laps":total,"failures":failures}))
	demo.queue_free()
	await process_frame
	quit(0 if failures.is_empty() else 1)

func _check_speed_traps(demo, events: Events) -> Dictionary:
	var traps: SpeedTraps = demo.speed_traps
	var speeds := {}
	events.selection = Events.TOUR
	check(traps.locations.size() == 4, "Four speed traps are set up")
	for marker: Dictionary in traps.locations:
		var gate: Dictionary = marker.gate
		check(await _pass_speed_trap(demo,gate,1,64.0), "Physical motorcycle crosses "+marker.title)
		var result := traps.best_for(marker,"street")
		check(result > 52 and result < 74 and demo.notice_text.begins_with(marker.title),
			"Free riding measures speed and shows the result at "+marker.title)
		speeds[marker.id] = result
		check(traps.best_for(marker,"sport") == 0, "Speed records are per bike")

	var marker: Dictionary = traps.locations[1]
	var gate: Dictionary = marker.gate
	var center: Vector3 = gate.position
	var forward: Vector3 = gate.forward
	var right := forward.cross(Vector3.UP)
	var best := traps.best_for(marker,"street")
	check(await _pass_speed_trap(demo,gate,-1,88.0), "Opposite direction crosses the same physical line")
	check(traps.best_for(marker,"street") == best, "Reverse direction does not score")
	check(traps.cross_line(center+right*7-forward,center+right*7+forward,100,100,forward,"sport").is_empty(),
		"A pass beside the road does not score")
	check(traps.cross_line(center+Vector3.UP*4-forward,center+Vector3.UP*4+forward,100,100,forward,"sport").is_empty(),
		"Motion above the gate does not score")
	check(await _pass_speed_trap(demo,gate,1,36.0), "A slower pass still reports a speed")
	check(traps.best_for(marker,"street") == best and demo.notice_text.ends_with("最佳 %d" % best),
		"A slower result keeps the higher record")

	events.selection = 1
	demo.activate_event()
	check(await _pass_speed_trap(demo,gate,1,88.0), "A race bike can ride through a speed trap")
	check(traps.best_for(marker,"street") == best, "An active event suppresses free ride scoring")
	events.cancel()
	_place(demo,center-forward*3,forward)
	await physics_frame
	_place(demo,center+forward*3,forward)
	for frame: int in range(5):
		await physics_frame
	check(traps.best_for(marker,"street") == best, "A placement across the line cannot score")
	return speeds

func _pass_speed_trap(demo, gate: Dictionary, direction: int, speed: float) -> bool:
	var bike: CharacterBody3D = demo.bike
	var forward: Vector3 = gate.forward*direction
	var center: Vector3 = gate.position
	_place(demo,center-forward*11.0+forward.cross(Vector3.UP)*1.0,forward)
	demo.test_controls = {"throttle":.22,"front":0.0,"rear":0.0,"clutch":0.0,"steer":0.0}
	for frame: int in range(4):
		await physics_frame
	demo.model.gear = 3
	demo.model.speed_kph = speed
	demo.model.rpm = demo.model.linked_rpm(3)
	for frame: int in range(135):
		await physics_frame
		if (bike.position-center).dot(forward) >= 1.0:
			return true
	return false

func _ride_circuit(demo, events: Events) -> void:
	events.selection = Events.TOUR
	for step: int in range(7):
		demo.cycle_event(-1)
	check(events.is_circuit(), "Seven steps left from the roadbook select the circuit")
	demo.activate_event()
	var course := events.courses[events.selection]
	var finish: Dictionary = course.gates[-1]
	var line: Vector3 = finish.position
	var forward: Vector3 = finish.forward
	events.advance(.1,line+forward,line-forward,14.0,"",14.0,true,false)
	check(not events.moving and events.elapsed == 0.0, "Approaching the line backwards doesn't start the clock")
	events.advance(.1,line-forward,line+forward,14.0,"",14.0,true,false,Transform3D.IDENTITY,0.0,false,true)
	check(not events.moving, "Reversing across the line cannot start the race")
	events.advance(.1,line-forward,line+forward,14.0,"",14.0,true,false)
	events.advance(.1,line-forward,line+forward,14.0,"",14.0,true,false)
	check(events.moving and events.lap_times.is_empty() and events.gate_index == 0,
		"Crossing the line again without the gates does not count a lap")
	demo.retry_trial()
	await physics_frame
	var bike: CharacterBody3D = demo.bike
	var points: PackedVector3Array = course.points
	var response := Response.new()
	var waypoint := 0
	var laps := 0
	var compared := false
	var impact := ""
	for frame: int in range(25000):
		await physics_frame
		var previous := bike.position
		while waypoint < points.size()-1 and _flat_distance(previous,points[waypoint]) < 1.5:
			waypoint += 1
		var aim := points[waypoint]
		if waypoint == points.size()-1 and _flat_distance(previous,aim) < 2.0:
			aim += forward*6.0
		var direction := aim-previous
		bike.rotation.y = atan2(-direction.x,-direction.z)
		var requested := 36.0 if laps > 0 else 31.0
		for turn: int in course.turns:
			if previous.distance_squared_to(points[turn-5]) < 18.0*18.0:
				requested = 17.0
		var speed := response.move(bike, requested, 0.0, DELTA)
		events.advance(DELTA,previous,bike.position,speed,response.last_impact,requested,
			bike.is_on_floor(),false)
		if not response.last_impact.is_empty():
			impact = response.last_impact
			break
		if demo.world.outside_world(bike.position):
			break
		if not events.active:
			break
		if events.lap_times.size() > laps:
			laps = events.lap_times.size()
			waypoint = 1
			check(events.active and events.moving and events.gate_index == 0 and events.elapsed >= events.lap_times[0],
				"First finish rolls directly into the next lap")
		if laps == 1 and events.split_remaining > 0.0 and events.gate_index > 0 and events.split_delta < -.05:
			compared = true
	print("MIRROR_CIRCUIT ",JSON.stringify({"length_m":course.length,"gates":events.gate_count(),
		"gate_index":events.gate_index,"laps":events.lap_times,"position":str(bike.position),
		"target":str(events.target()),"waypoint":waypoint,"impact":impact,"penalty":events.penalty}))
	check(not events.active and events.lap_times.size() == 2 and compared
		and events.lap_times[1] < events.lap_times[0], "Both physical laps finish and the faster lap shows a time gain")
	check(impact.is_empty() and events.penalty == 0.0, "Both circuit junctions are rideable without collisions or penalties")

func _place(demo, at: Vector3, forward: Vector3) -> void:
	at.y = demo.world.height_at(at.x,at.z)+.17
	demo._place_bike(at,atan2(-forward.x,-forward.z))

func _flat_distance(a: Vector3,b: Vector3) -> float:
	return Vector2(a.x-b.x,a.z-b.z).length()

func check(ok: bool, message: String) -> void:
	if not ok:
		failures.append(message)
		push_error(message)
