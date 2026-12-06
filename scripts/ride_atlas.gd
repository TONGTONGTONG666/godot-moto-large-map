extends Control

var station_preview: Callable

const Chart = preload("res://scripts/atlas_cartography.gd")
const Nav = preload("res://scripts/ride_navigation.gd")
const Events = preload("res://scripts/ride_events.gd")
const Tour = preload("res://scripts/coast_tour.gd")
const Town = preload("res://scripts/town_activities.gd")
const SpeedTraps = preload("res://scripts/ride_speed_traps.gd")
const BACKGROUND := Color("#0c151e")
const PANEL := Color("#15232d")
const LINE := Color("#2b424a")
const ACCENT := Chart.ACCENT
const TEXT := Chart.TEXT
const MUTED := Chart.MUTED
const FRONTIER_CATEGORY := 6
const FILTERS := ["全部地点", "路书地标", "街区互动", "驾驶挑战", "测速点", "载客站", "边疆地点"]
const OVERVIEW_STOPS := ["town","south","north","ferry","ridge","south_bay","yun_lookout","mirror_pier","red_beacon"]
const RIDES := [
	{"title": "湾口晨骑", "tag": "街区 · 海岸公路", "ids": ["town", "bay", "south"]},
	{"title": "追风上山", "tag": "跨海大桥 · 碎石山路", "ids": ["ferry", "wind", "ridge"]},
	{"title": "云脊到外港", "tag": "高地 · 湖畔 · 渔港", "ids": ["yun_lookout", "mirror_pier", "red_yard"]},
]

signal requested_close
signal requested_route(target: Dictionary)
signal requested_fast_travel(target: Dictionary)
signal requested_trip(title: String, stops: Array[Dictionary])
signal requested_clear
signal requested_weather

var nav: Nav
var chart: Chart
var places: Array[Dictionary] = []
var candidate: Dictionary = {}
var filter_index := 0
var trip_index := -1
var feedback := ""
var weather_label := ""
var _by_id: Dictionary = {}
var _clip: Control
var _font := SystemFont.new()
var _dragging := false
var _base_guidance := PackedVector3Array()
var _left := Vector2.ZERO
var _right_y := 0.0
var _min_zoom := .18
var _refresh := 0.0
var _dirty := true
var _first_open := true
var _panel_bounds := Rect2()
var _buttons: Array[Dictionary] = []
var _tally: Array[int] = [0,0,0,0,0,0,0]
var _city_stations: Array[Dictionary] = []
var _city_index := -1
var _world: Node3D
var _tour: Tour

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_font.font_names = PackedStringArray(["Microsoft YaHei UI","Microsoft YaHei","Noto Sans CJK SC"])
	_clip = Control.new()
	_clip.clip_contents = true
	_clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_clip)
	chart = Chart.new()
	chart.font = _font
	chart.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_clip.add_child(chart)
	chart.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	resized.connect(_layout)
	get_window().focus_exited.connect(_clear_input)
	_layout()
	hide()

func setup(world: Node3D, tour: Tour, town: Town, events: Events, speed_traps: SpeedTraps,
		navigation: Nav, terminals: Array[Dictionary] = []) -> void:
	_world = world
	_tour = tour
	nav = navigation
	for stop: Dictionary in tour.stops:
		_add({"id": stop.id, "title": stop.title, "at": stop.access[-1], "road": stop.road,
			"access": stop.access, "category": 1, "hint": stop.clue,
			"minzoom": 0.0 if stop.id in OVERVIEW_STOPS else .29})
	for spot: Dictionary in town.sites:
		_add({"title": spot.title, "at": spot.at, "road": spot.road, "access": spot.access,
			"category": 2, "hint": "沿街道驶入停靠位，停车后按 A 互动。", "minzoom": .38})
	for index: int in events.courses.size():
		if index == Events.TOUR:
			continue
		var course: Dictionary = events.courses[index]
		var points: PackedVector3Array = course.points
		var forward := points[mini(2, points.size() - 1)] - points[0] if points.size() > 1 else Vector3.RIGHT
		_add({"title": Events.EVENT_NAMES[index], "at": points[0], "category": 3,
			"yaw": atan2(-forward.x, -forward.z), "hint": Events.EVENT_HINTS[index],
			"minzoom": .23, "event_index": index})
	for spot: Dictionary in speed_traps.locations:
		var forward: Vector3 = spot.gate.forward
		_add({"title": spot.title, "at": spot.gate.position, "category": 4,
			"yaw": atan2(-forward.x, -forward.z),
			"hint": "单向测速 · 铜 / 银 / 金  %d / %d / %d km/h" % [spot.goals.x, spot.goals.y, spot.goals.z],
			"minzoom": .26})
	for terminal: Dictionary in terminals:
		var place := terminal.duplicate()
		place.category = 5
		place.minzoom = 0.0
		place.hint = "骑进青色车位停稳后按 A / F5 接客。行程里程决定车费。"
		_add(place)
		if str(place.get("job_kind", "")) == "depot":
			_city_stations.append(place)
	if "is_monterey" in world:
		for landmark: Dictionary in world.landmarks:
			var place := landmark.duplicate()
			place.category = 1
			place.minzoom = 0.0
			_add(place)
	else:
		_add_frontier_places(world)

