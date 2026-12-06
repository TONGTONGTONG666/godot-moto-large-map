extends "res://tests/run_monterey_m4_tests.gd"

const CAPTURES := "res://.runtime/tmp/"

func _check(condition: bool, label: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("M5 检查失败 · " + label)

func _run() -> void:
	var windowed := DisplayServer.get_name() != "headless"
	Engine.max_fps = 0
	if windowed:
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	_demo = Scene.instantiate()
	_demo.testing = true
	_demo.preferences_path = CAPTURES + "m5-preferences.cfg"
	root.add_child(_demo)
	await physics_frame
	await physics_frame
	var traffic: Traffic = _demo.world.town_traffic.regional
	traffic._clear_active()
	traffic._refresh_in = INF
	if not windowed or not OS.get_cmdline_user_args().has("--monterey-render-only"):
		_material_checks(OS.get_cmdline_user_args().has("--monterey-clay"))
		_check_world()
		_check_loops(traffic)
		traffic._clear_active()
		traffic._refresh_in = INF
		await _curb_replay(0)
		for reverse: bool in [false, true]:
			await _junction_replay(reverse, 0)
		await _arch_replay()
	var inherited_checks := _checks
	_demo.world._build_streetscape()
	_check_ground()
	_check_boundary()
	_check_scenery()
	_check_lamps()
	if not windowed or inherited_checks > 0:
		await _check_landmark_travel()
	if windowed:
		await _capture_m5(traffic)
	print("MONTEREY_M5_RESULT ", JSON.stringify({"checks": _checks, "m4_checks": inherited_checks,
		"failures": _failures, "windowed": windowed}))
	_demo.queue_free()
	await process_frame
	if windowed:
		for frame in 4:
			await RenderingServer.frame_post_draw
	quit(int(_failures > 0))

func _check_ground() -> void:
	var world := _demo.world
	var terrain := world.find_child("MontereyTerrain", true, false) as MeshInstance3D
	var ground: ShaderMaterial = world._materials["monterey_coastal_rock"]
	var bound := false
	for index in terrain.mesh.get_surface_count():
		if terrain.get_surface_override_material(index) == ground:
			bound = true
	_check(bound and ground.shader.resource_path == "res://assets/monterey/monterey_ground.gdshader", "海岸混合着色器绑定地形槽位")
	var uniforms := ground.shader.get_shader_uniform_list()
	_check(uniforms.any(func(parameter: Dictionary) -> bool: return parameter.name == "weather_surface_state")
		and world.weather_surface_materials().has(ground), "地面参与天气湿度和积雪更新")
	var mask: Texture2D = ground.get_shader_parameter("building_edges")
	var data := mask.get_image().get_data().slice(0, mask.get_width() * mask.get_height())
	_check(data.has(0) and data.has(255) and data.has(156), "建筑边缘石板遮罩有留白、墙线与过渡")

func _check_scenery() -> void:
	var world := _demo.world
	var trees: Array = world.find_children("StreetTree*", "MultiMeshInstance3D", true, false)
	var height_min := INF
	var height_max := 0.0
	for site: Dictionary in world._scenery_sites:
		if site.kind == "street_tree":
			height_min = minf(height_min, site.scale)
			height_max = maxf(height_max, site.scale)
	var main_streets: Array = world.STREET_NAMES.slice(0, 8)
	_check(not trees.is_empty() and world.street_tree_count >= 180 and height_min >= 1.019 and height_max <= 1.421
		and main_streets.all(func(street: String) -> bool: return world.street_tree_roads.get(street, 0) > 0),
		"八条核心街道均有高大乔木且总量至少180棵")
	_check(world.shore_prop_count - world.shore_rock_count >= 380 and world.shore_rock_count > 20, "岸岩与坡地林灌成片")
	_check(world.cafe_count >= 18 and world.cafe_count <= 26 and world.railing_count > 12, "露天咖啡座与临海木栏")
	_check(world.yacht_count >= 10 and world.yacht_count <= 14 and world.gull_count > 8, "近海白帆和盘旋海鸥")
	var collisions := []
	var water_misses := []
	var parked := get_nodes_in_group("monterey_parked_car")
	for site: Dictionary in world._scenery_sites:
		var at: Vector3 = site.at
		var radius: float = site.radius
		var motion_margin := 9.2 if site.kind == "gull" else 0.0
		var minimum: float = world._road_edge_clearance(at)
		for terminal: Dictionary in world.terminals:
			var delta: Vector3 = terminal.at - at
			if delta.slide(Vector3.UP).length() < 7.5 + radius:
				collisions.append(site)
		for car: StaticBody3D in parked:
			var footprint := car.get_child(0) as CollisionShape3D
			var half := (footprint.shape as BoxShape3D).size * .5
			var local := car.to_local(at)
			var edge := Vector2(maxf(0.0, absf(local.x) - half.x), maxf(0.0, absf(local.z) - half.z))
			if edge.length() < radius:
				collisions.append(site)
		if minimum < radius + motion_margin + .13:
			collisions.append(site)
		if site.kind == "yacht" and (not world._open_water(at, radius) or at.y != world.SEA_LEVEL):
			water_misses.append(site)
	_check(collisions.is_empty() and water_misses.is_empty(), "景致占地和游艇水域避开道路与全部泊位")
	var batches: Array = world.find_children("*", "MultiMeshInstance3D", true, false)
	_check(not batches.is_empty() and batches.all(func(batch: MultiMeshInstance3D) -> bool:
		return batch.get_child_count() == 0), "景致使用无碰撞 MultiMesh 批次")
	print("M5_SCENERY ", JSON.stringify({"street_trees": world.street_tree_count, "street_tree_roads": world.street_tree_roads,
		"tree_scale_min": height_min, "tree_scale_max": height_max, "shore_rocks": world.shore_rock_count,
		"park_plants": world.shore_prop_count - world.shore_rock_count, "shore_props": world.shore_prop_count,
		"cafes": world.cafe_count, "railings": world.railing_count, "yachts": world.yacht_count, "gulls": world.gull_count,
		"lamp_posts": world._lamp_sites.size(), "intrusions": collisions.size(), "water_misses": water_misses.size()}))
	for index in mini(8, collisions.size()):
		print("M5_SCENERY_INTRUSION ", collisions[index])

func _check_boundary() -> void:
	var world := _demo.world
	var backdrop := world.get_node_or_null("MontereyHorizonBackdrop") as MeshInstance3D
	var sea := world.get_node_or_null("MontereyBay") as MeshInstance3D
	var sea_extent := sea.get_aabb().size if sea != null else Vector3.ZERO
	_check(sea_extent.x >= 8000.0 and sea_extent.z >= 8000.0
		and _demo.camera.far >= 8000.0, "海洋覆盖八公里以上且镜头远裁剪面同步扩展")
	_check(world._environment.fog_mode == Environment.FOG_MODE_DEPTH and world._environment.fog_depth_begin == 550.0,
		"海岸深度雾从550米开始")
	if backdrop == null:
		_check(false, "远景半岛环带存在")
		return
	var arrays := backdrop.mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var triangles: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var ring_size := vertices.size() / int(world.HORIZON_RINGS.size())
	var terrain: PackedVector3Array = world._terrain_mesh.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var seam := {}
	for local: Vector3 in terrain:
		var point: Vector3 = world._terrain_mesh.global_transform * local
		if world._boundary_distance(Vector2(point.x, point.z), world.bounds) < .02:
			seam[Vector2i(roundi(point.x), roundi(point.z))] = point.y
	var error := 0.0
	for index in ring_size:
		var point := vertices[index]
		error = maxf(error, absf(point.y - float(seam.get(Vector2i(roundi(point.x), roundi(point.z)), INF))))
	var peak := 0.0
	var east_peak := -INF
	var cardinal := [0.0, 0.0, 0.0, 0.0]
	for index in range(ring_size, vertices.size()):
		var point := vertices[index]
		peak = maxf(peak, point.y)
		var from := vertices[index % ring_size]
		if point.distance_to(from) < 700.0:
			continue
		var direction := (point - from).slide(Vector3.UP).normalized()
		for quarter in 4:
			var facing := Vector3.RIGHT.rotated(Vector3.UP, quarter * PI / 2.0)
			if direction.dot(facing) > .94:
				cardinal[quarter] = maxf(cardinal[quarter], point.y)
		if direction.x > .94:
			east_peak = maxf(east_peak, point.y)
	_check(error < .01 and triangles.size() < 160000 and triangles.size() >= ring_size * 6 and backdrop.get_child_count() == 0
		and backdrop.material_override == world._materials["monterey_coastal_rock"], "单网格无碰撞远山与原地形边缘逐顶点贴合")
	_check(peak >= 135.0 and peak <= 220.0 and east_peak < world.SEA_LEVEL
		and cardinal[1] >= 45.0 and cardinal[2] >= 45.0 and cardinal[3] >= 45.0,
		"西、南、北均有可见山脊，东方沉入海湾")
	var borders := {}
	var road_mesh := world.find_child("MontereyRoads", true, false) as MeshInstance3D
	var roads_within := true
	for surface in road_mesh.mesh.get_surface_count():
		var points: PackedVector3Array = road_mesh.mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]
		for local: Vector3 in points:
			var point := road_mesh.global_transform * local
			if not world.bounds.grow(.02).has_point(Vector2(point.x, point.z)):
				roads_within = false
				break
	var batches := {}
	for label: String in ["RoadEndBarricade", "RoadEndMarker", "RoadEndHedge"]:
		batches[label] = world.find_children(label + "*", "MultiMeshInstance3D", true, false).size()
	var sealed := 0
	var clear := true
	var space := world.get_world_3d().direct_space_state
	for entry: Dictionary in world._boundary_ends:
		var at: Vector3 = entry.at
		if world._boundary_distance(Vector2(at.x, at.z), world.bounds) <= 24.02:
			borders[entry.road] = true
			sealed += int(not entry.shoulder_only)
		var beam := at + Vector3.UP
		var ray := PhysicsRayQueryParameters3D.create(beam - Vector3(entry.forward) * 2.0,
			beam + Vector3(entry.forward) * 2.0, 1)
		var hit := space.intersect_ray(ray)
		clear = clear and hit.is_empty()
	_check(roads_within and borders.size() >= 10 and sealed >= 6
		and clear and world.has_node("RoadEndAsphalt") and batches.values().all(func(count: int) -> bool: return count > 0),
		"边界道路视觉已裁齐并部署护栏、指示柱与绿篱")
	_check(world._horizon_lights.multimesh.instance_count > 0 and not world._horizon_lights.visible, "远岸灯火白天关闭")
	_demo.select_monterey_light(2)
	_check(world._horizon_lights.visible, "远岸灯火在夜间开启")
	_demo.select_monterey_light(0)
	var traffic: Traffic = world.town_traffic.regional
	var refresh: float = traffic._refresh_in
	traffic._refresh_in = 0.0
	var rider: Vector3 = world.spawn_position
	traffic.step(.016, rider, true)
	var traffic_visibility := not traffic._cars.is_empty()
	if traffic_visibility:
		var car: Traffic.Car = traffic._cars[0]
		var original := car.body.position
		car.body.position.x = world.bounds.end.x + 10.0
		world.town_traffic._update_boundary_visibility()
		traffic_visibility = not car.body.visible
		car.body.position = original
		world.town_traffic._update_boundary_visibility()
		traffic_visibility = traffic_visibility and traffic._cars.has(car) and car.body.visible
	traffic._clear_active()
	traffic._refresh_in = refresh
	_check(traffic_visibility, "越界车身隐藏且循环交通保留")
	print("M5_BOUNDARY ", JSON.stringify({"triangles": triangles.size() / 3, "seam_m": error, "ridge_peak_m": peak,
		"cardinal_peak_m": cardinal, "sea_m": sea_extent.x, "far_m": _demo.camera.far,
		"shore_lights": world._horizon_lights.multimesh.instance_count, "ends": world._boundary_ends.size(), "sealed": sealed,
		"roads": borders.keys(), "road_batches": batches, "roads_within": roads_within, "lane_clear": clear}))

