extends RefCounted

const Frontier = preload("res://scripts/frontier_routes.gd")
const LEGACY_CITY_COUNT := 5
const CITY_LAYOUT := [
	["beacon_harbor", "Beacon Harbor", Vector3(4896, 24, -374), "harbor",
		["Pier 8 Freight", "Seafarers Market", "Beacon Lighthouse"]],
	["sierra_junction", "Sierra Junction", Vector3(5472, 63, 423), "mountain",
		["Summit Freight Depot", "Main Street Mercantile", "Sierra Rail Station"]],
	["suncrest", "Suncrest", Vector3(6120, 44, -390), "desert",
		["Mesa Distribution", "Adobe Market", "Suncrest Mission"]],
	["ironwood", "Ironwood", Vector3(6816, 31, 433), "industrial",
		["Foundry Loading Yard", "Union Market", "Ironwood Steelworks"]],
	["liberty_heights", "Liberty Heights", Vector3(7584, 52, -365), "metro",
		["Liberty Parcel Terminal", "Liberty Exchange", "Federal Plaza"]],
	["snowcrest_pass", "Snowcrest Pass", Vector3(8560, 128, -1280), "mountain",
		["Timberline Depot", "Snowcrest Cableway", "Alpine Overlook"]],
	["emerald_bay", "Emerald Bay", Vector3(9620, 22, -180), "harbor",
		["Emerald Marina", "Coral Promenade", "East Cape Lighthouse"]],
	["redrock_canyon", "Redrock Canyon", Vector3(8620, 46, 1220), "desert",
		["Redrock Diner", "Canyon Fuel Stop", "Crimson Arch View"]],
]
const AVENUES := [-180.0, -90.0, 0.0, 90.0, 180.0]
const STREETS := [-132.0, -44.0, 44.0, 132.0]
const CITY_LANE_WIDTH := 3.25
const US_LANE_WIDTH := 3.5
const INTERSTATE_LANE_WIDTH := 3.65
const SIDEWALK_WIDTH := 2.2
const SIDEWALK_OFFSET := .085
const SURFACE_OFFSET := .055
const MEDIAN_WIDTH := 4.0
const MEDIAN_TAPER := 30.0
const GRADE_CELL := 48.0
const KM_PER_MILE := 1.609344
# The two low ridges sit between the interstate and Beacon Harbor's city grid.
const BEACON_RIDGES := [
	[Vector2(4771, -146), Vector2(106, 88), 32.0, -.27],
	[Vector2(5034, -113), Vector2(103, 104), 41.0, .37],
]
# These crests sit beyond the graded road corridors and the city platforms.
const SIERRA_RIDGES := [
	[Vector2(5175, 440), Vector2(184, 150), 29.0, -.19],
	[Vector2(5335, 655), Vector2(234, 159), 36.0, .35],
	[Vector2(5552, 699), Vector2(270, 168), 42.0, .18],
	[Vector2(5755, 546), Vector2(221, 166), 39.0, -.46],
	[Vector2(5686, 286), Vector2(209, 132), 26.0, -.32],
]
const SIERRA_SPURS := [
	[Vector2(5327, 692), Vector2(71, 133), 32.0, -.38],
	[Vector2(5434, 771), Vector2(85, 110), 37.0, .40],
	[Vector2(5531, 710), Vector2(76, 124), 28.0, .34],
	[Vector2(5620, 796), Vector2(78, 82), 41.0, -.31],
]
const SIERRA_DRAINS := [
	[Vector2(5387, 657), Vector2(33, 112), 12.0, -.25],
	[Vector2(5488, 712), Vector2(29, 108), 14.0, .21],
	[Vector2(5627, 678), Vector2(41, 96), 8.0, .47],
]
const MESA_RIDGES := [
	[Vector2(5804, -601), Vector2(173, 124), 37.0, .14],
	[Vector2(6040, -726), Vector2(178, 121), 54.0, -.26],
	[Vector2(6268, -642), Vector2(210, 140), 45.0, .41],
	[Vector2(6478, -511), Vector2(117, 88), 26.0, -.19],
]
const EASTERN_RIDGES := [
	[Vector2(7032, 329), Vector2(205, 130), 27.0, -.39],
	[Vector2(7338, 510), Vector2(204, 183), 35.0, .32],
	[Vector2(7535, -641), Vector2(225, 176), 38.0, -.27],
]

