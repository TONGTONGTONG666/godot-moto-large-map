extends RefCounted

const RouteMap = preload("res://scripts/coast_route_map.gd")
const SAVE_PATH := "user://coast-tour.cfg"
const STOP_SECONDS := 1.35
const REWARD_STAMPS := ["bay", "town", "forest", "south", "north"]

var stops: Array[Dictionary]
var stamps := {}
var active := false
var target := 0
var holding := -1
var hold_seconds := 0.0
var route := PackedVector3Array()
var remaining := 0.0
var save_path := ""
var _refresh := 0.0
var _markers_visible := true
var _routes := RouteMap.new()
var road_map: RouteMap:
	get: return _routes

func setup(world: Node3D, testing: bool) -> void:
	stops = world.landmarks.stops
	road_map.build(world.routes)
	if not testing:
		save_path = SAVE_PATH
		load_stamps()

func is_complete() -> bool:
	return stamps.size() == stops.size()

func reward_earned() -> bool:
	for id: String in REWARD_STAMPS:
		if not stamps.has(id):
			return false
	return true

func toggle(from: Vector3) -> void:
	active = not active
	if active:
		_choose_nearest(from)
		_update_route(from)
	else:
		route.clear()

func next_stop(from: Vector3) -> void:
	if not active:
		active = true
	for offset: int in range(1, stops.size()+1):
		var next := (target+offset)%stops.size()
		if is_complete() or not stamps.has(stops[next].id):
			target = next
			break
	_update_route(from)

func step(delta: float, position: Vector3, speed: float, grounded: bool, available: bool) -> int:
	if available != _markers_visible:
		_markers_visible = available
		for stop: Dictionary in stops:
			stop.bay.visible = available
	var current := -1
	if available and grounded and speed < 2.0:
		for index: int in range(stops.size()):
			var stop := stops[index]
			if stamps.has(stop.id):
				continue
			var bay: Node3D = stop.bay
			var local := bay.to_local(position)
			if absf(local.x) < 1.75 and absf(local.z) < 2.5 and absf(local.y) < 1.5:
				current = index
				break
	if current != holding or current < 0:
		hold_seconds = 0.0
		holding = current
	if current >= 0:
		hold_seconds += delta
		if hold_seconds >= STOP_SECONDS:
			stamps[stops[current].id] = true
			_save()
			clear_hold()
			if is_complete():
				active = false
				route.clear()
			elif active and target == current:
				_choose_nearest(position)
				_update_route(position)
			return current
	if available and active:
		_refresh -= delta
		if _refresh <= 0.0:
			_update_route(position)
	return -1

func clear_hold() -> void:
	holding = -1
	hold_seconds = 0.0
	_refresh = 0.0

func load_stamps() -> void:
	if save_path.is_empty():
		return
	var saved := ConfigFile.new()
	if saved.load(save_path) == OK:
		stamps.clear()
		for stop: Dictionary in stops:
			if saved.get_value("stamps", stop.id, false) == true:
				stamps[stop.id] = true

func _save() -> void:
	if save_path.is_empty():
		return
	var saved := ConfigFile.new()
	saved.load(save_path)
	for id: String in stamps:
		saved.set_value("stamps", id, true)
	var temporary := save_path+".%d.tmp" % OS.get_process_id()
	var error := saved.save(temporary)
	if error == OK:
		error = DirAccess.rename_absolute(temporary, save_path)
	if error != OK:
		push_warning("Could not save coastal tour: %s" % error_string(error))

func _choose_nearest(from: Vector3) -> void:
	var best := INF
	for index: int in range(stops.size()):
		var stop := stops[index]
		if stamps.has(stop.id) and not is_complete():
			continue
		var points := road_map.path(from, stop.road, stop.access)
		if points.is_empty():
			continue
		var distance := _distance(from, points)
		if distance < best:
			best = distance
			target = index

func _update_route(from: Vector3) -> void:
	var stop := stops[target]
	route = path_to(from, stop.road, stop.access)
	remaining = _distance(from, route)
	_refresh = .35

func path_to(from: Vector3, road: int, access: PackedVector3Array) -> PackedVector3Array:
	var goal := access[-1]
	if Vector2(from.x-goal.x, from.z-goal.z).length_squared() < 144.0:
		return PackedVector3Array([from, goal])
	return road_map.path(from, road, access)

static func _distance(from: Vector3, points: PackedVector3Array) -> float:
	var total := 0.0
	for point: Vector3 in points:
		total += Vector2(point.x-from.x, point.z-from.z).length()
		from = point
	return total
