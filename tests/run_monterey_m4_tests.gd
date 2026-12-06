extends "res://tests/run_monterey_m3_tests.gd"

const Traffic := preload("res://scripts/regional_traffic.gd")
const DENSE_LIMIT := 10.0

func _run() -> void:
	var windowed := DisplayServer.get_name() != "headless"
	var clay := OS.get_cmdline_user_args().has("--monterey-clay")
	Engine.max_fps = 0
	if windowed:
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	_demo = Scene.instantiate()
	_demo.testing = true
	_demo.preferences_path = "res://.runtime/monterey/m4/preferences.cfg"
	root.add_child(_demo)
	await physics_frame
	await physics_frame
	var traffic: Traffic = _demo.world.town_traffic.regional
	traffic._clear_active()
	traffic._refresh_in = INF
	_material_checks(clay)
	if not windowed:
		_check_world()
		_check_loops(traffic)
		traffic._clear_active()
		traffic._refresh_in = INF
		await _curb_replay(0)
		for reverse: bool in [false, true]:
			await _junction_replay(reverse, 0)
		await _arch_replay()
	else:
		await _capture_pack(traffic, clay)
	print("MONTEREY_M4_RESULT ", JSON.stringify({"checks": _checks, "failures": _failures, "windowed": windowed, "clay": clay}))
	_demo.queue_free()
	await process_frame
	if windowed:
		for frame in 4:
			await RenderingServer.frame_post_draw
	quit(int(_failures > 0))

func _material_checks(clay: bool) -> void:
	var world := _demo.world
	var assigned := {}
	for mesh: MeshInstance3D in world.find_children("*", "MeshInstance3D", true, false):
		if mesh.mesh == null:
			continue
		for index in mesh.mesh.get_surface_count():
			var material := mesh.mesh.surface_get_material(index)
			if material != null and mesh.get_surface_override_material(index) == world._materials.get(material.resource_name):
				assigned[material.resource_name] = true
	var slots := ["monterey_sidewalk_paver", "monterey_stone_plinth", "monterey_trim_dark", "monterey_storefront_glass",
		"monterey_upper_window", "monterey_sign_lightbox", "monterey_neon_arch"]
	_check(slots.all(func(slot: String) -> bool: return assigned.has(slot)), "七个导出材质槽都已覆写")
	var meshes: Array = world._chunks
	_check(not meshes.is_empty() and meshes.all(func(mesh: MeshInstance3D) -> bool:
		return (mesh.material_override == world._clay) if clay else mesh.material_override == null), "白模开关覆盖建筑与地标")

func _check_loops(traffic: Traffic) -> void:
	var graph := traffic.graph
	var main_roads := {}
	for lane: Network.Lane in graph.lanes:
		if lane.in_cycle:
			main_roads[graph.roads[lane.first.road].label] = true
	_check(main_roads.has("Cannery Row") and main_roads.has("Wave Street") and main_roads.has("Foam Street"), "主环覆盖三条主街")
	traffic._rng.seed = 27426
	traffic._refresh_in = 0.0
	var rider: Vector3 = _demo.world.spawn_position + Vector3(11.0, 3.0, -4.0)
	var previous := {}
	var laps := {}
	var passages := PackedInt32Array()
	passages.resize(6)
	var max_step := 0.0
	var dead := 0
	var illegal_edges := 0
	var residents := 0
	for tick in range(7200):
		traffic.step(.05, rider, true)
		residents = 0
		for car: Traffic.Car in traffic._cars:
			var pos := car.body.position
			var label := graph.roads[graph.lanes[car.lane].first.road].label
			if not graph.lanes[car.lane].can_reach_cycle:
				dead += 1
			if car.cycle_home >= 0:
				residents += 1
			if previous.has(car.id):
				var prior: Array = previous[car.id]
				max_step = maxf(max_step, pos.distance_to(prior[0]))
				if car.lane != int(prior[1]):
					var edge := int(prior[2])
					if edge < 0 or graph.turns[edge].to_lane != car.lane or not bool(prior[3]):
						illegal_edges += 1
					if car.lane == car.cycle_home:
						laps[car.id] = int(laps.get(car.id, 0)) + 1
				if label == "Cannery Row" and not car.in_turn and (pos.z - 57.0) * (prior[0].z - 57.0) < 0.0:
					passages[tick / 1200] += 1
			previous[car.id] = [pos, car.lane, car.turn, car.in_turn]
	var double_laps: Array = laps.values().filter(func(count: int) -> bool: return count >= 2)
	_check(residents >= 24 and double_laps.size() >= 3, "至少24辆常驻，同车至少三辆完成两圈")
	_check(Array(passages).all(func(count: int) -> bool: return count > 0), "主街监测断面每分钟来车")
	_check(dead == 0 and illegal_edges == 0 and max_step < 1.65, "全程合法边、无死胡同与瞬移")
	print("M4_TRAFFIC ", JSON.stringify({"residents": residents, "double_laps": double_laps.size(), "passages": Array(passages),
		"dead": dead, "illegal_edges": illegal_edges, "peak_tick_m": max_step, "laps": laps, "main_roads": main_roads.keys()}))

