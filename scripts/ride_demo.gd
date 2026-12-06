extends Node3D
const Profiles = preload("res://scripts/bike_profiles.gd")
const Model = preload("res://scripts/control_model.gd")
const Motion = preload("res://scripts/ride_motion.gd")
const Yard = preload("res://scripts/plugin_coast_world.gd")
const Monterey = preload("res://scripts/monterey_world.gd")
const CollisionResponse = preload("res://scripts/coast_collision.gd")
const Visual = preload("res://scripts/detailed_bike.gd")
const Rider = preload("res://scripts/ride_rider.gd")
const Hud = preload("res://scripts/ride_hud.gd")
const EngineSound = preload("res://scripts/ride_engine_audio.gd")
const Feedback = preload("res://scripts/feedback_model.gd")
const Events = preload("res://scripts/ride_events.gd")
const SpeedTraps = preload("res://scripts/ride_speed_traps.gd")
const Stunts = preload("res://scripts/ride_stunts.gd")
const Dynamics = preload("res://scripts/ride_dynamics.gd")
const TireTracks = preload("res://scripts/ride_tire_tracks.gd")
const Mirrors = preload("res://scripts/ride_mirrors.gd")
const SurfaceAudio = preload("res://scripts/ride_surface_audio.gd")
const Ghost = preload("res://scripts/ride_ghost.gd")
const Tour = preload("res://scripts/coast_tour.gd")
const Inland = preload("res://scripts/inland_routes.gd")
const North = preload("res://scripts/north_coast_routes.gd")
const East = preload("res://scripts/east_routes.gd")
const Town = preload("res://scripts/town_activities.gd")
const Atlas = preload("res://scripts/ride_atlas.gd")
const Navigation = preload("res://scripts/ride_navigation.gd")
const Garage = preload("res://scripts/ride_garage.gd")
const Economy = preload("res://scripts/ride_economy.gd")
const SkillChain = preload("res://scripts/ride_skill_chain.gd")
const PassengerJobs = preload("res://scripts/ride_passenger_jobs.gd")
const Weather = preload("res://scripts/ride_weather.gd")
const WeatherClock = preload("res://scripts/ride_weather_clock.gd")
const CinemaGrade = preload("res://scripts/ride_cinema_grade.gd")
const Preferences = preload("res://scripts/ride_preferences.gd")
const ExhaustFx = preload("res://scripts/ride_exhaust_fx.gd")
const Rewind = preload("res://scripts/ride_rewind.gd")
const Slipstream = preload("res://scripts/ride_slipstream.gd")
const VisorFx = preload("res://scripts/ride_visor_fx.gd")
const TunnelFx = preload("res://scripts/ride_tunnel_fx.gd")
const PhotoMode = preload("res://scripts/ride_photo_mode.gd")
const Radio = preload("res://scripts/ride_radio.gd")
const StreetDuel = preload("res://scripts/ride_street_duel.gd")
const StreetLife = preload("res://scripts/ride_street_life.gd")
const CAPE_SAMPLE_STATION := 52.0
const CAPE_WET_STATION := 115.0
const CAPE_NIGHT_STATION := 63.0
const CAPE_DISPLAY_PAINT := "#bd8139"
const REVERSE_LIMIT_KPH := 5.0
const REVERSE_ENGAGE_KPH := 1.5
const FPV_MODES := ["地平线稳态", "真实压弯", "水平锁定"]
const FPV_ROLL_SCALES := [0.24, 0.48, 0.0]
const FPV_SPRING_RATE := 14.0
var SPAWN: Vector3 = Vector3.ZERO
var spawn_yaw: float = -.18
var collision_response = CollisionResponse.new()
var _island_ground_body := RID()
var _ignore_island_ground := false

var world: Node3D
var bike_index: int = 0
var profile: Dictionary = Profiles.ALL[0]
var ground_surface: String = "铺装路面"
var _resume_riding_frame := 0
var _reverse_armed := false
var _reversing := false
var _reverse_speed_kph := 0.0
var _brake_lamp := 0.0
var _brake_lamp_pressed := false
var surface_clock: float = 0.0
var model = Model.new()
var motion = Motion.new()
var stunt := Stunts.new()
var dynamics := Dynamics.new()
var mirrors: Node
var bike: CharacterBody3D
var visual: Node3D
var rider: Rider
var passenger: Rider
var camera: Camera3D
var _chase_offset := 0.0
var _chase_velocity := 0.0
var fpv_mode := 0
var _fpv_g_offset: Vector3 = Vector3.ZERO
var _fpv_g_vel: Vector3 = Vector3.ZERO
var _fpv_fov_kick: float = 0.0
var hud: Control
var engine_audio: AudioStreamPlayer
var surface_audio: Node
var tire_tracks: TireTracks
var third_person: bool = false
var paused: bool = false
var sound_enabled: bool = true
var _audio_suspended := false
var testing: bool = false
var test_controls: Dictionary = {}
var device_id: int = -1
var device_was_present: bool = false
var last_focus: bool = true
var keys: Dictionary = {}
var queued: Dictionary = {}
var total_distance: float = 0.0
var controls: Dictionary = {"throttle": 0.0, "front": 0.0, "rear": 0.0, "clutch": 0.0, "steer": 0.0}
var refresh_time: float = 0.0
var rumble_time: float = 0.0
var notice_seconds: float = 7.0
var notice_text: String = "海岸公路 · 外侧护栏可滑碰 · 西侧支路可越野"
var capture_path: String = ""
var capture_elapsed: float = 0.0
var capture_done: bool = false
var smoke_test: bool = false
var mute_button: Button
var ride_event := Events.new()
var speed_traps := SpeedTraps.new()
var ghost: Ghost
var ghost_enabled := true
var coast_tour := Tour.new()
var town := Town.new()
var navigation := Navigation.new()
var economy := Economy.new()
var skill_chain := SkillChain.new()
var passenger_jobs := PassengerJobs.new()
var rerun_offer: Dictionary = {}
var _garage_entry: Dictionary = {}
var workshop_change: Dictionary = {}
var _flow_lean_time := 0.0
var _flow_direction := 0.0
var _flow_cooldown := 0.0
var _flow_dirty_time := 0.0
var _flow_corner_awarded := false
var _receipt_seconds := 0.0
var _workshop_hint := ""
var weather := Weather.new()
var weather_clock := WeatherClock.new()
var cinema_grade := CinemaGrade.new()
var preferences_path := Preferences.PATH
var exhaust_fx: ExhaustFx
var rewind := Rewind.new()
var slipstream := Slipstream.new()
var visor_fx: VisorFx
var tunnel_fx: TunnelFx
var photo_mode: PhotoMode
var radio: Radio
var street_duel: StreetDuel
var _last_duel_settled := 0
var street_life: StreetLife
var _slipstream_strength := 0.0
var _slipstream_active := false
var _tunnel_cover := false
var _rewind_active := false
var _rumble_clock := 0.0
var traffic_limit := 0
var traffic_light := ""
var _traffic_scan := 0.0
var atlas: Atlas
var garage: Garage
var _overlay_active := false
var _neutral_after_menu := false
var _audition: EngineSound
var _audition_profile: Dictionary = {}
var _audition_loaded: Dictionary = {}
var _audition_throttle := 0.0
var _audition_rpm := EngineSound.IDLE_RPM

var legacy_world := false
var monterey_light_index := 0

