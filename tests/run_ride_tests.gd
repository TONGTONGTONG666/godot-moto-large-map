extends SceneTree
const Motion = preload("res://scripts/ride_motion.gd")
var checks: int = 0
var failures: Array[String] = []
var demo: Node3D

func _initialize() -> void:
	call_deferred("_run")

func check(condition: bool, text: String) -> void:
	checks += 1
	if not condition:
		failures.append(text)
		push_error("RIDE FAILED: " + text)

func drive(seconds: float, throttle: float, rear: float = 0.0, steer: float = 0.0,
		front: float = 0.0, reverse: bool = false) -> void:
	demo.test_controls = {"throttle": throttle, "rear": rear, "steer": steer,
		"front": front, "clutch": 0.0, "reverse": reverse}
	for frame: int in range(roundi(seconds * 60.0)):
		await physics_frame

func _run() -> void:
	var right = Motion.new()
	var left = Motion.new()
	for frame: int in range(120):
		right.step(1.0 / 60.0, 0.6, 50.0)
		left.step(1.0 / 60.0, -0.6, 50.0)
	check(right.lean < -0.1 and right.yaw_rate < 0.0, "Right input leans and turns right")
	check(left.lean > 0.1 and left.yaw_rate > 0.0, "Left input leans and turns left")
	check(absf(right.lean + left.lean) < 0.0001, "Left/right riding response is symmetric")
	check(absf(right.lean) < deg_to_rad(43.0), "Assisted lean stays within the prototype grip limit")
	for frame: int in range(180):
		right.step(1.0 / 60.0, 0.0, 0.0)
	check(absf(right.lean) < 0.001 and absf(right.yaw_rate) < 0.001, "Stationary bike returns upright without spinning")
	demo = load("res://ride_demo.tscn").instantiate()
	root.add_child(demo)
	await process_frame
	await drive(1.0, 0.0)
	check(demo.bike.is_on_floor(), "Motorcycle rests on the practice surface")
	check(absf(demo.bike.position.y-demo.world.Layout.road_height(80))<.12, "Wheels remain on the elevated coastal asphalt")
	check(demo.model.gear == 1 and demo.model.speed_kph < 0.05, "Prepared first gear does not creep with no throttle")
	check(demo.model.rear_enabled, "Riding demo always enables left-stick rear braking")
	var start: Vector3 = demo.bike.position
	await drive(5.0, 0.70)
	check(demo.model.speed_kph > 15.0, "Trigger throttle accelerates the actual motorcycle")
	check(demo.bike.position.z < start.z - 10.0, "Drivetrain speed moves the 3D motorcycle forward")
	check(demo.total_distance > 10.0, "Odometer measures actual spatial travel")
	check(demo.model.gear == 1, "Acceleration does not select gears automatically")
	check(demo.model.request_shift(2, 0.0), "Rider can request an upshift while riding")
	await drive(0.4, 0.70)
	check(demo.model.gear == 2, "Requested assisted shift engages in the 3D demo")
	# Isolate steering from a preceding long straight acceleration on a curving road.
	demo.reset_bike()
	demo.model.gear = 2
	demo.model.speed_kph = 25.0
	demo.model.rpm = demo.model.linked_rpm(2)
	var heading: float = demo.bike.rotation.y
	await drive(1.0, 0.4, 0.0, 0.5)
	check(demo.bike.rotation.y < heading - 0.02 and demo.visual.rotation.z < -0.02, "Moving bike changes heading and visibly leans")
	check(absf(demo.camera.rotation.z) < absf(demo.visual.rotation.z), "First-person camera retains a calmer horizon than the bike")
	var rider_helmet: Node3D = demo.rider.find_child("Helmet", true, false)
	demo.toggle_camera()
	await drive(0.2, 0.0)
	check(demo.third_person and rider_helmet.is_visible_in_tree(), "Third person shows the bike and rider")
	check(demo.camera.position.distance_to(demo.bike.position) > 3.0, "Third-person camera follows behind the motorcycle")
	demo.toggle_camera()
	check(not demo.third_person and not rider_helmet.is_visible_in_tree(), "First person hides the rider head from the camera")
	demo.reset_bike()
	demo.model.gear = 2
	demo.model.speed_kph = 30.0
	demo.model.rpm = demo.model.linked_rpm(2)
	await drive(9.0, 0.0, 0.5)
	check(demo.model.speed_kph < 0.1, "Proportional rear brake stops the moving 3D motorcycle")
	check(demo.model.gear == 2, "Stopping keeps the selected gear")
	demo.model.speed_kph = 30.0
	demo.model.rpm = demo.model.linked_rpm(2)
	await drive(4.0, 0.0, 0.0, 0.0, 0.65)
	check(demo.model.speed_kph < 0.1, "Front brake independently stops the motorcycle")
	var straight_brake := await probe_corner_braking(false)
	var corner_brake := await probe_corner_braking(true)
	check(straight_brake.dive < -.012 and straight_brake.fork_travel > .010,
		"Hard braking compresses the front suspension in the running scene")
	check(corner_brake.limited and corner_brake.speed > straight_brake.speed + .9,
		"At the same speed, leaning reserves grip for turning and limits hard braking")
	check(corner_brake.look < -.04, "The cockpit looks toward the inside of a moving right turn")
	print("BRAKE_PROBE ", JSON.stringify({"upright": straight_brake, "leaned": corner_brake}))
	demo.paused = true
	start = demo.bike.position
	await drive(1.0, 1.0)
	check(demo.bike.position.distance_to(start) < 0.001, "Pause freezes riding even with held throttle")
	demo.paused = false
	demo.reset_bike()
	demo.bike.position = demo.world.building.position + Vector3(6.0,.12,0)
	demo.bike.rotation.y = PI * 0.5
	demo.model.speed_kph = 50.0
	demo.model.rpm = demo.model.linked_rpm(1)
	await drive(1.0, 0.0)
	check(demo.bike.position.x > demo.world.building.position.x + 4.0, "Large rest station blocks riding through its facade")
	check(demo.model.speed_kph < 1.0, "Wall collision removes forward drivetrain speed")
	await probe_reverse_at_wall()
	demo.bike.position.y = -8.0
	await drive(0.1, 0.0)
	check(demo.bike.position.distance_to(demo.SPAWN) < 1.0, "Out-of-bounds recovery returns to the starting bay")
	demo.reset_bike()
	check(demo.model.gear == 1 and demo.model.pending_gear == -1 and demo.model.speed_kph == 0.0, "Reset clears motion and pending shifts")
	await probe_reverse_at_rail()
	await probe_reverse_controls()
	check(demo.engine_audio == null, "Automated riding checks never activate sound or controller motors")
	check(OS.get_user_data_dir().begins_with("D:/"), "Riding demo keeps runtime data on D drive")
	demo.queue_free()
	await process_frame
	var result: Dictionary = {"checks": checks, "failures": failures, "status": "passed" if failures.is_empty() else "failed", "note": "Simulated 3D movement/collision checks; physical controller feel still needs player evaluation."}
	var file: FileAccess = FileAccess.open("res://.runtime/ride-test-results.json", FileAccess.WRITE)
	file.store_string(JSON.stringify(result, "\t"))
	file.close()
	print("MOTO_YARD_TEST_RESULTS " + JSON.stringify(result))
	quit(0 if failures.is_empty() else 1)

