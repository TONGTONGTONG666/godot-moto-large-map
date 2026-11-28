extends SceneTree

const Demo = preload("res://scripts/ride_demo.gd")
const Scene = preload("res://ride_demo.tscn")
const SHOT_DIRECTORY := "res://.runtime/monterey/shots"
const FILE_NAMES := ["m1_day.png", "m1_sunset.png", "m1_night.png"]
const CLOCK_LABELS := ["11:30", "17:45", "21:30"]
const RIDE_HEADING := Vector3(0.57, 0.0, 0.82)

var _demo: Demo
var _failures := 0
var _checks := 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	_demo = Scene.instantiate() as Demo
	_demo.testing = true
	_demo.preferences_path = "res://.runtime/monterey/m1-test-preferences.cfg"
	Engine.max_fps = 0
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	root.add_child(_demo)
	if not is_instance_valid(_demo.bike):
		push_error("M1 场景初始化未完成")
		quit(1)
		return
	await _settle()
	_check(is_instance_valid(_demo.world) and _demo.bike.is_on_floor(), "启动后车身受到路床承重")
	_check(not _demo.world.outside_world(_demo.bike.position), "出生点位于地图内")
	if _demo.legacy_world:
		_check(not _demo.ride_event.courses.is_empty(), "旧世界课程初始化")
		_check(_demo.open_atlas(), "旧世界 Atlas 打开")
		_demo.close_overlay()
	else:
		await _verify_monterey()
	if DisplayServer.get_name() != "headless" and not _demo.legacy_world:
		await _window_run()
	print("MONTEREY_M1_RESULT " + JSON.stringify({"checks": _checks, "failures": _failures,
		"legacy": _demo.legacy_world, "headless": DisplayServer.get_name() == "headless"}))
	_demo.queue_free()
	await process_frame
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
	quit(0 if _failures == 0 else 1)

func _verify_monterey() -> void:
	var world := _demo.world
	_check(world.routes.size() == 97 and world.loaded_chunks == 39 and world.terminals.size() == 3
		and world.road_controls.size() == 235 and world.intersections.size() == 107, "GIS 导入数量")
	_check(world.routes[0].points.size() >= 2 and _demo.ride_event.courses.is_empty(), "地图路线与无赛事状态")
	_check(_demo.dynamics.front_contact.grounded and _demo.dynamics.rear_contact.grounded, "出生后前后轮持续接地")
	_check(_demo.open_atlas() and _demo.atlas.chart.area == world.bounds, "Atlas 真实街区边界")
	_demo.close_overlay()
	_check(_demo.open_garage() and _demo.garage.visible, "车库打开")
	_demo.close_overlay()
	_check(not _demo.garage.visible and not _demo._overlay_active, "车库关闭")
	for station: Dictionary in world.terminals:
		_demo.reset_bike()
		_demo.open_atlas()
		_demo._fast_travel_to(station)
		await _settle()
		var before := _demo.bike.position
		_demo.activate_or_interact()
		var trip := _demo.passenger_jobs.trip
		var valid: bool = not trip.is_empty() and trip.destination.id != station.id \
			and trip.destination.city_id == station.city_id and trip.metres >= 100.0 and _demo.navigation.active()
		print("M1_STATION " + JSON.stringify({"id": station.id, "at": str(before),
			"grounded": _demo.bike.is_on_floor(), "destination": trip.get("destination", {}).get("id", ""),
			"metres": trip.get("metres", 0), "notice": _demo.notice_text}))
		_check(valid, "%s 快旅后同城异站接单并导航" % station.title)
		if valid:
			var destination: Dictionary = trip.destination
			var completed := _demo.economy.trips_completed
			_demo._place_bike(destination.at + Vector3.UP * 0.16, destination.yaw)
			await _settle()
			_demo.activate_or_interact()
			_check(_demo.passenger_jobs.trip.is_empty() and _demo.economy.trips_completed == completed + 1,
				"%s 停稳送达并结算" % destination.title)
	_demo.reset_bike()
	await _settle()
	_check(_demo.bike.position.distance_to(world.spawn_position) < 0.35 and _demo.bike.is_on_floor(), "复位回原路床")
	_demo._place_bike(Vector3(world.bounds.end.x + 5.0, 0.0, 0.0), 0.0)
	await _settle()
	_check(not world.outside_world(_demo.bike.position) and _demo.bike.is_on_floor(), "越界恢复到地图内的道路")
	for preset in CLOCK_LABELS.size():
		if preset != 0:
			_demo.cycle_cinema_style()
		var expected_wet := preset == 2
		_check(_demo.weather_clock.clock_text() == CLOCK_LABELS[preset] and not _demo.weather_clock.automatic
			and (_demo.weather.surface_state.x > 0.8 if expected_wet else _demo.weather.surface_state.is_zero_approx()),
			"F7 联动时刻、天气和路面 " + CLOCK_LABELS[preset])
		_demo.weather_clock.step(185.0)
		_check(_demo.weather_clock.clock_text() == CLOCK_LABELS[preset], "固定档不随预报漂移 " + CLOCK_LABELS[preset])

func _settle() -> void:
	for frame in 16:
		await physics_frame

