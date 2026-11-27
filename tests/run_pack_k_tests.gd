extends SceneTree

const Demo = preload("res://ride_demo.tscn")
const Model = preload("res://scripts/control_model.gd")
const Motion = preload("res://scripts/ride_motion.gd")
const Dynamics = preload("res://scripts/ride_dynamics.gd")
const Stunts = preload("res://scripts/ride_stunts.gd")
const Feedback = preload("res://scripts/feedback_model.gd")
const Weather = preload("res://scripts/ride_weather.gd")
const Economy = preload("res://scripts/ride_economy.gd")
const Chain = preload("res://scripts/ride_skill_chain.gd")
const Hud = preload("res://scripts/ride_hud.gd")
const Traffic = preload("res://scripts/coast_traffic.gd")
const Regional = preload("res://scripts/regional_traffic.gd")
const TrafficArt = preload("res://scripts/regional_traffic_art.gd")
const DT := 1.0 / 60.0
const TURN_FRAMES := 1200

var checks := 0
var failures: Array[String] = []
var metrics := {}
var demo: Node3D
var chain := Chain.new()
var economy := Economy.new()
var stunt := Stunts.new()
var dynamics := Dynamics.new()

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	_check_controls()
	_check_feedback()
	_check_styles()
	_check_traffic()
	_check_settlement()
	demo = Demo.instantiate()
	demo.testing = true
	root.add_child(demo)
	demo.set_physics_process(false)
	_check_layout()
	await _check_keyboard_turns()
	_check_camera()
	_check_live_chain()
	await _check_world_exit()
	demo.queue_free()
	await process_frame
	print("PACK_K ", JSON.stringify({"checks": checks, "failures": failures, "metrics": metrics}))
	quit(0 if failures.is_empty() else 1)

