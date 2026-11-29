extends Control
const Events = preload("res://scripts/ride_events.gd")
const Tour = preload("res://scripts/coast_tour.gd")
const East = preload("res://scripts/east_routes.gd")
const SpeedTraps = preload("res://scripts/ride_speed_traps.gd")
const Town = preload("res://scripts/town_activities.gd")
const TownRoutes = preload("res://scripts/town_routes.gd")
const Navigation = preload("res://scripts/ride_navigation.gd")
const Weather = preload("res://scripts/ride_weather.gd")
const SkillChain = preload("res://scripts/ride_skill_chain.gd")
const Economy = preload("res://scripts/ride_economy.gd")
const NAV_COLOR := Color("#63dccb")
const PASSENGER_FONT_SIZES := [16, 14, 13]
const PASSENGER_PADDING := Vector2(18, 7)
const PEDALS_WIDTH := 334.0
const GAUGE_OFFSET := 280.0
const LOCAL_MAP_FRAME := Rect2(-82,-74,164,147)
const LOCAL_MAP_SCALE := .24
const ATLAS_ORIGIN := Vector2(1944.0, -12.0)
const ATLAS_SCALE := .0315
const ISLAND_SCALE := .112
const MAINLAND_ORIGIN := Vector2(1530.0,-38.0)
const MAINLAND_SCALE := .118
const EAST_ORIGIN := Vector2(3210.0,-24.0)
const EAST_SCALE := .061
const CIRCUIT_ORIGIN := Vector2(3174.0,255.0)
const CIRCUIT_SCALE := .235
const TOWN_ORIGIN := Vector2(223.0,-106.0)
const TOWN_SCALE := .42
enum MapView { ISLAND, OVERVIEW, MAINLAND, EAST, CIRCUIT, TOWN }
var bike_name: String = "STREET 650 · 街车"
var bike_kind: String = "street"
var bike_detail: String = ""
var ground_surface: String = "铺装路面"
var shift_hint: String = ""
var redline: float = 10500.0
var map_position: Vector2 = Vector2.ZERO
var map_yaw: float = 0.0
var region_text := "海岸环岛"
var wallet_text := ""
var clock_text := ""
var weather_mode := Weather.Mode.SUNNY
var weather_automatic := true
var night := false
var night_level: float = -1.0
var reward_ready := false
var reward_claimed := false
var traffic_limit := 0
var traffic_light := ""
var passenger_job: Dictionary = {}
var _passenger_text := PackedStringArray()
var _passenger_rows: Array[TextParagraph] = []
var _passenger_size := Vector2.ZERO
var _passenger_limit := -1.0
var career_card: PackedStringArray = []
var workshop_route_available := false
var _offer_button: Button
var _workshop_route_button: Button
var _career_text := PackedStringArray()
var _career_rows: Array[TextParagraph] = []
var bonus_lost := false
var _panel_finish := StyleBoxFlat.new()
var regional_map := false
var _monterey_map := false
var _monterey_land: Array[PackedVector2Array] = []
var _monterey_stations := PackedVector2Array()
var _local_land: Array[PackedVector2Array] = []
var _local_shore := PackedVector2Array()
var _map_roads: Array[Dictionary] = []
var _island_outline := PackedVector2Array()
var _atlas_island := PackedVector2Array()
var _atlas_mainland := PackedVector2Array()
var _mainland_outline := PackedVector2Array()
var _atlas_east := PackedVector2Array()
var _east_outline := PackedVector2Array()
var _map_river: Array[PackedVector2Array] = []
var _map_salt_pans: Array[Rect2] = []
var font: SystemFont
var speed: float = 0.0
var rpm: float = 1400.0
var gear: int = 1
var lean: float = 0.0
var brake_limited: bool = false
var stunt_pitch: float = 0.0
var stunt_slip: float = 0.0
var throttle: float = 0.0
var front: float = 0.0
var rear: float = 0.0
var distance_m: float = 0.0
var status: String = "RT 缓慢加油起步"
var device_text: String = "键盘驾驶"
var camera_text: String = "第一人称"
var stopped: bool = false
var notice: String = ""
var flow_text := ""
var flow_seconds := 0.0
var skill_chain: SkillChain
var buttons: HBoxContainer
var event_buttons: HBoxContainer
var event_cycle: Button
var event_action: Button
var trial_buttons: HBoxContainer
var ghost_button: Button
var ghost_enabled := true
var ghost_map_visible := false
var ghost_map_position := Vector2.ZERO
var ride_event: Node3D
var speed_traps: SpeedTraps
var event_position := Vector3.ZERO
var coast_tour: Tour
var town: Town
var navigation: Navigation
var tour_buttons: HBoxContainer
var reward_button: Button
var supply_buttons: HBoxContainer
var supply_option: Button
var _refresh_left := 0.0
var _navigation_lines := PackedVector2Array()
var _navigation_pin := Vector2.ZERO
var _navigation_revision := -1
var _navigation_view := -1
var _regional_paths: Array[Dictionary] = []
var _regional_cache_center := Vector2.INF
var _regional_cache_revision := -1
var _regional_lines: Array[PackedVector2Array] = []
var _regional_navigation := PackedVector2Array()
var _regional_destination := Vector2.INF

func _ready() -> void:
	_panel_finish.bg_color = Color(0.025, 0.035, 0.045, 0.67)
	_panel_finish.set_corner_radius_all(4)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	font = SystemFont.new()
	font.font_names = PackedStringArray(["Microsoft YaHei UI", "Microsoft YaHei", "Noto Sans CJK SC"])
	buttons = HBoxContainer.new()
	add_child(buttons)
	buttons.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	buttons.offset_right = -24
	buttons.offset_left = -24
	buttons.offset_top = 24
	buttons.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	buttons.add_theme_constant_override("separation", 6)

func add_action(text: String, action: Callable, row: HBoxContainer = null) -> Button:
	var button: Button = Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_override("font", font)
	button.add_theme_font_size_override("font_size", 15)
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.035, 0.075, 0.09, 0.85)
	style.set_corner_radius_all(6)
	style.content_margin_left = 10 if row == null else 14
	style.content_margin_right = style.content_margin_left
	style.content_margin_top = 10
	style.content_margin_bottom = 10
	button.add_theme_stylebox_override("normal", style)
	button.pressed.connect(action)
	(buttons if row == null else row).add_child(button)
	return button

func add_career_actions(switch_offer: Callable, route: Callable) -> void:
	_offer_button = add_action("↑ / F9  换单", switch_offer)
	_offer_button.reparent(self, false)
	_offer_button.hide()
	_workshop_route_button = add_action("F11  导航试车", route)
	_workshop_route_button.reparent(self, false)
	_workshop_route_button.hide()

func add_event_actions(cycle: Callable, activate: Callable, retry: Callable, toggle_ghost: Callable) -> void:
	event_buttons = HBoxContainer.new()
	event_buttons.position = Vector2(42, 247)
	event_buttons.add_theme_constant_override("separation", 8)
	add_child(event_buttons)
	event_cycle = add_action("十字键左右 / F4  切换", cycle.bind(1), event_buttons)
	event_action = add_action("A / F5  开始挑战", activate, event_buttons)
	trial_buttons = HBoxContainer.new()
	trial_buttons.position = Vector2(42, 286)
	trial_buttons.add_theme_constant_override("separation", 8)
	add_child(trial_buttons)
	add_action("↓ / F8  重跑", retry, trial_buttons)
	ghost_button = add_action("↑ / F9  影子：开", toggle_ghost, trial_buttons)