var cities: Array[Dictionary] = []
var landmarks: Array[Dictionary] = []
var segments: Array[Dictionary] = []
var junctions: Array[Dictionary] = []
var outline := PackedVector2Array()
var legacy_outline := PackedVector2Array()
var frontier_outline := PackedVector2Array()
var bounds := Rect2()
var terminals: Array[Dictionary]:
	get:
		return landmarks.filter(func(site: Dictionary) -> bool: return not site.get("frontier", false))
var _scenery: Node3D
var _nodes: Dictionary = {}
var _road_index: Dictionary = {}
var _grade_cells: Dictionary = {}
var _interchange_cells: Dictionary = {}
var _frontier_grade_cells: Dictionary = {}
var _frontier_interchange_cells: Dictionary = {}
var _deck_cells: Dictionary = {}
var _building_frontier := false
var _legacy_join := Vector3.ZERO

func prepare(legacy_join: Vector3) -> void:
	_legacy_join = legacy_join
	for index: int in LEGACY_CITY_COUNT:
		_city(CITY_LAYOUT[index])
	_connect_region()
	for junction: Dictionary in junctions:
		if junction.city_id.is_empty() and junction.id != "cape_gateway":
			_index_interchange(_interchange_cells, junction.at)
	var legacy_junction_count := junctions.size()
	_building_frontier = true
	for index: int in range(LEGACY_CITY_COUNT, CITY_LAYOUT.size()):
		_city(CITY_LAYOUT[index])
	Frontier.connect_frontier(self)
	for index: int in range(legacy_junction_count, junctions.size()):
		var junction := junctions[index]
		if junction.city_id.is_empty():
			_index_interchange(_frontier_interchange_cells, junction.at)
	_building_frontier = false
	_make_outline()

func finish(world: Node3D) -> void:
	var attached: Dictionary = {}
	for segment: Dictionary in segments:
		var is_frontier: bool = segment.get("frontier", false)
		var points: PackedVector3Array = segment.points
		for index: int in points.size():
			var point := points[index]
			point.y = world.height_at(point.x, point.z) if is_frontier else world.mainland.height_at(point.x, point.z)
			points[index] = point
		segment.points = points
		var joins: Array[Dictionary] = []
		for node_id: String in [segment.from, segment.to]:
			var junction: Dictionary = _nodes[node_id]
			var at: Vector3 = junction.at
			at.y = world.height_at(at.x, at.z) if is_frontier else world.mainland.height_at(at.x, at.z)
			junction.at = at
			if attached.has(node_id):
				joins.append({"at": at, "road": attached[node_id]})
			else:
				attached[node_id] = segment.id
			if node_id == "cape_gateway":
				joins.append({"at": at, "road": "east_quay"})
		segment.joins = joins
		_road_index[segment.id] = world.routes.size()
		world.routes.append(segment)
	for landmark: Dictionary in landmarks:
		var access: PackedVector3Array = landmark.access
		for index: int in access.size():
			var at := access[index]
			at.y = world.height_at(at.x, at.z)
			access[index] = at
		landmark.access = access
		landmark.at = access[-1]
		landmark.road = _road_index[landmark.road_id]
		var approach := access[-1] - access[-2]
		landmark.yaw = atan2(-approach.x, -approach.z)
		world.pullouts.append({"points": access, "width": 5.6, "dirt": false})
	for junction: Dictionary in junctions:
		junction.crossings = junction.city_id != "" and junction.degree >= 3
		junction.signal = junction.crossings and junction.arterial

func update_streaming(at: Vector3) -> void:
	if is_instance_valid(_scenery):
		_scenery.update_streaming(at)

