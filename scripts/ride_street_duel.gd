extends Node3D

const RoadPath := preload("res://scripts/regional_traffic_network.gd").Path
const CHALLENGE_RANGE := 34.0
const MIN_DISTANCE := 1200.0
const MAX_DISTANCE := 2000.0
const MAX_LEAN := deg_to_rad(28.0)
const CELL_SIZE := 64.0
const STREAM_RANGE := 290.0
const DRAW_RANGE := 220.0
const RIDER_NAMES := ["夜鹰 K9", "海风 V4", "红岬 GT", "山脊 RR", "盐湖 Cafe"]
const PAINTS := ["#8563da", "#24b8c7", "#e05236", "#8eb454", "#d99b48"]
const CRUISE := [17.5, 16.2, 19.5, 18.6, 15.0]
const SPAWN_GAPS := [22.0, -37.0, 62.0, -94.0, 128.0]

class Road:
	var path: RoadPath
	var closed: bool
	var width: float
	var lane_width: float
	var median_width: float
	var median_taper: float

	func station(value: float) -> float:
		return fposmod(value, path.length) if closed else clampf(value, 0.0, path.length)

	func sample(at: float) -> Vector3:
		return path.sample(station(at))

	func tangent(at: float, spread := 4.0) -> Vector3:
		var direction := (sample(at + spread) - sample(at - spread)).slide(Vector3.UP).normalized()
		if direction.is_zero_approx():
			var index := path.span(station(at))
			direction = (path.points[index + 1] - path.points[index]).slide(Vector3.UP).normalized()
		return Vector3.FORWARD if direction.is_zero_approx() else direction

	func lane(at: float) -> float:
		var edge := minf(at, path.length - at)
		var median := median_width * .5 * smoothstep(0.0, median_taper, edge)
		return median + lane_width * .5

class Rider:
	var node: Node3D
	var frame: Node3D
	var lamp: MeshInstance3D
	var nickname: String
	var cruise: float
	var phase: float
	var road: Road
	var station := 0.0
	var direction := 1.0
	var speed := 0.0
	var across := 0.0

class Race:
	var rival: Rider
	var start: float
	var direction: float
	var length: float
	var player := 0.0
	var opponent := 0.0
	var elapsed := 0.0

var _world: Node3D
var _cells: Dictionary[Vector2i, Array] = {}
var _riders: Array[Rider] = []
var _race: Race
var _nearby: Rider
var _nearby_distance := INF
var _bike_pos := Vector3.ZERO
var _refresh_left := 0.0
var _free_ride := false
var _round := 0
var _result := {}
var _notice := ""
var _notice_left := 0.0
var _gate: Node3D
var _sound_enabled := true
var _signal: AudioStreamPlayer
var _box := BoxMesh.new()
var _round_mesh := CylinderMesh.new()
var _sphere := SphereMesh.new()
var _rubber: StandardMaterial3D
var _suit: StandardMaterial3D
var _headlamp: StandardMaterial3D
var _flash: StandardMaterial3D
var _taillamp: StandardMaterial3D

func setup(world: Node3D) -> void:
	cancel()
	if _signal != null:
		_signal.stop()
	for rider: Rider in _riders:
		rider.node.free()
	_riders.clear()
	_cells.clear()
	_world = world
	_free_ride = false
	_nearby = null
	_nearby_distance = INF
	_refresh_left = 0.0
	_round = 0
	if world == null:
		return
	_index_roads(world.get("routes"))
	_round_mesh.height = 1.0
	_round_mesh.radial_segments = 12
	_round_mesh.rings = 0
	_sphere.radial_segments = 10
	_sphere.rings = 5
	_rubber = _material("#21272c")
	_suit = _material("#343b48")
	_headlamp = _material("#d3efff", 1.25)
	_flash = _material("#e9faff", 4.2)
	_taillamp = _material("#ff4839", 1.7)
	for index: int in RIDER_NAMES.size():
		_riders.append(_build_rider(index))

func set_sound_enabled(enabled: bool) -> void:
	_sound_enabled = enabled
	if not enabled and _signal != null:
		_signal.stop()

