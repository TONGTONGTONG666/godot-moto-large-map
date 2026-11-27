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

static func rich_strength(state: Dictionary) -> Vector2:
	var rpm := _level(state, "rpm_ratio")
	var throttle := _level(state, "throttle")
	var resonance := smoothstep(.85, 1.0, rpm)
	var weak := rpm * (.035 + .09 * throttle) + resonance * (.09 + .15 * throttle)
	var strong := rpm * throttle * .095

	var shift := _level(state, "shift_pulse")
	weak += shift * .065
	strong += shift * .47

	var speed := _number(state.get("speed_kph"))
	var distance := fposmod(_number(state.get("distance_m")), 6.0)
	var grains := .52 + .29 * sin(distance * TAU * (67.0 / 6.0)) + .19 * sin(distance * TAU * 7.0 + .9)
	weak += _level(state, "gravel") * smoothstep(2.0, 60.0, speed) * (.11 + .27 * grains)

	var wetness := _level(state, "wetness")
	var slip := smoothstep(.04, .45, _level(state, "rear_slip"))
	var corner := smoothstep(.72, 1.0, _level(state, "lateral_use"))
	weak += slip * (.13 + .20 * wetness) + corner * (.14 + .09 * wetness)

	if state.get("abs_active", false) == true:
		var phase := fposmod(_number(state.get("time_sec")), 1.0) * TAU * 14.0
		var brake_pulse := pow(.5 + .5 * cos(phase), 3.0)
		weak += brake_pulse * .26
		strong += brake_pulse * .17

	var backfire := _level(state, "backfire_energy")
	weak += backfire * .11
	strong += backfire * .20

	var impact := _level(state, "impact_strength")
	var landing := _level(state, "landing_impact")
	weak += impact * .16 + landing * .11
	strong += impact * .72 + landing * .88

	var gain := clampf(_number(state.get("gain", 1.0)), 0.0, 2.0)
	return Vector2(_soft_limit(weak * gain, .85), _soft_limit(strong * gain, .95))

static func _level(state: Dictionary, key: String) -> float:
	return clampf(_number(state.get(key)), 0.0, 1.0)

static func _number(value: Variant) -> float:
	if (value is float or value is int) and is_finite(float(value)):
		return float(value)
	return 0.0

static func _soft_limit(value: float, ceiling: float) -> float:
	var knee := ceiling * .62
	if value <= knee:
		return value
	var headroom := ceiling - knee
	return ceiling - headroom * exp(-(value - knee) / headroom)
