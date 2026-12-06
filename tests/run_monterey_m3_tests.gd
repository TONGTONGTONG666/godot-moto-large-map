extends SceneTree

const Demo := preload("res://scripts/ride_demo.gd")
const Scene := preload("res://ride_demo.tscn")
const Network := preload("res://scripts/regional_traffic_network.gd")
const Chart := preload("res://scripts/atlas_cartography.gd")
const HUD := preload("res://scripts/ride_hud.gd")
const SHOTS := "res://.runtime/monterey/shots/"
const PRESETS := ["day", "sunset", "night"]
const CORRIDOR := ["osm_690850011", "osm_690850007", "osm_690680733", "osm_1479461803", "osm_690676601"]
const JUNCTIONS := ["ix_6482005729", "ix_6482005725", "ix_89934113", "ix_6480301158", "ix_89878989"]
const FRAME_LIMIT := 11.0
var _demo: Demo
var _checks := 0
var _failures := 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var windowed := DisplayServer.get_name() != "headless"
	Engine.max_fps = 0
	if windowed:
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	_demo = Scene.instantiate()
	_demo.testing = true
	_demo.preferences_path = "res://.runtime/monterey/m3/preferences.cfg"
	root.add_child(_demo)
	await physics_frame
	await physics_frame
	_check_world()
	var traffic: Node = _demo.world.town_traffic.regional
	traffic._clear_active()
	traffic._refresh_in = INF
	await _shoreline_replay()
	await _curb_replay()
	for reverse: bool in [false, true]:
		await _junction_replay(reverse)
	if windowed:
		await _window_checks()
	print("MONTEREY_M3_RESULT ", JSON.stringify({"checks": _checks, "failures": _failures, "windowed": windowed}))
	_demo.queue_free()
	await process_frame
	if windowed:
		for frame in 4:
			await RenderingServer.frame_post_draw
	quit(int(_failures > 0))

func _check_world() -> void:
	var world := _demo.world
	var drive := world.find_child("MontereyDriveSurface", true, false) as MeshInstance3D
	var bed := drive.get_node_or_null("Roadbed") as StaticBody3D
	var surface := bed.get_child(0).shape as ConcavePolygonShape3D
	_check(not drive.visible and bed.collision_layer == 1 and bed.collision_mask == 0 and not surface.backface_collision
		and world.find_children("Roadbed", "StaticBody3D", true, false).size() == 1, "唯一隐藏单面承重面")
	var space := world.get_world_3d().direct_space_state
	var height_error := 0.0
	for vertex: Vector2 in [Vector2(-32, -40), Vector2(12, 20), Vector2(56, 84), Vector2(108, 156), Vector2(272, 540)]:
		var expected := Vector3(vertex.x, world.height_at(vertex.x, vertex.y), vertex.y)
		var ray := PhysicsRayQueryParameters3D.create(expected + Vector3.UP * .5, expected - Vector3.UP * .5, 1)
		var hit := space.intersect_ray(ray)
		if hit.get("collider") != bed:
			height_error = INF
			break
		height_error = maxf(height_error, absf(hit.position.y - expected.y))
	_check(height_error < .002, "承重网格顶点与运行时高程同源")
	_check(not world.find_children("BuildingWalls", "StaticBody3D", true, false).is_empty(), "保持建筑墙体碰撞")
	_check(world.routes.size() == 97 and world.terminals.size() == 3 and world.land_polygons.size() > 0, "底图数据完整")
	_check(world.land_polygons.any(func(polygon: PackedVector2Array) -> bool:
		return Geometry2D.is_point_in_polygon(Vector2(-8.4, -8.55), polygon))
		and not world.land_polygons.any(func(polygon: PackedVector2Array) -> bool:
		return Geometry2D.is_point_in_polygon(Vector2(130.0, 0.0), polygon)), "出生街道在陆地且近岸海湾保留水面")
	var cars := get_nodes_in_group("monterey_parked_car")
	_check(cars.size() >= 10 and cars.size() <= 14, "静态停泊车数量")
	var clearance := INF
	for car: StaticBody3D in cars:
		var footprint := car.get_child(0) as CollisionShape3D
		var half := (footprint.shape as BoxShape3D).size * .5
		for along: float in [-half.z, 0.0, half.z]:
			for across: float in [-half.x, 0.0, half.x]:
				var sample := car.transform * Vector3(across, 0.0, along)
				clearance = minf(clearance, world._road_sample(sample).w)
	_check(clearance >= .5, "停放车辆盒碰撞避开路面")
	_check(_demo.hud._monterey_land == world.land_polygons and _demo.hud._monterey_stations.size() == 3
		and _demo.hud._regional_paths.size() == 97, "HUD 地图与世界海陆路网对位")
	print("M3_WORLD ", JSON.stringify({"parked": cars.size(), "parked_road_clear_m": clearance, "grid_error_m": height_error,
		"land_polygons": world.land_polygons.size(), "roads": world.routes.size(), "stations": world.terminals.size()}))