func step(delta: float, bike_pos: Vector3, bike_forward: Vector3, speed_kph: float, free_ride: bool) -> Dictionary:
	_result.clear()
	_free_ride = free_ride
	_bike_pos = bike_pos
	_notice_left = maxf(0.0, _notice_left - delta)
	if _notice_left == 0.0:
		_notice = ""
	if not is_instance_valid(_world) or not free_ride:
		if _race != null:
			cancel("已退出街头对决")
		for rider: Rider in _riders:
			rider.node.hide()
		_refresh_left = 0.0
		_update_nearby(bike_pos)
		return get_status()
	var local_bike := _world.to_local(bike_pos)
	_refresh_left -= delta
	if _refresh_left <= 0.0:
		_stream(local_bike, _world.global_basis.inverse() * bike_forward)
		_refresh_left = .32
	var rival_before := _race.opponent if _race != null else 0.0
	for rider: Rider in _riders:
		if rider.node.visible:
			_drive(rider, delta, speed_kph)
	if _race != null:
		_advance_race(delta, local_bike, rival_before)
	_update_nearby(bike_pos)
	return get_status()

func trigger_horn_challenge(bike_pos: Vector3, bike_forward: Vector3) -> Dictionary:
	var response := {"started": false, "rival_name": "", "distance_m": 0.0, "message": ""}
	if not _free_ride or _race != null or not is_instance_valid(_world):
		return response
	_update_nearby(bike_pos)
	if _nearby == null or _nearby_distance > CHALLENGE_RANGE:
		return response
	var rival := _nearby
	var road := rival.road
	var local_bike := _world.to_local(bike_pos)
	var projection := _project_window(road, local_bike, rival.station, 46.0)
	var start := projection.x
	var heading := _world.global_basis.inverse() * bike_forward
	var alignment := road.tangent(start).dot(heading)
	var direction := signf(alignment) if absf(alignment) > .2 else rival.direction
	var available := clampf(road.path.length - 6.0, MIN_DISTANCE, MAX_DISTANCE)
	if not road.closed:
		available = road.path.length - start if direction > 0.0 else start
		if available < MIN_DISTANCE:
			direction = -direction
			available = road.path.length - available
	if available < MIN_DISTANCE:
		return response
	_round += 1
	_result.clear()
	_race = Race.new()
	_race.rival = rival
	_race.start = start
	_race.direction = direction
	_race.opponent = (rival.station - start) * direction
	if road.closed:
		var half := road.path.length * .5
		_race.opponent = fposmod(_race.opponent + half, road.path.length) - half
	_race.length = minf(available, MIN_DISTANCE + posmod(_round * 197 + int(rival.phase * 109.0), 801))
	rival.direction = direction
	_place_gate(road, start + direction * _race.length, direction)
	_set_notice("%s 闪灯应战！沿公路冲刺 %d 米" % [rival.nickname, roundi(_race.length)])
	_play_signal()
	return {"started": true, "rival_name": rival.nickname, "distance_m": _race.length, "message": _notice}

func cancel(reason := "") -> void:
	_clear_race()
	_result.clear()
	_set_notice(reason)

func is_active() -> bool:
	return _race != null

func active_rival_nodes() -> Array:
	var nodes: Array[Node3D] = []
	for rider: Rider in _riders:
		if rider.node.is_visible_in_tree() \
				and rider.node.global_position.distance_squared_to(_bike_pos) <= DRAW_RANGE * DRAW_RANGE:
			nodes.append(rider.node)
	return nodes

func get_status() -> Dictionary:
	var active := _race != null
	return {
		"active": active,
		"nearby_rival_name": _nearby.nickname if _nearby != null else "",
		"nearby_distance_m": _nearby_distance,
		"rival_name": _race.rival.nickname if active else _result.get("rival_name", ""),
		"remaining_m": maxf(0.0, _race.length - _race.player) if active else 0.0,
		"lead_m": _race.player - _race.opponent if active else _result.get("lead_m", 0.0),
		"reward_usd": _result.get("reward_usd", 0),
		"finished": not _result.is_empty(),
		"won": _result.get("won", false),
		"notice": _notice,
		"finish_position": _gate.global_position if active else Vector3.ZERO,
	}

