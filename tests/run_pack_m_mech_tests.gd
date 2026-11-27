extends SceneTree

const Exhaust = preload("res://scripts/ride_exhaust_fx.gd")
const Rewind = preload("res://scripts/ride_rewind.gd")
const Slipstream = preload("res://scripts/ride_slipstream.gd")
const Motion = preload("res://scripts/ride_motion.gd")
const Model = preload("res://scripts/control_model.gd")
const Profiles = preload("res://scripts/bike_profiles.gd")
const Chain = preload("res://scripts/ride_skill_chain.gd")
const Dynamics = preload("res://scripts/ride_dynamics.gd")
const Stunts = preload("res://scripts/ride_stunts.gd")
const Economy = preload("res://scripts/ride_economy.gd")
const FRAME := 1.0 / 60.0
const SAMPLE := 1.0 / 30.0
const BASELINE_DRIVE := "c84f5bf3cd82fa58631484e854e544ede6bcd046438f3b5b752397ca77663fdd"

var checks := 0
var failures: Array[String] = []
var metrics := {}

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	_test_backfire()
	_test_particles()
	_test_rewind()
	_test_rewind_branch()
	_test_slipstream()
	_test_drivetrain()
	_test_chain()
	print("PACK_M_MECH " + JSON.stringify({"checks": checks, "failures": failures, "metrics": metrics}))
	quit(0 if failures.is_empty() else 1)

func _check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures.append(message)
		push_error(message)

func _new_bike() -> Node3D:
	var bike := Node3D.new()
	root.add_child(bike)
	bike.position = Vector3(8.0, 1.0, -15.0)
	return bike

func _exhaust_state() -> Dictionary:
	return {"speed_kph": 80.0, "rpm": 5800.0, "max_rpm": 10000.0, "throttle": .6,
		"gear": 4, "slip_ratio": 0.0, "wetness": 0.0, "on_ground": true, "in_reverse": false}

func _test_backfire() -> void:
	var bike := _new_bike()
	var fx := Exhaust.new()
	bike.add_child(fx)
	fx.setup(bike)
	var state := _exhaust_state()
	state.rpm = 5799.0
	fx.step(FRAME, state)
	state.throttle = 0.0
	fx.step(FRAME, state)
	_check(fx.backfire_count == 0, "低于 58% 转速骤收油不回火")
	state.rpm = 5800.0
	state.throttle = .45
	fx.step(FRAME, state)
	state.throttle = 0.0
	fx.step(FRAME, state)
	_check(fx.backfire_count == 0, "油门起点必须高于 45%")
	state.throttle = .6
	fx.step(FRAME, state)
	state.throttle = .12
	fx.step(FRAME, state)
	_check(fx.backfire_count == 0, "油门终点必须低于 12%")
	state.throttle = .6
	fx.step(FRAME, state)
	state.throttle = .11
	fx.step(FRAME, state)
	_check(fx.backfire_count == 1 and is_equal_approx(fx.backfire_timer, .35)
		and fx.active_flame_energy > 0.0 and fx._light.light_energy > 0.0, "高转收油触发尾焰及 0.35 秒冷却")
	_check(fx._mount.global_position.is_equal_approx(bike.to_global(Vector3(.22, .44, .92))),
		"尾焰位于车身排气偏移")
	var peak := fx.active_flame_energy
	state.gear = 3
	fx.step(.045, state)
	_check(fx.backfire_count == 1 and fx.active_flame_energy > 0.0 and fx.active_flame_energy < peak,
		"冷却内降挡不叠加，火焰能量连续衰减")
	fx.step(.29, state)
	_check(fx.active_flame_energy == 0.0 and not fx._flame.visible and not fx._light.visible
		and fx.backfire_timer > 0.0, "火焰先熄灭，冷却保持")
	state.rpm = 3000.0
	state.gear = 2
	fx.step(.02, state)
	_check(fx.backfire_count == 2, "冷却结束后高速降挡可独立触发回火")
	fx.step(.4, state)
	state.speed_kph = 69.99
	state.gear = 1
	fx.step(FRAME, state)
	_check(fx.backfire_count == 2, "低速降挡不触发回火")
	state.in_reverse = true
	state.rpm = 9500.0
	state.throttle = .75
	fx.step(FRAME, state)
	state.throttle = 0.0
	fx.step(FRAME, state)
	_check(fx.backfire_count == 2, "倒车抑制自动回火")
	fx.set_sound_enabled(false)
	fx.trigger_backfire()
	_check(fx.backfire_count == 3 and fx.active_flame_energy == 1.0 and fx._audio == null, "静音时强制回火仍有尾焰")
	fx.step(.1, state)
	_check(fx.backfire_count == 3 and fx.active_flame_energy == 0.0, "双联回火的两次脉冲之间熄灭")
	fx.step(.02, state)
	_check(fx.backfire_count == 4 and fx.active_flame_energy > 0.0 and fx.active_flame_energy < 1.0
		and fx._audio == null, "双联回火第二发较弱，静音全程安全")
	fx.step(.5, state)
	_check(fx.backfire_timer == 0.0 and fx.active_flame_energy == 0.0, "回火与冷却均归零")
	if DisplayServer.get_name() == "headless":
		fx.set_sound_enabled(true)
		fx.trigger_backfire(.6)
		_check(fx._audio == null and fx.backfire_count == 5, "无头环境启用声音仍安全跳过播放器")
	bike.free()