func _shoreline_replay() -> void:
	var world := _demo.world
	var terrain := world.find_child("MontereyTerrain", true, false) as MeshInstance3D
	var coast := Vector2(-112, -256)
	var bay := Vector2(280, -200)
	var coast_visual := _visual_height_at(terrain, coast)
	var bay_visual := _visual_height_at(terrain, bay)
	var coast_position := Vector3(coast.x, world.height_at(coast.x, coast.y), coast.y)
	var ray := PhysicsRayQueryParameters3D.create(coast_position + Vector3.UP * .5, coast_position - Vector3.UP * .5, 1)
	var ground := world.get_world_3d().direct_space_state.intersect_ray(ray)
	var bed := world.find_child("Roadbed", true, false)
	var bed_height: float = ground.position.y if ground.get("collider") == bed and bed != null else INF
	_check(coast_visual > .25 and absf(coast_visual - bed_height) <= .12
		and not world.outside_world(coast_position), "岸内低地露出海面且贴合实际承重面")
	var bay_position := Vector3(bay.x, world.height_at(bay.x, bay.y) + .17, bay.y)
	_check(is_finite(bay_visual) and bay_visual < 0.0 and world.outside_world(bay_position), "湾内视觉海床低于海面并判为越界")
	var invalid_roads := PackedStringArray()
	var safe_bounds: Rect2 = world.bounds.grow(-3.0)
	for route: Dictionary in world.routes:
		var points: PackedVector3Array = route.points
		var invalid := false
		for index in range(1, points.size()):
			var first := points[index - 1]
			var last := points[index]
			var steps := maxi(1, ceili(first.distance_to(last) / 2.0))
			for step in range(steps + 1):
				var at := first.lerp(last, float(step) / steps)
				if safe_bounds.has_point(Vector2(at.x, at.z)) and world.outside_world(at):
					invalid = true
					break
			if invalid:
				break
		if invalid:
			invalid_roads.append(str(route.id))
	var stations_legal: bool = world.terminals.all(func(station: Dictionary) -> bool:
		return not world.outside_world(station.at))
	_check(invalid_roads.is_empty() and stations_legal, "场内 97 条道路中心线及 3 个站点保持合法")
	_demo._place_bike(bay_position, 0.0)
	for frame in 12:
		await physics_frame
	var recovered: Vector3 = _demo.bike.position
	var on_road: bool = not world.outside_world(recovered) and world.surface_at(recovered) == "铺装路面"
	var grounded := _demo.dynamics.front_contact.grounded and _demo.dynamics.rear_contact.grounded
	_check(on_road and grounded and recovered.distance_to(bay_position) > 10.0, "实车驶离陆域后复位到可承重铺装路面")
	print("M3_SHORELINE ", JSON.stringify({"coast_visual_m": coast_visual, "coast_roadbed_m": bed_height,
		"bay_visual_m": bay_visual, "recovery_at": str(recovered), "recovery_on_road": on_road,
		"recovery_grounded": grounded, "invalid_roads": Array(invalid_roads), "stations_legal": stations_legal}))