func _arch_replay() -> void:
	var path_points := PackedVector3Array()
	for id: String in CORRIDOR:
		var points: PackedVector3Array = _road(id).points.duplicate()
		points.reverse()
		path_points.append_array(points)
	var path := Network.Path.new(path_points)
	var spawn: Vector3 = _demo.world.spawn_position
	var forward: Vector3 = -_demo.world.get_spawn_transform().basis.z
	var targets := [spawn + forward * 19.5, spawn - forward * 68.0]
	var gates := PackedFloat32Array()
	var offset := 0.0
	var clearances := PackedFloat32Array()
	var space := _demo.world.get_world_3d().direct_space_state
	for at: Vector3 in targets:
		var along := _project(path, at)
		offset = maxf(offset, (path.sample(along) - at).slide(Vector3.UP).length())
		gates.append(along)
		at.y = _demo.world.height_at(at.x, at.z)
		var ray := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 1.0, at + Vector3.UP * 12.0, 1)
		var hit := space.intersect_ray(ray)
		var arch_hit: bool = not hit.is_empty() and hit.collider.get_parent().name == &"MontereyLandmarks"
		clearances.append(hit.position.y - at.y if arch_hit else 0.0)
	_check(Array(clearances).all(func(height: float) -> bool: return height >= 4.8), "两座拱门实际碰撞网净空至少4.8米")
	gates.sort()
	var result := await _ride_path(path, gates[0] - 8.0, gates[1] + 8.0, 38.0, gates)
	_check(result.finished and result.gates == 2 and result.impacts == 0 and result.air_ticks == 0
		and offset < 6.0, "实骑穿越两座拱门净空")
	result["arch_offset"] = offset
	result["clearances"] = Array(clearances)
	print("M4_ARCH ", JSON.stringify(result))

