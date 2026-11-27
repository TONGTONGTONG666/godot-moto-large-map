extends RefCounted

const SAMPLE_INTERVAL := 1.0 / 30.0
const CAPACITY := 180
const MIN_SECONDS := .35

var _frames: Array[Dictionary] = []
var _head := 0
var _count := 0
var _phase := 0.0
var _latest := {}
var _cursor := -1.0

func _init() -> void:
	_frames.resize(CAPACITY)

func clear() -> void:
	_frames.fill({})
	_head = 0
	_count = 0
	_phase = 0.0
	_latest = {}
	_cursor = -1.0

func record(delta: float, snapshot: Dictionary) -> void:
	if is_rewinding() or delta <= 0.0 or not is_finite(delta):
		return
	var current := {
		"pos": snapshot.pos,
		"yaw": float(snapshot.yaw),
		"speed_mps": float(snapshot.speed_mps),
		"gear": int(snapshot.gear),
		"rpm": float(snapshot.rpm),
		"lean": float(snapshot.lean),
		"pitch": float(snapshot.pitch),
		"distance": float(snapshot.distance),
	}
	var previous: Dictionary = current if _latest.is_empty() else _latest
	var elapsed := _phase + delta
	var ticks := floori((elapsed + 1.0e-9) / SAMPLE_INTERVAL)
	for tick in range(maxi(0, ticks - CAPACITY), ticks):
		var weight := clampf(((tick + 1) * SAMPLE_INTERVAL - _phase) / delta, 0.0, 1.0)
		_frames[_head] = _interpolate(previous, current, weight)
		_head = (_head + 1) % CAPACITY
		_count = mini(_count + 1, CAPACITY)
	_phase = maxf(0.0, elapsed - ticks * SAMPLE_INTERVAL)
	_latest = current

func can_rewind() -> bool:
	return buffered_seconds() >= MIN_SECONDS

func begin_rewind() -> bool:
	if is_rewinding() or not can_rewind():
		return false
	_cursor = _count - 1 + _phase / SAMPLE_INTERVAL
	return true

func step_rewind(delta: float, speed_scale := 2.4) -> Dictionary:
	if not is_rewinding():
		return {}
	if is_finite(delta) and is_finite(speed_scale):
		_cursor = maxf(0.0, _cursor - maxf(0.0, delta) * maxf(0.0, speed_scale) / SAMPLE_INTERVAL)
		if _cursor < 1.0e-9:
			_cursor = 0.0
	return _current_state()

func finish_rewind() -> Dictionary:
	if not is_rewinding():
		return {}
	var landing := _current_state()
	var kept := floori(_cursor) + 1
	for index in range(kept, _count):
		_frames[_slot(index)] = {}
	_head = _slot(kept)
	_count = kept
	_phase = (_cursor - floorf(_cursor)) * SAMPLE_INTERVAL
	_latest = landing.duplicate()
	_latest.erase("reached_start")
	_cursor = -1.0
	return landing

func is_rewinding() -> bool:
	return _cursor >= 0.0

## 返回缓冲覆盖时长，包含最早样本对应的采样周期。
func buffered_seconds() -> float:
	if _count == 0:
		return 0.0
	return minf(CAPACITY * SAMPLE_INTERVAL, _count * SAMPLE_INTERVAL + _phase)

func _slot(index: int) -> int:
	return posmod(_head - _count + index, CAPACITY)

func _current_state() -> Dictionary:
	var index := floori(_cursor)
	var before := _frames[_slot(index)]
	var weight := _cursor - index
	var state: Dictionary
	if weight <= 0.0:
		state = before.duplicate()
	elif index == _count - 1:
		state = _interpolate(before, _latest, clampf(weight * SAMPLE_INTERVAL / _phase, 0.0, 1.0))
	else:
		state = _interpolate(before, _frames[_slot(index + 1)], weight)
	state["reached_start"] = _cursor == 0.0
	return state

static func _interpolate(before: Dictionary, after: Dictionary, weight: float) -> Dictionary:
	if weight <= 0.0:
		return before.duplicate()
	if weight >= 1.0:
		return after.duplicate()
	var pos: Vector3 = before.pos
	return {
		"pos": pos.lerp(after.pos, weight),
		"yaw": lerp_angle(before.yaw, after.yaw, weight),
		"speed_mps": lerpf(before.speed_mps, after.speed_mps, weight),
		"gear": before.gear if weight < .5 else after.gear,
		"rpm": lerpf(before.rpm, after.rpm, weight),
		"lean": lerp_angle(before.lean, after.lean, weight),
		"pitch": lerp_angle(before.pitch, after.pitch, weight),
		"distance": lerpf(before.distance, after.distance, weight),
	}
