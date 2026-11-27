extends SceneTree

const Demo := preload("res://ride_demo.tscn")
const Profiles := preload("res://scripts/bike_profiles.gd")
const Garage := preload("res://scripts/ride_garage.gd")
const Jobs := preload("res://scripts/ride_passenger_jobs.gd")
const Events := preload("res://scripts/ride_events.gd")
const Stunts := preload("res://scripts/ride_stunts.gd")
const OUTPUT := "res://.runtime/qa-pack-j/"
const SHADERS := {
	"res://assets/garage/studio_floor.gdshader": "floor_light",
	"res://assets/coast/harbor_street.gdshader": "finish",
	"res://assets/coast/city_facade.gdshader": "surface_kind",
	"res://assets/coast/city_shop_window.gdshader": "evening",
	"res://assets/weather/harbor_paving.gdshader": "surface_kind",
	"res://assets/cape_showcase/cockpit/speedometer_glass.gdshader": "",
	"res://assets/models/bike_instrument.gdshader": "rpm_ratio",
}

var demo: Node3D
var failures: Array[String] = []
var checks := 0
var metrics := {}
var capturing := false

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	capturing = DisplayServer.get_name() != "headless"
	if capturing:
		DirAccess.make_dir_recursive_absolute(OUTPUT)
		check(root.size == Vector2i(1280, 800), "窗口为 1280×800")
	demo = Demo.instantiate()
	demo.testing = true
	root.add_child(demo)
	demo.test_controls = {"throttle":0.0, "steer":0.0, "rear":0.0, "front":0.0, "clutch":0.0, "wheelie":false}
	demo.weather_clock.set_hour(15.5)
	demo.weather_clock.set_mode("sun", 0.0)
	demo.ride_event.selection = Events.TOUR
	_check_shaders()
	_check_labels()
	var station: Dictionary = demo.passenger_jobs.terminals.filter(
		func(place: Dictionary) -> bool: return place.title == "Seafarers Market")[0]
	await _check_guide(station)
	_check_flow(station)
	_check_layout()
	if capturing:
		await _capture(station)
	print("PACK_J ", JSON.stringify({"checks":checks, "failures":failures, "metrics":metrics}))
	demo.queue_free()
	await process_frame
	quit(0 if failures.is_empty() else 1)

func _check_shaders() -> void:
	for path: String in SHADERS:
		var shader := load(path) as Shader
		check(shader != null and shader.get_mode() == Shader.MODE_SPATIAL and shader.get_rid().is_valid(),
			"加载空间着色器 " + path)
		if capturing and shader != null and not SHADERS[path].is_empty():
			var uniforms := shader.get_shader_uniform_list()
			check(uniforms.any(func(entry: Dictionary) -> bool: return entry.name == SHADERS[path]),
				"Forward+ 识别着色器参数 " + path)
	var plaza: ShaderMaterial = demo.world.regional._scenery._finishes["station_plaza"]
	check(plaza.get_shader_parameter("surface_kind") == 5, "站前广场使用 1.8 米分缝材质")

func _check_labels() -> void:
	var original_adapted := 0
	for profile: Dictionary in Profiles.ALL:
		var label := Garage.contract_recommendation(profile)
		var expected: bool = profile.kind in ["adv", "dirt", "motard"]
		original_adapted += int(expected)
		check(not label.is_empty() and ("+10%" in label) == expected, profile.name + " 原厂契约标签")
		var tuned := profile.duplicate()
		tuned.tire_upgrade = 1
		check("升级胎 +10%" in Garage.contract_recommendation(tuned), profile.name + " 升级胎标签")
		demo.passenger_jobs.update_conditions(Vector2(1, 0), false, profile)
		var untreated: Vector2i = demo.passenger_jobs._conditions({"features":"城内街网"})
		demo.passenger_jobs.update_conditions(Vector2(1, 0), false, tuned)
		var upgraded: Vector2i = demo.passenger_jobs._conditions({"features":"城内街网"})
		check(untreated == Vector2i(25, int(expected)) and upgraded == Vector2i(25, 1),
			profile.name + " 标签与雨天津贴一致")
	metrics.bikes = Profiles.ALL.size()
	metrics.factory_weather_adapted = original_adapted

