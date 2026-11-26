extends SceneTree

const Response = preload("res://scripts/coast_collision.gd")
const Layout = preload("res://scripts/mainland_coast.gd")
const Inland = preload("res://scripts/inland_routes.gd")
const North = preload("res://scripts/north_coast_routes.gd")
const DELTA := 1.0/60.0
var failures: Array[String] = []
var travelled := {}

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var demo = load("res://ride_demo.tscn").instantiate()
	root.add_child(demo)
	demo.set_physics_process(false)
	await physics_frame
	var mainland: Layout = demo.world.mainland
	var bike: CharacterBody3D = demo.bike
	var start := Vector3(387,demo.world.height_at(387,-140)+.14,-140)
	var across := PackedVector3Array([start])
	across.append_array(mainland.bridge)
	demo._place_bike(start,-PI*.5)
	await physics_frame
	await ride(demo, across, "Across the bridge from town", 64.0)
	check(demo._ignore_island_ground, "Mainland chassis sweeps skip the island heightmap")
	await ride(demo, mainland.loop, "Full mainland circuit", 61.0)
	var home := across.duplicate()
	home.reverse()
	await ride(demo, home, "Return to town over the bridge", 64.0)
	check(not demo._ignore_island_ground, "Returning to the island restores chassis contact with the heightmap")

	for offset: float in [-2.7,2.7]:
		for landing: Vector2 in [Vector2(407,450),Vector2(1062,1116)]:
			var z := Layout.BRIDGE_Z+offset
			var first := Vector3(landing.x,demo.world.height_at(landing.x,z)+.17,z)
			var last := Vector3(landing.y,demo.world.height_at(landing.y,z)+.17,z)
			demo._place_bike(first,-PI*.5)
			await ride(demo,PackedVector3Array([first,last]),"Eastbound seam %.0f (%+.1f)" % [first.x,offset],30.0)
			demo._place_bike(last,PI*.5)
			await ride(demo,PackedVector3Array([last,first]),"Westbound seam %.0f (%+.1f)" % [last.x,offset],30.0)

	for direction: int in [1,-1]:
		for side: float in [-2.55,2.55]:
			var lane := gallery_lane(mainland.gallery,side)
			if direction < 0:
				lane.reverse()
			await start_ride(demo,lane,"Stone gallery (%+d, %+.2f m)" % [direction,side],58.0)
		for district: Array in [["Observatory",mainland.observatory_road],["Camp",mainland.camp_road]]:
			var branch: PackedVector3Array = district[1].duplicate()
			if direction < 0:
				branch.reverse()
			await start_ride(demo,branch,"%s road (%+d)" % [district[0],direction],36.0)

	var ferry: Dictionary = demo.coast_tour.stops[5]
	var navigation: PackedVector3Array = demo.coast_tour._routes.path(demo.SPAWN,ferry.road,ferry.access)
	var sea_nodes := 0
	for point: Vector3 in navigation:
		if point.x > 475.0 and point.x < 998.0:
			check(absf(point.z-Layout.BRIDGE_Z) < 3.0,"Navigation crosses the strait on the bridge")
			sea_nodes += 1
	check(sea_nodes > 12 and navigation[-1].is_equal_approx(ferry.access[-1]),"Navigation reaches the ferry")
	check(not demo.world.outside_world(Vector3(720,18,-140)) and not demo.world.outside_world(mainland.loop[200]),
		"Neither the bridge nor the mainland triggers the map limit")
	var recovered := mainland.road_recovery(Vector3(742,-6,-130),Vector3.RIGHT)
	demo._place_bike(recovered.origin, -PI*.5)
	await physics_frame
	check(recovered.origin.x > 727 and recovered.origin.x < 757 and recovered.origin.y > 10.0,
		"Recovery returns to the bridge locally")
	var space := bike.get_world_3d().direct_space_state
	for x: float in [450.0,620.0,742.0,884.0,1058.0]:
		for side: float in [-1.0,1.0]:
			var deck := Vector3(x,mainland.deck_height(x)+.7,Layout.BRIDGE_Z)
			var rail := space.intersect_ray(PhysicsRayQueryParameters3D.create(deck,deck+Vector3.BACK*side*6.0,1))
			check(not rail.is_empty() and rail.collider.is_in_group("guardrail"),
				"Bridge guardrail matches the deck edge at x=%s side=%s" % [x,side])
			var lane := space.intersect_ray(PhysicsRayQueryParameters3D.create(deck,deck+Vector3.BACK*side*3.9,1))
			check(lane.is_empty(),"No hidden rail in the bridge lane at x=%s side=%s" % [x,side])
	var inland_meters := await ride_inland(demo,mainland)
	var north_meters := await ride_north_coast(demo,mainland)
	print("MAINLAND_RIDE_CHECK ",JSON.stringify({"routes":travelled,"inland_meters":inland_meters,
		"north_coast_meters":north_meters,"failures":failures}))
	demo.queue_free()
	await process_frame
	quit(0 if failures.is_empty() else 1)

