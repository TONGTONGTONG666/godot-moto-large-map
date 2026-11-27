extends SceneTree

const Duel := preload("res://scripts/ride_street_duel.gd")
const StreetLife := preload("res://scripts/ride_street_life.gd")
const Vignettes := preload("res://scripts/world_life_vignettes.gd")
const World := preload("res://scripts/plugin_coast_world.gd")
const East := preload("res://scripts/east_routes.gd")
const PersonModel := preload("res://scripts/regional_traffic_person_model.gd")
const DT := 1.0 / 60.0
const RADIUS := 470.0

class TestRoad:
	extends Node3D
	var routes: Array[Dictionary] = []

	func _init() -> void:
		var points := PackedVector3Array()
		for index: int in 528:
			var angle := index * TAU / 528.0
			var at := Vector3(cos(angle), 0.0, sin(angle)) * RADIUS
			at.y = height_at(at.x, at.z) + .05
			points.append(at)
		routes.append({"id": "test_loop", "width": 8.0, "dirt": false, "closed": true, "points": points})

	func height_at(x: float, z: float) -> float:
		return 5.0 + sin(x * .014) * 1.2 + cos(z * .016) * .7

var _checks := 0
var _failures: Array[String] = []
var _metrics := {}

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	_check_duel()
	var world := World.new()
	root.add_child(world)
	var life := Vignettes.new()
	world.add_child(life)
	world.world_life = life
	life.add_lookout(world.global_transform * world.lookout_frame, World.Layout.road_height(-44.0) - .08)
	var mirror := world.mainland.scenery._east.get_node("East_mirror_pier") as Node3D
	life.add_mirror_reservoir(mirror.global_transform, East.LAKE, East.LAKE_RADII, East.LAKE_LEVEL, world.height_at)
	var street := StreetLife.new()
	world.add_child(street)
	street.setup(world)
	_check_live_roaming(world)
	_check_horn(world, street)
	_check_cheers(world, street, life)
	_check_regional_traffic(world, street)
	_check_meets(world, street, life)
	world.queue_free()
	await process_frame
	print("PACK_N_STREET ", JSON.stringify({"checks": _checks, "failures": _failures, "metrics": _metrics}))
	quit(0 if _failures.is_empty() else 1)

func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(message)
		push_error(message)

func _road_point(road: TestRoad, distance: float) -> Vector3:
	var angle := distance / RADIUS
	var at := Vector3(cos(angle), 0.0, sin(angle)) * RADIUS
	at.y = road.height_at(at.x, at.z) + .16
	return road.to_global(at)

func _direction(distance: float) -> Vector3:
	var angle := distance / RADIUS
	return Vector3(-sin(angle), 0.0, cos(angle))