func _check_lamps() -> void:
	var world := _demo.world
	_demo.select_monterey_light(2)
	world.set_night_level(1.0)
	var active := []
	for probe: Vector3 in [world.spawn_position, Vector3(104, world.height_at(104, 151), 151), world.spawn_position]:
		world.update_streaming(probe)
		var sites: Array = Array(world._lamp_sites).filter(func(site: Vector3) -> bool:
			return site.distance_to(probe) <= 78.0)
		sites.sort_custom(func(first: Vector3, second: Vector3) -> bool:
			return first.distance_squared_to(probe) < second.distance_squared_to(probe))
		var count := 0
		var exact := true
		for lamp: SpotLight3D in world._lamps:
			if not lamp.visible:
				continue
			exact = exact and count < sites.size() and lamp.position == sites[count] and not lamp.shadow_enabled \
				and is_equal_approx(lamp.light_energy, 6.2) and is_equal_approx(lamp.spot_range, 24.0) \
				and is_equal_approx(lamp.spot_angle, 68.0) and lamp.light_color.is_equal_approx(Color("#ffc985"))
			count += 1
		_check(exact and count == 12 and world._lamps.size() == 12, "暖金夜灯绑定78米内最近的12处灯位")
		active.append(count)
	_demo.select_monterey_light(0)
	_check(world._lamps.all(func(lamp: SpotLight3D) -> bool: return not lamp.visible), "日间关闭流式光源")
	print("M5_LIGHTS ", JSON.stringify({"active": active, "pool": world._lamps.size()}))