func attach_scenery(scenery: Node3D) -> void:
	_scenery = scenery

func traffic_network() -> Dictionary:
	return {"segments": segments, "junctions": junctions}

func region_at(at: Vector2) -> String:
	for city: Dictionary in cities:
		if city.bounds.has_point(at):
			return city.title
	return ""

func legacy_height(at: Vector2, height: float) -> float:
	if at.x < _legacy_join.x - 18.0:
		return height
	var blend := smoothstep(4448.0, 4608.0, at.x)
	return _cape_cove(at, lerpf(_grade(at, _cape_relief(at, height), _grade_cells, _interchange_cells),
		_graded_ground(at), blend))

func ground_height(at: Vector2) -> float:
	if Frontier.legacy_edge(at) > 0.0:
		return _frontier_ground(at)
	return _cape_cove(at, _graded_ground(at))

func deck_height(at: Vector2, ground: float) -> float:
	if at.x < 6780.0:
		return ground
	return maxf(ground, _grade(at, ground, _deck_cells, {}, true))

func _frontier_ground(at: Vector2) -> float:
	if at.x < 7640.0:
		return -10.0
	var height := Frontier.height(at)
	for index: int in range(LEGACY_CITY_COUNT, cities.size()):
		var city := cities[index]
		var bounds: Rect2 = city.bounds
		var outside := ((at - bounds.get_center()).abs() - bounds.size * .5).max(Vector2.ZERO)
		height = lerpf(city.center.y, height, smoothstep(0.0, 95.0, outside.length()))
	height = _grade(at, height, _frontier_grade_cells, _frontier_interchange_cells)
	return lerpf(-10.0, height, smoothstep(0.0, 100.0, Frontier.legacy_edge(at)))

func _graded_ground(at: Vector2) -> float:
	var height := _base_height(at)
	for index: int in LEGACY_CITY_COUNT:
		var city := cities[index]
		var bounds: Rect2 = city.bounds
		var center: Vector3 = city.center
		var outside := ((at - bounds.get_center()).abs() - bounds.size * .5).max(Vector2.ZERO)
		var distance := outside.length()
		var apron := 55.0
		if city.style == "mountain":
			# Give the rising flank room to meet the town plain without a cliff at the last block.
			var facing_ridge := smoothstep(bounds.end.y - 37.0, bounds.end.y, at.y)
			apron += 77.0 * facing_ridge * (1.0 - smoothstep(22.0, 104.0, outside.x))
		if distance < apron:
			height = lerpf(center.y, height, smoothstep(0.0, apron, distance))
	return _grade(at, height, _grade_cells, _interchange_cells)

static func median_half(segment: Dictionary, along: float, length: float) -> float:
	var taper: float = segment.median_taper_m
	return float(segment.median_width) * .5 * smoothstep(0.0, taper, minf(along, length - along)) \
		if taper > 0.0 else 0.0

