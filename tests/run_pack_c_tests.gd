extends SceneTree

const Demo = preload("res://ride_demo.tscn")
const Events = preload("res://scripts/ride_events.gd")
const OUTPUT := "res://.runtime/qa-pack-c/stills/"
var demo: Node3D
var failures: Array[String] = []
var metrics := {}
var capturing := false
var checks := 0
var input := {"throttle":0.0,"steer":0.0,"rear":0.0,"front":0.0,"clutch":0.0,"wheelie":false}

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	if "--drift-input-check" in OS.get_cmdline_user_args():
		demo = Demo.instantiate()
		_check_keyboard_cornering()
		_check_stick_braking()
		demo.free()
		print("DRIFT_INPUT ", JSON.stringify({"metrics": metrics, "failures": failures}))
		quit(0 if failures.is_empty() else 1)
		return
	capturing = "--pack-c-capture" in OS.get_cmdline_user_args() and DisplayServer.get_name() != "headless"
	if capturing:
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT))
	demo = Demo.instantiate()
	root.add_child(demo)
	demo.test_controls = input
	demo.weather_clock.set_hour(14.5)
	var dry := await _corner(false, 0)
	var wet := await _corner(true, 0)
	var adv := await _corner(false, 2)
	var sport := await _corner(false, 1)
	metrics.corner = {"street_dry":dry,"street_wet":wet,"adv_dry":adv,"sport_dry":sport}
	check(wet.peak_slip > dry.peak_slip and wet.peak_lean < dry.peak_lean, "湿弯滑角增大、倾角减小")
	for data: Dictionary in [dry,wet,adv,sport]:
		check(data.caught < data.peak_slip and data.settle_s > 0 and data.exit_kph > 10, "反打收敛并驶出")
	check(dry.roll_deg_s > adv.roll_deg_s, "街车入弯更敏捷")
	check(sport.roll_deg_s > adv.roll_deg_s and sport.roll_deg_s < dry.roll_deg_s, "仿赛倾倒响应位于街车与长轴车型之间")
	await practice(1,false,30.0)
	input.throttle = 1.0
	var powered_pitch := 0.0
	for frame in 75:
		await ticks(1)
		powered_pitch = maxf(powered_pitch,rad_to_deg(demo.stunt.pitch))
	metrics.power_lift_deg = powered_pitch
	check(powered_pitch > .05 and powered_pitch < 13.0, "仿赛低挡带油产生渐进轻抬头")
	var street_lift := await _wheelie(0)
	var adv_lift := await _wheelie(2)
	metrics.wheelie = {"street":street_lift,"adv":adv_lift}
	check(street_lift.pitch > adv_lift.pitch and adv_lift.pitch > 8, "短轴街车抬头幅度更大")
	for data: Dictionary in [street_lift,adv_lift]:
		check(data.touchdowns == 1 and data.fork_mm > 8 and data.final_mm < 2, "落地单次触发且回弹稳定")
	_camera_response()
	await _career()
	print("PACK_C ",JSON.stringify({"checks":checks,"metrics":metrics,"failures":failures}))
	demo.queue_free()
	await process_frame
	quit(0 if failures.is_empty() else 1)

func _check_keyboard_cornering() -> void:
	var surfaces := {"晴天铺装": Vector3.ZERO, "雨天铺装": Vector3(0, .85, .4), "湿路肩": Vector3(.75, .65, .4)}
	var frames := 0
	var slide_frames := 0
	for key: Key in [KEY_A, KEY_D]:
		demo.keys = {KEY_W: true, key: true}
		var controls: Dictionary = demo._read_controls()
		check(controls.throttle == 1.0 and controls.steer == (-1.0 if key == KEY_A else 1.0)
			and controls.rear == 0.0 and controls.front == 0.0, "键盘满油满舵且双刹释放")
		for label: String in surfaces:
			var surface: Vector3 = surfaces[label]
			demo.stunt.reset()
			var before := slide_frames
			for speed in range(24, 86):
				for frame in 60:
					demo.stunt.step(1.0/60.0, controls, speed, 2, true, false, 1.0, surface.x,
						0.0, false, 0.0, 8.0, 1.25, Vector2(surface.y, surface.z))
					frames += 1
					if demo.stunt.sliding or demo.stunt.slip != 0.0:
						slide_frames += 1
			check(slide_frames == before, "%s %s 无后刹全程压弯" % [OS.get_keycode_string(key), label])
	metrics.keyboard_frames = frames
	metrics.slide_frames = slide_frames