func _test_particles() -> void:
	var bike := _new_bike()
	var fx := Exhaust.new()
	root.add_child(fx)
	fx.setup(bike)
	fx._rng.seed = 217
	var state := _exhaust_state()
	state.slip_ratio = -.22
	state.speed_kph = 18.0
	fx.step(.25, state)
	_check(fx.smoke_intensity == 0.0, "车速等于 18 km/h 不起烟")
	state.speed_kph = 18.01
	fx.step(.25, state)
	_check(fx.smoke_intensity > 0.0 and fx.spray_intensity == 0.0 and fx._particle_count > 0,
		"干地达到滑移门限时从后轮起烟")
	var particle := fx._particles[0]
	var before: Vector3 = particle.position
	var rear := bike.to_global(Vector3(0.0, .16, .72))
	_check(before.distance_to(rear) < .15 and not particle.spray, "胎烟初始位置在后轮接地点附近")
	bike.position.z -= 2.0
	fx.step(.1, state)
	_check(particle.position.is_finite() and particle.position.z > before.z and particle.position.y > before.y,
		"胎烟在世界坐标独立向后上方扩散")
	fx.setup(bike)
	state.slip_ratio = .9
	state.wetness = .35
	state.speed_kph = 35.0
	fx.step(.5, state)
	_check(fx.spray_intensity == 0.0 and fx.smoke_intensity == 0.0, "湿度 0.35 抑制胎烟，35 km/h 不起雾")
	state.wetness = .25
	state.slip_ratio = 0.0
	state.speed_kph = 65.0
	fx.step(.3, state)
	var low_spray := fx.spray_intensity
	_check(low_spray > 0.0 and fx._particle_count > 0 and fx._particles[0].spray,
		"湿度恰好为 0.25 时生成水雾粒子")
	state.speed_kph = 95.0
	fx.step(.3, state)
	_check(is_equal_approx(fx.spray_intensity, 2.0 * low_spray) and fx.smoke_intensity == 0.0,
		"超过喷雾门限的车速翻倍时水雾强度翻倍")
	state.wetness = .30
	state.slip_ratio = .95
	state.speed_kph = 130.0
	var finite := true
	var max_count := 0
	for tick in 150:
		bike.position.z -= state.speed_kph / 3.6 * FRAME
		fx.step(FRAME, state)
		max_count = maxi(max_count, fx._particle_count)
		for index in fx._particle_count:
			finite = finite and fx._particles[index].position.is_finite() and fx._particles[index].velocity.is_finite()
	_check(finite and max_count > 70 and max_count <= 96 and fx._cloud.multimesh.instance_count == 96
		and fx._cloud.multimesh.visible_instance_count == fx._particle_count, "共用 96 槽粒子池连续更新且无 NaN")
	state.on_ground = false
	fx.step(1.3, state)
	_check(fx._particle_count == 0 and fx.spray_intensity == 0.0 and fx.smoke_intensity == 0.0
		and not fx._cloud.visible, "离地停止喷射，存量衰减后隐藏粒子批次")
	state.on_ground = true
	state.in_reverse = true
	fx.step(.5, state)
	_check(fx._particle_count == 0, "倒车不生成烟雾")
	metrics.max_particles = max_count
	fx.free()
	bike.free()

