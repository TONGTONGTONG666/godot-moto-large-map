extends RefCounted
## The four controls use separate scalar axes. Never normalize LX/LY together:
## that would conceal the physical diagonal travel that this lab measures.

var steer_deadzone: float = 0.08
var rear_deadzone: float = 0.15
var clutch_deadzone: float = 0.08
var trigger_deadzone: float = 0.025
var rear_enabled: bool = true
var centers: Array[float] = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
var require_clutch: bool = true
var gear: int = 0
var rpm: float = 1400.0
var speed_kph: float = 0.0
var shift_up_count: int = 0
var shift_down_count: int = 0
var blocked_shift_count: int = 0
var last_shift: String = "N：LB 入 1 挡 / RB 入 2 挡 · 离合 ≥60%"
var previous_buttons: Dictionary = {}
## 0: original, 1: LT clutch / RY front, 2: original with upward RY clutch.
var layout: int = 0
var effective_clutch: float = 0.0
var transmitted_torque: float = 0.0
var clutch_slip: float = 0.0
var neutral_hold_seconds: float = 0.0
var neutral_latched: bool = false
var neutral_count: int = 0
var shift_pulse: float = 0.0
var engine_inertia: float = 0.16
var engine_loss_torque: float = 0.0
var idle_support_torque: float = 0.0
var overrun_fuel_cut: bool = false
var rpm_rate: float = 0.0
var power_state: String = "N · 真空挡，变速箱未连接"
var assist_enabled: bool = false
var ecu_throttle: float = 0.0
var ecu_clutch_target: float = 1.0
var ecu_state: String = "全手动"
var manual_clutch_override: bool = false
var pending_gear: int = -1
var shift_elapsed: float = 0.0
var shift_engaged: bool = false
var shift_is_down: bool = false
var torque_cut: bool = false
var completed_shifts: int = 0
# Defaults preserve the original controller lab calibration.
var vehicle_mass: float = 220.0
var peak_torque: float = 36.0
var peak_rpm: float = 6500.0
var final_ratio: float = 4.68
var redline: float = 10500.0
var speed_limit: float = 160.0
var clutch_capacity: float = 55.0
var shift_duration: float = 0.18
var comfortable_shifts: bool = false
var surface_drag: float = 0.0
var grade_accel := 0.0
var rear_drive_limit := INF
var rear_engine_brake_limit := INF
var rear_slip := 0.0
const FRONT_BRAKE := 8.6
const REAR_BRAKE := 4.2

var _net_torque_curve: Array[Vector2] = []
var _calibrated_rolling_radius := 0.0
var _aero_drag := .36

# Closed-throttle speed curves from Ciępka, Wach and Zębala (Machines 2023).
# The force calculation subtracts rolling/aero resistance once before deriving torque.
const OVERRUN_SLOPES := [0.0, .029, .022, .020, .019, .018, .018]
const OVERRUN_INTERCEPTS := [0.0, .57, .25, .08, -.09, -.17, -.26]

func configure(profile: Dictionary) -> void:
	vehicle_mass = profile.mass
	peak_torque = profile.torque
	peak_rpm = profile.peak
	final_ratio = profile.final
	redline = profile.redline
	speed_limit = profile.limit
	engine_inertia = profile.inertia
	tire_radius = profile.get("tire_radius", .31)
	_calibrated_rolling_radius = profile.get("rolling_radius", 0.0)
	_aero_drag = profile.get("aero_drag", .36)
	_net_torque_curve.assign(profile.get("torque_curve", []))
	gear_ratios.assign(profile.get("ratios", RATIOS))
	clutch_capacity = peak_torque * 1.45
	shift_duration = profile.get("shift_duration", 0.26)
	comfortable_shifts = true

const RATIOS: Array[float] = [0.0, 2.80, 2.00, 1.60, 1.35, 1.18, 1.05]
var gear_ratios: Array[float] = RATIOS.duplicate()
var tire_radius := .31
const NEUTRAL_HOLD: float = 0.45
const SHIFT_ENGAGE_TIME: float = 0.055
const SHIFT_DURATION: float = 0.18
const MAX_SAFE_RPM: float = 10500.0
const IDLE_RPM: float = 1400.0
## Prototype calibration, not BMW ECU maps or measured vehicle specifications.
const FUEL_CUT_ENTER_RPM: float = 2200.0
const FUEL_CUT_EXIT_RPM: float = 1800.0
const THROTTLE_OPEN_RATE: float = 7.0
const THROTTLE_CLOSE_RATE: float = 12.0