func _city(template: Array) -> void:
	var id: String = template[0]
	var title: String = template[1]
	var center: Vector3 = template[2]
	var style: String = template[3]
	var site_titles: Array = template[4]
	var bounds := Rect2(center.x + AVENUES[0], center.z + STREETS[0],
		AVENUES[-1] - AVENUES[0], STREETS[-1] - STREETS[0]).grow(22.0)
	var zones: Array[Dictionary] = []
	var city := {"id": id, "title": title, "center": center, "bounds": bounds, "zones": zones, "style": style}
	cities.append(city)
	var avenue_names: Array[String] = ["West Street", "Park Avenue", "Main Boulevard", "Union Avenue", "East Street"]
	var street_names: Array[String] = ["First Street", "Market Street", "Central Avenue", "Fourth Street"]
	for row: int in STREETS.size():
		for column: int in AVENUES.size():
			_node(_city_node(id, row, column),
				center + Vector3(AVENUES[column], 0, STREETS[row]), id)
	for row: int in STREETS.size():
		for column: int in AVENUES.size() - 1:
			_link(_city_segment(id, row, column), "%s · %s" % [title, street_names[row]], "city",
				_city_node(id, row, column), _city_node(id, row, column + 1),
				[], 2 if row in [1, 2] else 1)
	for column: int in AVENUES.size():
		for row: int in STREETS.size() - 1:
			_link("%s_ave_%d_%d" % [id, column, row], "%s · %s" % [title, avenue_names[column]], "city",
				_city_node(id, row, column), _city_node(id, row + 1, column), [], 2 if column == 2 else 1)
	for row: int in STREETS.size() - 1:
		for column: int in AVENUES.size() - 1:
			var block := Rect2(center.x + AVENUES[column], center.z + STREETS[row],
				AVENUES[column + 1] - AVENUES[column], STREETS[row + 1] - STREETS[row])
			var zone := {"id": "%s_%d_%d" % [id, row, column], "bounds": block,
				"zone": _zone_at(style, row, column), "city_id": id}
			zones.append(zone)
			if row == 0 and column == 1:
				_site(city, zone, "market", site_titles[1], row, column)
			elif row == 1 and column == 2:
				_site(city, zone, "landmark", site_titles[2], row, column)
			elif row == 2 and column == 3:
				_site(city, zone, "depot", site_titles[0], row, column)

func _zone_at(style: String, row: int, column: int) -> String:
	if row == 0 and column == 1:
		return "commercial"
	if row == 1 and column == 2:
		return "civic"
	if row == 2 and column == 3:
		return "industrial"
	if (row == 2 and column == 0) or (style == "desert" and row == 0 and column == 3):
		return "park"
	if column == 3 and style in ["harbor", "industrial"]:
		return "industrial"
	if row == 1 or (style == "metro" and column in [1, 2]):
		return "commercial"
	return "residential"

func _site(city: Dictionary, zone: Dictionary, kind: String, title: String, row: int, column: int) -> void:
	var id: String = city.id + "_" + kind
	var bounds: Rect2 = zone.bounds
	var position := Vector3(bounds.get_center().x, city.center.y, bounds.position.y)
	var access := PackedVector3Array([
		position - Vector3(9, 0, 0), position + Vector3(0, 0, 5),
		position + Vector3(0, 0, 11), position + Vector3(0, 0, 18),
	])
	var site := {"id": id, "title": title, "city_id": city.id, "zone": zone.zone, "job_kind": kind,
		"road_id": _city_segment(city.id, row, column), "road": -1, "at": access[-1], "access": access}
	if _building_frontier:
		site.frontier = true
	landmarks.append(site)
	zone.landmark = site

func _connect_region() -> void:
	_node("cape_gateway", _legacy_join)
	_node("i86_west", Vector3(4640, 18, -10))
	_link("us20_cape", "US 20 · Cape Gateway", "us_route", "cape_gateway", "i86_west", [
		_legacy_join + Vector3(34, 0, 0), Vector3(4492, 13, _legacy_join.z + 26),
		Vector3(4576, 17, -21),
	], 1)
	var interchanges := [
		Vector3(4896, 24, 1), Vector3(5472, 42, 24), Vector3(6120, 38, -26),
		Vector3(6816, 28, 12), Vector3(7584, 40, -8),
	]
	var last := "i86_west"
	for index: int in cities.size():
		var city: Dictionary = cities[index]
		var id: String = city.id
		var interchange := "%s_junction" % id
		var position: Vector3 = interchanges[index]
		_node(interchange, position)
		var previous: Vector3 = _nodes[last].at
		var mid := previous.lerp(position, .5)
		mid.z += -24.0 if index % 2 == 0 else 29.0
		_link("i86_%s" % id, "I-86 · Continental Highway", "interstate", last, interchange,
			[previous.lerp(position, .16), mid, previous.lerp(position, .84)], 2)
		var north: bool = city.center.z < 0.0
		var gate := _city_node(id, 3 if north else 0, 2)
		var end: Vector3 = _nodes[gate].at
		var exit := position.lerp(end, .35)
		exit.x += 24.0 if north else -24.0
		# Give the turn out of the level interchange a gentler initial climb.
		exit.y = lerpf(position.y, end.y, .19)
		_link("%s_access" % id, "%s · %s Access" % ["US 20" if north else "US 61", city.title],
			"us_route", interchange, gate, [exit, end + Vector3(0, 0, 40 if north else -40)], 1)
		last = interchange
	_link_cities(0, 2, 2, "us20_beacon_suncrest", "US 20 · Coast to Mesa")
	_link_cities(2, 4, 2, "us20_suncrest_liberty", "US 20 · Mesa to Liberty")
	_link_cities(1, 3, 1, "us61_sierra_ironwood", "US 61 · Mountain to Foundry")