func _snapshot(time: float, angle := 0.0, gear := 3) -> Dictionary:
	return {"pos": Vector3(time * 20.0, 2.0, 0.0), "yaw": angle, "speed_mps": 15.0 + time,
		"gear": gear, "rpm": 3000.0 + time * 100.0, "lean": angle, "pitch": angle, "distance": time * 20.0}

func _test_rewind() -> void:
	var rewind := Rewind.new()
	_check(not rewind.begin_rewind() and rewind.step_rewind(FRAME).is_empty()
		and rewind.finish_rewind().is_empty(), "空倒带缓冲不产生状态")
	for tick in range(1, 21):
		rewind.record(FRAME, _snapshot(tick * FRAME))
	_check(not rewind.can_rewind() and is_equal_approx(rewind.buffered_seconds(), 20 * FRAME),
		"缓冲未满 0.35 秒禁止倒带")
	rewind.record(FRAME, _snapshot(21 * FRAME))
	_check(rewind.can_rewind(), "缓存满 0.35 秒可倒带")
	for tick in range(22, 601):
		rewind.record(FRAME, _snapshot(tick * FRAME))
	_check(rewind._count == 180 and is_equal_approx(rewind.buffered_seconds(), 6.0),
		"30 Hz 环形缓冲最多保留 180 帧")
	_check(rewind.begin_rewind() and rewind.is_rewinding() and not rewind.begin_rewind(), "重复开始不重置倒带游标")
	var latest := rewind.step_rewind(0.0)
	rewind.record(2.0, _snapshot(99.0))
	var restored := rewind.step_rewind(.505)
	_check(is_equal_approx(latest.distance, 200.0) and is_equal_approx(restored.distance, 8.788 * 20.0)
		and is_equal_approx(restored.speed_mps, 23.788) and is_equal_approx(restored.rpm, 3878.8)
		and not restored.reached_start, "默认 2.4 倍平滑倒放且录制暂停")
	var end := rewind.step_rewind(3.0)
	_check(end.reached_start and is_equal_approx(end.distance, (4.0 + SAMPLE) * 20.0)
		and rewind.step_rewind(FRAME) == end, "环形缓冲回到最早样本并保持终点")
	_check(rewind.finish_rewind() == end and not rewind.is_rewinding() and rewind._count == 1
		and not rewind.can_rewind(), "到达起点后截断全部未来样本")
	rewind.clear()
	_check(rewind.buffered_seconds() == 0.0 and not rewind.is_rewinding(), "清除倒带状态和录制内容")

func _test_rewind_branch() -> void:
	var rewind := Rewind.new()
	for tick in range(1, 15):
		rewind.record(SAMPLE, _snapshot(tick * SAMPLE, deg_to_rad(179.0), 4))
	rewind.record(SAMPLE, _snapshot(15 * SAMPLE, deg_to_rad(-179.0), 3))
	rewind.begin_rewind()
	var landing := rewind.step_rewind(SAMPLE * .25, 1.0)
	var angles := [landing.yaw, landing.lean, landing.pitch]
	_check(angles.all(func(angle: float) -> bool: return absf(angle_difference(PI, angle)) < deg_to_rad(1.0))
		and landing.gear == 3, "跨越 ±PI 的偏航、倾角和俯仰角都取短弧，近邻挡位保持离散")
	_check(rewind.finish_rewind() == landing and rewind._count == 14, "中途结束截去未来帧并返回插值落地状态")
	rewind.begin_rewind()
	var replayed := rewind.step_rewind(0.0)
	_check(is_equal_approx(replayed.distance, landing.distance)
		and is_zero_approx(angle_difference(replayed.yaw, landing.yaw)), "落地分数帧在下一次倒带中保留")
	rewind.finish_rewind()
	var branch := _snapshot(1.0, deg_to_rad(-178.0), 2)
	rewind.record(SAMPLE * 2.25, branch)
	branch.distance = 999.0
	rewind.begin_rewind()
	var new_head := rewind.step_rewind(0.0)
	var crossing := rewind.step_rewind(SAMPLE * 2.25, 1.0)
	var old_frame := rewind.step_rewind(SAMPLE * .75, 1.0)
	_check(new_head.distance == 20.0 and new_head.gear == 2 and crossing.distance > landing.distance
		and is_equal_approx(old_frame.distance, 14 * SAMPLE * 20.0), "变步长补样覆盖分支并保留分支前历史")

