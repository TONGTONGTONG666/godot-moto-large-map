extends SceneTree

const Events = preload("res://scripts/ride_events.gd")
const East = preload("res://scripts/east_routes.gd")
const Bikes = preload("res://scripts/bike_profiles.gd")
const Response = preload("res://scripts/coast_collision.gd")
const DELTA := 1.0/30.0
var failures: Array[String] = []

func _initialize() -> void:
	Engine.physics_ticks_per_second = 30
	call_deferred("run")

func run() -> void:
	var demo = load("res://ride_demo.tscn").instantiate()
	root.add_child(demo)
	demo.set_physics_process(false)
	await physics_frame
	var events: Events = demo.ride_event
	var east: East = demo.world.mainland.east
	events.record_path = "res://.runtime/tmp/east-expansion-%d.cfg" % OS.get_process_id()
	var length := 0.0
	for route: Dictionary in demo.world.routes:
		var points: PackedVector3Array = route.points
		for i: int in range(1,points.size()):
			length += points[i-1].distance_to(points[i])
	check(length >= 24933.0 and demo.coast_tour.stops.size() == 42, "Expansion doubles road length and roadbook")
	check(events.courses.size() == Events.EVENT_IDS.size() and Events.EVENT_NAMES.size() == Events.EVENT_IDS.size(),
		"Every activity has a selectable course")
	var samples := _ground_checks(demo,east)
	await _check_link(demo, east.roads[East.NORTH_LINK].points, demo.world.mainland.loop)
	await _check_link(demo, east.roads[East.SOUTH_LINK].points, demo.world.mainland.observatory_road)
	var rpm_by_bike := {}
	check(Bikes.ALL.size() >= 8,"Garage has at least eight bikes")
	for index: int in range(Bikes.ALL.size()):
		check(demo.select_bike(index),"Can switch to bike %d at a standstill" % index)
		check(is_instance_valid(demo.visual.front_wheel) and is_instance_valid(demo.visual.rear_wheel),
			"Bike %d loads both wheel pivots" % index)
		if index >= 4:
			var front_axle: Vector3 = demo.visual.to_local(demo.visual.hub_at_rest(true))
			check(front_axle.z < -.55 and demo.visual.rear_axle.z > .55,
				"Bike %d has front and rear axles in the riding orientation" % index)
		demo.model.speed_kph = 60.0
		var linked: float = demo.model.linked_rpm(3)
		rpm_by_bike[demo.profile.kind] = roundi(linked)
		demo.model.speed_kph = 0.0
	var new_gearing := {}
	for profile: Dictionary in Bikes.ALL.slice(4):
		new_gearing[rpm_by_bike[profile.kind]] = true
	check(new_gearing.size() >= 4,"Expanded fleet has distinct engine RPM at the same speed and gear")
	demo.select_bike(4)

	var results: Dictionary = {}
	for index: int in range(Events.EAST_FIRST,events.courses.size()):
		events.selection = index
		if events.is_circuit():
			continue # Multi-lap progression is exercised in run_free_ride_challenges_tests.gd.
		demo.activate_event()
		await physics_frame
		if events.is_pace():
			var gate: Dictionary = events.courses[index].gates[0]
			var fast := float(events.speed_band().y)+20.0
			events.advance(DELTA,gate.position-gate.forward,gate.position+gate.forward,fast,"",fast,true,false)
			check(events.pace_hits == 0 and events.penalty >= 3.0,"Overspeed at a pace gate is penalized")
			events.cancel()
			demo.activate_event()
			await physics_frame
		if events.courses[index].get("cargo_speed", 50.0) < 50.0:
			var at: Vector3 = demo.bike.position
			events.advance(1.0,at,at,60.0,"",60.0,true,false,Transform3D.IDENTITY,0.0,true)
			check(events.jolting and events.cargo < 100.0,"Rough-road overspeed damages the cold chain cargo")
			events.cancel()
			demo.activate_event()
			await physics_frame
		var result := await _ride_course(demo,events)
		results[Events.EVENT_IDS[index]] = result
		print("EAST_COURSE ",Events.EVENT_IDS[index]," ",JSON.stringify(result))
		check(not events.active and events.gate_index == events.gate_count() and events.best_for("city") > 0.0,
			"%s finishes on the actual terrain" % Events.EVENT_NAMES[index])
		check(events.impact_count == 0,"Course centerline stays clear of scenery")
		if events.is_pace():
			check(events.pace_hits == events.gate_count(),"A rider at target speed passes all speed gates")
		if events.is_delivery():
			check(is_equal_approx(events.cargo,100.0),"Gentle cargo run keeps the shipment intact")
		if events.is_time_trial():
			check(events._load_replay("city") != null,"Finished time trial records a rideable ghost")
		events.cancel()

	var records := ConfigFile.new()
	check(records.load(events.record_path) == OK,"Finish times can be loaded from disk")
	for id: String in results:
		check(records.has_section_key(id,"city") and not records.has_section_key(id,"sport"),
			"%s stores a separate record per bike" % id)
	print("EAST_EXPANSION_CHECK ", JSON.stringify({"road_m":length, "ground_samples":samples,
		"stops":demo.coast_tour.stops.size(), "events":results.size(), "rpm_in_3rd_at_60":rpm_by_bike,
		"failures":failures}))
	demo.queue_free()
	await process_frame
	quit(0 if failures.is_empty() else 1)