func _check_controls() -> void:
	var raw_lab := Model.new()
	check(is_equal_approx(raw_lab.process_axes([.20, 0, 0, 0, 0, 0]).steer,
		Model.signed_axis(.20, raw_lab.steer_deadzone)), "手柄标定实验室默认保持纯线性轴读数")
	var model := Model.new()
	model.comfortable_shifts = true
	var axis := func(value: float) -> float:
		return model.process_axes([value, 0, 0, 0, 0, 0]).steer
	check(axis.call(0.0) == 0.0 and axis.call(model.steer_deadzone) == 0.0
		and axis.call(-model.steer_deadzone) == 0.0, "中心与左右死区边界精确归零")
	check(axis.call(-1.0) == -1.0 and axis.call(1.0) == 1.0, "左右满舵端点精确不变")
	var micro: float = axis.call(.20)
	var linear := Model.signed_axis(.20, model.steer_deadzone)
	check(is_equal_approx(micro, lerpf(linear, pow(linear, 1.35), .45))
		and micro > 0.0 and micro < linear and is_equal_approx(axis.call(-.20), -micro), "中心微操曲线对称且细腻")
	model.centers[0] = .12
	check(axis.call(.12) == 0.0 and axis.call(1.0) == 1.0 and axis.call(-1.0) == -1.0,
		"校准中心后保留精确端点")
	var entering := Motion.new()
	var centering := Motion.new()
	var reversing := Motion.new()
	entering.step(DT, .5, 55.0)
	centering.steer = .5
	centering.step(DT, 0.0, 55.0)
	reversing.steer = .25
	reversing.step(DT, -.25, 55.0)
	var ordinary := entering.steer
	var release := .5 - centering.steer
	var counter := .25 - reversing.steer
	check(release > ordinary and counter > release, "相同转向行程下反打与回正均快于常规入弯")
	var crossed := false
	for tick in 12:
		reversing.step(DT, -.25, 55.0)
		if reversing.steer < 0.0:
			crossed = true
			break
	check(crossed, "连续反打越过中点")
	var fast := Motion.new()
	fast.step(DT, .5, 150.0)
	check(fast.steer < ordinary and fast.steer > ordinary * .80, "高速输入温和增加阻尼")

	var simulated := Dynamics.new()
	simulated.front_contact.grounded = true
	var bite := simulated.trail_bite(.22, 40.0)
	check(bite == 1.0 and simulated.trail_bite(.10, 23.0) > 0.0
		and simulated.trail_bite(.10, 23.0) < bite, "轻制动和入场车速平滑建立循迹增益")
	check(simulated.trail_bite(.05, 45.0) == 0.0 and simulated.trail_bite(.50, 45.0) == 0.0
		and simulated.trail_bite(.22, 18.0) == 0.0, "制动与车速门限精确归零")
	simulated.limited = true
	check(simulated.trail_bite(.22, 40.0) == 0.0, "触发制动限幅时撤销循迹增益")
	var standard := Motion.new()
	var assisted := Motion.new()
	standard.step(.08, .45, 40.0)
	assisted.step(.08, .45, 40.0, bite)
	var fork_gain := assisted.fork_angle / standard.fork_angle
	check(fork_gain > 1.0 and fork_gain <= 1.0851 and absf(assisted.lean) > absf(standard.lean),
		"循迹制动提高前轮指向和倾角建立速度")

	var capacity := 8.5
	var knee := .82 * capacity
	var epsilon := .001
	var left_slope := (Motion.soft_lateral_force(knee, capacity) - Motion.soft_lateral_force(knee - epsilon, capacity)) / epsilon
	var right_slope := (Motion.soft_lateral_force(knee + epsilon, capacity) - Motion.soft_lateral_force(knee, capacity)) / epsilon
	check(Motion.soft_lateral_force(-knee, capacity) == -knee and Motion.soft_lateral_force(2.0, capacity) == 2.0,
		"软饱和在正负抓地拐点以内完全线性")
	check(absf(left_slope - 1.0) < .0001 and absf(right_slope - left_slope) < .0001, "软饱和拐点两侧一阶导数连续")
	var crest := Motion.soft_lateral_force(capacity, capacity)
	check(crest < capacity and Motion.soft_lateral_force(1.3 * capacity, capacity) > crest
		and is_equal_approx(Motion.soft_lateral_force(capacity * 8.0, capacity), capacity)
		and is_equal_approx(Motion.soft_lateral_force(-capacity, capacity), -crest)
		and Motion.soft_lateral_force(2.0, 0.0) == 0.0, "侧向力平滑渐近正负抓地上限")
	metrics.handling = {"steer_at_0_20": micro, "recenter_rate_ratio": release / ordinary,
		"countersteer_rate_ratio": counter / ordinary, "trail_fork_gain_percent": (fork_gain - 1.0) * 100.0,
		"grip_knee_slopes": [left_slope, right_slope]}

func _check_feedback() -> void:
	var base := Feedback.strength(900.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.0)
	var gravel := Feedback.strength(900.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.0, .8)
	var lateral := Feedback.strength(900.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0, .95)
	var landing := Feedback.strength(900.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 1.0)
	check(base.is_equal_approx(Vector2(.08, .04)), "七参数震动保持原有结果")
	check(gravel.x > base.x and gravel.y == base.y and lateral.x > base.x and lateral.y == base.y,
		"碎石颗粒和高侧向负载加强高频")
	check(landing.y > landing.x and landing.y <= .450001, "前轮落地主打低频且遵守强度上限")

func _step(seconds: float, speed := 0.0, lean := 0.0, stable := true) -> void:
	chain.step(seconds, economy, true, false, speed, lean, stunt, dynamics, stable, Vector3.ZERO, Vector3.ZERO)