func _add_frontier_places(world: Node3D) -> void:
	for site: Dictionary in world.regional.landmarks:
		if not site.get("frontier", false) or _by_id.has(site.id):
			continue
		var place := site.duplicate()
		place.category = FRONTIER_CATEGORY
		place.minzoom = .20
		place.hint = "沿城市街道驶入地标泊位。"
		_add(place)
	for city: Dictionary in world.regional.cities.slice(world.regional.LEGACY_CITY_COUNT):
		var road := nav.road_map.road_index("%s_ave_2_1" % city.id)
		var at: Vector3 = city.center
		at.y = world.height_at(at.x, at.z)
		_add({"id": city.id, "title": city.title, "at": at, "road": road, "yaw": PI,
			"category": FRONTIER_CATEGORY, "minzoom": 0.0, "frontier": true, "hint": "城镇中心 · 主街"})
	var road := nav.road_map.road_index("us101_cape_south")
	var points: PackedVector3Array = world.routes[road].points
	var index := points.size() / 2
	var at := points[index]
	var forward := (points[index + 1] - points[index - 1]).slide(Vector3.UP).normalized()
	at += forward.cross(Vector3.UP) * 2.8
	at.y = world.height_at(at.x, at.z)
	_add({"id": "white_sands_coast", "title": "White Sands Coast", "at": at, "road": road,
		"yaw": atan2(-forward.x, -forward.z), "category": FRONTIER_CATEGORY, "minzoom": .15,
		"frontier": true, "hint": "极东海角 · 白沙海岸公路"})

func _add(place: Dictionary) -> void:
	places.append(place)
	_tally[place.category] += 1
	_tally[0] += 1
	if place.has("id"):
		_by_id[place.id] = place

func show_at(at: Vector3, yaw: float, tour_route: PackedVector3Array, axes: Vector3 = Vector3.ZERO) -> void:
	chart.rider = _flat(at)
	chart.yaw = yaw
	_left = Vector2(axes.x, axes.y)
	_right_y = axes.z
	_dragging = false
	trip_index = -1
	_city_index = -1
	feedback = ""
	show()
	_layout()
	if _first_open:
		_first_open = false
		chart.setup(_world)
		_layout()
		chart.center = chart.area.get_center()
		chart.zoom = _min_zoom
		chart.pointer = chart.screen(chart.rider).clamp(Vector2.ONE*24,chart.size-Vector2.ONE*24)
	elif not Rect2(Vector2.ZERO,chart.size).has_point(chart.pointer):
		chart.pointer = chart.size*.5
	for place: Dictionary in places:
		if place.category == 1 and not "is_monterey" in _world:
			place.visited = _tour.stamps.has(place.id)
	_base_guidance = tour_route
	_update_guidance()
	_filter()
	_update_candidate()

func _layout() -> void:
	var panel_width := clampf(size.x*.255, 255.0, 342.0)
	_panel_bounds = Rect2(size.x-panel_width-24.0,112.0,panel_width,maxf(356,size.y-224.0))
	_clip.position = Vector2(24,112)
	_clip.size = Vector2(maxf(100,_panel_bounds.position.x-40.0),_panel_bounds.size.y)
	_min_zoom = minf((_clip.size.x-50.0)/chart.area.size.x,(_clip.size.y-40.0)/chart.area.size.y)
	chart.zoom = maxf(_min_zoom,chart.zoom)
	chart.pointer = chart.pointer.clamp(Vector2.ONE*22, _clip.size-Vector2.ONE*22)
	_dirty = true
	_redraw()