func _check_duel() -> void:
	var road := TestRoad.new()
	road.position = Vector3(17, 2, -9)
	root.add_child(road)
	var duel := Duel.new()
	root.add_child(duel)
	duel.setup(road)
	duel.set_sound_enabled(false)
	var start := _road_point(road, 0.0)
	var forward := _direction(0.0)
	_check(not duel.trigger_horn_challenge(start, forward).started, "首次自由骑行更新之前不响应对决")
	var status := duel.step(DT, start, forward, 0.0, true)
	var racers := duel.active_rival_nodes()
	_check(racers.size() == 5, "合格道路附近生成五名漫游摩友")
	if racers.size() != 5:
		duel.free()
		road.free()
		return
	var names := {}
	var height_error := 0.0
	var max_lean := 0.0
	for racer: Node3D in racers:
		names[racer.get_meta("rival_name")] = true
		var at := road.to_local(racer.global_position)
		height_error = maxf(height_error, absf(at.y - road.height_at(at.x, at.z) - .045))
		var roll := absf((racer.get_node("LeanFrame") as Node3D).rotation.z)
		max_lean = maxf(roll, max_lean)
		_check(racer.global_transform.is_finite() and is_finite(roll) and _no_collision(racer), "漫游摩友姿态有限且无碰撞体")
	_check(names.size() == 5 and height_error < .001, "五名摩友有独立身份且贴合地形")
	_check(max_lean > .01 and max_lean <= deg_to_rad(28.0), "弯道产生有限的压弯角")
	_metrics["rider_height_error_m"] = height_error
	_metrics["initial_lean_deg"] = rad_to_deg(max_lean)
	var closest: Node3D = _named_rival(racers, status.nearby_rival_name)
	var far := closest.global_position + Vector3.UP * 34.15
	_check(not duel.trigger_horn_challenge(far, forward).started, "超过 34 米不会发起对决")
	var near := closest.global_position + Vector3.UP * 33.99
	_check(duel.trigger_horn_challenge(near, forward).started, "34 米范围边缘仍可发起对决")
	duel.cancel()
	var challenge := duel.trigger_horn_challenge(start, forward)
	_check(challenge.started and challenge.distance_m >= 1200.0 and challenge.distance_m <= 2000.0,
		"自由骑行时 34 米内可发起 1200 至 2000 米对决")
	if not challenge.started:
		duel.free()
		road.free()
		return
	_check(not duel.trigger_horn_challenge(start, forward).started, "活跃对决期间忽略重复发起")
	var gate := duel.get_node("StreetDuelFinish") as Node3D
	_check(gate.visible and gate.global_position == duel.get_status().finish_position and _no_collision(gate),
		"终点双色拱门与光柱随对决出现且无碰撞体")
	status = duel.step(DT, _road_point(road, challenge.distance_m + 2.0), forward, 0.0, true)
	_check(status.active and not status.finished and is_equal_approx(status.remaining_m, challenge.distance_m),
		"直接跳到终点跳过赛道进度时不会结算")
	var last := closest.global_position
	var max_hop := 0.0
	var travel := 0.0
	for frame: int in 3600:
		travel += 65.0 * DT
		status = duel.step(DT, _road_point(road, travel), _direction(travel), 234.0, true)
		max_hop = maxf(max_hop, last.distance_to(closest.global_position))
		last = closest.global_position
		if status.finished:
			break
	_check(max_hop > .20 and max_hop < 1.2, "对手持续追逐且无跨帧瞬移")
	_check(status.finished and status.won and status.reward_usd == 450 and not status.active and not gate.visible,
		"玩家率先跨越终点时正确发出一次胜利与 $450 结算")
	_metrics["duel_max_frame_travel_m"] = max_hop
	status = duel.step(DT, _road_point(road, travel), _direction(travel), 0.0, true)
	_check(not status.finished and status.reward_usd == 0, "下一帧清除结算，避免重复发奖")
	duel.setup(road)
	duel.step(DT, start, forward, 0.0, true)
	challenge = duel.trigger_horn_challenge(start, forward)
	_check(challenge.started, "可再次开始对决")
	for frame: int in 5400:
		status = duel.step(DT, start, forward, 0.0, true)
		if status.finished:
			break
	_check(status.finished and not status.won and status.reward_usd == 0 and status.lead_m < -1100.0,
		"玩家停留在起点时对手独立完赛，玩家判负")
	duel.setup(road)
	status = duel.step(DT, start, forward, 0.0, true)
	closest = _named_rival(duel.active_rival_nodes(), status.nearby_rival_name)
	last = closest.global_position
	_check(duel.trigger_horn_challenge(start, forward).started, "取消场景可发起对决")
	duel.cancel("玩家取消")
	status = duel.step(DT, start, forward, 0.0, true)
	_check(not duel.is_active() and not status.finished and status.notice == "玩家取消" and not gate.visible,
		"取消后立即撤下终点且清空结算")
	_check(duel.active_rival_nodes().size() == 5 and last.distance_to(closest.global_position) < .5,
		"取消后原对手从当前位置恢复漫游")
	duel.trigger_horn_challenge(start, forward)
	duel.step(DT, start, forward, 0.0, false)
	_check(not duel.is_active() and duel.active_rival_nodes().is_empty() \
		and not duel.trigger_horn_challenge(start, forward).started, "离开自由骑行后取消对决并隐藏车队")
	duel.free()
	road.free()

func _named_rival(racers: Array, nickname: String) -> Node3D:
	for racer: Node3D in racers:
		if racer.get_meta("rival_name") == nickname:
			return racer
	return null

