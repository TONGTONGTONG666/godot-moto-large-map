extends Node

const CHANNEL_NAMES := ["关闭", "霓虹夜巡 · Synthwave", "地平线节拍 · Horizon Pulse", "海岸微风 · Coast Chill"]
const CHANNEL_IDS := [&"off", &"synthwave", &"horizon_pulse", &"coast_chill"]
const BASE_BPM := [0.0, 102.0, 120.0, 84.0]
const CHORDS := [
	[Vector4i(45, 48, 52, 55), Vector4i(41, 45, 48, 52), Vector4i(48, 52, 55, 59), Vector4i(43, 47, 50, 55)],
	[Vector4i(42, 45, 49, 52), Vector4i(38, 42, 45, 49), Vector4i(45, 49, 52, 56), Vector4i(40, 44, 47, 52)],
	[Vector4i(48, 52, 55, 59), Vector4i(45, 48, 52, 55), Vector4i(41, 45, 48, 52), Vector4i(43, 47, 50, 57)],
]
const ARPEGGIOS := [
	[0, 2, 1, 3, 2, 1, 3, 2],
	[0, 1, 2, 1, 3, 2, 1, 2],
	[2, 1, 3, 2, 1, 0, 2, 3],
]
const MIX_RATE := 22050.0
const VOLUME_DEFAULT := -23.0

var _channel := 0
var _muted := false
var _volume_db := VOLUME_DEFAULT
var _activity := 0.0
var _beat_clock := 0.0
var _seconds := 0.0
var _gain := 0.0
var _frequencies := PackedFloat32Array()
var _player: AudioStreamPlayer
var _playback: AudioStreamGeneratorPlayback
var _buffer := PackedVector2Array()

func _ready() -> void:
	_reconcile_playback()

func cycle_channel() -> Dictionary:
	return set_channel((_channel + 1) % CHANNEL_NAMES.size())

func set_channel(index: int) -> Dictionary:
	var selected := clampi(index, 0, CHANNEL_NAMES.size() - 1)
	if _channel != selected:
		_stop_playback()
		_channel = selected
		_beat_clock = 0.0
		_seconds = 0.0
		if _channel == 0:
			_activity = 0.0
		elif _frequencies.is_empty():
			_frequencies.resize(96)
			for note in _frequencies.size():
				_frequencies[note] = 440.0 * pow(2.0, (note - 69.0) / 12.0)
		_reconcile_playback()
	return get_channel_info()

func get_channel_info() -> Dictionary:
	return {
		"index": _channel,
		"id": CHANNEL_IDS[_channel],
		"name": CHANNEL_NAMES[_channel],
		"muted": _muted,
		"volume_db": _volume_db,
		"activity": _activity,
		"bpm": _bpm(),
	}

func set_muted(muted: bool) -> void:
	if _muted != muted:
		_muted = muted
		_reconcile_playback()

func set_volume_db(db: float) -> void:
	_volume_db = clampf(db, -60.0, -15.0)
	if _player != null:
		_player.volume_db = _volume_db

func step(delta: float, speed_kph: float) -> void:
	if _channel == 0:
		return
	var target := smoothstep(0.0, 170.0, speed_kph)
	_activity = lerpf(_activity, target, 1.0 - exp(-maxf(0.0, delta) * 2.0))
	_fill_buffer()

func _bpm() -> float:
	return BASE_BPM[_channel] * (1.0 + _activity * 0.065)

func _reconcile_playback() -> void:
	if _channel == 0 or _muted:
		_stop_playback()
		return
	if _playback != null or not is_inside_tree() or DisplayServer.get_name() == "headless":
		return
	if _player == null:
		var generator := AudioStreamGenerator.new()
		generator.mix_rate = MIX_RATE
		generator.buffer_length = 0.18
		_player = AudioStreamPlayer.new()
		_player.name = "RideRadio"
		_player.stream = generator
		_player.volume_db = _volume_db
		add_child(_player)
	_player.play()
	_playback = _player.get_stream_playback() as AudioStreamGeneratorPlayback
	_fill_buffer()

func _stop_playback() -> void:
	if _player != null and _player.playing:
		_player.stop()
	_playback = null
	_gain = 0.0

func _fill_buffer() -> void:
	if _playback == null:
		return
	var frames := _playback.get_frames_available()
	if frames <= 0:
		return
	var beat_per_sample := _bpm() / (60.0 * MIX_RATE)
	_buffer.resize(frames)
	for index in frames:
		_buffer[index] = _synthesize_frame(beat_per_sample)
	_playback.push_buffer(_buffer)

func _synthesize_frame(beat_per_sample: float) -> Vector2:
	if _channel == 0:
		return Vector2.ZERO
	var profile := _channel - 1
	var chord: Vector4i = CHORDS[profile][int(_beat_clock) >> 2]
	var bar_beat := fmod(_beat_clock, 4.0)
	var beat := fmod(bar_beat, 1.0)
	var subdivision := 2.0 if _channel == 3 else 4.0
	var division := bar_beat * subdivision
	var note_progress := fmod(division, 1.0)
	var slot := int(division) % 8
	var tone: int = chord[ARPEGGIOS[profile][slot]] + 12
	var lead_phase := TAU * _frequencies[tone] * note_progress / (beat_per_sample * MIX_RATE * subdivision)
	var lead_envelope := smoothstep(0.0, 0.10, note_progress) * (1.0 - smoothstep(0.24, 0.99, note_progress))
	var lead := (sin(lead_phase) + sin(2.0 * lead_phase) * 0.13) \
		* lead_envelope * (0.095 + _activity * 0.048)

	var bar_envelope := smoothstep(0.0, 0.12, bar_beat) * (1.0 - smoothstep(3.78, 4.0, bar_beat))
	var time_phase := TAU * _seconds
	var root := sin(time_phase * _frequencies[chord.x - 12])
	var mid := sin(time_phase * _frequencies[chord.y])
	var upper := sin(time_phase * _frequencies[chord.z] * 0.998)
	var high := sin(time_phase * _frequencies[chord.w] * 1.002)
	var pad := (mid * 0.44 + upper * 0.36 + high * 0.20) \
		* bar_envelope * (0.17 if _channel == 3 else 0.13)
	var bass := root * bar_envelope * (0.56 + 0.44 * exp(-beat * 3.5)) * 0.13
	var kick_time := beat / (beat_per_sample * MIX_RATE)
	var kick_phase := TAU * (47.0 * kick_time + 1.8 * (1.0 - exp(-kick_time * 33.0)))
	var accent := 1.0 if int(bar_beat) % 2 == 0 else (0.72 if _channel == 2 else 0.24)
	var kick := sin(kick_phase) * smoothstep(0.0, 0.006, kick_time) \
		* exp(-kick_time * 22.0) * accent * (0.12 + _activity * 0.045)

	_beat_clock = fmod(_beat_clock + beat_per_sample, 16.0)
	_seconds += 1.0 / MIX_RATE
	_gain = minf(1.0, _gain + 1.0 / (MIX_RATE * 0.08))
	var center := (pad + bass + kick + lead) * _gain
	var spread := (upper - high) * bar_envelope * _gain * 0.022
	return Vector2(center + spread, center - spread)