func _check_stick_braking() -> void:
	for side: float in [-1.0, 1.0]:
		var previous := 0.0
		for degrees in range(91):
			var angle := deg_to_rad(degrees)
			var lx := side * cos(angle)
			var ly := sin(angle)
			var controls: Dictionary = demo.model.process_axes([lx, ly, 0, 0, 0, 1])
			var rear: float = controls.rear
			check(is_equal_approx(controls.steer, demo.model.signed_axis(lx, demo.model.steer_deadzone)), "转向保留原行程")
			check(rear >= previous, "向下推杆连续加深后刹")
			if degrees <= 20:
				check(is_zero_approx(rear), "浅偏下 %d° 后刹为零" % degrees)
			elif degrees >= 35:
				check(is_equal_approx(rear, demo.model.positive_axis(ly, demo.model.rear_deadzone)), "斜下 %d° 保留后刹行程" % degrees)
			previous = rear

func ticks(count: int) -> void:
	for tick in count:
		await physics_frame

func neutral() -> void:
	for key: String in input:
		input[key] = false if key == "wheelie" else 0.0

func _camera_response() -> void:
	if demo.third_person:
		demo.toggle_camera()
	demo.model.speed_kph = 0.0
	demo._update_camera(1.0,true)
	var base: float = demo.camera.fov
	demo.model.speed_kph = 155.0
	demo._update_camera(1.0/60.0)
	var first: float = demo.camera.fov - base
	for frame in 180:
		demo._update_camera(1.0/60.0)
	var high: float = demo.camera.fov
	demo.model.speed_kph = 0
	for frame in 180:
		demo._update_camera(1.0/60.0)
	check(first > 0.0 and first < .75 and high > base+4.9 and absf(demo.camera.fov-base) < .02,"视野渐宽且减速平稳回归")
	metrics.fov = {"base":base,"first_frame_deg":first,"high":high,"recovered":demo.camera.fov}

func practice(index: int, wet: bool, speed: float) -> void:
	neutral()
	demo.ride_event.cancel()
	demo.model.speed_kph = 0
	demo.select_bike(index)
	demo._start_at_practice_pad()
	demo.ride_event.selection = Events.TOUR
	demo.weather_clock.set_mode("rain" if wet else "sun", 0.0)
	await ticks(36)
	demo.model.gear = 1
	demo.model.speed_kph = speed
	demo.model.rpm = demo.model.linked_rpm(1)

func _corner(wet: bool, index: int) -> Dictionary:
	await practice(index,wet,42)
	if not demo.third_person:
		demo.toggle_camera()
	input.steer = .74
	input.throttle = .72
	input.rear = .62
	var roll := 0.0
	var peak_lean := 0.0
	var peak_slip := 0.0
	for frame in 32:
		var before: float = demo.motion.lean
		await ticks(1)
		roll = maxf(roll, absf(rad_to_deg(demo.motion.lean-before)) * 60)
		peak_lean = maxf(peak_lean,absf(rad_to_deg(demo.motion.lean)))
		peak_slip = maxf(peak_slip,absf(rad_to_deg(demo.stunt.slip)))
	if index == 0:
		await shot("drift-wet" if wet else "drift-dry")
		if capturing:
			demo.toggle_camera()
			await shot("cockpit-wet" if wet else "cockpit-dry")
			demo.toggle_camera()
	input.steer = -.46
	input.rear = 0.0
	input.throttle = .45
	await ticks(15)
	var caught := absf(rad_to_deg(demo.stunt.slip))
	neutral()
	input.rear = .12
	var settle := 0
	for frame in 80:
		await ticks(1)
		if settle == 0 and absf(demo.stunt.slip) < deg_to_rad(1.0):
			settle = frame + 1
	return {"peak_slip":peak_slip,"peak_lean":peak_lean,"roll_deg_s":roll,"caught":caught,
		"settle_s":settle/60.0,"exit_kph":demo.model.speed_kph}