func _link_cities(west: int, east: int, row: int, id: String, title: String) -> void:
	var from := _city_node(cities[west].id, row, 4)
	var to := _city_node(cities[east].id, row, 0)
	var start: Vector3 = _nodes[from].at
	var end: Vector3 = _nodes[to].at
	var bend := start.lerp(end, .5)
	bend.z += signf(start.z) * 46.0
	bend.y += 8.0
	_link(id, title, "us_route", from, to, [start + Vector3(46, 0, 0), bend, end - Vector3(46, 0, 0)], 1)

func _node(id: String, at: Vector3, city_id: String = "") -> void:
	var junction := {"id": id, "at": at, "city_id": city_id, "degree": 0,
		"arterial": false, "signal": false, "crossings": false}
	junctions.append(junction)
	_nodes[id] = junction

func _link(id: String, title: String, category: String, from: String, to: String,
		interior: Array, lanes: int, bridge := false) -> void:
	var city := category == "city"
	var interstate := category == "interstate"
	var lane_width := CITY_LANE_WIDTH if city else (INTERSTATE_LANE_WIDTH if interstate else US_LANE_WIDTH)
	var width := float(lanes * 2) * lane_width + (MEDIAN_WIDTH + 2.0 if interstate else (0.0 if city else 1.6))
	var speed_mph := (30.0 if lanes == 2 else 20.0) if city else (65.0 if interstate else 45.0)
	var knots: Array[Vector3] = [_nodes[from].at]
	knots.append_array(interior)
	knots.append(_nodes[to].at)
	var points := _sample(knots)
	var segment := {"id": id, "title": title, "from": from, "to": to, "points": points,
		"width": width, "category": category, "regional": true, "dirt": false, "city": city,
		"city_id": _nodes[from].city_id if city else "", "lanes_each_way": lanes, "lane_width": lane_width,
		"speed_kph": speed_mph * KM_PER_MILE,
		"sidewalks": city, "sidewalk_width": SIDEWALK_WIDTH if city else 0.0, "sidewalk_offset": SIDEWALK_OFFSET,
		"surface_offset": SURFACE_OFFSET, "median_width": MEDIAN_WIDTH if interstate else 0.0,
		"median_taper_m": MEDIAN_TAPER if interstate else 0.0}
	if _building_frontier:
		segment.frontier = true
		segment.bridge = bridge
	segments.append(segment)
	for node_id: String in [from, to]:
		var junction: Dictionary = _nodes[node_id]
		junction.degree += 1
		junction.arterial = junction.arterial or (city and lanes >= 2)
	if not city:
		var field := _frontier_grade_cells if _building_frontier else _grade_cells
		if bridge:
			_index_grade(_deck_cells, points, width * .5 + 2.8, width * .5 + 2.8)
		else:
			_index_grade(field, points, width * .5 + 6.0, width * .5 + (36.0 if id == "us20_cape" else 56.0))

func _sample(knots: Array[Vector3]) -> PackedVector3Array:
	var curve := Curve3D.new()
	curve.bake_interval = 2.6
	for index: int in knots.size():
		var point := knots[index]
		var prev := knots[maxi(0, index - 1)]
		var next := knots[mini(knots.size() - 1, index + 1)]
		var backward := (next - prev).normalized()
		curve.add_point(point, -backward * point.distance_to(prev) * .22,
			backward * point.distance_to(next) * .22)
	return curve.get_baked_points()

