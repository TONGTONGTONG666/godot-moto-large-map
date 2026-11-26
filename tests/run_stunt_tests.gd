extends SceneTree

const Events = preload("res://scripts/ride_events.gd")
var demo: Node3D
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	demo = load("res://ride_demo.tscn").instantiate()
	root.add_child(demo)
	demo.ride_event.selection = Events.TOUR
	demo.cycle_event(-1)
	check(demo.ride_event.selection == Events.SUPPLY, "South Bay Supply is one step left of the roadbook")
	demo.cycle_event(-1)
	demo.cycle_event(-1)
	check(demo.ride_event.selection == Events.WHEELIE, "Wheelie is reachable through the challenge selector")
	demo.activate_event()
	var start: Vector3 = demo.bike.position
	var controls := {"throttle": .83, "rear": 0.0, "steer": 0.0, "front": 0.0, "clutch": 0.0, "wheelie": true}
	demo.test_controls = controls
	for frame: int in range(600):
		await physics_frame
		if demo.stunt.pitch >= deg_to_rad(19.0):
			break
	await wait_ticks(120)
	check(demo.bike.is_on_floor() and demo.ride_event.active, "The run stays on the practice pad from a standing start")
	check(demo.stunt.pitch >= deg_to_rad(19.0) and demo.visual.rotation.x > .15,
		"Throttle in first gear lifts the front, speed %.1f position %s" % [demo.model.speed_kph, demo.bike.position])
	check(demo.dynamics.rear_contact.grounded and not demo.dynamics.front_contact.grounded,
		"Only the driven rear wheel supports the balance phase")
	check(demo.bike.position.x > start.x+8.0 and demo.ride_event.stunt_score > 8.0, "Stable front lift accumulates measured distance")
	if OS.get_cmdline_user_args().has("--stunt-preview") and DisplayServer.get_name() != "headless":
		await capture_stunt("stunt-preview")
	controls.rear = .55
	var touchdown_count := 0
	var fork_peak := 0.0
	for frame: int in 45:
		await physics_frame
		touchdown_count += int(demo.dynamics.front_touchdown)
		fork_peak = maxf(fork_peak, demo.dynamics.landing_travel)
	check(touchdown_count == 1 and demo.dynamics.front_contact.grounded and fork_peak > .012
		and demo.dynamics.landing_travel < fork_peak * .4,
		"The front rebounds after one ground contact, peak compression %.1f mm" % (fork_peak * 1000.0))
	var wheelie: float = demo.ride_event.best_for("street")
	check(not demo.ride_event.active and wheelie > 0.0 and demo.stunt.pitch < .01,
		"Rear brake drops the front and saves the distance")

	demo.cycle_event(1)
	demo.activate_event()
	demo.test_controls = demo.model.process_axes([0.0, 0.0, 0.0, 0.0, 0.0, .85])
	for frame: int in range(600):
		await physics_frame
		if demo.model.speed_kph >= 33.0:
			break
	check(demo.model.speed_kph >= 33.0 and demo.ride_event.active, "Standing start reaches drift entry speed within the pad")
	# A circular stick gate gives about .71 on each axis at its diagonal.
	demo.test_controls = demo.model.process_axes([.71, .71, 0.0, 0.0, 0.0, .70])
	await wait_ticks(24)
	check(demo.stunt.sliding and demo.stunt.slip > .18, "Left stick diagonal applies rear brake and steering together")
	demo.test_controls = demo.model.process_axes([.70, 0.0, 0.0, 0.0, 0.0, .50])
	await wait_ticks(24)
	var before: Vector3 = demo.bike.position
	await wait_ticks(1)
	var direction: Vector3 = demo.bike.position - before
	direction.y = 0.0
	var heading: Vector3 = -demo.bike.global_basis.z
	check(demo.stunt.sliding and direction.length() > .02 and heading.angle_to(direction) > .16,
		"After releasing the rear brake, throttle and steer sustain real sideways travel")
	if OS.get_cmdline_user_args().has("--stunt-preview") and DisplayServer.get_name() != "headless":
		await capture_stunt("stunt-preview-drift")
	var entry_slip: float = demo.stunt.slip
	demo.test_controls.steer = -.46
	await wait_ticks(12)
	var caught_slip: float = demo.stunt.slip
	var fork_basis: Basis = demo.visual._steer_at_rest.inverse() * demo.visual.front.basis
	var counter_quaternion := fork_basis.get_rotation_quaternion()
	var counter_angle: float = counter_quaternion.get_angle() \
		* counter_quaternion.get_axis().dot(demo.visual._steering_axis)
	check(demo.stunt.sliding and caught_slip > .10 and caught_slip < entry_slip and counter_angle > .025,
		"Countersteering follows the direction of travel and takes angle out of the slide")
	demo.test_controls.steer = 0.0
	await wait_ticks(55)
	var drift: float = demo.ride_event.best_for("street")
	check(not demo.ride_event.active and drift > 40.0 and absf(demo.stunt.slip) < .02,
		"Straightening banks the drift score")
	check(demo.ride_event.best_for("sport") == 0.0, "The score belongs to the selected motorcycle")

	demo.activate_event()
	await wait_ticks(5)
	demo.bike.position.x = Events.Stunts.PAD.end.x+.1
	await wait_ticks(3)
	check(not demo.ride_event.active and demo.ride_event.result.begins_with("驶出白线")
		and demo.ride_event.best_for("street") == drift, "Leaving the pad ends the attempt without overwriting the record")
	demo._place_bike(Vector3(380, demo.world.height_at(380, -46)+.17, -46), PI*.5)
	demo.test_controls = {"throttle": .0, "rear": .0, "steer": .0, "front": .0, "clutch": .0}
	await wait_ticks(15)
	demo.model.speed_kph = 26.0
	demo.model.rpm = demo.model.linked_rpm(1)
	await wait_ticks(70)
	check(demo.bike.position.x < 376.0 and demo.bike.is_on_floor() and demo.collision_response.last_impact.is_empty(),
		"The practice pad edge can be crossed from open terrain")
	demo.reset_bike()
	check(demo.stunt.pitch == 0.0 and demo.stunt.slip == 0.0, "Reset clears front lift and slide")
	print("STUNT_CHECK ", JSON.stringify({"wheelie_m": wheelie, "drift_points": drift,
		"touchdowns": touchdown_count, "fork_compression_mm": fork_peak * 1000.0,
		"countersteer_deg": rad_to_deg(counter_angle), "slide_before_deg": rad_to_deg(entry_slip),
		"slide_caught_deg": rad_to_deg(caught_slip), "failures": failures}))
	demo.queue_free()
	await process_frame
	quit(0 if failures.is_empty() else 1)

func capture_stunt(name_on_disk: String) -> void:
	demo.set_physics_process(false)
	if not demo.third_person:
		demo.toggle_camera()
	demo.hud.hide()
	await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	check(image.save_png(ProjectSettings.globalize_path("res://.runtime/" + name_on_disk + ".png")) == OK,
		"Stunt screenshot is saved")
	demo.set_physics_process(true)

func wait_ticks(count: int) -> void:
	for frame: int in range(count):
		await physics_frame

func check(ok: bool, message: String) -> void:
	if not ok:
		failures.append(message)
		push_error(message)