func _visual_height_at(terrain: MeshInstance3D, flat: Vector2) -> float:
	if terrain == null:
		return INF
	# 对导入后的视觉三角面投射射线，包含导入量化和三角面插值。
	var origin := terrain.to_local(Vector3(flat.x, 100.0, flat.y))
	var direction := terrain.to_local(Vector3(flat.x, 99.0, flat.y)) - origin
	var faces := terrain.mesh.get_faces()
	for index in range(0, faces.size(), 3):
		var hit: Variant = Geometry3D.ray_intersects_triangle(origin, direction,
			faces[index], faces[index + 1], faces[index + 2])
		if hit != null:
			return terrain.to_global(hit).y
	return INF

func _road(id: String) -> Dictionary:
	for route: Dictionary in _demo.world.routes:
		if route.id == id:
			return route
	return {}

func _curb_replay(max_air_ticks := 2) -> void:
	var road := _road("osm_690850007")
	var course := Network.Path.new(road.points)
	var points := PackedVector3Array()
	var checkpoints := PackedVector3Array()
	# 同一段骑行连续两次上人行道并返回车道，中途不重置车辆。
	for station in range(9, 62):
		var across := 1.4
		for midpoint: float in [23.0, 45.0]:
			var blend := 1.0 - smoothstep(2.5, 9.0, absf(station - midpoint))
			across += (float(road.width) * .5 + 1.0 - 1.4) * blend
		var right := course.direction(station).slide(Vector3.UP).normalized().cross(Vector3.UP)
		var at := course.sample(station) + right * across
		points.append(at)
		if station in [23, 33, 45, 55]:
			checkpoints.append(at)
	var path := Network.Path.new(points)
	var gates := PackedFloat32Array()
	for at: Vector3 in checkpoints:
		gates.append(_project(path, at))
	var result := await _ride_path(path, 0.0, path.length - .45, 16.0, gates)
	var offsets: Array = result.gate_edges
	_check(result.finished and result.gates == 4 and result.impacts == 0 and result.min_speed > 10.0
		and result.air_ticks <= max_air_ticks and result.max_step < .18, "连续斜穿路缘两次往返且双轮稳定接地")
	if offsets.size() == 4:
		for index in offsets.size():
			var edge: float = offsets[index]
			_check(edge < -.7 if index % 2 == 1 else edge > .48 and edge < 2.4,
				"跨路缘检查点正确落在人行道或车道")
	print("M3_CURB ", JSON.stringify(result))

func _junction_replay(reverse: bool, max_air_ticks := 2) -> void:
	var points := PackedVector3Array()
	for id: String in CORRIDOR:
		var road: PackedVector3Array = _road(id).points.duplicate()
		road.reverse()
		points.append_array(road)
	if reverse:
		points.reverse()
	var path := Network.Path.new(points)
	var gates := PackedFloat32Array()
	for junction: Dictionary in _demo.world.intersections:
		if junction.id in JUNCTIONS:
			gates.append(_project(path, Vector3(junction.pos[0], 0.0, junction.pos[2])))
	gates.sort()
	var result := await _ride_path(path, gates[0] - 22.0, gates[-1] + 18.0, 66.0, gates)
	_check(gates.size() == 5 and result.gates == 5 and result.finished and result.min_speed > 53.0
		and result.impacts == 0 and result.air_ticks <= max_air_ticks and result.max_step < .20
		and result.max_lateral < 2.5, "高速双向连续通过五个真实路口")
	result.merge({"reverse": reverse, "junctions": JUNCTIONS})
	print("M3_JUNCTION ", JSON.stringify(result))

func _project(path: Network.Path, at: Vector3) -> float:
	var best := INF
	var station := 0.0
	for index in range(1, path.points.size()):
		var origin := path.points[index - 1]
		var edge := (path.points[index] - origin).slide(Vector3.UP)
		var offset := (at - origin).slide(Vector3.UP)
		var portion := clampf(offset.dot(edge) / maxf(edge.length_squared(), .0001), 0.0, 1.0)
		var distance := (offset - edge * portion).length_squared()
		if distance < best:
			best = distance
			station = lerpf(path.meters[index - 1], path.meters[index], portion)
	return station