func _wheelie(index: int) -> Dictionary:
	await practice(index,false,23)
	input.throttle = .86
	input.wheelie = true
	await ticks(54)
	var pitch := rad_to_deg(demo.stunt.pitch)
	if index == 0:
		await shot("wheelie-up")
	input.rear = .57
	var peak := 0.0
	var contacts := 0
	var since_touch := -1
	for frame in 78:
		await ticks(1)
		if demo.dynamics.front_touchdown:
			contacts += 1
			since_touch = 0
		if since_touch >= 0:
			since_touch += 1
		peak = maxf(peak,demo.dynamics.landing_travel)
		if index == 0 and since_touch == 5:
			await shot("wheelie-touch")
	return {"pitch":pitch,"fork_mm":peak*1000,"touchdowns":contacts,"final_mm":absf(demo.dynamics.landing_travel)*1000}

func _career() -> void:
	neutral()
	demo.model.speed_kph = 0
	demo.select_bike(0)
	demo._start_in_region("beacon_harbor")
	demo.ride_event.selection = Events.TOUR
	if demo.third_person:
		demo.toggle_camera()
	await ticks(36)
	var jobs = demo.passenger_jobs
	var source: Dictionary = jobs.nearest_terminal(demo.bike.position)
	check(jobs.guide_stage == 1 and not source.is_empty(), "港区初始提示")
	await shot("first-job-guide")
	input.throttle = .78
	for frame in 300:
		await ticks(1)
		if demo.model.speed_kph >= 9.0:
			break
	demo.queued.up = true
	await ticks(28)
	check(jobs.guide_stage == 2,"玩家升挡推进引导（挡位 %d，车速 %.2f，%s）" % [demo.model.gear,demo.model.speed_kph,demo.model.last_shift])
	input.throttle = .25
	for frame in 360:
		var remaining: float = (demo.bike.position - Vector3(source.at)).slide(Vector3.UP).length()
		if remaining < 3.5:
			break
		await ticks(1)
	input.throttle = 0.0
	input.front = .8
	await ticks(60)
	check((demo.bike.position - Vector3(source.at)).slide(Vector3.UP).length() < 4.5,"实骑驶入首单车位并制停")
	neutral()
	await shot("guide-pickup")
	demo.activate_or_interact()
	check(jobs.guide_stage == 3 and not jobs.trip.is_empty() and demo.navigation.active(),"真实互动接客并开始导航")
	if jobs.trip.is_empty():
		return
	var target: Dictionary = jobs.trip.destination
	var initial: int = demo.economy.balance
	var base: int = jobs.trip.pay
	var features: String = jobs.trip.features
	var path: PackedVector3Array = demo.navigation.route
	var travelled := 0.0
	for index in range(1,path.size()):
		var span := path[index] - path[index-1]
		travelled += span.length()
		if travelled > 48.0 and span.length() > 2.0:
			var forward := span.slide(Vector3.UP).normalized()
			var start := path[index-1].lerp(path[index], .5) + forward.cross(Vector3.UP)*1.5
			start.y = demo.world.height_at(start.x,start.z)+.16
			demo._place_bike(start,atan2(-forward.x,-forward.z))
			break
	input.throttle = .32
	await ticks(70)
	await shot("bonus-enroute")
	await park(target)
	demo.activate_or_interact()
	check(jobs.guide_stage == 0 and jobs.receipt.get("total",0) == base + roundi(base*.15) and
		demo.economy.balance-initial == jobs.receipt.total, "安全奖金随首单结算，引导收起")
	await shot("bonus-paid")
	metrics.fare = {"route":features,"destination":target.title,"metres":jobs.receipt.metres,"safe":jobs.receipt.duplicate()}
	for reason: String in ["持续超速","闯红灯","发生碰撞"]:
		demo.activate_or_interact()
		if jobs.trip.is_empty():
			check(false,"下一单未建立")
			return
		jobs.update(2.1,demo.bike.position,true,80,50,"",false)
		jobs.update(.1,demo.bike.position,true,40,50,"",false)
		jobs.update(2.1,demo.bike.position,true,80,50,"",false)
		check(jobs.violation.is_empty(),"间断超速保留奖金")
		jobs.update(2.1,demo.bike.position,true,80 if reason == "持续超速" else 30,50,
			"护栏擦碰" if reason == "发生碰撞" else "",reason == "闯红灯")
		check(jobs.violation == reason and jobs._fare() == jobs.trip.pay, "违规锁存 " + reason)
		if reason == "持续超速":
			await shot("bonus-lost")
		await park(jobs.trip.destination)
		demo.activate_or_interact()
		check(jobs.receipt.bonus == 0 and jobs.receipt.reason == reason, "扣奖结算 " + reason)
	var event: Events = demo.ride_event
	var nearby := event.recommend_trial(demo.bike.position,"street")
	check(nearby.best == 0 and not nearby.title.is_empty(),"无历史时推荐附近计时段")
	event.selection = 1
	demo.activate_event()
	var stock_split := await ride_first_gate()
	check(stock_split > 0,"原厂车实骑第一门")
	if stock_split <= 0:
		return
	finish_course(event)
	check(not event.active and event.best_for("street") > 0,"记录完整基准")
	await park(target)
	check(demo.open_garage(),"可进入车库")
	demo.close_overlay()
	check(demo.rerun_offer.is_empty(),"原样出库不推送")
	demo.open_garage()
	demo._upgrade_bike(0,"engine")
	demo.close_overlay()
	check(demo.rerun_offer.get("index",-1) == 1 and demo.economy.upgrade_level(demo.profile,"engine") == 1, "改装后优先推荐有成绩路段")
	await shot("garage-offer")
	demo.queued.retry = true
	await ticks(4)
	check(event.active and event.comparison.has("splits"),"重跑按钮载入旧配置参考")
	if not event.active:
		return
	var tuned_split := await ride_first_gate()
	check(tuned_split > 0 and absf(event.split_delta-(tuned_split-stock_split)) < .02,"实骑过门差与记录一致")
	await shot("garage-split")
	finish_course(event)
	check("旧纪录" in event.debrief and "制动力" in event.result_detail,"完赛显示成绩及配置变化")
	metrics.rerun = {"stock_gate_s":stock_split,"tuned_gate_s":tuned_split,"comparison":event.debrief,"config":event.result_detail}
	await park(target)
	demo.open_garage()
	demo._equip_from_garage(1)
	check(demo.bike_index == 1 and demo.rerun_offer.get("bike","") == "street","换车保留原车成绩比较")

