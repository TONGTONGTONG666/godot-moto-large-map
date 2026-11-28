extends SceneTree

const Demo := preload("res://scripts/ride_demo.gd")
const Scene := preload("res://ride_demo.tscn")
const Traffic := preload("res://scripts/regional_traffic.gd")
const Network := preload("res://scripts/regional_traffic_network.gd")
const STEP := 1.0 / 60.0
const SHOTS := "res://.runtime/monterey/shots"
const FILES := ["m2_day.png", "m2_sunset.png", "m2_night.png"]
const FIXTURE_RIDER := Vector3(2200.0, 12.0, 555.0)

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
	_demo.preferences_path = "res://.runtime/monterey/m2-test-preferences.cfg"
	root.add_child(_demo)
	_demo.set_physics_process(false)
	if not is_instance_valid(_demo.bike) or _demo.legacy_world:
		push_error("M2 需要有效的 Monterey 默认世界")
		quit(1)
		return
	await physics_frame
	await physics_frame
	_graph_and_course()
	_queues_and_formation()
	await _passing_replay(false)
	await _passing_replay(true)
	await _world_replay()
	await _live_lap()
	if windowed:
		await _window_tests()
	print("MONTEREY_M2_RESULT ", JSON.stringify({"checks": _checks, "failures": _failures, "windowed": windowed}))
	_demo.queue_free()
	await process_frame
	if windowed:
		for frame in 4:
			await RenderingServer.frame_post_draw
	quit(0 if _failures == 0 else 1)

func _graph_and_course() -> void:
	var traffic: Traffic = _demo.world.town_traffic.regional
	var graph := traffic.graph
	_check(graph.mapped_stops == 47, "47 个 GIS 停牌全部映射至通行车道")
	var centered := 0
	var contained := true
	var links := 0
	for lane: Network.Lane in graph.lanes:
		var road := graph.roads[lane.first.road]
		if road.centered_one_way:
			centered += 1
			for index in lane.path.points.size():
				var center_index := index if lane.forward else lane.path.points.size() - 1 - index
				var offset := Network.planar(lane.path.points[index] - road.center.points[center_index])
				var normal := road.miter[center_index].normalized()
				contained = contained and absf(offset.dot(normal)) + road.lane_width * .5 <= road.paved_half_width + .06
		for turn_id: int in lane.turns:
			var target := graph.lanes[graph.turns[turn_id].to_lane]
			if lane.last.source_node != target.first.source_node:
				links += 1
	_check(centered > 12 and contained, "单行车道含半车道宽度的包络在铺装路缘内")
	_check(links > 0, "GIS 短接缝在有向转弯图中可通行")
	_short_road(graph, "osm_690850016", "Cannery Row", 7.61, 1)
	_short_road(graph, "osm_1453251044", "Foam Street", 6.17, 0)
	var duel := _demo.street_duel
	var cycle := duel._circuit_lanes
	_check(duel._circuit != null and cycle.size() >= 4, "生成 Monterey 连续闭环")
	var legal := not cycle.is_empty()
	var passing_lanes := 0
	var clearance := BoxShape3D.new()
	clearance.size = Vector3(.76, .72, 2.05)
	if duel._circuit != null:
		for index in cycle.size():
			var lane := graph.lanes[cycle[index]]
			var turn_id := duel._circuit_turns[cycle[index]]
			var turn := graph.turns[turn_id]
			legal = legal and turn_id in lane.turns and turn.to_lane == cycle[(index + 1) % cycle.size()]
			if lane.gate - lane.start >= 48.0 and lane.neighbors.any(func(neighbor: int) -> bool:
					return duel._circuit_turns.has(neighbor)):
				passing_lanes += 1
		var path := duel._circuit.path
		var station := 0.0
		while station < path.length:
			var where := path.sample(station)
			var query := PhysicsShapeQueryParameters3D.new()
			query.shape = clearance
			query.collision_mask = 1
			query.transform = Transform3D(Basis.looking_at(path.direction(station)), where + Vector3.UP * .68)
			legal = legal and _demo.world.surface_at(where) == "铺装路面" \
				and _demo.world.get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty()
			station += .9
	_check(legal, "真实闭环有向转弯连续，全圈车身采样无建筑或路缘冲突")
	_check(passing_lanes > 0, "真实约战回路有可返回主线的同向超车道")
	print("M2_GRAPH ", JSON.stringify({"stops": graph.mapped_stops, "seam_turns": links,
		"centered_lanes": centered, "loop_lanes": cycle, "passing_lanes": passing_lanes,
		"lap_m": duel._circuit.path.length if duel._circuit else 0.0}))