func _ride_path(path: Network.Path, start: float, finish: float, target_speed: float, gates: PackedFloat32Array) -> Dictionary:
	var at := path.sample(start)
	at.y = _demo.world.height_at(at.x, at.z) + .17
	var heading := path.direction(start)
	_demo._place_bike(at, atan2(-heading.x, -heading.z))
	var traffic: Node = _demo.world.town_traffic.regional
	traffic._last_rider = at
	var controls := _demo._read_controls()
	controls.merge({"throttle": 0.0, "front": 0.0, "rear": 0.0, "steer": 0.0,
		"clutch": 0.0, "wheelie": false, "reverse": false}, true)
	_demo.test_controls = controls
	for frame in 10:
		await physics_frame
	_demo.model.gear = 3 if target_speed > 35.0 else 1
	_demo.model.speed_kph = target_speed
	var station := start
	var min_speed := INF
	var max_step := 0.0
	var air_ticks := 0
	var air_run := 0
	var max_lateral := 0.0
	var impacts := 0
	var impact_objects := PackedStringArray()
	var gate_count := 0
	var gate_edges := PackedFloat32Array()
	var last_y: float = _demo.bike.position.y
	for tick in 1700:
		at = _demo.bike.position
		traffic._last_rider = at
		var point := path.sample(station)
		var lateral := (at - point).slide(Vector3.UP).length()
		var ahead := path.sample(station + (12.0 if target_speed > 35.0 else 2.2)) - at
		var yaw := atan2(-ahead.x, -ahead.z)
		var error := wrapf(yaw - _demo.bike.rotation.y, -PI, PI)
		controls.steer = clampf(-error * (1.8 if target_speed > 35.0 else 2.1), -.66, .66) if tick > 0 else 0.0
		var speed: float = _demo.model.speed_kph
		controls.throttle = clampf(.15 + (target_speed - speed) * .07, 0.0, .7)
		controls.front = clampf((speed - target_speed - 2.0) * .025, 0.0, .16)
		await physics_frame
		station = _project(path, _demo.bike.position)
		max_lateral = maxf(max_lateral, lateral)
		max_step = maxf(max_step, absf(_demo.bike.position.y - last_y))
		last_y = _demo.bike.position.y
		min_speed = minf(min_speed, _demo.model.speed_kph)
		impacts += int(not _demo.collision_response.last_impact.is_empty())
		if impacts > 0:
			for index in _demo.bike.get_slide_collision_count():
				var hit := _demo.bike.get_slide_collision(index)
				var collider := hit.get_collider() as Node
				if collider != null:
					impact_objects.append(str(collider.get_path()))
		var supported := _demo.dynamics.front_contact.grounded and _demo.dynamics.rear_contact.grounded
		air_run = 0 if supported else air_run + 1
		air_ticks = maxi(air_ticks, air_run)
		if gate_count < gates.size() and station >= gates[gate_count] and lateral < 2.5:
			gate_count += 1
			gate_edges.append(_demo.world._road_sample(_demo.bike.position).w)
		if station >= finish or impacts > 0 or tick > 45 and _demo.model.speed_kph < 2.0:
			break
	_demo.test_controls = {}
	return {"finished": station >= finish, "at": _demo.bike.position, "travel_m": station - start,
		"min_speed": min_speed, "max_step": max_step, "air_ticks": air_ticks, "impacts": impacts,
		"gates": gate_count, "gate_edges": Array(gate_edges), "max_lateral": max_lateral, "impact_objects": impact_objects}

