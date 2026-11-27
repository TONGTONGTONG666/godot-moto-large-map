extends Node

const PROBE_INTERVAL := 1.0 / 15.0
const MAX_WET := 0.48

var cover_mask := 1

var _probe := PhysicsRayQueryParameters3D.new()
var _probe_left := 0.0
var _world: World3D
var _covered := false
var _cover_factor := 0.0
var _reverb_wet := 0.0
var _exposure_kick := 0.0
var _reverb: AudioEffectReverb
var _original_wet := 0.0

func step(delta: float, world_3d: World3D, bike_pos: Vector3, bike_vel: Vector3) -> Dictionary:
	var elapsed := maxf(0.0, delta)
	_exposure_kick *= exp(-elapsed * 4.1)
	if _world != world_3d:
		_world = world_3d
		_probe_left = 0.0
	_probe_left -= elapsed
	if _probe_left <= 0.000001:
		_probe_left = PROBE_INTERVAL
		var covered_now := _probe_cover(world_3d, bike_pos)
		if covered_now != _covered:
			_covered = covered_now
			_exposure_kick = -0.18 if _covered else 0.24
	var speed := Vector2(bike_vel.x, bike_vel.z).length()
	var response := lerpf(3.6, 6.0, clampf(speed / 45.0, 0.0, 1.0))
	_cover_factor = move_toward(_cover_factor, float(_covered), elapsed * response * 0.65)
	_reverb_wet = move_toward(_reverb_wet, MAX_WET * _cover_factor, elapsed * response * 0.34)
	if _reverb != null and not is_equal_approx(_reverb.wet, _reverb_wet):
		_reverb.wet = _reverb_wet
	return {
		"under_cover": _covered,
		"cover_factor": _cover_factor,
		"reverb_wet": _reverb_wet,
		"exposure_kick": _exposure_kick,
	}

func bind_reverb(bus_name: StringName) -> bool:
	_unbind_reverb()
	if DisplayServer.get_name() == "headless":
		return false
	var bus := AudioServer.get_bus_index(bus_name)
	if bus < 0:
		return false
	for effect_index in AudioServer.get_bus_effect_count(bus):
		var effect := AudioServer.get_bus_effect(bus, effect_index) as AudioEffectReverb
		if effect != null:
			_reverb = effect
			_original_wet = effect.wet
			effect.wet = _reverb_wet
			return true
	return false

func _probe_cover(world_3d: World3D, bike_pos: Vector3) -> bool:
	if world_3d == null:
		return false
	_probe.from = bike_pos + Vector3.UP * 1.2
	_probe.to = bike_pos + Vector3.UP * 18.0
	_probe.collision_mask = cover_mask
	return not world_3d.direct_space_state.intersect_ray(_probe).is_empty()

func _unbind_reverb() -> void:
	if _reverb != null:
		_reverb.wet = _original_wet
		_reverb = null

func _exit_tree() -> void:
	_unbind_reverb()
