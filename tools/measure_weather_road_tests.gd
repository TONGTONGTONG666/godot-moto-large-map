extends SceneTree

const Profiles = preload("res://scripts/bike_profiles.gd")
const Weather = preload("res://scripts/ride_weather.gd")
const Dynamics = preload("res://scripts/ride_dynamics.gd")
const Model = preload("res://scripts/control_model.gd")
const Motion = preload("res://scripts/ride_motion.gd")
const Visual = preload("res://scripts/detailed_bike.gd")
const Collision = preload("res://scripts/coast_collision.gd")
const Modes := ["sunny", "rain", "snow"]
const INPUT_IDLE := {"throttle": 0.0, "front": 0.0, "rear": 0.0, "clutch": 0.0, "steer": 0.0}
const MAX_TICKS := 900

var _demo: Node3D
var _weather: Weather
var _bike: TestBike
var _runway: StaticBody3D
var _failures: Array[String] = []

class TestBike extends CharacterBody3D:
	var weather: Weather
	var profile: Dictionary
	var model := Model.new()
	var dynamics := Dynamics.new()
	var motion := Motion.new()
	var collision := Collision.new()
	var visual: Visual
	var input := INPUT_IDLE.duplicate()

	func _ready() -> void:
		collision_layer = 2
		collision_mask = 1
		floor_snap_length = 0.65
		var chassis := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(0.55, 0.65, 1.3)
		chassis.shape = box
		chassis.position.y = 0.325
		add_child(chassis)
		visual = Visual.new()
		visual.profile = profile
		add_child(visual)
		model.set_assistance(true)
		model.configure(profile)
		model.tire_radius = visual.rear_tire.y
		motion.wheelbase = profile.wheelbase
		motion.response = profile.response
		reset_bike()

	func reset_bike() -> void:
		input = INPUT_IDLE.duplicate()
		position = Vector3.UP * 0.17
		velocity = Vector3.ZERO
		model.reset_drivetrain()
		model.prepare_assisted_start()
		dynamics.reset()
		motion.reset()
		collision.reset()

	func _physics_process(delta: float) -> void:
		var state := weather.surface_state
		var tread: float = profile.dirt
		var front_loose := dynamics.front_contact.loose == 1
		var rear_loose := dynamics.rear_contact.loose == 1
		var loose_fraction := (float(front_loose) + float(rear_loose)) * 0.5
		var front_grip: float = Dynamics.GRAVITY * lerpf(.47, .88, tread) if front_loose else profile.grip
		var rear_grip: float = Dynamics.GRAVITY * lerpf(.44, .88, tread) if rear_loose else profile.grip
		front_grip = Dynamics.weather_grip(front_grip, front_loose, tread, state)
		rear_grip = Dynamics.weather_grip(rear_grip, rear_loose, tread, state)
		motion.grip = lerpf(front_grip, rear_grip, .40)
		model.surface_drag = (43.0 + (1.0 - tread) * 100.0) * loose_fraction \
			+ Dynamics.weather_rolling_drag(state, loose_fraction)
		var effective := dynamics.braking_input(input, motion.lean, front_grip, rear_grip,
			motion.wheelbase, model.speed_kph, false, state)
		model.rear_drive_limit = dynamics.rear_drive_limit
		model.rear_engine_brake_limit = dynamics.rear_engine_brake_limit
		var speed_before := model.speed_kph
		model.step_drivetrain(delta, effective)
		motion.step(delta, input.steer, model.speed_kph)
		model.speed_kph = collision.move(self, model.speed_kph, input.steer, delta)
		dynamics.step(delta, (model.speed_kph - speed_before) / (3.6 * delta), motion.yaw_rate,
			model.speed_kph, profile.suspension, is_on_floor())
		dynamics.pose_bike(delta, self, visual, motion.lean, 0.0, 0.0)

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	if OS.get_cmdline_user_args().has("--render"):
		await _render()
		await _finish({})
		return
	_weather = Weather.new()
	root.add_child(_weather)
	_runway = StaticBody3D.new()
	var collision := CollisionShape3D.new()
	var slab := BoxShape3D.new()
	slab.size = Vector3(20.0, 1.0, 720.0)
	collision.shape = slab
	_runway.add_child(collision)
	root.add_child(_runway)
	_runway.position = Vector3(0.0, -0.5, -335.0)
	_bike = TestBike.new()
	_bike.profile = Profiles.by_id("yamaha_mt07")
	_bike.weather = _weather
	root.add_child(_bike)
	await _check_transitions()
	var results := {}
	for loose in [false, true]:
		var surface := "gravel" if loose else "asphalt"
		_runway.set_meta("loose_tire_surface", int(loose))
		var measurements := {}
		for index in Modes.size():
			_weather.set_weather(index, 0.0)
			await _settle(loose)
			var grip: float = _bike.motion.grip
			var launch := await _launch()
			await _settle(loose)
			var stop := await _stop()
			_check(launch > 0.0 and stop > 0.0, "Complete %s %s road test" % [surface, Modes[index]])
			measurements[Modes[index]] = {
				"lateral_grip_mps2": snappedf(grip, 0.01),
				"zero_to_60_s": snappedf(launch, 0.001),
				"stop_100_m": snappedf(stop, 0.01),
			}
		for key in ["zero_to_60_s", "stop_100_m"]:
			_check(measurements.sunny[key] < measurements.rain[key]
				and measurements.rain[key] < measurements.snow[key], "%s %s ordering" % [surface, key])
		var dry: float = measurements.sunny.lateral_grip_mps2
		var wet: float = measurements.rain.lateral_grip_mps2
		var snow: float = measurements.snow.lateral_grip_mps2
		_check(dry > wet and wet > snow and snow > 2.0, "%s retains bounded grip in all weather" % surface)
		results[surface] = measurements
	_weather.set_weather(Weather.Mode.SUNNY, 0.0)
	await _settle(true)
	_check(absf(_bike.motion.grip - results.gravel.sunny.lateral_grip_mps2) <= 0.01,
		"Clearing snow restores dry grip")
	await _finish(results)