func _check_landmark_travel() -> void:
	var world := _demo.world
	var atlas := _demo.atlas
	_check(atlas.places.size() >= 12 and world.landmarks.size() == 9 and atlas._tally[5] == 3, "Atlas 收录九个地标和三座原载客站")
	var results := []
	for site: Dictionary in world.landmarks:
		_demo.reset_bike()
		await _press_key(KEY_M)
		_select_atlas_place(site.at)
		await _press_key(KEY_ENTER)
		var routed: bool = _demo.navigation.destination.get("id") == site.id and _demo.navigation.active()
		if atlas.visible:
			_demo.close_overlay()
		await _press_key(KEY_M)
		_select_atlas_place(site.at)
		var selected: bool = atlas.candidate.get("id") == site.id
		await _press_key(KEY_T)
		var impacts := 0
		var grounded := 0
		for frame in 36:
			await physics_frame
			impacts += int(not _demo.collision_response.last_impact.is_empty())
			grounded += int(_demo.bike.is_on_floor())
		var at := _demo.bike.position
		var distance := (at - Vector3(site.at)).slide(Vector3.UP).length()
		var clear := true
		for index in _demo.bike.get_slide_collision_count():
			var contact := _demo.bike.get_slide_collision(index)
			if contact.get_normal().y < .72:
				clear = false
		_check(routed and selected and not atlas.visible and grounded >= 26 and impacts == 0 and clear
			and distance < .85 and at.y > 1.0 and not world.outside_world(at), "导航并实测快旅落地 · " + site.id)
		results.append({"id": site.id, "at": at, "ground_ticks": grounded, "impacts": impacts,
			"wall_clear": clear, "routed": routed, "selected": selected, "offset_m": distance})
		_demo.navigation.clear()
	print("M5_FAST_TRAVEL ", JSON.stringify(results))

