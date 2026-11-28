extends Node3D

const Economy = preload("res://scripts/ride_economy.gd")
const Navigation = preload("res://scripts/ride_navigation.gd")
const PARK_KPH := 2.0
const PARK_RADIUS := 4.5
const STOP_HINT_RADIUS := 21.0
const SIGN_RADIUS := 125.0
const PASSENGER_MASS := 68.0
const MARK_COLOR := Color("#6eead0")
const SAFE_BONUS := .15
const CONTRACTS := ["standard", "comfort", "express", "all_weather"]
const CONTRACT_LABELS := {"standard":"标准载客", "comfort":"平稳专车", "express":"加急快送", "all_weather":"路况专享"}
const COMFORT_BRAKING := -6.0
const COMFORT_SLIP := deg_to_rad(23.0)

var terminals: Array[Dictionary] = []
var trip: Dictionary = {}
var _wallet: Economy
var _nav: Navigation
var _nearest: Dictionary = {}
var _offer: Dictionary = {}
var _cache_key := ""
var _marker: Node3D
var _label: Label3D
var _marker_id := ""
var _scan_left := 0.0
var _speeding_seconds := 0.0
var violation := ""
var receipt: Dictionary = {}
var weather_text := ""
var guide_stage := 0
var _selection := {}
var _elapsed := 0.0
var _had_impact := false
var _rough := ""
var _rough_seconds := 0.0
var _road_rate := 0
var _adapted := false
var _surface := Vector2.ZERO
var _night := false
var _adapted_tires := false
var _adapted_kind := false
var _loose := false
var _parking_id := ""
var _parking_approach := false
var _parking_dirty := false
var _parking_hold := 0.0

func offer_available(at: Vector3, speed: float, grounded: bool) -> bool:
	return trip.is_empty() and grounded and speed < PARK_KPH and not nearest_terminal(at, PARK_RADIUS).is_empty()

func cycle_offer(at: Vector3, speed: float = 0.0, grounded: bool = true) -> bool:
	if not offer_available(at, speed, grounded):
		return false
	var station := nearest_terminal(at, PARK_RADIUS)
	if _get_offer(station).is_empty():
		return false
	var index: int = _selection.get(station.id, 0)
	_selection[station.id] = (index + 1) % CONTRACTS.size()
	return true

func update_conditions(surface: Vector2, night: bool, profile: Dictionary, loose: bool = false) -> void:
	_surface = surface
	_night = night
	_loose = loose
	_adapted_tires = tire_adapted(profile)
	_adapted_kind = terrain_adapted(profile)

static func tire_adapted(profile: Dictionary) -> bool:
	return profile.get("tire_upgrade", 0) >= 1

static func terrain_adapted(profile: Dictionary) -> bool:
	return profile.get("kind", "") in ["adv", "dirt", "motard"]

func step_parking_feedback(delta: float, at: Vector3, speed: float, grounded: bool, clean: bool) -> bool:
	var target: Dictionary = _nearest if trip.is_empty() else trip.destination
	var nearby := not target.is_empty() and _within(at, target.at, 19.0)
	var station_id: String = target.id if nearby else ""
	if station_id != _parking_id:
		_parking_id = station_id
		_parking_approach = false
		_parking_dirty = false
		_parking_hold = 0.0
	if not nearby or _parking_hold >= .7:
		return false
	# 必须真实驶入泊位。原地出生、擦碰或急刹的进站过程不触发。
	_parking_dirty = _parking_dirty or not clean
	if _parking_dirty:
		return false
	_parking_approach = _parking_approach or (grounded and speed >= 6.0)
	if _parking_approach and grounded and speed < PARK_KPH and _within(at, target.at, PARK_RADIUS):
		_parking_hold += delta
	else:
		_parking_hold = 0.0
	return _parking_hold >= .7

func reset_parking_feedback() -> void:
	_parking_id = ""

func sample_comfort(delta: float, acceleration: float, slip: float) -> void:
	if trip.get("contract") != "comfort" or not _rough.is_empty():
		return
	var braking := acceleration <= COMFORT_BRAKING
	_rough_seconds = _rough_seconds + delta if braking or absf(slip) >= COMFORT_SLIP else 0.0
	if _rough_seconds >= .18:
		_rough = "急刹" if braking else "甩尾"

func _conditions(offer: Dictionary) -> Vector2i:
	var mountain: bool = offer.features.contains("山路多弯")
	var rate := 30 if _surface.y >= .12 else (25 if _surface.x >= .12 else (20 if _night or mountain else 0))
	var adapted := rate > 0 and (_adapted_tires or (_adapted_kind and (mountain or _loose or _surface.length_squared() >= .0144)))
	return Vector2i(rate, int(adapted))