func _index_grade(field: Dictionary, points: PackedVector3Array, flat: float, reach: float) -> void:
	var padding := Vector2.ONE * reach
	for index: int in range(1, points.size()):
		var first := points[index - 1]
		var last := points[index]
		var start := Vector2(first.x, first.z)
		var end := Vector2(last.x, last.z)
		var area_start := Vector2i(((start.min(end) - padding) / GRADE_CELL).floor())
		var area_end := Vector2i(((start.max(end) + padding) / GRADE_CELL).floor())
		var span := end - start
		var sample := [start, span, 1.0 / maxf(span.length_squared(), .001), first.y, last.y, flat, reach]
		for cell_z: int in range(area_start.y, area_end.y + 1):
			for cell_x: int in range(area_start.x, area_end.x + 1):
				var cell := Vector2i(cell_x, cell_z)
				if not field.has(cell):
					field[cell] = []
				field[cell].append(sample)

func _grade(at: Vector2, height: float, field: Dictionary, interchanges: Dictionary, deck := false) -> float:
	var cell := Vector2i((at / GRADE_CELL).floor())
	if not field.has(cell):
		return height
	var nearest := INF
	var target := height
	var weight := 0.0
	for sample: Array in field[cell]:
		var offset: Vector2 = at - sample[0]
		var span: Vector2 = sample[1]
		var fraction := clampf(offset.dot(span) * float(sample[2]), 0.0, 1.0)
		var distance := offset.distance_squared_to(span * fraction)
		var reach: float = sample[6]
		if distance < nearest and distance < reach * reach:
			nearest = distance
			target = lerpf(sample[3], sample[4], fraction)
			weight = 1.0 if deck else 1.0 - smoothstep(sample[5], reach, sqrt(distance))
	var graded := lerpf(height, target, weight)
	for junction: Vector3 in interchanges.get(cell, []):
		var distance := at.distance_to(Vector2(junction.x, junction.z))
		graded = lerpf(junction.y, graded, smoothstep(14.0, 32.0, distance))
	return graded

func _index_interchange(field: Dictionary, at: Vector3) -> void:
	var center := Vector2(at.x, at.z)
	var padding := Vector2.ONE * 32.0
	var first := Vector2i(((center - padding) / GRADE_CELL).floor())
	var last := Vector2i(((center + padding) / GRADE_CELL).floor())
	for x: int in range(first.x, last.x + 1):
		for z: int in range(first.y, last.y + 1):
			var cell := Vector2i(x, z)
			if not field.has(cell):
				field[cell] = []
			field[cell].append(at)

func _base_height(at: Vector2) -> float:
	var coast := minf(minf(at.x - 4350.0, 7990.0 + 26.0 * cos(at.y * .008) - at.x),
		minf(at.y - _shore(at.x, -1.0), _shore(at.x, 1.0) - at.y))
	if coast < -42.0:
		return -10.0
	var foothills := 74.0 * exp(-((at - Vector2(5480, 760)) / Vector2(400, 285)).length_squared())
	var mesa := 63.0 * exp(-((at - Vector2(6200, -694)) / Vector2(350, 236)).length_squared())
	var eastern_hills := 52.0 * exp(-((at - Vector2(7385, 590)) / Vector2(580, 380)).length_squared())
	var texture := 3.2 * sin(at.x * .025 + at.y * .02) * cos(at.y * .033) + 2.8 * sin(at.x * .009)
	var relief := 0.0
	if at.x >= 4655.0 and at.x <= 5150.0 and at.y >= -235.0 and at.y <= 1.0:
		relief += _ridge_height(at, BEACON_RIDGES)
	if at.x > 4960.0 and at.x < 5990.0 and at.y > 140.0:
		relief += _ridge_height(at, SIERRA_RIDGES)
		if at.y > 545.0 and at.x > 5150.0 and at.x < 5740.0:
			var bedrock := _ridge_height(at, SIERRA_SPURS) - _ridge_height(at, SIERRA_DRAINS)
			relief += bedrock * smoothstep(545.0, 620.0, at.y)
	if at.x > 5580.0 and at.x < 6660.0 and at.y < -395.0:
		relief += _ridge_height(at, MESA_RIDGES, true)
	if at.x > 6770.0 and absf(at.y) > 180.0:
		relief += _ridge_height(at, EASTERN_RIDGES)
	var terrain := lerpf(-10.0, 20.0 + foothills + mesa + eastern_hills + relief + texture,
		smoothstep(-35.0, 65.0, coast))
	return _cape_relief(at, terrain)