func _select_atlas_place(at: Vector3) -> void:
	var atlas := _demo.atlas
	atlas.chart.center = Vector2(at.x, at.z)
	atlas.chart.pointer = atlas.chart.screen(Vector2(at.x, at.z))
	atlas._update_candidate()

func _press_key(code: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = true
	Input.parse_input_event(event)
	await physics_frame
	await physics_frame
	event.pressed = false
	Input.parse_input_event(event)
	await physics_frame

func _capture_m5(traffic: Traffic) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(CAPTURES))
	var viewpoints := [
		["m5-day", Vector3(21, 0, 34), Vector3(-.57, 0, -.82), 0],
		["m5-night", Vector3(21, 0, 34), Vector3(-.57, 0, -.82), 2],
	]
	for view: Array in viewpoints:
		_demo.select_monterey_light(view[3])
		_place_for_shot(view[1], view[2])
		_demo.hud.hide()
		for frame in 38:
			await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		_check(not image.is_empty() and image.save_png(CAPTURES + view[0] + ".png") == OK, "渲染截图 · " + view[0])
	var photo := Camera3D.new()
	photo.fov = 68.0
	_demo.world.add_child(photo)
	_demo.select_monterey_light(0)
	_place_for_shot(Vector3(-118, 0, -166), Vector3(-.59, 0, -.81))
	photo.position = Vector3(91, 23, -137)
	photo.look_at(Vector3(-50, 1.4, -112))
	photo.make_current()
	for frame in 48:
		await RenderingServer.frame_post_draw
	var coast := root.get_texture().get_image()
	_check(not coast.is_empty() and coast.save_png(CAPTURES + "m5-coast.png") == OK, "渲染截图 · 海湾与岸岩")
	_place_for_shot(Vector3(-578, 0, 498), Vector3(-1, 0, 1))
	photo.position = Vector3(-492, 91, 443)
	for view: Array in [["west", Vector3(-1300, 85, 443)], ["south", Vector3(-492, 85, 1250)],
			["north", Vector3(-492, 80, -480)], ["east", Vector3(370, 26, 281)]]:
		photo.look_at(view[1])
		for frame in 20:
			await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		_check(not image.is_empty() and image.save_png(CAPTURES + "m5-horizon-" + view[0] + ".png") == OK,
			"远景方向截图 · " + view[0])
	var boundary: Dictionary = _demo.world._boundary_ends[0]
	var approach: Vector3 = boundary.at - Vector3(boundary.forward) * 13.0
	photo.position = Vector3(approach.x, _demo.world.height_at(approach.x, approach.z) + 2.4, approach.z)
	photo.look_at(Vector3(boundary.at) + Vector3.UP * 1.1)
	for frame in 24:
		await RenderingServer.frame_post_draw
	var end := root.get_texture().get_image()
	_check(not end.is_empty() and end.save_png(CAPTURES + "m5-road-end.png") == OK, "人眼高度的道路收口截图")
	_demo.camera.make_current()
	photo.queue_free()
	_demo.select_monterey_light(2)
	_place_for_shot(Vector3(6.6, 0, 13.2), Vector3(.57, 0, .82))
	traffic._rng.seed = 27426
	traffic._refresh_in = 0.0
	var warmup_end := Time.get_ticks_msec() + 8000
	while traffic._cars.size() < traffic.MAX_CARS and Time.get_ticks_msec() < warmup_end:
		await RenderingServer.frame_post_draw
	await _measure_boundary_performance(traffic)

