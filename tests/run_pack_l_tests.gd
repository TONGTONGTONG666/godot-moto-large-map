extends SceneTree

const Demo = preload("res://ride_demo.tscn")
const Preferences = preload("res://scripts/ride_preferences.gd")
const Profiles = preload("res://scripts/bike_profiles.gd")
const EngineAudio = preload("res://scripts/ride_engine_audio.gd")
const Grade = preload("res://scripts/ride_cinema_grade.gd")
const Optics = preload("res://scripts/cinema_optics.gdshader")
const SurfaceAudio = preload("res://scripts/ride_surface_audio.gd")
const Events = preload("res://scripts/ride_events.gd")
const STEP := 1.0 / 60.0
const STOPS := ["south", "saltworks", "mill_market", "mirror_pier", "beacon_harbor_depot"]

var checks := 0
var failures: Array[String] = []
var metrics := {}
var demo: Node3D

func _initialize() -> void:
	call_deferred("_run")

func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures.append(message)
		push_error(message)

func _run() -> void:
	var path := "res://.runtime/pack-l-preferences-%d.json" % OS.get_process_id()
	var legacy := {"cinema_style": "gt", "steer_deadzone": .21, "rear_deadzone": .24,
		"centers": [.1, 0.0, 0.0, 0.0, 0.0, -.1]}
	check(Preferences.update(legacy, path) == OK, "写入旧版偏好样本")
	demo = Demo.instantiate()
	demo.testing = true
	demo.preferences_path = path
	root.add_child(demo)
	demo.set_physics_process(false)
	await process_frame
	_check_modes(path, legacy)
	_check_camera()
	_check_speed_effects()
	await _check_travel()
	await _check_audio()
	demo.queue_free()
	await process_frame
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	print("PACK_L ", JSON.stringify({"checks": checks, "failures": failures, "metrics": metrics}))
	quit(0 if failures.is_empty() else 1)

func _press(key: Key, echo := false) -> void:
	var event := InputEventKey.new()
	event.keycode = key
	event.pressed = true
	event.echo = echo
	demo._input(event)

func _check_modes(path: String, legacy: Dictionary) -> void:
	var labels := ["地平线稳态", "真实压弯", "水平锁定"]
	var scales := [0.24, 0.48, 0.0]
	demo.motion.lean = -.55
	check(demo.fpv_mode == 0, "旧版偏好默认地平线稳态")
	for expected: int in [1, 2, 0]:
		_press(KEY_F12)
		demo._update_camera(STEP)
		check(demo.fpv_mode == expected and demo.notice_text == "第一人称视角 · %s (F12)" % labels[expected],
			"F12 切换和提示 · " + labels[expected])
		check(is_equal_approx(demo.camera.rotation.z, -.55 * scales[expected]),
			"实际镜头滚转比例 · " + labels[expected])
		var saved := Preferences.read(path)
		check(saved.get("fpv_mode", -1) == expected, "模式写入磁盘 · " + labels[expected])
		demo.fpv_mode = (expected + 1) % labels.size()
		demo._load_calibration()
		check(demo.fpv_mode == expected and demo.cinema_grade.index == 1
			and is_equal_approx(demo.model.steer_deadzone, legacy.steer_deadzone)
			and is_equal_approx(demo.model.rear_deadzone, legacy.rear_deadzone)
			and is_equal_approx(demo.model.centers[0], legacy.centers[0])
			and is_equal_approx(demo.model.centers[5], legacy.centers[5]), "模式和旧偏好从磁盘一同恢复")
	_press(KEY_F12, true)
	check(demo.fpv_mode == 0 and Preferences.read(path).get("fpv_mode") == 0, "F12 自动连发不会切换")
	for invalid: Variant in [-1, 3, 1.5, "2", null]:
		check(Preferences.fpv_mode({"fpv_mode": invalid}, 3) == 0, "非法模式回到地平线稳态")
	demo.motion.lean = 0.0

func _camera_offset() -> Vector3:
	var eye: Vector3 = demo.rider.to_global(demo.rider.eye_position()) \
		- Vector3.UP * demo.dynamics.road_heave * .65
	return demo.bike.global_basis.inverse() * (demo.camera.global_position - eye)

func _advance_camera(frames: int) -> void:
	for frame in frames:
		demo._update_camera(STEP)

