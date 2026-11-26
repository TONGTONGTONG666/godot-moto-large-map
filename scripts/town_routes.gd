extends RefCounted

const Layout = preload("res://scripts/coast_layout.gd")
const PAD := Rect2(234.0, -88.0, 144.0, 66.0)
const DISTRICT := Rect2(39.0, -233.0, 366.0, 273.0)
const ENTRY := "practice_entry"
const PAD_LANE := "practice_lane"
const BACKSTREET := "town_backstreet"
const PARK := "town_park_loop"
const TOWN_LEVEL := 9.131
const SITES := [
	{"title": "街市取件站", "road": "town_north", "color": "#b86b49",
		"access": [Vector3(351, TOWN_LEVEL, -190), Vector3(356, TOWN_LEVEL, -186),
			Vector3(362, TOWN_LEVEL, -181)], "shop": Vector2(362, -173)},
	{"title": "西街机车铺", "road": BACKSTREET, "color": "#408a86",
		"access": [Vector3(214, 10.88, -191), Vector3(208, 11.48, -198),
			Vector3(202, 12.12, -205)], "shop": Vector2(202, -213)},
	{"title": "松坡驿站", "road": PARK, "color": "#cf9b53",
		"access": [Vector3(131, 26.35, -2), Vector3(123, 27.2, -6),
			Vector3(114, 28.5, -11)], "shop": Vector2(114, -19)},
]

var roads: Array[Dictionary] = []
var _cells: Dictionary = {}

func sculpt(terrain: Terrain3D) -> void:
	var city_join := Vector3(322, TOWN_LEVEL, -140)
	var west_junction := Vector3(163, 18.3, -181)
	var park_join := Vector3(243, pad_height(-56), -56)
	_add(ENTRY, [city_join, Vector3(322, TOWN_LEVEL, -111), Vector3(322, pad_height(-86), -86),
		Vector3(322, pad_height(-56), -56)], 8.0, false,
		[["town_main", city_join], [PAD_LANE, Vector3(322, pad_height(-56), -56)]])
	_add(PAD_LANE, [park_join, Vector3(376, pad_height(-56), -56)], 6.0, false, [])
	_add(BACKSTREET, [
		Vector3(250, TOWN_LEVEL, -190), Vector3(238, 9.28, -190), Vector3(218, 10.35, -191),
		Vector3(198, 13.05, -193), Vector3(178, 16.0, -191), west_junction,
		Vector3(158, 20.1, -166), Vector3(166, 22.0, -152), Vector3(182, 22.9, -144),
		Vector3(202, 20.8, -139), Vector3(222, 15.8, -140), Vector3(238, 10.4, -140),
		Vector3(250, TOWN_LEVEL, -140)], 7.8, false,
		[["town_north", Vector3(250, TOWN_LEVEL, -190)], ["town_main", Vector3(250, TOWN_LEVEL, -140)]])
	_add(PARK, [
		park_join, Vector3(230, 10.5, -55), Vector3(207, 13.5, -47), Vector3(185, 17.5, -31),
		Vector3(153, 21.8, -12), Vector3(121, 28.4, 2), Vector3(91, 35.3, 15),
		Vector3(67, 41.3, 21), Vector3(48, 44.9, 12), Vector3(45, 43.7, -13),
		Vector3(62, 39.7, -39), Vector3(86, 35.4, -70), Vector3(116, 28.6, -99),
		Vector3(135, 24.1, -130), Vector3(149, 20.1, -158), west_junction],
		6.4, true, [[PAD_LANE, park_join], [BACKSTREET, west_junction]])
	for site: Dictionary in SITES:
		var access := PackedVector3Array(site.access)
		_index(access, 3.6, 13.5)
		var shop: Vector2 = site.shop
		var apron := PackedVector3Array([access[-1], Vector3(shop.x, access[-1].y, shop.y)])
		_index(apron, 4.0, 12.0)
	# Earthworks stay inside the island, beyond the coastal highway shoulder.
	var data := terrain.data
	for z: int in range(-237, 58):
		for x: int in range(13, 407):
			var at := Vector2(x, z)
			var distance := Vector2(maxf(PAD.position.x-x, maxf(x-PAD.end.x, 0.0)),
				maxf(PAD.position.y-z, maxf(z-PAD.end.y, 0.0)))
			var fade := Vector2(34.0 if x < PAD.position.x else 27.0, 19.0 if z < PAD.position.y else 76.0)
			var weight := 1.0 - smoothstep(0.0, 1.0, (distance/fade).length())
			var cell := Vector2i((at/16.0).floor())
			if weight <= 0.0 and not _cells.has(cell):
				continue
			var natural := Layout.height_at(x, z)
			var paved := _grade(at, lerpf(natural, pad_height(z), weight), _cells.get(cell, []))
			if absf(paved-natural) > .0001:
				data.set_height(Vector3(x, 0, z), paved)
	data.update_maps(Terrain3DRegion.TYPE_HEIGHT)
	_cells.clear()

static func pad_height(z: float) -> float:
	return 9.56 + clampf(z+88.0, 0.0, 66.0)*.021

func _add(id: String, knots: Array[Vector3], width: float, dirt: bool, junctions: Array) -> void:
	var points := PackedVector3Array()
	for i: int in range(knots.size()-1):
		var a := knots[i]
		var b := knots[i+1]
		var before := knots[maxi(0, i-1)]
		var after := knots[mini(knots.size()-1, i+2)]
		var sections := ceili(a.distance_to(b)/2.0)
		for j: int in sections:
			points.append(a.bezier_interpolate(a+(b-before)/6.0, b-(after-a)/6.0, b, float(j)/sections))
	points.append(knots[-1])
	var joins: Array[Dictionary] = []
	for junction: Array in junctions:
		joins.append({"road": junction[0], "at": junction[1]})
	roads.append({"id": id, "points": points, "width": width, "dirt": dirt, "joins": joins})
	if id != PAD_LANE:
		_index(points, width*.5+2.2, 22.0 if dirt else 17.0)

func _index(points: PackedVector3Array, flat: float, reach: float) -> void:
	for i: int in range(points.size()-1):
		var a := points[i]
		var b := points[i+1]
		var from := Vector2(a.x, a.z)
		var to := Vector2(b.x, b.z)
		var first := Vector2i(((from.min(to)-Vector2.ONE*reach)/16.0).floor())
		var last := Vector2i(((from.max(to)+Vector2.ONE*reach)/16.0).floor())
		var segment := {"from": from, "span": to-from, "y": a.y, "rise": b.y-a.y, "flat": flat, "reach": reach}
		for z: int in range(first.y, last.y+1):
			for x: int in range(first.x, last.x+1):
				var cell := Vector2i(x, z)
				if not _cells.has(cell):
					_cells[cell] = []
				_cells[cell].append(segment)

func _grade(at: Vector2, height: float, segments: Array) -> float:
	var nearest := INF
	var bed := height
	var weight := 0.0
	for segment: Dictionary in segments:
		var offset: Vector2 = at-segment.from
		var span: Vector2 = segment.span
		var t := clampf(offset.dot(span)/span.length_squared(), 0.0, 1.0)
		var distance := (offset-span*t).length()
		if distance < nearest and distance < segment.reach:
			nearest = distance
			bed = segment.y+segment.rise*t
			weight = 1.0-smoothstep(segment.flat, segment.reach, distance)
	return lerpf(height, bed, weight)