func _ready() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	legacy_world = legacy_world or args.has("--legacy-world")
	testing = testing or args.has("--testing")
	economy.load_career("" if testing else Economy.SAVE_PATH)
	if not testing:
		_load_garage_selection()
	for arg: String in args:
		if arg.begins_with("--bike="):
			var requested := clampi(int(arg.trim_prefix("--bike=")), 0, Profiles.ALL.size()-1)
			if testing or economy.owns(Profiles.ALL[requested]):
				bike_index = requested
				profile = economy.effective_profile(Profiles.ALL[bike_index])
	smoke_test = args.has("--ride-smoke")
	for arg: String in args:
		if arg.begins_with("--ride-capture="):
			capture_path = arg.trim_prefix("--ride-capture=")
	get_window().title = "Coast Ride · 五城公路" if legacy_world else "Monterey Ride · 加州罐头厂街"
	if DisplayServer.get_name() != "headless":
		get_viewport().use_taa = true
		get_viewport().mesh_lod_threshold = 2.0
		get_window().min_size = Vector2i(1100, 700)
		get_window().size = Vector2i(1280, 800)
	get_window().content_scale_size = Vector2i(1440, 900)
	get_window().content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	for action: StringName in InputMap.get_actions():
		if String(action).begins_with("ui_"):
			for event: InputEvent in InputMap.action_get_events(action):
				if event is InputEventJoypadMotion or event is InputEventJoypadButton:
					InputMap.action_erase_event(action, event)
	_load_calibration()
	model.set_assistance(true)
	model.layout = 0
	model.rear_enabled = true
	model.configure(profile)
	motion.configure(profile)
	world = Yard.new() if legacy_world else Monterey.new()
	add_child(world)
	if legacy_world:
		SPAWN = Vector3(world.Layout.road_point(asin(80.0/555.0)).x-2.8,world.Layout.road_height(80)+.12,80)
		var path_direction: Vector3 = world.Layout.road_point(asin(79.0/555.0))-world.Layout.road_point(asin(80.0/555.0))
		spawn_yaw = atan2(-path_direction.x,-path_direction.z)
		_island_ground_body = world.terrain.collision.get_rid()
	else:
		var start: Transform3D = world.get_spawn_transform()
		SPAWN = start.origin
		spawn_yaw = world.spawn_yaw
	bike = CharacterBody3D.new()
	bike.name = "Motorcycle"
	bike.collision_layer = 2
	bike.collision_mask = 1
	bike.floor_snap_length = 0.65
	var collider: CollisionShape3D = CollisionShape3D.new()
	var shape := ConvexPolygonShape3D.new()
	var corners := PackedVector3Array()
	# Bevel the lower ends so a shallow terrain seam can't catch a square corner.
	for side: float in [-1.0,1.0]:
		for end: float in [-1.0,1.0]:
			corners.append(Vector3(side*.275,-.60,end*.69))
			corners.append(Vector3(side*.275,-.44,end*.875))
			corners.append(Vector3(side*.275,.60,end*.875))
	shape.points = corners
	collider.shape = shape
	# The road sits about 16 cm above the sculpted ground underneath.
	# Keep the visual wheels near the asphalt while using continuous terrain.
	collider.position.y = 0.44
	bike.add_child(collider)
	add_child(bike)
	# Terrain3D already supplies continuous ground beneath the road. The road
	# generator's overlapping mesh edges otherwise trap the chassis at the shoulder.
	for road_body: Node in get_tree().get_nodes_in_group("road") if legacy_world else []:
		if road_body is PhysicsBody3D:
			bike.add_collision_exception_with(road_body)
			road_body.set_meta("loose_tire_surface", 0)
	visual = Visual.new()
	visual.profile = profile
	bike.add_child(visual)
	model.tire_radius = visual.rear_tire.y
	_build_rider()
	_attach_exhaust_fx()
	camera = Camera3D.new()
	camera.near = 0.045
	camera.far = 2600.0
	camera.fov = 76.0
	camera.current = true
	add_child(camera)
	add_child(ride_event)
	if legacy_world:
		world.terrain.set_camera(camera)
		ride_event.setup(world, SPAWN, testing)
	add_child(weather)
	weather.setup(world, camera)
	if DisplayServer.get_name() != "headless":
		tire_tracks = TireTracks.new()
		add_child(tire_tracks)
	weather_clock.setup(world, weather, bike, Mirrors.BIKE_LAYER)
	var environment: Environment = weather_clock._environment
	if environment != null and environment.sky != null:
		cinema_grade.bind_sky(environment.sky.sky_material as ShaderMaterial)
	cinema_grade.setup(self)
	weather_clock.running = not testing
	if not legacy_world:
		select_monterey_light(0)
	for arg: String in args:
		if legacy_world and arg.begins_with("--weather="):
			weather_clock.set_mode(arg.trim_prefix("--weather="),0.0)
		elif legacy_world and arg.begins_with("--hour=") and arg.trim_prefix("--hour=").is_valid_float():
			weather_clock.set_hour(float(arg.trim_prefix("--hour=")))
	if DisplayServer.get_name() != "headless":
		mirrors = Mirrors.new()
		mirrors.enabled = not args.has("--no-mirrors")
		mirrors.compact_scene = not legacy_world
		add_child(mirrors)
		mirrors.bind_bike(visual, bike)
	add_child(speed_traps)
	if legacy_world:
		speed_traps.setup(world, ride_event)
		coast_tour.setup(world, testing)
	else:
		coast_tour.road_map.build(world.routes)
	navigation.road_map = coast_tour.road_map
	add_child(passenger_jobs)
	passenger_jobs.setup(_passenger_terminals(), economy, navigation, not legacy_world)
	add_child(town)
	if legacy_world:
		town.setup(world, coast_tour)
		if not testing:
			ride_event.selection = Events.TOUR
	var layer: CanvasLayer = CanvasLayer.new()
	layer.layer = 5
	add_child(layer)
	hud = Hud.new()
	layer.add_child(hud)
	hud.ride_event = ride_event
	hud.speed_traps = speed_traps
	hud.coast_tour = coast_tour
	hud.town = town
	if legacy_world:
		hud.set_map(world.routes, world.mainland.outline, world.mainland.east.outline,
			world.mainland.inland.river, world.mainland.north.PONDS)
	else:
		hud.set_monterey_map(world.routes, world.land_polygons, passenger_jobs.terminals)
	hud.add_event_actions(cycle_event, activate_or_interact, retry_trial, toggle_ghost)
	hud.add_career_actions(cycle_passenger_offer, start_workshop_navigation)
	if legacy_world:
		hud.add_tour_actions(next_tour_stop, claim_roadbook_reward)
		hud.add_supply_actions(ride_event.cycle_supply_route)
	hud.add_action("View / M 地图", open_atlas)
	hud.add_action("B / Tab 车库", open_garage)
	hud.add_action("F6 城区" if legacy_world else "F6 罐头厂街", visit_city)
	hud.add_action("F7 风格" if legacy_world else "F7 昼 / 昏 / 夜", cycle_cinema_style)
	hud.add_action("Y / V 视角", toggle_camera)
	hud.add_action("X / R 复位", reset_bike)
	mute_button = hud.add_action("F10 声音：开", toggle_sound)
	atlas = Atlas.new()
	layer.add_child(atlas)
	atlas.setup(world, coast_tour, town, ride_event, speed_traps, navigation, passenger_jobs.terminals)
	atlas.station_preview = _station_preview
	atlas.requested_close.connect(close_overlay)
	atlas.requested_route.connect(_set_atlas_route)
	atlas.requested_fast_travel.connect(_fast_travel_to)
	atlas.requested_trip.connect(_set_atlas_trip)
	atlas.requested_clear.connect(_clear_atlas_route)
	atlas.requested_weather.connect(cycle_weather)
	garage = Garage.new()
	garage.economy = economy
	layer.add_child(garage)
	garage.requested_close.connect(close_overlay)
	garage.requested_equip.connect(_equip_from_garage)
	garage.requested_purchase.connect(_buy_bike)
	garage.requested_paint.connect(_paint_bike)
	garage.requested_upgrade.connect(_upgrade_bike)
	garage.requested_custom_style.connect(_apply_custom_style)
	garage.requested_tune.connect(_apply_tune)
	garage.requested_test_route.connect(start_workshop_navigation)
	garage.requested_redeem.connect(_redeem_code)
	garage.preview_profile_changed.connect(_select_audition)
	garage.preview_throttle_changed.connect(_set_audition_throttle)
	if not testing:
		engine_audio = EngineSound.new()
		add_child(engine_audio)
		engine_audio.configure(profile)
		surface_audio = SurfaceAudio.new()
		add_child(surface_audio)
	weather.set_sound_enabled(sound_enabled and not testing)
	visor_fx = VisorFx.new()
	add_child(visor_fx)
	tunnel_fx = TunnelFx.new()
	add_child(tunnel_fx)
	if not testing:
		tunnel_fx.bind_reverb(&"Master")
	photo_mode = PhotoMode.new()
	add_child(photo_mode)
	photo_mode.setup(camera, cinema_grade, get_viewport())
	radio = Radio.new()
	add_child(radio)
	radio.set_muted(not sound_enabled or testing)
	street_duel = StreetDuel.new()
	add_child(street_duel)
	street_duel.setup(world)
	street_duel.set_sound_enabled(sound_enabled and not testing)
	street_life = StreetLife.new()
	add_child(street_life)
	street_life.setup(world)
	street_life.set_sound_enabled(sound_enabled and not testing)
	_sync_audio_state(_can_ride())
	_refresh_controller()
	reset_bike()
	for arg: String in args:
		if arg.begins_with("--start-city="):
			_start_in_region(arg.trim_prefix("--start-city="))
		elif arg.begins_with("--start-harbor-sample="):
			_start_harbor_sample(arg.trim_prefix("--start-harbor-sample="))
		elif arg == "--start-practice" and legacy_world:
			_start_at_practice_pad()
	if args.has("--cape-display-paint") and profile.id == "street" \
			and String(profile.get("custom_paint", "")).is_empty():
		visual.set_paint(CAPE_DISPLAY_PAINT)
	if args.has("--third-person"):
		toggle_camera()
	_update_camera(1.0, true)

func _load_calibration() -> void:
	var saved := Preferences.read(preferences_path)
	fpv_mode = Preferences.fpv_mode(saved, FPV_MODES.size())
	var style := cinema_grade.resolve(saved.get("cinema_style", "imax"))
	cinema_grade.select(maxi(0, style))
	weather_clock.set_cinema_bias(CinemaGrade.LIGHTING[cinema_grade.index])
	weather.aurora_floor = 1.25 if cinema_grade.index == CinemaGrade.AURORA else 0.0
	model.steer_deadzone = clampf(float(saved.get("steer_deadzone", 0.08)), 0.0, 0.3)
	model.rear_deadzone = clampf(float(saved.get("rear_deadzone", 0.15)), 0.0, 0.35)
	if saved.get("centers", []).size() == 6:
		model.centers.assign(saved.centers)

func _refresh_controller() -> void:
	if testing:
		return
	var devices: Array[int] = Input.get_connected_joypads()
	device_id = devices[0] if not devices.is_empty() else -1
	if device_was_present and device_id < 0:
		paused = true
		_stop_rumble()
		_notify("手柄已断开 · 已暂停，连接后按 Start 继续")
	device_was_present = device_id >= 0

func _input(event: InputEvent) -> void:
	if not testing and not get_window().has_focus():
		return
	if photo_mode != null and photo_mode.is_active():
		var was_active := true
		if photo_mode.handle_input(event):
			get_viewport().set_input_as_handled()
		if was_active and not photo_mode.is_active():
			_on_photo_mode_changed(false)
		return
	if _overlay_active:
		if event is InputEventKey and event.pressed and not event.echo \
				and (event.physical_keycode == KEY_F10 or event.keycode == KEY_F10):
			toggle_sound()
			get_viewport().set_input_as_handled()
			return
		if event is InputEventJoypadMotion or event is InputEventJoypadButton:
			if event.device != device_id:
				get_viewport().set_input_as_handled()
				return
		if atlas.visible and (event is InputEventKey or event is InputEventJoypadMotion or event is InputEventJoypadButton):
			atlas.handle_input(event)
			get_viewport().set_input_as_handled()
		elif garage.visible and garage.handle_input(event):
			get_viewport().set_input_as_handled()
		return
	if event is InputEventKey:
		var key: Key = event.physical_keycode if event.physical_keycode != KEY_NONE else event.keycode
		keys[key] = event.pressed
		if event.pressed and not event.echo:
			if key == KEY_F7:
				cycle_cinema_style(-1 if event.shift_pressed else 1)
				get_viewport().set_input_as_handled()
				return
			if key == KEY_F12:
				cycle_fpv_mode()
				get_viewport().set_input_as_handled()
				return
			if key == KEY_P:
				toggle_photo_mode()
				get_viewport().set_input_as_handled()
				return
			if key == KEY_N:
				cycle_radio()
				get_viewport().set_input_as_handled()
				return
			if key == KEY_H:
				honk_or_challenge()
				get_viewport().set_input_as_handled()
				return
			var action: String = {KEY_E: "up", KEY_Q: "down", KEY_V: "camera", KEY_R: "reset", KEY_ESCAPE: "pause", KEY_M: "atlas", KEY_F10: "sound", KEY_TAB: "garage", KEY_F9: "ghost", KEY_F8: "retry", KEY_F11: "workshop_route", KEY_F3: "mirrors", KEY_F6: "city", KEY_F5: "event", KEY_F4: "next_event", KEY_F2: "weather"}.get(key, "")
			if key == KEY_F4 and event.shift_pressed:
				action = "prev_event"
			if not action.is_empty():
				queued[action] = true
	elif event is InputEventJoypadButton and event.device == device_id and event.pressed:
		var action: String = {JOY_BUTTON_RIGHT_SHOULDER: "up", JOY_BUTTON_LEFT_SHOULDER: "down", JOY_BUTTON_Y: "camera", JOY_BUTTON_X: "reset", JOY_BUTTON_START: "pause", JOY_BUTTON_B: "garage", JOY_BUTTON_BACK: "atlas", JOY_BUTTON_A: "event", JOY_BUTTON_DPAD_LEFT: "prev_event", JOY_BUTTON_DPAD_RIGHT: "next_event", JOY_BUTTON_DPAD_DOWN: "retry", JOY_BUTTON_DPAD_UP: "ghost"}.get(event.button_index, "")
		if not action.is_empty():
			queued[action] = true

func _key(code: Key) -> bool:
	return bool(keys.get(code, false)) or Input.is_physical_key_pressed(code)

func _read_controls() -> Dictionary:
	var raw: Array = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
	if device_id >= 0:
		for axis: int in range(6):
			raw[axis] = Input.get_joy_axis(device_id, axis as JoyAxis)
	var result: Dictionary = model.process_axes(raw)
	var keyboard_steer: float = float(_key(KEY_D) or _key(KEY_RIGHT)) - float(_key(KEY_A) or _key(KEY_LEFT))
	if keyboard_steer != 0.0:
		result.steer = keyboard_steer
	result.throttle = maxf(result.throttle, float(_key(KEY_W) or _key(KEY_UP)))
	result.front = maxf(result.front, float(_key(KEY_S)))
	result.rear = maxf(result.rear, float(_key(KEY_SPACE) or _key(KEY_DOWN)))
	result.clutch = maxf(result.clutch, float(_key(KEY_C)))
	result.wheelie = _key(KEY_G) or (device_id >= 0 and Input.is_joy_button_pressed(device_id, JOY_BUTTON_RIGHT_STICK))
	result.reverse = _key(KEY_Z) or (device_id >= 0 and Input.is_joy_button_pressed(device_id, JOY_BUTTON_LEFT_STICK))
	return result

func _step_reverse(delta: float) -> void:
	var held := bool(controls.get("reverse", false))
	var grounded := bike.is_on_floor()
	if not held:
		_reverse_armed = true
	elif not grounded or controls.throttle > .03 or model.speed_kph > REVERSE_ENGAGE_KPH:
		# Require a fresh press after an attempt while riding or applying throttle.
		_reverse_armed = false
	var requested := held and _reverse_armed
	if not _reversing and requested:
		_reversing = true
		model.speed_kph = 0.0
		collision_response.reset()
	if not _reversing:
		return
	var pushing := requested and maxf(controls.front, controls.rear) <= .02
	var deceleration := 14.0 + 16.0 * float(controls.front) + 9.0 * float(controls.rear)
	_reverse_speed_kph = move_toward(_reverse_speed_kph, REVERSE_LIMIT_KPH if pushing else 0.0,
		delta * (7.5 if pushing else deceleration))
	_reversing = requested or _reverse_speed_kph > 0.0

func _cancel_reverse() -> void:
	if _reversing:
		bike.velocity.x = 0.0
		bike.velocity.z = 0.0
	_reversing = false
	_reverse_speed_kph = 0.0
	_reverse_armed = false

func _signed_speed_kph() -> float:
	return -_reverse_speed_kph if _reversing else model.speed_kph

