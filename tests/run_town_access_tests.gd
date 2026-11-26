extends SceneTree

const Routes = preload("res://scripts/town_routes.gd")
const Events = preload("res://scripts/ride_events.gd")
var demo: Node3D
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	demo = load("res://ride_demo.tscn").instantiate()
	root.add_child(demo)
	demo.testing = true
	demo.ride_event.selection = Events.TOUR
	await settle(ground(Vector2(322,-133)), Vector3.BACK)
	demo.test_controls.throttle = .50
	var entrance_impacts := 0
	for i: int in 1050:
		await physics_frame
		entrance_impacts += int(not demo.collision_response.last_impact.is_empty())
		if demo.bike.position.z > -66.0:
			break
	var entry_distance: float = demo.bike.position.z+133.0
	check(entry_distance > 66.0 and Routes.PAD.has_point(Vector2(demo.bike.position.x, demo.bike.position.z))
		and demo.bike.is_on_floor() and entrance_impacts == 0,
		"Street bike can ride from the town junction into the pad in first gear")

	var entry_grade := 0.0
	var park_grade := 0.0
	var physical_gap := 0.0
	var lengths := {}
	var longest_slopes := {}
	var relevant := [Routes.ENTRY, Routes.BACKSTREET, Routes.PARK, "mill_road", "quarry_rim", "yunridge"]
	for route: Dictionary in demo.world.routes:
		var id: String = route.id
		if not id in relevant:
			continue
		var points: PackedVector3Array = route.points
		var length := 0.0
		var max_grade := 0.0
		for i: int in range(points.size()-1):
			var a := ground(Vector2(points[i].x,points[i].z))
			var b := ground(Vector2(points[i+1].x,points[i+1].z))
			var run_m := (b-a).slide(Vector3.UP).length()
			var grade := rad_to_deg(atan2(absf(b.y-a.y),run_m))
			max_grade = maxf(max_grade, grade)
			length += run_m
			if id in [Routes.ENTRY, Routes.PARK, Routes.BACKSTREET] and i % 3 == 0:
				var query := PhysicsRayQueryParameters3D.create(a+Vector3.UP*.30, a-Vector3.UP*.7, 1)
				var hit := demo.get_world_3d().direct_space_state.intersect_ray(query)
				physical_gap = maxf(physical_gap, absf(hit.position.y-a.y) if not hit.is_empty() else 10.0)
		lengths[id] = length
		longest_slopes[id] = max_grade
		if id == Routes.ENTRY:
			entry_grade = max_grade
		if id == Routes.PARK:
			park_grade = max_grade
	check(entry_grade < 4.0 and park_grade < 21.0 and physical_gap < .16,
		"City entry and park have continuous physical ground and gradual road grades")
	check(longest_slopes["mill_road"] < 21.0 and longest_slopes["quarry_rim"] < 23.0 and longest_slopes["yunridge"] < 19.0,
		"Three measured road grade spikes have been removed")
	var park_start := Vector2(207,-47)
	var park_end := Vector2(185,-31)
	await settle(ground(park_start), Vector3(park_end.x-park_start.x, 0, park_end.y-park_start.y).normalized())
	demo.test_controls.throttle = .79
	for i: int in 500:
		await physics_frame
		if demo.bike.position.x < 192.0:
			break
	var climb_distance: float = park_start.x-demo.bike.position.x
	check(climb_distance > 14.8 and demo.bike.is_on_floor() and demo.collision_response.last_impact.is_empty(),
		"Street bike climbs the signed dirt entrance from a standing start")

	for index: int in range(3):
		var at: Vector3 = demo.town.sites[index].at
		await settle(at)
		if index == 0:
			demo.model.speed_kph = 12.0
			demo.activate_or_interact()
			check(demo.town.target == -1 and not demo.coast_tour.active,
				"Passing a storefront at road speed cannot collect items or activate navigation")
			demo.model.speed_kph = 0.0
		demo.queued.event = true
		await frames(4)
		if index < 2:
			var route: PackedVector3Array = demo.town.route
			check(demo.town.target == index+1 and route.size() > 4
				and route[-1].is_equal_approx(demo.town.sites[index+1].at),
				"The A action advances the street delivery and follows actual connected roads")
	check(demo.town.target == -1 and demo.town.best > 0.0 and demo.town.best < INF,
		"Going to both delivery destinations completes and times the run")

	var test_surface := Vector3(312, 49, 124)
	var body := StaticBody3D.new()
	body.set_meta("loose_tire_surface", 0)
	var shape := BoxShape3D.new()
	shape.size = Vector3(70, 1, 150)
	var hitbox := CollisionShape3D.new()
	hitbox.shape = shape
	body.add_child(hitbox)
	demo.add_child(body)
	body.position = test_surface-Vector3.UP*.5
	await settle(test_surface)
	demo.model.speed_kph = 23.0
	demo.model.rpm = demo.model.linked_rpm(1)
	demo.test_controls.throttle = .86
	demo.test_controls.wheelie = true
	await frames(35)
	var pitch: float = rad_to_deg(demo.stunt.pitch)
	check(pitch >= 10.0 and not demo.ride_event.active and not demo.Stunts.contains(demo.bike.position),
		"R3 and the throttle lift the front wheel outside the practice area in free ride")
	demo.test_controls.front = .25
	await frames(38)
	check(demo.stunt.pitch < .018, "Braking brings the front wheel down in free ride")
	await settle(test_surface)
	demo.model.speed_kph = 35.0
	demo.model.rpm = demo.model.linked_rpm(1)
	demo.test_controls = demo.model.process_axes([.71, .71, 0.0, 0.0, 0.0, .72])
	await frames(26)
	var slip: float = absf(rad_to_deg(demo.stunt.slip))
	check(slip > 6.0 and demo.stunt.sliding, "Rear brake, steering and throttle initiate a slide outside the practice area")
	print("TOWN_ACCESS_CHECK ", JSON.stringify({"failures": failures, "entry_m": entry_distance, "climb_m": climb_distance,
		"grades_deg": longest_slopes, "physical_gap_m": physical_gap, "route_lengths_m": lengths,
		"free_wheelie_deg": pitch, "free_drift_deg": slip}))
	demo.queue_free()
	await process_frame
	quit(0 if failures.is_empty() else 1)

func settle(at: Vector3, forward: Vector3 = Vector3.FORWARD) -> void:
	demo.test_controls = {"throttle": 0.0, "front": 0.0, "rear": 0.0, "clutch": 0.0, "steer": 0.0}
	demo._place_bike(at+Vector3.UP*.17, atan2(-forward.x,-forward.z))
	await frames(25)

func frames(count: int) -> void:
	for i: int in count:
		await physics_frame

func ground(at: Vector2) -> Vector3:
	return Vector3(at.x, demo.world.height_at(at.x,at.y), at.y)

func check(ok: bool, message: String) -> void:
	if not ok:
		failures.append(message)
		push_error(message)