func _check_styles() -> void:
	dynamics.front_contact.grounded = true
	dynamics.rear_contact.grounded = true
	_step(.5, 109.99, deg_to_rad(20.9))
	check(chain.total_points == 0, "极速和倾角门限以下保持零分")
	_step(.5, 110.0)
	check(chain.total_points == 40 and chain.action_text.begins_with("极速疾驰") and chain.multiplier == 1.1,
		"双轮干净行驶达 110 km/h 触发极速疾驰")
	_step(.5, 68.0, deg_to_rad(-21.0))
	check(chain.total_points > 40 and chain.action_text.begins_with("丝滑压弯"), "左右倾角绝对值达 21° 触发丝滑压弯")
	stunt.sliding = true
	stunt.slip = deg_to_rad(-8.9)
	var points := chain.total_points
	_step(.5, 70.0, deg_to_rad(22.0))
	check(chain.total_points == points, "不足 9° 的滑移没有漂移积分，也不计入干净压弯")
	stunt.slip = deg_to_rad(-9.0)
	_step(.5, 70.0, deg_to_rad(22.0))
	check(chain.action_text.begins_with("动力漂移") and chain.total_points >= points + 70, "达 9° 的真漂移持续高分")
	stunt.reset()
	stunt.lifting = true
	stunt.pitch = deg_to_rad(6.0)
	dynamics.front_contact.grounded = false
	_step(.5, 48.0)
	check(chain.action_text.begins_with("独轮翘头"), "实际翘头达 6° 触发独轮翘头")
	chain = Chain.new()
	stunt.reset()
	_step(DT, 45.0)
	dynamics.rear_contact.grounded = false
	_step(.19, 45.0)
	dynamics.rear_contact.grounded = true
	dynamics.front_contact.grounded = true
	_step(DT, 45.0)
	check(chain.total_points == 0, "不足 0.20 秒的双轮离地不计分")
	dynamics.front_contact.grounded = false
	dynamics.rear_contact.grounded = false
	for tick in 12:
		_step(DT, 45.0)
	check(chain.total_points == 0, "空中等待双轮落地")
	dynamics.rear_contact.grounded = true
	_step(DT, 45.0)
	dynamics.front_contact.grounded = true
	_step(DT, 45.0)
	check(chain.total_points == 180 and chain.action_text == "飞跃腾空 · +180"
		and chain.chain_timer == 3.0, "双轮离地 0.20 秒后平稳落地立即加 180 分")
	dynamics.front_contact.grounded = false
	dynamics.rear_contact.grounded = false
	_step(.21, 45.0)
	dynamics.front_contact.grounded = true
	dynamics.rear_contact.grounded = true
	_step(DT, 45.0, 0.0, false)
	check(chain.total_points == 180, "不平稳落地不计分")

func _check_traffic() -> void:
	chain = Chain.new()
	var traffic := Traffic.new()
	root.add_child(traffic)
	var local_car := AnimatableBody3D.new()
	local_car.sync_to_physics = false
	traffic.add_child(local_car)
	local_car.position = Vector3(3.89, 0.0, 0.0)
	traffic.cars = [{"body": local_car}]
	var regional := Regional.new()
	traffic.add_child(regional)
	traffic.regional = regional
	var regional_car := Regional.Car.new()
	regional_car.rig = TrafficArt.Vehicle.new()
	regional_car.rig.body = AnimatableBody3D.new()
	regional_car.rig.body.sync_to_physics = false
	regional.add_child(regional_car.rig.body)
	regional_car.rig.body.position = Vector3(-3.9, 0.0, 0.0)
	regional._cars.append(regional_car)

	var approach := Vector3(0.0, 0.0, 1.0)
	var away := Vector3(0.0, 0.0, -1.0)
	chain.step(DT, economy, true, false, 49.99, 0.0, stunt, dynamics, true, approach, away, traffic)
	check(chain.total_points == 0, "低于 50 km/h 的擦肩无分")
	local_car.hide()
	chain.step(DT, economy, true, false, 50.0, 0.0, stunt, dynamics, true, approach, away, traffic)
	check(chain.total_points == 0, "不可见车辆及 3.9 m 边界外无分")
	local_car.show()
	chain.step(DT, economy, true, false, 50.0, 0.0, stunt, dynamics, true, approach, away, traffic)
	check(chain.total_points == 150 and chain.multiplier == 1.25 and chain.chain_timer == 3.0
		and chain.action_text == "惊险擦肩 · +150", "可见镇区车辆在 3.9 m 内掠过立即加分和倍率")
	chain.step(DT, economy, true, false, 50.0, 0.0, stunt, dynamics, true, approach, approach, traffic)
	chain.step(DT, economy, true, false, 50.0, 0.0, stunt, dynamics, true, away, approach, traffic)
	check(chain.total_points == 150, "停留及折返均无法重复结算同一车辆")
	regional_car.rig.body.position.x = -3.85
	chain.step(DT, economy, true, false, 50.0, 0.0, stunt, dynamics, true, approach, away, traffic)
	check(chain.total_points == 338 and chain.multiplier == 1.5, "区域车辆独立计分并使用当前倍率")
	_step(3.4)
	regional_car.rig.body.hide()
	chain.step(.01, economy, true, false, 50.0, 0.0, stunt, dynamics, true, approach, away, traffic)
	check(chain.total_points == 0, "同一车辆在 3.5 秒冷却内仍无法加分")
	chain.step(.10, economy, true, false, 50.0, 0.0, stunt, dynamics, true, away, approach, traffic)
	check(chain.total_points == 150, "经过 3.5 秒可再次擦肩计分")
	traffic.queue_free()

