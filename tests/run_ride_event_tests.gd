extends SceneTree

const Response = preload("res://scripts/coast_collision.gd")
const Events = preload("res://scripts/ride_events.gd")

var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	if not ok:
		failures.append(message)
		push_error(message)

func run() -> void:
	var demo = load("res://ride_demo.tscn").instantiate()
	root.add_child(demo)
	await physics_frame
	demo.set_physics_process(false)
	var event = demo.ride_event
	var bike: CharacterBody3D = demo.bike
	event.record_path = "res://.runtime/tmp/ride-replay-test-%d.cfg" % OS.get_process_id()
	event.records.set_value("coast", "street", 1.0) # A pre-replay best faster than both fixtures.
	var times: Array[float] = []
	var supply_runs := 0
	event.selection = Events.TOUR
	event.cycle(1)
	check(event.selection == Events.QUARRY_TRIAL and event.is_time_trial(), "Quarry time trial is one step right of the roadbook")
	for course_index: int in [Events.SUPPLY,0,1,2,Events.SUPPLY,Events.QUARRY_TRIAL]:
		event.selection = course_index
		var supply := course_index == Events.SUPPLY
		if supply:
			if supply_runs == 1:
				event.cycle_supply_route()
			supply_runs += 1
			check(event.best_for("street") == 0.0, "The supply route starts with its own record")
		demo.activate_event()
		await physics_frame # Let the server flush the course teleport before the first drive step.
		var course: Dictionary = event.courses[course_index]
		var points: PackedVector3Array = course.points
		var first: Dictionary = course.gates[0]
		var before: Vector3 = first.position-first.forward
		var after: Vector3 = first.position+first.forward
		event.advance(1.0, bike.position, bike.position, 0.0, "", 0.0, true, false)
		check(event.elapsed == 0.0, "Timer waits for the motorcycle to move")
		event.advance(.01, after, before, 10.0, "", 10.0, true, false)
		check(event.gate_index == 0, "A backwards pass does not trigger a gate")
		var response = Response.new()
		var waypoint := 1
		var stalled := 0
		for frame: int in range(10000 if supply else 7200):
			await physics_frame
			var position := bike.position
			while waypoint < points.size()-1 and _distance(position, points[waypoint]) < 2.2:
				waypoint += 1
			var aim := points[waypoint]
			var parking: bool = event.parking() and _distance(position,points[-1]) < 1.3
			var velocity := 0.0 if parking else (37.0 if supply else 24.0)
			if not parking:
				var heading := aim-position
				if event.is_time_trial() and waypoint == points.size()-1 and _distance(position, aim) < 1.5:
					heading = points[-1]-points[-2]
				bike.rotation.y = atan2(-heading.x, -heading.z)
			var speed: float = response.move(bike, velocity, 0.0, 1.0/60.0)
			event.advance(1.0/60.0, position, bike.position, speed, response.last_impact,
				velocity, bike.is_on_floor(), false, bike.global_transform, 0.0,
				supply and demo.world.surface_at(bike.position) == "林间土路")
			if not event.active:
				break
			stalled = stalled+1 if not parking and _distance(position, bike.position) < .02 else 0
			if stalled > 60 or bike.position.y < -4.0:
				for collision_index: int in range(bike.get_slide_collision_count()):
					var collision := bike.get_slide_collision(collision_index)
					print("COURSE_COLLISION ", collision.get_collider(), " ", collision.get_position(), " ", collision.get_normal())
				break
		check(not event.active and event.gate_index == event.gate_count() and event.best_for("street") > 0.0,
			"Course %d finishes on actual map, gate %d/%d, waypoint %d/%d, pos %s, target %s" %
			[course_index, event.gate_index, event.gate_count(), waypoint, points.size(), bike.position, event.target()])
		times.append(event.best_for("street"))
		check(event.best_for("sport") == 0.0, "Best times are separate per bike")
		if course_index == 1:
			check(event.best_for("street") == 1.0, "A first recording leaves a faster legacy record intact")
		if supply:
			check(event.impact_count == 0 and is_equal_approx(event.cargo,100.0),"Controlled supply run arrives without damage")
		if course_index == Events.QUARRY_TRIAL:
			check(event.impact_count == 0 and event.penalty == 0.0,"Riding the quarry course normally incurs no penalties")
		if event.is_time_trial():
			check(event.target().is_equal_approx(course.gates[-1].position), "Finished time trial points to its finish gate")
			await verify_replay(demo, course)
		event.cancel()
	var stored := ConfigFile.new()
	check(stored.load(event.record_path) == OK and
		stored.has_section_key("south_bay_supply","street") and
		stored.has_section_key("south_bay_supply_gravel","street"),"Both supply routes persist their own best times")
	event.selection = Events.SUPPLY
	demo.activate_event()
	event.cycle_supply_route()
	check(event.supply_gravel,"Route selection is locked during a run")
	event.advance(.25,bike.position,bike.position,45.0,"",45.0,true,false,Transform3D.IDENTITY,0.0,true)
	check(is_equal_approx(event.cargo,100.0),"Riding slowly on gravel protects cargo")
	event.advance(.25,bike.position,bike.position,70.0,"",70.0,true,false,Transform3D.IDENTITY,0.0,false)
	check(is_equal_approx(event.cargo,100.0),"Pavement does not cause gravel damage")
	event.advance(.25,bike.position,bike.position,70.0,"",70.0,true,false,Transform3D.IDENTITY,0.0,true)
	check(event.jolting and event.cargo < 100.0 and event.penalty > 0.0,"Fast gravel travel damages cargo and adds time")
	event.cancel()
	event.selection = 0
	demo.activate_event()
	var start := bike.position
	event.advance(.1, start, start, 5.0, "撞上建筑或树木", 35.0, true, false)
	event.advance(.1, start, start, 5.0, "撞上建筑或树木", 35.0, true, false)
	check(event.impact_count == 1 and event.cargo == 78.0 and event.penalty == 11.0,
		"One collision damages cargo and adds time without counting every physics tick")
	demo.visit_city()
	check(not event.active and event.gate_index < event.gate_count(), "City shortcut cancels the timed course")
	DirAccess.remove_absolute(event.record_path)
	print("RIDE_EVENT_CHECK ", JSON.stringify({"best_seconds": times, "failures": failures}))
	demo.queue_free()
	await process_frame
	quit(0 if failures.is_empty() else 1)