func _check_live_roaming(world: World) -> void:
	var duel := Duel.new()
	world.add_child(duel)
	duel.setup(world)
	var points: PackedVector3Array = world.routes[0].points
	var first := points[100]
	duel.step(DT, first, (points[105] - first).normalized(), 66.0, true)
	_check(duel.active_rival_nodes().size() == 5, "真实环岛公路加载五名漫游摩友")
	for road: Dictionary in world.routes:
		if road.id == "mainland":
			points = road.points
			break
	var second := points[100]
	duel.step(.34, second, (points[105] - second).normalized(), 66.0, true)
	_check(duel.active_rival_nodes().size() == 5, "跨区域后车队流式重建于大陆公路")
	duel.free()

func _check_horn(world: World, street: StreetLife) -> void:
	var traffic := world.town_traffic
	var car: Node3D = traffic.cars[0].body
	var behind: Node3D = traffic.cars[1].body
	var out_of_range: Node3D = traffic.cars[2].body
	var player := Vector3(325, 20, -150)
	car.global_transform = Transform3D(Basis.IDENTITY, player + Vector3.FORWARD * 18.0)
	behind.global_transform = Transform3D(Basis.IDENTITY, player + Vector3.BACK * 11.0)
	out_of_range.global_transform = Transform3D(Basis.IDENTITY, player + Vector3.FORWARD * 32.01)
	car.show()
	behind.show()
	out_of_range.show()
	var exact := street.trigger_horn(player, Vector3.FORWARD)
	_check(exact.yielded == 1 and exact.reply_scheduled, "仅前方 32 米内车辆避让并安排回笛")
	var duplicate := street.trigger_horn(player, Vector3.FORWARD)
	_check(duplicate.yielded == 0 and not duplicate.reply_scheduled, "连按喇叭不会重复回笛")
	var flash := car.get_node_or_null("StreetHornFlash") as SpotLight3D
	var base := car.global_position
	var state := street.step(.08, player, 0.0, 0.0, 0.0, 0.0, 0.0)
	_check(flash != null and flash.visible and state.nearby_cars_yielded == 1, "首次灯闪和避让状态同步")
	street.step(.10, player, 0.0, 0.0, 0.0, 0.0, 0.0)
	_check(flash != null and not flash.visible, "车灯在两次短闪之间熄灭")
	street.step(.10, player, 0.0, 0.0, 0.0, 0.0, 0.0)
	_check(flash != null and flash.visible, "车灯完成第二次短闪")
	base += Vector3.FORWARD * 2.0
	car.global_position = base
	street.step(.30, player, 0.0, 0.0, 0.0, 0.0, 0.0)
	_check(is_equal_approx(car.global_position.x - base.x, .40) and car.global_position.z == base.z,
		"避让沿横向平滑偏移且保留交通系统的前进位移")
	street.step(.30, player, 0.0, 0.0, 0.0, 0.0, 0.0)
	_check(is_equal_approx(car.global_position.x - base.x, .40), "连续更新时横移不叠加")
	street.step(1.56, player, 0.0, 0.0, 0.0, 0.0, 0.0)
	_check(car.global_position.is_equal_approx(base), "避让结束后车辆恢复基准位置")
	_check(not street.trigger_horn(player, Vector3.FORWARD).reply_scheduled, "避让结束后的回笛冷却继续生效")
	street.step(1.10, player, 0.0, 0.0, 0.0, 0.0, 0.0)
	_check(street.trigger_horn(player, Vector3.FORWARD).reply_scheduled, "回笛冷却后可再次触发")
	_check(street.find_children("*", "AudioStreamPlayer3D", true, false).is_empty(), "无头环境保持静默")
	street.setup(world)
	car.hide()
	behind.hide()
	out_of_range.hide()