static func signed_axis(value: float, deadzone: float) -> float:
	var magnitude: float = clampf((absf(value) - deadzone) / (1.0 - deadzone), 0.0, 1.0)
	return signf(value) * magnitude

static func positive_axis(value: float, deadzone: float) -> float:
	return clampf((value - deadzone) / (1.0 - deadzone), 0.0, 1.0)

static func centered_axis(value: float, center: float) -> float:
	var delta: float = value - center
	var remaining: float = 1.0 - center if delta >= 0.0 else 1.0 + center
	return clampf(delta / maxf(remaining, 0.1), -1.0, 1.0)

static func uncentered_axis(value: float, center: float) -> float:
	return center + value * (1.0 - center if value >= 0.0 else 1.0 + center)

func process_axes(raw: Array) -> Dictionary:
	var lx: float = centered_axis(float(raw[0]), centers[0])
	var ly: float = centered_axis(float(raw[1]), centers[1])
	var ry: float = centered_axis(float(raw[3]), centers[3])
	var lt: float = maxf(0.0, centered_axis(float(raw[4]), centers[4]))
	var rt: float = maxf(0.0, centered_axis(float(raw[5]), centers[5]))
	var rear := positive_axis(ly, rear_deadzone) if rear_enabled else 0.0
	var lateral := absf(lx)
	if rear > 0.0 and lateral > .45:
		var down_angle := atan2(ly, lateral)
		var diagonal := smoothstep(deg_to_rad(20.0), deg_to_rad(35.0), down_angle)
		rear *= lerpf(1.0, diagonal, smoothstep(.45, .65, lateral))
	var front: float = positive_axis(lt, trigger_deadzone)
	var clutch: float = positive_axis(ry, clutch_deadzone)
	if layout == 1:
		front = positive_axis(ry, clutch_deadzone)
		clutch = positive_axis(lt, trigger_deadzone)
	elif layout == 2:
		clutch = positive_axis(-ry, clutch_deadzone)
	var steer := signed_axis(lx, steer_deadzone)
	if comfortable_shifts:
		# 实车骑行启用地平线中心精密微操曲线，保留原始手柄标定实验室的纯线性测量。
		var magnitude := absf(steer)
		steer = signf(steer) * lerpf(magnitude, pow(magnitude, 1.35), .45)
	return {
		"steer": steer,
		"rear": rear,
		"clutch": clutch,
		"front": front,
		"throttle": positive_axis(rt, trigger_deadzone),
	}

func suppress_current_buttons(buttons: Dictionary) -> void:
	previous_buttons = buttons.duplicate()
	neutral_hold_seconds = 0.0
	# A held pair on focus/source restoration is not a fresh neutral request.
	neutral_latched = bool(buttons.get("up", false)) and bool(buttons.get("down", false))

func consume_buttons(buttons: Dictionary, controls: Dictionary, delta: float = 1.0 / 60.0) -> Array[String]:
	var edges: Array[String] = []
	for action: String in ["up", "down", "start"]:
		if bool(buttons.get(action, false)) and not bool(previous_buttons.get(action, false)):
			edges.append(action)
	previous_buttons = buttons.duplicate()
	if "up" in edges:
		shift_up_count += 1
	if "down" in edges:
		shift_down_count += 1
	if bool(buttons.get("up", false)) and bool(buttons.get("down", false)):
		neutral_hold_seconds += delta
		edges.erase("up")
		edges.erase("down")
		if not neutral_latched and neutral_hold_seconds >= NEUTRAL_HOLD:
			neutral_latched = true
			if gear not in [1, 2] or speed_kph > 5.0 or float(controls.get("throttle", 0.0)) > 0.08:
				last_shift = "选 N：仅限 1/2 挡、低于 5 km/h、松油门"
			elif request_shift(0, float(controls["clutch"])):
				neutral_count += 1
		elif not neutral_latched:
			last_shift = "选 N：保持两换挡键 %.2f / %.2f 秒" % [neutral_hold_seconds, NEUTRAL_HOLD]
		return edges
	neutral_hold_seconds = 0.0
	neutral_latched = false
	if "up" in edges:
		# N is between 1 and 2; a full upshift from N selects second.
		request_shift(2 if gear == 0 else mini(gear + 1, 6), float(controls["clutch"]))
	elif "down" in edges:
		request_shift(1 if gear == 0 else maxi(gear - 1, 1), float(controls["clutch"]))
	return edges