func _physics_process(delta: float) -> void:
	refresh_time += delta
	if refresh_time > 0.5:
		refresh_time = 0.0
		_refresh_controller()
	if queued.has("atlas"):
		open_atlas()
	elif queued.has("garage"):
		open_garage()
	if _overlay_active:
		queued.clear()
		keys.clear()
		return
	if queued.has("city"):
		visit_city()
	if queued.has("camera"):
		toggle_camera()
	if queued.has("reset"):
		reset_bike()
	if queued.has("sound"):
		toggle_sound()
	if queued.has("weather"):
		cycle_weather()
	if queued.has("mirrors") and mirrors != null:
		mirrors.enabled = not mirrors.enabled
		_notify("后视镜画面 · 开" if mirrors.enabled else "后视镜画面 · 关")
	if queued.has("pause"):
		paused = not paused
	if queued.has("prev_event"):
		cycle_event(-1)
	if queued.has("next_event"):
		cycle_event(1)
	if queued.has("event"):
		activate_or_interact()
	if queued.has("retry"):
		if not rerun_offer.is_empty() and not ride_event.active and passenger_jobs.trip.is_empty():
			retry_trial()
		elif ride_event.is_tour():
			claim_roadbook_reward()
		else:
			retry_trial()
	if queued.has("workshop_route"):
		start_workshop_navigation()
	if queued.has("ghost") and not cycle_passenger_offer():
		if ride_event.is_tour():
			next_tour_stop()
		elif ride_event.selection == Events.SUPPLY:
			ride_event.cycle_supply_route()
		else:
			toggle_ghost()
	var can_ride := _can_ride()
	_sync_audio_state(can_ride)
	if Engine.get_physics_frames() < _resume_riding_frame:
		queued.clear()
		_update_hud()
		return
	if not can_ride:
		_flow_lean_time = 0.0
		queued.clear()
		keys.clear()
		_cancel_reverse()
		coast_tour.clear_hold()
		last_focus = false
		_stop_rumble()
		_update_hud()
		return
	if _step_rewind_control(delta):
		queued.clear()
		_update_hud()
		return
	controls = test_controls.duplicate() if testing and not test_controls.is_empty() else _read_controls()
	_brake_lamp_pressed = maxf(controls.front, controls.rear) > (.022 if _brake_lamp_pressed else .041)
	var buttons: Dictionary = {"up": _key(KEY_E), "down": _key(KEY_Q)}
	if not testing and device_id >= 0:
		buttons.up = buttons.up or Input.is_joy_button_pressed(device_id, JOY_BUTTON_RIGHT_SHOULDER)
		buttons.down = buttons.down or Input.is_joy_button_pressed(device_id, JOY_BUTTON_LEFT_SHOULDER)
	if _neutral_after_menu:
		var settled: bool = controls.throttle < .03 and absf(controls.steer) < .02 and controls.clutch < .03 \
			and not buttons.up and not buttons.down and not controls.get("wheelie", false) and not controls.get("reverse", false)
		_neutral_after_menu = not settled
		if not settled:
			controls.throttle = 0.0
			controls.steer = 0.0
			controls.clutch = 0.0
			controls.wheelie = false
			controls.reverse = false
			buttons = {"up": false, "down": false}
		queued.erase("up")
		queued.erase("down")
	if not last_focus:
		model.suppress_current_buttons(buttons)
		queued.clear()
	last_focus = true
	var speed_at_start: float = _signed_speed_kph()
	_step_reverse(delta)
	for action: String in ["up", "down"]:
		if queued.has(action):
			buttons[action] = true
			model.previous_buttons[action] = false
	queued.clear()
	var before: int = model.gear
	model.consume_buttons(buttons, controls, delta)
	surface_clock += delta
	if surface_clock >= 0.10:
		surface_clock = 0.0
		ground_surface = "特技场 / 铺装" if legacy_world and Stunts.contains(bike.position) else world.surface_at(bike.position)
	var loose_route: bool = ground_surface in ["林间土路", "草地 / 越野", Inland.QUARRY_SURFACE, North.CAPE_SURFACE, East.GRAVEL, "砂石路肩", "海岸草坡"]
	var front_loose: bool = loose_route if dynamics.front_contact.loose < 0 else dynamics.front_contact.loose == 1
	var rear_loose: bool = loose_route if dynamics.rear_contact.loose < 0 else dynamics.rear_contact.loose == 1
	var offroad := front_loose or rear_loose
	var at_stunt_pad := legacy_world and Stunts.contains(bike.position)
	var dirt_ability: float = profile.dirt
	var loose_fraction := (float(front_loose) + float(rear_loose)) * .5
	var surface_state := weather.surface_state
	model.surface_drag = (43.0 + (1.0 - dirt_ability) * 100.0) * loose_fraction \
		+ Dynamics.weather_rolling_drag(surface_state, loose_fraction) \
		+ stunt.rear_scrub * model.vehicle_mass * lerpf(.88, .52, maxf(loose_fraction, surface_state.x * .55))
	var front_grip: float = Dynamics.GRAVITY * lerpf(.47, .88, dirt_ability) if front_loose else profile.grip
	var rear_grip: float = Dynamics.GRAVITY * lerpf(.44, .88, dirt_ability) if rear_loose else profile.grip
	if offroad and profile.get("tire_upgrade", 0.0) > 0.0:
		var trail_bonus := 1.0+float(profile.tire_upgrade)*.028
		if front_loose:
			front_grip *= trail_bonus
		if rear_loose:
			rear_grip *= trail_bonus
	front_grip = Dynamics.weather_grip(front_grip, front_loose, dirt_ability, surface_state)
	rear_grip = Dynamics.weather_grip(rear_grip, rear_loose, dirt_ability, surface_state)
	var effective := controls
	if _reversing:
		effective = controls.duplicate()
		effective.throttle = 0.0
		effective.clutch = 1.0
		dynamics.limited = false
	else:
		effective = dynamics.braking_input(controls, motion.lean, front_grip,
			rear_grip * lerpf(1.0, .78, stunt.rear_scrub), motion.wheelbase,
			model.speed_kph, at_stunt_pad, surface_state)
	var balancing_at_rest: bool = model.speed_kph < .28 and absf(dynamics.grade_accel) < .52 and controls.throttle < .015
	model.grade_accel = 0.0 if _reversing or balancing_at_rest else dynamics.grade_accel
	model.rear_drive_limit = dynamics.rear_drive_limit
	model.rear_engine_brake_limit = dynamics.rear_engine_brake_limit
	var slip_info := slipstream.evaluate(delta, bike.position, -bike.basis.z,
		0.0 if _reversing else model.speed_kph, _traffic_slipstream_nodes())
	_slipstream_strength = float(slip_info.get("strength", 0.0))
	if not _slipstream_active and _slipstream_strength >= 0.45:
		_slipstream_active = true
		_show_flow("真空尾流 · 吸力加速")
	elif _slipstream_active and _slipstream_strength < 0.12:
		_slipstream_active = false
	motion.slipstream_boost = float(slip_info.get("boost_ratio", 0.0))
	motion.step_drivetrain(model, delta, effective)
	if _reversing:
		model.speed_kph = 0.0
	if model.gear != before:
		rider.shift_foot(before, model.gear)
		if engine_audio != null and sound_enabled:
			engine_audio.play_shift(before, model.gear, model.rpm)
	passenger_jobs.guide_shift(model.speed_kph, model.gear)
	var turning_capacity := lerpf(front_grip, rear_grip, .4)
	if not _reversing:
		var speed_mps: float = model.speed_kph / 3.6
		var drive: float = model.transmitted_torque * model.gear_ratios[model.gear] * model.final_ratio \
			/ (model.tire_radius * model.vehicle_mass)
		var steering_lock := deg_to_rad(lerpf(27.0, 4.5, smoothstep(0.0, 100.0, model.speed_kph)))
		var corner_request: float = speed_mps * speed_mps * absf(tan(float(controls.steer) * steering_lock)) \
			/ motion.wheelbase
		var corner := lerpf(absf(tan(motion.lean)) * Dynamics.GRAVITY,
			minf(corner_request, rear_grip * 1.18), .75)
		var rear_use := dynamics.rear_utilization(rear_grip, drive, controls.rear, corner)
		var acceleration: float = (model.speed_kph - speed_at_start) / (3.6 * delta) - dynamics.grade_accel
		var unloading := dynamics.front_unload(acceleration, motion.wheelbase)
		turning_capacity = dynamics.corner_capacity(front_grip, rear_grip, effective, drive)
		stunt.step(delta, controls, model.speed_kph, model.gear, bike.is_on_floor() and dynamics.rear_contact.grounded,
			bool(controls.get("wheelie", false)), motion.lift_factor, loose_fraction, dynamics.road_pitch, at_stunt_pad,
			unloading, rear_grip, rear_use, surface_state)
	else:
		stunt.reset()
	var signed_speed := _signed_speed_kph()
	var speed_before := absf(signed_speed)
	var bar_pressure := rider.prepare_turn(delta, controls.steer, motion.steer, speed_before)
	var steering := stunt.control_lean(controls.steer)
	motion.grip = turning_capacity * lerpf(1.0, .77, stunt.rear_scrub)
	var trail_bite := dynamics.trail_bite(controls.front, signed_speed)
	motion.step(delta, steering, signed_speed, trail_bite)
	bike.rotation.y += (motion.yaw_rate - stunt.slip * .79) * delta
	var old_position: Vector3 = bike.position
	var free_ride := not ride_event.active
	world.town_traffic.step(delta, old_position, free_ride)
	_update_regional_context(delta, old_position, free_ride)
	_sync_island_ground(old_position.x)
	# Keep the existing flat-ground sweep and use floor snapping to maintain
	# contact on steep grades. Forcing -1 m/s there cancels low-speed drive.
	var floor_bias := -1.0
	var on_grade := bike.is_on_floor() and absf(bike.get_floor_normal().dot(bike.global_basis.z)) > .10
	bike.floor_constant_speed = on_grade and collision_response.recovery_time <= 0.0
	if on_grade:
		floor_bias = -.08
	var landing_speed := maxf(0.0, -bike.velocity.y)
	var resolved_speed: float = collision_response.move(bike, speed_before, float(controls.steer),
		delta, stunt.slip, _reversing, floor_bias)
	if _reversing:
		_reverse_speed_kph = resolved_speed
	else:
		model.speed_kph = resolved_speed
	var displacement: Vector3 = bike.position - old_position
	var travel := displacement.slide(Vector3.UP)
	total_distance += travel.length()
	ride_event.advance_stunt(delta, bike.position, resolved_speed, travel.length(),
		bike.is_on_floor(), collision_response.last_impact, stunt, sound_enabled and not testing)
	var impacted: bool = not collision_response.last_impact.is_empty()
	if impacted:
		stunt.reset()
		dynamics.reset()
		_notify(collision_response.last_impact)
	else:
		dynamics.step(delta, (_signed_speed_kph()-speed_at_start)/(3.6*delta),
			motion.yaw_rate, resolved_speed, profile.suspension, bike.is_on_floor())
	var out_of_bounds: bool = world.outside_world(bike.position)
	if out_of_bounds:
		var interrupted := ride_event.active
		_cancel_passenger()
		if not interrupted and (not legacy_world or bike.position.x > 466.0):
			var safe: Transform3D = world.mainland.road_recovery(bike.position, -bike.basis.z)
			var direction := -safe.basis.z
			_place_bike(safe.origin, atan2(-direction.x,-direction.z))
			_notify("已回到附近公路")
		else:
			reset_bike()
		if interrupted:
			ride_event.cancel("已驶离陆地 · 可以重跑")
	var ride_speed: float = absf(_signed_speed_kph())
	var chatter := (sin(total_distance * .79) + .32 * sin(total_distance * 1.83)) \
		* (.008 if offroad else .0018) * smoothstep(3.0, 45.0, ride_speed) * (1.0 - .5 * float(profile.suspension))
	var fork := stunt.fork_angle(motion.fork_angle + bar_pressure)
	visual.set_steering_angle(fork)
	dynamics.pose_bike(delta, bike, visual, motion.lean, stunt.pitch, chatter, stunt.pitch_velocity, stunt.preload_amount)
	_update_skill_chain(delta, old_position, ride_speed, landing_speed, impacted or out_of_bounds)
	weather_clock.aim_headlamp(visual.transform)
	dynamics.roll_wheels(visual, Vector3.ZERO if out_of_bounds else displacement, delta,
		model.rear_slip, stunt.rear_scrub, controls.rear)
	if tire_tracks != null:
		var rubber := stunt.rear_scrub if dynamics.rear_contact.grounded and not rear_loose \
			and not out_of_bounds and surface_state.y < .45 else 0.0
		tire_tracks.lay(dynamics.rear_contact.point, dynamics.rear_contact.normal,
			rubber, visual.rear_tire.x * 1.27, surface_state.x)
		tire_tracks.update_puffs(delta, dynamics.rear_contact.point, dynamics.rear_contact.normal, ride_speed,
			dynamics.rear_contact.grounded and not out_of_bounds and surface_state.y < .45, rear_loose,
			stunt.rear_scrub, controls.rear, surface_state.x, weather.rainfall)
	visual.update_dashboard(_signed_speed_kph() / 3.6, model.rpm, -1 if _reversing else model.gear)
	var support := Plane(dynamics.rear_contact.normal, dynamics.rear_contact.point) \
		if dynamics.rear_contact.grounded and not _reversing else Plane()
	rider.pose(delta, ride_speed, model.ecu_throttle, controls.front, motion.lean, stunt.slip, stunt.pitch,
		controls.rear, dynamics.forward_acceleration, stunt.preload_amount, dynamics.landing_travel, support,
		controls.clutch)
	if third_person and passenger != null:
		passenger.rotation.x = clampf(dynamics.dive*.8,-.08,.04)
	var clean_flow: bool = not out_of_bounds and not _reversing and bike.is_on_floor() \
		and collision_response.last_impact.is_empty()
	step_corner_feedback(delta, motion.lean, stunt.slip, clean_flow and not stunt.sliding and ride_speed >= 18.0,
		not collision_response.last_impact.is_empty())
	if not out_of_bounds:
		if free_ride and not _reversing and bike.is_on_floor() and collision_response.last_impact.is_empty():
			var speed_result := speed_traps.cross_line(old_position, bike.position,
				speed_at_start, ride_speed, -bike.basis.z, _record_bike_id())
			if not speed_result.is_empty():
				_notify(speed_result)
				show_speed_feedback(speed_traps.last_silver_or_gold, clean_flow)
		ride_event.advance(delta, old_position, bike.position, ride_speed,
			collision_response.last_impact, speed_before, bike.is_on_floor(), sound_enabled and not testing,
			visual.global_transform, fork, offroad, _reversing)
	_update_camera(delta)
	_update_ghost()
	if tunnel_fx != null:
		var tunnel_state := tunnel_fx.step(delta, get_world_3d(), bike.position, bike.velocity)
		_tunnel_cover = bool(tunnel_state.get("under_cover", false))
	if exhaust_fx != null:
		var slip_ratio := maxf(stunt.rear_scrub, clampf(model.rear_slip * 0.14, 0.0, 1.0))
		exhaust_fx.step(delta, {
			"speed_kph": ride_speed,
			"rpm": model.rpm,
			"max_rpm": float(profile.redline),
			"throttle": controls.throttle,
			"gear": model.gear,
			"slip_ratio": slip_ratio,
			"wetness": maxf(surface_state.x, weather.rainfall * 0.65),
			"on_ground": dynamics.rear_contact.grounded and not out_of_bounds,
			"in_reverse": _reversing,
		})
	if street_duel != null:
		var duel_status := street_duel.step(delta, bike.position, -bike.basis.z, ride_speed,
			free_ride and passenger_jobs.trip.is_empty() and not out_of_bounds)
		_settle_street_duel(duel_status)
	if street_life != null:
		var life_state := street_life.step(delta, bike.position, ride_speed,
			rad_to_deg(stunt.pitch), model.rpm / maxf(float(profile.redline), 1000.0),
			absf(rad_to_deg(stunt.slip)), weather_clock.night_level)
		var cheer := str(life_state.get("cheer_notice", ""))
		if not cheer.is_empty():
			_show_flow(cheer)
	if not out_of_bounds and not _reversing and not ride_event.active and passenger_jobs.trip.is_empty():
		rewind.record(delta, {
			"pos": bike.position,
			"yaw": bike.rotation.y,
			"speed_mps": model.speed_kph / 3.6,
			"gear": model.gear,
			"rpm": model.rpm,
			"lean": motion.lean,
			"pitch": stunt.pitch,
			"distance": total_distance,
		})
	if engine_audio != null:
		engine_audio.update_engine(model.rpm, 0.0 if model.torque_cut else model.ecu_throttle, delta, controls.throttle)
	if surface_audio != null:
		var lateral_use := Dynamics.lateral_utilization(motion.lean, motion.grip)
		var scrub: float = max(smoothstep(.75, 1.04, lateral_use)*.42,
			stunt.rear_scrub, smoothstep(.4, 6.0, model.rear_slip) * .42)
		surface_audio.update_ride(delta, ride_speed, offroad, scrub,
			dynamics.front_contact.grounded or dynamics.rear_contact.grounded, third_person, surface_state.x, weather.rainfall)
		if dynamics.front_touchdown and sound_enabled:
			surface_audio.play_touchdown(dynamics.landing_impact)
	_update_rumble(delta, loose_fraction)
	notice_seconds = maxf(0.0, notice_seconds - delta)
	_receipt_seconds = maxf(0.0, _receipt_seconds - delta)
	var had_reward := coast_tour.reward_earned()
	var stamp := coast_tour.step(delta, bike.position, ride_speed, bike.is_on_floor(), not ride_event.active)
	if stamp >= 0:
		var stop: Dictionary = coast_tour.stops[stamp]
		if not had_reward and coast_tour.reward_earned():
			_notify("集齐岛上五章 · ↓ / F8 领取 $%s" % Economy.money(Economy.TOUR_PAY))
		elif coast_tour.is_complete():
			_notify("岛上和大陆的印章全部集齐")
		else:
			_notify("已盖章 · %s    %d / %d" % [stop.title, coast_tour.stamps.size(), coast_tour.stops.size()])
	if free_ride and not out_of_bounds:
		town.step(delta, bike.position)
		if not passenger_jobs.trip.is_empty():
			_sync_passenger_conditions(offroad)
			passenger_jobs.sample_comfort(delta, dynamics.forward_acceleration, stunt.slip)
		var ran_light: bool = traffic_limit > 0 and world.town_traffic.crossed_red_signal(old_position, bike.position)
		passenger_jobs.update(delta, bike.position, true, ride_speed, traffic_limit,
			collision_response.last_impact, ran_light)
		if passenger_jobs.step_parking_feedback(delta, bike.position, ride_speed, bike.is_on_floor(),
				clean_flow and not ran_light and (passenger_jobs.trip.is_empty() or passenger_jobs.violation.is_empty()) \
				and dynamics.forward_acceleration > -5.0):
			_show_flow("稳健停靠 · 青色泊位")
		if ran_light:
			_notify("闯红灯 · 下个路口请提前减速")
		var navigation_event: int = navigation.destination.get("event_index", -1)
		var workshop_destination: bool = navigation.destination.get("workshop_trial", false)
		var navigation_notice := navigation.step(delta, bike.position, -bike.basis.z, ride_speed, travel.length())
		if not navigation_notice.is_empty():
			if navigation_event >= 0 and not navigation.active():
				ride_event.cycle(navigation_event-ride_event.selection)
				if workshop_destination and rerun_offer.get("navigating", false) and rerun_offer.index == navigation_event:
					rerun_offer.arrived = true
				if coast_tour.active:
					coast_tour.toggle(bike.position)
				navigation_notice += " · A 开始"
			_notify(navigation_notice)
	else:
		passenger_jobs.update(delta, bike.position, false, ride_speed, 0, "", false)
	_update_hud()

