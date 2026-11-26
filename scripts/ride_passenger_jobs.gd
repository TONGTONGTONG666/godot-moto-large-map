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

func setup(locations: Array[Dictionary], wallet: Economy, navigation: Navigation) -> void:
	terminals = locations
	_wallet = wallet
	_nav = navigation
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

func prompt(at: Vector3, speed: float) -> Dictionary:
	if not trip.is_empty():
		var dest: Dictionary = trip.destination
		var arriving := _within(at, dest.at, STOP_HINT_RADIUS)
		var fee := _fare()
		return {"title": "送往 %s · $%s" % [_destination_name(dest), Economy.money(fee)],
			"hint": (_park_hint(at, dest, speed, "A / F5  送达结算") if arriving \
			else ("沿导航前往下客点" if _nav.destination.get("id") == dest.id else "A / F5  恢复载客导航")),
			"detail": trip.features + " · " + weather_text,
			"interact": arriving or _nav.destination.get("id") != dest.id}
	if _nearest.is_empty() or not _within(at, _nearest.at, STOP_HINT_RADIUS):
		return {}
	var offer := _get_offer(_nearest)
	if offer.is_empty():
		return {}
	var location: Dictionary = offer.destination
	return {"title": "%s → %s   基础 $%s" % [_nearest.get("short", _nearest.title),
		location.get("short", location.title), Economy.money(offer.pay)],
		"hint": "%s  ·  %s" % [_park_hint(at, _nearest, speed, "A / F5  接客"),
			Navigation.distance_text(offer.metres)], "detail": offer.features + " · " + weather_text, "interact": true}

func interact(at: Vector3, speed: float, grounded: bool) -> String:
	if not trip.is_empty():
		var target: Dictionary = trip.destination
		if _within(at, target.at, STOP_HINT_RADIUS):
			if not grounded or speed >= PARK_KPH or not _within(at, target.at, PARK_RADIUS):
				return "减速后驶入青色下客区，停稳再结算"
			var fee := _fare()
			if not _wallet.finish_trip(trip.sequence, fee):
				return "未能保存车费，订单已保留"
			var bonus := fee-int(trip.pay)
			receipt = {"base":int(trip.pay),"bonus":bonus,"total":fee,"metres":trip.metres,"reason":violation}
			guide_stage = 0
			cancel()
			return "载客完成 · $%d 基础费 + $%d 安全奖金 = $%d" % [receipt.base, bonus, fee]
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
	trip = offer
	_speeding_seconds = 0.0
	violation = ""
	receipt = {}
	if guide_stage > 0:
		guide_stage = 3
	_scan_left = 0.0
	return "乘客已上车 · %s · $%s" % [trip.destination.title, Economy.money(trip.pay)]

func cancel() -> void:
	if not trip.is_empty() and _nav.destination.get("id") == trip.destination.id:
		_nav.clear()
	trip = {}
	if guide_stage == 3:
		guide_stage = 2
	_scan_left = 0.0

func _fare() -> int:
	var base := int(trip.pay)
	return base if not violation.is_empty() else base + roundi(base * SAFE_BONUS)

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
		if target.get("city_id") == source.get("city_id"):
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