func _ground_checks(demo, east: East) -> int:
	var space: PhysicsDirectSpaceState3D = demo.bike.get_world_3d().direct_space_state
	var samples := 0
	for road: Dictionary in east.roads.values():
		var points: PackedVector3Array = road.points
		for i: int in range(2,points.size()-2,5):
			var side := (points[i+1]-points[i-1]).slide(Vector3.UP).normalized().cross(Vector3.UP)
			for width: float in [-road.width*.49,0.0,road.width*.49]:
				var point := points[i]+side*width
				point.y = demo.world.height_at(point.x,point.z)
				var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(point+Vector3.UP*1.5,
					point-Vector3.UP*1.5,1))
				check(not hit.is_empty() and hit.collider.is_in_group("mainland_ground")
					and not demo.world.outside_world(point) and hit.normal.y > .67,
					"%s has continuous rideable ground near %s: %s" % [road.id,point,hit])
				samples += 1
	var lake := Vector3(East.LAKE.x,East.LAKE_LEVEL-1.0,East.LAKE.y)
	check(demo.world.outside_world(lake),"Reservoir recovery recognizes a bike below the water")
	return samples

func _check_link(demo, link: PackedVector3Array, mainland: PackedVector3Array) -> void:
	var first := link[0]
	var junction: int = demo.world.mainland.nearest_index(mainland,Vector2(first.x,first.z))
	var outgoing := (link[3]-first).normalized()
	var previous := (first-mainland[junction-5]).normalized()
	var following := (first-mainland[junction+5]).normalized()
	var path: PackedVector3Array
	if previous.dot(outgoing) >= following.dot(outgoing):
		path = mainland.slice(junction-8,junction+1)
	else:
		path = mainland.slice(junction,junction+9)
		path.reverse()
	path.append_array(link.slice(1,19))
	for approach: int in [1,-1]:
		var forward := (path[1]-path[0]).slide(Vector3.UP)
		var spawn := path[0]
		spawn.y = demo.world.height_at(spawn.x,spawn.z)+.17
		demo._place_bike(spawn,atan2(-forward.x,-forward.z))
		await physics_frame
		var bike: CharacterBody3D = demo.bike
		var response := Response.new()
		var waypoint := 1
		var impact := ""
		for frame: int in range(680):
			await physics_frame
			if _flat_distance(bike.position,path[waypoint]) < 1.55:
				if waypoint == path.size()-1:
					break
				waypoint += 1
			var direction := path[waypoint]-bike.position
			bike.rotation.y = atan2(-direction.x,-direction.z)
			response.move(bike,22.0,0.0,DELTA)
			impact = response.last_impact
			if not impact.is_empty():
				break
		check(_flat_distance(bike.position,path[-1]) < 1.6 and bike.is_on_floor() and impact.is_empty(),
			"Link %s drives through its mainland junction in direction %d: %s" % [first,approach,impact])
		path.reverse()

func _ride_course(demo, events: Events) -> Dictionary:
	var course := events.courses[events.selection]
	var points: PackedVector3Array = course.points
	var bike: CharacterBody3D = demo.bike
	var response := Response.new()
	var waypoint := 1
	var last_impact := ""
	var sampled := 0
	var velocity := (events.speed_band().x+events.speed_band().y)*.5 if events.is_pace() else 29.0
	for frame: int in range(9600):
		await physics_frame
		var previous := bike.position
		while waypoint < points.size()-1 and _flat_distance(previous,points[waypoint]) < 2.0:
			waypoint += 1
		var target := events.target()
		var aim := points[waypoint]
		var parking := events.parking() and _flat_distance(previous,target) < 7.0
		var stop := parking and _flat_distance(previous,target) < 1.25
		if parking:
			aim = target
		elif waypoint == points.size()-1 and _flat_distance(previous,aim) < 4.0:
			aim += (points[-1]-points[-2]).normalized()*6.0
		var requested := 0.0 if stop else (12.0 if parking else velocity)
		if not stop:
			var heading := aim-previous
			bike.rotation.y = atan2(-heading.x,-heading.z)
		var speed := response.move(bike,requested,0.0,DELTA)
		var sampling := events.sampling()
		var before := events.gate_index
		var rough: bool = demo.world.surface_at(bike.position) in [East.GRAVEL,"林间土路","草地 / 越野"]
		events.advance(DELTA,previous,bike.position,speed,response.last_impact,requested,
			bike.is_on_floor(),false,bike.global_transform,0.0,rough)
		if sampling and events.gate_index > before:
			sampled += 1
		if not response.last_impact.is_empty():
			last_impact = response.last_impact
		if not events.active or demo.world.outside_world(bike.position):
			break
	var result := {"time":Events.format_time(events.elapsed), "gates":events.gate_index,
		"expected":events.gate_count(), "pace_hits":events.pace_hits, "samples":sampled,
		"cargo":events.cargo, "penalty":events.penalty,"at":str(bike.position),
		"target":str(events.target()), "waypoint":waypoint, "impact":last_impact}
	return result

func _flat_distance(a: Vector3,b: Vector3) -> float:
	return Vector2(a.x-b.x,a.z-b.z).length()

func check(ok: bool, message: String) -> void:
	if not ok:
		failures.append(message)
		push_error(message)