func _process(delta: float) -> void:
	var photo_on := photo_mode != null and photo_mode.is_active()
	if photo_on:
		photo_mode.step(delta)
	if _can_ride():
		weather_clock.step(delta)
	cinema_grade.step_sky(delta)
	if DisplayServer.get_name() != "headless" and not _overlay_active and cinema_grade.index != CinemaGrade.CLEAN:
		cinema_grade.step(camera, weather_clock.night_level, weather_clock.cloud_cover(), weather_clock.sun_direction(),
			third_person, weather.rainfall, model.speed_kph, motion.lean, delta)
	if visor_fx != null:
		visor_fx.step(delta, not third_person and not _overlay_active and not photo_on,
			weather.rainfall, absf(_signed_speed_kph()), _tunnel_cover)
	if radio != null:
		radio.step(delta, absf(_signed_speed_kph()))
	var brake_target := float(_brake_lamp_pressed)
	_brake_lamp = move_toward(_brake_lamp, brake_target, delta * (27.0 if _brake_lamp_pressed else 11.0))
	_update_bike_lamps(delta)
	if garage != null and garage.visible:
		_update_audition(delta)
	if mirrors != null and bike != null:
		mirrors.update_view(delta, not third_person and not hud.stopped and not _overlay_active, bike.get_global_transform_interpolated())
	capture_elapsed += delta
	if not capture_done and not capture_path.is_empty() and capture_elapsed > 2.0:
		capture_done = true
		_capture()
	if smoke_test and capture_elapsed > 3.0:
		print("MOTO_YARD_SMOKE_OK " + JSON.stringify({"gear": model.gear, "rpm": model.rpm, "speed_kph": model.speed_kph, "body": str(bike.position), "camera": "third" if third_person else "first", "fps":Engine.get_frames_per_second(), "draw_calls":Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), "triangles":Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME), "user_data": OS.get_user_data_dir()}))
		get_tree().quit()

func _capture() -> void:
	await RenderingServer.frame_post_draw
	var picture: Image = get_viewport().get_texture().get_image()
	picture.save_png(capture_path)

func _update_hud() -> void:
	hud.bike_name = profile.name
	hud.bike_kind = _record_bike_id()
	hud.bike_detail = profile.detail
	hud.redline = profile.redline
	hud.shift_hint = "建议升挡 · RB" if model.rpm > float(profile.peak)*0.91 and model.gear < 6 else ("建议降挡 · LB" if model.gear>1 and model.rpm<2400 and model.speed_kph>10 else "手动选挡 · 自动离合")
	if _reversing:
		hud.shift_hint = "倒车辅助 · 松键停下"
	elif dynamics.grade_accel < -1.75 and model.speed_kph < 9.0:
		if model.gear == 0:
			hud.shift_hint = "上坡起步 · RB 挂一挡"
		elif model.gear > 1:
			hud.shift_hint = "上坡起步 · LB 降到一挡"
		elif model.rear_slip > 1.0:
			hud.shift_hint = "后轮打滑 · 松一点油门"
		else:
			hud.shift_hint = "上坡起步 · 一挡平稳加油"
	hud.ground_surface = ground_surface
	hud.map_position = Vector2(bike.position.x,bike.position.z)
	hud.event_position = bike.position
	hud.ghost_enabled = ghost_enabled
	hud.map_yaw = bike.rotation.y
	hud.region_text = world.region_name(bike.position)
	hud.speed = absf(_signed_speed_kph())
	hud.rpm = model.rpm
	hud.gear = -1 if _reversing else model.gear
	hud.lean = motion.lean
	hud.brake_limited = dynamics.limited
	hud.stunt_pitch = rad_to_deg(stunt.pitch)
	hud.stunt_slip = absf(rad_to_deg(stunt.slip))
	hud.throttle = controls.throttle
	hud.front = controls.front
	hud.rear = controls.rear
	hud.distance_m = total_distance
	hud.status = model.power_state
	hud.camera_text = "第三人称" if third_person else "第一人称"
	hud.device_text = Input.get_joy_name(device_id) if device_id >= 0 else "键盘 W/S · A/D · 空格 · Q/E"
	hud.stopped = paused or (not testing and not get_window().has_focus())
	hud.notice = notice_text if notice_seconds > 0.0 else ""
	hud.navigation = navigation
	hud.wallet_text = "$"+Economy.money(economy.balance)
	hud.skill_chain = skill_chain
	hud.reward_ready = coast_tour.reward_earned() and not economy.has_reward(Economy.TOUR_REWARD_ID)
	hud.reward_claimed = economy.has_reward(Economy.TOUR_REWARD_ID)
	passenger_jobs.weather_text = _weather_road_text()
	if passenger_jobs.trip.is_empty() and passenger_jobs.has_station_prompt(bike.position):
		_sync_passenger_conditions()
	hud.passenger_job = passenger_jobs.prompt(bike.position, hud.speed, bike.is_on_floor()) if not ride_event.active else {}
	hud.career_card = _career_card()
	hud.workshop_route_available = not rerun_offer.is_empty() and not rerun_offer.get("navigating", false) \
		and not ride_event.active and passenger_jobs.trip.is_empty()
	hud.bonus_lost = not passenger_jobs.trip.is_empty() and not passenger_jobs.violation.is_empty()
	hud.traffic_limit = traffic_limit
	hud.traffic_light = traffic_light
	hud.regional_map = traffic_limit > 0 or world.regional.bounds.has_point(hud.map_position)
	hud.clock_text = weather_clock.clock_text()
	hud.weather_mode = weather.mode
	hud.weather_automatic = weather_clock.automatic
	hud.night = weather_clock.street_lamps