func _check_cheers(world: World, street: StreetLife, life: Vignettes) -> void:
	var walker: Variant = world.town_traffic.walkers[0].rig
	var player := Vector3(325, 20, -150)
	walker.body.global_position = player + Vector3.RIGHT * 28.01
	walker.body.show()
	var state := street.step(DT, player, 48.0, 11.0, .80, 0.0, 0.0)
	_check(state.cheer_notice.is_empty(), "超过 28 米的行人不响应特技")
	walker.body.global_position = player + Vector3.RIGHT * 28.0
	state = street.step(DT, player, 39.9, 10.9, .78, 11.9, 0.0)
	_check(state.cheer_notice.is_empty(), "特技阈值和高转触发车速均生效")
	state = street.step(DT, player, 40.0, 0.0, .78, 0.0, 0.0)
	_check(state.cheer_notice.contains("轰油"), "范围边缘的行人对达标轰油喝彩")
	var shoulder: Quaternion = walker.figure.get_bone_pose_rotation(PersonModel.RIGHT_SHOULDER)
	var height: float = walker.figure.position.y
	state = street.step(.23, player, 63.0, 11.0, .87, 12.0, 0.0)
	_check(state.cheer_notice.is_empty() and walker.figure.position.y > height \
		and not walker.figure.get_bone_pose_rotation(PersonModel.RIGHT_SHOULDER).is_equal_approx(shoulder),
		"行人微跳挥手，持续做特技时不重复弹提示")
	street.step(1.6, player, 0.0, 0.0, 0.0, 0.0, 0.0)
	_check(is_equal_approx(walker.figure.position.y, height) \
		and walker.figure.get_bone_pose_rotation(PersonModel.RIGHT_SHOULDER).is_equal_approx(shoulder), "行人恢复基础走路姿态")
	state = street.step(10.16, player, 55.0, 0.0, 0.0, 12.0, 0.0)
	_check(state.cheer_notice.is_empty(), "喝彩冷却不足 12 秒时保持安静")
	state = street.step(.02, player, 55.0, 0.0, 0.0, 12.0, 0.0)
	_check(state.cheer_notice.contains("压弯"), "12 秒冷却后漂移可再次触发")
	walker.body.hide()
	var guest: Vignettes.Guest = life._guests[2]
	player = guest.rig.body.global_position
	var camera := Camera3D.new()
	world.add_child(camera)
	camera.global_position = player + Vector3.UP * 3.0
	camera.make_current()
	state = street.step(12.01, player, 0.0, 11.0, 0.0, 0.0, 0.0)
	life._process(.23)
	_check(state.cheer_notice == "海滨游客为你翘头欢呼！" and guest.rig.figure.position.y > .07,
		"景点游客对达标翘头喝彩并跳起")
	life._process(1.65)
	_check(is_zero_approx(guest.rig.figure.position.y), "游客完成喝彩后复原")
	camera.free()

func _check_regional_traffic(world: World, street: StreetLife) -> void:
	street.setup(world)
	var traffic := world.town_traffic.regional
	for terminal: Dictionary in world.regional.terminals:
		if terminal.id == "beacon_harbor_depot":
			traffic.step(DT, terminal.at, true)
			break
	_check(not traffic._cars.is_empty() and not traffic._people.is_empty(), "港区加载区域车辆与街边行人")
	if not traffic._cars.is_empty():
		var body := traffic._cars[0].rig.body
		var forward := -body.global_basis.z
		var player := body.global_position - forward * 18.0
		var horn := street.trigger_horn(player, forward)
		_check(horn.reply_scheduled and body.has_node("StreetHornFlash"), "区域车辆与城镇车辆共用鸣笛避让与回笛")
	if not traffic._people.is_empty():
		var walker := traffic._people[0].rig
		var state := street.step(DT, walker.body.global_position, 0.0, 11.0, 0.0, 0.0, 0.0)
		_check(state.cheer_notice.contains("街边行人"), "区域行人对特技喝彩")
	street.setup(world)

