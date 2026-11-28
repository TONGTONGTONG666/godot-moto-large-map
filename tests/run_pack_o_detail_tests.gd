extends SceneTree

const DEMO := preload("res://ride_demo.tscn")
const COASTAL_CITY := preload("res://scripts/coastal_city.gd")
const SHADERS := {
	"city_facade": ["surface_kind == 2", "surface_kind == 6", "interior_room", "interior_glass"],
	"city_shop_window": ["interior_ray", "interior_room", "interior_glass"],
	"harbor_windows": ["projected_panes", "interior_room", "interior_glass"],
	"mainland_ground": ["rock_cut_gradient", "talus", "wet_rock", "smoothstep(78.0, 140.0"],
}
const DISTRICTS := ["beacon_harbor", "liberty_heights"]
const FRAME_BUDGET_MS := 11.0
const WARMUP_FRAMES := 160
const SAMPLE_FRAMES := 420

var _demo: Node3D
var _world: Node3D
var _scenery: Node3D
var _checks := 0
var _failures: Array[String] = []
var _results := {}

class RenderLog extends Logger:
	var errors: Array[String] = []
	var _mutex := Mutex.new()

	func _log_error(_function: String, file: String, _line: int, code: String, rationale: String,
			_editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		var message := (code + " " + rationale).strip_edges()
		if error_type == Logger.ERROR_TYPE_SHADER or error_type == Logger.ERROR_TYPE_SCRIPT \
				or (error_type == Logger.ERROR_TYPE_ERROR and file.contains("render")
				and message.to_lower().contains("shader")):
			_mutex.lock()
			if not errors.has(message):
				errors.append(message)
			_mutex.unlock()

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var render := args.has("--render")
	var benchmark_only := args.has("--benchmark-only")
	var render_log := RenderLog.new()
	OS.add_logger(render_log)
	if not benchmark_only:
		_check_shaders()
	_demo = DEMO.instantiate()
	_demo.testing = true
	_demo.preferences_path = "res://.runtime/tmp/pack-o-preferences-%d.json" % OS.get_process_id()
	root.add_child(_demo)
	_demo.set_physics_process(false)
	_world = _demo.world
	_scenery = _world.regional._scenery
	print("PACK_O_READY ", OS.get_user_data_dir())
	await process_frame
	if not benchmark_only:
		await _check_buildings_and_clearance()
	if render:
		_check(DisplayServer.get_name() != "headless", "渲染验收需要真实图形设备")
		if DisplayServer.get_name() != "headless":
			await _measure_render()
			_check(_results.has("render"), "完成全部实机帧时采样")
	_demo.queue_free()
	await process_frame
	OS.remove_logger(render_log)
	_check(render_log.errors.is_empty(), "着色器编译和脚本执行无错误 %s" % str(render_log.errors))
	print("PACK_O_DETAIL ", JSON.stringify({"checks": _checks, "failures": _failures, "results": _results}))
	quit(0 if _failures.is_empty() else 1)

func _check_shaders() -> void:
	for name: String in SHADERS:
		var shader := load("res://assets/coast/%s.gdshader" % name) as Shader
		_check(shader != null, "成功加载着色器 " + name)
		if shader == null:
			continue
		for marker: String in SHADERS[name]:
			_check(shader.code.contains(marker), "%s 包含 %s" % [name, marker])
		if DisplayServer.get_name() != "headless":
			_check(not shader.get_shader_uniform_list().is_empty(), "渲染器能解析着色器参数 " + name)
	var interior := load("res://assets/coast/window_interior.gdshaderinc") as ShaderInclude
	_check(interior != null and interior.code.contains("min(distances.z, min(distances.x, distances.y))")
		and interior.code.contains("step(counter_at, distance_to_wall)")
		and not interior.code.contains("for (") and not interior.code.contains("while ("),
		"房间与陈设使用解析求交且不进行逐像素循环")

func _check_buildings_and_clearance() -> void:
	var town := _world.get_node("TownShopFronts") as MultiMeshInstance3D
	var town_counts := {"压顶": 0, "冷却机": 0, "挑檐与窗台": 0, "灯箱": 0}
	var town_rows: Array = []
	for building: Node in _world.get_children():
		if not building.has_meta("town_frontage_style"):
			continue
		var style: int = building.get_meta("town_frontage_style")
		var frame := (building as Node3D).transform
		COASTAL_CITY._roof_services(town_rows, frame, COASTAL_CITY.TOWN_ROOFS[style], style)
		COASTAL_CITY._facade_trim(town_rows, frame, COASTAL_CITY.TOWN_WALLS[style],
			COASTAL_CITY.TOWN_SHOPS[style], style)
	# 无头渲染器只保留实例数量，构件尺寸由生产构建函数直接生成。
	for row: Array in town_rows:
		var pose: Transform3D = row[0]
		var tint: Color = row[1]
		var size := pose.basis.get_scale()
		var at := pose.origin
		var elevation: float = at.y - _world.height_at(at.x, at.z)
		if size.y < .16 and elevation > 7.6 and (size.x > 9.6 or size.z > 9.6):
			town_counts["压顶"] += 1
		if size.x > 1.6 and size.x < 1.8 and size.z > 1.2 and elevation > 7.4 and size.y > .36:
			town_counts["冷却机"] += 1
		if size.x >= 2.06 and size.z >= .30 and size.z <= .41 and size.y < .17 and elevation > 2.2 and elevation < 7.6:
			town_counts["挑檐与窗台"] += 1
		if tint.a > .5:
			town_counts["灯箱"] += 1
	_check(town_counts["压顶"] == 48 and town_counts["冷却机"] == 12
		and town_counts["挑檐与窗台"] >= 96 and town_counts["灯箱"] == 12
		and town.multimesh.instance_count > town_rows.size(), "十二栋海滨建筑的高精构件进入同一批次")
	_check(town.find_children("*", "CollisionObject3D", true, false).is_empty()
		and get_nodes_in_group("town_building").size() == 12, "海滨城区仅保留原有十二栋建筑的碰撞体")
	_results["coastal_town"] = town_counts

	_scenery.set_process(false)
	for city: Dictionary in _world.regional.cities:
		_stream(city.center)
		await physics_frame
		await physics_frame
		if city.id in DISTRICTS:
			_check_district(city.id)
		var roads := 0
		for road: Dictionary in _world.regional.segments:
			if road.category == "city" and str(road.id).begins_with(city.id):
				roads += 1
				_check(_clear_path(road.points, road.width * .5 - .7), "车道净空 " + str(road.id))
		_check(roads == 31, "完整抽查城区路网 " + str(city.id))
		for bay: Dictionary in _demo.passenger_jobs.terminals:
			if bay.city_id != city.id:
				continue
			_check(_clear_path(bay.access, 1.90), "泊位及出入口净空 " + str(bay.id))
			var side := Basis(Vector3.UP, bay.yaw).x
			for offset: float in [-1.34, 0.0, 1.34]:
				_check(_clear_at(Vector3(bay.at) + side * offset), "载客泊位横向净空 " + str(bay.id))
	_check(_demo.passenger_jobs.terminals.size() == 10, "覆盖十处载客泊位")
	for road: Dictionary in _world.routes:
		if road.id in ["town_main", "town_north", "town_west", "town_center", "town_east"]:
			_check(_clear_path(road.points, road.width * .5 - .7), "海滨道路净空 " + str(road.id))
	_stream(Vector3(-9000, 0, 9000))
	_check(_scenery.find_children("FacadeDetail", "Node3D", true, false).is_empty(), "远离街区时卸载近景构件")
	_scenery.set_process(true)

func _stream(at: Vector3) -> void:
	_scenery.update_streaming(at)
	while not _scenery._detail_queue.is_empty():
		_scenery._process(0.0)

func _check_district(id: String) -> void:
	var counts := {"blocks": 0, "coping": 0, "cooling": 0, "sills": 0, "signs": 0,
		"tanks": 0, "aerials": 0, "bodies": 0, "shapes": 0, "batches": 0}
	for block in _scenery._blocks:
		if str(block.root.get_parent().name) != id or block.detail == null:
			continue
		counts.blocks += 1
		_check(block.detail.find_children("*", "CollisionObject3D", true, false).is_empty(),
			"近景批次没有碰撞体 " + str(block.root.name))
		if block.collision != null:
			counts.bodies += 1
			counts.shapes += block.collision.get_child_count()
			_check(block.collision.get_child_count() == block.solids.size(), "碰撞批次仅包含原建筑实体")
		counts.batches += block.detail.find_children("*", "MultiMeshInstance3D", true, false).size()
		for row: Array in block.props.get("box", []):
			var pose: Transform3D = row[0]
			var size := pose.basis.get_scale()
			counts.coping += int(is_equal_approx(size.y, .13) and (size.x > 7.0 or size.z > 7.0))
			counts.cooling += int(size.is_equal_approx(Vector3(2.17 * 1.04, .08, 1.42 * 1.05)))
			counts.sills += int(is_equal_approx(size.z, .40) and size.y < .06)
		for row: Array in block.props.get("opal", []):
			var pose: Transform3D = row[0]
			counts.signs += int(pose.basis.get_scale().is_equal_approx(Vector3(.187, 1.49, .78)))
		for row: Array in block.props.get("round", []):
			var pose: Transform3D = row[0]
			var size := pose.basis.get_scale()
			counts.tanks += int(size.is_equal_approx(Vector3(2.57, 2.0, 2.57)))
			counts.aerials += int(size.is_equal_approx(Vector3(.069, 1.17, .069)))
	_check(counts.blocks >= 10 and counts.bodies >= 10 and counts.coping >= 12 and counts.cooling >= 6
		and counts.sills >= 100 and counts.signs >= 3 and counts.tanks >= 1 and counts.aerials >= 1,
		"近景流式街区包含屋顶、立面与悬挑构件 " + id)
	_results[id] = counts

func _clear_path(path: PackedVector3Array, half_width: float) -> bool:
	for index: int in range(1, path.size()):
		var from := path[index - 1]
		var to := path[index]
		var side := Vector3(to.z - from.z, 0, from.x - to.x).normalized() * half_width
		var steps := maxi(1, ceili(from.distance_to(to) / 3.0))
		for sample: int in steps:
			var at := from.lerp(to, float(sample) / steps)
			if not (_clear_at(at) and _clear_at(at + side) and _clear_at(at - side)):
				return false
	return _clear_at(path[-1])

func _clear_at(at: Vector3) -> bool:
	var ground: float = _world.height_at(at.x, at.z)
	var space := _world.get_world_3d().direct_space_state as PhysicsDirectSpaceState3D
	var sweep := PhysicsRayQueryParameters3D.create(Vector3(at.x, ground + 2.25, at.z),
		Vector3(at.x, ground + .32, at.z), 1)
	sweep.hit_from_inside = true
	var hit := space.intersect_ray(sweep)
	if hit.is_empty():
		return true
	print("PACK_O_BLOCKED ", at, " ", hit.collider)
	return false

func _measure_render() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	_demo.weather_clock.running = false
	_demo.set_physics_process(true)
	_demo.camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var profile := [
		["coastal-town", "town_main", 14.0, .34, .23],
		["beacon-harbor", "beacon_harbor_ave_2_2", 22.0, .69, .20],
		["liberty-heights", "liberty_heights_ave_2_1", 22.0, .20, .69],
		["cape-cliff", "us20_cape", 15.5, .23, .41],
	]
	var records := {}
	print("PACK_O_DEVICE ", RenderingServer.get_video_adapter_name(), " ",
		RenderingServer.get_current_rendering_method(), " ", root.get_visible_rect().size)
	for spec: Array in profile:
		var path := Curve3D.new()
		for road: Dictionary in _world.routes:
			if road.id == spec[1]:
				for point: Vector3 in road.points:
					path.add_point(point)
				break
		_check(path.point_count > 1, "找到性能采样路段 " + str(spec[1]))
		if path.point_count <= 1:
			continue
		_demo.weather_clock.set_hour(spec[2])
		_demo.weather.set_weather(0, 0.0)
		var start := path.get_baked_length() * float(spec[3])
		var end := path.get_baked_length() * float(spec[4])
		var direction := signf(end - start)
		var at := path.sample_baked(start)
		var along := path.sample_baked(clampf(start + direction * 4.0, 0.0, path.get_baked_length())) - at
		_demo._place_bike(at + Vector3.UP * .17, atan2(-along.x, -along.z))
		for frame: int in WARMUP_FRAMES:
			await process_frame
			_pose_camera(path, start, direction)
			await RenderingServer.frame_post_draw
		var samples := PackedFloat64Array()
		var max_draws := 0
		var last := Time.get_ticks_usec()
		for frame: int in SAMPLE_FRAMES:
			await process_frame
			_pose_camera(path, lerpf(start, end, float(frame) / (SAMPLE_FRAMES - 1)), direction)
			await RenderingServer.frame_post_draw
			var stamp := Time.get_ticks_usec()
			samples.append((stamp - last) / 1000.0)
			last = stamp
			max_draws = maxi(max_draws, root.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE,
				Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME))
		samples.sort()
		var p95 := samples[ceili(samples.size() * .95) - 1]
		records[spec[0]] = {"p50_ms": samples[floori(samples.size() * .5)], "p95_ms": p95,
			"samples": samples.size(), "visible_draws_max": max_draws}
		print("PACK_O_RENDER ", spec[0], " ", JSON.stringify(records[spec[0]]))
		var image := root.get_texture().get_image()
		_check(image != null and not image.is_empty() and max_draws > 0, "真实视口完成渲染 " + str(spec[0]))
		if image != null and not image.is_empty():
			records[spec[0]]["render_px"] = str(image.get_size())
		if image != null and not image.is_empty() and not OS.get_cmdline_user_args().has("--benchmark-only"):
			_check(image.save_png("res://.runtime/tmp/pack-o-%s.png" % spec[0]) == OK, "保存截图 " + str(spec[0]))
		_check(p95 <= FRAME_BUDGET_MS, "%s 整帧 P95 %.3f ms 超出 %.1f ms" % [spec[0], p95, FRAME_BUDGET_MS])
	_results["render"] = records

func _pose_camera(path: Curve3D, distance: float, direction: float) -> void:
	var camera: Camera3D = _demo.camera
	var next := clampf(distance + direction * 13.0, 0.0, path.get_baked_length())
	var at := path.sample_baked(distance)
	var ahead := path.sample_baked(next)
	var right := (ahead - at).cross(Vector3.UP).normalized()
	camera.global_position = at + Vector3.UP * 2.35 + right * 1.45
	camera.look_at(ahead + Vector3.UP * 3.7 + right * 4.8)

func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(message)
		push_error(message)