func _career_card() -> PackedStringArray:
	if ride_event.active:
		return []
	if not passenger_jobs.trip.is_empty():
		var reason := passenger_jobs.violation
		var contract: String = PassengerJobs.CONTRACT_LABELS[passenger_jobs.trip.contract]
		var streak := " · 安全 %d 连胜" % economy.safe_streak if economy.safe_streak > 0 and reason.is_empty() else ""
		return [contract + streak,
			"安全驾驶 +15%" if reason.is_empty() else "已失去 15% 安全奖金 · " + reason,
			"沿青线出发 · 抵达后停稳结算" if passenger_jobs.guide_stage == 3 \
				and passenger_jobs.trip.contract == "standard" else passenger_jobs.contract_status()]
	if not rerun_offer.is_empty():
		if rerun_offer.get("navigating", false):
			return ["车库试跑", rerun_offer.title,
				"已到试车入口 · A / F5 开始" if rerun_offer.get("arrived", false) else "沿导航前往试车入口"]
		return ["车库试跑 · %s" % ("熟悉路段" if rerun_offer.best > 0 else "附近计时段"),
			rerun_offer.title + "   ↓ / F8 开始", rerun_offer.change]
	if _receipt_seconds > 0 and not passenger_jobs.receipt.is_empty():
		var receipt := passenger_jobs.receipt
		var streak := " · 安全 %d 连胜" % receipt.streak if receipt.streak > 0 else ""
		return ["已送达 %.2f km · 到账 $%s%s" % [receipt.metres / 1000.0, Economy.money(receipt.total), streak],
			"基础 $%d · 安全 $%d · 契约 $%d · 适配 $%d · 连胜 $%d" %
			[receipt.base, receipt.bonus, receipt.contract_bonus, receipt.adaptation, receipt.streak_bonus], _workshop_hint]
	match passenger_jobs.guide_stage:
		1: return ["港区首单 · 起步", "RT / W 给油，RB / E 升至二挡", "已停在青色泊位时，可直接接客或换单"]
		2:
			if hud.passenger_job.get("change_offer", false):
				return ["港区首单 · 选择契约", "A / F5 接客 · ↑ / F9 换契约", "接客后沿青线前往下客点"]
			return ["港区首单 · 找到青色泊位", "驶入载客站的青色泊位，再停稳", "View / M 查看附近载客站"]
	return []

func step_corner_feedback(delta: float, lean: float, slip: float, grounded: bool, impacted: bool) -> void:
	_flow_cooldown = maxf(0.0, _flow_cooldown - delta)
	_flow_dirty_time = 2.5 if impacted else maxf(0.0, _flow_dirty_time - delta)
	if absf(lean) < deg_to_rad(16.0) or signf(lean) != _flow_direction:
		_flow_corner_awarded = false
		_flow_lean_time = 0.0
		_flow_direction = signf(lean)
	if not grounded or _flow_dirty_time > 0.0 or absf(slip) > deg_to_rad(5.0) or absf(lean) < deg_to_rad(22.0):
		_flow_lean_time = 0.0
		return
	if _flow_corner_awarded:
		return
	_flow_lean_time += delta
	if _flow_lean_time >= 1.6 and _show_flow("丝滑压弯 · 轨迹稳定"):
		_flow_corner_awarded = true

func show_speed_feedback(speed: int, clean: bool) -> void:
	if clean and speed > 0 and _flow_dirty_time <= 0.0:
		_show_flow("干净过门 · %d km/h" % speed)

func _show_flow(text: String) -> bool:
	if _flow_cooldown > 0.0:
		return false
	_flow_cooldown = 7.0
	hud.show_flow(text)
	return true

func _weather_road_text() -> String:
	var surface := "积雪" if weather.surface_state.y > .12 else ("湿路" if weather.surface_state.x > .12 else "干路")
	return "%s · %s" % [weather.LABELS[weather.mode], surface]

func _station_preview(id: String) -> String:
	passenger_jobs.weather_text = _weather_road_text()
	return passenger_jobs.station_preview(id)

func _sync_passenger_conditions(loose: bool = false) -> void:
	passenger_jobs.update_conditions(weather.surface_state, weather_clock.street_lamps, profile, loose)

func cycle_passenger_offer() -> bool:
	return _can_ride() and not ride_event.active and passenger_jobs.cycle_offer(
		bike.position, absf(_signed_speed_kph()), bike.is_on_floor())

func _update_camera(delta: float, snap: bool = false) -> void:
	var yaw: float = bike.rotation.y
	var blend := 1.0 if snap else 1.0 - exp(-delta * 3.0)
	var speed_kph := absf(_signed_speed_kph())
	var speed_view := smoothstep(20.0, 155.0, speed_kph)
	var shift_kick := smoothstep(0.0, .14, model.shift_pulse)
	var longitudinal_g := dynamics.forward_acceleration / Dynamics.GRAVITY
	var previous_kick := _fpv_fov_kick
	if snap:
		_chase_offset = 0.0
		_chase_velocity = 0.0
		_reset_fpv_camera()
	if not third_person:
		var offset := Vector3.ZERO
		if not snap:
			var lateral_g := tan(motion.lean)
			var corner := smoothstep(0.0, .72, absf(lateral_g)) * smoothstep(6.0, 33.0, speed_kph)
			var acceleration := smoothstep(0.0, .58, longitudinal_g)
			var braking := smoothstep(0.0, .88, -longitudinal_g)
			var target := Vector3(-signf(lateral_g) * .055 * corner,
				-.010 * corner - .012 * smoothstep(.005, .09, dynamics.landing_travel),
				.048 * acceleration - .040 * braking)
			# 三轴使用同一个临界阻尼解析步进，镜头在低帧率下也能平稳回位。
			var error := _fpv_g_offset - target
			var momentum := _fpv_g_vel + error * FPV_SPRING_RATE
			var damping := exp(-delta * FPV_SPRING_RATE)
			_fpv_g_offset = target + (error + momentum * delta) * damping
			_fpv_g_vel = (_fpv_g_vel - momentum * FPV_SPRING_RATE * delta) * damping
			offset = _fpv_g_offset + Vector3.BACK * (.012 * shift_kick)
			var kick := minf(1.6, acceleration * 1.1 + shift_kick * 1.6) * smoothstep(18.0, 50.0, speed_kph)
			_fpv_fov_kick = lerpf(_fpv_fov_kick, kick, 1.0 - exp(-delta * 22.0))
		camera.global_position = rider.to_global(rider.eye_position()) - Vector3.UP * dynamics.road_heave * .65 \
			+ bike.global_basis * offset
		var target_pitch := rider.cockpit_pitch + dynamics.road_pitch * .86 + stunt.pitch * .70 \
			+ dynamics.dive * .45 - dynamics.landing_travel * .46 - shift_kick * .009
		camera.rotation = Vector3(lerp_angle(camera.rotation.x, target_pitch, 1.0 if snap else 1.0 - exp(-delta * 10.0)),
			yaw + rider.gaze_yaw(dynamics.look_yaw) + stunt.slip * .53, motion.lean * FPV_ROLL_SCALES[fpv_mode])
		var base_fov := lerpf(74.0, 85.0, smoothstep(18.0, 165.0, speed_kph))
		camera.fov = base_fov if snap else \
			lerpf(camera.fov - previous_kick, base_fov, blend) + _fpv_fov_kick
	else:
		var aim: Vector3 = visual.global_position + Vector3.UP * 1.09
		var offset: float = -smoothstep(.06, .5, stunt.pitch) * .59 + stunt.slip * .68 + motion.lean * .12
		var shoulder: float = .31-motion.lean*.40
		var target_offset := .28 * smoothstep(0.0, .55, longitudinal_g) \
			- .20 * smoothstep(0.0, .8, -longitudinal_g)
		# 临界阻尼的解析步进，保证低帧率下也能平稳回位。
		var error := _chase_offset - target_offset
		var momentum := _chase_velocity + error * 10.0
		var damping := exp(-delta * 10.0)
		if not snap:
			_chase_offset = target_offset + (error + momentum * delta) * damping
			_chase_velocity = (_chase_velocity - momentum * 10.0 * delta) * damping
		var tail := Vector3(shoulder, lerpf(2.22,2.65,speed_view),
			lerpf(4.35,5.9,speed_view) + clampf(_chase_offset, -.20, .28) + shift_kick * .085)
		var desired: Vector3 = visual.global_position + Basis(Vector3.UP, yaw+offset)*tail
		var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(aim, desired, 1)
		var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
		if not hit.is_empty():
			desired = hit.position + hit.normal * 0.2
		camera.position = desired if snap else camera.position.lerp(desired, 1.0 - exp(-delta * 8.0))
		var apex := clampf(dynamics.look_yaw * .9 + motion.lean * .22, -.23, .23) \
			* smoothstep(12.0, 42.0, speed_kph)
		var look_forward := (-bike.global_basis.z).rotated(Vector3.UP, apex)
		camera.look_at(aim + look_forward * lerpf(1.37, 3.10, speed_view), Vector3.UP)
		camera.fov = lerpf(camera.fov, lerpf(61.0,68.0,speed_view), blend)
	if snap:
		camera.reset_physics_interpolation()

func _reset_fpv_camera() -> void:
	_fpv_g_offset = Vector3.ZERO
	_fpv_g_vel = Vector3.ZERO
	_fpv_fov_kick = 0.0

func _build_rider() -> void:
	visual.install_ride_cockpit()
	rider = Rider.new()
	visual.add_child(rider)
	rider.setup(visual, profile)
	rider.set_camera_view(third_person)

func _update_bike_lamps(delta := 0.0) -> void:
	visual.set_lights(weather_clock.night_level, _brake_lamp)
	visual.update_windscreen(weather.rainfall, weather.surface_state.x, model.speed_kph / 3.6, delta)

func reset_bike() -> void:
	ride_event.cancel()
	town.cancel()
	_cancel_passenger()
	_place_bike(SPAWN, spawn_yaw)
	if not legacy_world:
		_notify("罐头厂街 · M 开地图 · 找青色载客站 · Y 切换视角")
		return
	_notify("沿海岸往北 · 城区路口右转上桥去大陆" if ride_event.is_tour() else
		"海岸出发 · A / F5 开始挑战 · Y 切换视角")