func _check_camera() -> void:
	demo._update_camera(STEP, true)
	var parked_fov: float = demo.camera.fov
	check(is_equal_approx(parked_fov, 74.0), "静止基础 FOV 为 74°")
	demo.model.speed_kph = 165.0
	demo.dynamics.forward_acceleration = 7.0
	_advance_camera(1)
	check(_camera_offset().z > 0.0 and _camera_offset().z < .01, "给油后座舱柔和起步")
	_advance_camera(120)
	var accelerating := _camera_offset().z
	var high_fov: float = demo.camera.fov
	check(accelerating > .02 and accelerating <= .0481, "实际座舱沿车身后撤")
	check(high_fov >= 83.0 and high_fov <= 86.6, "高速 FOV 拉宽且加速增量受限")
	demo.dynamics.forward_acceleration = -10.0
	_advance_camera(120)
	var braking := _camera_offset().z
	check(braking < -.02 and braking >= -.0401, "实际座舱沿车身前移")

	demo.dynamics.forward_acceleration = 0.0
	var apex := Vector2.ZERO
	for turn: float in [-1.0, 1.0]:
		demo.motion.lean = -.60 * turn
		demo.dynamics.look_yaw = -.15 * turn
		_advance_camera(120)
		var offset := _camera_offset()
		var yaw := angle_difference(demo.bike.rotation.y, demo.camera.rotation.y)
		check(offset.x * turn > .035 and absf(offset.x) <= .0551, "左右压弯分别向弯心探头")
		check(offset.y < -.005 and offset.y >= -.0101, "压弯压低座舱视点")
		check(yaw * -turn > .17, "实际视线提前指向弯心")
		apex = Vector2(offset.x, rad_to_deg(yaw))
	demo.fpv_mode = 2
	demo._update_camera(STEP)
	check(is_zero_approx(demo.camera.rotation.z), "水平锁定时相机滚转归零")
	demo.fpv_mode = 0
	demo.motion.lean = 0.0
	demo.dynamics.look_yaw = 0.0
	demo._update_camera(STEP, true)
	demo.model.shift_pulse = .14
	_advance_camera(1)
	var shift_m := _camera_offset().z
	var shift_fov: float = demo._fpv_fov_kick
	check(absf(shift_m - .012) < .0002 and shift_fov > .2 and shift_fov <= 1.6, "换挡触发后撤和 FOV 脉冲")
	demo.dynamics.forward_acceleration = 7.0
	_advance_camera(12)
	demo._update_camera(STEP, true)
	check(_camera_state_is_reset() and _camera_offset().length() < .0002
		and is_equal_approx(demo.camera.fov, 85.0), "快照清零弹簧、位移和 FOV 脉冲")
	_advance_camera(12)
	demo._place_bike(demo.SPAWN, demo.spawn_yaw)
	check(_camera_state_is_reset() and is_equal_approx(demo.camera.fov, 74.0), "复位清零座舱状态")
	metrics.camera = {"acceleration_m": accelerating, "braking_m": braking, "apex_m": apex.x,
		"lookahead_deg": apex.y, "parked_fov_deg": parked_fov, "high_fov_deg": high_fov,
		"shift_m": shift_m, "shift_first_frame_fov_deg": shift_fov}

func _camera_state_is_reset() -> bool:
	return demo._fpv_g_offset == Vector3.ZERO and demo._fpv_g_vel == Vector3.ZERO and demo._fpv_fov_kick == 0.0

func _check_speed_effects() -> void:
	var grade := Grade.new()
	grade._layer = CanvasLayer.new()
	root.add_child(grade._layer)
	grade._finish = ShaderMaterial.new()
	grade._finish.shader = Optics
	grade.index = 2
	grade.step(demo.camera, 1.0, 0.0, Vector3.UP, true, 0.0, 120.0, 0.0, STEP)
	var chase_blur := grade._blur
	grade.step(demo.camera, 1.0, 0.0, Vector3.UP, false, 0.0, 120.0, 0.0, STEP)
	check(is_equal_approx(grade._blur, chase_blur * 1.12), "120 km/h 座舱边缘模糊为追尾的 1.12 倍")
	grade.step(demo.camera, 1.0, 0.0, Vector3.UP, false, 0.0, 180.0, 0.0, STEP)
	check(grade._blur == 1.0, "边缘模糊保持在着色器上限")
	grade._layer.queue_free()
	var surface := SurfaceAudio.new()
	root.add_child(surface)
	surface.update_ride(2.0, 70.0, false, 0.0, true, false)
	var low_pitch: float = surface._wind.pitch_scale
	surface.update_ride(2.0, 150.0, false, 0.0, true, false)
	check(low_pitch < 1.24 and is_equal_approx(surface._wind.volume_db, -16.0)
		and is_equal_approx(surface._wind.pitch_scale, 1.33), "高速座舱风切声提高音量和音高")
	surface.queue_free()