func _short_road(graph: Network, source: String, label: String, length_m: float, reverse_lanes: int) -> void:
	var forward_count := 0
	var reverse_count := 0
	var connected := true
	var segment := ""
	for index in graph.lanes.size():
		var lane := graph.lanes[index]
		var road := graph.roads[lane.first.road]
		if not road.id.begins_with(source + "/") or absf(road.center.length - length_m) > .03:
			continue
		segment = road.id
		forward_count += int(lane.forward)
		reverse_count += int(not lane.forward)
		var entered := false
		for arm: Network.Arm in graph.nodes[lane.first.node].arms:
			for inbound: int in arm.inbound:
				if graph.lanes[inbound].last.road == lane.first.road:
					continue
				for turn_id: int in graph.lanes[inbound].turns:
					var turn := graph.turns[turn_id]
					if turn.from_lane == inbound and turn.to_lane == index:
						entered = entered or turn.path.points[-1].distance_to(lane.path.sample(lane.start)) < .01
		var exited := false
		for turn_id: int in lane.turns:
			var turn := graph.turns[turn_id]
			var target := graph.lanes[turn.to_lane]
			if turn.from_lane == index and target.first.road != lane.last.road and target.first.node == lane.last.node:
				exited = exited or turn.path.points[0].distance_to(lane.path.sample(lane.gate)) < .01
		connected = connected and entered and exited
	var passed := forward_count == (2 if reverse_lanes == 0 else 1) and reverse_count == reverse_lanes and connected
	_check(passed, "%s %.2f 米原始路段保留，所有合法方向可进入和驶出" % [label, length_m])
	print("M2_SHORT_ROAD ", JSON.stringify({"road": label, "segment": segment, "length_m": length_m,
		"forward_lanes": forward_count, "reverse_lanes": reverse_count, "connected": passed}))

func _fixture() -> Traffic:
	var traffic := Traffic.new()
	root.add_child(traffic)
	var start := Vector3(1500, 12, 555)
	var corner := start + Vector3(170, 0, 0)
	var exit := corner + Vector3(170, 0, 0)
	traffic.configure({"gis": true, "stops": [corner], "segments": [
		{"id": "test_entry", "from": "start", "to": "corner", "points": [start, corner],
			"width": 7.2, "lanes_forward": 2, "lanes_reverse": 0, "lane_width": 3.6,
			"gis": true, "speed_kph": 48},
		{"id": "test_exit", "from": "corner", "to": "exit", "points": [corner, exit],
			"width": 7.2, "lanes_forward": 2, "lanes_reverse": 0, "lane_width": 3.6,
			"gis": true, "speed_kph": 48},
	]})
	traffic._refresh_in = 1000.0
	traffic._last_rider = FIXTURE_RIDER
	return traffic

func _car(traffic: Traffic, lane: int, station: float, speed: float, pace: float) -> Traffic.Car:
	var spawn := Network.Spawn.new()
	spawn.track = lane
	spawn.s = station
	spawn.at = traffic.graph.lanes[lane].path.sample(station)
	if not traffic._spawn_car(spawn):
		push_error("回放无法生成交通车辆")
		return null
	var car := traffic._cars[-1]
	car.speed = speed
	car.pace = pace
	return car

func _queues_and_formation() -> void:
	var traffic := _fixture()
	var leader := _car(traffic, 0, 35.0, 11.0, .9)
	var follower := _car(traffic, 1, 55.0, 11.0, .9)
	follower.s = 35.0
	traffic._place_car(follower)
	var overlap := 0.0
	var maximum := 0.0
	for tick in 300:
		traffic.step(STEP, FIXTURE_RIDER, true)
		var side_by_side := absf(follower.s - leader.s) < (leader.length + follower.length) * .5
		overlap = overlap + STEP if side_by_side else 0.0
		maximum = maxf(overlap, maximum)
	_check(maximum <= 3.0 and maximum > 0.0, "自由流同向并排在 3 秒内拉开")
	var snapshot := traffic.lane_snapshot()
	_check(snapshot.is_read_only() and snapshot[0].is_read_only() and snapshot[0][0].is_read_only(),
		"世界、车道、车辆三层快照均只读")
	traffic._clear_active()
	traffic._refresh_in = 1000.0
	traffic._last_rider = FIXTURE_RIDER
	var gate := traffic.graph.lanes[0].gate
	var entry := traffic.graph.lanes[2].start
	var waiting := _car(traffic, 0, gate - 22.0, 9.0, 1.0)
	var blocked := _car(traffic, 2, entry + 4.0, 0.0, 0.0)
	var entered_early := false
	for tick in 320:
		traffic.step(STEP, FIXTURE_RIDER, true)
		entered_early = entered_early or waiting.reserved or waiting.in_turn
	_check(not entered_early and waiting.speed < .18 and waiting.stopped >= .85,
		"堵住出口时零抢入，停牌前停车")
	var dwell := waiting.stopped
	blocked.pace = 1.0
	var passed := false
	for tick in 440:
		traffic.step(STEP, FIXTURE_RIDER, true)
		passed = passed or (waiting.lane == 2 and waiting.release_at < 0.0)
	_check(passed and traffic._exit_claims.is_empty(), "出口疏通后放行，车尾清空后释放")
	print("M2_QUEUE ", JSON.stringify({"overlap_s": maximum, "dwell_s": dwell, "premature_entry": entered_early,
		"cleared": passed}))
	traffic.free()