func _window_checks() -> void:
	_check(root.size == Vector2i(1280, 800) and root.use_taa
		and RenderingServer.get_current_rendering_method() == "forward_plus", "1280×800 Forward+ TAA")
	_check(DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SHOTS)) == OK, "截图目录")
	_demo.reset_bike()
	for frame in 3:
		await physics_frame
	await RenderingServer.frame_post_draw
	var hud_image := root.get_texture().get_image()
	_check_map(hud_image, true)
	var key := InputEventKey.new()
	key.keycode = KEY_M
	key.physical_keycode = KEY_M
	key.pressed = true
	Input.parse_input_event(key)
	await physics_frame
	key.pressed = false
	Input.parse_input_event(key)
	for frame in 5:
		await RenderingServer.frame_post_draw
	var atlas_image := root.get_texture().get_image()
	_check(_demo.atlas.visible and atlas_image.save_png(SHOTS + "m3_atlas.png") == OK, "M 键打开并保存 Atlas")
	_check_map(atlas_image, false)
	_demo.close_overlay()
	var traffic: Node = _demo.world.town_traffic.regional
	var forward := Vector3(.57, 0.0, .82)
	for preset in PRESETS.size():
		traffic._clear_active()
		traffic._rng.seed = 27426
		traffic._refresh_in = 0.0
		traffic._last_rider = Vector3.INF
		_demo.select_monterey_light(preset)
		_place_for_shot(Vector3(106.29, 0, 154.71), -forward)
		_demo.hud.hide()
		for frame in 190:
			await RenderingServer.frame_post_draw
		_save_shot("m3_" + PRESETS[preset])
		if preset == 0:
			_place_for_shot(Vector3(47, 0, 71), forward)
			for frame in 100:
				await RenderingServer.frame_post_draw
			_save_shot("m3_junction")
		_demo.hud.show()
		_place_for_shot(Vector3(6.60, 0, 13.20), forward)
		for frame in 180:
			await RenderingServer.frame_post_draw
		await _measure(PRESETS[preset], traffic)

func _place_for_shot(at: Vector3, heading: Vector3) -> void:
	var transform: Transform3D = _demo.world.road_recovery(at, heading)
	_demo._place_bike(transform.origin, transform.basis.get_euler().y)

func _save_shot(label: String) -> void:
	var frame := root.get_texture().get_image()
	_check(frame.get_size() == Vector2i(1280, 800) and frame.save_png(SHOTS + label + ".png") == OK, label)

func _check_map(image: Image, mini: bool) -> void:
	var chart := _demo.atlas.chart
	var hud := _demo.hud
	var canvas := hud.size if mini else _demo.atlas.size
	var scale := Vector2(image.get_size()) / canvas
	var center: Vector2 = hud.map_position.snapped(Vector2(20.0, 20.0))
	var offset := Vector2(canvas.x - 117, 197)
	var project := func(at: Vector2) -> Vector2:
		if mini:
			return offset + (at - center) * HUD.LOCAL_MAP_SCALE
		return chart.global_position + chart.screen(at)
	var frame := HUD.LOCAL_MAP_FRAME if mini else Rect2(Vector2.ZERO, chart.size)
	frame.position += offset if mini else chart.global_position
	frame = frame.grow(-12)
	var land_pixels := 0
	var sea_pixels := 0
	var road_pixels := 0
	var station_pixels := 0
	var green := Color("#3c5549") if mini else Chart.LAND
	for y in range(-610, 611, 20):
		for x in range(-610, 611, 20):
			var world_at := Vector2(x, y)
			var pixel: Vector2 = project.call(world_at)
			if not frame.has_point(pixel):
				continue
			var on_land: bool = _demo.world.land_polygons.any(func(polygon: PackedVector2Array) -> bool:
				return Geometry2D.is_point_in_polygon(world_at, polygon))
			var sampled := image.get_pixelv(Vector2i(pixel * scale))
			land_pixels += int(on_land and _similar(sampled, green, .035))
			sea_pixels += int(not on_land and sampled.b - sampled.g > .028 and sampled.g - sampled.r > .048)
	for route: Dictionary in _demo.world.routes:
		var points: PackedVector3Array = route.points
		for at: Vector3 in points:
			var pixel: Vector2 = project.call(Vector2(at.x, at.z))
			if frame.has_point(pixel) and _matches(image, pixel * scale, Color("#c9d9d6") if mini else Chart.ARTERIAL_INK, .21, 1):
				road_pixels += 1
	for station: Dictionary in _demo.world.terminals:
		var pixel: Vector2 = project.call(Vector2(station.at.x, station.at.z))
		if frame.has_point(pixel) and _matches(image, pixel * scale, Chart.ACCENT, .12, 4):
			station_pixels += 1
	var rider: Vector2 = project.call(hud.map_position if mini else chart.rider)
	var yaw: float = hud.map_yaw if mini else chart.yaw
	var tip := rider + Vector2(-sin(yaw), -cos(yaw)) * 6.0
	var rider_pixel := _matches(image, tip * scale, Chart.TEXT, .12, 2)
	_check(land_pixels > 10 and sea_pixels > 10 and road_pixels > 10 and station_pixels >= (1 if mini else 3)
		and rider_pixel, "地图像素验证海陆、路网、站点和骑手位置")
	print("M3_MAP ", JSON.stringify({"mini": mini, "land": land_pixels, "sea": sea_pixels,
		"roads": road_pixels, "stations": station_pixels, "rider": rider_pixel}))