func _select_place(target: Dictionary) -> void:
	var atlas = demo.atlas
	atlas.filter_index = target.category
	atlas._filter()
	atlas.chart.zoom = .70
	atlas.chart.center = Vector2(target.at.x, target.at.z)
	atlas.chart.pointer = atlas.chart.screen(atlas.chart.center)
	atlas._update_candidate()

func _check_travel() -> void:
	var atlas = demo.atlas
	var arrivals := {}
	for index in STOPS.size():
		var id: String = STOPS[index]
		var target: Dictionary = atlas._by_id.get(id, {})
		check(not target.is_empty(), "地图包含地点 · " + id)
		if target.is_empty():
			continue
		var resolution := Vector2i(1280, 800) if index % 2 == 0 else Vector2i(1440, 900)
		root.size = resolution
		check(demo.open_atlas(), "从漫游打开地图 · " + id)
		atlas.size = Vector2(resolution)
		_select_place(target)
		await process_frame
		await process_frame
		check(atlas.candidate.get("id") == id, "地图准星选中地点 · " + id)
		var buttons: Array[Dictionary] = atlas._buttons.filter(
			func(button: Dictionary) -> bool: return button.action == atlas._fast_travel)
		if buttons.size() == 1:
			var bounds: Rect2 = buttons[0].bounds
			var fits: bool = atlas._panel_bounds.encloses(bounds)
			for button: Dictionary in atlas._buttons:
				if button.action != atlas._fast_travel:
					fits = fits and not bounds.intersects(button.bounds)
			check(fits, "快速旅行按钮位于面板内且不重叠 · %s" % resolution)
		else:
			check(false, "快速旅行按钮可以点选 · " + id)
		if index % 2 == 0 or buttons.is_empty():
			_press(KEY_T)
		else:
			var click := InputEventMouseButton.new()
			click.button_index = MOUSE_BUTTON_LEFT
			click.position = buttons[0].bounds.get_center()
			click.pressed = true
			atlas._gui_input(click)
		var expected: Vector3 = target.access[-1]
		expected.y = demo.world.height_at(expected.x, expected.z) + .17
		var placed: Vector3 = demo.bike.position
		check(not atlas.visible and placed.distance_to(expected) < .003
			and demo.notice_text == "快速旅行已抵达 · %s" % target.title, "到达通道末端并关闭地图 · " + id)
		var approach: Vector3 = (target.access[-1] - target.access[-2]).slide(Vector3.UP).normalized()
		var yaw := float(target.get("yaw", atan2(-approach.x, -approach.z)))
		check(absf(angle_difference(demo.bike.rotation.y, yaw)) < .001, "抵达朝向 · " + id)
		demo.set_physics_process(true)
		for frame in 30:
			await physics_frame
		demo.set_physics_process(false)
		var settled: Vector3 = demo.bike.position
		var height: float = settled.y - demo.world.height_at(settled.x, settled.z)
		check(demo.bike.is_on_floor() and height >= -.05 and height < .55
			and settled.distance_to(expected) < 1.0, "抵达后物理接地且车身留在停靠点 · " + id)
		arrivals[id] = {"spawn_clearance_m": placed.y - (expected.y - .17), "settled_clearance_m": height}
	metrics.arrivals = arrivals
	metrics.atlas_places = atlas.places.size()
	metrics.atlas_landmarks = demo.coast_tour.stops.size()

	var target: Dictionary = atlas._by_id.get("south", {})
	if target.is_empty():
		return
	_check_travel_blocks(target)
	var verified := arrivals.size()
	for place: Dictionary in atlas.places:
		if place.get("id", "") in arrivals:
			continue
		demo.open_atlas()
		demo._fast_travel_to(place)
		var origin_at: Vector3 = demo.bike.position
		var expected: Vector3 = place.at
		if place.get("id") == "bay":
			expected = place.access[-2]
		expected.y = demo.world.height_at(expected.x, expected.z) + .17
		var arrived: bool = not atlas.visible and origin_at.distance_to(expected) < .003
		demo.set_physics_process(true)
		for frame in 22:
			await physics_frame
		demo.set_physics_process(false)
		var at: Vector3 = demo.bike.position
		var height: float = at.y - demo.world.height_at(at.x, at.z)
		var grounded: bool = demo.bike.is_on_floor() and height >= -.05 and height < .55 and at.distance_to(origin_at) < 1.0
		check(arrived and grounded, "地图地点落地验证 · %s（%s，%.3f m）" % [place.title, at, height])
		verified += int(arrived and grounded)
	metrics.grounded_map_places = verified
	_check_divided_road_travel()

