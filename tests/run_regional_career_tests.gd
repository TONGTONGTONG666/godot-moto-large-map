extends SceneTree

const Demo = preload("res://ride_demo.tscn")
const Economy = preload("res://scripts/ride_economy.gd")
const Profiles = preload("res://scripts/bike_profiles.gd")
const Weather = preload("res://scripts/ride_weather.gd")
const Jobs = preload("res://scripts/ride_passenger_jobs.gd")

var failures := PackedStringArray()

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var demo = Demo.instantiate()
	root.add_child(demo)
	await physics_frame
	_check(Profiles.ALL.size() >= 31, "At least 31 selectable profiles are listed")
	_check_wallet()
	_check(demo.world.regional.cities.size() >= 5, "At least five new cities are accessible")
	var jobs: Jobs = demo.passenger_jobs
	var graph = demo.navigation.road_map
	var reachable: Array[Dictionary] = []
	var distances := {}
	var network_length := 0.0
	for route: Dictionary in demo.world.routes:
		var points: PackedVector3Array = route.points
		network_length += _length(points)
	for terminal: Dictionary in jobs.terminals:
		var route: PackedVector3Array = graph.path(demo.SPAWN, terminal.road, terminal.access)
		var distance := _length(route)
		distances[terminal.id] = roundi(distance)
		_check(distance > 500.0 and route[-1].is_equal_approx(terminal.at),
			"Island route reaches "+str(terminal.id))
		if not route.is_empty():
			reachable.append(terminal)
	_check(reachable.size() >= 5, "At least five passenger terminals are reachable")
	if reachable.size() >= 5:
		await _check_trip(demo, reachable[0])
	_check_weather(demo)
	_check_garage_input(demo)
	_check(demo.atlas.places.size() >= 70, "The atlas contains the old activities plus passenger terminals")
	print("REGIONAL_CAREER ",JSON.stringify({"roads_km":snappedf(network_length/1000.0,.01),
		"cities":demo.world.regional.cities.size(), "atlas_places":demo.atlas.places.size(),
		"stations":distances, "bikes":Profiles.ALL.size(),"failures":failures}))
	demo.queue_free()
	await process_frame
	quit(0 if failures.is_empty() else 1)

func _check_wallet() -> void:
	var save_path := "res://.runtime/tmp/career-regression-%d.cfg" % OS.get_process_id()
	var legacy_path := "res://.runtime/tmp/career-legacy-%d.cfg" % OS.get_process_id()
	var legacy := ConfigFile.new()
	legacy.set_value("garage", "bike", "yamaha_mt07")
	_check(legacy.save(legacy_path) == OK, "Write a test legacy save")
	var wallet := Economy.new()
	wallet.load_career(save_path,legacy_path)
	for index: int in Profiles.ALL.size():
		var bike: Dictionary = Profiles.ALL[index]
		var migrated := Economy.bike_id(bike) == "yamaha_mt07"
		_check(wallet.owns(bike) == (index < 8 or migrated), "Correct initial ownership for "+bike.name)
		if index >= 8:
			_check(wallet.price(bike) > 0, "Paid vehicle has meaningful price for "+bike.name)
	_check(wallet.equipped == "yamaha_mt07", "Legacy selected motorcycle is retained")
	var purchase: Dictionary = Profiles.ALL[8]
	wallet.buy(purchase)
	wallet.redeem("951752")
	_check(wallet.balance == Economy.STARTING_CASH and not wallet.owns(purchase),
		"An invalid code or insufficient funds does not alter wallet or ownership")
	wallet.redeem("951753")
	_check(wallet.balance == Economy.CASH_LIMIT, "Testing code grants the upper balance")
	wallet.buy(purchase)
	var remainder := Economy.CASH_LIMIT-wallet.price(purchase)
	_check(wallet.owns(purchase) and wallet.balance == remainder,"A purchase unlocks one vehicle and charges its price")
	wallet.buy(purchase)
	_check(wallet.balance == remainder,"Repurchase does not charge again")
	_check(wallet.equip(purchase),"Purchased bike can be equipped")
	wallet.paint(purchase,"pacific")
	wallet.upgrade(purchase,"tires")
	wallet.upgrade(purchase,"engine")
	var upgraded := wallet.effective_profile(purchase)
	_check(upgraded.custom_paint == "#1f4e91" and upgraded.grip > purchase.grip \
		and upgraded.torque > purchase.torque, "Paint and performance mods affect the live profile")
	_check(wallet.claim_roadbook() and not wallet.claim_roadbook(), "Roadbook money is paid once")
	_check(wallet.finish_trip(0,200) and not wallet.finish_trip(0,200), "A trip receipt cannot be paid twice")
	var reloaded := Economy.new()
	reloaded.load_career(save_path,legacy_path)
	_check(reloaded.owns(purchase) and reloaded.equipped == Economy.bike_id(purchase) \
		and reloaded.paint_id(purchase) == "pacific" and reloaded.trips_completed == 1 \
		and reloaded.upgrade_level(purchase,"engine") == 1 and reloaded.balance == wallet.balance \
		and reloaded.has_reward(Economy.TOUR_REWARD_ID), "Career state recovers from the committed file")
	for path: String in [save_path,legacy_path]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)