func _check_meets(world: World, street: StreetLife, life: Vignettes) -> void:
	var meets := life.find_children("NightBikeMeet", "Node3D", true, false)
	_check(meets.size() == 2, "观景台和镜湖各有一处车友聚会")
	var stamps := world.landmarks.stops
	var terminals: Array[Dictionary] = []
	for terminal: Dictionary in world.regional.terminals:
		if terminal.job_kind in ["depot", "market"]:
			terminals.append(terminal)
	_check(stamps.size() == 42 and terminals.size() == 10, "读取全部 42 盖章位和 10 载客泊位")
	var clear_stamps := 0
	var clear_terminals := 0
	for meet: Node3D in meets:
		var bounds := _mesh_bounds(meet)
		_check(not meet.is_visible_in_tree() and _no_collision(meet), "聚会白天隐藏，子树无碰撞体")
		_check(meet.find_children("MeetBike*", "Node3D", true, false).size() == 3, "每处聚会停放三辆改装摩托")
		_check(meet.find_children("*", "Skeleton3D", true, false).size() == 2, "每处聚会有两位交谈的摩友")
		for stamp: Dictionary in stamps:
			var bay: Node3D = stamp.bay
			var footprint := bay.global_transform * AABB(Vector3(-1.75, -1.5, -2.5), Vector3(3.5, 3.0, 5.0))
			if not _flat_bounds(bounds).intersects(_flat_bounds(footprint)):
				clear_stamps += 1
		for terminal: Dictionary in terminals:
			var at: Vector3 = terminal.at
			var footprint := Rect2(Vector2(at.x, at.z) - Vector2.ONE * 4.5, Vector2.ONE * 9.0)
			if not _flat_bounds(bounds).intersects(footprint):
				clear_terminals += 1
		var road_gap := _road_clearance(_flat_bounds(bounds), world.routes + world.pullouts)
		_check(road_gap >= 0.0, "聚会模型与所有公路及支路的通行带保持净空，最小间距 %.2f 米" % road_gap)
		_metrics["%s_road_clearance_m" % meet.get_parent().name] = road_gap
		var lights := meet.find_children("*", "OmniLight3D", true, false)
		var daylight := street.step(DT, meet.global_position, 0.0, 0.0, 0.0, 0.0, 0.0)
		life.set_night_level(.40)
		var dusk_energy: float = lights[0].light_energy
		var evening := street.step(DT, meet.global_position, 0.0, 0.0, 0.0, 0.0, .40)
		life.set_night_level(.90)
		_check(dusk_energy > 0.0 and lights[0].light_energy > dusk_energy and lights.size() == 2 \
			and meet.is_visible_in_tree() and evening.meet_active and not daylight.meet_active, "夜间聚会渐亮并可在近处查询")
		var far := street.step(DT, meet.global_position + Vector3.UP * 80.0, 0.0, 0.0, 0.0, 0.0, .90)
		_check(not far.meet_active, "远离聚会时不返回附近聚会状态")
		life.set_night_level(0.0)
		_check(not meet.is_visible_in_tree() and not lights[0].visible, "回到白天后聚会与地灯均隐藏")
	_metrics["stamp_clearance_pairs"] = clear_stamps
	_metrics["terminal_clearance_pairs"] = clear_terminals
	_check(clear_stamps == 84 and clear_terminals == 20, "两处聚会与全部盖章框和载客泊位零穿模")

func _flat_bounds(bounds: AABB) -> Rect2:
	return Rect2(Vector2(bounds.position.x, bounds.position.z), Vector2(bounds.size.x, bounds.size.z))

func _mesh_bounds(node: Node3D) -> AABB:
	var inverse := node.global_transform.affine_inverse()
	var bounds := AABB()
	var first := true
	for visual: MeshInstance3D in node.find_children("*", "MeshInstance3D", true, false):
		var local_bounds := (inverse * visual.global_transform) * visual.get_aabb()
		bounds = local_bounds if first else bounds.merge(local_bounds)
		first = false
	return node.global_transform * bounds

func _road_clearance(bounds: Rect2, roads: Array) -> float:
	var center := bounds.get_center()
	var radius := bounds.size.length() * .5
	var gap := INF
	for road: Dictionary in roads:
		var half_width := float(road.get("width", 5.8)) * .5
		var points: PackedVector3Array = road.points
		for index: int in range(points.size() if road.get("closed", false) else points.size() - 1):
			var first := Vector2(points[index].x, points[index].z)
			var second := points[(index + 1) % points.size()]
			var closest := Geometry2D.get_closest_point_to_segment(center, first, Vector2(second.x, second.z))
			gap = minf(gap, center.distance_to(closest) - radius - half_width)
	return gap

func _no_collision(node: Node) -> bool:
	return node.find_children("*", "CollisionObject3D", true, false).is_empty() \
		and node.find_children("*", "CollisionShape3D", true, false).is_empty()
