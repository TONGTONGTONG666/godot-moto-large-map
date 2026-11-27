extends Node
## Looping noise layers follow road speed, surface, and lateral tyre scrub.
const MIX_RATE := 16000
const LOOP_FRAMES := MIX_RATE * 2
const OVERLAP := 384
const FLOOR_DB := -70.0

var _wind: AudioStreamPlayer
var _road: AudioStreamPlayer
var _gravel: AudioStreamPlayer
var _scrub: AudioStreamPlayer
var _touchdown: AudioStreamPlayer
var _water: AudioStreamPlayer
var _rain: AudioStreamPlayer
var _paused := false

func _ready() -> void:
	_wind = _loop("Wind", 301, .021, .15, 0.0)
	_road = _loop("Asphalt", 601, .11, .38, .22)
	_gravel = _loop("Gravel", 941, .08, .71, .65)
	_scrub = _loop("TyreScrub", 241, .14, .44, .15)
	_water = _loop("TreadWater", 467, .16, .83, .14)
	_rain = _loop("VisorRain", 983, .035, .31, 1.12)
	_water.stop()
	_rain.stop()
	_touchdown = AudioStreamPlayer.new()
	_touchdown.name = "ForkTouchdown"
	_touchdown.stream = _touchdown_sample()
	add_child(_touchdown)

func update_ride(delta: float, speed_kph: float, loose: bool, scrub: float,
		grounded: bool, third_person: bool, wetness: float = 0.0, rainfall: float = 0.0) -> void:
	var speed := smoothstep(4.0, 115.0, speed_kph)
	var rolling := smoothstep(2.0, 70.0, speed_kph) if grounded else 0.0
	var canopy := .47 if third_person else 1.0
	var blend := 1.0 - exp(-delta*12.0)
	var rush := 0.0 if third_person else smoothstep(70.0, 150.0, speed_kph)
	_mix(_wind, speed*canopy, -18.0 + 2.0 * rush, lerpf(.80, 1.24, speed) + .09 * rush, blend)
	_mix(_road, rolling if not loose else 0.0, -30.0, lerpf(.68, 1.25, rolling), blend)
	_mix(_gravel, rolling if loose else 0.0, -23.0, lerpf(.65, 1.40, rolling), blend)
	_mix(_scrub, scrub*rolling, -18.0, lerpf(.84, 1.36, scrub), blend)
	if not _paused:
		_mix_weather(_water, wetness * rolling, -22.0, lerpf(.82, 1.19, speed), blend)
		_mix_weather(_rain, rainfall * canopy, -27.0, .94, blend)

func _mix_weather(player: AudioStreamPlayer, amount: float, maximum: float, pitch: float, blend: float) -> void:
	if not player.playing:
		if amount <= .001:
			return
		player.volume_db = FLOOR_DB
		player.play()
	_mix(player, amount, maximum, pitch, blend)
	if amount <= .001 and player.volume_db < FLOOR_DB + 1.0:
		player.stop()

func set_paused(value: bool) -> void:
	_paused = value
	for player: AudioStreamPlayer in [_wind, _road, _gravel, _scrub, _touchdown, _water, _rain]:
		player.stream_paused = value

func play_touchdown(impact: float) -> void:
	if impact < .075:
		return
	_touchdown.volume_db = -16.0 + linear_to_db(impact)
	_touchdown.pitch_scale = lerpf(.86, 1.05, impact)
	_touchdown.play()

func _touchdown_sample() -> AudioStreamWAV:
	var noise := RandomNumberGenerator.new()
	noise.seed = 30871
	var frames := roundi(MIX_RATE * .16)
	var samples := PackedByteArray()
	samples.resize(frames * 2)
	var band := 0.0
	var phase := 0.0
	for index: int in frames:
		var t := float(index) / MIX_RATE
		band = lerpf(band, noise.randf_range(-1.0, 1.0), .085)
		phase += TAU * lerpf(132.0, 56.0, smoothstep(0.0, .062, t)) / MIX_RATE
		var tone := sin(phase) * .62 * exp(-t * 37.0)
		var tread := band * .75 * exp(-t * 76.0)
		var fade := smoothstep(0.0, .004, t) * (1.0 - smoothstep(.109, .16, t))
		samples.encode_s16(index * 2, roundi(clampf((tone + tread) * fade, -1.0, 1.0) * 32767.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = MIX_RATE
	stream.data = samples
	return stream

func _mix(player: AudioStreamPlayer, amount: float, maximum: float, pitch: float, blend: float) -> void:
	var target := maxf(FLOOR_DB, maximum + linear_to_db(maxf(amount, .001)))
	player.volume_db = lerpf(player.volume_db, target, blend)
	player.pitch_scale = lerpf(player.pitch_scale, pitch, blend)

func _loop(label: String, seed_value: int, slow: float, fast: float, grain: float) -> AudioStreamPlayer:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var noise_loop := PackedFloat32Array()
	noise_loop.resize(LOOP_FRAMES+OVERLAP)
	var samples := PackedByteArray()
	samples.resize(LOOP_FRAMES * 2)
	var low := 0.0
	var high := 0.0
	var burst := 0.0
	for index: int in range(noise_loop.size()):
		var noise := rng.randf_range(-1.0, 1.0)
		low = lerpf(low, noise, slow)
		high = lerpf(high, noise, fast)
		burst *= .93
		if rng.randf() < .019:
			burst += rng.randf()
		noise_loop[index] = (high-low)*(1.75+burst*grain)+low*.64
	# Join the tail to the start without briefly dropping all road and wind audio.
	for index: int in range(LOOP_FRAMES):
		var value := noise_loop[index+OVERLAP]
		if index >= LOOP_FRAMES-OVERLAP:
			var overlap_index := index-(LOOP_FRAMES-OVERLAP)
			var blend := smoothstep(0.0, float(OVERLAP-1), float(overlap_index))
			value = lerpf(value,noise_loop[overlap_index],blend)
		samples.encode_s16(index*2, roundi(clampf(value,-1.0,1.0)*32767.0))
	var stream := AudioStreamWAV.new()
	stream.data = samples
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = MIX_RATE
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_end = LOOP_FRAMES
	var player := AudioStreamPlayer.new()
	player.name = label
	player.stream = stream
	player.volume_db = FLOOR_DB
	add_child(player)
	player.play()
	return player