func _window_run() -> void:
	_check(RenderingServer.get_current_rendering_method() == "forward_plus", "实窗启用 Forward+")
	_check(DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SHOT_DIRECTORY)) == OK, "截图目录可用")
	print("M1_WINDOW " + JSON.stringify({"gpu": RenderingServer.get_video_adapter_name(),
		"size": str(root.size), "pid": OS.get_process_id()}))
	for preset in FILE_NAMES.size():
		_demo.reset_bike()
		_demo.select_monterey_light(preset)
		var at := Vector3(106.29, 0.0, 154.71)
		var shot: Transform3D = _demo.world.road_recovery(at, -RIDE_HEADING)
		_demo._place_bike(shot.origin, shot.basis.get_euler().y)
		_demo.hud.hide()
		await _settle()
		for frame in 120:
			await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		_check(image.get_size() == Vector2i(1280, 800) and image.save_png(SHOT_DIRECTORY.path_join(FILE_NAMES[preset])) == OK,
			"保存 1280×800 " + FILE_NAMES[preset])
		if _demo.world.local_probes_enabled():
			_check(_demo.world._probes.size() == 3 and _demo.world._probes.all(func(probe: ReflectionProbe) -> bool:
				return probe.box_projection and probe.intensity > 0.0 and probe.update_mode == ReflectionProbe.UPDATE_ONCE),
				"盒投影反射探针已刷新 " + CLOCK_LABELS[preset])
		else:
			var environment := _demo.weather_clock._environment
			_check(_demo.world._probes.is_empty() and environment.sky != null \
				and environment.ssr_enabled == (preset == 2), "天空反射与湿夜 SSR " + CLOCK_LABELS[preset])
		_demo.hud.show()
		# 从断口前起步，五秒内跨过两段真实道路之间的补缝。
		var start: Transform3D = _demo.world.road_recovery(Vector3(6.6, 0.0, 13.2), RIDE_HEADING)
		_demo._place_bike(start.origin, start.basis.get_euler().y)
		await _settle()
		await _ride_sample(preset)

func _ride_sample(preset: int) -> void:
	var times := PackedFloat64Array()
	var at_start := _demo.bike.position
	var max_speed := 0.0
	var contacts := 0
	var controls := _demo._read_controls()
	controls.merge({"throttle": 0.44, "steer": 0.0, "front": 0.0, "rear": 0.0,
		"clutch": 0.0, "reverse": false, "wheelie": false}, true)
	_demo.test_controls = controls
	await RenderingServer.frame_post_draw
	var start := Time.get_ticks_usec()
	var last := start
	while last - start < 5000000:
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		times.append((now - last) / 1000.0)
		last = now
		max_speed = maxf(max_speed, _demo.model.speed_kph)
		if _demo.dynamics.front_contact.grounded and _demo.dynamics.rear_contact.grounded:
			contacts += 1
	_demo.test_controls = {}
	times.sort()
	var travel := at_start.distance_to(_demo.bike.position)
	var p95 := _percentile(times, 0.95)
	var memory := _windows_memory()
	var crossed := _demo.bike.position.z > 23.2
	print("M1_PERF " + JSON.stringify({"preset": FILE_NAMES[preset], "frames": times.size(),
		"p95_ms": snappedf(p95, .01), "p99_ms": snappedf(_percentile(times, .99), .01),
		"seconds": (last - start) / 1000000.0, "metres": snappedf(travel, .01),
		"peak_kph": snappedf(max_speed, .01), "two_wheel_contact_pct": 100.0 * contacts / times.size(), "crossed_seam": crossed,
		"godot_video_mib": Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0,
		"windows_memory": memory}))
	_check(memory.get("working_set_mib", 0.0) > 0.0 and memory.get("dedicated_gpu_mib", 0.0) > 0.0,
		"采集进程工作集与专用显存 " + CLOCK_LABELS[preset])
	_check(p95 <= 11.0, "整帧 P95 不超过 11 ms " + CLOCK_LABELS[preset])
	_check(crossed and travel > 12.0 and max_speed > 12.0 and contacts >= times.size() * 0.9,
		"五秒实骑跨接缝与车轮接地 " + CLOCK_LABELS[preset])

func _percentile(samples: PackedFloat64Array, fraction: float) -> float:
	return samples[clampi(ceili(samples.size() * fraction) - 1, 0, samples.size() - 1)]

func _windows_memory() -> Dictionary:
	if OS.get_name() != "Windows":
		return {}
	var pid := OS.get_process_id()
	var command := "$m=(Get-Process -Id %d).WorkingSet64; " % pid \
		+ "$g=@(Get-CimInstance Win32_PerfFormattedData_GPUPerformanceCounters_GPUProcessMemory " \
		+ "-Filter \"Name LIKE 'pid_%d_luid_%%'\"); " % pid \
		+ "$v=($g | Measure-Object -Property DedicatedUsage -Sum).Sum; " \
		+ "@{working_set_mib=[math]::Round($m/1MB,1); dedicated_gpu_mib=[math]::Round($v/1MB,1)} | ConvertTo-Json -Compress"
	var output: Array = []
	var encoded := Marshalls.raw_to_base64(command.to_utf16_buffer())
	if OS.execute("powershell.exe", ["-NoProfile", "-NonInteractive", "-EncodedCommand", encoded], output) != 0 or output.is_empty():
		return {}
	var data: Variant = JSON.parse_string(output[0])
	return data if data is Dictionary else {}

func _check(condition: bool, label: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("M1 检查失败 · " + label)