func _passing_replay(double_blocked: bool) -> void:
	var traffic := _fixture()
	var leader := _car(traffic, 0, 63.0, 2.6 if not double_blocked else 0.0, .20 if not double_blocked else 0.0)
	var blocker: Traffic.Car
	if double_blocked:
		blocker = _car(traffic, 1, 77.0, 0.0, 0.0)
		blocker.s = 63.0
		traffic._place_car(blocker)
	var body := AnimatableBody3D.new()
	body.collision_layer = 0
	body.sync_to_physics = false
	traffic.add_child(body)
	var route: Dictionary[int, int] = {
		0: traffic.graph.lanes[0].turns[0], 1: traffic.graph.lanes[1].turns[0]}
	var rival := traffic.register_rival(body, 0, 41.0, route)
	rival.speed = 8.0
	rival.passing = true
	await physics_frame
	var dual := false
	var motion_peak := 0.0
	var gap := INF
	var origin := body.position
	for tick in 310:
		traffic.step(STEP, FIXTURE_RIDER, true)
		var snapshot := traffic.lane_snapshot()
		dual = dual or (snapshot.get(0, []).any(func(row: Dictionary) -> bool: return row.id == rival.id) \
			and snapshot.get(1, []).any(func(row: Dictionary) -> bool: return row.id == rival.id))
		motion_peak = maxf(motion_peak, origin.distance_to(body.position))
		origin = body.position
		if rival.lane == 0 and rival.destination_lane < 0:
			gap = minf(gap, leader.s - rival.s - (leader.length + rival.length) * .5)
	if double_blocked:
		_check(rival.lane == 0 and rival.destination_lane < 0 and rival.speed < .18 and gap >= 2.0 and not dual,
			"双堵减速跟停，保留至少 2 米净距")
	else:
		_check(rival.lane == 1 and rival.s > leader.s + leader.length and dual and motion_peak < .35,
			"空道平滑超车，变道期间双占，逐帧位移连续")
	print("M2_PASS ", JSON.stringify({"double_blocked": double_blocked, "dual_occupancy": dual,
		"last_lane": rival.lane, "rival_mps": rival.speed, "gap_m": gap if is_finite(gap) else null, "max_tick_m": motion_peak}))
	if double_blocked:
		var stopped := rival.speed < .001 and rival.lane == 0 and rival.destination_lane < 0 and not dual
		var leader_transform := leader.body.global_transform
		traffic._retire_car(traffic._cars.find(blocker))
		await physics_frame
		var collision_free := true
		var opened_dual := false
		var source_released := false
		var recovery_peak := 0.0
		var clearance := BoxShape3D.new()
		clearance.size = Vector3(.76, .72, 2.05)
		var query := PhysicsShapeQueryParameters3D.new()
		query.shape = clearance
		query.collision_mask = 1
		for tick in 330:
			traffic.step(STEP, FIXTURE_RIDER, true)
			var snapshot := traffic.lane_snapshot()
			var has_source: bool = snapshot.get(0, []).any(func(row: Dictionary) -> bool: return row.id == rival.id)
			var has_target: bool = snapshot.get(1, []).any(func(row: Dictionary) -> bool: return row.id == rival.id)
			opened_dual = opened_dual or (has_source and has_target)
			source_released = rival.lane == 1 and rival.destination_lane < 0 and has_target and not has_source
			query.transform = Transform3D(body.global_basis, body.global_position + Vector3.UP * .68)
			collision_free = collision_free and root.world_3d.direct_space_state.intersect_shape(query, 1).is_empty()
			recovery_peak = maxf(recovery_peak, origin.distance_to(body.position))
			origin = body.position
		var leader_held := leader in traffic._cars and leader.speed == 0.0 and leader.body.global_transform == leader_transform
		var passed := rival.s - rival.length * .5 > leader.s + leader.length * .5
		_check(stopped and leader_held and opened_dual and source_released and passed and collision_free and recovery_peak < .35,
			"双堵停稳后仅邻道放行，原道车静止，对手无碰撞超越并释放原道")
		print("M2_PASS_RECOVERY ", JSON.stringify({"stopped": stopped, "leader_held": leader_held,
			"dual_occupancy": opened_dual, "source_released": source_released, "passed": passed,
			"collision_free": collision_free, "max_tick_m": recovery_peak}))
	traffic.free()

