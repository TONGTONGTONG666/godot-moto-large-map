extends RefCounted
## Finite rumble effects only. This is vibration, not actuator resistance.

static func strength(rpm: float, throttle: float, front: float, rear: float, slip: float, pulse: float,
		gain: float, gravel: float = 0.0, lateral_use: float = 0.0, landing: float = 0.0) -> Vector2:
	var rev_fraction: float = clampf((rpm - 900.0) / 10100.0, 0.0, 1.0)
	var weak: float = 0.08 + 0.14 * rev_fraction * (0.3 + throttle)
	var strong: float = 0.04 + front * 0.18 + rear * 0.10
	if slip > 0.03:
		weak += minf(slip, 0.5) * 0.15
	if pulse > 0.0:
		strong += 0.30
	weak += clampf(gravel, 0.0, 1.0) * .22 + smoothstep(.78, 1.0, lateral_use) * .17
	var impact := clampf(landing, 0.0, 1.0)
	weak += impact * .20
	strong += impact * .72
	return Vector2(clampf(weak * gain, 0.0, 0.35), clampf(strong * gain, 0.0, 0.45))
