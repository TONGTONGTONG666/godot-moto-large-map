extends AudioStreamPlayer
## Engine loops and field-recording credits are documented in assets/audio/ATTRIBUTION.txt.
const IDLE_RPM := 1400.0
const MODEL_REFERENCE_RPM := 3200.0
const PULSE_REFERENCE_RPM := 3000.0
const PULSE_PHASES := {"single": [0.0], "twin": [0.0, .375], "triple": [0.0, 1.0 / 3.0, 2.0 / 3.0],
	"four": [0.0, .25, .50, .75]}
const MODEL_TUNING := {
	"bmw_s1000rr": {"family": "four", "blend_rpm": Vector2(2800.0, 9200.0), "drive_gain": 0.68},
	"yamaha_mt07": {"family": "twin", "blend_rpm": Vector2(2200.0, 6400.0), "drive_gain": 0.61},
	"honda_crf1100l": {"family": "twin", "blend_rpm": Vector2(1900.0, 5700.0), "drive_gain": 0.45},
}
var high: AudioStreamPlayer
var redline: float = 10500.0
var character_pitch: float = 1.0
var rev_anchor: float = 4200.0
var _loops: Dictionary = {}
var _drive: AudioStreamPlayer
var _model: Dictionary = {}
var _catalog_character := Vector2.ZERO
var _pulse_loops: Dictionary = {}
var _mix_rpm: float = IDLE_RPM
var _mix_load: float = 0.0
var _suspended: bool = false

func _ready() -> void:
	high = AudioStreamPlayer.new()
	add_child(high)
	for family: String in ["twin", "four", "single"]:
		_loops[family] = [
			_loop_file("res://assets/audio/%s_idle.wav" % family),
			_loop_file("res://assets/audio/%s_rev.wav" % family),
		]

func _loop_file(path: String) -> AudioStreamWAV:
	var wav: AudioStreamWAV
	if FileAccess.file_exists(path):
		wav = AudioStreamWAV.load_from_file(ProjectSettings.globalize_path(path))
	elif ResourceLoader.exists(path):
		wav = load(path) as AudioStreamWAV
	if wav == null:
		return null
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = roundi(wav.get_length()*wav.mix_rate)
	return wav

func _model_loops(model_id: String) -> Array:
	if _loops.has(model_id):
		return _loops[model_id]
	var layers: Array[AudioStreamWAV] = []
	for layer: String in ["body", "rev", "drive"]:
		var wav := _loop_file("res://assets/audio/%s_%s.wav" % [model_id, layer])
		if wav == null:
			push_warning("Incomplete engine audio for %s; using its family loops." % model_id)
			return []
		layers.append(wav)
	_loops[model_id] = layers
	return layers

func configure(profile: Dictionary) -> void:
	var suspended := _suspended or stream_paused
	stop()
	high.stop()
	if _drive != null:
		_drive.stop()
		_drive.stream = null
	redline = profile.redline
	_catalog_character = profile.get("audio_character", Vector2.ZERO)
	var model_id := str(profile.get("id", ""))
	_model = MODEL_TUNING.get(model_id, {})
	var layers := _model_loops(model_id) if not _model.is_empty() else []
	if layers.is_empty():
		var family: String = profile.get("sound", _model.get("family", "twin"))
		_model = {}
		character_pitch = profile.get("pitch", 1.0)
		rev_anchor = 4800.0 if family == "four" else 4200.0
		layers = [_loops.twin[0], _loops.four[1]] if family == "triple" else _loops[family]
		stream = layers[0]
		high.stream = layers[1]
		if _catalog_character != Vector2.ZERO:
			if _drive == null:
				_drive = AudioStreamPlayer.new()
				add_child(_drive)
			if not _pulse_loops.has(family):
				_pulse_loops[family] = _pulse_loop(family)
			_drive.stream = _pulse_loops[family]
		update_engine(IDLE_RPM, 0.0, 1.0)
		play()
		high.play()
		if _drive != null and _drive.stream != null:
			_drive.play()
		set_suspended(suspended)
		return

	if _drive == null:
		_drive = AudioStreamPlayer.new()
		add_child(_drive)
	stream = layers[0]
	high.stream = layers[1]
	_drive.stream = layers[2]
	_mix_rpm = IDLE_RPM
	_mix_load = 0.0
	_update_model_mix(IDLE_RPM, 0.0, 0.0)
	AudioServer.lock()
	play()
	high.play()
	_drive.play()
	_suspended = suspended
	_set_playback_paused(suspended)
	AudioServer.unlock()

func set_suspended(suspended: bool) -> void:
	_suspended = suspended
	if not _model.is_empty():
		AudioServer.lock()
		_set_playback_paused(suspended)
		AudioServer.unlock()
	else:
		_set_playback_paused(suspended)