func ride_inland(demo: Node3D, mainland: Layout) -> int:
	var by_id := {}
	for route: Dictionary in demo.world.routes:
		by_id[route.id] = route.points
	var total_distance := 0.0
	for route: Dictionary in mainland.inland.roads.values():
		var branch: PackedVector3Array = route.points
		for index: int in range(1, branch.size()):
			total_distance += branch[index].distance_to(branch[index-1])
		var first := junction_approach(mainland,by_id[route.joins[0].road],branch[0],branch[1]-branch[0])
		first.reverse()
		first.append_array(branch.slice(1))
		var last := junction_approach(mainland,by_id[route.joins[1].road],branch[-1],branch[-2]-branch[-1])
		first.append_array(last.slice(1))
		var speed := 32.0 if route.dirt else 42.0
		await start_ride(demo,first,"%s (with both junctions)" % route.id,speed)
		first.reverse()
		await start_ride(demo,first,"%s (reverse with both junctions)" % route.id,speed)

	for side: float in [-1.0,1.0]:
		var road: PackedVector3Array = mainland.inland.roads[Inland.RIVER].points
		var first := mainland.nearest_index(road,Vector2(1307,-39))
		var last := mainland.nearest_index(road,Vector2(1366,-42))
		var lane := gallery_lane(road.slice(first,last+1),side*2.2)
		await start_ride(demo,lane,"Sluice deck lane %+.1f" % side,40.0)
		lane.reverse()
		await start_ride(demo,lane,"Sluice deck return lane %+.1f" % side,40.0)

	var space: PhysicsDirectSpaceState3D = demo.bike.get_world_3d().direct_space_state
	for z: float in [-44.0,-34.0]:
		var rail_point := Vector3(1338,mainland.height_at(1338,z)+.79,z)
		var across := Vector3.BACK*signf(z+39.0)
		var visible_rail := space.intersect_ray(PhysicsRayQueryParameters3D.create(rail_point-across*1.5,rail_point+across*.4,1))
		check(not visible_rail.is_empty() and visible_rail.collider.is_in_group("guardrail"),
			"Sluice rail collider follows the visible beam at z=%s" % z)
		var opening := Vector3(1310,mainland.height_at(1310,-39)+.79,-39)
		var no_rail := space.intersect_ray(PhysicsRayQueryParameters3D.create(opening,opening+across*6.3,1))
		check(no_rail.is_empty(),"Open approach has no hidden rail toward z=%s" % z)

	for sample: Array in [[Inland.MILL,Vector2(1235,-50),-1.0],
			[Inland.RIVER,Vector2(1308,-39),1.0],
			[Inland.QUARRY,Vector2(1373,105),1.0]]:
		var route: Dictionary = mainland.inland.roads[sample[0]]
		var road: PackedVector3Array = route.points
		var index := mainland.nearest_index(road,sample[1])
		var direction := (road[index+5]-road[index]).slide(Vector3.UP).normalized()
		var side := direction.cross(Vector3.UP)*float(sample[2])
		var from := road[index]+side*(float(route.width)*.5+3.4)
		var entry := PackedVector3Array([from,road[index+3]+side*1.1,road[index+6]])
		await start_ride(demo,entry,"Terrain shoulder onto %s" % route.id,22.0)

	var wet := Vector3(1307,mainland.height_at(1307,-138)+.2,-138)
	check(demo.world.outside_world(wet),"The river bed triggers recovery after falling below water")
	var safe := mainland.road_recovery(wet,Vector3.FORWARD)
	check(not demo.world.outside_world(safe.origin) and safe.origin.y > 15.0 and
		_flat_distance(wet,safe.origin) < 85.0,"River recovery returns to a nearby route above water")
	var gravel: Vector3 = by_id[Inland.QUARRY][36]
	var pavement: Vector3 = by_id[Inland.RIVER][65]
	check(demo.world.surface_at(gravel) == Inland.QUARRY_SURFACE and demo.world.surface_at(pavement) == "铺装路面",
		"The quarry and river road provide different riding surfaces")
	return roundi(total_distance)

