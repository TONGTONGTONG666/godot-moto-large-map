extends SceneTree

const Demo = preload("res://ride_demo.tscn")
const Response = preload("res://scripts/coast_collision.gd")
const Roads = preload("res://scripts/american_routes.gd")

var demo: Node3D
var failures := PackedStringArray()

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	demo = Demo.instantiate()
	root.add_child(demo)
	demo.set_physics_process(false)
	var plan := PackedVector3Array()
	var slow := PackedByteArray()
	_add_road(plan, slow, "beacon_harbor_ave_2_2", false)
	_add_road(plan, slow, "beacon_harbor_access", true)
	_add_road(plan, slow, "i86_sierra_junction", false)
	_add_road(plan, slow, "sierra_junction_access", false)
	_add_road(plan, slow, "sierra_junction_ave_2_0", false)
	var bike: CharacterBody3D = demo.bike
	var response := Response.new()
	var at := plan[1]
	var direction := plan[2]-at
	demo._place_bike(at+Vector3.UP*.12, atan2(-direction.x,-direction.z))
	for frame: int in 10:
		await physics_frame
		response.move(bike,0.0,0.0,1.0/60.0)
	var pivot := 2
	var max_airborne := 0
	var airborne := 0
	var travelled := 0.0
	var max_active_blocks := 0
	var cityscape: Node3D = demo.world.regional._scenery
	var impact := ""
	for frame: int in 6200:
		await physics_frame
		var delta := 1.0/60.0
		var goal := (plan[pivot]-bike.position).slide(Vector3.UP)
		var speed := 24.0 if slow[pivot] else 68.0
		while goal.length() < .5 and pivot < plan.size()-1:
			pivot += 1
			goal = (plan[pivot]-bike.position).slide(Vector3.UP)
		if pivot == plan.size()-1 and goal.length() < .65:
			break
		if frame % 15 == 0:
			demo.world.regional.update_streaming(bike.position)
			var near := 0
			for block: Variant in cityscape._blocks:
				if block.detail != null:
					near += 1
			max_active_blocks = maxi(max_active_blocks, near)
		bike.rotation.y = atan2(-goal.x,-goal.z)
		var before := bike.position
		response.move(bike,speed,0.0,delta,0.0,false,-.09)
		travelled += (bike.position-before).slide(Vector3.UP).length()
		airborne = 0 if bike.is_on_floor() else airborne+1
		max_airborne = maxi(max_airborne,airborne)
		if demo.world.outside_world(bike.position) or not response.last_impact.is_empty():
			impact = response.last_impact+" at "+str(bike.position)+" to "+str(plan[pivot])
			break
	var remaining := bike.position.distance_to(plan[-1])
	_check(remaining < 1.25 and travelled > 1000.0, "A continuous ride completes the route between the two cities")
	_check(impact.is_empty() and max_airborne < 20,"The intercity road is continuous, without guard hits and large drops")
	_check(max_active_blocks > 0 and max_active_blocks < cityscape._blocks.size()/2,
		"The two-city ride streams only its nearby blocks")
	await _verify_building(cityscape)
	_verify_traffic_rigs()
	var city_counts := {}
	var traffic: Node3D = demo.world.town_traffic.regional
	for city: Array in Roads.CITY_LAYOUT:
		for tick in 240:
			traffic.step(1.0/60.0,city[2],true)
		city_counts[city[0]] = traffic._cars.size()
		_check(traffic._cars.size() > 0 and traffic._cars.size() <= traffic.MAX_CARS,
			"Traffic population in " + str(city[0]))
	print("REGIONAL_DRIVE ",JSON.stringify({"travelled_m":roundi(travelled), "end_distance_m":remaining,
		"city_vehicles":city_counts,
		"longest_airborne_ticks":max_airborne, "max_detailed_blocks":max_active_blocks,
		"total_blocks":cityscape._blocks.size(),"impact":impact,"failures":failures}))
	demo.queue_free()
	await process_frame
	quit(0 if failures.is_empty() else 1)