func request_shift(destination: int, clutch: float) -> bool:
	destination = clampi(destination, 0, 6)
	if destination == gear:
		last_shift = "已到挡位边界"
		return false
	if destination == 0 and gear not in [1, 2]:
		last_shift = "N 位于 1、2 挡之间"
		return false
	if assist_enabled and pending_gear >= 0:
		last_shift = "换挡正在执行，请稍后再按"
		return false
	if require_clutch and not assist_enabled and clutch < 0.60:
		blocked_shift_count += 1
		last_shift = "换挡未接受：先把离合拉到 60% 以上"
		return false
	if assist_enabled:
		var predicted_rpm: float = linked_rpm(destination)
		if destination > 0 and destination < gear and predicted_rpm > redline:
			blocked_shift_count += 1
			last_shift = "降挡未接受：预计 %.0f RPM 超过限转，先减速" % predicted_rpm
			return false
		pending_gear = destination
		shift_elapsed = 0.0
		shift_engaged = false
		shift_is_down = destination > 0 and gear > 0 and destination < gear
		ecu_state = "降挡补油准备" if shift_is_down else "升挡断油准备"
		last_shift = "已收到 %s 请求 · 电子离合配合" % ("N" if destination == 0 else str(destination))
		return true
	gear = destination
	completed_shifts += 1
	shift_pulse = 0.14
	last_shift = "已进入 %s · 一次按下只换一挡" % ("N 空挡" if gear == 0 else "%d 挡" % gear)
	return true

func step_drivetrain(delta: float, controls: Dictionary, slipstream_boost: float = 0.0) -> void:
	# Small coupled engine/clutch/wheel model. These illustrative parameters
	# are not specifications for a production motorcycle. Idle protection is on.
	# Integrating inertias avoids treating throttle as a direct RPM slider.
	if delta <= 0.0:
		return
	var previous_rpm: float = rpm
	shift_pulse = maxf(0.0, shift_pulse - delta)
	var steps: int = maxi(1, int(ceil(delta / 0.005)))
	var dt: float = delta / float(steps)
	var wake := clampf(slipstream_boost, 0.0, .14) if is_finite(slipstream_boost) else 0.0
	for step: int in range(steps):
		_integrate_drivetrain(dt, controls, wake)
	rpm_rate = (rpm - previous_rpm) / delta
	if assist_enabled and pending_gear >= 0:
		power_state = "%s · %s" % ["N" if gear == 0 else "%d 挡" % gear, ecu_state]
	elif gear == 0:
		power_state = "N · 真空挡，变速箱未连接"
	elif assist_enabled and not manual_clutch_override:
		if effective_clutch > 0.85:
			power_state = "%d 挡 · 电子离合已拉开，RT 加油起步" % gear
		elif effective_clutch > 0.15:
			power_state = "%d 挡 · 自动半联动 %+.1f Nm" % [gear, transmitted_torque]
		else:
			power_state = "%d 挡 · %s %+.1f Nm" % [gear, "发动机制动" if transmitted_torque < -0.2 else "动力连接", transmitted_torque]
	elif effective_clutch > 0.85:
		power_state = "%d 挡 · 离合分离，挡位保留" % gear
	elif absf(transmitted_torque) < 0.4:
		power_state = "%d 挡 · 已结合，负载较小" % gear
	elif effective_clutch > 0.15:
		power_state = "%d 挡 · 半联动，传递 %+.1f Nm" % [gear, transmitted_torque]
	else:
		power_state = "%d 挡 · %s %+.1f Nm" % [gear, "发动机制动" if transmitted_torque < 0.0 else "动力连接", transmitted_torque]