func ride_north_coast(demo: Node3D, mainland: Layout) -> int:
	var roads := {"mainland":mainland.loop}
	var length := 0.0
	for route: Dictionary in mainland.north.roads.values():
		roads[route.id] = route.points
		var branch: PackedVector3Array = route.points
		for index: int in range(1,branch.size()):
			length += branch[index].distance_to(branch[index-1])
		var ride_path := junction_approach(mainland,roads[route.joins[0].road],branch[0],branch[1]-branch[0])
		ride_path.reverse()
		ride_path.append_array(branch.slice(1))
		var exit := junction_approach(mainland,roads[route.joins[1].road],branch[-1],branch[-2]-branch[-1])
		ride_path.append_array(exit.slice(1))
		var speed := 45.0 if route.id == North.COAST else 31.0
		await start_ride(demo,ride_path,"%s (both connections)" % route.id,speed)
		ride_path.reverse()
		await start_ride(demo,ride_path,"%s (reverse, both connections)" % route.id,speed)

	for sample: Array in [
		[North.COAST,Vector2(1287,-525),-1.0],
		[North.COAST,Vector2(1667,-463),1.0],
		[North.DOCK,Vector2(1531,-594),1.0],
		[North.CAPE,Vector2(1730,-614),-1.0],
		[North.CAPE,Vector2(1689,-603),1.0],
	]:
		var route: Dictionary = mainland.north.roads[sample[0]]
		var points: PackedVector3Array = route.points
		var index := mainland.nearest_index(points,sample[1])
		var forward := (points[index+1]-points[index-1]).slide(Vector3.UP).normalized()
		var side := forward.cross(Vector3.UP)*float(sample[2])
		var path := PackedVector3Array([points[index]+side*(float(route.width)*.5+3.0),
			points[index+2]+side*1.0,points[index+5]])
		await start_ride(demo,path,"%s shoulder entry near %s" % [route.id,sample[1]],21.0)
		path.reverse()
		await start_ride(demo,path,"%s shoulder exit near %s" % [route.id,sample[1]],21.0)

	var cape: PackedVector3Array = roads[North.CAPE]
	var space: PhysicsDirectSpaceState3D = demo.bike.get_world_3d().direct_space_state
	for sample: Array in [[Vector2(1691,-604),-1.0,true],[Vector2(1691,-604),1.0,false],
			[Vector2(1735,-615),-1.0,false]]:
		var index := mainland.nearest_index(cape,sample[0])
		var middle := cape[index].lerp(cape[index+1],.5)
		var forward := (cape[index+1]-cape[index]).slide(Vector3.UP).normalized()
		var side := forward.cross(Vector3.UP)*float(sample[1])
		var reference := middle+side*4.37
		var ray_height := mainland.height_at(reference.x,reference.z)+.78
		var ray_start := Vector3(middle.x,ray_height,middle.z)
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(ray_start,ray_start+side*5.1,1))
		if sample[2]:
			check(not hit.is_empty() and hit.collider.is_in_group("guardrail"),
				"Cape rail collider follows the visible barrier")
		else:
			check(hit.is_empty(),"Cape has no invisible rail on the inland side or through the parking opening")
	var water := North.PONDS[0].get_center()
	var wet := Vector3(water.x,mainland.height_at(water.x,water.y)+.2,water.y)
	check(demo.world.outside_world(wet),"A submerged salt pan triggers recovery")
	var recovery := mainland.road_recovery(wet,Vector3.RIGHT)
	check(not demo.world.outside_world(recovery.origin) and _flat_distance(recovery.origin,wet) < 70.0,
		"Salt pan recovery places the bike on a nearby dry road")
	check(demo.world.surface_at(cape[45]) == North.CAPE_SURFACE,"Cape gravel has its own riding surface")
	return roundi(length)