func _check_trip(demo: Node3D, source: Dictionary) -> void:
	var jobs: Jobs = demo.passenger_jobs
	demo._place_bike(source.at+Vector3.UP*.12,source.yaw)
	for frame: int in 44:
		await physics_frame
	_check(demo.bike.is_on_floor(), "The first terminal has a physical floor below its parking bay")
	var wallet := demo.economy as Economy
	var before := wallet.balance
	_check(jobs.interact(demo.bike.position, 18.0, true).contains("停稳") and jobs.trip.is_empty(),
		"A rolling rider cannot accept a passenger")
	demo.activate_or_interact()
	_check(not jobs.trip.is_empty() and demo.navigation.active() and demo.passenger != null
		and demo.model.vehicle_mass > demo.profile.mass, "On-game A loads a passenger and starts nav")
	if jobs.trip.is_empty():
		return
	var target: Dictionary = jobs.trip.destination
	_check(target.city_id != source.city_id and jobs.trip.metres > 200.0, "An order links two distinct cities")
	demo.navigation.step(.1,target.at,Vector3.FORWARD,28.0,15.0)
	_check(demo.navigation.active(), "Passing the drop-off point does not end the job")
	var fee: int = jobs._fare()
	demo._place_bike(target.at+Vector3.UP*.12,target.yaw)
	for frame: int in 44:
		await physics_frame
	demo.activate_or_interact()
	_check(jobs.trip.is_empty() and demo.passenger == null and not demo.navigation.active()
		and wallet.balance == before+fee and wallet.trips_completed == 1,
		"Parking and pressing A unload the passenger and pay the quoted fare")

func _check_weather(demo: Node3D) -> void:
	var weather: Weather = demo.weather
	demo.weather_clock.set_mode("rain",0.0)
	_check(weather.surface_state == Vector2(1,0), "Manual rain reaches wet contact")
	demo.weather_clock.set_mode("snow",0.0)
	_check(weather.surface_state == Vector2(0,1), "Manual snow reaches snowy contact")
	demo.weather_clock.set_mode("sun",0.0)
	_check(weather.surface_state == Vector2.ZERO, "Sun restores dry contact")

func _check_garage_input(demo: Node3D) -> void:
	_check(demo.open_garage(), "The integrated garage opens when stopped")
	if not demo.garage.visible:
		return
	demo.device_id = 83
	_pad(demo, JOY_BUTTON_X)
	for digit: String in ["9","5","1","7","5","3"]:
		var key := InputEventKey.new()
		key.pressed = true
		key.unicode = digit.unicode_at(0)
		demo._input(key)
	_pad(demo, JOY_BUTTON_X)
	_check(demo.economy.balance == Economy.CASH_LIMIT, "Garage input sends the typed code to the wallet")
	_pad(demo, JOY_BUTTON_B)
	_pad(demo, JOY_BUTTON_Y)
	_pad(demo, JOY_BUTTON_DPAD_DOWN)
	_pad(demo, JOY_BUTTON_A)
	var bike: Dictionary = Profiles.ALL[demo.bike_index]
	_check(demo.economy.paint_id(bike) != "" and demo.profile.has("custom_paint") \
		and demo.economy.balance == Economy.CASH_LIMIT-Economy.PAINT_COST,
		"Controller workshop purchase charges once and applies paint to the equipped bike")
	demo.close_overlay()

static func _pad(demo: Node3D, button: JoyButton) -> void:
	var event := InputEventJoypadButton.new()
	event.device = 83
	event.button_index = button
	event.pressed = true
	demo._input(event)

static func _length(points: PackedVector3Array) -> float:
	var metres := 0.0
	for index: int in range(1,points.size()):
		metres += points[index].distance_to(points[index-1])
	return metres

func _check(ok: bool, what: String) -> void:
	if not ok:
		failures.append(what)