func _integrate_drivetrain(dt: float, controls: Dictionary, wake: float = 0.0) -> void:
	var clutch_target: float = float(controls["clutch"])
	var engine_throttle: float = float(controls["throttle"])
	if assist_enabled:
		_update_electronics(dt, controls)
		clutch_target = ecu_clutch_target
		engine_throttle = ecu_throttle
	else:
		ecu_throttle = engine_throttle
		ecu_clutch_target = clutch_target
		ecu_state = "全手动离合"
	var pull_time: float = 0.04 if assist_enabled else 0.07
	var release_time: float = 0.10 if assist_enabled else 0.18
	var clutch_time: float = pull_time if clutch_target > effective_clutch else release_time
	effective_clutch = move_toward(effective_clutch, clutch_target, dt / clutch_time)
	var coupling: float = 1.0 - smoothstep(0.15, 0.85, effective_clutch)
	var mass: float = vehicle_mass
	var radius := _drive_radius()
	var wheel_inertia: float = mass * radius * radius + 0.6
	var ratio: float = gear_ratios[gear] * final_ratio
	var omega: float = rpm * TAU / 60.0
	var velocity: float = speed_kph / 3.6
	var wheel_omega: float = velocity / radius
	var drag_force: float = (32.0 + surface_drag + _aero_drag * velocity * velocity) \
		* smoothstep(0.0, .9, velocity)
	var effective_speed_limit := speed_limit
	if wake > 0.0:
		effective_speed_limit *= 1.0 + wake
		drag_force -= _aero_drag * velocity * velocity * (.45 * wake) * smoothstep(0.0, .9, velocity)
	# High-RPM idle feed-forward used to nearly cancel drag on a closed throttle.
	# Keep idle fuel near idle only, and retain speed-dependent closed-throttle
	# pumping losses. Engine torque still accelerates/decelerates real inertia.
	if engine_throttle > 0.01 or rpm < FUEL_CUT_EXIT_RPM:
		overrun_fuel_cut = false
	elif rpm > FUEL_CUT_ENTER_RPM:
		overrun_fuel_cut = true
	var closed_weight: float = 1.0 - smoothstep(0.0, 0.25, engine_throttle)
	var friction: float = 3.0 + rpm * 0.0008
	var pumping: float = (2.5 + rpm * 0.003) * closed_weight
	engine_loss_torque = friction + pumping
	if comfortable_shifts and gear > 0 and overrun_fuel_cut and not torque_cut:
		var target: float = OVERRUN_SLOPES[gear] * speed_kph + OVERRUN_INTERCEPTS[gear]
		var coupled_mass := (wheel_inertia + engine_inertia * ratio * ratio) / (radius * radius)
		var road_drag := 32.0 + _aero_drag * velocity * velocity
		var target_loss := clampf((target * coupled_mass - road_drag) * radius / ratio, 2.0, 55.0)
		engine_loss_torque = lerpf(engine_loss_torque, target_loss, coupling * closed_weight)
	var torque_curve: float
	if _net_torque_curve.is_empty():
		torque_curve = peak_torque * clampf(1.0 - 0.45 * pow((rpm - peak_rpm) / peak_rpm, 2.0), 0.35, 1.0)
	else:
		torque_curve = _calibrated_net_torque(rpm) + friction
	var combustion: float = engine_throttle * torque_curve if rpm < redline and not overrun_fuel_cut else 0.0
	if wake > 0.0:
		combustion *= 1.0 + wake
	var idle_weight: float = 1.0 - smoothstep(IDLE_RPM + 50.0, 2000.0, rpm)
	var idle_correction: float = (IDLE_RPM * TAU / 60.0 - omega) * engine_inertia * 6.0
	idle_support_torque = clampf(engine_loss_torque * idle_weight + idle_correction, 0.0, 28.0) if not overrun_fuel_cut else 0.0
	if torque_cut:
		combustion = 0.0
		idle_support_torque = 0.0
	omega += (combustion + idle_support_torque - engine_loss_torque) / engine_inertia * dt
	var brake_force: float = (float(controls["front"]) * (FRONT_BRAKE if comfortable_shifts else 6.0) \
		+ float(controls["rear"]) * (REAR_BRAKE if comfortable_shifts else 3.0)) * mass
	transmitted_torque = 0.0
	clutch_slip = 0.0
	var slip_target := 0.0
	if gear > 0:
		var difference: float = omega - wheel_omega * ratio
		var impulse_to_lock: float = difference / (1.0 / engine_inertia + ratio * ratio / wheel_inertia)
		var capacity_impulse: float = coupling * clutch_capacity * dt
		var drive_traction := rear_drive_limit * mass * radius * dt / ratio
		var braking_traction := rear_engine_brake_limit * mass * radius * dt / ratio
		var demand := clampf(impulse_to_lock, -capacity_impulse, capacity_impulse)
		var impulse := clampf(demand, -braking_traction, drive_traction)
		if rear_drive_limit > 0.0 and demand > impulse:
			slip_target = minf((demand - impulse) * ratio * radius / wheel_inertia / dt, 12.0)
		omega -= impulse / engine_inertia
		wheel_omega = maxf(0.0, wheel_omega + impulse * ratio / wheel_inertia)
		transmitted_torque = impulse / maxf(dt, 0.00001)
		clutch_slip = absf(difference) / (11000.0 * TAU / 60.0)
	rear_slip = lerpf(rear_slip, slip_target, 1.0 - exp(-dt * 12.0))
	var longitudinal_force := mass * grade_accel - brake_force - drag_force
	wheel_omega = maxf(0.0, wheel_omega + longitudinal_force * radius / wheel_inertia * dt)
	# Explicit prototype idle protection, not an automatic neutral change.
	rpm = clampf(omega * 60.0 / TAU, 900.0, redline + 1000.0)
	speed_kph = clampf(wheel_omega * radius * 3.6, 0.0, effective_speed_limit)