func _index_roads(source: Variant) -> void:
	if not source is Array:
		return
	for route: Dictionary in source:
		if route.get("dirt", false):
			continue
		var points: PackedVector3Array = route.points.duplicate()
		if points.size() < 2:
			continue
		var road := Road.new()
		road.closed = route.get("closed", false)
		if road.closed and not points[-1].is_equal_approx(points[0]):
			points.append(points[0])
		road.path = RoadPath.new(points)
		if road.path.length < (90.0 if road.closed else MIN_DISTANCE):
			continue
		road.width = route.get("width", 8.0)
		road.lane_width = route.get("lane_width", minf(road.width * .48, 3.8))
		road.median_width = route.get("median_width", 0.0)
		road.median_taper = route.get("median_taper", 30.0)
		for index: int in range(points.size() - 1):
			var minimum := (points[index].min(points[index + 1]) / CELL_SIZE).floor()
			var maximum := (points[index].max(points[index + 1]) / CELL_SIZE).floor()
			var first := Vector2i(int(minimum.x), int(minimum.z))
			var last := Vector2i(int(maximum.x), int(maximum.z))
			for x: int in range(first.x, last.x + 1):
				for z: int in range(first.y, last.y + 1):
					var cell := Vector2i(x, z)
					if not _cells.has(cell):
						_cells[cell] = []
					_cells[cell].append([road, index])

func _project_edge(road: Road, point: Vector3, index: int, low := -INF, high := INF) -> Vector2:
	var from := road.path.points[index]
	var to := road.path.points[index + 1]
	var flat := (to - from).slide(Vector3.UP)
	var ratio := (point - from).dot(flat) / maxf(.001, flat.length_squared())
	var span := road.path.meters[index + 1] - road.path.meters[index]
	var station := clampf(road.path.meters[index] + ratio * span,
		maxf(low, road.path.meters[index]), minf(high, road.path.meters[index + 1]))
	var projected := from.lerp(to, (station - road.path.meters[index]) / maxf(span, .001))
	return Vector2(station, projected.distance_squared_to(point))

func _project_window(road: Road, point: Vector3, center: float, radius: float) -> Vector2:
	var best := Vector2(center, INF)
	var low := center - radius
	var high := center + radius
	var lap := floori(center / road.path.length) if road.closed else 0
	for shift: int in range(lap - 1 if road.closed else 0, lap + 2 if road.closed else 1):
		var offset := shift * road.path.length
		var first := maxf(0.0, low - offset)
		var last := minf(road.path.length, high - offset)
		if first > last:
			continue
		for index: int in range(road.path.span(first), road.path.span(last) + 1):
			var projection := _project_edge(road, point, index, first, last)
			if projection.y < best.y:
				best = Vector2(projection.x + offset, projection.y)
	return best

func _stream(point: Vector3, forward: Vector3) -> void:
	var needs_spawn := false
	for rider: Rider in _riders:
		if rider.node.visible and (_race == null or rider != _race.rival) \
				and _world.to_local(rider.node.global_position).distance_squared_to(point) > STREAM_RANGE * STREAM_RANGE:
			rider.node.hide()
		needs_spawn = needs_spawn or not rider.node.visible
	if not needs_spawn:
		return
	var best: Road
	var station := 0.0
	var score := 100.0 * 100.0
	var cell := Vector2i(floori(point.x / CELL_SIZE), floori(point.z / CELL_SIZE))
	for x: int in range(cell.x - 2, cell.x + 3):
		for z: int in range(cell.y - 2, cell.y + 3):
			for entry: Array in _cells.get(Vector2i(x, z), []):
				var road: Road = entry[0]
				var projection := _project_edge(road, point, entry[1])
				if projection.y >= score:
					continue
				if not road.closed and maxf(projection.x, road.path.length - projection.x) < MIN_DISTANCE:
					continue
				best = road
				station = projection.x
				score = projection.y
	if best == null:
		return
	var heading := -1.0 if best.tangent(station).dot(forward) < 0.0 else 1.0
	for index: int in _riders.size():
		var rider := _riders[index]
		if rider.node.visible:
			continue
		var gap: float = SPAWN_GAPS[index] * heading
		if not best.closed and (station + gap < 8.0 or station + gap > best.path.length - 8.0):
			gap = -gap
		rider.road = best
		rider.station = best.station(station + gap)
		rider.direction = heading if index in [0, 1, 3] else -heading
		rider.across = rider.direction * best.lane(rider.station)
		rider.speed = rider.cruise
		_pose_rider(rider, 0.0)
		rider.node.reset_physics_interpolation()
		rider.node.show()