func junction_approach(mainland: Layout, points: PackedVector3Array, at: Vector3, toward_branch: Vector3) -> PackedVector3Array:
	var index := clampi(mainland.nearest_index(points,Vector2(at.x,at.z)),1,points.size()-2)
	var left := (points[index-1]-points[index]).normalized()
	var right := (points[index+1]-points[index]).normalized()
	var step := -1 if left.dot(toward_branch) < right.dot(toward_branch) else 1
	var approach := PackedVector3Array([at])
	for offset: int in range(1,6):
		var position := index+offset*step
		if position < 0 or position >= points.size():
			break
		approach.append(points[position])
	return approach

func gallery_lane(points: PackedVector3Array,side: float) -> PackedVector3Array:
	var result := PackedVector3Array()
	for index: int in range(points.size()):
		var forward := points[mini(points.size()-1,index+1)]-points[maxi(0,index-1)]
		result.append(points[index]+forward.cross(Vector3.UP).normalized()*side)
	return result

func start_ride(demo: Node3D,route: PackedVector3Array,label: String,speed: float) -> void:
	var first := route[0]
	var forward := route[1]-first
	first.y = demo.world.height_at(first.x,first.z)+.23
	demo._place_bike(first,atan2(-forward.x,-forward.z))
	await physics_frame
	await ride(demo,route,label,speed)

func ride(demo: Node3D, route: PackedVector3Array, label: String, speed: float) -> void:
	var length := 0.0
	for i: int in range(1,route.size()):
		length += route[i-1].distance_to(route[i])
	var bike: CharacterBody3D = demo.bike
	var response := Response.new()
	var waypoint := 1
	var airborne := 0
	var stalled := 0
	var distance := 0.0
	var impact := ""
	for i: int in range(ceili(length/(speed/3.6)*60.0*1.3)+140):
		await physics_frame
		var before := bike.position
		while waypoint < route.size()-1 and _flat_distance(bike.position,route[waypoint]) < 2.35:
			waypoint += 1
		if waypoint == route.size()-1 and _flat_distance(bike.position,route[-1]) < 1.2:
			break
		var direction := route[waypoint]-bike.position
		bike.rotation.y = atan2(-direction.x,-direction.z)
		demo._sync_island_ground(before.x)
		response.move(bike,speed,0.0,DELTA)
		airborne = airborne+1 if not bike.is_on_floor() else 0
		var moved := _flat_distance(before,bike.position)
		distance += moved
		stalled = stalled+1 if moved < .01 else 0
		if not response.last_impact.is_empty() or airborne > 20 or stalled > 12 or bike.position.y < 1.0 or demo.world.outside_world(bike.position):
			impact = "%s airborne=%d stalled=%d at %s" % [response.last_impact,airborne,stalled,bike.position]
			for hit_index: int in range(bike.get_slide_collision_count()):
				var hit := bike.get_slide_collision(hit_index)
				impact += " [%s at %s normal %s]" % [hit.get_collider(),hit.get_position(),hit.get_normal()]
			break
	travelled[label] = {"meters":roundi(distance),"expected":roundi(length),"waypoints":waypoint,
		"target":route.size()-1,"position":str(bike.position),"impact":impact}
	check(waypoint == route.size()-1 and _flat_distance(bike.position,route[-1]) < 1.3 and impact.is_empty(),
		"%s was interrupted: %s" % [label,travelled[label]])

func _flat_distance(a: Vector3,b: Vector3) -> float:
	return Vector2(a.x-b.x,a.z-b.z).length()

func check(ok: bool, message: String) -> void:
	if not ok:
		failures.append(message)
		push_error(message)
