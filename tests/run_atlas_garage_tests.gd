extends SceneTree

const Demo = preload("res://ride_demo.tscn")
const Profiles = preload("res://scripts/bike_profiles.gd")
const Nav = preload("res://scripts/ride_navigation.gd")
const Garage = preload("res://scripts/ride_garage.gd")
const Economy = preload("res://scripts/ride_economy.gd")
const EngineSound = preload("res://scripts/ride_engine_audio.gd")
const TRAVEL := {"throttle": 0.64, "front": 0.0, "rear": 0.0, "clutch": 0.0, "steer": 0.0}
const CONTROLLER := 27
var problems := PackedStringArray()
var demo: Node3D

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	demo = Demo.instantiate()
	root.add_child(demo)
	demo.testing = true
	demo.device_id = CONTROLLER
	for frame: int in 8:
		await physics_frame
	var initial: Vector3 = demo.bike.position
	demo.test_controls = TRAVEL
	var open_time := Time.get_ticks_msec()
	_pad(JOY_BUTTON_BACK)
	await physics_frame
	await physics_frame
	var atlas = demo.atlas
	check(atlas.visible and not demo._can_ride(), "View opens the atlas and pauses the riding logic")
	check(demo.bike.position.distance_to(initial) <= .1, "View did not teleport the bike")
	check(atlas.places.size() >= 60, "Atlas lists stops, city sites, challenges and speed cameras")
	print("ATLAS_OPEN_MS ", Time.get_ticks_msec()-open_time)
	if DisplayServer.get_name() != "headless":
		await _capture("atlas-overview")
	# Exercise event dispatch, rather than moving the chart directly.
	var start_cursor: Vector2 = atlas.chart.pointer
	_axis(JOY_AXIS_LEFT_X,-1)
	atlas._advance_input(.12)
	_axis(JOY_AXIS_LEFT_X,0)
	check(atlas.chart.pointer.x < start_cursor.x-10, "Left stick controls the reticle")
	var start_zoom: float = atlas.chart.zoom
	var anchor: Vector2 = atlas.chart.world_at(atlas.chart.pointer)
	_axis(JOY_AXIS_RIGHT_Y,-1)
	atlas._advance_input(.24)
	_axis(JOY_AXIS_RIGHT_Y,0)
	check(atlas.chart.zoom > start_zoom*1.2, "Right stick zooms in")
	check(atlas.chart.world_at(atlas.chart.pointer).distance_to(anchor) < .1, "Zoom anchors at the reticle")
	_axis(JOY_AXIS_RIGHT_Y,1)
	atlas._advance_input(.12)
	_axis(JOY_AXIS_RIGHT_Y,0)
	check(atlas.chart.zoom < start_zoom*1.5, "Right stick zooms out")
	_pad(JOY_BUTTON_RIGHT_SHOULDER)
	check(atlas.filter_index == 1 and demo.model.gear == 1, "Filter changes without shifting gear")
	# Pick a road segment halfway across the bridge using the same screen reticle.
	atlas.chart.center = Vector2(790,-140)
	atlas.chart.pointer = atlas.chart.size*.5
	atlas._update_candidate()
	check(atlas.candidate.get("title", "") == "海峡大桥", "Reticle snaps to the selected road segment")
	_pad(JOY_BUTTON_A)
	check(not atlas.visible and demo.navigation.active() and not demo.ride_event.active,
		"A starts navigation and leaves challenge controls untouched")
	for frame: int in 16:
		await physics_frame
	check(demo.model.speed_kph < .15, "Held throttle is blocked until it is released after the menu")
	demo.test_controls = TRAVEL.duplicate()
	demo.test_controls.throttle = 0.0
	for frame: int in 4:
		await physics_frame
	check(not demo._neutral_after_menu, "Control unlocks after sticks return to neutral")
	check(demo.navigation.remaining > 300.0, "Cross-channel route reports real road distance")
	_validate_connected_routes()
	demo.open_atlas()
	_pad(JOY_BUTTON_X)
	check(not demo.navigation.active() and demo.atlas.visible and demo.bike.position.distance_to(initial) < 1.0,
		"X clears navigation without resetting the vehicle")
	for itinerary_index: int in atlas.RIDES.size():
		atlas._select_trip(itinerary_index)
		check(atlas.chart.guidance.size() > 2 and atlas.chart.waypoints.size() == 3, "Each planned ride has connected stops")
	atlas._select_trip(1)
	if DisplayServer.get_name() != "headless":
		await _capture("atlas-route")
	_pad(JOY_BUTTON_A)
	check(demo.navigation.active() and demo.navigation.trip_points.size() == 3 and not atlas.visible,
		"A starts the selected multi-stop ride from the atlas")
	var points: Array[Dictionary] = demo.navigation.trip_points.duplicate()
	for index: int in points.size():
		var at: Vector3 = points[index].at
		demo.navigation.step(.2, at, Vector3.FORWARD, 10.0, 20.0)
		check(demo.navigation.leg == index, "Tour requires a slow stop")
		demo.navigation.step(.2, at, Vector3.FORWARD, 0.0, 0.0)
	check(demo.navigation.result.contains("追风上山完成"), "Ride advances between stops and records trip summary")
	_pad(JOY_BUTTON_B)
	await physics_frame
	await physics_frame
	var garage = demo.garage
	check(garage.visible and root.disable_3d and not demo.hud.visible, "B opens the garage and disables main world rendering")
	_check_catalog()
	_check_catalog_audio()
	await _check_garage_economy()
	for id: String in ["bmw_s1000rr","yamaha_mt07","honda_crf1100l"]:
		if not garage.visible:
			demo.open_garage()
		var index := _index_for(id)
		check(index >= 0, "New real-world profile exists: "+id)
		if index < 0:
			continue
		# Move backwards or forwards through the public controller input.
		var count: int = posmod(index-demo.bike_index, Profiles.ALL.size())
		for step: int in count:
			_pad(JOY_BUTTON_DPAD_RIGHT)
		_axis(JOY_AXIS_TRIGGER_RIGHT,.7)
		demo._update_audition(.35)
		check(demo._audition != null and not demo._audition.stream_paused
			and demo._audition_loaded.get("id","") == id and demo._audition_rpm > 2700.0,
			"RT auditions the selected engine without replacing the equipped bike")
		_axis(JOY_AXIS_TRIGGER_RIGHT,0)
		demo._update_audition(1.5)
		if DisplayServer.get_name() != "headless":
			await _capture("garage-"+id)
		_pad(JOY_BUTTON_A)
		check(garage.visible and garage._view == Garage.View.PURCHASE, "Locked bike requires a purchase decision")
		_pad(JOY_BUTTON_A)
		check(demo.economy.owns(Profiles.ALL[index]) and garage.visible, "Purchase unlocks "+id)
		_pad(JOY_BUTTON_A)
		check(demo.profile.get("id","") == id and demo.bike_index == index and not garage.visible,
			"Garage selection equips "+id)
		check(not root.disable_3d and demo.hud.visible, "Riding view restores after equipping")
		check(demo._audition == null or demo._audition.stream_paused, "Studio audio stops when returning to the road")
	if DisplayServer.get_name() != "headless":
		demo.toggle_camera()
		await _capture("ride-honda-crf1100l")
	demo.queue_free()
	await process_frame
	if problems.is_empty():
		print("ATLAS_GARAGE_OK ", Profiles.ALL.size(), " bikes")
	else:
		for problem: String in problems:
			printerr("ATLAS_GARAGE_FAIL ",problem)
	quit(0 if problems.is_empty() else 1)