func handle_input(event: InputEvent) -> void:
	if event is InputEventJoypadMotion:
		match event.axis:
			JOY_AXIS_LEFT_X: _left.x = event.axis_value
			JOY_AXIS_LEFT_Y: _left.y = event.axis_value
			JOY_AXIS_RIGHT_Y: _right_y = event.axis_value
	elif event is InputEventJoypadButton and event.pressed:
		match event.button_index:
			JOY_BUTTON_A: _confirm()
			JOY_BUTTON_B, JOY_BUTTON_BACK: requested_close.emit()
			JOY_BUTTON_START: requested_weather.emit()
			JOY_BUTTON_X: requested_clear.emit()
			JOY_BUTTON_Y: _recenter()
			JOY_BUTTON_RIGHT_STICK: _overview()
			JOY_BUTTON_LEFT_SHOULDER: _cycle_filter(-1)
			JOY_BUTTON_RIGHT_SHOULDER: _cycle_filter(1)
			JOY_BUTTON_DPAD_UP: _cycle_recommendation(-1)
			JOY_BUTTON_DPAD_DOWN: _cycle_recommendation(1)
	elif event is InputEventKey and event.pressed and not event.echo:
		var key: Key = event.physical_keycode if event.physical_keycode != KEY_NONE else event.keycode
		match key:
			KEY_M, KEY_ESCAPE, KEY_BACKSPACE: requested_close.emit()
			KEY_ENTER, KEY_KP_ENTER: _confirm()
			KEY_T: _fast_travel()
			KEY_X, KEY_DELETE: requested_clear.emit()
			KEY_Y, KEY_HOME: _recenter()
			KEY_O: _overview()
			KEY_Q: _cycle_filter(-1)
			KEY_E: _cycle_filter(1)
			KEY_PAGEUP: _cycle_recommendation(-1)
			KEY_PAGEDOWN: _cycle_recommendation(1)
			KEY_EQUAL, KEY_KP_ADD: _zoom(1.25)
			KEY_MINUS, KEY_KP_SUBTRACT: _zoom(.80)
			KEY_F2: requested_weather.emit()

func _process(delta: float) -> void:
	if not visible or not get_window().has_focus():
		return
	_advance_input(delta)

func _advance_input(delta: float) -> void:
	var direction := _left.limit_length()
	var keyboard := Vector2(
		float(Input.is_physical_key_pressed(KEY_RIGHT) or Input.is_physical_key_pressed(KEY_D)) -
		float(Input.is_physical_key_pressed(KEY_LEFT) or Input.is_physical_key_pressed(KEY_A)),
		float(Input.is_physical_key_pressed(KEY_DOWN) or Input.is_physical_key_pressed(KEY_S)) -
		float(Input.is_physical_key_pressed(KEY_UP) or Input.is_physical_key_pressed(KEY_W)))
	if direction.length() > .17 or keyboard != Vector2.ZERO:
		var strength := (maxf(0,direction.length()-.17)/.83)**1.25
		direction = (direction.normalized()*strength+keyboard).limit_length()
		_deselect_trip()
		var attempt := chart.pointer+direction*delta*620.0
		var inset := Vector2(72,60)
		var next := attempt.clamp(inset,chart.size-inset)
		# No jump when the cursor is near an edge and the stick moves inwards.
		var scroll := attempt-next
		if scroll.x*direction.x <= 0.0: next.x = attempt.x
		if scroll.y*direction.y <= 0.0: next.y = attempt.y
		scroll = attempt-next
		chart.pointer = next.clamp(Vector2.ONE*14,chart.size-Vector2.ONE*14)
		chart.center += scroll/chart.zoom
		_clamp_center()
		_dirty = true
	if absf(_right_y) > .19:
		_zoom(exp(-signf(_right_y)*((absf(_right_y)-.19)/.81)*delta*2.1))
	_refresh -= delta
	if _dirty and _refresh <= 0.0:
		_update_candidate()

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var local: Vector2 = event.position-_clip.position
		if _dragging:
			chart.center -= event.relative/chart.zoom
			_clamp_center()
			_dirty = true
		if Rect2(Vector2.ZERO,_clip.size).has_point(local):
			chart.pointer = local
			_deselect_trip()
			_dirty = true
	elif event is InputEventMouseButton:
		if event.button_index in [MOUSE_BUTTON_RIGHT,MOUSE_BUTTON_MIDDLE] and not event.pressed:
			_dragging = false
		if not event.pressed:
			return
		var local: Vector2 = event.position-_clip.position
		if Rect2(Vector2.ZERO,_clip.size).has_point(local):
			chart.pointer = local
			match event.button_index:
				MOUSE_BUTTON_WHEEL_UP: _zoom(1.20)
				MOUSE_BUTTON_WHEEL_DOWN: _zoom(1.0/1.20)
				MOUSE_BUTTON_LEFT:
					_deselect_trip()
					_update_candidate()
					if event.double_click:
						_confirm()
				MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE:
					_dragging = true
			_dirty = true
		elif event.button_index == MOUSE_BUTTON_LEFT:
			for button: Dictionary in _buttons:
				if button.bounds.has_point(event.position):
					button.action.call()
					break
	accept_event()