func _check_divided_road_travel() -> void:
	var atlas = demo.atlas
	var road_map = demo.navigation.road_map
	var road_index: int = road_map.road_index("i86_beacon_harbor")
	check(road_index >= 0, "地图包含 Beacon Harbor 州际高速路段")
	if road_index < 0:
		return
	var points: PackedVector3Array = demo.world.routes[road_index].points
	var middle := floori(points.size() * .5)
	var direction := (points[middle + 1] - points[middle - 1]).slide(Vector3.UP).normalized()
	var lane := points[middle] + direction.cross(Vector3.UP) * 5.0
	demo.open_atlas()
	_select_place({"at": lane, "category": 4})
	var candidate: Dictionary = atlas.candidate
	var snap: Dictionary = candidate.get("snap", {})
	check(snap.get("road", -1) == road_index and snap.get("one_way", false), "路点吸附到有向的真实高速车道")
	if snap.get("road", -1) != road_index:
		demo.close_overlay()
		return
	_press(KEY_T)
	var expected: Vector3 = snap.point
	expected.y = demo.world.height_at(expected.x, expected.z) + .17
	var bike_forward: Vector3 = -demo.bike.basis.z
	check(not atlas.visible and demo.bike.position.distance_to(expected) < .003
		and bike_forward.dot(direction) > .90, "高速路点快速旅行远离隔离墩并朝车道行驶方向")

func _check_travel_blocks(target: Dictionary) -> void:
	var atlas = demo.atlas
	demo.open_atlas()
	atlas._select_trip(0)
	var origin: Vector3 = demo.bike.position
	_press(KEY_T)
	check(atlas.visible and atlas.trip_index == 0 and demo.bike.position == origin, "多站路线禁用快速旅行")
	demo.close_overlay()
	demo.activate_or_interact()
	check(not demo.passenger_jobs.trip.is_empty(), "在 Beacon Harbor 停稳后接到载客订单")
	_check_travel_rejected(target, "载客订单")
	demo._cancel_passenger()
	for index: int in [1, 3]:
		demo.ride_event.selection = index
		demo._start_event()
		check(demo.ride_event.active, "挑战已启动 · " + Events.EVENT_NAMES[index])
		_check_travel_rejected(target, Events.EVENT_NAMES[index])
		demo.ride_event.cancel()

func _check_travel_rejected(target: Dictionary, reason: String) -> void:
	var atlas = demo.atlas
	demo.open_atlas()
	_select_place(target)
	var origin: Vector3 = demo.bike.position
	_press(KEY_T)
	check(atlas.visible and demo.bike.position == origin and atlas.feedback == "请先完成当前行程或挑战，再使用快速旅行",
		"快速旅行安全拦截 · " + reason)
	demo.close_overlay()

func _check_audio() -> void:
	var audio := EngineAudio.new()
	root.add_child(audio)
	for profile: Dictionary in [Profiles.ALL[0], Profiles.by_id("bmw_s1000rr")]:
		audio.configure(profile)
		await process_frame
		await process_frame
		for paused: bool in [true, false]:
			audio.stream_paused = paused
			await process_frame
			await process_frame
			check(audio.stream_paused == paused and audio.high.stream_paused == paused
				and (audio._drive == null or audio._drive.stream_paused == paused),
				"直接切换引擎图层暂停 · %s / %s" % [profile.id, paused])
		audio.set_suspended(true)
		check(audio.stream_paused and audio.high.stream_paused and (audio._drive == null or audio._drive.stream_paused),
			"显式暂停同步 · " + profile.id)
		audio.set_suspended(false)
		check(not audio.stream_paused and not audio.high.stream_paused
			and (audio._drive == null or not audio._drive.stream_paused), "显式恢复同步 · " + profile.id)
	check(audio._drive != null and audio._drive.stream != null, "三层引擎使用独立驱动音轨")
	audio.queue_free()
	await process_frame