func add_tour_actions(next_stop: Callable, claim_reward: Callable) -> void:
	tour_buttons = HBoxContainer.new()
	tour_buttons.position = Vector2(42, 286)
	tour_buttons.add_theme_constant_override("separation", 8)
	add_child(tour_buttons)
	add_action("↑ / F9  换目的地", next_stop, tour_buttons)
	reward_button = add_action("↓ / F8  领奖金", claim_reward, tour_buttons)

func add_supply_actions(cycle_route: Callable) -> void:
	supply_buttons = HBoxContainer.new()
	supply_buttons.position = Vector2(42,286)
	supply_buttons.hide()
	add_child(supply_buttons)
	supply_option = add_action("↑ / F9  换路线",cycle_route,supply_buttons)

func set_monterey_map(routes: Array[Dictionary], land: Array[PackedVector2Array], terminals: Array[Dictionary]) -> void:
	_monterey_map = true
	_monterey_land = land
	_monterey_stations.clear()
	for station: Dictionary in terminals:
		_monterey_stations.append(Vector2(station.at.x, station.at.z))
	_regional_cache_center = Vector2.INF
	set_map(routes, PackedVector2Array(), PackedVector2Array(), PackedVector3Array(), [])

func set_map(routes: Array[Dictionary], mainland: PackedVector2Array, east_outline: PackedVector2Array,
		river: PackedVector3Array, salt_pans: Array[Rect2]) -> void:
	_map_roads.clear()
	_regional_paths.clear()
	for route: Dictionary in routes:
		var points: PackedVector3Array = route.points
		var atlas := PackedVector2Array()
		var island := PackedVector2Array()
		var mainland_path := PackedVector2Array()
		var east_path := PackedVector2Array()
		var town_path := PackedVector2Array()
		var map_line := PackedVector2Array()
		var bounds := Rect2(Vector2(points[0].x,points[0].z), Vector2.ZERO)
		var stride := maxi(1,points.size()/300)
		for index: int in range(0,points.size()+stride-1,stride):
			var p := points[mini(index,points.size()-1)]
			var position := Vector2(p.x,p.z)
			map_line.append(position)
			bounds = bounds.expand(position)
			atlas.append(_project(position,MapView.OVERVIEW))
			if p.x < 565:
				island.append(_project(position,MapView.ISLAND))
			if p.x > 850 and p.x < 2170:
				mainland_path.append(_project(position,MapView.MAINLAND))
			if p.x >= 1920:
				east_path.append(_project(position,MapView.EAST))
			if TownRoutes.DISTRICT.has_point(position):
				town_path.append(_project(position,MapView.TOWN))
		_map_roads.append({"paths":[island,atlas,mainland_path,east_path,PackedVector2Array(),town_path],
			"dirt":route.dirt,"id":route.id})
		_regional_paths.append({"points":map_line, "bounds":bounds.grow(1.0),
			"style":2 if route.dirt else (0 if float(route.width) >= 10.0 else 1)})
	if _monterey_map or routes.is_empty():
		return
	_island_outline.clear()
	_atlas_island.clear()
	var coast: PackedVector3Array = routes[0].points
	for index: int in range(0, coast.size()-1, 24):
		var point := coast[index]
		var shore := Vector2(point.x,point.z)*1.046
		_island_outline.append(_project(shore,MapView.ISLAND))
		_atlas_island.append(_project(shore,MapView.OVERVIEW))
	_atlas_mainland.clear()
	_mainland_outline.clear()
	for point: Vector2 in mainland:
		_atlas_mainland.append(_project(point,MapView.OVERVIEW))
		_mainland_outline.append(_project(point,MapView.MAINLAND))
	_atlas_east.clear()
	_east_outline.clear()
	for point: Vector2 in east_outline:
		_atlas_east.append(_project(point,MapView.OVERVIEW))
		_east_outline.append(_project(point,MapView.EAST))
	_map_river = [PackedVector2Array(),PackedVector2Array(),PackedVector2Array()]
	for point: Vector3 in river:
		var at := Vector2(point.x,point.z)
		_map_river[MapView.OVERVIEW].append(_project(at,MapView.OVERVIEW))
		_map_river[MapView.MAINLAND].append(_project(at,MapView.MAINLAND))
	_map_salt_pans.clear()
	for pan: Rect2 in salt_pans:
		_map_salt_pans.append(Rect2(_project(pan.position,MapView.MAINLAND),pan.size*MAINLAND_SCALE))

func _process(delta: float) -> void:
	flow_seconds = maxf(0.0, flow_seconds - delta)
	_refresh_left -= delta
	if _refresh_left > 0.0:
		return
	_refresh_left = maxf(0.0,_refresh_left)+1.0/30.0
	if ride_event != null and event_buttons != null:
		event_buttons.visible = not stopped
		event_cycle.disabled = ride_event.active
		event_action.text = "A / F5  退出" if ride_event.active else ("A / F5  再跑" if not ride_event.result.is_empty() else "A / F5  开始挑战")
		trial_buttons.visible = not stopped and (ride_event.is_time_trial() or ride_event.selection >= Events.EAST_FIRST)
		ghost_button.visible = ride_event.is_time_trial()
		ghost_button.text = "↑ / F9  影子：开" if ghost_enabled else "↑ / F9  影子：关"
		if supply_buttons != null:
			supply_buttons.visible = not stopped and ride_event.selection == Events.SUPPLY and not ride_event.active
			supply_option.text = "↑ / F9  选%s" % ("铺装线" if ride_event.supply_gravel else "碎石线")
		if tour_buttons != null:
			var showing_tour: bool = ride_event.is_tour()
			tour_buttons.visible = not stopped and showing_tour
			if showing_tour:
				event_action.text = "A / F5  关闭导航" if coast_tour.active else "A / F5  开始巡游"
				reward_button.disabled = not reward_ready
				reward_button.text = "奖金已领" if reward_claimed else "↓ / F8  领奖金"
		var site := town.nearest(event_position) if town != null and not ride_event.active else -1
		if site >= 0:
			event_action.text = "A / F5  "+town.action_text(site)
		if passenger_job.get("interact", false):
			event_action.text = "A / F5  载客互动"
		if _monterey_map:
			event_buttons.visible = not stopped and passenger_job.get("interact", false)
			event_cycle.visible = false
		if _hide_tour_panel():
			event_buttons.hide()
			tour_buttons.hide()
	if _offer_button != null:
		_offer_button.visible = not stopped and passenger_job.get("change_offer", false)
	if _workshop_route_button != null:
		_workshop_route_button.visible = not stopped and workshop_route_available and not career_card.is_empty()
	queue_redraw()

func panel(rect: Rect2) -> void:
	draw_style_box(_panel_finish, rect)

func words(at: Vector2, text: String, pixels: int, color: Color = Color("#f0f3ed")) -> void:
	draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, pixels, color)