func _drive(rider: Rider, delta: float, speed_kph: float) -> void:
	var road := rider.road
	var target := rider.cruise
	var racing := _race != null and _race.rival == rider
	if racing:
		target = clampf(32.0 + clampf(speed_kph / 3.6 - 31.0, -8.0, 12.0) * .55 \
			+ (_race.player - _race.opponent) * .095, 21.0, 49.0)
		target *= 1.0 - .22 * smoothstep(.07, .47,
			road.tangent(rider.station).angle_to(road.tangent(rider.station + rider.direction * 18.0)))
		rider.lamp.material_override = _flash if _race.elapsed < .85 and fmod(_race.elapsed, .38) < .18 else _headlamp
	elif not road.closed:
		var to_edge := road.path.length - rider.station if rider.direction > 0.0 else rider.station
		if to_edge < 1.0:
			rider.direction = -rider.direction
		else:
			target = lerpf(3.0, target, smoothstep(0.0, 32.0, to_edge))
	rider.speed = move_toward(rider.speed, target, (5.4 if racing else 4.0) * delta)
	var travel := rider.speed * delta
	if racing and not road.closed:
		var to_edge := road.path.length - rider.station if rider.direction > 0.0 else rider.station
		travel = minf(travel, to_edge)
	if racing:
		_race.opponent += travel
	rider.station = road.station(rider.station + rider.direction * travel)
	rider.across = move_toward(rider.across, rider.direction * road.lane(rider.station), delta * 2.2)
	_pose_rider(rider, delta)

func _pose_rider(rider: Rider, delta: float) -> void:
	var road := rider.road
	var at := rider.station
	var axis := road.tangent(at)
	var forward := axis * rider.direction
	var center := road.sample(at)
	var point := center + axis.cross(Vector3.UP) * rider.across
	point.y = _world.height_at(point.x, point.z) + .045
	var wheelbase := axis * .73
	var grade := float(_world.height_at(point.x + wheelbase.x, point.z + wheelbase.z)) \
		- float(_world.height_at(point.x - wheelbase.x, point.z - wheelbase.z))
	var heading := forward + Vector3.UP * grade * rider.direction / 1.46
	var target := (_world.global_basis * Basis.looking_at(heading)).orthonormalized()
	var turn := forward.signed_angle_to(road.tangent(at + rider.direction * 11.0) * rider.direction, Vector3.UP)
	var lean := clampf(turn * rider.speed * .082, -MAX_LEAN, MAX_LEAN)
	var blend := 1.0 - exp(-8.0 * delta) if delta > 0.0 else 1.0
	rider.node.global_transform = Transform3D(rider.node.global_basis.orthonormalized().slerp(target, blend),
		_world.to_global(point))
	rider.frame.rotation.z = lerpf(rider.frame.rotation.z, lean, blend)

func _advance_race(delta: float, point: Vector3, rival_before: float) -> void:
	_race.elapsed += delta
	var road := _race.rival.road
	var before := _race.player
	var station := _race.start + _race.direction * before
	var projection := _project_window(road, point, station, 10.0 + delta * 110.0)
	var progress := (projection.x - _race.start) * _race.direction
	if projection.y <= pow(road.width * .5 + 2.5, 2) and absf(progress - before) <= 6.0 + delta * 100.0:
		_race.player = progress
	var player_crossed := _race.player >= _race.length - .001
	var rival_crossed := _race.opponent >= _race.length - .001
	if not player_crossed and not rival_crossed:
		return
	var won := player_crossed
	if player_crossed and rival_crossed:
		var player_over := (_race.player - _race.length) / maxf(.001, _race.player - before)
		var rival_over := (_race.opponent - _race.length) / maxf(.001, _race.opponent - rival_before)
		won = player_over >= rival_over
	var nickname := _race.rival.nickname
	_result = {"rival_name": nickname, "lead_m": _race.player - _race.opponent, "won": won,
		"reward_usd": 450 if won else 0}
	_set_notice("你率先冲线！建议奖金 $450" if won else "%s 率先冲线，下次再来！" % nickname)
	_clear_race()
	_play_signal()

func _clear_race() -> void:
	if _race != null:
		_race.rival.lamp.material_override = _headlamp
		_race = null
	if _gate != null:
		_gate.hide()

func _update_nearby(point: Vector3) -> void:
	_nearby = null
	_nearby_distance = INF
	for rider: Rider in _riders:
		if not rider.node.is_visible_in_tree():
			continue
		var distance := rider.node.global_position.distance_to(point)
		if distance < _nearby_distance and distance < DRAW_RANGE:
			_nearby_distance = distance
			_nearby = rider

func _set_notice(text: String) -> void:
	_notice = text
	_notice_left = 4.0 if not text.is_empty() else 0.0