func _check_settlement() -> void:
	chain = Chain.new()
	economy = Economy.new()
	var start := economy.balance
	_step(.5, 115.0)
	_step(3.0)
	check(chain.total_points == 0 and chain.receipt_text.is_empty() and economy.balance == start,
		"总分不足 100 时到期清除且无奖金")
	_step(1.5, 115.0)
	_step(2.99)
	check(chain.total_points == 132 and economy.balance == start and chain.chain_timer > 0.0, "连击在 3 秒到期前保留")
	_step(.01)
	check(chain.total_points == 0 and chain.multiplier == 1.0 and economy.balance == start + 10
		and chain.receipt_points == 132 and chain.receipt_seconds > 0.0, "3 秒到期结算最低奖金并保留淡出回执")
	_step(2.5)
	check(economy.balance == start + 10 and chain.receipt_seconds == 0.0, "结算仅入账一次且回执会消失")

	var save_path := "res://.runtime/tmp/pack-k-career-%d.cfg" % OS.get_process_id()
	economy = Economy.new()
	economy.load_career(save_path, "")
	_step(25.0, 122.0)
	var points := chain.total_points
	check(chain.multiplier == 5.0 and points >= 2400 and chain.chain_timer == 3.0, "长连击达到倍率上限并不断续命")
	_step(3.0)
	var reopened := Economy.new()
	reopened.load_career(save_path, "")
	check(economy.balance == start + 120 and reopened.balance == economy.balance
		and reopened.trips_completed == 0, "封顶奖金持久化且乘客职业统计保持原值")
	check(DirAccess.remove_absolute(save_path) == OK, "清理隔离存档")
	metrics.chain = {"max_multiplier": 5.0, "banked_points": points, "payout_floor": 10, "payout_cap": 120}

func _check_layout() -> void:
	var badge := Hud.skill_chain_bounds(1280.0, 800.0)
	check(badge == Rect2(498, 76, 284, 46), "1280×800 连击徽章坐标精确")
	for region: Rect2 in [Rect2(524, 320, 232, 160), Rect2(991, 324, 289, 145), Rect2(1000, 607, 256, 150),
			Rect2(1070, 87, 186, 225), Rect2(643, 22, 615, 42), Rect2(24, 112, 370, 217), Hud.flow_bounds(1280, 800)]:
		check(not badge.intersects(region), "徽章与保留区 %s 零相交" % region)
	var hud: Hud = demo.hud
	hud.passenger_job = {"title": "送往 Liberty Heights · Federal Intercity Passenger Terminal and Overnight Transfer Platform",
		"hint": "A / F5 接客 · ↑ / F9 换契约", "detail": "平稳专车 · 安全 15 连胜", "change_offer": true}
	hud.career_card = PackedStringArray(["载客生涯 · 平稳专车", "安全连胜 · 15 次",
		"已送达 Federal Intercity Passenger Terminal and Overnight Transfer Platform · +$1,240"])
	hud.workshop_route_available = true
	var passenger := hud._passenger_layout(1280, 800)
	var career := hud._career_layout(800, passenger)
	check(passenger.has_area() and not badge.intersects(passenger), "徽章与超长站名乘客卡零相交")
	check(career.has_area() and not badge.intersects(career), "徽章与生涯卡零相交")