func _check_guide(station: Dictionary) -> void:
	var jobs: Jobs = demo.passenger_jobs
	var start: Vector3 = station.at + Vector3.RIGHT * 12.0
	jobs.start_harbor_guide()
	jobs.guide_shift(9, 1)
	check(jobs.guide_stage == 1 and "二挡" in demo._career_card()[1], "一挡保留起步引导")
	jobs.guide_shift(9, 2)
	jobs.update(.2, start, true, 9, 50, "", false)
	demo.hud.passenger_job = jobs.prompt(start, 9, true)
	check(jobs.guide_stage == 2 and "泊位" in demo._career_card()[0], "升二挡提示驶入泊位")
	demo._place_bike(station.at + Vector3.UP * .12, station.yaw)
	await ticks(36)
	demo._update_hud()
	var offer: PackedStringArray = demo._career_card()
	check("选择契约" in offer[0] and "A / F5" in offer[1] and "↑ / F9" in offer[1], "泊位内提示接客和换单")
	check(demo.cycle_passenger_offer() and "平稳专车" in jobs.prompt(station.at, 0).detail, "新手可换单")
	for choice in 3:
		demo.cycle_passenger_offer()
	demo.activate_or_interact()
	check(jobs.guide_stage == 3 and demo.navigation.active() and "青线" in demo._career_card()[2], "接客推进青线导航")
	if jobs.trip.is_empty():
		return
	var destination: Dictionary = jobs.trip.destination
	check("载客完成" in jobs.interact(destination.at, 0, true) and jobs.guide_stage == 0, "送达后收起首单引导")
	demo._sync_passenger()

func _check_flow(station: Dictionary) -> void:
	var angle := deg_to_rad(24.0)
	var slide := deg_to_rad(8.0)
	demo.hud.flow_seconds = 0.0
	demo._flow_cooldown = 0.0
	demo.step_corner_feedback(1.59, angle, 0.0, true, false)
	check(demo.hud.flow_seconds == 0.0, "未满 1.6 秒不发提示")
	demo.step_corner_feedback(.02, angle, 0.0, true, false)
	check("丝滑压弯" in demo.hud.flow_text and demo.hud.flow_seconds > 0.0, "持续纯抓地压弯触发")
	demo.hud.flow_seconds = 0.0
	demo.step_corner_feedback(8.0, angle, 0.0, true, false)
	check(demo.hud.flow_seconds == 0.0, "同一弯冷却结束也不重复")
	demo.step_corner_feedback(.1, 0.0, 0.0, true, false)
	demo.step_corner_feedback(2.0, angle, slide, true, false)
	check(demo.hud.flow_seconds == 0.0, "打滑不触发")
	demo.step_corner_feedback(2.0, angle, 0.0, true, true)
	demo.step_corner_feedback(1.7, angle, 0.0, true, false)
	check(demo.hud.flow_seconds == 0.0, "碰撞后的短暂宽限内不触发")
	demo.step_corner_feedback(3.0, 0.0, 0.0, true, false)
	var traps = demo.speed_traps
	var marker: Dictionary = traps.locations[0]
	var gate: Dictionary = marker.gate
	var before: Vector3 = gate.position - gate.forward
	var after: Vector3 = gate.position + gate.forward
	traps.cross_line(before, after, 45, 45, gate.forward, "pack_j")
	check(traps.last_silver_or_gold == 0, "铜牌测速不触发")
	traps.cross_line(before, after, 72, 72, gate.forward, "pack_j")
	demo.show_speed_feedback(traps.last_silver_or_gold, false)
	check(demo.hud.flow_seconds == 0.0, "非干净过门不触发")
	demo.show_speed_feedback(traps.last_silver_or_gold, true)
	check(traps.last_silver_or_gold == 72 and "72 km/h" in demo.hud.flow_text, "真实测速门银牌触发微提示")
	check(not demo._show_flow("冷却检查"), "微提示共享冷却")
	var jobs: Jobs = demo.passenger_jobs
	var at: Vector3 = station.at
	var entry := at + Vector3.RIGHT * 6.0
	jobs.update(.2, entry, true, 9, 50, "", false)
	jobs.reset_parking_feedback()
	check(not jobs.step_parking_feedback(.8, at, 0, true, true), "出生在泊位不奖励")
	jobs.step_parking_feedback(.15, entry, 9, true, false)
	check(not jobs.step_parking_feedback(.8, at, 0, true, true), "不平顺进站不奖励")
	jobs.reset_parking_feedback()
	jobs.step_parking_feedback(.15, entry, 9, true, true)
	check(not jobs.step_parking_feedback(.4, at, 0, true, true), "停靠保持不足不奖励")
	check(jobs.step_parking_feedback(.31, at, 0, true, true), "稳健驶入并停稳触发")
	check(not jobs.step_parking_feedback(.8, at, 0, true, true), "同一泊位不重复")