func contract_status() -> String:
	match trip.get("contract", "standard"):
		"comfort":
			var reason := violation if not violation.is_empty() else _rough
			return "舒适小费 +25%" if reason.is_empty() else "舒适小费取消 · " + reason
		"express":
			var remaining := float(trip.time_limit) - _elapsed
			if _had_impact:
				return "急送奖取消 · 发生碰撞"
			return "剩余 %d 秒 · 急送 +35%%" % ceili(remaining) if remaining >= 0.0 else "已超时 · 急送奖取消"
		"all_weather":
			var text := "路况津贴 +%d%%" % _road_rate if _road_rate > 0 else "等待雨雪、夜间或山路"
			return text + " · 适配 +10%" if _adapted else text
	return "遵守信号与限速，平稳送达后结算"

func start_harbor_guide() -> void:
	if _wallet.trips_completed == 0:
		guide_stage = 1

func guide_shift(speed: float, gear: int) -> void:
	if guide_stage == 1 and speed > 2.0 and gear >= 2:
		guide_stage = 2

func station_preview(station_id: String) -> String:
	for station: Dictionary in terminals:
		if station.id == station_id:
			var offer := _get_offer(station)
			if not offer.is_empty():
				return "%s · %s · %s" % [offer.destination.title, offer.features, weather_text]
	return ""

var _allow_local_trips := false

func setup(locations: Array[Dictionary], wallet: Economy, navigation: Navigation, allow_local_trips := false) -> void:
	terminals = locations
	_wallet = wallet
	_nav = navigation
	_allow_local_trips = allow_local_trips
	if not terminals.is_empty():
		_build_marker()

func update(delta: float, at: Vector3, available: bool, speed: float, limit: int,
		impact: String, ran_light: bool) -> void:
	if not trip.is_empty() and violation.is_empty():
		_speeding_seconds = _speeding_seconds + delta if limit > 0 and speed > limit + 12.0 else 0.0
		if not impact.is_empty():
			violation = "发生碰撞"
		elif ran_light:
			violation = "闯红灯"
		elif _speeding_seconds >= 4.0:
			violation = "持续超速"
		if not violation.is_empty():
			_wallet.break_safe_streak()
	if not trip.is_empty() and available:
		_elapsed += delta
		_had_impact = _had_impact or not impact.is_empty()
		if trip.contract == "all_weather":
			var eligible := _conditions(trip)
			_road_rate = maxi(_road_rate, eligible.x)
			_adapted = _adapted or eligible.y > 0
	_scan_left -= delta
	if _scan_left > 0.0:
		return
	_scan_left = .16
	_nearest = nearest_terminal(at, SIGN_RADIUS) if available else {}
	var highlighted: Dictionary = trip.destination if not trip.is_empty() else _nearest
	if _marker == null:
		return
	_marker.visible = available and not highlighted.is_empty() \
		and _within(at, highlighted.at, SIGN_RADIUS, 28.0)
	if _marker.visible and _marker_id != highlighted.id:
		_marker_id = highlighted.id
		_marker.position = highlighted.at
		_marker.rotation.y = float(highlighted.get("yaw", 0.0))
		_marker.reset_physics_interpolation()
	if _marker.visible:
		var title := "下客点" if not trip.is_empty() else "载客站"
		if _label.text != title:
			_label.text = title

func nearest_terminal(at: Vector3, radius: float = STOP_HINT_RADIUS) -> Dictionary:
	var best: Dictionary = {}
	for terminal: Dictionary in terminals:
		if _within(at, terminal.at, radius):
			best = terminal
			radius = Vector2(at.x-terminal.at.x, at.z-terminal.at.z).length()
	return best

func has_station_prompt(at: Vector3) -> bool:
	return not _nearest.is_empty() and _within(at, _nearest.at, STOP_HINT_RADIUS)