static func _ridge_height(at: Vector2, ridges: Array, terraces := false) -> float:
	var height := 0.0
	for ridge: Array in ridges:
		var offset: Vector2 = (at - Vector2(ridge[0])).rotated(-float(ridge[3])) / Vector2(ridge[1])
		var fade := maxf(0.0, 1.0 - offset.length_squared())
		var crest := fade * fade
		if terraces:
			crest = .33 * crest + .23 * smoothstep(.18, .44, fade) + .44 * smoothstep(.54, .79, fade)
		height += float(ridge[2]) * crest
	return height

static func _cape_relief(at: Vector2, height: float) -> float:
	if at.x < 4404.0 or at.x > 4880.0 or at.y < -515.0 or at.y > 65.0:
		return height
	# The forest follows several overlapping ridges, with the higher crest set
	# back behind the wave-cut ledge. Keep the knuckles separated by gullies.
	var headland := _hill(at, Vector2(4622, -156), Vector2(106, 57), 16.0)
	headland += _hill(at, Vector2(4669, -216), Vector2(136, 84), 26.0)
	headland += _hill(at, Vector2(4704, -268), Vector2(167, 106), 41.0)
	headland += _hill(at, Vector2(4767, -369), Vector2(151, 114), 51.0)
	headland += _hill(at, Vector2(4692, -421), Vector2(78, 76), 32.0)
	var ravine := _hill(at, Vector2(4624, -186), Vector2(24, 55), 9.4)
	ravine += _hill(at, Vector2(4700, -310), Vector2(28, 70), 9.0)
	var land := smoothstep(.7, 13.0, height)
	var roughness := sin(at.x * .12 + at.y * .16) * cos(at.y * .195 + at.x * .055) * 1.9
	var apron := smoothstep(4404.0, 4460.0, at.x) * (1.0 - smoothstep(4820.0, 4880.0, at.x))
	apron *= smoothstep(-515.0, -479.0, at.y) * (1.0 - smoothstep(20.0, 65.0, at.y))
	var relief := height + (headland - ravine + roughness) * land * apron
	# Inland of the inn the road skirts a wooded bank. Continue the soil
	# beneath the rock cut instead of leaving an isolated pond at its foot.
	var bank := (at - Vector2(4488, -92)).rotated(-.86) / Vector2(90, 37)
	if bank.length_squared() < 1.0:
		var shelf := -10.0 + 41.0 * pow(1.0 - bank.length_squared(), 1.36)
		relief = maxf(relief, shelf)
	var courtyard := ((at - Vector2(4455.4, -133.1)) / Vector2(12.8, 11.5)).length()
	return lerpf(relief, 11.60, 1.0 - smoothstep(.69, 1.31, courtyard))

