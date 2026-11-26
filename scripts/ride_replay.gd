extends RefCounted

const VERSION := 1 # Bump when the routes or the sample format change.
const SAMPLE_INTERVAL := .05
const MAX_SECONDS := 600.0
const STRIDE := 10

var samples := PackedFloat32Array()
var checkpoints := PackedFloat32Array()
var score := 0.0

func record(time: float, pose: Transform3D, steering: float, speed: float, force: bool = false) -> void:
	if time > MAX_SECONDS:
		return
	if not samples.is_empty():
		var since_last := time - samples[samples.size()-STRIDE]
		if since_last < .00001 or (not force and since_last < SAMPLE_INTERVAL-.00001):
			return
	var position := pose.origin
	var rotation := pose.basis.get_rotation_quaternion()
	samples.append_array(PackedFloat32Array([
		time, position.x, position.y, position.z, rotation.x, rotation.y, rotation.z,
		rotation.w, steering, speed,
	]))

func duration() -> float:
	return samples[samples.size()-STRIDE] if not samples.is_empty() else 0.0

func at(time: float) -> Dictionary:
	var low := 0
	var high := samples.size() / STRIDE - 1
	while high-low > 1:
		var middle := (low+high) >> 1
		if samples[middle*STRIDE] <= time:
			low = middle
		else:
			high = middle
	var from := low*STRIDE
	var to := high*STRIDE
	var weight := clampf(inverse_lerp(samples[from], samples[to], time), 0.0, 1.0)
	var origin := _position(from).lerp(_position(to), weight)
	var rotation := _rotation(from).slerp(_rotation(to), weight)
	return {
		"pose": Transform3D(Basis(rotation), origin),
		"steering": lerpf(samples[from+8], samples[to+8], weight),
		"speed": lerpf(samples[from+9], samples[to+9], weight),
	}

func _position(index: int) -> Vector3:
	return Vector3(samples[index+1], samples[index+2], samples[index+3])

func _rotation(index: int) -> Quaternion:
	return Quaternion(samples[index+4], samples[index+5], samples[index+6], samples[index+7]).normalized()

func encode() -> Dictionary:
	var bytes := samples.to_byte_array()
	return {
		"version": VERSION, "byte_count": bytes.size(),
		"samples": Marshalls.raw_to_base64(bytes.compress()),
		"checkpoints": checkpoints, "score": score,
	}

func decode(data: Dictionary, gate_count: int) -> bool:
	if data.get("version") != VERSION:
		return false
	var byte_count: int = int(data.get("byte_count", 0))
	var encoded: String = str(data.get("samples", ""))
	if byte_count < STRIDE*8 or byte_count % (STRIDE*4) != 0:
		return false
	if byte_count > (ceili(MAX_SECONDS/SAMPLE_INTERVAL)+gate_count+2)*STRIDE*4 or encoded.length() > byte_count*2:
		return false
	var raw := Marshalls.base64_to_raw(encoded).decompress(byte_count)
	if raw.size() != byte_count:
		return false
	var frames := raw.to_float32_array()
	var splits = data.get("checkpoints")
	var run_score := float(data.get("score", 0.0))
	if not splits is PackedFloat32Array or splits.size() != gate_count or splits.is_empty():
		return false
	var last := -1.0
	for index: int in range(0, frames.size(), STRIDE):
		var time := frames[index]
		if time < 0.0 or time > MAX_SECONDS or time <= last:
			return false
		var length_squared := 0.0
		for channel: int in range(STRIDE):
			if not is_finite(frames[index+channel]):
				return false
			if channel >= 4 and channel <= 7:
				length_squared += frames[index+channel]*frames[index+channel]
		if absf(1.0-length_squared) > .02:
			return false
		last = time
	last = 0.0
	for split: float in splits:
		if not is_finite(split) or split <= last:
			return false
		last = split
	if frames[0] != 0.0 or not is_finite(run_score) or absf(last-run_score) > .01:
		return false
	if frames[frames.size()-STRIDE] > run_score+.001:
		return false
	samples = frames
	checkpoints = splits
	score = run_score
	return true