func _clear_input() -> void:
	_left = Vector2.ZERO
	_right_y = 0.0
	_dragging = false

func _zoom(factor: float) -> void:
	var anchored := chart.world_at(chart.pointer)
	chart.zoom = clampf(chart.zoom*factor,_min_zoom,3.15)
	chart.center += anchored-chart.world_at(chart.pointer)
	_clamp_center()
	_dirty = true

func _clamp_center() -> void:
	var padding := (_clip.size*.5-Vector2.ONE*54)/chart.zoom
	var allowed := Rect2(chart.area.position-padding, chart.area.size+padding*2.0)
	chart.center = chart.center.clamp(allowed.position, allowed.end)

func _recenter() -> void:
	chart.zoom = maxf(chart.zoom, .56)
	chart.center = chart.rider
	chart.pointer = chart.size*.5
	_deselect_trip()
	_update_candidate()

func _overview() -> void:
	_deselect_trip()
	chart.center = chart.area.get_center()
	chart.zoom = _min_zoom
	chart.pointer = chart.screen(chart.rider)
	_update_candidate()

func _filter() -> void:
	var filtered: Array[Dictionary] = []
	for place: Dictionary in places:
		if filter_index == 0 or place.category == filter_index:
			filtered.append(place)
	chart.filtered = filtered
	chart.show_filtered = filter_index != 0

func _cycle_filter(direction: int) -> void:
	filter_index = posmod(filter_index+direction,FILTERS.size())
	_city_index = -1
	_filter()
	_update_candidate()

func _cycle_recommendation(direction: int) -> void:
	if filter_index == 5 and not _city_stations.is_empty():
		var start := 0 if direction > 0 else _city_stations.size()-1
		_show_city_station(start if _city_index < 0 else posmod(_city_index+direction,_city_stations.size()))
	else:
		_cycle_trip(direction)

func _show_city_station(index: int) -> void:
	_city_index = index
	_deselect_trip()
	chart.zoom = maxf(chart.zoom,.38)
	chart.center = _flat(_city_stations[index].at)
	chart.pointer = chart.size*.5
	_update_candidate()

func _cycle_trip(direction: int) -> void:
	if "is_monterey" in _world:
		return
	var index := trip_index+direction
	if trip_index < 0:
		index = 0 if direction > 0 else RIDES.size()-1
	_select_trip(posmod(index,RIDES.size()))

func _select_trip(index: int) -> void:
	trip_index = index
	feedback = ""
	chart.waypoints = _trip_stops(index)
	chart.guidance = nav.preview_trip(chart.waypoints)
	chart.destination = {}
	if not chart.guidance.is_empty():
		var bounds := Rect2(_flat(chart.guidance[0]), Vector2.ZERO)
		for point: Vector3 in chart.guidance:
			bounds = bounds.expand(_flat(point))
		bounds = bounds.grow(85.0)
		chart.center = bounds.get_center()
		chart.zoom = clampf(minf((chart.size.x-38)/bounds.size.x, (chart.size.y-38)/bounds.size.y),_min_zoom,2.25)
		chart.pointer = chart.size*.5
	_update_candidate()

func _trip_stops(index: int) -> Array[Dictionary]:
	var resolved: Array[Dictionary] = []
	for id: String in RIDES[index].ids:
		if _by_id.has(id):
			resolved.append(_by_id[id])
	return resolved

func _deselect_trip() -> void:
	if trip_index >= 0:
		trip_index = -1
		_update_guidance()