func _measure_boundary_performance(traffic: Traffic) -> void:
	var controls := _demo._read_controls()
	controls.merge({"throttle": .73, "steer": 0.0, "front": 0.0, "rear": 0.0,
		"clutch": 0.0, "reverse": false, "wheelie": false}, true)
	_demo.test_controls = controls
	var times := PackedFloat64Array()
	var gpu_times := PackedFloat64Array()
	var viewport := root.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(viewport, true)
	var start_distance: float = _demo.total_distance
	var start := Time.get_ticks_usec()
	var previous := start
	var cars := traffic.MAX_CARS
	var residents := traffic.MAX_CARS
	while previous - start < 8_000_000:
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		times.append((now - previous) / 1000.0)
		gpu_times.append(RenderingServer.viewport_get_measured_render_time_gpu(viewport))
		previous = now
		cars = mini(cars, traffic._cars.size())
		var staying := 0
		for car: Traffic.Car in traffic._cars:
			staying += int(car.cycle_home >= 0)
		residents = mini(residents, staying)
	_demo.test_controls = {}
	RenderingServer.viewport_set_measure_render_time(viewport, false)
	times.sort()
	gpu_times.sort()
	var percentile := ceili(times.size() * .95) - 1
	var p95 := times[percentile]
	var video_mib := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576.0
	var distance: float = _demo.total_distance - start_distance
	_check(p95 < 11.0 and video_mib <= 4096 and cars == traffic.MAX_CARS and residents >= 24 and distance >= 30.0,
		"夜间密车实骑 P95 小于11毫秒，显存和常驻车流满足配额")
	print("M5_BOUNDARY_PERF ", JSON.stringify({"p95_ms": p95, "gpu_p95_ms": gpu_times[percentile],
		"video_mib": video_mib, "min_cars": cars, "min_residents": residents, "metres": distance, "samples": times.size()}))
