extends RefCounted
## Assisted bicycle geometry: an intentionally approachable first riding model.
var response: float = 5.0
var wheelbase: float = 1.46
var grip: float = 8.5
var steer: float = 0.0
var lean: float = 0.0
var yaw_rate: float = 0.0
var fork_angle: float = 0.0
var agility := 1.0
var lift_factor := 1.0

func configure(profile: Dictionary) -> void:
	wheelbase = profile.wheelbase
	response = profile.response
	agility = clampf(sqrt(235.0 / float(profile.mass)) * 1.43 / wheelbase, .78, 1.16)
	lift_factor = clampf(agility * 1.48 / wheelbase * lerpf(1.08, .88, profile.suspension), .66, 1.16)

func step(delta: float, request: float, speed_kph: float) -> void:
	var speed: float = absf(speed_kph) / 3.6
	steer = lerpf(steer, clampf(request, -1.0, 1.0), 1.0 - exp(-delta * response))
	var lock: float = deg_to_rad(lerpf(27.0, 4.5, smoothstep(0.0, 100.0, absf(speed_kph))))
	fork_angle = -steer * lock
	var lateral: float = clampf(speed * speed / wheelbase * tan(fork_angle), -grip, grip)
	var target_lean: float = atan(lateral / 9.81) * smoothstep(1.0, 4.0, speed)
	lean = lerpf(lean, target_lean, 1.0 - exp(-delta * response * agility * 0.8))
	var parking_yaw: float = speed / wheelbase * tan(fork_angle)
	var riding_yaw: float = 9.81 * tan(lean) / maxf(speed, 1.0)
	yaw_rate = lerpf(parking_yaw, riding_yaw, smoothstep(1.0, 4.0, speed))
	if speed_kph < 0.0:
		yaw_rate = -yaw_rate

func reset() -> void:
	steer = 0.0
	lean = 0.0
	yaw_rate = 0.0
	fork_angle = 0.0