func probe_corner_braking(leaned: bool) -> Dictionary:
	demo.reset_bike()
	await drive(.3, 0.0)
	var initial_axle: float = demo.visual.front_wheel.position.y
	demo.model.gear = 3
	demo.model.speed_kph = 50.0
	demo.model.rpm = demo.model.linked_rpm(3)
	if leaned:
		demo.motion.lean = deg_to_rad(-36.0)
		demo.motion.steer = .75
	await drive(.3, 0.0, 0.0, .75 if leaned else 0.0, 1.0)
	return {"limited": demo.dynamics.limited, "speed": demo.model.speed_kph, "dive": demo.dynamics.dive,
		"fork_travel": demo.visual.front_wheel.position.y - initial_axle, "look": demo.dynamics.look_yaw}

func probe_reverse_at_wall() -> void:
	var stopped: Vector3 = demo.bike.position
	await drive(1.0, 0.0, 0.0, 0.0, 0.0, true)
	check(demo.bike.position.x > stopped.x + .75, "Holding reverse backs away from the real rest station wall")
	var approach: Vector3 = demo.bike.position
	demo._place_bike(approach, demo.bike.rotation.y + PI)
	await drive(.25, 0.0)
	await drive(2.65, 0.0, 0.0, 0.0, 0.0, true)
	var contact: Vector3 = demo.bike.position
	await drive(.35, 0.0, 0.0, 0.0, 0.0, true)
	check(demo.bike.position.x < approach.x - .5 and demo.bike.position.x > demo.world.building.position.x + 4.7
		and demo.bike.position.distance_to(contact) < .03 and demo.notice_text.begins_with("倒车受阻"),
		"The back of the motorcycle stops at the real wall (start %s, end %s, wall %s, speed %.2f, notice %s)" %
		[approach, demo.bike.position, demo.world.building.position, demo.hud.speed, demo.notice_text])

