extends SceneTree

const Dynamics = preload("res://scripts/ride_dynamics.gd")
const Profiles = preload("res://scripts/bike_profiles.gd")
const DT := 1.0 / 60.0
var demo: Node3D
var checks := 0
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	demo = load("res://ride_demo.tscn").instantiate()
	root.add_child(demo)
	demo.testing = true
	input()
	await frames(30)
	var coast_gap := maxf(absf(tire_gap(true)), absf(tire_gap(false)))
	var catalog_gap := coast_gap
	var light_models := {}
	check(coast_gap < .022, "Both tires rest on the coastal asphalt")
	for index: int in Profiles.ALL.size():
		var id: String = Profiles.ALL[index].id
		check(demo.select_bike(index), "Can select " + id)
		check_rig()
		await frames(18)
		var garage_gap := maxf(absf(tire_gap(true)), absf(tire_gap(false)))
		catalog_gap = maxf(catalog_gap, garage_gap)
		check(garage_gap < .023, "%s puts both tires on the real coastal surface after swapping" % id)
		if id in ["honda_xr150l", "honda_crf300l", "yamaha_tw200", "yamaha_yzf_r3", "suzuki_dr_z4sm"]:
			light_models[id] = check_light_clearance(garage_gap)
	demo.select_bike(0)
	var test_origin := Vector3(440.0, 55.0, 74.0)
	var flat := platform(test_origin, 0.0, false, 330.0)
	var neutral := await coast(test_origin, 0)
	var second := await coast(test_origin, 2)
	var sixth := await coast(test_origin, 6)
	var both := await stop(test_origin, 1.0, 1.0)
	var front := await stop(test_origin, 1.0, 0.0)
	var rear := await stop(test_origin, 0.0, 1.0)
	check(neutral < sixth and sixth < second, "Second-gear overrun slows faster than sixth and neutral")
	check(absf(second - 1.57) < .30 and absf(sixth - .82) < .25,
		"Street-bike closed-throttle deceleration fits the measured reference at 60 km/h")
	check(both > 35.0 and both < 47.0 and both < front and front < rear,
		"Dry 100–0 braking distances reflect separate front and rear grip")
	flat.set_meta("loose_tire_surface", 1)
	var gravel := await stop(test_origin, 1.0, 1.0)
	check(gravel > both * 1.18, "Full braking on a loose surface takes farther than dry asphalt")
	flat.queue_free()
	await frames(2)
	var slope := await climb(test_origin, 28.0, false, 0)
	var loose_street := await climb(test_origin, 32.0, true, 0)
	var loose_trail := await climb(test_origin, 32.0, true, 3)
	check(slope.distance > 5.0 and slope.gap < .03 and slope.reported_error < 1.0,
		"The street bike climbs a 28° paved grade with both wheels planted")
	check(loose_street.distance < .25 and loose_trail.distance > 1.30 and loose_trail.gap < .03,
		"The trail bike gets traction on a 32° loose slope that stops the street bike")
	var transition := await surface_transition(test_origin)
	check(transition.split and transition.gap < .038, "Axles independently cross from asphalt to packed dirt")
	var crest := await cross_crest(test_origin)
	check(crest.distance > 7.0 and crest.gap < .12, "Both wheels follow a paved crest while the bike keeps moving")
	print("WHEEL_CONTACT_TEST ", JSON.stringify({"checks": checks, "failures": failures,
		"coastal_max_gap_m": coast_gap,
		"catalog_max_gap_m": catalog_gap, "light_models": light_models,
		"coast_60_mps2": {"neutral": neutral, "second": second, "sixth": sixth},
		"stop_100_m": {"both": both, "front": front, "rear": rear, "both_loose": gravel},
		"climb": {"paved_28": slope, "loose_32_street": loose_street, "loose_32_trail": loose_trail},
		"transition": transition, "crest": crest}))
	demo.queue_free()
	await process_frame
	quit(0 if failures.is_empty() else 1)

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures.append(message)
		push_error(message)

func input(throttle: float = 0.0, front: float = 0.0, rear: float = 0.0) -> void:
	demo.test_controls = {"throttle": throttle, "front": front, "rear": rear, "steer": 0.0, "clutch": 0.0}

func frames(count: int) -> void:
	for i: int in count:
		await physics_frame

