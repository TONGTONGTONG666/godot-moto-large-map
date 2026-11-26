extends SceneTree

const EngineAudio = preload("res://scripts/ride_engine_audio.gd")
const Profiles = preload("res://scripts/bike_profiles.gd")
const MODEL_IDS := ["bmw_s1000rr", "yamaha_mt07", "honda_crf1100l"]
const MATCHED_RPM := 4500.0

var _player: AudioStreamPlayer
var _capture := AudioEffectCapture.new()
var _failures: Array[String] = []
var _measurements := {}
var _record: bool

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	create_timer(35.0).timeout.connect(func():
		push_error("Engine audio QA timed out")
		quit(1))
	Engine.max_fps = 120
	if OS.get_cmdline_user_args().has("--ride"):
		await _check_ride()
		print("ENGINE_AUDIO_RIDE_QA ", JSON.stringify({"failures": _failures}))
		quit(0 if _failures.is_empty() else 1)
		return
	_record = OS.get_cmdline_user_args().has("--capture")
	_capture.buffer_length = 3.0
	AudioServer.add_bus_effect(0, _capture)
	_player = EngineAudio.new()
	root.add_child(_player)
	var legacy_count := 0
	for profile in Profiles.ALL:
		if not profile.has("specs"):
			_check_legacy(profile)
			legacy_count += 1
	_check(legacy_count >= 8, "Original eight profiles present")
	for model_id: String in MODEL_IDS:
		var profile := Profiles.by_id(model_id)
		_check(not profile.is_empty(), "%s exists in the roster" % model_id)
		if not profile.is_empty():
			await _check_model(profile)
	_player.set_suspended(true)
	_player.configure(Profiles.ALL[0])
	_check(_player.stream_paused and _player.high.stream_paused and not _player._drive.playing,
		"Return to a legacy bike while muted")
	_player.set_suspended(false)
	_check_legacy(Profiles.ALL[0])
	var legacy := _stats(await _sample(1400.0, 0.0, 0.24))
	_check(legacy.rms > 0.003, "Legacy idle audible after returning from a new bike")
	_player.queue_free()
	await process_frame
	AudioServer.remove_bus_effect(0, AudioServer.get_bus_effect_count(0) - 1)
	await _settle(0.23)
	print("ENGINE_AUDIO_QA ", JSON.stringify({
		"mix_hz": AudioServer.get_mix_rate(), "legacy_checked": legacy_count,
		"models": _measurements, "failures": _failures,
	}))
	quit(0 if _failures.is_empty() else 1)

func _check_ride() -> void:
	var scene := load("res://ride_demo.tscn") as PackedScene
	if scene == null:
		_check(false, "Load the ride scene")
		return
	var demo := scene.instantiate()
	root.add_child(demo)
	if demo.engine_audio == null or demo.garage == null:
		_check(false, "Ride initializes the garage and engine player")
		demo.queue_free()
		return
	demo.testing = true
	demo.set_physics_process(false)
	demo.economy.save_path = ""
	demo.economy.balance = 100_000
	var player: AudioStreamPlayer = demo.engine_audio
	AudioServer.add_bus_effect(0, _capture)
	var equipped: Array[String] = []
	for model_id: String in MODEL_IDS:
		var index := Profiles.ALL.find(Profiles.by_id(model_id))
		if not demo.open_garage():
			_check(false, "Open the garage for " + model_id)
			break
		_check(player.stream_paused, "Garage pauses the old engine")
		if not demo.economy.owns(Profiles.ALL[index]):
			demo.garage.requested_purchase.emit(index)
		demo.garage.requested_equip.emit(index)
		_check(demo.profile.id == model_id and player.stream == player._loops.get(model_id, [null])[0],
			"Garage selects the engine sound for " + model_id)
		_check(not demo._overlay_active and not player.stream_paused and not player._drive.stream_paused,
			"Leaving the garage resumes " + model_id)
		await _settle(0.20)
		_capture.clear_buffer()
		await _settle(0.25)
		_check(_stats(_capture.get_buffer(_capture.get_frames_available())).rms > 0.003,
			"Ride scene mixes audible idle for " + model_id)
		equipped.append(model_id)
	print("ENGINE_AUDIO_GARAGE_EQUIPPED ", JSON.stringify(equipped))
	demo.queue_free()
	await process_frame
	AudioServer.remove_bus_effect(0, AudioServer.get_bus_effect_count(0) - 1)
	await _settle(0.28)

func _check_legacy(profile: Dictionary) -> void:
	_player.configure(profile)
	var family: String = profile.sound
	var anchor := 4800.0 if family == "four" else 4200.0
	var target_rpm := 5300.0
	var throttle := 0.6
	_player.update_engine(target_rpm, throttle, 2.0)
	var expected_db := -25.0 + 11.0 * (target_rpm - 1400.0) / (float(profile.redline) - 1400.0) + 5.0 * throttle
	_check(_player.stream == _player._loops[family][0] and _player.high.stream == _player._loops[family][1]
		and is_equal_approx(_player.pitch_scale, clampf(target_rpm / 1400.0 * profile.pitch, 0.65, 3.3))
		and is_equal_approx(_player.high.pitch_scale, target_rpm / anchor * profile.pitch)
		and is_equal_approx(_player.high.volume_db, expected_db)
		and is_equal_approx(_player.volume_db, expected_db + linear_to_db(0.005)),
		"Legacy routing, pitch and mix for %s" % profile.name)