func _add_road(joined: PackedVector3Array, slow: PackedByteArray, id: String, reverse: bool) -> void:
	var index: int = demo.navigation.road_map.road_index(id)
	var road: Dictionary = demo.world.routes[index]
	var points: PackedVector3Array = road.points.duplicate()
	if reverse:
		points.reverse()
	var stations := PackedFloat32Array([0.0])
	for waypoint: int in range(1,points.size()):
		stations.append(stations[-1]+points[waypoint].distance_to(points[waypoint-1]))
	for waypoint: int in points.size():
		var forward := (points[mini(waypoint+1,points.size()-1)]-points[maxi(waypoint-1,0)]).slide(Vector3.UP).normalized()
		var lane := float(road.lane_width)*.53+Roads.median_half(road,stations[waypoint],stations[-1])
		var offset := points[waypoint]+forward.cross(Vector3.UP)*lane
		offset.y = demo.world.height_at(offset.x,offset.z)+.055
		if joined.is_empty() or not joined[-1].is_equal_approx(offset):
			joined.append(offset)
			slow.append(int(minf(stations[waypoint],stations[-1]-stations[waypoint]) < 24.0))

func _verify_building(cityscape: Node3D) -> void:
	var tested := false
	for block: Variant in cityscape._blocks:
		if block.collision == null or block.solids.is_empty():
			continue
		var solid: Array = block.solids[0]
		var at: Vector3 = block.origin+solid[1]
		var extent: Vector3 = solid[2]
		var normal := Vector3.BACK.rotated(Vector3.UP, float(solid[3]))
		var edge := at+normal*(extent.z*.5)
		var space := demo.bike.get_world_3d().direct_space_state as PhysicsDirectSpaceState3D
		var ray := PhysicsRayQueryParameters3D.create(edge+normal*.65,edge-normal*.65,1)
		var hit := space.intersect_ray(ray)
		if not hit.is_empty() and hit.collider.is_in_group("regional_building"):
			tested = true
			break
	_check(tested,"A streamed building collides at its facade")
	demo.world.regional.update_streaming(demo.SPAWN)
	await physics_frame
	for block: Variant in cityscape._blocks:
		_check(block.collision == null and block.detail == null,"Streamed city block unloads outside range")

func _check(ok: bool, detail: String) -> void:
	if not ok:
		failures.append(detail)

func _verify_traffic_rigs() -> void:
	var art := preload("res://scripts/regional_traffic_art.gd").new()
	for spec: Array in [[0,false],[1,false],[4,false],[12,false],[0,true],[2,true]]:
		var rig := art.vehicle(demo,spec[0],spec[1])
		var beam := rig.body.find_children("*","SpotLight3D",false,false)[0] as SpotLight3D
		art.set_night_level(.5)
		_check(beam.visible and beam.light_energy > .4, "Dusk beam")
		var head := false
		var tail := false
		for part: MeshInstance3D in rig.body.find_children("*","MeshInstance3D",false,false):
			for surface in part.mesh.get_surface_count():
				head = head or part.get_active_material(surface) == art._headlights
				tail = tail or part.get_active_material(surface) == art._position_lights
		_check(head and tail, "Missing connected running lamp")
		rig.update_brakes(5,2,4,.016)
		_check(rig.brake.visible, "Deceleration must light both brake lenses")
		rig.roll_wheels(.15,Vector3.FORWARD,Vector3(-.04,0,-1))
		for wheel in rig.wheels:
			_check(absf(wheel.scale.y-rig.tire_radius)<.001 and absf(wheel.rotation.x)>.1,"Wheel rig")
		rig.reset_visuals()
		_check(not rig.brake.visible,"Recycled brake state")
		art.set_night_level(0)
		_check(not beam.visible,"Daytime beam")
		rig.body.free()