func _check_catalog() -> void:
	check(Profiles.ALL.size() >= 31, "Garage exposes at least 31 bikes")
	var seen := {}
	for index: int in Profiles.ALL.size():
		var entry := Profiles.ALL[index]
		var id: String = entry.id
		check(not id.is_empty() and not seen.has(id) and Profiles.by_id(id) == entry, "Stable catalog ID "+id)
		seen[id] = true
		if index < Economy.STARTER_IDS.size():
			check(id == Economy.STARTER_IDS[index] and entry.price_usd == 0 and demo.economy.owns(entry),
				"Original free slot %d" % index)
		else:
			check(entry.price_usd > 0 and entry.price_model_year == entry.specs.model_year
				and entry.msrp_url.begins_with("https://") and not demo.economy.owns(entry),
				"Locked manufacturer price reference for "+id)
		if index >= 11:
			check(Profiles.road_test_for(entry).is_empty(), "No borrowed stock road test for "+id)
	check(Profiles.ALL[8].id == "bmw_s1000rr" and Profiles.ALL[9].id == "yamaha_mt07"
		and Profiles.ALL[10].id == "honda_crf1100l", "Previous real bikes retain their slots")

func _check_catalog_audio() -> void:
	var audition := EngineSound.new()
	root.add_child(audition)
	audition.set_suspended(true)
	var mixes := {}
	for entry: Dictionary in Profiles.ALL:
		if not entry.has("visual"):
			continue
		audition.configure(entry)
		audition.update_engine(3100.0, .70, 1.0)
		var mix := Vector3(audition.pitch_scale, audition.high.volume_db, audition._drive.volume_db)
		check(audition.stream != null and audition.high.stream != null and audition._drive.stream != null
			and mix.is_finite() and not mixes.has(mix), "New engine has an individual valid mix: "+entry.id)
		mixes[mix] = true
	audition.queue_free()