func _check_keyboard_turns() -> void:
	var slab := StaticBody3D.new()
	var collision := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(980, 1, 980)
	collision.shape = box
	slab.add_child(collision)
	slab.position = Vector3(-30, 59.5, 0)
	root.add_child(slab)
	demo.set_physics_process(true)
	var ground_cases := {"干路": [Weather.Mode.SUNNY, false], "雨路": [Weather.Mode.RAIN, false],
		"碎石路": [Weather.Mode.SUNNY, true]}
	var observed := {}
	for surface: String in ground_cases:
		var wet: int = ground_cases[surface][0]
		var loose: bool = ground_cases[surface][1]
		demo.weather.set_weather(wet, 0.0)
		slab.set_meta("loose_tire_surface", int(loose))
		for key: Key in [KEY_A, KEY_D]:
			demo.keys.clear()
			demo._place_bike(slab.position + Vector3.UP * .55, 0.0)
			for tick in 22:
				await physics_frame
			check(demo.bike.is_on_floor() and demo.dynamics.front_contact.loose == int(loose)
				and demo.dynamics.rear_contact.loose == int(loose), "%s 测试双轮在指定路面就位" % surface)
			demo.keys[KEY_W] = true
			demo.keys[key] = true
			var slide_frames := 0
			var loaded_frames := 0
			var valid_frames := 0
			var peak_speed := 0.0
			for tick in TURN_FRAMES:
				await physics_frame
				var speed: float = demo.model.speed_kph
				peak_speed = maxf(peak_speed, speed)
				if demo.stunt.sliding or absf(demo.stunt.slip) > .000001:
					slide_frames += 1
				if demo.controls.throttle == 1.0 and demo.controls.rear == 0.0 \
						and demo.controls.steer == (-1.0 if key == KEY_A else 1.0) \
						and demo.bike.is_on_floor() and demo.collision_response.last_impact.is_empty() \
						and demo.dynamics.front_contact.loose == int(loose) and demo.dynamics.rear_contact.loose == int(loose) \
						and is_equal_approx(demo.weather.surface_state.x, float(wet == Weather.Mode.RAIN)):
					valid_frames += 1
					if speed >= 25.0 and absf(demo.motion.lean) >= deg_to_rad(18.0):
						loaded_frames += 1
			var label := "%s W+%s" % [surface, "A" if key == KEY_A else "D"]
			check(valid_frames >= TURN_FRAMES - 2 and loaded_frames > 700, label + " 连续压弯且符合路况和键位")
			check(slide_frames == 0, label + " 无后刹漂移帧严格为零")
			observed[label] = {"frames": TURN_FRAMES, "valid_frames": valid_frames, "loaded_frames": loaded_frames,
				"drift_frames": slide_frames, "peak_kph": snappedf(peak_speed, .01)}
	demo.keys.clear()
	demo.set_physics_process(false)
	metrics.keyboard = observed
	slab.queue_free()