func verify_replay(demo, course: Dictionary) -> void:
	var event = demo.ride_event
	var stored := ConfigFile.new()
	check(stored.load(event.record_path) == OK, "Records reload from disk")
	event.records = stored
	demo.activate_event()
	var reference: Events.Replay = event.reference
	check(reference != null, "A timed finish saves a replay for its course and bike")
	if reference == null:
		event.cancel()
		return
	check(reference.checkpoints.size() == course.gates.size() and
		is_equal_approx(reference.duration(), reference.score),
		"Clean replay contains every checkpoint and the final pose")
	check(event._load_replay("sport") == null, "Replays are separate per bike")
	var opening: Vector3 = reference.at(0.0).pose.origin
	check(opening.distance_to(demo.bike.position) < .05, "Replay starts from the same spawn")
	var first: Dictionary = course.gates[0]
	var before: Vector3 = first.position-first.forward
	var after: Vector3 = first.position+first.forward
	var clock := reference.checkpoints[0]+1.65
	event.advance(clock, before, after, 12.0, "", 12.0, true, false, Transform3D(Basis.looking_at(first.forward), after))
	check(is_equal_approx(event.split_delta, 1.65), "Split reports accumulated time at the same gate")
	demo._place_bike(after, atan2(-first.forward.x, -first.forward.z))
	demo._update_ghost()
	var ghost: Node3D = demo.ghost
	check(ghost != null and ghost.find_children("*", "CollisionObject3D", true, false).is_empty(),
		"Ghost meshes have no physics bodies")
	if ghost != null:
		var target: Vector3 = reference.at(clock).pose.origin
		check(ghost.global_position.distance_to(target) < .005 and demo.hud.ghost_map_visible,
			"Live ghost and map marker use the replay clock")
		if OS.get_cmdline_user_args().has("--ghost-capture") and event.selection == 1:
			demo._update_hud()
			var rendering_enabled := RenderingServer.render_loop_enabled
			RenderingServer.render_loop_enabled = true
			for frame: int in range(24):
				await process_frame
			await RenderingServer.frame_post_draw
			var image := root.get_texture().get_image()
			check(image.save_png("res://.runtime/ghost-west-coast.png") == OK, "Rendered ghost captured")
			RenderingServer.render_loop_enabled = rendering_enabled
	demo.toggle_ghost()
	check(not demo.hud.ghost_map_visible and (ghost == null or not ghost.visible), "Toggle hides the ghost")
	demo.toggle_ghost()
	demo.retry_trial()
	check(event.active and not event.moving and event.elapsed == 0.0 and event.gate_index == 0 and
		not demo.hud.ghost_map_visible and (ghost == null or not ghost.visible),
		"One-key retry resets time, gates and playback")
	# A slower finish must keep the original ghost and identify where the time was lost.
	for index: int in range(course.gates.size()):
		var gate: Dictionary = course.gates[index]
		var span := reference.checkpoints[index] - (reference.checkpoints[index-1] if index > 0 else 0.0)
		var enter: Vector3 = gate.position-gate.forward
		var leave: Vector3 = gate.position+gate.forward
		event.advance(span+(2.0 if index == 1 else 0.0), enter, leave, 12.0, "", 12.0, true, false,
			Transform3D(Basis.looking_at(gate.forward), leave))
	check(not event.active and event.slowest_gate == 1 and event.reference == null,
		"Finish points to the segment with the largest loss and ends playback")
	var retained: Events.Replay = event._load_replay("street")
	check(retained != null and is_equal_approx(retained.score, reference.score), "A slower run keeps the faster replay")
	demo.retry_trial()
	for index: int in range(course.gates.size()):
		var gate: Dictionary = course.gates[index]
		var enter: Vector3 = gate.position-gate.forward
		var leave: Vector3 = gate.position+gate.forward
		event.advance(.5, enter, leave, 12.0, "", 12.0, true, false, Transform3D(Basis.looking_at(gate.forward), leave))
	check(stored.load(event.record_path) == OK, "New best replaces the on-disk file")
	event.records = stored
	var improved: Events.Replay = event._load_replay("street")
	check(improved != null and improved.score < reference.score, "Faster run replaces the recorded ghost")
	demo.retry_trial()
	demo.activate_event()
	check(not event.active and event.reference == null and not demo.hud.ghost_map_visible,
		"Exiting a challenge discards unfinished playback")

func _distance(from: Vector3, to: Vector3) -> float:
	return Vector2(from.x-to.x, from.z-to.z).length()