func tire_gap(is_front: bool) -> float:
	var visual: Node3D = demo.visual
	var wheel: Node3D = visual.front_wheel if is_front else visual.rear_wheel
	var section: Vector2 = visual.front_tire if is_front else visual.rear_tire
	var axle: Vector3 = visual.axle_direction(is_front)
	var hub := wheel.global_position
	var query := PhysicsRayQueryParameters3D.create(hub + Vector3.UP * .5, hub - Vector3.UP * 1.2,
		1 | Dynamics.TIRE_SURFACE_LAYER)
	query.hit_back_faces = false
	var hit: Dictionary = demo.get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return INF
	var alignment: float = clampf(hit.normal.dot(axle), -1.0, 1.0)
	var support := (section.y - section.x) * sqrt(1.0 - alignment * alignment) + section.x
	return hit.normal.dot(hub - hit.position) - support

func check_light_clearance(contact_gap: float) -> Dictionary:
	var visual: Node3D = demo.visual
	var front: Dynamics.Contact = demo.dynamics.front_contact
	var rear: Dynamics.Contact = demo.dynamics.rear_contact
	var ground := (front.point + rear.point) * .5
	var normal := (front.normal + rear.normal).normalized()
	var clearance := mesh_clearance(visual.imported, ground, normal, [visual.front_wheel, visual.rear_wheel])
	var front_tread := mesh_clearance(visual.front_wheel, front.point, front.normal, [])
	var rear_tread := mesh_clearance(visual.rear_wheel, rear.point, rear.normal, [])
	check(clearance > .12 and absf(front_tread) < .015 and absf(rear_tread) < .015,
		"%s keeps its frame off the coast road and its visible tire profiles on it" % demo.profile.id)
	return {"tire_contact_gap_m": contact_gap, "chassis_clearance_m": clearance,
		"front_tread_gap_m": front_tread, "rear_tread_gap_m": rear_tread}

func mesh_clearance(node: Node3D, ground: Vector3, normal: Vector3, exclude: Array[Node3D]) -> float:
	var clearance := INF
	if node in exclude:
		return clearance
	if node is MeshInstance3D and node.mesh != null:
		for surface: int in node.mesh.get_surface_count():
			var vertices: PackedVector3Array = node.mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]
			for vertex: Vector3 in vertices:
				clearance = minf(clearance, (node.global_transform * vertex - ground).dot(normal))
	for child: Node in node.get_children():
		if child is Node3D:
			clearance = minf(clearance, mesh_clearance(child, ground, normal, exclude))
	return clearance

func check_rig() -> void:
	var visual: Node3D = demo.visual
	var min_gap := INF
	var fenders := 0
	for is_front: bool in [true, false]:
		var wheel: Node3D = visual.front_wheel if is_front else visual.rear_wheel
		var hardware := wheel.get_parent_node_3d().get_node("FrontHardware" if is_front else "RearHardware") as Node3D
		var section: Vector2 = visual.front_tire if is_front else visual.rear_tire
		var shell := hardware.find_child("*fender*" if is_front else "*hugger*", false, false) as MeshInstance3D
		if shell == null and is_front:
			shell = visual.front.find_child("*fender*", false, false) as MeshInstance3D
		if shell == null:
			continue
		fenders += 1
		for lock: float in [-.472, .472]:
			visual.set_steering_angle(lock)
			for travel: float in [-.3, .3]:
				visual.set_suspension(travel, travel)
				for p: Vector3 in shell.mesh.get_faces():
					var r := wheel.to_local(shell.to_global(p))
					min_gap = minf(min_gap, Vector2(r.y, r.z).length() - section.y)
	check(fenders == 2 and min_gap >= .012, "%s keeps both fenders clear at full steering and suspension travel (%.3f m)" %
		[demo.profile.id, min_gap])
	visual.set_steering_angle(0.0)
	visual.set_suspension(0.0, 0.0)

func platform(at: Vector3, pitch: float, loose: bool, length: float,
		layer: int = 1) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = layer
	body.set_meta("loose_tire_surface", int(loose))
	var shape := BoxShape3D.new()
	shape.size = Vector3(12.0, 1.0, length)
	var collision := CollisionShape3D.new()
	collision.shape = shape
	body.add_child(collision)
	demo.add_child(body)
	body.rotation.x = pitch
	body.position = at - body.basis.y * .5
	return body

func settle(at: Vector3) -> void:
	input()
	demo._place_bike(at + Vector3.UP * .17, 0.0)
	await frames(30)