func _traffic_state(slipstream: Slipstream, traffic: Array, speed := 55.0, delta := .1) -> Dictionary:
	return slipstream.evaluate(delta, Vector3.ZERO, Vector3.FORWARD, speed, traffic)

func _test_slipstream() -> void:
	var slipstream := Slipstream.new()
	var car := Node3D.new()
	var parent := Node3D.new()
	root.add_child(parent)
	parent.position.z = -4.5
	parent.add_child(car)
	car.position.x = 2.45
	var result := _traffic_state(slipstream, [car], 54.99)
	_check(not result.active and result.boost_ratio == 0.0 and result.target_distance == -1.0,
		"低于 55 km/h 时无法建立尾流")
	result = _traffic_state(slipstream, [car])
	_check(result.active and result.target_distance == 4.5 and result.strength > 0.0 and result.strength < 1.0,
		"精确最短距离、最大横向偏差和最低车速均有效")
	parent.position.z = -4.49
	_check(not _traffic_state(slipstream, [car]).active, "小于 4.5 m 无尾流")
	parent.position.z = -30.0
	_check(_traffic_state(slipstream, [{"body": car}]).active, "车身字典在最远 30 m 边界有效")
	parent.position.z = -30.01
	_check(not _traffic_state(slipstream, [car]).active, "超过 30 m 无尾流")
	parent.position.z = -12.0
	car.position.x = 2.451
	_check(not _traffic_state(slipstream, [car]).active, "横向偏差超过 2.45 m 无尾流")
	car.position.x = 0.0
	car.rotation.y = PI
	_check(not _traffic_state(slipstream, [car]).active, "对向车无尾流")
	car.rotation.y = PI * .5
	_check(not _traffic_state(slipstream, [car]).active, "横穿车辆无尾流")
	car.rotation.y = 0.0
	parent.hide()
	_check(not _traffic_state(slipstream, [car]).active, "隐藏车辆及隐藏父节点下的车辆不参与判定")
	parent.show()
	var ahead := {"active": true, "pos": Vector3(0.0, 0.0, -8.0), "yaw": 0.0}
	var queued := {"active": false, "pos": Vector3(0.0, 0.0, -5.0), "forward": Vector3.FORWARD}
	var behind := {"position": Vector3(0.0, 0.0, 5.0), "forward": Vector3.FORWARD}
	result = _traffic_state(slipstream, [car, ahead, behind, queued], 90.0, 1.0)
	_check(result.active and result.target_distance == 8.0 and result.strength == 1.0 and result.boost_ratio == .14,
		"选择最近的有效车辆，持续跟车充满至 14%")
	car.free()
	result = _traffic_state(slipstream, [{"body": car}, behind], 90.0, .25)
	_check(not result.active and result.strength > 0.0 and result.strength < 1.0
		and result.boost_ratio > 0.0 and result.boost_ratio < .14, "离开尾流时增益平滑衰减并忽略失效节点")
	_check(_traffic_state(slipstream, [], 90.0, 2.0).boost_ratio == 0.0, "尾流增益最终准确归零")
	parent.free()