func _check_garage_economy() -> void:
	var garage: Garage = demo.garage
	var expected := _index_for("honda_xr150l")
	var balance: int = demo.economy.balance
	_pad(JOY_BUTTON_RIGHT_SHOULDER)
	check(garage._visible_indices.size() == 8, "Owned filter starts with the eight free bikes")
	_pad(JOY_BUTTON_RIGHT_SHOULDER)
	check(garage._selected_index == expected and garage._visible_indices[0] == expected,
		"Entry price filter preserves the absolute catalog index")
	_pad(JOY_BUTTON_Y)
	check(garage._view == Garage.View.BROWSE, "Locked model cannot open workshop")
	_pad(JOY_BUTTON_A)
	_pad(JOY_BUTTON_A)
	check(garage._view == Garage.View.PURCHASE and garage._equip.disabled and demo.economy.balance == balance
		and demo.bike_index != expected, "Insufficient funds block purchase and equip")
	_pad(JOY_BUTTON_B)
	check(garage.visible and garage._view == Garage.View.BROWSE, "Back dismisses the purchase panel first")
	_pad(JOY_BUTTON_X)
	_key(KEY_1, 49)
	_key(KEY_ENTER)
	check(garage._status.visible and demo.economy.balance == balance, "Invalid keyboard redemption shows the result without funding")
	_pad(JOY_BUTTON_B)
	_pad(JOY_BUTTON_X)
	for target: int in [8, 4, 0, 6, 4, 2]:
		for step: int in posmod(target % 3 - garage._choice % 3, 3):
			_pad(JOY_BUTTON_DPAD_RIGHT)
		for step: int in floori(posmod(target - garage._choice, 12) / 3.0):
			_pad(JOY_BUTTON_DPAD_DOWN)
		_pad(JOY_BUTTON_A)
	_pad(JOY_BUTTON_X)
	check(demo.economy.balance == Economy.CASH_LIMIT and garage._balance.text == "$9,999,999",
		"Controller keypad redeems 951753 and refreshes the wallet")
	_pad(JOY_BUTTON_B)
	_pad(JOY_BUTTON_A)
	_pad(JOY_BUTTON_A)
	var entry := Profiles.ALL[expected]
	balance = Economy.CASH_LIMIT - int(entry.price_usd)
	check(demo.economy.owns(entry) and demo.economy.balance == balance and demo.bike_index != expected
		and garage._selected_index == expected, "Confirmed purchase charges once and keeps the filtered selection")
	for frame: int in 12:
		await process_frame
	_pad(JOY_BUTTON_Y)
	_pad(JOY_BUTTON_DPAD_DOWN)
	check(demo.economy.paint_id(entry).is_empty() and garage._view == Garage.View.PAINT,
		"Highlighted paint stays a preview until confirmed")
	var showroom := garage._preview
	check(showroom != null and showroom.profile.id == entry.id and not showroom._paint_slots.is_empty(),
		"Production loader supplies a paintable preview for the new bike")
	if showroom != null and not showroom._paint_slots.is_empty():
		var painted: StandardMaterial3D = showroom._paint_slots[0][0].material_override
		check(painted.albedo_color.is_equal_approx(Color(Economy.PAINTS[1].color)), "Paint hover changes the bike on the stage")
	_pad(JOY_BUTTON_B)
	if showroom != null and not showroom._paint_slots.is_empty():
		var stock: StandardMaterial3D = showroom._paint_slots[0][0].material_override
		check(stock.albedo_color.is_equal_approx(Color(entry.color)), "Back restores factory paint after hovering")
	_pad(JOY_BUTTON_Y)
	_pad(JOY_BUTTON_DPAD_DOWN)
	_pad(JOY_BUTTON_A)
	balance -= Economy.PAINT_COST
	check(demo.economy.paint_id(entry) == Economy.PAINTS[1].id and demo.economy.balance == balance,
		"Confirmed paint is persisted by the wallet")
	_pad(JOY_BUTTON_RIGHT_SHOULDER)
	_pad(JOY_BUTTON_DPAD_UP)
	for level: int in Economy.MAX_LEVEL:
		balance -= demo.economy.upgrade_cost(entry, "engine")
		_pad(JOY_BUTTON_A)
		check(demo.economy.upgrade_level(entry, "engine") == level + 1 and demo.economy.balance == balance,
			"Confirmed upgrade applies the next quoted level")
	_pad(JOY_BUTTON_A)
	check(garage._equip.disabled and demo.economy.balance == balance, "Maxed upgrade cannot charge again")
	_pad(JOY_BUTTON_B)
	_pad(JOY_BUTTON_A)
	check(demo.bike_index == expected and demo.profile.color == Economy.PAINTS[1].color
		and demo.model.peak_torque > entry.torque and not garage.visible,
		"Equip applies the purchased paint and upgrade to the production bike")
	print("GARAGE_ECONOMY_CHECKED ", entry.id, " after keypad redemption, purchase, paint and upgrades")

