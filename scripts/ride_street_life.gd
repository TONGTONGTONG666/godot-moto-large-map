extends Node3D

const PersonModel := preload("res://scripts/regional_traffic_person_model.gd")
const HORN_RANGE := 32.0
const CHEER_RANGE := 28.0
const CHEER_COOLDOWN := 12.0
const YIELD_TIME := 2.2
const REPLY_DELAY := .17
const CAR_COOLDOWN := 3.5
const WAVE_TIME := 1.65

class YieldingCar:
	var body: Node3D
	var flash: SpotLight3D
	var side: float
	var start: float
	var base: Vector3
	var applied: Vector3
	var has_offset := false

class CheeringWalker:
	var figure: Skeleton3D
	var started: float
	var height: float
	var applied_height: float
	var shoulder: Quaternion
	var elbow: Quaternion
	var applied_shoulder: Quaternion
	var applied_elbow: Quaternion
	var has_pose := false

var _world: Node3D
var _clock := 0.0
var _cheer_after := 0.0
var _horn_after := 0.0
var _reply_after := 0.0
var _reply_at := INF
var _reply_car: Node3D
var _cars: Dictionary[int, YieldingCar] = {}
var _walkers: Array[CheeringWalker] = []
var _sound_enabled := true
var _bike_horn: AudioStreamPlayer3D
var _car_horn: AudioStreamPlayer3D

func setup(world: Node3D) -> void:
	_clear_reactions()
	_world = world
	_clock = 0.0
	_cheer_after = 0.0
	_horn_after = 0.0
	_reply_after = 0.0

func set_sound_enabled(enabled: bool) -> void:
	_sound_enabled = enabled
	if not enabled and _bike_horn != null:
		_bike_horn.stop()
		_car_horn.stop()

func trigger_horn(bike_pos: Vector3, bike_forward: Vector3, allow_yield := true) -> Dictionary:
	var response := {"yielded": 0, "reply_scheduled": false}
	if _clock >= _horn_after:
		_horn_after = _clock + .25
		_play_horn(bike_pos, false)
	if not allow_yield:
		return response
	var forward := bike_forward.slide(Vector3.UP).normalized()
	var traffic := _town_traffic()
	if traffic == null or forward.is_zero_approx():
		return response
	var nearest: Node3D
	var best := HORN_RANGE
	var regional: Node3D = traffic.get("regional")
	var records := _records(traffic, &"cars")
	records.append_array(_records(regional, &"_cars"))
	for record: Variant in records:
		var rig: Variant = record.rig
		var body: Node3D = rig.body
		if not body.is_visible_in_tree() or _cars.has(body.get_instance_id()):
			continue
		var span := body.global_position - bike_pos
		var distance := span.length()
		if distance > HORN_RANGE or absf(span.y) > 4.0 or span.normalized().dot(forward) < .55:
			continue
		var reaction := YieldingCar.new()
		reaction.body = body
		reaction.start = _clock
		var relative := span.dot(body.global_basis.x)
		reaction.side = -1.0 if relative < -.25 else 1.0
		reaction.flash = _add_flash(body, rig.length)
		_cars[body.get_instance_id()] = reaction
		response.yielded += 1
		if nearest == null or distance < best:
			nearest = body
			best = distance
	if nearest != null and _clock >= _reply_after:
		_reply_after = _clock + 1.2
		_reply_at = _clock + REPLY_DELAY
		_reply_car = nearest
		response.reply_scheduled = true
	return response

func cancel_traffic_yields() -> void:
	for reaction: YieldingCar in _cars.values():
		_restore_car(reaction)
	_cars.clear()
	_reply_at = INF
	_reply_car = null