func _place_bike(at: Vector3, yaw: float) -> void:
	rewind.clear()
	_rewind_active = false
	_slipstream_strength = 0.0
	_slipstream_active = false
	motion.slipstream_boost = 0.0
	_flow_lean_time = 0.0
	_flow_corner_awarded = false
	skill_chain.break_chain()
	passenger_jobs.reset_parking_feedback()
	coast_tour.clear_hold()
	_cancel_reverse()
	if ghost != null:
		ghost.hide()
	if hud != null:
		hud.ghost_map_visible = false
	model.reset_drivetrain()
	model.prepare_assisted_start()
	motion.reset()
	stunt.reset()
	dynamics.reset()
	collision_response.reset()
	_brake_lamp = 0.0
	_brake_lamp_pressed = false
	_update_bike_lamps()
	if tire_tracks != null:
		tire_tracks.break_trail()
		tire_tracks.clear_puffs()
	if engine_audio != null:
		engine_audio.reset_transients()
	bike.position = at
	_sync_island_ground(at.x)
	world.regional.update_streaming(at)
	bike.rotation = Vector3(0,yaw,0)
	bike.velocity = Vector3.ZERO
	# Give the physics server a full step to flush the new pose before sweeping.
	_resume_riding_frame = Engine.get_physics_frames()+2
	visual.rotation = Vector3.ZERO
	visual.position = Vector3.ZERO
	visual.set_steering_angle(0.0)
	weather_clock.aim_headlamp(visual.transform)
	rider.reset_pose()
	visual.set_suspension(0.0, 0.0)
	bike.reset_physics_interpolation()
	_traffic_scan = 0.0
	queued.clear()
	surface_clock = .1
	for prop: Node in get_tree().get_nodes_in_group("small_obstacle"):
		bike.remove_collision_exception_with(prop)
		prop.restore()
	if camera != null:
		_update_camera(1.0, true)
	else:
		_reset_fpv_camera()
	navigation.refresh(at)

func _sync_island_ground(x: float) -> void:
	if not legacy_world:
		return
	# The bridge already supports the bike here and the island heightmap has
	# ended. Exclude only its body from mainland chassis sweeps. After a long
	# teleport GodotPhysics can otherwise report invalid heightmap normals.
	var ignore := x >= Yard.Mainland.GRID_ORIGIN.x
	if ignore == _ignore_island_ground or not _island_ground_body.is_valid():
		return
	_ignore_island_ground = ignore
	if ignore:
		PhysicsServer3D.body_add_collision_exception(bike.get_rid(), _island_ground_body)
	else:
		PhysicsServer3D.body_remove_collision_exception(bike.get_rid(), _island_ground_body)

func visit_city() -> void:
	if not passenger_jobs.trip.is_empty():
		_notify("请先送达乘客，再使用城区快捷入口")
		return
	ride_event.cancel()
	town.cancel()
	if not legacy_world:
		reset_bike()
		return
	_place_bike(Vector3(380,world.height_at(380,-140)+.12,-140), PI*.5)
	_notify("海滨城区 · 中心十字路口向南进练习场")

func activate_or_interact() -> void:
	if not _can_ride():
		return
	if not ride_event.active and (not passenger_jobs.trip.is_empty() \
			or not passenger_jobs.nearest_terminal(bike.position).is_empty()):
		var completed := economy.trips_completed
		_sync_passenger_conditions()
		var message := passenger_jobs.interact(bike.position, absf(_signed_speed_kph()), bike.is_on_floor())
		if not message.is_empty():
			_sync_passenger()
			if economy.trips_completed > completed:
				_receipt_seconds = 16.0
				_workshop_hint = "停稳按 B / Tab 进车库换车"
				for key: String in Economy.UPGRADES:
					var cost := economy.upgrade_cost(profile, key)
					if cost > 0 and cost <= economy.balance:
						_workshop_hint = "停稳按 B / Tab 进车库 · 换胎 / 制动 / 引擎"
						break
			if not passenger_jobs.trip.is_empty():
				rerun_offer = {}
				if coast_tour.active:
					coast_tour.toggle(bike.position)
				town.cancel()
			_notify(message)
			return
		if not passenger_jobs.trip.is_empty():
			return
	var site := town.nearest(bike.position) if not ride_event.active else -1
	if site < 0:
		activate_event()
		return
	_notify(town.interact(site, bike.position, absf(_signed_speed_kph()), bike.is_on_floor(),
		open_garage, _show_city_view))
	if town.target >= 0 and coast_tour.active:
		coast_tour.toggle(bike.position)

func _show_city_view() -> void:
	if not third_person:
		toggle_camera()

func cycle_event(direction: int) -> void:
	ride_event.cycle(direction)
	if not ride_event.is_tour() and coast_tour.active:
		coast_tour.toggle(bike.position)

func activate_event() -> void:
	if ride_event.courses.is_empty():
		return
	if paused:
		return
	if not ride_event.active and rerun_offer.get("arrived", false) and rerun_offer.index == ride_event.selection:
		retry_trial()
		return
	if ride_event.is_tour():
		coast_tour.toggle(bike.position)
		notice_seconds = 0.0
		return
	if ride_event.active:
		ride_event.cancel()
		_update_ghost()
		_notify("已退出挑战 · 可继续自由骑行")
		return
	_start_event()

func next_tour_stop() -> void:
	if ride_event.is_tour() and not paused:
		coast_tour.next_stop(bike.position)

func claim_roadbook_reward() -> void:
	if not coast_tour.reward_earned():
		_notify("先集齐环岛的五枚路书章")
	elif economy.has_reward(Economy.TOUR_REWARD_ID):
		_notify("这份路书奖金已领取")
	elif economy.claim_roadbook():
		_notify("路书奖金到账 · +$%s" % Economy.money(Economy.TOUR_PAY))
	else:
		_notify("未能保存奖金，稍后可再次领取")

func retry_trial() -> void:
	if not paused and not rerun_offer.is_empty() and not ride_event.active and passenger_jobs.trip.is_empty():
		if not _equip_workshop_change():
			return
		var offer := rerun_offer
		if navigation.destination.get("workshop_trial", false):
			navigation.clear()
		ride_event.cycle(int(offer.index) - ride_event.selection)
		_start_event()
		workshop_change = {}
		var previous := ride_event._load_replay(offer.bike)
		if previous != null:
			offer.splits = previous.checkpoints
		ride_event.comparison = offer
		return
	if not paused and (ride_event.is_time_trial() or ride_event.selection >= Events.EAST_FIRST):
		_start_event()

func toggle_ghost() -> void:
	if ride_event.is_time_trial():
		ghost_enabled = not ghost_enabled
		_update_ghost()

func _start_event() -> void:
	if not passenger_jobs.trip.is_empty():
		_notify("先送达乘客，再开始挑战")
		return
	rerun_offer = {}
	_receipt_seconds = 0.0
	town.cancel()
	var start := ride_event.launch(_record_bike_id())
	var forward := -start.basis.z
	var point := start.origin
	point.y = world.height_at(point.x, point.z)+.17
	_place_bike(point, atan2(-forward.x,-forward.z))
	ride_event.record_start(visual.global_transform)
	notice_seconds = 0.0

func _update_ghost() -> void:
	var replay := ride_event.reference
	var clock := ride_event.elapsed
	hud.ghost_map_visible = ghost_enabled and replay != null and clock <= replay.duration()
	if not hud.ghost_map_visible:
		if ghost != null:
			ghost.hide()
		return
	var frame := replay.at(clock)
	var origin: Vector3 = frame.pose.origin
	hud.ghost_map_position = Vector2(origin.x, origin.z)
	if ghost == null:
		ghost = Ghost.new()
		add_child(ghost)
		ghost.setup(profile)
	var was_visible := ghost.visible
	ghost.show_frame(frame, clock, bike.global_position, camera.global_position)
	if not was_visible:
		ghost.reset_physics_interpolation()

func toggle_camera() -> void:
	third_person = not third_person
	rider.set_camera_view(third_person)
	if passenger != null:
		passenger.visible = third_person
	_update_camera(1.0, true)

func toggle_sound() -> void:
	sound_enabled = not sound_enabled
	mute_button.text = "F10 声音：开" if sound_enabled else "F10 声音：关"
	_sync_audio_state(_can_ride())

func cycle_weather() -> void:
	if not legacy_world:
		_notify("F7 切换蒙特雷光照与天气")
		return
	weather_clock.cycle()
	atlas.weather_label = weather_clock.label()
	atlas.queue_redraw()
	_notify("天气 · "+weather_clock.label())

func set_cinema_style(id_or_index: Variant) -> bool:
	var style := cinema_grade.resolve(id_or_index)
	if style < 0:
		return false
	if style != cinema_grade.index:
		cinema_grade.select(style, _overlay_active)
		weather_clock.set_cinema_bias(CinemaGrade.LIGHTING[style])
		weather.aurora_floor = 1.25 if style == CinemaGrade.AURORA else 0.0
		weather.refresh_daylight()
		var error := Preferences.update({"cinema_style": CinemaGrade.IDS[style]}, preferences_path)
		if error != OK:
			push_warning("电影风格偏好写入失败 · %s" % error_string(error))
	_notify("电影风格 · " + CinemaGrade.NAMES[style])
	return true

func cycle_cinema_style(direction := 1) -> void:
	if not legacy_world:
		select_monterey_light(posmod(monterey_light_index + direction, CinemaGrade.MONTEREY_LOOKS.size()))
		_notify(CinemaGrade.MONTEREY_NAMES[monterey_light_index])
		return
	set_cinema_style(posmod(cinema_grade.index + direction, CinemaGrade.NAMES.size()))

func select_monterey_light(index: int) -> void:
	monterey_light_index = index
	cinema_grade.select(CinemaGrade.MONTEREY_LOOKS[index], _overlay_active)
	weather.aurora_floor = 0.0
	weather_clock.set_monterey_light(index)
	world.set_fixture_preset(index)

func cycle_fpv_mode() -> void:
	fpv_mode = (fpv_mode + 1) % FPV_MODES.size()
	var error := Preferences.update({"fpv_mode": fpv_mode}, preferences_path)
	if error != OK:
		push_warning("第一人称模式偏好写入失败 · %s" % error_string(error))
	_notify("第一人称视角 · %s (F12)" % FPV_MODES[fpv_mode])

func _can_ride() -> bool:
	return not paused and not _overlay_active and (photo_mode == null or not photo_mode.is_active()) \
		and (testing or get_window().has_focus())

func toggle_photo_mode() -> bool:
	if photo_mode == null or _overlay_active:
		return false
	var active := photo_mode.toggle(bike.global_position + Vector3(0.0, 0.9, 0.0), camera.global_transform)
	_on_photo_mode_changed(active)
	return active

func _on_photo_mode_changed(active: bool) -> void:
	if hud != null:
		hud.visible = not active and not _overlay_active
	if active:
		queued.clear()
		keys.clear()
		_stop_rumble()
	else:
		_neutral_after_menu = true
		_resume_riding_frame = Engine.get_physics_frames() + 2
	_sync_audio_state(_can_ride())

func cycle_radio() -> Dictionary:
	if radio == null:
		return {}
	var info := radio.cycle_channel()
	_notify("电台 · %s (N 切台)" % str(info.get("title", "关闭")))
	return info

func _settle_street_duel(status: Dictionary) -> void:
	var id := int(status.get("race_id", 0))
	if not status.get("finished", false) or id <= _last_duel_settled:
		return
	_last_duel_settled = id
	var reward := int(status.get("reward_usd", 0))
	if reward > 0:
		var snapshot := economy._snapshot()
		economy.balance = mini(Economy.CASH_LIMIT, economy.balance + reward)
		economy._commit(snapshot)
	var message := str(status.get("notice", ""))
	if not message.is_empty():
		_notify(message)

func honk_or_challenge() -> void:
	if not _can_ride():
		return
	var forward := -bike.basis.z
	var allow_yield := true
	if street_duel != null and not ride_event.active and passenger_jobs.trip.is_empty():
		var duel_res := street_duel.trigger_horn_challenge(bike.position, forward)
		allow_yield = not street_duel.is_active()
		if bool(duel_res.get("started", false)):
			var duel_msg := str(duel_res.get("message", ""))
			if not duel_msg.is_empty():
				_notify(duel_msg)
	if street_life != null:
		if not allow_yield:
			street_life.cancel_traffic_yields()
		var horn_res := street_life.trigger_horn(bike.position, forward, allow_yield)
		if (street_duel == null or not street_duel.is_active()) and int(horn_res.get("yielded", 0)) > 0:
			_show_flow("前车鸣笛避让")

func _attach_exhaust_fx() -> void:
	exhaust_fx = ExhaustFx.new()
	visual.add_child(exhaust_fx)
	exhaust_fx.setup(visual)
	exhaust_fx.set_sound_enabled(sound_enabled and not testing)