func _validate_connected_routes() -> void:
	var graph = demo.navigation.road_map
	var start: Vector3 = demo.SPAWN
	var east: Dictionary = demo.atlas._by_id["red_beacon"]
	var route: PackedVector3Array = graph.path(start, east.road, east.access)
	var traversed_bridge := false
	var largest_gap := 0.0
	for index: int in range(1,route.size()):
		var at := route[index]
		if absf(at.x-780.0) < 18.0 and absf(at.z+140.0) < 3.0:
			traversed_bridge = true
		largest_gap = maxf(largest_gap, route[index-1].distance_to(at))
	check(traversed_bridge and largest_gap < 70.0, "Island to east cape route follows the bridge")
	var town_road: int = graph.road_index("practice_lane")
	var pad: Dictionary = graph.snap(Vector3(268,10,-56),town_road)
	var local: PackedVector3Array = graph.path_between(graph.snap(start),pad)
	check(local.size() > 2 and local[-1].distance_to(Vector3(268,10,-56)) < 2.0,
		"Navigation reaches the formerly blocked practice area")
	var nav := Nav.new()
	nav.road_map = graph
	check(nav.start(start, east), "Start Cape navigation")
	var revision := nav.revision
	for tick: int in 6:
		nav.step(.19, Vector3(1120,11,-140),Vector3.RIGHT,30,4.0)
	check(nav.revision > revision and nav.active() and nav.route[0].x > 1060.0,
		"Leaving the original route results in a new nearest-road start")

func _capture(name: String) -> void:
	for frame: int in 8:
		await process_frame
	await RenderingServer.frame_post_draw
	var picture := root.get_texture().get_image()
	DirAccess.make_dir_recursive_absolute("res://.runtime/catalog-garage")
	var status := picture.save_png("res://.runtime/catalog-garage/"+name+".png")
	check(status == OK, "Captured "+name)

func _index_for(id: String) -> int:
	for index: int in Profiles.ALL.size():
		if Profiles.ALL[index].get("id","") == id:
			return index
	return -1

func _pad(button: JoyButton) -> void:
	var event := InputEventJoypadButton.new()
	event.device = CONTROLLER
	event.button_index = button
	event.pressed = true
	demo._input(event)

func _axis(axis: JoyAxis, value: float) -> void:
	var event := InputEventJoypadMotion.new()
	event.device = CONTROLLER
	event.axis = axis
	event.axis_value = value
	demo._input(event)

func _key(keycode: Key, unicode: int = 0) -> void:
	var event := InputEventKey.new()
	event.keycode = keycode
	event.unicode = unicode
	event.pressed = true
	demo._input(event)

func check(ok: bool, detail: String) -> void:
	if not ok:
		problems.append(detail)