func _capture_pack(traffic: Traffic, clay: bool) -> void:
	_check(root.size == Vector2i(1280, 800) and root.use_taa
		and RenderingServer.get_current_rendering_method() == "forward_plus", "1280×800 Forward+ TAA")
	var world := _demo.world
	_check(world.street_tree_count >= 60 and world.street_tree_count <= 100
		and world.shore_prop_count >= 150 and world.shore_prop_count <= 220
		and world._lamps.size() == 4, "沿街植栽、坡地植栽和近灯预算")
	print("M4_SCENERY ", JSON.stringify({"trees": world.street_tree_count, "slope_props": world.shore_prop_count,
		"lamp_posts": world._lamp_sites.size()}))
	_demo.hud.hide()
	var spawn: Transform3D = world.get_spawn_transform()
	var heading := -spawn.basis.z
	if clay:
		_demo.select_monterey_light(1)
		_place_for_shot(spawn.origin - heading * 13.0, heading)
		for frame in 180:
			await RenderingServer.frame_post_draw
		var sun := world.find_children("*", "DirectionalLight3D", false, false)[0] as DirectionalLight3D
		sun.light_color = Color("#fff7eb")
		await RenderingServer.frame_post_draw
		await _save_shot("m4_clay")
		return
	for preset in PRESETS.size():
		traffic._clear_active()
		traffic._rng.seed = 27426
		_demo.select_monterey_light(preset)
		_check(is_equal_approx(world._sign.get_shader_parameter("energy"), [.2, .95, 1.85][preset])
			and is_equal_approx(world._neon.emission_energy_multiplier, [.3, 1.4, 2.4][preset]), "灯箱与拱门按档位发光")
		var photo_position := spawn.origin - heading * (96.0 if preset == 0 else 9.0)
		_place_for_shot(photo_position, heading)
		traffic._refresh_in = 0.0
		var photo_warmup := Time.get_ticks_msec() + 8000
		while traffic._cars.size() < traffic.MAX_CARS and Time.get_ticks_msec() < photo_warmup:
			await RenderingServer.frame_post_draw
		for frame in 160:
			await RenderingServer.frame_post_draw
		if preset == 0:
			var photo := Camera3D.new()
			_demo.world.add_child(photo)
			var side := heading.cross(Vector3.UP)
			photo.position = _demo.bike.position + Vector3.UP * 12.5 - side * 2.0
			var subject := spawn.origin - heading * 66.0 + side * 9.0 + Vector3.UP * 4.0
			photo.look_at(subject)
			photo.fov = 77.0
			photo.make_current()
			for frame in 35:
				await RenderingServer.frame_post_draw
			await _save_shot("m4_day")
			_demo.camera.make_current()
			photo.queue_free()
		else:
			await _save_shot("m4_" + PRESETS[preset])
		if preset == 2:
			_place_for_shot(spawn.origin + heading * 1.0, heading)
			for frame in 55:
				await RenderingServer.frame_post_draw
			await _save_shot("m4_arch")
		traffic._clear_active()
		traffic._rng.seed = 27426
		_place_for_shot(Vector3(6.6, 0.0, 13.2), Vector3(.57, 0.0, .82))
		traffic._refresh_in = 0.0
		var warmup_end := Time.get_ticks_msec() + 8000
		while traffic._cars.size() < traffic.MAX_CARS and Time.get_ticks_msec() < warmup_end:
			await RenderingServer.frame_post_draw
		await _measure_dense(PRESETS[preset], traffic)

func _measure_dense(label: String, traffic: Traffic) -> void:
	var controls := _demo._read_controls()
	controls.merge({"throttle": .73, "steer": 0.0, "front": 0.0, "rear": 0.0,
		"clutch": 0.0, "reverse": false, "wheelie": false}, true)
	_demo.test_controls = controls
	var times := PackedFloat64Array()
	var gpu_times := PackedFloat64Array()
	var render_cpu_times := PackedFloat64Array()
	var viewport := root.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(viewport, true)
	var distance: float = _demo.total_distance
	var start := Time.get_ticks_usec()
	var last := start
	var minimum := traffic.MAX_CARS
	var residents := traffic.MAX_CARS
	while last - start < 8000000:
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		times.append((now - last) / 1000.0)
		gpu_times.append(RenderingServer.viewport_get_measured_render_time_gpu(viewport))
		render_cpu_times.append(RenderingServer.viewport_get_measured_render_time_cpu(viewport))
		last = now
		minimum = mini(minimum, traffic._cars.size())
		var count := 0
		for car: Traffic.Car in traffic._cars:
			count += int(car.cycle_home >= 0)
		residents = mini(residents, count)
	_demo.test_controls = {}
	RenderingServer.viewport_set_measure_render_time(viewport, false)
	times.sort()
	gpu_times.sort()
	render_cpu_times.sort()
	var p95 := times[ceili(times.size() * .95) - 1]
	var p99 := times[ceili(times.size() * .99) - 1]
	var video_mib := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576.0
	var metres: float = _demo.total_distance - distance
	_check(p95 <= DENSE_LIMIT and video_mib <= 4096 and minimum == traffic.MAX_CARS and residents >= 24 and metres >= 30.0,
		"密车实骑满足帧时、显存和车辆配额")
	print("M4_PERF ", JSON.stringify({"preset": label, "p95_ms": p95, "p99_ms": p99, "samples": times.size(),
		"gpu_p95_ms": gpu_times[ceili(gpu_times.size() * .95) - 1],
		"render_cpu_p95_ms": render_cpu_times[ceili(render_cpu_times.size() * .95) - 1],
		"min_cars": minimum, "min_residents": residents, "video_mib": video_mib, "metres": metres}))

func _check(condition: bool, label: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("M4 检查失败 · " + label)
