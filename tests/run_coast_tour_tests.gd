extends SceneTree

const Response = preload("res://scripts/coast_collision.gd")
const Tour = preload("res://scripts/coast_tour.gd")
const Events = preload("res://scripts/ride_events.gd")
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var demo = load("res://ride_demo.tscn").instantiate()
	root.add_child(demo)
	demo.set_physics_process(false)
	await physics_frame
	var bike: CharacterBody3D = demo.bike
	var tour: Tour = demo.coast_tour
	tour.save_path = "res://.runtime/tmp/coast-tour-test-%d.cfg" % OS.get_process_id()
	demo.ride_event.selection = Events.TOUR
	demo.activate_event()
	check(tour.active and tour.route.size() > 2 and tour.target == 0, "Tour opens with a route to the bay")
	check(not tour.reward_earned(), "Cash reward requires the first five island stamps")
	var before_bonus: int = demo.economy.balance
	demo.claim_roadbook_reward()
	check(demo.economy.balance == before_bonus, "An early reward claim does not change the wallet")
	var rb: PackedVector3Array = tour._routes.path(bike.position, tour.stops[2].road, tour.stops[2].access)
	check(rb.size() > 30 and absf(rb[-1].x-tour.stops[2].access[-1].x) < .01,
		"The road network reaches the forest")
	var results := {}
	for index: int in range(tour.stops.size()):
		var stop := tour.stops[index]
		var access: PackedVector3Array = stop.access
		var added: bool = demo.world.mainland.north.stops.has(stop.id)
		var inland: bool = demo.world.mainland.inland.stops.has(stop.id)
		var east: bool = demo.world.mainland.east.stops.has(stop.id)
		if stop.id in ["gallery","observatory","camp"] or inland or added or east:
			var route := tour._routes.path(demo.SPAWN,stop.road,access)
			check(route.size() > 25 and route[-1].is_equal_approx(access[-1]), "Route reaches %s from the island" % stop.title)
			if inland or added or east:
				var return_route := tour._routes.path(access[-1],tour.stops[0].road,tour.stops[0].access)
				check(return_route.size() > 25,"Route from %s can return to the island" % stop.title)
		var spawn := access[0]
		var facing := access[1]-spawn
		demo._place_bike(spawn+Vector3.UP*.2, atan2(-facing.x, -facing.z))
		var response := Response.new()
		var waypoint := 1
		var impact := ""
		for frame: int in range(960):
			await physics_frame
			var offset := (access[waypoint]-bike.position).slide(Vector3.UP)
			if offset.length() < (1.9 if waypoint < access.size()-1 else .8):
				if waypoint == access.size()-1:
					break
				waypoint += 1
				offset = (access[waypoint]-bike.position).slide(Vector3.UP)
			bike.rotation.y = atan2(-offset.x, -offset.z)
			response.move(bike, 12.0, 0.0, 1.0/60.0)
			if not response.last_impact.is_empty():
				impact = response.last_impact
				for contact: int in range(bike.get_slide_collision_count()):
					var hit := bike.get_slide_collision(contact)
					impact += " [%s at %s normal %s]" % [hit.get_collider(),hit.get_position(),hit.get_normal()]
				break
		var distance := Vector2(bike.position.x-access[-1].x,bike.position.z-access[-1].z).length()
		results[stop.id] = {"distance_to_bay": distance, "position": str(bike.position), "last_impact": impact}
		check(distance < 1.0 and impact.is_empty() and bike.is_on_floor(), "%s is physically reachable: %s" % [stop.title, results[stop.id]])
		check(tour.step(Tour.STOP_SECONDS, bike.position, 8.0, bike.is_on_floor(), true) < 0, "A pass-through never stamps")
		check(tour.step(Tour.STOP_SECONDS, bike.position, 0.0, bike.is_on_floor(), false) < 0, "A race never stamps")
		check(tour.step(Tour.STOP_SECONDS*.5, bike.position, 0.0, bike.is_on_floor(), true) < 0, "Stamp requires a sustained stop")
		check(tour.step(Tour.STOP_SECONDS*.51, bike.position, 0.0, bike.is_on_floor(), true) == index, "Stopping stamps %s" % stop.title)
		if index == 4:
			var island_save := Tour.new()
			island_save.setup(demo.world, true)
			island_save.save_path = tour.save_path
			island_save.load_stamps()
			check(island_save.reward_earned() and not island_save.is_complete(),
				"An existing five-stamp save qualifies for the cash reward")
		if index == 11:
			var previous_save := Tour.new()
			previous_save.setup(demo.world,true)
			previous_save.save_path = tour.save_path
			previous_save.load_stamps()
			check(previous_save.stamps.size() == 12 and not previous_save.is_complete(),
				"The previous map's completed roadbook loads twelve stamps")
		if index == 17:
			var inland_save := Tour.new()
			inland_save.setup(demo.world,true)
			inland_save.save_path = tour.save_path
			inland_save.load_stamps()
			check(inland_save.stamps.size() == 18 and inland_save.reward_earned() and not inland_save.is_complete(),
				"An eighteen-stamp save keeps its stamps and qualifies for the cash reward")
		if index == 20:
			var north_save := Tour.new()
			north_save.setup(demo.world,true)
			north_save.save_path = tour.save_path
			north_save.load_stamps()
			check(north_save.stamps.size() == 21 and north_save.reward_earned() and not north_save.is_complete(),
				"The previous north coast save keeps all twenty-one stamps")
	check(tour.stops.size() == 42 and tour.is_complete(), "All forty-two stamps are attainable")
	var loaded := Tour.new()
	loaded.setup(demo.world, true)
	loaded.save_path = tour.save_path
	loaded.load_stamps()
	check(loaded.is_complete(), "All forty-two stamps persist across loads")
	var sun_time: float = demo.weather_clock.hour
	demo.claim_roadbook_reward()
	check(demo.economy.balance == before_bonus+1800, "A completed island roadbook pays its cash reward")
	demo.claim_roadbook_reward()
	check(demo.economy.balance == before_bonus+1800 and demo.weather_clock.hour == sun_time,
		"The cash reward is one-time and has no effect on daylight")
	if FileAccess.file_exists(tour.save_path):
		DirAccess.remove_absolute(tour.save_path)
	verify_traffic(demo.world.town_traffic)
	print("COAST_TOUR_CHECK ", JSON.stringify({"stops": results, "failures": failures}))
	demo.queue_free()
	await process_frame
	quit(0 if failures.is_empty() else 1)

func verify_traffic(traffic: Node3D) -> void:
	var car: Dictionary = traffic.cars[0]
	traffic.step(1.0/60.0, Vector3(321,12,-165), true)
	var body: AnimatableBody3D = car.body
	var route: Curve3D = traffic._route
	var distance: float = car.distance
	var rider := route.sample_baked(distance+6.0)
	car.speed = 0.0
	traffic.step(.25, rider, true)
	check(body.visible and body.collision_layer == 1 and car.speed < 1.0, "Visible traffic yields to a bike in its lane")
	traffic.step(.25, Vector3(321,12,-165), false)
	check(not body.visible and body.collision_layer == 0, "Challenges do not create invisible traffic collisions")
	traffic.step(.25, Vector3(321,12,-165), true)
	check(car.speed > 0.0, "Traffic resumes once the lane is clear")

func check(ok: bool, message: String) -> void:
	if not ok:
		failures.append(message)
		push_error(message)