func _world_replay() -> void:
	var duel := _demo.street_duel
	if duel._circuit == null:
		return
	var traffic: Traffic = _demo.world.town_traffic.regional
	traffic._clear_active()
	traffic._rng.seed = 27426
	var path := duel._circuit.path
	var first_lane: int = duel._circuit_lanes[0]
	var lane := traffic.graph.lanes[first_lane]
	var start := minf(12.0, (lane.gate - lane.start) * .2)
	var point := path.sample(start)
	var forward := path.direction(start)
	_demo._place_bike(point, atan2(-forward.x, -forward.z))
	await physics_frame
	duel.step(STEP, point, forward, 0.0, true)
	_check(not traffic._rivals.is_empty(), "真实回路近处生成可挑战对手")
	if traffic._rivals.is_empty():
		return
	var graph := traffic.graph
	var actor := traffic._rivals[0]
	var slow: Traffic.Car
	var before := _demo.economy.balance
	for neighbor: int in lane.neighbors:
		var station := graph.parallel_station(first_lane, neighbor, lane.start + start + 7.0)
		slow = _car(traffic, neighbor, station, 0.0, 0.0)
		break
	if slow == null:
		slow = _car(traffic, first_lane, lane.start + start + 7.0, 0.0, 0.0)
	var initial := slow.body.global_transform
	var identity := slow.id
	_demo.honk_or_challenge()
	_check(duel.is_active() and _demo.street_life._cars.is_empty() and slow.id == identity \
		and slow in traffic._cars and initial == slow.body.global_transform, "正式鸣笛入口开赛，社会车 ID 与位姿保持")
	if not duel.is_active():
		return
	# 按赛道连续送入轨迹，使用正式结算入口验证奖金只发一笔。
	var finish: float = duel._race.length
	var race_start: float = duel._race.start
	var previous := 0.0
	for step in range(1, ceili(finish) + 4):
		var at := duel._circuit.sample(race_start + step)
		var result := duel.step(STEP, at, duel._circuit.tangent(race_start + step), 60.0, true)
		_demo._settle_street_duel(result)
		if result.finished:
			_demo._settle_street_duel(result)
			break
		if duel._race == null:
			break
		previous = duel._race.player
	_check(not duel.is_active() and _demo.economy.balance == before + 450, "连续过线且重复消费结果仅结算一次奖金")
	print("M2_RACE ", JSON.stringify({"actor_id": actor.id, "slow_id": identity, "finish_m": finish,
		"pre_finish_m": previous, "cash_delta": _demo.economy.balance - before}))
	_demo.economy.balance = before
	for rider in duel._riders:
		duel._detach_actor(rider, true)
		rider.node.hide()
	traffic._clear_active()

func _live_lap() -> void:
	var duel := _demo.street_duel
	if duel._circuit == null:
		return
	var traffic: Traffic = _demo.world.town_traffic.regional
	var graph := traffic.graph
	var lane_id: int = duel._circuit_lanes[0]
	var lane := graph.lanes[lane_id]
	var rider := duel._riders[2]
	rider.road = duel._circuit
	rider.station = 2.0
	_demo._place_bike(Vector3(2300, 40, 2000), 0.0)
	await physics_frame
	await physics_frame
	rider.actor = traffic.register_rival(rider.node, lane_id, lane.start + 2.0, duel._circuit_turns)
	rider.node.show()
	var far := Vector3(2300, 0, 0)
	traffic._refresh_in = 1000.0
	traffic._last_rider = far
	var last := 2.0
	var continuous := true
	var covered := {}
	var peak := 0.0
	var elapsed := 0.0
	for tick in 18000:
		var before := rider.node.position
		traffic.step(STEP, far, true)
		duel._drive(rider, STEP, 0.0)
		elapsed += STEP
		covered[rider.actor.lane] = true
		peak = maxf(peak, rider.node.position.distance_to(before))
		continuous = continuous and rider.station >= last - .1
		last = rider.station
		if last > duel._circuit.path.length + 2.0:
			break
	_check(continuous and peak < .4 and last > duel._circuit.path.length + 2.0 \
		and covered.size() == duel._circuit_lanes.size(), "对手沿实际车道、停牌与预约跑完闭环，未倒退或瞬移")
	print("M2_LIVE_LAP ", JSON.stringify({"metres": last - 2.0, "lanes": covered.size(),
		"duration_s": elapsed, "peak_tick_m": peak, "last_lane": rider.actor.lane,
		"last_station": rider.actor.s, "last_speed": rider.actor.speed}))
	duel._detach_actor(rider, true)
	rider.node.hide()
	traffic._clear_active()