func _check_layout() -> void:
	var hud = demo.hud
	var flow: Rect2 = hud.flow_bounds(1280, 800)
	var reserved := [Rect2(524, 320, 232, 160), Rect2(991, 324, 289, 145), Rect2(1000, 607, 256, 150),
		Rect2(1070, 87, 186, 225), Rect2(643, 22, 615, 42)]
	check(flow.has_area() and Rect2(0, 0, 1280, 800).encloses(flow), "微提示位置在屏幕内")
	for region: Rect2 in reserved:
		check(not flow.intersects(region), "微提示与 HUD 保留区净距")
	var prior: Dictionary = hud.passenger_job
	hud.passenger_job = {"title":"送往 Liberty Heights · Federal Intercity Passenger Terminal and Overnight Transfer Platform",
		"hint":"A / F5 接客 · ↑ / F9 换契约", "detail":"平稳专车 · 安全 15 连胜", "change_offer":true}
	var passenger: Rect2 = hud._passenger_layout(1280, 800)
	check(not flow.intersects(passenger) and passenger.end.x < 1000.0, "长站名与微提示、仪表区无重叠")
	hud.passenger_job = prior

func _capture(station: Dictionary) -> void:
	demo._place_bike(station.at + Vector3.UP * .12, station.yaw)
	await ticks(38)
	demo.open_garage()
	demo.garage._select(2, true)
	for frame in 180:
		if demo.garage._preview_index == 2 and demo.garage._preview != null and not demo.garage._loading.visible:
			break
		await RenderingServer.frame_post_draw
	check(demo.garage._preview_index == 2 and not demo.garage._loading.visible, "摄影棚车辆加载完成")
	await shot("garage-studio")
	demo.close_overlay()
	await ticks(12)
	demo.set_physics_process(false)
	demo.hud.hide()
	var original: Transform3D = demo.camera.global_transform
	var original_fov: float = demo.camera.fov
	demo.camera.global_position = demo.bike.global_transform * Vector3(-4.5, 2.55, -2.4)
	demo.camera.look_at(demo.bike.global_transform * Vector3(.55, 2.16, -16.0))
	demo.camera.fov = 72.0
	await shot("station-plaza")
	demo.camera.global_position = demo.bike.global_transform * Vector3(0, 1.57, .12)
	demo.camera.look_at(demo.bike.global_transform * Vector3(0, 1.02, -.43))
	demo.camera.fov = 48.0
	await shot("cockpit-gloves")
	demo.camera.global_transform = original
	demo.camera.fov = original_fov
	demo.hud.show()
	demo.set_physics_process(true)
	demo._start_at_practice_pad()
	var center := Stunts.PAD.get_center()
	demo._place_bike(Vector3(center.x, demo.world.height_at(center.x, center.y) + .17, center.y), -PI * .5)
	await ticks(35)
	demo._flow_cooldown = 0.0
	demo.hud.flow_seconds = 0.0
	demo.model.gear = 2
	demo.model.speed_kph = 45.0
	demo.model.rpm = demo.model.linked_rpm(2)
	demo.test_controls.steer = .92
	demo.test_controls.throttle = .50
	var peak_lean := 0.0
	for tick in 175:
		await ticks(1)
		peak_lean = maxf(peak_lean, absf(rad_to_deg(demo.motion.lean)))
		if demo.hud.flow_seconds > 0.0 and "丝滑压弯" in demo.hud.flow_text:
			break
	var live: bool = demo.hud.flow_seconds > 0.0 and "丝滑压弯" in demo.hud.flow_text
	metrics.live_corner = {"triggered":live, "peak_lean_deg":peak_lean}
	check(live, "窗口实骑触发丝滑压弯")
	if live:
		demo.set_physics_process(false)
		demo.hud.flow_seconds = minf(demo.hud.flow_seconds, 2.0)
		demo.hud.queue_redraw()
		for frame in 16:
			await RenderingServer.frame_post_draw
		await shot("flow-feedback")

func shot(label: String) -> void:
	demo.camera.reset_physics_interpolation()
	for frame in 8:
		await RenderingServer.frame_post_draw
	var picture := root.get_texture().get_image()
	check(picture.get_size() == Vector2i(1280, 800) and picture.save_png(OUTPUT + label + ".png") == OK,
		"窗口实拍 " + label)

func ticks(count: int) -> void:
	for tick in count:
		await physics_frame

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures.append(message)
		push_error(message)