func _draw() -> void:
	if font == null:
		return
	var w: float=size.x
	var h: float=size.y
	var muted: Color=Color("#a4b0b6")
	var white: Color=Color("#f2f3ef")
	var accent: Color=Color("#e7b073")
	panel(Rect2(24,24,370,78))
	words(Vector2(43,48),"MONTEREY RIDE  /  罐头厂街" if _monterey_map else "COAST RIDE  /  五城公路",13,muted)
	var name_width := font.get_string_size(bike_name, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x
	var name_size := clampi(floori(22.0 * 228.0 / maxf(228.0, name_width)), 15, 22)
	draw_string(font, Vector2(42,79), bike_name, HORIZONTAL_ALIGNMENT_LEFT, 229.0, name_size, white)
	_draw_weather(white, muted)
	if not notice.is_empty():
		var big_panel: bool = ride_event != null and (ride_event.is_time_trial() or ride_event.is_tour() \
			or ride_event.selection == Events.SUPPLY or ride_event.selection >= Events.EAST_FIRST)
		var notice_y := 337 if big_panel else 296
		panel(Rect2(24,notice_y,530,34))
		words(Vector2(42,notice_y+23),notice,15,white)
	if not _monterey_map and not _hide_tour_panel():
		if ride_event != null and ride_event.is_tour():
			_draw_tour(white, muted, accent)
		else:
			_draw_event(white, muted)
	var darkness := clampf(night_level, 0.0, 1.0) if night_level >= 0.0 else float(night)
	_draw_telemetry(Vector2(w,h),white.lerp(Color("#e3eae7"), darkness),
		muted.lerp(Color("#b8c7ca"), darkness),accent)
	_draw_map(w,white,muted,accent)
	_draw_road_status(w, h, white)
	if not stopped and flow_seconds > 0.0:
		_draw_flow(w, h)
	if not stopped and skill_chain != null:
		_draw_skill_chain(w, h)
	var passenger_frame := Rect2()
	if not passenger_job.is_empty() and not stopped:
		passenger_frame = _passenger_layout(w, h)
	if not career_card.is_empty() and not stopped:
		var career_frame := _career_layout(h, passenger_frame)
		panel(career_frame)
		var tint := Color("#ffb89a") if bonus_lost else Color("#85e6c8")
		var cursor := career_frame.position + PASSENGER_PADDING
		for index in _career_rows.size():
			var row := _career_rows[index]
			row.draw(get_canvas_item(), cursor, [tint, white, muted][index])
			cursor.y += ceilf(row.get_size().y) + 3.0
		if _workshop_route_button != null:
			_workshop_route_button.position = cursor
	if passenger_job.is_empty():
		_draw_town_prompts(w, h, white, muted)
	elif not stopped:
		panel(passenger_frame)
		var cursor := passenger_frame.position + PASSENGER_PADDING
		for index in _passenger_rows.size():
			var row := _passenger_rows[index]
			row.draw(get_canvas_item(), cursor, [NAV_COLOR, white, muted][index])
			cursor.y += ceilf(row.get_size().y) + 3.0
		if _offer_button != null:
			_offer_button.position = cursor
	if stopped:
		draw_rect(Rect2(Vector2.ZERO,size),Color(.01,.02,.03,.55))
		words(Vector2(w*.5-120,h*.5-20),"骑行已暂停",30,white)
		words(Vector2(w*.5-220,h*.5+20),"点击画面激活窗口，Start / Esc 继续",19,muted)

func show_flow(text: String) -> void:
	flow_text = text
	flow_seconds = 2.8

static func flow_bounds(w: float, h: float) -> Rect2:
	# 右侧导航、测速和停靠图最下沿为 469，仪表区从高度减 193 开始。
	if w < 960.0 or h < 735.0:
		return Rect2()
	return Rect2(w - 280.0, 480.0, 256.0, 40.0)

func _draw_flow(w: float, h: float) -> void:
	var frame := flow_bounds(w, h)
	if not frame.has_area():
		return
	# 0.15 秒利落淡入，尾部 0.65 秒柔和淡出，保持全显期高辨识度
	var opacity := smoothstep(0.0, .65, flow_seconds) * (1.0 - smoothstep(2.65, 2.8, flow_seconds))
	draw_rect(frame, Color(.034, .077, .081, opacity * .88))
	draw_rect(Rect2(frame.position, Vector2(3, frame.size.y)), Color(.94, .75, .41, opacity))
	draw_string(font, frame.position + Vector2(14, 25), flow_text, HORIZONTAL_ALIGNMENT_LEFT,
		frame.size.x - 28.0, 15, Color(.68, .96, .88, opacity))

static func skill_chain_bounds(w: float, h: float) -> Rect2:
	if w < 284.0 or h < 122.0:
		return Rect2()
	return Rect2(floorf(w * .5 - 142.0), 76.0, 284.0, 46.0)

func _draw_skill_chain(w: float, h: float) -> void:
	var active := skill_chain.total_points > 0
	if not active and skill_chain.receipt_seconds <= 0.0:
		return
	var frame := skill_chain_bounds(w, h)
	if not frame.has_area():
		return
	var opacity := 1.0 if active else smoothstep(0.0, .55, skill_chain.receipt_seconds)
	var interrupted := not active and skill_chain.interrupted
	var tint := Color(1.0, .77, .39, opacity) if active else Color(.43, .93, .85, opacity)
	if interrupted:
		tint = Color(1.0, .58, .48, opacity)
	draw_rect(frame, Color(.026, .055, .066, opacity * .90))
	draw_rect(frame.grow(-.5), Color(.62, .78, .80, opacity * .23), false)
	draw_rect(Rect2(frame.position, Vector2(4.0, frame.size.y)), tint)
	var label := skill_chain.action_text if active else skill_chain.receipt_text
	var score := ""
	if active:
		var multiplier := skill_chain.multiplier
		var factor := "%.1f" % multiplier if is_equal_approx(multiplier, snappedf(multiplier, .1)) else "%.2f" % multiplier
		score = "%s × %s" % [Economy.money(skill_chain.total_points), factor]
	elif not interrupted:
		score = Economy.money(skill_chain.receipt_points)
	var foreground := Color(.94, .98, .96, opacity)
	var score_width := font.get_string_size(score, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 17).x
	draw_string(font, frame.position + Vector2(14.0, 25.0), label, HORIZONTAL_ALIGNMENT_LEFT,
		maxf(0.0, frame.size.x - score_width - 38.0), 15, tint)
	words(Vector2(frame.end.x - 14.0 - score_width, frame.position.y + 25.0), score, 17, foreground)
	if active:
		var track := Rect2(frame.position + Vector2(14.0, 36.0), Vector2(frame.size.x - 28.0, 3.0))
		draw_rect(track, Color(.22, .36, .40, .85))
		track.size.x *= clampf(skill_chain.chain_timer / SkillChain.CHAIN_SECONDS, 0.0, 1.0)
		draw_rect(track, Color(.41, .89, .84))

func _passenger_layout(w: float, h: float) -> Rect2:
	var left := 24.0 + maxf(PEDALS_WIDTH, _wallet_width()) + 12.0
	var right := w - GAUGE_OFFSET - 12.0
	var limit := maxf(1.0, floorf(right - left - 2.0 * PASSENGER_PADDING.x))
	var texts := PackedStringArray([passenger_job.title, passenger_job.hint, passenger_job.get("detail", "")])
	if texts != _passenger_text or limit != _passenger_limit:
		_passenger_text = texts
		_passenger_limit = limit
		_passenger_rows.clear()
		_passenger_size = Vector2(minf(284.0, limit), 0)
		for index in texts.size():
			var row := TextParagraph.new()
			row.break_flags = TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND | TextServer.BREAK_ADAPTIVE
			row.add_string(texts[index], font, PASSENGER_FONT_SIZES[index])
			row.width = minf(limit, ceilf(row.get_size().x) + 1.0)
			_passenger_size.x = maxf(_passenger_size.x, row.width)
			_passenger_size.y += ceilf(row.get_size().y)
			_passenger_rows.append(row)
		_passenger_size += 2.0 * PASSENGER_PADDING + Vector2(0, 3 * (texts.size() - 1))
	var x := clampf(floorf((w - _passenger_size.x) * .5), left, right - _passenger_size.x)
	var extent := _passenger_size
	if _offer_button != null and passenger_job.get("change_offer", false):
		extent.y += _offer_button.get_combined_minimum_size().y + 3.0
	return Rect2(Vector2(x, h - 48.0 - extent.y), extent)

func _career_layout(h: float, passenger_frame: Rect2) -> Rect2:
	var width := 422.0
	if _career_text != career_card:
		_career_text = career_card.duplicate()
		_career_rows.clear()
		for index in career_card.size():
			var row := TextParagraph.new()
			row.break_flags = TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND | TextServer.BREAK_ADAPTIVE
			row.add_string(career_card[index], font, PASSENGER_FONT_SIZES[index])
			row.width = width - 2.0 * PASSENGER_PADDING.x
			_career_rows.append(row)
	var height := 2.0 * PASSENGER_PADDING.y + 3.0 * maxf(0, _career_rows.size() - 1)
	for row in _career_rows:
		height += ceilf(row.get_size().y)
	if _workshop_route_button != null and workshop_route_available:
		height += _workshop_route_button.get_combined_minimum_size().y + 3.0
	var frame := Rect2(24.0, h - 154.0 - height, width, height)
	if passenger_frame.has_area() and frame.grow(8.0).intersects(passenger_frame):
		frame.position.y = passenger_frame.position.y - height - 8.0
	return frame

func _hide_tour_panel() -> bool:
	return regional_map and ride_event != null and ride_event.is_tour() \
		and coast_tour != null and not coast_tour.active and not reward_ready

func _draw_map(w: float, white: Color, muted: Color, accent: Color) -> void:
	if _map_roads.is_empty():
		return
	if (regional_map or _monterey_map) and not ride_event.active:
		_draw_regional_map(w, white, muted)
		return
	var tour_view: bool = ride_event != null and ride_event.is_tour()
	var circuit_view: bool = ride_event != null and ride_event.active and ride_event.is_circuit()
	var area := _local_view(map_position.x)
	var view := area
	var custom_nav: bool = navigation != null and navigation.active() and (ride_event == null or not ride_event.active)
	var city_view: bool = TownRoutes.DISTRICT.has_point(map_position) and not ride_event.active \
		and (custom_nav or town.target >= 0 or not coast_tour.active)
	if circuit_view:
		view = MapView.CIRCUIT
	elif city_view:
		view = MapView.TOWN
	elif custom_nav:
		view = area
	elif tour_view:
		var destination: Vector3 = coast_tour.stops[coast_tour.target].access[-1]
		if (coast_tour.active and area != _local_view(destination.x)) or (area == MapView.ISLAND and not coast_tour.active):
			view = MapView.OVERVIEW
	elif ride_event != null:
		var event_start: Vector3 = ride_event.courses[ride_event.selection].points[0]
		if area != _local_view(event_start.x):
			view = MapView.OVERVIEW
	panel(Rect2(w-210,87,186,225))
	var center := Vector2(w-117,197)
	words(Vector2(w-195,111),region_text,14,white)
	words(Vector2(w-60,111),"N ↑",13,muted)
	draw_set_transform(center)
	draw_rect(Rect2(-84,-76,168,151),Color("#263a36") if circuit_view else Color("#203a45"))
	if city_view:
		draw_rect(Rect2(-84,-76,168,151),Color("#30463b"))
	if view in [MapView.ISLAND,MapView.OVERVIEW]:
		draw_colored_polygon(_atlas_island if view == MapView.OVERVIEW else _island_outline,Color("#546650"))
	if view in [MapView.OVERVIEW,MapView.MAINLAND]:
		draw_colored_polygon(_atlas_mainland if view == MapView.OVERVIEW else _mainland_outline,Color("#52674e"))
		if _map_river[view].size() > 1:
			draw_polyline(_map_river[view],Color("#6196a3"),2.1 if view == MapView.MAINLAND else 1.5,true)
		if view == MapView.MAINLAND:
			for pan: Rect2 in _map_salt_pans:
				draw_rect(pan,Color("#538a8c"))
	if view in [MapView.OVERVIEW,MapView.EAST]:
		draw_colored_polygon(_atlas_east if view == MapView.OVERVIEW else _east_outline,Color("#52674e"))
		var lake := PackedVector2Array()
		for sample: int in range(40):
			var angle := TAU*float(sample)/40.0
			lake.append(_project(East.LAKE+Vector2(cos(angle),sin(angle))*East.LAKE_RADII*.91,view))
		draw_colored_polygon(lake,Color("#316773"))
	if not circuit_view:
		for road: Dictionary in _map_roads:
			var points: PackedVector2Array = road.paths[view]
			if points.size() > 1:
				var tint := accent if road.dirt else Color("#b0beb8")
				if road.id == "crossing":
					tint = Color("#8dd8df")
				draw_polyline(points,tint,1.4,true)
	if city_view:
		draw_rect(Rect2(_project(TownRoutes.PAD.position, view), TownRoutes.PAD.size*TOWN_SCALE),
			Color("#91ccdc"), false, 1.1)
		if not custom_nav and town.target >= 0 and town.route.size() > 1:
			var local_path := PackedVector2Array()
			for point: Vector3 in town.route:
				local_path.append(_project(Vector2(point.x,point.z), view).clamp(Vector2(-82,-74),Vector2(82,73)))
			draw_polyline(local_path, Town.TASK, 2.7, true)
		for i: int in town.sites.size():
			var at: Vector3 = town.sites[i].at
			var pin := _project(Vector2(at.x,at.z), view)
			draw_circle(pin, 6.0 if i == town.target else 4.8, Color("#273734"))
			draw_circle(pin, 4.0 if i == town.target else 2.8, Town.TASK if i == town.target else Town.MARK)
	elif tour_view:
		if not custom_nav and coast_tour.active and coast_tour.route.size() > 1:
			var trail := PackedVector2Array()
			for point: Vector3 in coast_tour.route:
				trail.append(_project(Vector2(point.x,point.z),view))
			draw_polyline(trail, Color("#ffdb91"), 2.8, true)
		for i: int in range(coast_tour.stops.size()):
			var stop := coast_tour.stops[i]
			var at: Vector3 = stop.access[-1]
			if view != MapView.OVERVIEW and view != _local_view(at.x):
				continue
			var destination := _project(Vector2(at.x,at.z),view)
			var visited := coast_tour.stamps.has(stop.id)
			if visited:
				draw_circle(destination, 3.5, Color("#8de2bd"), true, -1.0, true)
			else:
				draw_circle(destination, 3.5, Color("#ffdb91"), false, 1.7, true)
			if coast_tour.active and i == coast_tour.target:
				draw_arc(destination, 6.5, 0.0, TAU, 20, Color("#ffdb91"), 1.6, true)
	elif ride_event != null and not custom_nav:
		var overlay := PackedVector2Array()
		var route_points: PackedVector3Array = ride_event.courses[ride_event.selection].points
		for point: Vector3 in route_points:
			overlay.append(_project(Vector2(point.x,point.z),view))
		if overlay.size() > 1:
			var route_color := Color("#7799a5") if circuit_view else Color("#55d6ff")
			draw_polyline(overlay,route_color,2.5 if ride_event.active else 1.8,true)
		if circuit_view:
			var line: Dictionary = ride_event.courses[ride_event.selection].gates[-1]
			var forward: Vector3 = line.forward
			var pin := overlay[0]
			var across := Vector2(forward.z,-forward.x)*6.0
			draw_line(pin-across,pin+across,white,2.5,true)
		if ride_event.is_stunt():
			var pad: Rect2 = Events.Stunts.PAD
			draw_rect(Rect2(_project(pad.position,view),pad.size*(ATLAS_SCALE if view == MapView.OVERVIEW else ISLAND_SCALE)),
				Color("#88dcff"),false,1.2)
		var target: Vector3 = ride_event.target() if ride_event.active else route_points[0]
		var target_pin := _project(Vector2(target.x,target.z),view)
		if circuit_view:
			draw_circle(target_pin,5.8,Color("#17272c"),true,-1.0,true)
		draw_circle(target_pin,4,Color("#55d6ff"))
		if not ride_event.active and ride_event.slowest_gate >= 0:
			var gate: Vector3 = ride_event.courses[ride_event.selection].gates[ride_event.slowest_gate].position
			draw_circle(_project(Vector2(gate.x,gate.z),view),4.0,Color("#ffc28b"))
	var show_speed_traps: bool = not city_view and speed_traps != null and (ride_event == null or not ride_event.active)
	if show_speed_traps:
		for site: Dictionary in speed_traps.locations:
			var at: Vector3 = site.gate.position
			var pin := _project(Vector2(at.x,at.z),view)
			if not Rect2(-80,-72,160,144).has_point(pin):
				continue
			var forward: Vector3 = site.gate.forward
			var arrow := Vector2(forward.x,forward.z)
			var side := arrow.orthogonal()
			draw_circle(pin,5.5,Color("#252139"))
			draw_colored_polygon(PackedVector2Array([pin+arrow*5.6, pin-arrow*3.2+side*3.8,
				pin-arrow*1.5, pin-arrow*3.2-side*3.8]), SpeedTraps.PIN_COLOR)
	if custom_nav:
		_draw_navigation_route(view)
	var marker := _project(map_position,view).clamp(Vector2(-82,-74),Vector2(82,72))
	if ghost_map_visible:
		draw_arc(_project(ghost_map_position,view),5.0,0,TAU,16,Color("#69ffe5"),1.7,true)
	draw_circle(marker,3.0,white)
	draw_line(marker,marker+Vector2(-sin(map_yaw),-cos(map_yaw))*10,white,2,true)
	draw_set_transform(Vector2.ZERO)
	var legend := "金色 未到  /  绿色 已盖章" if tour_view else "橙色 土路  /  白色 公路"
	if custom_nav:
		legend = "青线 导航  /  View 大地图"
	elif show_speed_traps:
		legend = "紫箭 测速 · 金点 路书" if tour_view else "紫箭 单向测速 · 橙色 土路"
	elif circuit_view:
		legend = "蓝点 下一门 · 白线 起终点"
	if city_view:
		legend = "金点 街区停靠 · 蓝框 练习场"
	words(Vector2(w-193,296),legend,12,muted)
	if custom_nav:
		_draw_navigation_prompt(w, white, muted)
	elif show_speed_traps:
		_draw_speed_target(w, white, muted)
	if ride_event != null and ride_event.active and ride_event.is_north_service() \
			and ride_event.service_loaded and ride_event.parking():
		_draw_berth(w, white, muted)

func _draw_regional_map(w: float, white: Color, muted: Color) -> void:
	panel(Rect2(w-210, 87, 186, 225))
	draw_string(font, Vector2(w-195,111), region_text, HORIZONTAL_ALIGNMENT_LEFT, 126, 14, white)
	words(Vector2(w-60,111), "N ↑", 13, muted)
	draw_set_transform(Vector2(w-117,197))
	draw_rect(LOCAL_MAP_FRAME.grow(2),Color("#25393b"))
	var center := map_position.snapped(Vector2(20.0,20.0))
	var revision := navigation.revision if navigation != null else -1
	if center != _regional_cache_center or revision != _regional_cache_revision:
		_regional_cache_center = center
		_regional_cache_revision = revision
		_regional_lines = [PackedVector2Array(), PackedVector2Array(), PackedVector2Array()]
		var area := Rect2(center+LOCAL_MAP_FRAME.position/LOCAL_MAP_SCALE,
			LOCAL_MAP_FRAME.size/LOCAL_MAP_SCALE)
		if _monterey_map:
			_cache_local_land(center)
		for road: Dictionary in _regional_paths:
			if not area.intersects(road.bounds):
				continue
			var geometry: PackedVector2Array = _regional_lines[road.style]
			var points: PackedVector2Array = road.points
			for index: int in range(1, points.size()):
				geometry.append_array(_clip_segment((points[index-1]-center)*LOCAL_MAP_SCALE,
					(points[index]-center)*LOCAL_MAP_SCALE, LOCAL_MAP_FRAME))
			_regional_lines[road.style] = geometry
		_regional_navigation.clear()
		_regional_destination = Vector2.INF
		if navigation != null and navigation.active():
			var route := navigation.route
			for index: int in range(1, route.size()):
				var a := Vector2(route[index-1].x,route[index-1].z)
				var b := Vector2(route[index].x,route[index].z)
				_regional_navigation.append_array(_clip_segment((a-center)*LOCAL_MAP_SCALE,
					(b-center)*LOCAL_MAP_SCALE, LOCAL_MAP_FRAME))
			var target: Vector3 = navigation.destination.at
			_regional_destination = (Vector2(target.x,target.z)-center)*LOCAL_MAP_SCALE
	if _monterey_map:
		draw_rect(LOCAL_MAP_FRAME, Color("#1c3d4b"))
		for land: PackedVector2Array in _local_land:
			draw_colored_polygon(land, Color("#3c5549"))
		if not _local_shore.is_empty():
			draw_multiline(_local_shore, Color("#77acaa"), 1.0, true)
	for index: int in _regional_lines.size():
		if not _regional_lines[index].is_empty():
			var tint: Color = [Color("#c9d9d6"), Color("#93adab"), Color("#c4a47f")][index]
			draw_multiline(_regional_lines[index], tint, 2.4 if index == 0 else 1.4, true)
	if not _regional_navigation.is_empty():
		draw_multiline(_regional_navigation, Color("#172f34"), 5.0, true)
		draw_multiline(_regional_navigation, NAV_COLOR, 2.8, true)
	if LOCAL_MAP_FRAME.has_point(_regional_destination):
		draw_circle(_regional_destination, 4.2, NAV_COLOR, true, -1.0, true)
	if _monterey_map:
		for station: Vector2 in _monterey_stations:
			var pin := (station-center)*LOCAL_MAP_SCALE
			if LOCAL_MAP_FRAME.grow(-5.0).has_point(pin):
				draw_circle(pin, 5.0, Color("#0b1620"))
				draw_arc(pin, 3.5, 0.0, TAU, 6, NAV_COLOR, 1.7, true)
				draw_circle(pin, 1.5, NAV_COLOR)
	var marker := (map_position-center)*LOCAL_MAP_SCALE
	draw_circle(marker,3.3,white)
	draw_line(marker,marker+Vector2(-sin(map_yaw),-cos(map_yaw))*10,white,2,true)
	draw_set_transform(Vector2.ZERO)
	words(Vector2(w-193,296), "青线 导航  /  View 大地图", 12, muted)
	if navigation != null and navigation.active():
		_draw_navigation_prompt(w, white, muted)

func _cache_local_land(center: Vector2) -> void:
	_local_land.clear()
	_local_shore.clear()
	var frame := PackedVector2Array([LOCAL_MAP_FRAME.position,
		Vector2(LOCAL_MAP_FRAME.end.x, LOCAL_MAP_FRAME.position.y), LOCAL_MAP_FRAME.end,
		Vector2(LOCAL_MAP_FRAME.position.x, LOCAL_MAP_FRAME.end.y)])
	for polygon: PackedVector2Array in _monterey_land:
		var projected := PackedVector2Array()
		for at: Vector2 in polygon:
			projected.append((at-center)*LOCAL_MAP_SCALE)
		_local_land.append_array(Geometry2D.intersect_polygons(projected, frame))
		for index in projected.size():
			_local_shore.append_array(_clip_segment(projected[index - 1], projected[index], LOCAL_MAP_FRAME))

func _draw_weather(white: Color, muted: Color) -> void:
	if clock_text.is_empty():
		return
	draw_line(Vector2(278, 37), Vector2(278, 89), Color(muted, .30), 1.0)
	words(Vector2(291,61), clock_text, 26, white)
	var icon := Vector2(299, 80)
	var tint := Color("#f5c88d")
	var condition: String = Weather.LABELS[weather_mode]
	match weather_mode:
		Weather.Mode.HEAVY_RAIN, Weather.Mode.LIGHT_RAIN:
			var heavy := weather_mode == Weather.Mode.HEAVY_RAIN
			tint = Color("#95c9f6") if heavy else Color("#b6e5f7")
			draw_arc(icon + Vector2(0, -4), 5.2, PI, TAU, 14, tint, 1.4, true)
			draw_line(icon + Vector2(-5.2,-4), icon + Vector2(5.2,-4), tint, 1.4, true)
			var drops := 4 if heavy else 2
			for index in drops:
				var offset := (float(index) - (drops - 1) * .5) * 3.5 + 1.0
				draw_line(icon + Vector2(offset, -0.8),
					icon + Vector2(offset - 2.0, 5.3 if heavy else 3.5), tint, 1.5, true)
		Weather.Mode.SNOW:
			tint = Color("#d1e7fc")
			for index: int in 3:
				var axis := Vector2.from_angle(PI * index / 3.0)
				draw_line(icon - axis * 6.0, icon + axis * 6.0, tint, 1.5, true)
		_:
			var dark := clampf(night_level, 0.0, 1.0) if night_level >= 0.0 else float(night)
			var moon := Color("#b9cbf1")
			if dark < 1.0:
				var sun_tint := Color(tint, 1.0 - dark)
				draw_arc(icon, 3.2, 0, TAU, 18, sun_tint, 1.4, true)
				for index: int in 8:
					var ray := Vector2.from_angle(TAU * index / 8.0)
					draw_line(icon + ray * 5.2, icon + ray * 7.7, sun_tint, 1.35, true)
			if dark > 0.0:
				var moon_tint := Color(moon, dark)
				draw_arc(icon, 5.8, .23, 4.57, 18, moon_tint, 1.5, true)
				draw_arc(icon + Vector2(3.8,-2.9), 5.3, 1.58, 3.58, 12, moon_tint, 1.5, true)
			tint = tint.lerp(moon, dark)
	words(Vector2(312, 85), condition, 15, tint)
	var label_width := font.get_string_size(condition, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
	words(Vector2(312 + maxf(26.0, label_width + 8.0), 85), "自动" if weather_automatic else "固定", 12, muted)

func _wallet_width() -> float:
	return maxf(90.0, font.get_string_size(wallet_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x + 28.0)

func _draw_road_status(w: float, h: float, white: Color) -> void:
	if not wallet_text.is_empty():
		panel(Rect2(24,h-141,_wallet_width(),36))
		words(Vector2(38,h-118),wallet_text,16,NAV_COLOR)
	if traffic_limit <= 0 and traffic_light.is_empty():
		return
	var origin := Vector2(w-GAUGE_OFFSET,h-193)
	panel(Rect2(origin,Vector2(256,42)))
	var status := "限速 %d km/h" % traffic_limit if traffic_limit > 0 else ""
	if speed > traffic_limit+5.0 and traffic_limit > 0:
		status += " · 超速"
	words(origin+Vector2(13,26), status, 13,
		Color("#ffc382") if traffic_limit > 0 and speed > traffic_limit+5.0 else white)
	if not traffic_light.is_empty():
		var light_tint := Color("#f78681") if "红" in traffic_light else (
			Color("#ffcc79") if "黄" in traffic_light else Color("#91e9b2"))
		words(origin+Vector2(148,26),traffic_light,13,light_tint)

func _draw_navigation_route(view: MapView) -> void:
	if navigation.route.size() < 2:
		return
	const FRAME := Rect2(-82,-74,164,147)
	if _navigation_revision != navigation.revision or _navigation_view != view:
		_navigation_revision = navigation.revision
		_navigation_view = view
		_navigation_lines.clear()
		var trail := navigation.route
		var current := _project(Vector2(trail[0].x,trail[0].z),view)
		for index: int in range(1,trail.size()):
			var next := _project(Vector2(trail[index].x,trail[index].z),view)
			_navigation_lines.append_array(_clip_segment(current,next,FRAME))
			current = next
		_navigation_pin = current
	if not _navigation_lines.is_empty():
		draw_multiline(_navigation_lines, Color("#182f32"), 5.2, true)
		draw_multiline(_navigation_lines, NAV_COLOR, 2.8, true)
	if FRAME.has_point(_navigation_pin):
		draw_circle(_navigation_pin,5.5,Color("#193137"),true,-1.0,true)
		draw_circle(_navigation_pin,3.8,NAV_COLOR,true,-1.0,true)

static func _clip_segment(from: Vector2, to: Vector2, frame: Rect2) -> PackedVector2Array:
	if frame.has_point(from) and frame.has_point(to):
		return PackedVector2Array([from,to])
	var span := to-from
	var first := 0.0
	var last := 1.0
	for axis: int in 2:
		if absf(span[axis]) < .0001:
			if from[axis] < frame.position[axis] or from[axis] > frame.end[axis]:
				return PackedVector2Array()
			continue
		var edge_a := (frame.position[axis]-from[axis])/span[axis]
		var edge_b := (frame.end[axis]-from[axis])/span[axis]
		first = maxf(first,minf(edge_a,edge_b))
		last = minf(last,maxf(edge_a,edge_b))
		if first > last:
			return PackedVector2Array()
	return PackedVector2Array([from+span*first,from+span*last])

func _draw_navigation_prompt(w: float, white: Color, muted: Color) -> void:
	var width := 289.0
	var x := w-24.0-width
	panel(Rect2(x,324,width,87))
	var header := "导航　" if navigation.trip_points.is_empty() else "%d / %d　" % [
		navigation.leg+1, navigation.trip_points.size()]
	var destination_title: String = "载客导航" if navigation.destination.get("requires_stop", false) and not passenger_job.is_empty() else header+navigation.destination.title
	draw_string(font,Vector2(x+14,347),destination_title,
		HORIZONTAL_ALIGNMENT_LEFT,width-28.0,14,muted)
	draw_string(font,Vector2(x+14,373),navigation.instruction,
		HORIZONTAL_ALIGNMENT_LEFT,width-28.0,18,white)
	words(Vector2(x+14,396),"剩余  "+Navigation.distance_text(navigation.remaining),13,NAV_COLOR)

func _draw_speed_target(w: float, white: Color, muted: Color) -> void:
	var site := speed_traps.nearby(map_position)
	if site.is_empty():
		return
	panel(Rect2(w-210,322,186,92))
	words(Vector2(w-195,347),site.title+" · 测速",15,SpeedTraps.PIN_COLOR)
	var goals: Vector3i = site.goals
	words(Vector2(w-195,371),"铜 %d / 银 %d / 金 %d" % [goals.x,goals.y,goals.z],13,white)
	var best := speed_traps.best_for(site,bike_kind)
	var tip := "本车型最佳 %d km/h" % best if best > 0 else "按紫箭方向骑过两根紫柱"
	words(Vector2(w-195,395),tip,12,muted)

func _draw_berth(w: float, white: Color, muted: Color) -> void:
	var frame: Transform3D = ride_event.berth_pose()
	var offset := frame.affine_inverse()*event_position
	if Vector2(offset.x, offset.z).length() > 15.0:
		return
	var blue := Color("#6cddff")
	var outline := Color("#85efd2") if ride_event.stop_hold > 0.0 else blue
	panel(Rect2(w-210, 322, 186, 147))
	words(Vector2(w-195, 345), "倒车泊位", 14, white)
	words(Vector2(w-87, 345), "出口 ↑", 12, muted)
	var center := Vector2(w-117, 421)
	var scale := 11.5
	var bay_size := Events.SERVICE_BAY_SIZE*scale
	draw_set_transform(center)
	draw_rect(Rect2(-81, -67, 162, 105), Color("#192c35"))
	var box := Rect2(-bay_size*.5, bay_size)
	draw_rect(box, Color(outline, .14))
	draw_rect(box, outline, false, 1.7)
	for x: float in [box.position.x, box.end.x]:
		for y: float in [-62.0,-51.0,-40.0]:
			draw_line(Vector2(x, y), Vector2(x, y+5.0), Color("#49646d"), 1.4, true)
	var nose := frame.basis.inverse()*Vector3(-sin(map_yaw), 0.0, -cos(map_yaw))
	var heading := Vector2(nose.x, nose.z)
	var marker := (Vector2(offset.x, offset.z)*scale).clamp(Vector2(-71, -57), Vector2(71, 28))
	var side := heading.orthogonal()*4.4
	draw_colored_polygon(PackedVector2Array([marker+heading*10.0, marker-heading*8.0+side,
		marker-heading*5.0, marker-heading*8.0-side]), white)
	draw_set_transform(Vector2.ZERO)

static func _project(at: Vector2, view: MapView) -> Vector2:
	match view:
		MapView.OVERVIEW:
			return (at-ATLAS_ORIGIN)*ATLAS_SCALE
		MapView.MAINLAND:
			return (at-MAINLAND_ORIGIN)*MAINLAND_SCALE
		MapView.EAST:
			return (at-EAST_ORIGIN)*EAST_SCALE
		MapView.CIRCUIT:
			return (at-CIRCUIT_ORIGIN)*CIRCUIT_SCALE
		MapView.TOWN:
			return (at-TOWN_ORIGIN)*TOWN_SCALE
	return at*ISLAND_SCALE

static func _local_view(x: float) -> MapView:
	if x >= 2110.0:
		return MapView.EAST
	if x >= 1088.0:
		return MapView.MAINLAND
	return MapView.OVERVIEW if x > 460.0 else MapView.ISLAND

func _draw_town_prompts(w: float, h: float, white: Color, muted: Color) -> void:
	if town == null or (ride_event != null and ride_event.active) or stopped:
		return
	var site := town.nearest(event_position)
	if town.target >= 0:
		panel(Rect2(24, 387, 372, 54))
		words(Vector2(42, 408), "街区送件 · 下一站", 13, Town.TASK)
		words(Vector2(42, 430), "%s   ·   %.1f 秒" % [town.sites[town.target].title, town.elapsed], 16, white)
	if site >= 0:
		panel(Rect2(w*.5-186, h-108, 372, 61))
		words(Vector2(w*.5-165, h-84), town.sites[site].title, 16, Town.MARK)
		var action := "A / F5   "+town.action_text(site) if speed < Town.PARK_SPEED else "在停车位内停稳"
		words(Vector2(w*.5-165, h-62), action, 16, white)
	elif TownRoutes.PAD.has_point(map_position):
		panel(Rect2(w*.5-223, h-85, 446, 38))
		words(Vector2(w*.5-204, h-60), "R3 翘头  ·  左杆斜下 + RT 起漂  ·  Y 看车身", 15, muted)

func _draw_telemetry(bounds: Vector2, white: Color, muted: Color, accent: Color) -> void:
	var origin := Vector2(bounds.x-GAUGE_OFFSET, bounds.y-143)
	panel(Rect2(origin, Vector2(256, 109)))
	words(origin+Vector2(15,34),"%03d" % roundi(speed),31,white)
	words(origin+Vector2(83,33),"km/h",12,muted)
	var gear_text := "R" if gear == -1 else ("N" if gear == 0 else str(gear))
	words(origin+Vector2(211,34),gear_text,32,accent)
	words(origin+Vector2(15,55),"%04d RPM" % roundi(rpm),14,white)
	var angle_text := "压弯 %d°" % roundi(absf(rad_to_deg(lean)))
	if stunt_pitch > 2.0:
		angle_text = "翘头 %d°" % roundi(stunt_pitch)
	elif stunt_slip > 2.0:
		angle_text = "滑移 %d°" % roundi(stunt_slip)
	words(origin+Vector2(155,55), angle_text, 12, muted)
	for i: int in range(28):
		var lit := rpm/redline > float(i)/28.0
		draw_rect(Rect2(origin+Vector2(15+i*8.0,64),Vector2(6,4)),
			(accent if i>22 else white) if lit else Color("#3c444b"))
	var status_text := "抓地辅助 · 制动力受限" if brake_limited else shift_hint
	words(origin+Vector2(15,86), status_text, 13, accent)
	words(origin+Vector2(15,102), ground_surface+"  /  %.1f km" % (distance_m/1000), 11, muted)

	panel(Rect2(24,bounds.y-94,PEDALS_WIDTH,60))
	var rows: Array = [["RT 油门",throttle],["LT 前刹",front],["左杆↓ 后刹",rear]]
	for i: int in range(rows.size()):
		var position := Vector2(38+i*107, bounds.y-70)
		var amount: float = rows[i][1]
		words(position,rows[i][0],12,muted)
		draw_rect(Rect2(position+Vector2(0,11),Vector2(84,3)), Color("#3c444b"))
		draw_rect(Rect2(position+Vector2(0,11),Vector2(84*amount,3)), white)
		words(position+Vector2(72,0),str(roundi(amount*100)),10,muted)
	words(Vector2(27,bounds.y-18),"左杆转向  ·  停稳按住 L3 / Z 倒车  ·  RB 升挡 / LB 降挡  ·  B 车库  ·  View 地图  ·  Y 视角  ·  Start 暂停",12,white)

func _draw_tour(white: Color, muted: Color, accent: Color) -> void:
	panel(Rect2(24,112,370,217))
	words(Vector2(42,143),"海岸路书",21,accent)
	words(Vector2(252,142),"%d / %d 个印章" % [coast_tour.stamps.size(), coast_tour.stops.size()],14,muted)
	if coast_tour.holding >= 0:
		words(Vector2(42,177),coast_tour.stops[coast_tour.holding].title+" · 保持停车",15,white)
		draw_rect(Rect2(42,194,316,4),Color("#3a4645"))
		draw_rect(Rect2(42,194,316*clampf(coast_tour.hold_seconds/Tour.STOP_SECONDS,0.0,1.0),4),accent)
	elif coast_tour.active:
		var stop := coast_tour.stops[coast_tour.target]
		var distance := coast_tour.remaining
		var length := "%.0f m" % distance if distance < 1000.0 else "%.1f km" % (distance/1000.0)
		words(Vector2(42,177),"%s  ·  %s" % [stop.title,length],17,white)
		words(Vector2(42,206),stop.clue if distance < 42.0 else "沿小地图的金色路线前往",14,muted)
	elif coast_tour.is_complete():
		words(Vector2(42,177),"岛上和大陆的印章已集齐",16,white)
		words(Vector2(42,206),"可以重新选一个地标继续骑",14,muted)
	else:
		words(Vector2(42,177),"大陆环线可通往云脊、镜湖和赤湾",16,white)
		words(Vector2(42,206),"集齐环岛五枚章可领取 $1,800",14,muted)
	if coast_tour.active or coast_tour.holding >= 0:
		words(Vector2(42,235),"在金色车位停稳约 1.4 秒盖章",13,accent)

func _draw_event(white: Color, muted: Color) -> void:
	if ride_event == null:
		return
	var blue := Color("#6cddff")
	var trial: bool = ride_event.is_time_trial()
	var circuit: bool = ride_event.is_circuit()
	var supply: bool = ride_event.selection == Events.SUPPLY
	var east: bool = ride_event.selection >= Events.EAST_FIRST
	panel(Rect2(24,112,370,217 if trial or supply or east else 176))
	words(Vector2(42,143),Events.EVENT_NAMES[ride_event.selection],21,blue)
	words(Vector2(329,141),"%d/%d" % [ride_event.selection+1,Events.EVENT_IDS.size()],12,muted)
	if not ride_event.active:
		var detail: String = ride_event.result if not ride_event.result.is_empty() else Events.EVENT_HINTS[ride_event.selection]
		words(Vector2(42,176),detail,15,white)
		var best: float = ride_event.best_for(bike_kind)
		if not ride_event.result_detail.is_empty():
			words(Vector2(42,204),ride_event.result_detail,14,muted)
		elif supply:
			var course: Dictionary = ride_event.courses[Events.SUPPLY]
			words(Vector2(42,204),"%s  ·  %.2f km" % [ride_event.supply_route_name(),course.length/1000.0],14,blue)
			words(Vector2(42,235),"碎石上超过 50 km/h 会伤货" if ride_event.supply_gravel else "沿海岸公路送达，路面平稳",14,muted)
		elif circuit:
			var lap_best: float = ride_event.best_lap_for(bike_kind)
			var course: Dictionary = ride_event.courses[ride_event.selection]
			var description := "%.2f km / 圈 · 共 %d 圈" % [course.length/1000.0, Events.CIRCUIT_LAPS]
			if best > 0.0 and lap_best > 0.0:
				description = "两圈最佳 %s  ·  单圈最佳 %s" % [Events.format_time(best), Events.format_time(lap_best)]
			words(Vector2(42,204),description,14,muted)
		elif best > 0.0:
			var formatted: String = ride_event.format_stunt(best) if ride_event.is_stunt() else Events.format_time(best)
			words(Vector2(42,204),"本车型最佳  "+formatted,14,muted)
		elif east:
			words(Vector2(42,204),"%.2f km  ·  起步开始计时" % (ride_event.courses[ride_event.selection].length/1000.0),14,muted)
		else:
			var prompt := "起步开始计时  ·  本车型暂无成绩"
			if ride_event.is_stunt():
				prompt = "Y / V 看车身动作"
			elif ride_event.is_north_service():
				prompt = "码头装货 → 碎石路 → 倒车入位"
			words(Vector2(42,204),prompt,14,muted)
		if (trial or circuit) and not ride_event.debrief.is_empty():
			words(Vector2(42,235),ride_event.debrief,14,blue)
		return
	if ride_event.is_stunt():
		words(Vector2(42,177),ride_event.stunt_instruction(),15,white)
		var score: String = ride_event.format_stunt(ride_event.stunt_score)
		var remaining: float = maxf(0.0, Events.Stunts.RUN_SECONDS-ride_event.elapsed)
		words(Vector2(42,211),"%s   ·   %d°   ·   %.1f 秒" % [score, roundi(ride_event.stunt_angle), remaining],17,blue)
		if ride_event.selection == Events.DRIFT:
			words(Vector2(42,236),"滑出后松后刹，回正方向可结算",13,muted)
		else:
			words(Vector2(42,236),"松开 R3 / G 或点后刹可落地",13,muted)
		return

	var target: Vector3 = ride_event.target()
	var offset := Vector2(target.x-event_position.x,target.z-event_position.z)
	var parking: bool = ride_event.parking()
	var instruction: String = ride_event.objective()
	var guide_origin := Vector2(59,179)
	var angle := wrapf(atan2(offset.x,-offset.y)+map_yaw,-PI,PI)
	var arrow := Vector2(sin(angle),-cos(angle))
	draw_circle(guide_origin,13,Color("#193a4a"))
	draw_colored_polygon(PackedVector2Array([guide_origin+arrow*10,guide_origin-arrow*6+arrow.orthogonal()*5,guide_origin-arrow*6-arrow.orthogonal()*5]),blue)
	words(Vector2(80,184),"%s  ·  %.0f m" % [instruction,offset.length()],15,white)
	var stats := "%s   +%.1f 秒" % [Events.format_time(ride_event.elapsed),ride_event.penalty]
	stats += "   货况 %d%%" % roundi(ride_event.cargo) if ride_event.is_delivery() else "   碰撞 %d 次" % ride_event.impact_count
	if ride_event.is_pace():
		stats = "%s   +%.1f 秒   达标 %d 门" % [Events.format_time(ride_event.elapsed),ride_event.penalty,ride_event.pace_hits]
	elif circuit:
		stats = "第 %d / %d 圈  ·  本圈 %s" % [ride_event.lap_times.size()+1,
			Events.CIRCUIT_LAPS, Events.format_time(ride_event.current_lap_time())]
	words(Vector2(42,214),stats,16,white)
	if ride_event.off_route:
		words(Vector2(42,237),"偏离路线 · 请回到蓝线",14,Color("#ffc28b"))
	elif ride_event.jolting:
		words(Vector2(42,237),"碎石路颠簸 · 收油护货",14,Color("#ffc28b"))
	elif parking and ride_event.stop_hold > 0.0:
		draw_rect(Rect2(42,228,315,4),Color("#254858"))
		draw_rect(Rect2(42,228,315*clampf(ride_event.stop_hold/ride_event.parking_seconds(),0,1),4),blue)
	elif parking and ride_event.is_north_service() and ride_event.service_loaded:
		words(Vector2(42,237),"车头朝出口 · 按住 L3 / Z 倒入",14,blue)
	elif ride_event.is_pace():
		var band: Vector2i = ride_event.speed_band()
		var goal := "过门 %d–%d km/h" % [band.x,band.y]
		if ride_event.pace_feedback_time > 0.0:
			goal += "  ·  " + ride_event.pace_feedback
		words(Vector2(42,237),goal,13,blue)
	elif trial or circuit:
		if ride_event.split_remaining > 0.0:
			var difference: float = ride_event.split_delta
			var comparison := "上圈" if circuit else "影子"
			if ride_event.comparison.has("splits"):
				comparison = "旧纪录"
			var split_text := "与%s持平" % comparison if absf(difference) < .005 else "比%s%s %.2f 秒" % [
				comparison,"快" if difference < 0.0 else "慢",absf(difference)]
			var tint := Color("#85efd2") if difference <= .005 else Color("#ffc28b")
			words(Vector2(42,237),"%d 号门  ·  %s" % [ride_event.gate_index, split_text],14,tint)
		elif circuit:
			var tip := "两处急弯 · 提前收油刹车"
			if not ride_event.lap_times.is_empty():
				tip = "上一圈 %s · 按顺序过蓝门" % Events.format_time(ride_event.lap_times[-1])
			words(Vector2(42,237),tip,14,muted)
		elif ride_event.reference == null:
			words(Vector2(42,237),"跑完全程 · 录下这一趟的影子",14,muted)
		elif not ride_event.moving:
			words(Vector2(42,237),"个人影子  %s  ·  起步同步" % Events.format_time(ride_event.reference.score),14,blue)