func park(station: Dictionary) -> void:
	neutral()
	demo._place_bike(station.at+Vector3.UP*.12,station.yaw)
	await ticks(42)

func ride_first_gate() -> float:
	var event: Events = demo.ride_event
	var gate: Dictionary = event.courses[event.selection].gates[0]
	input.throttle = .8
	for frame in 600:
		var heading: Vector3 = (gate.position-demo.bike.position).slide(Vector3.UP)
		var forward: Vector3 = -demo.bike.basis.z
		input.steer = clampf(-forward.signed_angle_to(heading.normalized(),Vector3.UP)*2.8,-.7,.7)
		await ticks(1)
		if event.gate_index > 0:
			return event._recording.checkpoints[0]
	return -1.0

func finish_course(event: Events) -> void:
	neutral()
	for gate: Dictionary in event.courses[event.selection].gates.slice(event.gate_index):
		var end: Vector3 = gate.position + gate.forward
		event.advance(2.0, gate.position-gate.forward, end, 42,"",42,true,false,Transform3D(Basis.looking_at(gate.forward),end))

func shot(label: String) -> void:
	if not capturing:
		return
	demo.set_physics_process(false)
	var saved_camera: Transform3D = demo.camera.global_transform
	if label.begins_with("wheelie-") or label.begins_with("drift-"):
		var center: Vector3 = demo.bike.global_position + Vector3.UP * .90
		var offset := Vector3(-3.6, 1.10, 1.9) if label.begins_with("wheelie-") else Vector3(-2.3, 1.55, 3.4)
		demo.camera.global_position = center + demo.bike.global_basis * offset
		demo.camera.look_at(center)
		demo.camera.reset_physics_interpolation()
	demo._update_hud()
	demo.hud.queue_redraw()
	for frame in 6:
		await RenderingServer.frame_post_draw
	check(root.get_texture().get_image().save_png(OUTPUT+label+".png") == OK,"实拍 " + label)
	demo.camera.global_transform = saved_camera
	demo.camera.reset_physics_interpolation()
	demo.set_physics_process(true)

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures.append(message)
		push_error(message)