func step(delta: float, bike_pos: Vector3, speed_kph: float, wheelie_deg: float,
		rpm_ratio: float, drift_deg: float, night_level: float) -> Dictionary:
	_clock += delta
	var yielded := _update_yields(bike_pos)
	if _clock >= _reply_at:
		if is_instance_valid(_reply_car) and _reply_car.is_visible_in_tree():
			_play_horn(_reply_car.global_position, true)
		_reply_car = null
		_reply_at = INF
	_update_walkers()
	var life: Node3D = _world.get("world_life") if is_instance_valid(_world) else null
	var notice := ""
	if _clock >= _cheer_after:
		if wheelie_deg >= 11.0:
			notice = _cheer(bike_pos, "翘头", life)
		elif drift_deg >= 12.0:
			notice = _cheer(bike_pos, "压弯", life)
		elif rpm_ratio >= .78 and speed_kph >= 40.0:
			notice = _cheer(bike_pos, "轰油", life)
		if not notice.is_empty():
			_cheer_after = _clock + CHEER_COOLDOWN
	var meet: bool = night_level > .035 and life != null and life.is_night_meet_near(bike_pos)
	return {"cheer_notice": notice, "nearby_cars_yielded": yielded, "meet_active": meet}

func _exit_tree() -> void:
	_clear_reactions()

func _town_traffic() -> Node3D:
	return _world.get("town_traffic") if is_instance_valid(_world) else null

func _records(source: Node3D, property: StringName) -> Array:
	if source == null:
		return []
	var entries: Variant = source.get(property)
	var result: Array = []
	if entries is Array:
		result.append_array(entries)
	return result

func _update_yields(point: Vector3) -> int:
	var count := 0
	for id: int in _cars.keys():
		var reaction := _cars[id]
		var body := reaction.body
		var elapsed := _clock - reaction.start
		var visible := is_instance_valid(body) and body.is_visible_in_tree()
		if not visible or elapsed >= YIELD_TIME:
			_restore_car(reaction)
			if not visible or elapsed >= CAR_COOLDOWN:
				_cars.erase(id)
			continue
		var current := body.global_position
		if not reaction.has_offset or current != reaction.applied:
			reaction.base = current
		var blend := smoothstep(0.0, .42, elapsed) * (1.0 - smoothstep(1.05, YIELD_TIME, elapsed))
		body.global_position = reaction.base + body.global_basis.x * (.40 * reaction.side * blend)
		reaction.applied = body.global_position
		reaction.has_offset = true
		reaction.flash.visible = elapsed < .36 and (elapsed < .135 or elapsed >= .225)
		if body.global_position.distance_squared_to(point) <= HORN_RANGE * HORN_RANGE:
			count += 1
	return count

func _restore_car(reaction: YieldingCar) -> void:
	if not is_instance_valid(reaction.body):
		return
	if reaction.has_offset and reaction.body.is_inside_tree() and reaction.body.global_position == reaction.applied:
		reaction.body.global_position = reaction.base
	reaction.has_offset = false
	if is_instance_valid(reaction.flash) and not reaction.flash.is_queued_for_deletion():
		reaction.flash.hide()
		reaction.flash.queue_free()

func _add_flash(body: Node3D, length: float) -> SpotLight3D:
	var lamp := SpotLight3D.new()
	lamp.name = "StreetHornFlash"
	lamp.position = Vector3(0, .68, -length * .5 - .08)
	lamp.rotation.x = -.12
	lamp.light_color = Color("#fff1d4")
	lamp.light_energy = 2.1
	lamp.spot_range = 11.0
	lamp.spot_angle = 29.0
	lamp.spot_attenuation = 1.3
	body.add_child(lamp)
	return lamp

func _cheer(point: Vector3, action: String, life: Node3D) -> String:
	var tourists: bool = life != null and life.cheer_nearby(point, CHEER_RANGE) > 0
	var traffic := _town_traffic()
	var regional: Node3D = traffic.get("regional") if traffic != null else null
	var people := _records(traffic, &"walkers")
	people.append_array(_records(traffic, &"_people"))
	people.append_array(_records(regional, &"_people"))
	for record: Variant in people:
		var rig: Variant = record.rig
		var body: Node3D = rig.body
		if not body.is_visible_in_tree() or body.global_position.distance_squared_to(point) > CHEER_RANGE * CHEER_RANGE:
			continue
		var reaction := CheeringWalker.new()
		reaction.figure = rig.figure
		reaction.started = _clock
		_walkers.append(reaction)
		if _walkers.size() >= 4:
			break
	if tourists:
		return "海滨游客为你%s欢呼！" % action
	return "街边行人挥手，为你%s喝彩！" % action if not _walkers.is_empty() else ""

