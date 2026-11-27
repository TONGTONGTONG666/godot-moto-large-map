extends RefCounted
## 辅助单轨运动模型，负责转向并向动力链传入尾流增益。
const ControlModel = preload("res://scripts/control_model.gd")

var response: float = 5.0
var wheelbase: float = 1.46
var grip: float = 8.5
var steer: float = 0.0
var lean: float = 0.0
var yaw_rate: float = 0.0
var fork_angle: float = 0.0
var agility := 1.0
var lift_factor := 1.0
var slipstream_boost: float = 0.0

func configure(profile: Dictionary) -> void:
	wheelbase = profile.wheelbase
	response = profile.response
	agility = clampf(sqrt(235.0 / float(profile.mass)) * 1.43 / wheelbase, .78, 1.16)
	lift_factor = clampf(agility * 1.48 / wheelbase * lerpf(1.08, .88, profile.suspension), .66, 1.16)

func step_drivetrain(model: ControlModel, delta: float, controls: Dictionary) -> void:
	model.step_drivetrain(delta, controls, slipstream_boost)

func step(delta: float, request: float, speed_kph: float, trail_bite: float = 0.0) -> void:
	var road_speed := absf(speed_kph)
	var speed := road_speed / 3.6
	var turn_rate := response
	if absf(request) < .08:
		turn_rate *= 1.38
	elif request * steer < -.02:
		turn_rate *= 1.48
	else:
		turn_rate *= 1.0 - .14 * smoothstep(95.0, 155.0, road_speed)
	var bite := sqrt(1.0 + .085 * clampf(trail_bite, 0.0, 1.0))
	steer = lerpf(steer, clampf(request, -1.0, 1.0), 1.0 - exp(-delta * turn_rate * bite))
	var lock := deg_to_rad(lerpf(27.0, 4.5, smoothstep(0.0, 100.0, road_speed)))
	fork_angle = -steer * lock * bite
	var lateral := soft_lateral_force(speed * speed / wheelbase * tan(fork_angle), grip)
	var target_lean: float = atan(lateral / 9.81) * smoothstep(1.0, 4.0, speed)
	lean = lerpf(lean, target_lean, 1.0 - exp(-delta * response * agility * .8))
	var parking_yaw: float = speed / wheelbase * tan(fork_angle)
	var riding_yaw: float = 9.81 * tan(lean) / maxf(speed, 1.0)
	yaw_rate = lerpf(parking_yaw, riding_yaw, smoothstep(1.0, 4.0, speed))
	if speed_kph < 0.0:
		yaw_rate = -yaw_rate

static func soft_lateral_force(request: float, capacity: float) -> float:
	if capacity <= 0.0:
		return 0.0
	var knee := .82 * capacity
	var magnitude := absf(request)
	if magnitude <= knee:
		return request
	var reserve := capacity - knee
	return signf(request) * (knee + reserve * tanh((magnitude - knee) / reserve))

func reset() -> void:
	steer = 0.0
	lean = 0.0
	yaw_rate = 0.0
	fork_angle = 0.0
	slipstream_boost = 0.0