func _update_guidance() -> void:
	chart.guidance = nav.route if nav.active() else _base_guidance
	chart.destination = nav.destination
	chart.waypoints = nav.trip_points

func _update_candidate() -> void:
	_dirty = false
	_refresh = 1.0/32.0
	if nav == null:
		return
	candidate = {}
	var distance := 25.0*25.0
	if trip_index < 0:
		for place: Dictionary in chart.filtered:
			if filter_index == 0 and chart.zoom < float(place.minzoom):
				continue
			var next := chart.pointer.distance_squared_to(chart.screen(_flat(place.at)))
			if next < distance:
				distance = next
				candidate = place
		if candidate.is_empty():
			var cursor := chart.world_at(chart.pointer)
			var snap := nav.road_map.snap(Vector3(cursor.x,0,cursor.y), -1, false, clampf(17.0/chart.zoom,10.0,72.0))
			if not snap.is_empty():
				var at: Vector3 = snap.point
				candidate = {"at": at, "snap": snap, "category": 0, "title": nav.road_map.road_name(snap.road),
					"hint": "海拔 %d m · %s" % [roundi(at.y),_world.surface_at(at)]}
	chart.selected = candidate
	_redraw()

func _confirm() -> void:
	_update_candidate()
	if trip_index >= 0:
		var trip: Dictionary = RIDES[trip_index]
		var stops := _trip_stops(trip_index)
		if stops.size() == trip.ids.size():
			requested_trip.emit(trip.title, stops)
	elif not candidate.is_empty():
		requested_route.emit(candidate)
	else:
		feedback = "把准星移到道路或地点上"
		_redraw()

func _fast_travel() -> void:
	_update_candidate()
	if trip_index < 0 and not candidate.is_empty():
		requested_fast_travel.emit(candidate)

func show_status(text: String) -> void:
	feedback = text
	_deselect_trip()
	_update_guidance()
	_redraw()

func _redraw() -> void:
	queue_redraw()
	if chart != null:
		chart.queue_redraw()