func _update_walkers() -> void:
	for index: int in range(_walkers.size() - 1, -1, -1):
		var reaction := _walkers[index]
		var figure := reaction.figure
		var elapsed := _clock - reaction.started
		_restore_walker(reaction)
		if not is_instance_valid(figure) or not figure.is_visible_in_tree() or elapsed >= WAVE_TIME:
			_walkers.remove_at(index)
			continue
		var shoulder := PersonModel.RIGHT_SHOULDER
		var elbow := PersonModel.RIGHT_ELBOW
		reaction.height = figure.position.y
		reaction.shoulder = figure.get_bone_pose_rotation(shoulder)
		reaction.elbow = figure.get_bone_pose_rotation(elbow)
		var blend := smoothstep(0.0, .23, elapsed) * (1.0 - smoothstep(1.12, WAVE_TIME, elapsed))
		reaction.applied_height = reaction.height + sin(PI * minf(elapsed / .44, 1.0)) * .11
		var wave := Quaternion.from_euler(Vector3(.96, -.19, -.79 + sin(elapsed * 15.0) * .16))
		reaction.applied_shoulder = reaction.shoulder.slerp(wave, blend)
		reaction.applied_elbow = reaction.elbow.slerp(Quaternion(Vector3.RIGHT, 1.0), blend)
		figure.position.y = reaction.applied_height
		figure.set_bone_pose_rotation(shoulder, reaction.applied_shoulder)
		figure.set_bone_pose_rotation(elbow, reaction.applied_elbow)
		reaction.has_pose = true

func _restore_walker(reaction: CheeringWalker) -> void:
	var figure := reaction.figure
	if not reaction.has_pose or not is_instance_valid(figure):
		return
	var shoulder := PersonModel.RIGHT_SHOULDER
	var elbow := PersonModel.RIGHT_ELBOW
	if is_equal_approx(figure.position.y, reaction.applied_height):
		figure.position.y = reaction.height
	if figure.get_bone_pose_rotation(shoulder).is_equal_approx(reaction.applied_shoulder):
		figure.set_bone_pose_rotation(shoulder, reaction.shoulder)
	if figure.get_bone_pose_rotation(elbow).is_equal_approx(reaction.applied_elbow):
		figure.set_bone_pose_rotation(elbow, reaction.elbow)
	reaction.has_pose = false

func _clear_reactions() -> void:
	for reaction: YieldingCar in _cars.values():
		_restore_car(reaction)
	for reaction: CheeringWalker in _walkers:
		_restore_walker(reaction)
	_cars.clear()
	_walkers.clear()
	_reply_at = INF
	_reply_car = null
	if _bike_horn != null:
		_bike_horn.stop()
		_car_horn.stop()

func _play_horn(at: Vector3, reply: bool) -> void:
	if not _sound_enabled or DisplayServer.get_name() == "headless":
		return
	if _bike_horn == null:
		_bike_horn = _horn_player(false)
		_car_horn = _horn_player(true)
	var player := _car_horn if reply else _bike_horn
	player.global_position = at
	player.play()

func _horn_player(reply: bool) -> AudioStreamPlayer3D:
	var player := AudioStreamPlayer3D.new()
	player.name = "TrafficReplyHorn" if reply else "MotorcycleHorn"
	player.max_distance = 64.0
	player.unit_size = 7.0 if reply else 3.0
	player.volume_db = -7.0
	player.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = 22050
	var duration := .26 if reply else .32
	var count := roundi(duration * stream.mix_rate)
	var samples := PackedByteArray()
	samples.resize(count * 2)
	for index: int in count:
		var time := float(index) / stream.mix_rate
		var pulse_time := time if reply else fposmod(time, .16)
		var tone := 246.0 if reply else (526.0 if time < .16 else 646.0)
		var release := duration if reply else .139
		var envelope := smoothstep(0.0, .018, pulse_time) \
			* (1.0 - smoothstep(release - .04, release, pulse_time))
		var wave := sin(TAU * tone * pulse_time) + .42 * sin(TAU * tone * 1.25 * pulse_time) \
			+ .15 * sin(TAU * tone * 2.0 * pulse_time)
		samples.encode_s16(index * 2, roundi(wave * envelope * 7200.0))
	stream.data = samples
	player.stream = stream
	add_child(player)
	return player