func _check_camera() -> void:
	demo.third_person = true
	demo._update_camera(DT, true)
	demo.dynamics.forward_acceleration = 7.0
	demo._update_camera(DT)
	check(demo._chase_offset > 0.0 and demo._chase_offset < .02, "给油后追尾镜头平滑开始后退")
	for tick in 120:
		demo._update_camera(DT)
	var accelerating: float = demo._chase_offset
	demo.dynamics.forward_acceleration = -9.0
	for tick in 120:
		demo._update_camera(DT)
	var braking: float = demo._chase_offset
	check(absf(accelerating - .28) < .0001 and absf(braking + .20) < .0001, "追尾相机分别达到后移和前移上限")
	demo.model.speed_kph = 80.0
	demo.model.shift_pulse = 0.0
	demo.motion.lean = 0.0
	demo.dynamics.look_yaw = 0.0
	demo._update_camera(DT, true)
	var chase: Vector3 = demo.camera.position
	var forward: Vector3 = -demo.camera.basis.z
	demo.dynamics.look_yaw = .15
	demo._update_camera(DT, true)
	var apex: Vector3 = -demo.camera.basis.z
	check(forward.signed_angle_to(apex, Vector3.UP) > .02, "追尾镜头将视线提前移向弯心")
	demo.model.shift_pulse = .14
	demo._update_camera(DT, true)
	check(absf(chase.distance_to(demo.camera.position) - .085) < .001, "第三人称换挡脉冲沿追尾方向后移")
	demo.third_person = false
	demo.model.shift_pulse = 0.0
	demo._update_camera(DT, true)
	var pitch: float = demo.camera.rotation.x
	demo.model.shift_pulse = .14
	demo._update_camera(DT, true)
	check(is_equal_approx(pitch - demo.camera.rotation.x, .009), "座舱换挡点头保持在 0.009 rad")
	metrics.camera_m = {"acceleration": accelerating, "braking": braking}

func _check_live_chain() -> void:
	demo.skill_chain = Chain.new()
	demo.dynamics.front_contact.grounded = true
	demo.dynamics.rear_contact.grounded = true
	demo.dynamics.limited = false
	demo.motion.lean = 0.0
	var balance: int = demo.economy.balance
	check(demo.economy.save_path.is_empty(), "测试场景生涯存档路径为空")
	demo.ride_event.active = true
	demo._update_skill_chain(1.5, demo.bike.position, 110.0, 0.0, false)
	demo.ride_event.active = false
	demo._reversing = true
	demo._update_skill_chain(1.5, demo.bike.position, 110.0, 0.0, false)
	check(demo.skill_chain.total_points == 0, "赛事及倒车均禁用连击")
	demo._reversing = false
	demo._update_skill_chain(1.5, demo.bike.position, 110.0, 0.0, false)
	demo._update_skill_chain(3.0, demo.bike.position, 0.0, 0.0, false)
	check(demo.economy.balance == balance + 10, "自由骑行连击由场景自动存入余额")
	demo._update_skill_chain(1.5, demo.bike.position, 110.0, 0.0, false)
	demo._update_skill_chain(2.99, demo.bike.position, 0.0, 0.0, false)
	demo._update_skill_chain(.02, demo.bike.position, 110.0, 0.0, true)
	check(demo.skill_chain.total_points == 0 and demo.skill_chain.multiplier == 1.0 \
		and demo.skill_chain.chain_timer == 0.0 and demo.skill_chain.receipt_text == "连击中断" \
		and demo.skill_chain.receipt_seconds == 1.1 and demo.economy.balance == balance + 10,
		"碰撞先于积分和到期结算，立即清零并提示 1.1 秒")
	demo._update_skill_chain(1.11, demo.bike.position, 0.0, 0.0, false)
	check(demo.skill_chain.receipt_seconds == 0.0 and demo.economy.balance == balance + 10, "断连淡出且始终无奖金")

func _check_world_exit() -> void:
	var balance: int = demo.economy.balance
	demo._update_skill_chain(1.5, demo.bike.position, 110.0, 0.0, false)
	check(demo.skill_chain.total_points >= 100, "驶出世界前存在待结算连击")
	demo.bike.position.y = -8.0
	demo.bike.velocity = Vector3.ZERO
	await physics_frame
	demo._physics_process(DT)
	check(demo.bike.position.y > -4.0 and demo.skill_chain.total_points == 0
		and demo.skill_chain.receipt_text == "连击中断" and demo.economy.balance == balance,
		"驶出世界通过正常恢复路径断连且无奖金")

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures.append(message)
		push_error(message)