func _traffic_slipstream_nodes() -> Array:
	var result: Array = []
	if world != null and world.town_traffic != null:
		for car_entry: Dictionary in world.town_traffic.cars:
			var body: Variant = car_entry.get("body")
			if body is Node3D and is_instance_valid(body):
				result.append(body)
		if world.town_traffic.regional != null:
			for car in world.town_traffic.regional._cars:
				if car != null and car.rig != null and is_instance_valid(car.rig.body):
					result.append(car.rig.body)
	if street_duel != null:
		result.append_array(street_duel.active_rival_nodes())
	return result

func _step_rewind_control(delta: float) -> bool:
	var held := not testing and _key(KEY_BACKSPACE) and not ride_event.active and passenger_jobs.trip.is_empty()
	if held and not _rewind_active:
		if rewind.can_rewind() and rewind.begin_rewind():
			_rewind_active = true
			_cancel_reverse()
			_stop_rumble()
			_notify("时间倒带中 · 松开 Backspace 继续骑行")
		else:
			return false
	if not _rewind_active:
		return false
	var snap: Dictionary = {}
	if held:
		snap = rewind.step_rewind(delta)
		if bool(snap.get("reached_start", false)):
			snap = rewind.finish_rewind()
			_rewind_active = false
	else:
		snap = rewind.finish_rewind()
		_rewind_active = false
	if not snap.is_empty():
		bike.position = snap.get("pos", bike.position)
		_sync_island_ground(bike.position.x)
		world.regional.update_streaming(bike.position)
		bike.rotation = Vector3(0.0, float(snap.get("yaw", bike.rotation.y)), 0.0)
		bike.velocity = Vector3.ZERO
		model.speed_kph = maxf(0.0, float(snap.get("speed_mps", 0.0)) * 3.6)
		model.gear = maxi(0, int(snap.get("gear", model.gear)))
		model.rpm = float(snap.get("rpm", model.rpm))
		motion.lean = float(snap.get("lean", 0.0))
		stunt.pitch = float(snap.get("pitch", 0.0))
		total_distance = float(snap.get("distance", total_distance))
		visual.rotation = Vector3(stunt.pitch, 0.0, -motion.lean)
		visual.update_dashboard(model.speed_kph / 3.6, model.rpm, model.gear)
		bike.reset_physics_interpolation()
		_update_camera(delta, true)
	if not _rewind_active:
		_resume_riding_frame = Engine.get_physics_frames() + 1
		_notify("倒带完成 · 已接管骑行")
	return true

func open_atlas() -> bool:
	if _overlay_active:
		return false
	var axes := Vector3.ZERO
	if device_id >= 0:
		axes = Vector3(Input.get_joy_axis(device_id,JOY_AXIS_LEFT_X),
			Input.get_joy_axis(device_id,JOY_AXIS_LEFT_Y), Input.get_joy_axis(device_id,JOY_AXIS_RIGHT_Y))
	_set_overlay(true)
	var guiding: PackedVector3Array = town.route if town.target >= 0 else coast_tour.route
	atlas.weather_label = weather_clock.label()
	atlas.show_at(bike.position, bike.rotation.y, guiding, axes)
	return true

func open_garage() -> bool:
	if _overlay_active:
		return false
	if ride_event.active:
		_notify("退出或完成挑战后可以打开车库")
		return false
	if not passenger_jobs.trip.is_empty():
		_notify("送达乘客后可进入车库")
		return false
	if absf(_signed_speed_kph()) > 2.0:
		_notify("停稳到 2 km/h 以下，再打开车库")
		return false
	_set_overlay(true)
	_garage_entry = profile.duplicate(true)
	garage.open_garage(bike_index)
	garage.set_test_route(workshop_change.get("name", ""))
	return true

func close_overlay() -> void:
	if not _overlay_active:
		return
	if garage.visible and not _garage_entry.is_empty():
		_offer_workshop_trial()
		_garage_entry = {}
	atlas.hide()
	garage.close_garage()
	_stop_audition()
	_set_overlay(false)
	_neutral_after_menu = true
	_resume_riding_frame = Engine.get_physics_frames()+2

func _offer_workshop_trial() -> void:
	var previous_id := Economy.bike_id(_garage_entry)
	var before := _setup_values(_garage_entry)
	var after := _setup_values(profile)
	if previous_id == _record_bike_id() and before.is_equal_approx(after):
		if not workshop_change.is_empty() and rerun_offer.is_empty():
			_prepare_workshop_route(previous_id)
		return
	_prepare_workshop_route(previous_id)
	if not rerun_offer.is_empty() and workshop_change.get("index", bike_index) != bike_index:
		after = _setup_values(economy.effective_profile(Profiles.ALL[workshop_change.index]))
	if not rerun_offer.is_empty():
		rerun_offer.change = "驱动推重比 %+.1f%% · 制动力 %+.0f%% · 抓地 %+.0f%%" % [
			100*(after.x/before.x-1),100*(after.y/before.y-1),100*(after.z/before.z-1)]

func _prepare_workshop_route(previous_id: String) -> void:
	rerun_offer = ride_event.recommend_trial(bike.position, previous_id)
	if not rerun_offer.is_empty():
		rerun_offer.change = str(workshop_change.get("name", "当前车辆")) + " · 出库试车"

func start_workshop_navigation() -> bool:
	if ride_event.active or not passenger_jobs.trip.is_empty() or (not garage.visible and not _can_ride()):
		return false
	if workshop_change.get("index", bike_index) != bike_index and absf(_signed_speed_kph()) > 2.0:
		_notify("停稳后可换上试车车辆")
		return false
	var previous_id := Economy.bike_id(_garage_entry) if not _garage_entry.is_empty() else _record_bike_id()
	if rerun_offer.is_empty() and not workshop_change.is_empty():
		_prepare_workshop_route(previous_id)
	if rerun_offer.is_empty():
		return false
	var index: int = rerun_offer.index
	var point: Vector3 = ride_event.courses[index].points[0]
	var destination := {"id":"workshop_trial_%d" % index, "title":rerun_offer.title, "at":point,
		"event_index":index, "workshop_trial":true}
	if not navigation.start(bike.position, destination):
		if garage.visible:
			garage.refresh_economy("试车入口暂无连通路线，请从附近公路出发")
		else:
			_notify("试车入口暂无连通路线，请从附近公路出发")
		return false
	if not _equip_workshop_change():
		navigation.clear()
		return false
	var offer := rerun_offer
	close_overlay()
	rerun_offer = offer
	rerun_offer.navigating = true
	rerun_offer.arrived = false
	_notify("试车导航 · " + destination.title)
	return true

func _equip_workshop_change() -> bool:
	var index: int = workshop_change.get("index", bike_index)
	if index == bike_index:
		return true
	if absf(_signed_speed_kph()) > 2.0:
		_notify("停稳后可换上试车车辆")
		return false
	return economy.equip(Profiles.ALL[index]) and select_bike(index)

func _setup_values(spec: Dictionary) -> Vector3:
	var chassis: Dictionary = spec.get("chassis", {})
	var ratios: Array = spec.get("ratios", Model.RATIOS)
	var radius: float = spec.get("rolling_radius", spec.get("tire_radius", .31))
	return Vector3(float(spec.torque) * float(spec.final) * float(ratios[1]) / (float(spec.mass) * radius),
		float(chassis.get("front_brake", Model.FRONT_BRAKE)) + float(chassis.get("rear_brake", Model.REAR_BRAKE)), spec.grip)

func _set_overlay(open: bool) -> void:
	_overlay_active = open
	cinema_grade.set_overlay(open)
	hud.visible = not open
	get_viewport().disable_3d = open
	queued.clear()
	keys.clear()
	last_focus = false
	_stop_rumble()
	_sync_audio_state(_can_ride())

func _set_atlas_route(target: Dictionary) -> void:
	if ride_event.active:
		atlas.show_status("当前挑战进行中 · 完成或退出后可导航")
	elif navigation.start(bike.position, target):
		_reset_workshop_navigation()
		_notify("开始导航 · "+target.title)
		close_overlay()
	else:
		atlas.show_status("这个位置暂无连通道路，请选附近公路")

func _fast_travel_to(target: Dictionary) -> void:
	if not passenger_jobs.trip.is_empty() or ride_event.active:
		atlas.show_status("请先完成当前行程或挑战，再使用快速旅行")
		return
	var at: Vector3 = target.at
	if not legacy_world and world.outside_world(at):
		atlas.show_status("请选择蒙特雷街区边界内的道路")
		return
	var access: PackedVector3Array = target.get("access", PackedVector3Array())
	var forward := Vector3.ZERO
	if access.size() >= 2:
		var arrival := access.size() - 1
		# 栈台等架空路面高于地形时，沿进场通道退到贴地入口。
		while arrival > 0:
			var point := access[arrival]
			if point.y <= world.height_at(point.x, point.z) + .08:
				break
			arrival -= 1
		at = access[arrival]
		forward = (at - access[arrival - 1] if arrival > 0 else access[1] - at).slide(Vector3.UP).normalized()
	if forward.is_zero_approx() and not target.has("yaw"):
		var snap: Dictionary = target.get("snap", {})
		if not snap.is_empty():
			var route: Dictionary = world.routes[snap.road]
			var points: PackedVector3Array = route.points
			var index: int = world.mainland.nearest_index(points, Vector2(at.x, at.z))
			forward = (points[mini(index + 1, points.size() - 1)] - points[maxi(index - 1, 0)]) \
				.slide(Vector3.UP).normalized()
			var heading := -bike.basis.z
			if snap.one_way and legacy_world:
				heading = Vector3.UP.cross(at - points[index])
			if (legacy_world or not snap.one_way) and forward.dot(heading) < 0.0:
				forward = -forward
		if forward.is_zero_approx():
			var recovery: Transform3D = world.mainland.road_recovery(at, -bike.basis.z)
			forward = -recovery.basis.z
	var yaw := float(target.get("yaw", atan2(-forward.x, -forward.z)))
	at.y = world.height_at(at.x, at.z) + .17
	_place_bike(at, yaw)
	close_overlay()
	_notify("快速旅行已抵达 · %s" % target.title)

func _set_atlas_trip(title: String, stops: Array[Dictionary]) -> void:
	if ride_event.active:
		atlas.show_status("当前挑战进行中 · 完成或退出后可开始多站骑行")
	elif navigation.start_trip(bike.position, title, stops):
		_reset_workshop_navigation()
		_notify("开始%s · 第一站 %s" % [title, stops[0].title])
		close_overlay()
	else:
		atlas.show_status("当前无法驶向第一站，请从附近道路出发")

func _clear_atlas_route() -> void:
	navigation.clear()
	_reset_workshop_navigation()
	atlas.show_status("已清除自定义导航")

func _reset_workshop_navigation() -> void:
	rerun_offer.erase("navigating")
	rerun_offer.erase("arrived")

func _equip_from_garage(index: int) -> void:
	if index < 0 or index >= Profiles.ALL.size() or not economy.owns(Profiles.ALL[index]):
		garage.refresh_economy("请先购买这辆车")
		return
	if not economy.equip(Profiles.ALL[index]):
		garage.refresh_economy("未能保存选车")
		return
	if index == bike_index or select_bike(index):
		close_overlay()

func _load_garage_selection() -> void:
	var saved := Profiles.by_id(economy.equipped)
	var index := Profiles.ALL.find(saved)
	if index >= 0 and economy.owns(saved):
		bike_index = index
		profile = economy.effective_profile(saved)

func _buy_bike(index: int) -> void:
	if index >= 0 and index < Profiles.ALL.size():
		var selected: Dictionary = Profiles.ALL[index]
		var owned := economy.owns(selected)
		var message := economy.buy(selected)
		garage.refresh_economy(message)
		if not owned and economy.owns(selected):
			_mark_workshop_change(index)

func _paint_bike(index: int, id: String) -> void:
	if index >= 0 and index < Profiles.ALL.size():
		var selected: Dictionary = Profiles.ALL[index]
		var before := economy.paint_id(selected)
		var message := economy.paint(selected, id)
		if index == bike_index and before != economy.paint_id(selected):
			select_bike(index)
		garage.refresh_economy(message)