func _check_model(profile: Dictionary) -> void:
	var model_id: String = profile.id
	_player.set_suspended(true)
	await _settle(0.12)
	_player.configure(profile)
	var drive: AudioStreamPlayer = _player._drive
	_check(drive != null, "%s has its own mix" % model_id)
	if drive == null:
		return
	var layers: Array[AudioStreamPlayer] = [_player, _player.high, drive]
	for layer in layers:
		var wav := layer.stream as AudioStreamWAV
		_check(wav != null and wav.loop_mode == AudioStreamWAV.LOOP_FORWARD
			and wav.loop_begin == 0 and wav.loop_end == 115200
			and wav.mix_rate == 48000, "%s full-length PCM loop loaded" % model_id)
		_check(layer.stream_paused, "%s loop stays paused on swap" % model_id)
	var muted := _stats(await _sample(1400.0, 0.0, 0.16))
	_check(muted.peak < 0.00001, "%s swap while muted remains silent" % model_id)
	_player.set_suspended(false)

	var idle := _stats(await _sample(1400.0, 0.0, 0.35))
	for layer in layers:
		_check(layer.playing and not layer.stream_paused, "%s loop plays after unmute" % model_id)
	var coast_audio := await _steady(MATCHED_RPM, 0.0, 0.48)
	var coast := _stats(coast_audio)
	var loaded_audio := await _steady(MATCHED_RPM, 1.0, 0.60)
	var loaded := _stats(loaded_audio)
	var top_audio := await _steady(float(profile.redline), 1.0, 1.05)
	var top := _stats(top_audio)
	_player.update_engine(1400.0, 0.0, 1.0)
	await _settle(0.15)
	var sweep_audio := await _sample(1400.0, 1.0, 3.2, float(profile.redline))
	var sweep := _stats(sweep_audio)
	_check(is_equal_approx(_player.pitch_scale, _player.high.pitch_scale)
		and is_equal_approx(_player.pitch_scale, drive.pitch_scale),
		"%s layers keep the same crank speed" % model_id)
	_check(idle.rms > 0.003 and coast.rms > 0.003 and loaded.rms > coast.rms * 1.25
		and top.rms > idle.rms * 1.65, "%s audible at idle, on overrun and at redline" % model_id)
	_check(sweep.peak < 0.50 and sweep.gap_ms < 20.0 and sweep.step < 0.17,
		"%s sweep has headroom and no long silent gaps or large sample jumps" % model_id)
	_player.set_suspended(true)
	await _settle(0.12)
	_check(_stats(await _sample(1400.0, 0.0, 0.16)).peak < 0.00001,
		"%s mute silences the whole mix" % model_id)
	_player.set_suspended(false)
	_check(_stats(await _sample(1400.0, 0.0, 0.24)).rms > 0.003,
		"%s resumes without reconfiguration" % model_id)
	_measurements[model_id] = {"idle_rms": idle.rms, "coast_rms": coast.rms, "load_rms": loaded.rms,
		"redline_rms": top.rms, "peak": sweep.peak, "max_sample_step": sweep.step, "gap_ms": sweep.gap_ms}
	if _record:
		_save(model_id + "_coast", coast_audio)
		_save(model_id + "_loaded", loaded_audio)
		_save(model_id + "_sweep", sweep_audio)

func _steady(rpm: float, throttle: float, seconds: float) -> PackedVector2Array:
	_player.update_engine(rpm, throttle, 1.0)
	await _settle(0.16)
	return await _sample(rpm, throttle, seconds)

func _sample(rpm: float, throttle: float, seconds: float, peak_rpm: float = 0.0) -> PackedVector2Array:
	_capture.clear_buffer()
	var start := Time.get_ticks_usec()
	var previous := start
	while true:
		await process_frame
		var now := Time.get_ticks_usec()
		var progress := minf(1.0, float(now - start) / (seconds * 1_000_000.0))
		var target_rpm := rpm
		var target_load := throttle
		if peak_rpm > 0.0:
			var rev := minf(smoothstep(0.0, 0.36, progress), 1.0 - smoothstep(0.68, 1.0, progress))
			target_rpm = lerpf(rpm, peak_rpm, rev)
			target_load *= smoothstep(0.0, 0.10, progress) * (1.0 - smoothstep(0.68, 0.76, progress))
		_player.update_engine(target_rpm, target_load, float(now - previous) / 1_000_000.0)
		previous = now
		if progress >= 1.0:
			break
	return _capture.get_buffer(_capture.get_frames_available())

func _stats(samples: PackedVector2Array) -> Dictionary:
	var peak := 0.0
	var power := 0.0
	var step := 0.0
	var longest_gap := 0
	var gap := 0
	var previous := samples[0].x if not samples.is_empty() else 0.0
	for sample in samples:
		var value := sample.x
		peak = maxf(peak, absf(value))
		power += value * value
		step = maxf(step, absf(value - previous))
		gap = gap + 1 if absf(value) < 0.000001 else 0
		longest_gap = maxi(longest_gap, gap)
		previous = value
	return {"peak": peak, "rms": sqrt(power / maxi(1, samples.size())), "step": step,
		"gap_ms": 1000.0 * longest_gap / AudioServer.get_mix_rate()}

func _save(name: String, samples: PackedVector2Array) -> void:
	var pcm := PackedByteArray()
	pcm.resize(samples.size() * 2)
	for index in range(samples.size()):
		pcm.encode_s16(index * 2, roundi(clampf(samples[index].x, -1.0, 1.0) * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = AudioServer.get_mix_rate()
	wav.data = pcm
	_check(wav.save_to_wav("res://.runtime/tmp/oem-qa-" + name + ".wav") == OK, "Save %s" % name)

func _settle(seconds: float) -> void:
	await create_timer(seconds).timeout

func _check(ok: bool, message: String) -> void:
	if not ok:
		_failures.append(message)
		push_error(message)