func _calibrated_net_torque(engine_rpm: float) -> float:
	var lower := _net_torque_curve[0]
	if engine_rpm <= lower.x:
		return lower.y
	for index: int in range(1, _net_torque_curve.size()):
		var upper := _net_torque_curve[index]
		if engine_rpm <= upper.x:
			return lerpf(lower.y, upper.y, inverse_lerp(lower.x, upper.x, engine_rpm))
		lower = upper
	return lower.y

func _drive_radius() -> float:
	return _calibrated_rolling_radius if _calibrated_rolling_radius > 0.0 else tire_radius

func linked_rpm(destination: int) -> float:
	if destination <= 0:
		return 0.0
	return speed_kph / 3.6 / _drive_radius() * gear_ratios[destination] * final_ratio * 60.0 / TAU

func _update_electronics(dt: float, controls: Dictionary) -> void:
	var request: float = pow(clampf(float(controls["throttle"]), 0.0, 1.0), 1.25)
	var throttle_target: float = request
	torque_cut = false
	manual_clutch_override = float(controls["clutch"]) > 0.08
	var auto_clutch: float = _automatic_clutch(request, float(controls["front"]), float(controls["rear"]))
	ecu_state = "电子油门 / 自动半联动"
	if pending_gear >= 0:
		shift_elapsed += dt
		if not shift_engaged and shift_elapsed >= SHIFT_ENGAGE_TIME:
			gear = pending_gear
			shift_engaged = true
			completed_shifts += 1
			shift_pulse = 0.14
			last_shift = "已进入 %s · 换挡时机由你决定" % ("N" if gear == 0 else "%d 挡" % gear)
		if shift_elapsed < 0.08:
			auto_clutch = 1.0
		else:
			var recovery: float = clampf((shift_elapsed - 0.08) / (shift_duration - 0.08), 0.0, 1.0)
			auto_clutch = maxf(auto_clutch, 1.0 - (smoothstep(0.0, 1.0, recovery) if comfortable_shifts else recovery))
		if shift_is_down:
			var target_rpm: float = linked_rpm(pending_gear)
			var blip: float = clampf((target_rpm - rpm) / 1400.0, 0.0, 0.85)
			throttle_target = maxf(request, blip)
			ecu_state = "降挡补油" if blip > 0.05 else "降挡接合"
		else:
			torque_cut = shift_elapsed < 0.075
			if torque_cut:
				throttle_target = 0.0
			if comfortable_shifts and not torque_cut:
				throttle_target *= smoothstep(0.075, shift_duration, shift_elapsed)
			ecu_state = "升挡短暂断动力" if torque_cut else "升挡接合"
		if shift_elapsed >= shift_duration:
			pending_gear = -1
			shift_elapsed = 0.0
			shift_engaged = false
			torque_cut = false
			ecu_state = "换挡完成"
	if manual_clutch_override:
		auto_clutch = maxf(auto_clutch, float(controls["clutch"]))
		ecu_state = "手动离合接管"
	ecu_clutch_target = clampf(auto_clutch, 0.0, 1.0)
	var throttle_rate: float = THROTTLE_OPEN_RATE if throttle_target > ecu_throttle else THROTTLE_CLOSE_RATE
	ecu_throttle = move_toward(ecu_throttle, throttle_target, dt * throttle_rate)
	if pending_gear < 0 and not manual_clutch_override and request < 0.01:
		ecu_state = "收油减速" if rpm > 2000.0 else "怠速稳转 / 低速离合保护"