func _drive_trace(model: RefCounted, motion: Motion = null) -> PackedByteArray:
	model.configure(Profiles.ALL[0])
	model.assist_enabled = true
	model.speed_kph = 75.0
	model.gear = 3
	model.rpm = model.linked_rpm(3)
	var trace: Array[PackedFloat64Array] = []
	for tick in 240:
		var controls := {"throttle": .86 if tick < 90 else 0.0, "clutch": .0,
			"front": .32 if tick >= 180 else 0.0, "rear": .06 if tick >= 180 else 0.0}
		if tick == 89:
			model.request_shift(4, 0.0)
		elif tick == 185:
			model.request_shift(3, 0.0)
		model.surface_drag = 21.5 if tick >= 100 else 0.0
		model.grade_accel = -.65 if tick >= 120 else 0.0
		if motion == null:
			model.step_drivetrain(FRAME, controls)
		else:
			motion.step_drivetrain(model, FRAME, controls)
		trace.append(PackedFloat64Array([model.speed_kph, model.rpm, model.transmitted_torque,
			model.effective_clutch, model.engine_loss_torque, model.clutch_slip, model.rpm_rate,
			model.gear, model.shift_pulse]))
	return var_to_bytes(trace)

func _digest(data: PackedByteArray) -> String:
	var hasher := HashingContext.new()
	hasher.start(HashingContext.HASH_SHA256)
	hasher.update(data)
	return hasher.finish().hex_encode()

func _test_drivetrain() -> void:
	var motion := Motion.new()
	var direct := _drive_trace(Model.new())
	var delegated := _drive_trace(Model.new(), motion)
	metrics.zero_boost_sha256 = _digest(delegated)
	_check(direct == delegated and metrics.zero_boost_sha256 == BASELINE_DRIVE,
		"零尾流与原版传动轨迹逐位一致，包含换挡、收油及制动")
	var ordinary := Model.new()
	var boosted := Model.new()
	var controls := {"throttle": 1.0, "clutch": 0.0, "front": 0.0, "rear": 0.0}
	for model: Model in [ordinary, boosted]:
		model.speed_kph = 86.0
		model.gear = 4
		model.rpm = model.linked_rpm(4)
	motion.slipstream_boost = .14
	for tick in 30:
		ordinary.step_drivetrain(FRAME, controls)
		motion.step_drivetrain(boosted, FRAME, controls)
	_check(boosted.speed_kph > ordinary.speed_kph and boosted.speed_kph > 86.0, "注入尾流增益后纵向加速度提高")
	metrics.speed_gain_kph = boosted.speed_kph - ordinary.speed_kph
	for model: Model in [ordinary, boosted]:
		model.speed_limit = 56.0
		model.speed_kph = 56.0
		model.gear = 2
		model.rpm = model.linked_rpm(2)
	for tick in 240:
		ordinary.step_drivetrain(FRAME, controls)
		motion.step_drivetrain(boosted, FRAME, controls)
	_check(ordinary.speed_kph == 56.0 and is_equal_approx(boosted.speed_kph, 56.0 * 1.14),
		"实际可达极速随满充尾流提升 14%")
	motion.reset()
	_check(motion.slipstream_boost == 0.0, "运动重置清除尾流增益")

func _test_chain() -> void:
	var chain := Chain.new()
	var economy := Economy.new()
	var stunt := Stunts.new()
	var dynamics := Dynamics.new()
	dynamics.front_contact.grounded = true
	dynamics.rear_contact.grounded = true
	var step := func(delta: float, speed: float, slipstream: float, disrupted := false) -> void:
		chain.step(delta, economy, true, disrupted, speed, 0.0, stunt, dynamics, true,
			Vector3.ZERO, Vector3.ZERO, null, slipstream)
	step.call(1.0, 54.99, .9)
	step.call(1.0, 75.0, .39)
	step.call(.6, 75.0, .8)
	step.call(.1, 75.0, 0.0)
	step.call(.4, 75.0, .8)
	_check(chain.total_points == 0, "低速、低强度和中断跟车均不能提前得分")
	step.call(.6, 75.0, .8)
	_check(chain.total_points == 45 and chain.multiplier == 1.1 and chain.action_text == "真空尾流 · +45"
		and chain.chain_timer == 3.0, "稳定尾流满 1 秒加 45 分并增加倍率")
	step.call(.5, 110.0, .8)
	_check(chain.total_points == 89, "尾流与原有极速疾驰独立累积")
	step.call(.5, 110.0, .8, true)
	_check(chain.total_points == 0 and chain.receipt_text == "连击中断", "碰撞中止尾流连击并清空待计分时长")
	step.call(.5, 75.0, .8)
	_check(chain.total_points == 0, "碰撞后的尾流重新计时")