func _draw() -> void:
	if chart == null:
		return
	draw_rect(Rect2(Vector2.ZERO,size), BACKGROUND)
	_buttons.clear()
	_label(Vector2(25,57),"蒙特雷湾地图" if is_instance_valid(_world) and "is_monterey" in _world else "海岸公路地图",35,TEXT)
	_label(Vector2(27,85),"%d 个地点  ·  %d 座载客站" % [places.size(), _tally[5]],16,MUTED)
	var header_x := size.x-552.0
	_button(Rect2(header_x,42,35,36),"‹",func(): _cycle_filter(-1))
	_label(Vector2(header_x+49,66),"%s  %d" % [FILTERS[filter_index],_tally[filter_index]],16,TEXT)
	_button(Rect2(header_x+174,42,35,36),"›",func(): _cycle_filter(1))
	_button(Rect2(size.x-329,42,82,36),"全图",_overview)
	_button(Rect2(size.x-237,42,97,36),"回到车位",_recenter)
	_button(Rect2(size.x-129,42,105,36),"关闭地图",func(): requested_close.emit())
	draw_rect(Rect2(_clip.position-Vector2.ONE,_clip.size+Vector2.ONE*2), LINE,false,1.0)
	draw_rect(_panel_bounds,PANEL)
	draw_rect(_panel_bounds,LINE,false,1.0)
	var x := _panel_bounds.position.x+18.0
	var y := _panel_bounds.position.y
	var width := _panel_bounds.size.x-36.0
	var kind := "道路选点"
	var title := "选取目的地"
	var detail := "移动准星，选择路段、可停靠的地标或挑战起点。"
	if not candidate.is_empty():
		kind = FILTERS[candidate.category] if candidate.category > 0 else kind
		title = candidate.title
		detail = candidate.hint
		if candidate.category == 5 and station_preview.is_valid():
			detail = station_preview.call(candidate.id)
		if bool(candidate.get("visited",false)):
			kind += "  ·  已盖章"
	elif trip_index >= 0:
		var trip: Dictionary = RIDES[trip_index]
		kind = "多站骑行"
		title = trip.title
		var names := PackedStringArray()
		for id: String in trip.ids:
			if _by_id.has(id): names.append(_by_id[id].title)
		detail = " → ".join(names)
	_label(Vector2(x,y+36),kind,14,ACCENT)
	draw_string(_font,Vector2(x,y+68),title,HORIZONTAL_ALIGNMENT_LEFT,width,24,TEXT)
	_wrap(Vector2(x,y+94),detail,width,14,2)
	_button(Rect2(x,y+138,width,38),"A   %s" % ("开始骑行路线" if trip_index >= 0 else "导航到这里"),
		_confirm,not candidate.is_empty() or trip_index >= 0)
	var travel_enabled := trip_index < 0 and not candidate.is_empty()
	_button(Rect2(x,y+184,width,38),"T   快速旅行直达",_fast_travel,travel_enabled,false,travel_enabled)
	draw_line(Vector2(x,y+238),Vector2(x+width,y+238),LINE)
	if filter_index == 5 and not _city_stations.is_empty():
		_label(Vector2(x,y+263),"十字键 ↑↓ 快速查看载客站",16,TEXT)
		for index: int in _city_stations.size():
			var bounds := Rect2(x,y+276+35*index,width,30)
			_button(bounds,_city_stations[index].title,func(): _show_city_station(index),_city_index == index)
	elif not "is_monterey" in _world:
		_label(Vector2(x,y+263),"推荐骑行路线",17,TEXT)
		for index: int in RIDES.size():
			var bounds := Rect2(x,y+276+52*index,width,44)
			_button(bounds,RIDES[index].title,func(): _select_trip(index),trip_index == index, true)
			_label(bounds.position+Vector2(13,39),RIDES[index].tag,12,MUTED)
	var current := ""
	if not feedback.is_empty():
		current = feedback
	elif nav != null and nav.active():
		current = "导航中 · "+nav.destination.title
	elif nav != null and not nav.result.is_empty():
		current = nav.result
	if not current.is_empty() and _panel_bounds.size.y >= 514:
		_wrap(Vector2(x,y+472),current,width,14,2)
	if nav != null and nav.active() and _panel_bounds.size.y >= 554:
		_button(Rect2(x,y+514,width,34),"X   取消导航",func(): requested_clear.emit())
	var footer := size.y-84.0
	draw_rect(Rect2(24,footer,size.x-48,1),LINE)
	_label(Vector2(27,footer+29),"左摇杆 选点   右摇杆 ↑↓ 缩放   A 导航   B 返回   LB / RB 筛选   Y 回到车位   R3 全图   X 取消导航",15,TEXT)
	_label(Vector2(27,footer+54),"键鼠  ·  WASD / 方向键 选点   滚轮 缩放   按住右键 拖图   Enter 导航   T 快速旅行   M 返回   Q / E 筛选",13,MUTED)
	_label(Vector2(size.x-322,footer+74),"高速",13,Chart.HIGHWAY_INK)
	_label(Vector2(size.x-273,footer+74),"国道",13,Chart.ARTERIAL_INK)
	_label(Vector2(size.x-223,footer+74),"⬡ 载客站",13,Chart.COLORS[5])
	if not weather_label.is_empty():
		_button(Rect2(size.x-327,footer+21,300,37),
			"Start / F2   "+weather_label, func(): requested_weather.emit())

func _button(bounds: Rect2, title: String, action: Callable, highlighted: bool = false,
		two_lines: bool = false, enabled: bool = true) -> void:
	var color := Color("#20443f") if highlighted else Color("#1d313c")
	draw_rect(bounds,color)
	draw_rect(bounds, ACCENT if highlighted else LINE, false, 1.0)
	var tint := ACCENT if highlighted else (TEXT if enabled else MUTED)
	_label(bounds.position+Vector2(13,21 if two_lines else bounds.size.y*.5+6),title,14,tint)
	if enabled:
		_buttons.append({"bounds": bounds, "action": action})

func _label(at: Vector2, label: String, pixels: int, tint: Color) -> void:
	draw_string(_font,at,label,HORIZONTAL_ALIGNMENT_LEFT,-1,pixels,tint)

func _wrap(at: Vector2, text: String, width: float, pixels: int, max_lines: int) -> void:
	var paragraph := TextParagraph.new()
	paragraph.width = width
	paragraph.add_string(text,_font,pixels)
	var height := float(pixels+5)
	for line: int in mini(max_lines,paragraph.get_line_count()):
		paragraph.draw_line(get_canvas_item(),at+Vector2(0,height*line-pixels),line,MUTED)

static func _flat(point: Vector3) -> Vector2:
	return Vector2(point.x,point.z)