func _check_transitions() -> void:
	var weather := _weather
	_check(weather.surface_state == Vector2.ZERO and Dynamics.weather_rolling_drag(Vector2.ZERO, 0.5) == 0.0,
		"Default sunny is dry without added drag")
	weather.set_weather(Weather.Mode.RAIN, 1.0)
	var previous: Vector2 = weather.surface_state
	for tick in 27:
		await physics_frame
		_check(weather.surface_state.x >= previous.x and weather.surface_state.distance_to(previous) < 0.05,
			"Rain collects continuously")
		previous = weather.surface_state
	_check(previous.x > 0.1 and previous.x < 0.6, "Rainfall leads ground wetness")
	weather.set_weather(Weather.Mode.SNOW, 0.5)
	_check(weather.surface_state.is_equal_approx(previous), "Changing to snow preserves current coverage")
	for tick in 64:
		await physics_frame
	_check(weather.surface_state == Vector2(0.0, 1.0), "Snow reaches full cover")
	weather.set_weather(Weather.Mode.SUNNY, 0.5)
	for tick in 33:
		await physics_frame
	_check(weather.surface_state.y > 0.3 and weather.surface_state.y < 0.8,
		"Snow remains on the road while the sky clears")
	for tick in 42:
		await physics_frame
	_check(weather.surface_state == Vector2.ZERO, "Snow clears fully")

func _settle(loose: bool) -> void:
	_bike.reset_bike()
	for tick in 25:
		await physics_frame
	var front := _bike.dynamics.front_contact
	var rear := _bike.dynamics.rear_contact
	_check(front.grounded and rear.grounded and front.loose == int(loose)
		and rear.loose == int(loose), "Both tires settled on the isolated runway")