func _set_playback_paused(suspended: bool) -> void:
	stream_paused = suspended
	if high != null:
		high.stream_paused = suspended
	if _drive != null:
		_drive.stream_paused = suspended

static func loudness(rpm: float, load: float, limit: float) -> float:
	return -25.0 + 11.0 * clampf((rpm - 1400.0) / (limit - 1400.0), 0.0, 1.0) + 5.0 * load

func update_engine(rpm: float, throttle: float, delta: float) -> void:
	if not _model.is_empty():
		_update_model_mix(rpm, throttle, delta)
		return
	var blend: float = smoothstep(1800.0, 4500.0, rpm)
	if _catalog_character != Vector2.ZERO:
		var onset := _catalog_character.x
		blend = smoothstep(1800.0 * onset, minf(5400.0 * onset, redline * .88), rpm)
	var db: float = loudness(rpm, throttle, redline)
	var smooth: float = 1.0 - exp(-delta * 22.0)
	pitch_scale = lerpf(pitch_scale, clampf(rpm / 1400.0 * character_pitch, 0.65, 3.3), smooth)
	high.pitch_scale = lerpf(high.pitch_scale, clampf(rpm / rev_anchor * character_pitch, 0.48, 3.4), smooth)
	volume_db = lerpf(volume_db, db + linear_to_db(maxf(0.005, sqrt(1.0 - blend))), smooth)
	high.volume_db = lerpf(high.volume_db, db + linear_to_db(maxf(0.005, sqrt(blend))), smooth)
	if _catalog_character != Vector2.ZERO:
		var presence := _catalog_character.y * lerpf(.28, .85, clampf(throttle, 0.0, 1.0))
		_drive.pitch_scale = lerpf(_drive.pitch_scale, clampf(rpm / PULSE_REFERENCE_RPM, .28, 5.4), smooth)
		_drive.volume_db = lerpf(_drive.volume_db, db + linear_to_db(maxf(.005, presence)), smooth)

static func _pulse_loop(family: String) -> AudioStreamWAV:
	# One 720-degree cycle at 3000 RPM. The recording layers supply intake and exhaust texture.
	const RATE := 24000
	const FRAMES := 960
	var pcm := PackedByteArray()
	pcm.resize(FRAMES * 2)
	for i: int in FRAMES:
		var sample := 0.0
		var phase := float(i) / FRAMES
		for firing: float in PULSE_PHASES[family]:
			var t := fposmod(phase - firing, 1.0)
			var envelope := smoothstep(0.0, .012, t) * exp(-t * 23.0)
			sample += envelope * (sin(t * TAU * 3.0) + .21 * sin(t * TAU * 7.0))
		pcm.encode_s16(i * 2, roundi(clampf(sample * .67, -1.0, 1.0) * 32767.0))
	var pulse := AudioStreamWAV.new()
	pulse.format = AudioStreamWAV.FORMAT_16_BITS
	pulse.mix_rate = RATE
	pulse.data = pcm
	pulse.loop_mode = AudioStreamWAV.LOOP_FORWARD
	pulse.loop_end = FRAMES
	return pulse

func _update_model_mix(rpm: float, throttle: float, delta: float) -> void:
	var target_rpm := clampf(rpm, 650.0, minf(redline * 1.04, 16000.0))
	_mix_rpm = lerpf(_mix_rpm, target_rpm, 1.0 - exp(-delta * 22.0))
	_mix_load = lerpf(_mix_load, clampf(throttle, 0.0, 1.0), 1.0 - exp(-delta * 16.0))
	var pitch := _mix_rpm / MODEL_REFERENCE_RPM
	var blend_rpm: Vector2 = _model.blend_rpm
	var rev := 0.9 * smoothstep(blend_rpm.x, blend_rpm.y, _mix_rpm)
	var drive := float(_model.drive_gain) * _mix_load * lerpf(0.24, 1.0,
		smoothstep(IDLE_RPM, redline * 0.82, _mix_rpm))
	var gain := db_to_linear(loudness(_mix_rpm, _mix_load, redline) - 0.75)
	AudioServer.lock()
	pitch_scale = pitch
	high.pitch_scale = pitch
	_drive.pitch_scale = pitch
	volume_linear = gain * (1.0 - rev)
	high.volume_linear = gain * maxf(rev, 0.0001)
	_drive.volume_linear = gain * maxf(drive, 0.0001)
	AudioServer.unlock()

func _exit_tree() -> void:
	stop()
	stream = null
	if high != null:
		high.stop()
		high.stream = null
	if _drive != null:
		_drive.stop()
		_drive.stream = null