func coast(at: Vector3, gear: int) -> float:
	await settle(at)
	demo.model.gear = gear
	demo.model.speed_kph = 60.0
	demo.model.rpm = demo.model.linked_rpm(gear) if gear > 0 else 1400.0
	demo.model.effective_clutch = 0.0 if gear > 0 else 1.0
	await frames(12)
	var before: float = demo.model.speed_kph
	await frames(30)
	return (before - float(demo.model.speed_kph)) / 1.8

func stop(at: Vector3, front: float, rear: float) -> float:
	await settle(at)
	demo.model.gear = 0
	demo.model.speed_kph = 100.0
	var start: Vector3 = demo.bike.position
	input(0.0, front, rear)
	for i: int in 640:
		await physics_frame
		if demo.model.speed_kph < .1:
			return start.z - demo.bike.position.z
	return INF

func climb(at: Vector3, degrees: float, loose: bool, index: int) -> Dictionary:
	demo.model.speed_kph = 0.0
	demo.select_bike(index)
	var ramp := platform(at, deg_to_rad(degrees), loose, 55.0)
	await settle(at)
	var start: Vector3 = demo.bike.position
	var static_gap := maxf(absf(tire_gap(true)), absf(tire_gap(false)))
	input(.88)
	await frames(240)
	var data := {"distance": start.z - demo.bike.position.z,
		"gap": max(static_gap, absf(tire_gap(true)), absf(tire_gap(false))),
		"reported_error": absf(float(demo.model.speed_kph) - demo.bike.get_real_velocity().length() * 3.6)}
	ramp.queue_free()
	await frames(2)
	return data

func surface_transition(at: Vector3) -> Dictionary:
	demo.model.speed_kph = 0.0
	demo.select_bike(0)
	var floor := platform(at, 0.0, false, 55.0)
	var asphalt := platform(at + Vector3(0, .063, 12.0), 0.0, false, 24.0, Dynamics.TIRE_SURFACE_LAYER)
	var trail := platform(at + Vector3(0, .032, -12.0), 0.0, true, 24.0, Dynamics.TIRE_SURFACE_LAYER)
	await settle(at + Vector3.BACK * 2.0)
	demo.model.gear = 0
	demo.model.speed_kph = 28.0
	var split := false
	var gap := 0.0
	var front_rotation_distance := 0.0
	var rear_rotation_distance := 0.0
	var start: Vector3 = demo.bike.position
	for i: int in 55:
		await physics_frame
		split = split or (demo.dynamics.front_contact.loose == 1 and demo.dynamics.rear_contact.loose == 0)
		gap = max(gap, absf(tire_gap(true)), absf(tire_gap(false)))
		front_rotation_distance += demo.dynamics.front_omega * demo.visual.front_tire.y * DT
		rear_rotation_distance += demo.dynamics.rear_omega * demo.visual.rear_tire.y * DT
	var distance: float = start.z - demo.bike.position.z
	check(absf(front_rotation_distance - distance) < .12 and absf(rear_rotation_distance - distance) < .12,
		"Both wheels roll in proportion to measured forward travel")
	for body: Node in [floor, asphalt, trail]:
		body.queue_free()
	return {"split": split, "gap": gap, "distance": distance}

func cross_crest(at: Vector3) -> Dictionary:
	var mesh := ConcavePolygonShape3D.new()
	var points := PackedVector3Array()
	var line := [Vector3(0, -4.26, 8), Vector3.ZERO, Vector3(0, 0, -15)]
	for i: int in 2:
		var a: Vector3 = line[i]
		var b: Vector3 = line[i + 1]
		var half_width := Vector3.RIGHT * 6.0
		points.append_array(PackedVector3Array([a+half_width, a-half_width, b+half_width,
			a-half_width, b-half_width, b+half_width]))
	mesh.set_faces(points)
	var fixture := StaticBody3D.new()
	fixture.set_meta("loose_tire_surface", 0)
	var collision := CollisionShape3D.new()
	collision.shape = mesh
	fixture.add_child(collision)
	demo.add_child(fixture)
	fixture.position = at
	await settle(at + Vector3(0, -2.13, 4))
	demo.model.gear = 1
	demo.model.speed_kph = 20.0
	demo.model.rpm = demo.model.linked_rpm(1)
	input(.61)
	var gap := 0.0
	var start: Vector3 = demo.bike.position
	for i: int in 105:
		await physics_frame
		gap = max(gap, absf(tire_gap(true)), absf(tire_gap(false)))
	var distance: float = start.z - demo.bike.position.z
	fixture.queue_free()
	return {"distance": distance, "gap": gap}