func _upgrade_bike(index: int, key: String) -> void:
	if index >= 0 and index < Profiles.ALL.size():
		var selected: Dictionary = Profiles.ALL[index]
		var before := economy.upgrade_level(selected, key)
		var message := economy.upgrade(selected, key)
		if before != economy.upgrade_level(selected, key):
			if index == bike_index:
				select_bike(index)
			_mark_workshop_change(index)
		garage.refresh_economy(message)

func _apply_custom_style(index: int, slot: String, value: String) -> void:
	if index >= 0 and index < Profiles.ALL.size():
		var selected: Dictionary = Profiles.ALL[index]
		var before := economy.custom_style_id(selected, slot)
		var message := economy.set_custom_style(selected, slot, value)
		if before != economy.custom_style_id(selected, slot) and index == bike_index:
			profile = economy.effective_profile(selected)
			if visual != null and visual.has_method("apply_custom_style"):
				visual.apply_custom_style(profile)
			if engine_audio != null:
				engine_audio.configure(profile)
		garage.refresh_economy(message)

func _apply_tune(index: int, final_scale: float, suspension_stiff: float) -> void:
	if index >= 0 and index < Profiles.ALL.size():
		var selected: Dictionary = Profiles.ALL[index]
		var before := economy.tune_values(selected)
		var message := economy.set_tune(selected, final_scale, suspension_stiff)
		var after := economy.tune_values(selected)
		if not is_equal_approx(float(before.final_drive_scale), float(after.final_drive_scale)) \
				or not is_equal_approx(float(before.suspension_stiff), float(after.suspension_stiff)):
			if index == bike_index:
				profile = economy.effective_profile(selected)
				model.configure(profile)
				motion.configure(profile)
			_mark_workshop_change(index)
		garage.refresh_economy(message)

func _mark_workshop_change(index: int) -> void:
	workshop_change = {"index":index, "name":Profiles.ALL[index].name}
	rerun_offer = {}
	garage.set_test_route(workshop_change.name)

func _redeem_code(code: String) -> void:
	garage.refresh_economy(economy.redeem(code))

func _passenger_terminals() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for place: Dictionary in world.regional.terminals:
		if str(place.job_kind) not in ["depot", "market"]:
			continue
		result.append(place)
	return result

func _start_in_region(city_id: String) -> void:
	for place: Dictionary in passenger_jobs.terminals:
		if place.city_id == city_id and place.job_kind == "depot":
			if city_id == "beacon_harbor":
				passenger_jobs.start_harbor_guide()
				if passenger_jobs.guide_stage == 1 and place.access.size() >= 3:
					var entry: Vector3 = place.access[1]
					var forward: Vector3 = (place.at - entry).slide(Vector3.UP).normalized()
					entry.y = world.height_at(entry.x, entry.z) + .16
					_place_bike(entry, atan2(-forward.x, -forward.z))
					_notify("前方青色车位 · %s" % place.title)
					return
			_place_bike(place.at+Vector3.UP*.12, float(place.yaw)+PI)
			_notify("%s · 停稳按 A 接客" % place.title)
			return

func _start_at_practice_pad() -> void:
	var pad := Stunts.PAD
	var x := pad.position.x + 11.0
	var z := pad.get_center().y
	SPAWN = Vector3(x, world.height_at(x, z) + .17, z)
	spawn_yaw = -PI * .5
	_place_bike(SPAWN, spawn_yaw)
	_notify("海滨练习场 · R3 / G 翘头 · 左杆斜下配合油门入滑 · Y / V 切视角")

func _start_harbor_sample(section: String) -> void:
	var coast := section in ["cape", "cape-wet", "cape-night"]
	var along := { "cape": CAPE_SAMPLE_STATION, "cape-wet": CAPE_WET_STATION,
		"cape-night": CAPE_NIGHT_STATION }.get(section, 46.0) as float
	var road_id := "us20_cape" if coast else "beacon_harbor_access"
	for road: Dictionary in world.regional.segments:
		if road.id != road_id:
			continue
		var path := preload("res://scripts/regional_traffic_network.gd").Path.new(road.points)
		var direction: Vector3 = path.direction(along).slide(Vector3.UP).normalized()
		var place: Vector3 = path.sample(along) + direction.cross(Vector3.UP) * 1.70
		place.y = world.height_at(place.x, place.z) + .16
		SPAWN = place
		spawn_yaw = atan2(-direction.x, -direction.z)
		_place_bike(SPAWN, spawn_yaw)
		weather_clock.set_hour(weather_clock.hour)
		_notify("东岬 · 继续沿 US 20，经 I-86 转进 Beacon Harbor" if coast else "Beacon Harbor · 沿进城路到港区")
		return

func _update_regional_context(delta: float, at: Vector3, available: bool) -> void:
	_traffic_scan -= delta
	if _traffic_scan > 0.0:
		return
	_traffic_scan = .17
	world.regional.update_streaming(at)
	traffic_limit = 0
	traffic_light = ""
	if not available:
		return
	traffic_limit = roundi(world.town_traffic.speed_limit_at(at))
	var signal_info: Dictionary = world.town_traffic.upcoming_signal(at, -bike.basis.z)
	if not signal_info.is_empty():
		var state: String = {"red":"红灯", "yellow":"黄灯", "green":"绿灯"}[signal_info.state]
		traffic_light = "%s  %d m" % [state, roundi(signal_info.distance_m)]

func _sync_passenger() -> void:
	var carrying := not passenger_jobs.trip.is_empty()
	rider.set_carrying(carrying)
	model.vehicle_mass = float(profile.mass)+(PassengerJobs.PASSENGER_MASS if carrying else 0.0)
	if carrying and passenger == null:
		passenger = Rider.new()
		visual.add_child(passenger)
		passenger.setup_passenger(profile)
		passenger.visible = third_person
	elif not carrying and passenger != null:
		passenger.hide()
		passenger.queue_free()
		passenger = null

func _cancel_passenger() -> void:
	if not passenger_jobs.trip.is_empty():
		passenger_jobs.cancel()
		_sync_passenger()

func _select_audition(selected: Dictionary) -> void:
	_audition_profile = selected
	_audition_rpm = EngineSound.IDLE_RPM

func _set_audition_throttle(value: float) -> void:
	_audition_throttle = value

func _stop_audition() -> void:
	_audition_throttle = 0.0
	_audition_rpm = EngineSound.IDLE_RPM
	if _audition != null:
		_audition.set_suspended(true)

func _update_audition(delta: float) -> void:
	if not sound_enabled or (not testing and not get_window().has_focus()):
		_stop_audition()
		return
	if _audition_profile.is_empty():
		return
	if _audition_throttle < .025 and _audition_rpm < EngineSound.IDLE_RPM + 85.0:
		_stop_audition()
		return
	if _audition == null:
		_audition = EngineSound.new()
		add_child(_audition)
	if _audition_loaded != _audition_profile:
		_audition.configure(_audition_profile)
		_audition_loaded = _audition_profile
	if _audition.stream_paused:
		_audition.set_suspended(false)
	var target := lerpf(EngineSound.IDLE_RPM, float(_audition_profile.redline)*.92, _audition_throttle)
	var response := 4.2 if target > _audition_rpm else 5.2
	_audition_rpm = lerpf(_audition_rpm, target, 1.0-exp(-response*delta))
	_audition.update_engine(_audition_rpm, _audition_throttle, delta)

func _sync_audio_state(can_ride: bool) -> void:
	var suspend := not can_ride or not sound_enabled
	if suspend == _audio_suspended:
		return
	_audio_suspended = suspend
	if engine_audio != null:
		engine_audio.set_suspended(suspend)
	if surface_audio != null:
		surface_audio.set_paused(suspend)
	if exhaust_fx != null:
		exhaust_fx.set_sound_enabled(not suspend and not testing)
	if weather != null:
		weather.set_sound_enabled(not suspend and not testing)
	if radio != null:
		radio.set_muted(not sound_enabled or testing or _overlay_active)
	if street_duel != null:
		street_duel.set_sound_enabled(not suspend and not testing)
	if street_life != null:
		street_life.set_sound_enabled(not suspend and not testing)
	if suspend:
		ride_event.stop_audio()

func _notify(text: String) -> void:
	notice_text = text
	notice_seconds = 4.0

func _update_skill_chain(delta: float, old_position: Vector3, speed: float, landing_speed: float,
		disrupted: bool) -> void:
	var stable_landing := landing_speed <= 7.0 and absf(motion.lean) < deg_to_rad(35.0) \
		and absf(stunt.slip) < deg_to_rad(9.0)
	skill_chain.step(delta, economy, not ride_event.active and not _reversing, disrupted, speed,
		motion.lean, stunt, dynamics, stable_landing, old_position, bike.position, world.town_traffic,
		_slipstream_strength)

func _update_rumble(delta: float, loose_fraction: float) -> void:
	if testing or device_id < 0:
		return
	_rumble_clock += delta
	rumble_time += delta
	if rumble_time < .033 and not dynamics.front_touchdown:
		return
	rumble_time = 0.0
	var supported := dynamics.front_contact.grounded or dynamics.rear_contact.grounded
	var speed_kph := absf(_signed_speed_kph())
	var lateral_use := Dynamics.lateral_utilization(motion.lean, motion.grip) if supported else 0.0
	var impact_strength := 0.72 if not collision_response.last_impact.is_empty() else 0.0
	var power := Feedback.rich_strength({
		"rpm_ratio": model.rpm / maxf(float(profile.redline), 1000.0),
		"throttle": controls.throttle,
		"front": controls.front,
		"rear": controls.rear,
		"shift_pulse": model.shift_pulse,
		"gravel": loose_fraction if supported else 0.0,
		"distance_m": total_distance,
		"speed_kph": speed_kph,
		"wetness": weather.surface_state.x if supported else 0.0,
		"rear_slip": maxf(stunt.rear_scrub, clampf(model.rear_slip * 0.14, 0.0, 1.0)),
		"lateral_use": lateral_use,
		"abs_active": dynamics.limited,
		"time_sec": _rumble_clock,
		"backfire_energy": exhaust_fx.active_flame_energy if exhaust_fx != null else 0.0,
		"impact_strength": impact_strength,
		"landing_impact": dynamics.landing_impact,
	})
	Input.start_joy_vibration(device_id, power.x, power.y, .055)

func _stop_rumble() -> void:
	if not testing and device_id >= 0:
		Input.stop_joy_vibration(device_id)

func _exit_tree() -> void:
	cinema_grade.release()
	_stop_rumble()

func next_bike() -> void:
	for offset: int in range(1, Profiles.ALL.size()):
		var index := (bike_index+offset)%Profiles.ALL.size()
		if economy.owns(Profiles.ALL[index]):
			select_bike(index)
			return

func _record_bike_id() -> String:
	return profile.get("id",profile.kind)

func select_bike(index: int) -> bool:
	if ride_event.active:
		_notify("退出或完成挑战后可以换车")
		return false
	if absf(_signed_speed_kph()) > 2.0:
		_notify("先停稳到 2 km/h 以下，再按 B / Tab 换车")
		return false
	index = posmod(index,Profiles.ALL.size())
	if not testing and not economy.owns(Profiles.ALL[index]):
		_notify("在车库购买后可以换上这辆车")
		return false
	_cancel_reverse()
	bike_index = index
	profile = economy.effective_profile(Profiles.ALL[bike_index])
	ride_event.cancel()
	if ghost != null:
		ghost.queue_free()
		ghost = null
	model.configure(profile)
	model.reset_drivetrain()
	model.prepare_assisted_start()
	motion.configure(profile)
	motion.reset()
	stunt.reset()
	dynamics.reset()
	bike.velocity = Vector3.ZERO
	bike.remove_child(visual)
	visual.queue_free()
	visual = Visual.new()
	visual.profile = profile
	bike.add_child(visual)
	model.tire_radius = visual.rear_tire.y
	_build_rider()
	_attach_exhaust_fx()
	_update_bike_lamps()
	passenger = null
	_sync_passenger()
	if mirrors != null:
		mirrors.bind_bike(visual, bike)
	if engine_audio != null:
		engine_audio.configure(profile)
	if tire_tracks != null:
		tire_tracks.clear_puffs()
	_update_camera(1.0, true)
	_notify(profile.name + " · " + profile.detail)
	return true