func prompt(at: Vector3, speed: float, grounded: bool = true) -> Dictionary:
	if not trip.is_empty():
		var dest: Dictionary = trip.destination
		var arriving := _within(at, dest.at, STOP_HINT_RADIUS)
		var route_hint := "沿青线前往下客点" if guide_stage == 3 else "沿导航前往下客点"
		return {"title": "送往 %s" % _destination_name(dest),
			"hint": (_park_hint(at, dest, speed, "A / F5  送达结算") if arriving \
			else (route_hint if _nav.destination.get("id") == dest.id else "A / F5  恢复载客导航")),
			"detail": "%s · %s · 预计 $%s" % [trip.features, weather_text, Economy.money(_fare())],
			"interact": arriving or _nav.destination.get("id") != dest.id}
	if not has_station_prompt(at):
		return {}
	var offer := _get_offer(_nearest)
	if offer.is_empty():
		return {}
	var location: Dictionary = offer.destination
	var contract := _contract_for(_nearest)
	var change := grounded and speed < PARK_KPH and _within(at, _nearest.at, PARK_RADIUS)
	var description := "安全驾驶 +15%"
	match contract:
		"comfort": description = "平稳且无违章 +25%"
		"express": description = "%d 秒内零碰撞 +35%%" % int(offer.time_limit)
		"all_weather":
			var eligible := _conditions(offer)
			description = "路况 +%d%% · 适配 +%d%%" % [eligible.x, eligible.y * 10] if eligible.x > 0 else "符合路况 +20%～30% · 适配 +10%"
	return {"title": "%s → %s   基础 $%s" % [_nearest.get("short", _nearest.title),
		location.get("short", location.title), Economy.money(offer.pay)],
		"hint": "%s · %s%s" % [_park_hint(at, _nearest, speed, "A / F5 接客"),
			Navigation.distance_text(offer.metres), " · ↑ / F9 换单" if change else ""],
		"detail": "%s · %s\n%s · %s" % [CONTRACT_LABELS[contract], description, offer.features, weather_text],
		"interact": true, "change_offer":change}

func interact(at: Vector3, speed: float, grounded: bool) -> String:
	if not trip.is_empty():
		var target: Dictionary = trip.destination
		if _within(at, target.at, STOP_HINT_RADIUS):
			if not grounded or speed >= PARK_KPH or not _within(at, target.at, PARK_RADIUS):
				return "减速后驶入青色下客区，停稳再结算"
			var payout := _payout()
			if not _wallet.finish_passenger_trip(trip.sequence, payout.total, violation.is_empty()):
				return "未能保存车费，订单已保留"
			receipt = payout
			guide_stage = 0
			_clear_trip()
			return "载客完成 · 共到账 $%s" % Economy.money(receipt.total)
		if _nav.destination.get("id") != target.id:
			return "已恢复载客导航" if _nav.start(at, target) else "请先驶回道路再恢复导航"
		return ""
	var terminal := nearest_terminal(at)
	if terminal.is_empty():
		return ""
	if not grounded or speed >= PARK_KPH or not _within(at, terminal.at, PARK_RADIUS):
		return "驶入青色接客区停稳，再按 A / F5"
	var offer := _get_offer(terminal)
	if offer.is_empty() or not _nav.start(at, offer.destination):
		return "暂时没有可走的接单路线"
	trip = offer.duplicate()
	trip.contract = _contract_for(terminal)
	_selection.erase(terminal.id)
	_elapsed = 0.0
	_had_impact = false
	_rough = ""
	_rough_seconds = 0.0
	_road_rate = 0
	_adapted = false
	if trip.contract == "all_weather":
		var eligible := _conditions(trip)
		_road_rate = eligible.x
		_adapted = eligible.y > 0
	_speeding_seconds = 0.0
	violation = ""
	receipt = {}
	if guide_stage > 0:
		guide_stage = 3
	_scan_left = 0.0
	return "乘客已上车 · %s · $%s" % [trip.destination.title, Economy.money(trip.pay)]

func cancel() -> void:
	if not trip.is_empty() and not violation.is_empty():
		_wallet.break_safe_streak()
	_clear_trip()

func _clear_trip() -> void:
	if not trip.is_empty() and _nav.destination.get("id") == trip.destination.id:
		_nav.clear()
	trip = {}
	if guide_stage == 3:
		guide_stage = 2
	_scan_left = 0.0

func _fare() -> int:
	return _payout().total

func _payout() -> Dictionary:
	var base := int(trip.pay)
	var safe := violation.is_empty()
	var streak := _wallet.safe_streak + 1 if safe else 0
	var bonus := roundi(base * SAFE_BONUS) if safe else 0
	var streak_bonus := roundi(base * clampi(streak - 1, 0, 4) * .05)
	var contract_bonus := 0
	var adaptation := 0
	match trip.contract:
		"comfort":
			if safe and _rough.is_empty():
				contract_bonus = roundi(base * .25)
		"express":
			if not _had_impact and _elapsed <= trip.time_limit:
				contract_bonus = roundi(base * .35)
		"all_weather":
			contract_bonus = roundi(base * _road_rate * .01)
			adaptation = roundi(base * .10) if _adapted else 0
	return {"base":base, "bonus":bonus, "contract_bonus":contract_bonus, "adaptation":adaptation, "streak_bonus":streak_bonus,
		"streak":streak, "contract":trip.contract, "total":base + bonus + contract_bonus + adaptation + streak_bonus,
		"metres":trip.metres, "reason":violation}