func _automatic_clutch(throttle: float, front: float, rear: float) -> float:
	if gear == 0:
		return 1.0
	# Open before wheel-linked RPM reaches idle. The previous speed-only ramp
	# left idle torque fighting light brakes around 16 km/h in second gear.
	var braking: bool = front > 0.01 or rear > 0.01
	if throttle < 0.015 or (braking and throttle < 0.05):
		return 1.0 - smoothstep(IDLE_RPM + 100.0, IDLE_RPM + 500.0, linked_rpm(gear))
	if speed_kph < 18.0:
		var launch_target: float = 1800.0 + throttle * 1800.0
		return clampf(0.50 + (launch_target - rpm) / 700.0, 0.0, 1.0)
	# Preserve engine braking at normal speeds; protect idle as speed falls.
	return clampf((1300.0 - rpm) / 400.0, 0.0, 1.0)

func set_assistance(enabled: bool) -> void:
	assist_enabled = enabled
	pending_gear = -1
	shift_elapsed = 0.0
	shift_engaged = false
	torque_cut = false
	manual_clutch_override = false
	overrun_fuel_cut = false
	ecu_state = "电子辅助已开启" if enabled else "全手动离合"
	if enabled and speed_kph < 1.0:
		effective_clutch = 1.0
		ecu_clutch_target = 1.0

func prepare_assisted_start() -> void:
	if not assist_enabled:
		return
	gear = 1
	effective_clutch = 1.0
	ecu_clutch_target = 1.0
	ecu_throttle = 0.0
	overrun_fuel_cut = false
	power_state = "1 挡已准备 · RT 加油起步，程序管理离合"
	last_shift = "RB 升挡 / LB 降挡 · 不必操作离合"

func reset_drivetrain() -> void:
	grade_accel = 0.0
	rear_drive_limit = INF
	rear_engine_brake_limit = INF
	rear_slip = 0.0
	gear = 0
	rpm = 1400.0
	speed_kph = 0.0
	shift_up_count = 0
	shift_down_count = 0
	blocked_shift_count = 0
	neutral_hold_seconds = 0.0
	neutral_latched = false
	neutral_count = 0
	effective_clutch = 0.0
	transmitted_torque = 0.0
	clutch_slip = 0.0
	shift_pulse = 0.0
	power_state = "N · 真空挡，变速箱未连接"
	ecu_throttle = 0.0
	ecu_clutch_target = 1.0
	pending_gear = -1
	shift_elapsed = 0.0
	shift_engaged = false
	torque_cut = false
	manual_clutch_override = false
	completed_shifts = 0
	overrun_fuel_cut = false
	engine_loss_torque = 0.0
	idle_support_torque = 0.0
	rpm_rate = 0.0
	last_shift = "N：LB 入 1 挡 / RB 入 2 挡 · 离合 ≥60%"
	previous_buttons.clear()

func reset_measurement_counters() -> void:
	shift_up_count = 0
	shift_down_count = 0
	blocked_shift_count = 0
	neutral_count = 0
	completed_shifts = 0