func probe_reverse_at_rail() -> void:
	var point: Vector3 = demo.world.Layout.road_point(asin(100.0/555.0))
	var tangent: Vector3 = demo.world.Layout.road_point(asin(101.0/555.0)) - point
	var outward := Vector3(tangent.z, 0.0, -tangent.x).normalized()
	demo._place_bike(point + outward * 3.5 + Vector3.UP * .12, atan2(-outward.x, -outward.z))
	await drive(.25, 0.0)
	demo.model.speed_kph = 25.0
	demo.model.rpm = demo.model.linked_rpm(1)
	await drive(.26, 0.0)
	check(demo.collision_response.recovery_time > 0.0 and demo.notice_text.begins_with("撞上护栏")
		and demo.hud.speed < 1.5,
		"The real seaward guardrail stops the forward approach (road %s, bike %s, speed %.2f, recovery %.2f, notice %s)" %
		[point, demo.bike.position, demo.hud.speed, demo.collision_response.recovery_time, demo.notice_text])
	var contact: Vector3 = demo.bike.position
	await drive(1.0, 0.0, 0.0, 0.0, 0.0, true)
	check((contact - demo.bike.position).dot(outward) > .75 and is_equal_approx(demo.hud.speed, 5.0)
		and demo.collision_response.recovery_time == 0.0,
		"Manual reverse gets off the rail without automatic pushback (start %s, end %s, speed %.2f, gear %d, grounded %s)" %
		[contact, demo.bike.position, demo.hud.speed, demo.hud.gear, demo.bike.is_on_floor()])

func probe_reverse_controls() -> void:
	demo.reset_bike()
	await drive(.25, 0.0)
	var initial: Vector3 = demo.bike.position
	var heading: float = demo.bike.rotation.y
	var right: Vector3 = demo.bike.basis.x
	await drive(1.0, 0.0, 0.0, .7, 0.0, true)
	check(demo.bike.rotation.y > heading + .12 and (demo.bike.position - initial).dot(right) > .05,
		"Right input steers the rear to the right and turns the nose left while reversing")
	check(is_equal_approx(demo.hud.speed, 5.0) and demo.hud.gear == -1
		and "R" in demo.visual.display_label.text and demo.model.gear == 1,
		"Reverse shows R and a positive speed while retaining the forward gear")
	await drive(.1, 0.0)
	check(demo.hud.speed > 0.0 and demo.hud.speed < 5.0, "Releasing reverse slows the bike progressively")
	await drive(.5, 0.0)
	check(demo.hud.speed < .05 and demo.hud.gear == 1, "Releasing reverse brings the bike to a stop")
	for front: bool in [true, false]:
		await drive(.8, 0.0, 0.0, 0.0, 0.0, true)
		await drive(.35, 0.0, 0.0 if front else .8, 0.0, .8 if front else 0.0, true)
		check(demo.hud.speed < .05 and demo.hud.gear == -1,
			"The %s brake stops the bike while reverse is still held" % ("front" if front else "rear"))
		await drive(.1, 0.0)

	demo.reset_bike()
	await drive(.25, 0.0)
	demo.model.speed_kph = 25.0
	demo.model.rpm = demo.model.linked_rpm(1)
	await drive(.25, 0.0, 0.0, 0.0, 0.0, true)
	check(demo.hud.gear == 1 and demo.hud.speed > 10.0, "Reverse cannot engage at road speed")
	await drive(2.0, 0.0, .8, 0.0, .8, true)
	await drive(.8, 0.0, 0.0, 0.0, 0.0, true)
	check(demo.hud.gear == 1 and demo.hud.speed < .05, "A reverse press made while riding stays inactive after stopping")
	await drive(.1, 0.0)
	await drive(.8, 0.0, 0.0, 0.0, 0.0, true)
	var paused_at: Vector3 = demo.bike.position
	demo.paused = true
	await drive(.2, 0.0, 0.0, 0.0, 0.0, true)
	demo.paused = false
	await drive(.6, 0.0, 0.0, 0.0, 0.0, true)
	check(demo.bike.position.distance_to(paused_at) < .03 and demo.hud.gear == 1,
		"Resuming from pause cannot restart a held reverse")
	var forward: Vector3 = -demo.bike.basis.z
	await drive(1.8, .65)
	check((demo.bike.position - paused_at).dot(forward) > .5 and demo.hud.gear == 1,
		"Normal throttle moves the bike forward again (distance %.2f, speed %.2f, RPM %.0f, gear %d)" %
		[(demo.bike.position - paused_at).dot(forward), demo.hud.speed, demo.hud.rpm, demo.hud.gear])