func _window_tests() -> void:
	_check(root.size == Vector2i(1280, 800) and root.use_taa \
		and RenderingServer.get_current_rendering_method() == "forward_plus", "1280×800 Forward+ TAA")
	_check(_demo.world._probes.is_empty(), "启用无反射图集泄漏的兼容路径")
	var trees := get_nodes_in_group("monterey_street_tree")
	_check(trees.size() >= 4 and trees.all(func(tree: Node3D) -> bool:
		return _demo.world._road_sample(tree.position).w >= 2.6), "街区行道树避让道路和站台")
	print("M2_STREET trees=", trees.size())
	_check(DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SHOTS)) == OK, "截图目录")
	_demo.reset_bike()
	await physics_frame
	_check(_demo.open_garage(), "实窗车库可打开")
	for frame in 12:
		await RenderingServer.frame_post_draw
	_demo.close_overlay()
	var traffic: Traffic = _demo.world.town_traffic.regional
	var heading := Vector3(.57, 0.0, .82)
	for preset in FILES.size():
		traffic._clear_active()
		traffic._rng.seed = 27426
		traffic._refresh_in = 0.0
		traffic._last_rider = Vector3.INF
		_demo.select_monterey_light(preset)
		var shot: Transform3D = _demo.world.road_recovery(Vector3(106.29, 0.0, 154.71), -heading)
		_demo._place_bike(shot.origin, shot.basis.get_euler().y)
		_demo.hud.hide()
		_demo.set_physics_process(true)
		for frame in 190:
			await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		_check(image.get_size() == Vector2i(1280, 800) and image.save_png(SHOTS.path_join(FILES[preset])) == OK,
			"Monterey 同机位截图 " + FILES[preset])
		_demo.hud.show()
		var start: Transform3D = _demo.world.road_recovery(Vector3(6.60, 0, 13.20), heading)
		_demo._place_bike(start.origin, start.basis.get_euler().y)
		for frame in 180:
			await RenderingServer.frame_post_draw
		await _measure(FILES[preset], traffic)

func _measure(label: String, traffic: Traffic) -> void:
	var times := PackedFloat64Array()
	var motion := 0.0
	var previous := _demo.bike.position
	var controls := _demo._read_controls()
	controls.merge({"throttle": .73, "steer": 0.0, "front": 0.0, "rear": 0.0,
		"clutch": 0.0, "reverse": false, "wheelie": false}, true)
	_demo.test_controls = controls
	var total_cars := 0
	var minimum := Traffic.MAX_CARS
	var start := Time.get_ticks_usec()
	var last := start
	while last - start < 8000000:
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		times.append((now - last) / 1000.0)
		last = now
		var at := _demo.bike.position
		motion += at.distance_to(previous)
		previous = at
		minimum = mini(minimum, traffic._cars.size())
		total_cars += traffic._cars.size()
	_demo.test_controls = {}
	times.sort()
	var p95 := times[ceili(times.size() * .95) - 1]
	var p99 := times[ceili(times.size() * .99) - 1]
	print("M2_PERF ", JSON.stringify({"shot": label, "samples": times.size(), "p95_ms": snappedf(p95, .01),
		"p99_ms": snappedf(p99, .01), "live_cars_min": minimum, "live_cars_avg": float(total_cars) / times.size(),
		"metres": snappedf(motion, .01), "renderer_video_mib": RenderingServer.get_rendering_info(
			RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576.0}))
	_check(p95 <= 11.0 and minimum >= 15 and motion >= 30.0, label + " 密车实骑帧时、车流与移动距离")

func _check(condition: bool, label: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("M2 检查失败 · " + label)