func _contract_for(source: Dictionary) -> String:
	return CONTRACTS[int(_selection.get(source.id, 0))]

func _get_offer(source: Dictionary) -> Dictionary:
	if terminals.size() <= 1:
		return {}
	var key := "%s/%d" % [source.id, _wallet.trips_completed]
	if key == _cache_key:
		return _offer
	_cache_key = key
	_offer = {}
	var departure := terminals.find(source)
	for attempt: int in range(terminals.size()-1):
		var offset := 1+posmod(_wallet.trips_completed+attempt, terminals.size()-1)
		var target := terminals[(departure+offset)%terminals.size()].duplicate()
		if not _allow_local_trips and target.get("city_id") == source.get("city_id"):
			continue
		target.requires_stop = true
		var pairing: Array[Dictionary] = [source, target]
		var route := _nav.preview_trip(pairing)
		var metres := 0.0
		for index: int in range(1, route.size()):
			metres += route[index-1].distance_to(route[index])
		if metres < 100.0:
			continue
		_offer = {"source": source, "destination": target, "metres": metres, "features": _features(route),
			"sequence": _wallet.trips_completed, "pay": 100+roundi(metres*.061/10.0)*10}
		# 以城市混合路网平均时速估算，另给停车时间和 15% 路程余量。
		var pace := 36.0 if not _offer.features.contains("高速长途") else 48.0
		_offer.time_limit = ceili(metres * 3.6 / pace * 1.15 + 18.0)
		break
	return _offer

func _features(route: PackedVector3Array) -> String:
	var highway := false
	var ascent := 0.0
	var hillside_bends := 0
	var previous := Vector3.ZERO
	for index in range(1, route.size()):
		var span := route[index] - route[index-1]
		ascent += absf(span.y)
		var direction := span.slide(Vector3.UP).normalized()
		if absf(span.y) > .04 * span.length() and not previous.is_zero_approx() and direction.dot(previous) < .986:
			hillside_bends += 1
		previous = direction
		if not highway and index % 6 == 1:
			var edge := _nav.road_map.snap(route[index], -1, true, 10.0)
			highway = not edge.is_empty() and _nav.road_map.road_name(edge.road).contains("I-86")
	var tags := PackedStringArray(["城内街网"])
	if highway:
		tags.append("高速长途")
	if ascent > 65.0 and hillside_bends >= 3:
		tags.append("山路多弯")
	return " / ".join(tags)

func _park_hint(at: Vector3, spot: Dictionary, speed: float, action: String) -> String:
	return action if _within(at, spot.at, PARK_RADIUS) and speed < PARK_KPH else "进青色车位停稳"

func _destination_name(dest: Dictionary) -> String:
	return str(dest.city_id).capitalize() + " · " + str(dest.get("short",dest.title))

static func _within(a: Vector3, b: Vector3, radius: float, vertical: float = 3.5) -> bool:
	return absf(a.y-b.y) <= vertical and Vector2(a.x-b.x, a.z-b.z).length_squared() <= radius*radius

func _build_marker() -> void:
	_marker = Node3D.new()
	add_child(_marker)
	_marker.hide()
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = MARK_COLOR
	var bracket := BoxMesh.new()
	bracket.size = Vector3(.55, .015, .075)
	for x: float in [-1.38, 1.38]:
		for z: float in [-2.38, 2.38]:
			var horizontal := MeshInstance3D.new()
			horizontal.mesh = bracket
			horizontal.material_override = material
			horizontal.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			horizontal.position = Vector3(x-signf(x)*.23, .036, z)
			_marker.add_child(horizontal)
			var vertical := horizontal.duplicate() as MeshInstance3D
			vertical.position = Vector3(x, .036, z-signf(z)*.23)
			vertical.rotation.y = PI*.5
			_marker.add_child(vertical)
	_label = Label3D.new()
	var font := SystemFont.new()
	font.font_names = PackedStringArray(["Microsoft YaHei UI", "Microsoft YaHei", "Noto Sans CJK SC"])
	_label.font = font
	_label.font_size = 52
	_label.pixel_size = .0105
	_label.modulate = MARK_COLOR
	_label.outline_modulate = Color("#142f2e")
	_label.outline_size = 10
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.position = Vector3(0, 2.75, 0)
	_marker.add_child(_label)