func _similar(actual: Color, target: Color, tolerance: float) -> bool:
	return maxf(absf(actual.r - target.r), maxf(absf(actual.g - target.g), absf(actual.b - target.b))) <= tolerance

func _matches(image: Image, pixel: Vector2, tint: Color, tolerance: float, radius: int) -> bool:
	var center := Vector2i(pixel.round())
	for y in range(-radius, radius + 1):
		for x in range(-radius, radius + 1):
			var at := center + Vector2i(x, y)
			if Rect2i(Vector2i.ZERO, image.get_size()).has_point(at) and _similar(image.get_pixelv(at), tint, tolerance):
				return true
	return false

func _measure(label: String, traffic: Node) -> void:
	var controls := _demo._read_controls()
	controls.merge({"throttle": .73, "steer": 0.0, "front": 0.0, "rear": 0.0,
		"clutch": 0.0, "reverse": false, "wheelie": false}, true)
	_demo.test_controls = controls
	var times := PackedFloat64Array()
	var gpu_times := PackedFloat64Array()
	var render_cpu_times := PackedFloat64Array()
	var viewport := root.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(viewport, true)
	var mileage: float = _demo.total_distance
	var start := Time.get_ticks_usec()
	var last := start
	var minimum := 34
	var cars := 0
	print("M3_PERF_BEGIN ", label)
	while last - start < 8000000:
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		times.append((now - last) / 1000.0)
		gpu_times.append(RenderingServer.viewport_get_measured_render_time_gpu(viewport))
		render_cpu_times.append(RenderingServer.viewport_get_measured_render_time_cpu(viewport))
		last = now
		minimum = mini(minimum, traffic._cars.size())
		cars += traffic._cars.size()
	_demo.test_controls = {}
	RenderingServer.viewport_set_measure_render_time(viewport, false)
	times.sort()
	gpu_times.sort()
	render_cpu_times.sort()
	var p95 := times[ceili(times.size() * .95) - 1]
	var p99 := times[ceili(times.size() * .99) - 1]
	var distance: float = _demo.total_distance - mileage
	_check(p95 <= FRAME_LIMIT and minimum >= 15 and distance >= 30.0, "密车实窗整帧 P95")
	print("M3_PERF ", JSON.stringify({"preset": label, "p95_ms": p95, "p99_ms": p99, "metres": distance,
		"cars_min": minimum, "cars_avg": float(cars) / times.size(), "samples": times.size(),
		"gpu_p95_ms": gpu_times[ceili(times.size() * .95) - 1],
		"render_cpu_p95_ms": render_cpu_times[ceili(times.size() * .95) - 1],
		"video_mib": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576.0}))

func _check(condition: bool, label: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("M3 检查失败 · " + label)
