extends AudioStreamPlayer
## Engine loops and field-recording credits are documented in assets/audio/ATTRIBUTION.txt.
const IDLE_RPM := 1400.0
const MODEL_REFERENCE_RPM := 3200.0
const PULSE_REFERENCE_RPM := 3000.0
const BURBLE_PITCH := {"single": .78, "twin": .91, "triple": 1.08, "four": 1.22}
const BURBLE_COUNT := {"single": 1, "twin": 2, "triple": 3, "four": 2}
const PULSE_PHASES := {"single": [0.0], "twin": [0.0, .375], "triple": [0.0, 1.0 / 3.0, 2.0 / 3.0],
	"four": [0.0, .25, .50, .75]}
const MODEL_TUNING := {
	"bmw_s1000rr": {"family": "four", "blend_rpm": Vector2(2800.0, 9200.0), "drive_gain": 0.68},
	"yamaha_mt07": {"family": "twin", "blend_rpm": Vector2(2200.0, 6400.0), "drive_gain": 0.61},
	"honda_crf1100l": {"family": "twin", "blend_rpm": Vector2(1900.0, 5700.0), "drive_gain": 0.45},
}
const EXHAUST_MIX := {
	"stock": Vector3.ZERO,
	"titanium": Vector3(-2.5, 4.5, -1.0),
	"deep_twin": Vector3(3.8, -4.2, 4.8),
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
var _family := "twin"
var _exhaust_mix := Vector3.ZERO
var _shift: AudioStreamPlayer
var _exhaust: AudioStreamPlayer
var _shift_up: AudioStreamWAV
var _shift_down: AudioStreamWAV
var _shift_neutral: AudioStreamWAV
var _recent_throttle := 0.0
var _pops_left := 0
var _pop_delay := 0.0
var _cooldown := 0.0
var _pop_gain := -22.0
var _variation := RandomNumberGenerator.new()

func _ready() -> void:
	high = AudioStreamPlayer.new()
	add_child(high)
	_shift = AudioStreamPlayer.new()
	_exhaust = AudioStreamPlayer.new()
	add_child(_shift)
	add_child(_exhaust)
	_shift_up = _transient(133.0, 68.0, .095, true)
	_shift_down = _transient(93.0, 182.0, .14, true)
	_shift_neutral = _transient(84.0, 68.0, .055, true)
	_exhaust.stream = _transient(104.0, 44.0, .13, false)
	for family: String in ["twin", "four", "single"]:
		_loops[family] = [
			_loop_file("res://assets/audio/%s_idle.wav" % family),
			_loop_file("res://assets/audio/%s_rev.wav" % family),
		]

func _process(_delta: float) -> void:
	var suspended := stream_paused
	if (high != null and high.stream_paused != suspended) \
			or (_drive != null and _drive.stream_paused != suspended):
		if not _model.is_empty():
			AudioServer.lock()
			_sync_layer_pause(suspended)
			AudioServer.unlock()
		else:
			_sync_layer_pause(suspended)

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
	reset_transients()
	_family = profile.get("sound", "twin")
	_exhaust_mix = EXHAUST_MIX.get(str(profile.get("exhaust_tone", "stock")), Vector3.ZERO)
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
	if suspended and not _suspended:
		reset_transients()
	_suspended = suspended
	if not _model.is_empty():
		AudioServer.lock()
		_set_playback_paused(suspended)
		AudioServer.unlock()
	else:
		_set_playback_paused(suspended)

func _set_playback_paused(suspended: bool) -> void:
	stream_paused = suspended
	_sync_layer_pause(suspended)

func _sync_layer_pause(suspended: bool) -> void:
	if high != null:
		high.stream_paused = suspended
	if _drive != null:
		_drive.stream_paused = suspended

static func loudness(rpm: float, load: float, limit: float) -> float:
	return -25.0 + 11.0 * clampf((rpm - 1400.0) / (limit - 1400.0), 0.0, 1.0) + 5.0 * load

func play_shift(before: int, after: int, rpm: float) -> void:
	if before == after or _suspended or stream_paused:
		return
	_pops_left = 0
	_recent_throttle = 0.0
	_cooldown = .4
	_shift.stream = _shift_up if after > before else _shift_down
	_shift.volume_db = -17.0
	if mini(before, after) == 0:
		_shift.stream = _shift_neutral
		_shift.volume_db = -22.0
	_shift.pitch_scale = lerpf(.92, 1.12, clampf(rpm / redline, 0.0, 1.0))
	_shift.play()

func reset_transients() -> void:
	_shift.stop()
	_exhaust.stop()
	_pops_left = 0
	_recent_throttle = 0.0
	_cooldown = 0.0

func _update_burble(rpm: float, throttle: float, delta: float) -> void:
	_cooldown = maxf(0.0, _cooldown - delta)
	# 保留短时油门峰值，使扳机快速回程和按键松开都能触发。
	_recent_throttle = maxf(throttle, _recent_throttle - delta * 2.2)
	if throttle <= .22 and _recent_throttle - throttle > .32 and rpm > redline * .52 and _cooldown <= 0.0:
		_pops_left = _variation.randi_range(1, BURBLE_COUNT[_family])
		_pop_gain = lerpf(-22.0, -16.5, smoothstep(.52, .95, rpm / redline))
		_pop_delay = .035
		_cooldown = 1.05
		_recent_throttle = throttle
	if throttle > .32:
		_pops_left = 0
	if _pops_left == 0:
		return
	_pop_delay -= delta
	if _pop_delay <= 0.0:
		_exhaust.pitch_scale = BURBLE_PITCH[_family] * _variation.randf_range(.94, 1.06)
		_exhaust.volume_db = _pop_gain + _exhaust_mix.z * .5
		_exhaust.play()
		_pops_left -= 1
		_pop_gain -= 2.7
		_pop_delay = _variation.randf_range(.17, .23) / float(BURBLE_PITCH[_family])

static func _transient(start_hz: float, end_hz: float, seconds: float, shift: bool) -> AudioStreamWAV:
	const RATE := 16000
	var noise := RandomNumberGenerator.new()
	noise.seed = 651
	var pcm := PackedByteArray()
	var frames := roundi(RATE * seconds)
	pcm.resize(frames * 2)
	var phase := 0.0
	var band := 0.0
	for index: int in frames:
		var time := float(index) / RATE
		var progress := float(index) / (frames - 1)
		phase += TAU / RATE * lerpf(start_hz, end_hz, smoothstep(0.0, .72, progress))
		var grain := noise.randf_range(-1.0, 1.0)
		band = lerpf(band, grain, .18)
		var sample := (.47 * sin(phase) + .13 * sin(phase * 2.0) + .32 * band) * exp(-progress * 3.4)
		if shift:
			sample += (.36 * sin(time * TAU * 1630.0) + .24 * grain) * exp(-time * 188.0)
		sample *= smoothstep(0.0, .002, time) * (1.0 - smoothstep(.74, 1.0, progress))
		pcm.encode_s16(index * 2, roundi(clampf(sample, -1.0, 1.0) * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.data = pcm
	return wav

func update_engine(rpm: float, throttle: float, delta: float, rider_throttle: float = -1.0) -> void:
	if not _suspended and not stream_paused:
		_update_burble(rpm, throttle if rider_throttle < 0.0 else rider_throttle, delta)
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
	volume_db = lerpf(volume_db, db + linear_to_db(maxf(0.005, sqrt(1.0 - blend))) + _exhaust_mix.x, smooth)
	high.volume_db = lerpf(high.volume_db, db + linear_to_db(maxf(0.005, sqrt(blend))) + _exhaust_mix.y, smooth)
	if _catalog_character != Vector2.ZERO:
		var presence := _catalog_character.y * lerpf(.28, .85, clampf(throttle, 0.0, 1.0))
		_drive.pitch_scale = lerpf(_drive.pitch_scale, clampf(rpm / PULSE_REFERENCE_RPM, .28, 5.4), smooth)
		_drive.volume_db = lerpf(_drive.volume_db, db + linear_to_db(maxf(.005, presence)) + _exhaust_mix.z, smooth)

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
	volume_linear = gain * (1.0 - rev) * db_to_linear(_exhaust_mix.x)
	high.volume_linear = gain * maxf(rev, 0.0001) * db_to_linear(_exhaust_mix.y)
	_drive.volume_linear = gain * maxf(drive, 0.0001) * db_to_linear(_exhaust_mix.z)
	AudioServer.unlock()

func _exit_tree() -> void:
	reset_transients()
	stop()
	stream = null
	if high != null:
		high.stop()
		high.stream = null
	if _drive != null:
		_drive.stop()
		_drive.stream = null
