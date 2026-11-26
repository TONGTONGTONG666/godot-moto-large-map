extends SceneTree

const Profiles = preload("res://scripts/bike_profiles.gd")
const TARGET_KPH := 100.0
const START := Vector3(440.0, 240.0, 74.0)
const MAX_TICKS := 900
const IDLE := {"throttle": 0.0, "front": 0.0, "rear": 0.0, "clutch": 0.0, "steer": 0.0}

var demo: Node3D
var runway: StaticBody3D
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var baseline := args.has("--baseline")
	var verify := args.has("--verify")
	demo = load("res://ride_demo.tscn").instantiate()
	root.add_child(demo)
	if not demo.has_method("select_bike") or demo.get("hud") == null:
		printerr("Ride scene did not finish initialization.")
		demo.free()
		quit(1)
		return
	demo.testing = true
	demo.sound_enabled = false
	demo.test_controls = IDLE.duplicate()
	runway = StaticBody3D.new()
	var collision := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(20.0, 1.0, 720.0)
	collision.shape = box
	runway.add_child(collision)
	demo.add_child(runway)
	runway.position = START + Vector3(0.0, -.5, -335.0)
	var results := {}
	for index: int in Profiles.ALL.size():
		var profile: Dictionary = Profiles.ALL[index]
		if (baseline and profile.has("specs")) or (not baseline and not profile.has("road_test")):
			continue
		var id: String = profile.get("id", profile.kind)
		if results.has(id) or Profiles.by_id(id) != profile:
			failures.append("%s profile ID is ambiguous" % id)
			continue
		if not demo.select_bike(index):
			failures.append("%s could not be selected" % id)
			continue
		await _settle(false)
		var launch: float = await _launch()
		await _settle(false)
		var dry_stop: float = await _stop()
		await _settle(true)
		var loose_stop: float = await _stop()
		if launch <= 0.0 or dry_stop <= 0.0 or loose_stop <= 0.0:
			failures.append("%s did not finish the road test" % id)
		elif not baseline and loose_stop <= dry_stop:
			failures.append("%s stopped sooner on loose ground than asphalt" % id)
		results[id] = {
			"zero_to_100_s": snappedf(launch, .01),
			"brake_100_to_0_m": snappedf(dry_stop, .1),
			"loose_brake_100_to_0_m": snappedf(loose_stop, .1),
		}
		if verify and not baseline:
			var saved: Dictionary = profile.get("road_test", {})
			if absf(launch - float(saved.get("zero_to_100_s", -1.0))) > .02 \
					or absf(dry_stop - float(saved.get("brake_100_to_0_m", -1.0))) > .15 \
					or absf(loose_stop - float(saved.get("loose_brake_100_to_0_m", -1.0))) > .15:
				failures.append("%s garage values differ from the road test" % id)
	if results.is_empty():
		failures.append("No matching bikes")
	print("BIKE_ROAD_TEST ", JSON.stringify({
		"physics_hz": Engine.physics_ticks_per_second,
		"results": results,
		"failures": failures,
	}))
	demo.queue_free()
	await process_frame
	quit(0 if failures.is_empty() else 1)

func _settle(loose: bool) -> void:
	demo.test_controls = IDLE.duplicate()
	runway.set_meta("loose_tire_surface", int(loose))
	demo._place_bike(START + Vector3.UP * .17, 0.0)
	for tick: int in 30:
		await physics_frame
	if not demo.dynamics.front_contact.grounded or not demo.dynamics.rear_contact.grounded \
			or demo.dynamics.front_contact.loose != int(loose) or demo.dynamics.rear_contact.loose != int(loose):
		failures.append("Both wheels must settle on the requested runway surface")

func _launch() -> float:
	var dt := 1.0 / Engine.physics_ticks_per_second
	demo.test_controls.throttle = 1.0
	for tick: int in MAX_TICKS:
		var before: float = demo.model.speed_kph
		var gear: int = demo.model.gear
		if gear > 0 and gear < 6 and demo.model.pending_gear < 0 \
				and demo.model.linked_rpm(gear) >= demo.model.redline * .97:
			demo.model.request_shift(gear + 1, 0.0)
		await physics_frame
		if not demo.bike.is_on_floor() or not demo.collision_response.last_impact.is_empty():
			return -1.0
		var after: float = demo.model.speed_kph
		if after >= TARGET_KPH:
			return (tick + inverse_lerp(before, after, TARGET_KPH)) * dt
	return -1.0

func _stop() -> float:
	demo.model.gear = 0
	demo.model.speed_kph = TARGET_KPH
	var start_z: float = demo.bike.position.z
	demo.test_controls.front = 1.0
	demo.test_controls.rear = 1.0
	for tick: int in MAX_TICKS:
		await physics_frame
		if not demo.bike.is_on_floor() or not demo.collision_response.last_impact.is_empty():
			return -1.0
		if demo.model.speed_kph <= 0.0:
			return start_z - demo.bike.position.z
	return -1.0