static func _cape_cove(at: Vector2, height: float) -> float:
	if at.x < 4405.0 or at.x > 4700.0 or at.y > -90.0 or height < -8.2:
		return height
	# The bank cuts away beyond the outer shoulder. Apply the cut after
	# road grading so the grading falloff doesn't create a shelf in the bay.
	var lip := -169.4 + .29 * (at.x - 4420.0) + sin((at.x - 4420.0) * .087) * 1.4
	lip += smoothstep(4487.0, 4530.0, at.x) * 23.0
	lip -= smoothstep(4568.0, 4657.0, at.x) * 150.0
	lip -= smoothstep(4638.0, 4700.0, at.x) * 118.0
	var cape := smoothstep(4405.0, 4433.0, at.x) * (1.0 - smoothstep(4660.0, 4700.0, at.x))
	var offshore := lip - at.y
	var bluff := smoothstep(0.0, 8.4, offshore)
	var wave_cut_bench := 1.0 - smoothstep(6.0, 22.0, offshore)
	var bench_height := -8.2 + wave_cut_bench * (8.6 + 1.52 * sin(at.x * .105))
	var inlet := lerpf(height, bench_height, cape * bluff)
	# Beyond the bend, step the bluff back toward the main ridges. The low
	# outcrop leaves the horizon open from the near lane.
	var outer_headland := smoothstep(4535.0, 4570.0, at.x) * (1.0 - smoothstep(4660.0, 4700.0, at.x))
	outer_headland *= 1.0 - smoothstep(-124.0, -93.0, at.y)
	var landward := -offshore + 3.8 * sin(at.x * .093 + at.y * .043)
	var ledge := 3.9 + 9.7 * smoothstep(-1.0, 9.0, landward)
	ledge += 11.1 * smoothstep(11.0, 32.0, landward) + 34.0 * smoothstep(24.0, 78.0, landward)
	return lerpf(inlet, minf(inlet, ledge), outer_headland)

static func _hill(at: Vector2, center: Vector2, radii: Vector2, height: float) -> float:
	var falloff := maxf(0.0, 1.0 - ((at - center) / radii).length_squared())
	return height * falloff * falloff

func _shore(x: float, side: float) -> float:
	var half_span := lerpf(55.0, 915.0, smoothstep(4470.0, 4940.0, x))
	var center := lerpf(_legacy_join.z + 12.0, 5.0, smoothstep(4390.0, 4680.0, x))
	return center + side * (half_span - 38.0 * sin(x * .007 * side))

func _make_outline() -> void:
	for x: int in range(4370, 7980, 56):
		legacy_outline.append(Vector2(x, _shore(x, -1.0) + 16.0))
	for z: int in range(-900, 910, 56):
		legacy_outline.append(Vector2(7980.0 + 26.0 * cos(z * .008), z))
	for x: int in range(7980, 4369, -56):
		legacy_outline.append(Vector2(x, _shore(x, 1.0) - 16.0))
	frontier_outline = PackedVector2Array([
		Vector2(8210, -600), Vector2(8195, -965), Vector2(8120, -1090),
		Vector2(7950, -1240), Vector2(7780, -1400), Vector2(7750, -1740),
		Vector2(7870, -1850), Vector2(8600, -1855), Vector2(9170, -1880),
		Vector2(10100, -1855), Vector2(10675, -1830), Vector2(10720, -840),
		Vector2(10660, -310), Vector2(10710, 370), Vector2(10670, 1030),
		Vector2(10700, 1620), Vector2(10655, 1815), Vector2(9900, 1830),
		Vector2(9010, 1808), Vector2(8300, 1840), Vector2(7770, 1815),
		Vector2(7730, 1410), Vector2(7915, 1220), Vector2(8125, 1110),
		Vector2(8215, 940), Vector2(8220, 85), Vector2(8540, 144),
		Vector2(8820, 106), Vector2(9030, 6), Vector2(9140, -105),
		Vector2(9195, -230), Vector2(9160, -360), Vector2(9030, -475),
		Vector2(8790, -578), Vector2(8530, -610),
	])
	var envelope := legacy_outline.duplicate()
	envelope.append_array(frontier_outline)
	outline = Geometry2D.convex_hull(envelope)
	bounds = Rect2(outline[0], Vector2.ZERO)
	for point: Vector2 in outline:
		bounds = bounds.expand(point)

static func _city_node(id: String, row: int, column: int) -> String:
	return "%s_j%d_%d" % [id, row, column]

static func _city_segment(id: String, row: int, column: int) -> String:
	return "%s_st_%d_%d" % [id, row, column]