func _launch() -> float:
	var dt := 1.0 / Engine.physics_ticks_per_second
	_bike.input.throttle = 1.0
	for tick in MAX_TICKS:
		var model := _bike.model
		var previous: float = model.speed_kph
		if model.gear > 0 and model.gear < 6 and model.pending_gear < 0 \
				and model.linked_rpm(model.gear) >= model.redline * 0.97:
			model.request_shift(model.gear + 1, 0.0)
		await physics_frame
		if not _bike.is_on_floor() or not _bike.collision.last_impact.is_empty():
			return -1.0
		if model.speed_kph >= 60.0:
			return (tick + inverse_lerp(previous, model.speed_kph, 60.0)) * dt
	return -1.0

func _stop() -> float:
	_bike.model.gear = 0
	_bike.model.speed_kph = 100.0
	_bike.input.front = 1.0
	_bike.input.rear = 1.0
	var start := _bike.position.z
	for tick in MAX_TICKS:
		await physics_frame
		if not _bike.is_on_floor() or not _bike.collision.last_impact.is_empty():
			return -1.0
		if _bike.model.speed_kph <= 0.0:
			return start - _bike.position.z
	return -1.0

func _render() -> void:
	var scene := load("res://ride_demo.tscn") as PackedScene
	if scene == null:
		_check(false, "Load the ride scene")
		return
	_demo = scene.instantiate()
	root.add_child(_demo)
	_demo.set_physics_process(false)
	if _demo.get("hud") == null or _demo.world.mainland == null:
		_check(false, "Ride scene must initialize fully for visual QA")
		return
	_demo.weather_clock.running = false
	_demo.weather_clock.set_hour(14.0)
	_demo.hud.get_parent().hide()
	var world: Node3D = _demo.world
	var curve: Curve3D = world.curve
	var track_offset := curve.get_closest_offset(_demo.SPAWN)
	var track_position := curve.sample_baked(track_offset)
	var ahead := curve.sample_baked(track_offset - 27.0)
	_demo.camera.position = track_position + Vector3(-1.2, 3.05, 0.0)
	_demo.camera.look_at(ahead + Vector3.UP * 0.6)
	_demo.camera.reset_physics_interpolation()
	_demo.weather.set_quality(Weather.Quality.MEDIUM)
	var sun: DirectionalLight3D = world.get("_sun")
	var dry_energy := sun.light_energy
	for index in Modes.size():
		_demo.weather.set_weather(index, 0.0)
		await _capture(Modes[index])
	var weather: Weather = _demo.weather
	var daylight_snow := sun.light_energy
	_demo.weather_clock.set_hour(23.0)
	await _capture("snow-night")
	_check(sun.light_energy < daylight_snow * 0.5 and sun.light_energy > 0.0 and weather.mode == Weather.Mode.SNOW,
		"Day and night lighting compose with snow")
	_demo.weather_clock.set_hour(14.0)
	weather.set_weather(Weather.Mode.SUNNY, 0.0)
	await _capture("sunny-restored")
	_check(is_equal_approx(sun.light_energy, dry_energy), "Returning to sunny restores daytime sun energy")
	_check(not weather._rain.visible and not weather._snow.visible,
		"Settled sunny hides both precipitation batches")

func _capture(label: String) -> void:
	for frame in 12:
		await RenderingServer.frame_post_draw
	var screenshot := root.get_texture().get_image()
	var path := "res://.runtime/tmp/weather-" + label + ".png"
	_check(screenshot.save_png(path) == OK, "Save weather screenshot " + label)
	print("WEATHER_RENDER ", label, " draws=", root.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE,
		Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME), " primitives=", root.get_render_info(
			Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME))

func _finish(results: Dictionary) -> void:
	print("WEATHER_ROAD_TEST ", JSON.stringify({"results": results, "failures": _failures}))
	for node in [_demo, _bike, _runway, _weather]:
		if is_instance_valid(node):
			node.queue_free()
	await process_frame
	quit(0 if _failures.is_empty() else 1)

func _check(ok: bool, message: String) -> void:
	if not ok and not _failures.has(message):
		_failures.append(message)
		push_error(message)