func _build_rider(index: int) -> Rider:
	var rider := Rider.new()
	rider.nickname = RIDER_NAMES[index]
	rider.cruise = CRUISE[index]
	rider.phase = float(index)
	rider.node = Node3D.new()
	rider.node.name = "StreetRider%d" % index
	rider.node.set_meta("rival_name", rider.nickname)
	rider.node.hide()
	add_child(rider.node)
	rider.frame = Node3D.new()
	rider.frame.name = "LeanFrame"
	rider.node.add_child(rider.frame)
	for wheel_z: float in [-.73, .73]:
		var wheel := _part(rider.frame, _round_mesh, Vector3(0, .31, wheel_z), Vector3(.61, .125, .61), _rubber)
		wheel.rotate_z(PI * .5)
	var paint := _material(PAINTS[index])
	var shell_height := [.34, .28, .39, .32, .25][index] as float
	_part(rider.frame, _sphere, Vector3(0, .64, -.12), Vector3(.48, shell_height, 1.20), paint)
	_part(rider.frame, _box, Vector3(0, .66, .43), Vector3(.29, .13, .59), _rubber)
	var torso := _part(rider.frame, _sphere, Vector3(0, 1.05, .04), Vector3(.41, .57, .34), _suit)
	torso.rotation.x = -.38 - .08 * index
	_part(rider.frame, _sphere, Vector3(0, 1.35 - .022 * index, -.10), Vector3(.28, .30, .30), paint)
	_part(rider.frame, _box, Vector3(0, .93, -.36), Vector3(.59, .055, .05), _rubber)
	rider.lamp = _part(rider.frame, _sphere, Vector3(0, .73, -.73), Vector3(.24, .17, .15), _headlamp)
	_part(rider.frame, _box, Vector3(0, .69, .74), Vector3(.19, .076, .07), _taillamp)
	return rider

func _place_gate(road: Road, station: float, direction: float) -> void:
	if _gate == null:
		_gate = Node3D.new()
		_gate.name = "StreetDuelFinish"
		add_child(_gate)
		var beam := _material("#6ccfff", .85)
		beam.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		beam.albedo_color.a = .085
		beam.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		for side: float in [-1.0, 1.0]:
			var tint := _material("#47d8ff" if side < 0.0 else "#ffac49", 1.3)
			_part(_gate, _box, Vector3(side * .49, 1.9, 0), Vector3(.028, 3.8, .32), tint, 550.0)
			_part(_gate, _box, Vector3(side * .25, 3.9, 0), Vector3(.5, .22, .32), tint, 550.0)
			_part(_gate, _round_mesh, Vector3(side * .49, 7.4, 0), Vector3(.14, 15.0, 1.1), beam, 550.0)
	var at := road.sample(station)
	at.y = _world.height_at(at.x, at.z)
	var axes := Basis.looking_at(road.tangent(station) * direction).scaled_local(Vector3(road.width + 1.0, 1, 1))
	_gate.global_transform = _world.global_transform * Transform3D(axes, at)
	_gate.show()

func _material(tint: String, emission := 0.0) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(tint)
	material.roughness = .52
	material.emission_enabled = emission > 0.0
	material.emission = Color(tint)
	material.emission_energy_multiplier = emission
	return material

func _part(parent: Node3D, mesh: Mesh, at: Vector3, size: Vector3, finish: Material, draw_range := DRAW_RANGE) -> MeshInstance3D:
	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	visual.position = at
	visual.scale = size
	visual.material_override = finish
	visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	visual.visibility_range_end = draw_range
	parent.add_child(visual)
	return visual

func _play_signal() -> void:
	if not _sound_enabled or DisplayServer.get_name() == "headless":
		return
	if _signal == null:
		_signal = AudioStreamPlayer.new()
		add_child(_signal)
		var samples := PackedByteArray()
		var sample_count := 3528
		samples.resize(sample_count * 2)
		for index: int in sample_count:
			var time := index / 22050.0
			var tone := 710.0 if time < .068 else 940.0
			var envelope := smoothstep(0.0, .012, time) * (1.0 - smoothstep(.10, .16, time))
			samples.encode_s16(index * 2, roundi(sin(TAU * tone * time) * envelope * 6400.0))
		var stream := AudioStreamWAV.new()
		stream.format = AudioStreamWAV.FORMAT_16_BITS
		stream.mix_rate = 22050
		stream.data = samples
		_signal.stream = stream
	_signal.play()
