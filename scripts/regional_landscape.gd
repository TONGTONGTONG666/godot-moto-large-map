extends RefCounted

const Planting = preload("res://assets/environment/roadside_planting.gd")
const RoadPath = preload("res://scripts/regional_traffic_network.gd").Path
const CAPE_SAMPLE := ["us20_cape", "i86_beacon_harbor", "beacon_harbor_access"]
const NATURAL_ROADS := ["mainland", "granite_pass", "yunridge", "weather_pass",
	"mirror_east", "mirror_north", "east_cliff"]
const TREE_COLORS := [Color("#ced1ae"), Color("#aaba9c"), Color("#b5c5a5")]
const SIERRA_FOREST_SPACING := 6.8
const SIERRA_CANOPY := [Color("#c8c9a5"), Color("#9cae9d"), Color("#a8bbb0"), Color("#b3c09e")]

var _world: Node3D
var _planting: Planting
var _rng := RandomNumberGenerator.new()
var _stands := FastNoiseLite.new()

func populate(world: Node3D, planting: Planting, cities: Array[Dictionary]) -> void:
	_world = world
	_planting = planting
	_stands.seed = 18620
	_stands.frequency = .019
	_stands.fractal_octaves = 2
	for road: Dictionary in world.routes:
		var regional: bool = road.get("regional", false) and not road.city and road.id not in CAPE_SAMPLE
		if regional or road.id in NATURAL_ROADS:
			_road_landscape(road, regional)
	for city: Dictionary in cities:
		_city_landscape(city)
	_world = null
	_planting = null

func _road_landscape(road: Dictionary, regional: bool) -> void:
	var path := RoadPath.new(road.points)
	_rng.seed = String(road.id).hash()
	var half := float(road.width) * .5
	var spacing := 49.0 if regional else 61.0
	for index: int in ceili(path.length / spacing):
		var station := index * spacing + _rng.randf_range(9.0, spacing * .64)
		if station > path.length - 9.0:
			break
		var center := path.sample(station)
		var direction := path.direction(station, 3.0)
		var forward := Vector2(direction.x, direction.z).normalized()
		var right := Vector2(forward.y, -forward.x)
		var at := Vector2(center.x, center.z)
		for side: float in [-1.0, 1.0]:
			var verge := right * side
			var lower := at + verge * (half + _rng.randf_range(17.0, 36.0))
			if regional:
				_outer_verge(at, forward, verge, half, _mesa(lower), index)
			if regional and _mesa(lower):
				_dry_bank(lower, forward, verge, index % 3 == 1)
				continue
			var type := "pine" if center.x < 5740.0 else "broadleaf"
			if road.id == "east_cliff":
				type = "shore_pine"
			_wood_edge(type, lower, forward, verge, center.y, regional)
			if index % 3 != 1:
				var upper := at + verge * (half + _rng.randf_range(55.0, 124.0)) \
					+ forward * _rng.randf_range(-20.0, 20.0)
				_grove(type, upper, forward, verge, center.y)
			if regional and type == "pine" and index % 3 == 2 and not _mesa(lower):
				_roadside_woodlot(at, forward, verge, half)

func _roadside_woodlot(at: Vector2, along: Vector2, out: Vector2, half: float) -> void:
	# A stand of taller trees behind the roadside verge gives the highway an
	# intermediate distance layer as it crests a hill.
	var center := at + out * (half + _rng.randf_range(73.0, 166.0))
	for index: int in _rng.randi_range(5, 9):
		var growth := center + along * _rng.randf_range(-23.0, 23.0) + out * _rng.randf_range(-14.5, 32.0)
		var ground: float = _world.height_at(growth.x, growth.y)
		if ground < 35.0:
			continue
		var size := _rng.randf_range(7.8, 15.5)
		var kind := "forest_fir" if index % 3 == 0 else "forest_pine"
		_plant(kind, growth, size * _rng.randf_range(.43, .59), size, SIERRA_CANOPY[index % SIERRA_CANOPY.size()])

func _outer_verge(at: Vector2, along: Vector2, out: Vector2, half: float, dry: bool, index: int) -> void:
	var greenery := _stands.get_noise_2d(at.x + out.x * 13.4, at.y + out.y * 13.4)
	if greenery < -.37:
		return
	var grass := "dry_grass" if dry else "grass"
	var tint := Color("#d9bf8b") if dry else Color("#bac8a1")
	for row: int in 3:
		var border := at + along * (row * 3.35 - 2.0) + out * (half + 4.65 + row * 1.3)
		var width := 1.17 + .43 * row
		_plant(grass, border, width, .29 + row * .12, tint)
	if index % 3 == 1:
		_plant("scrub", at + out * (half + 11.3) - along * 3.1, 2.9, 1.1, tint)

func _wood_edge(type: String, at: Vector2, along: Vector2, out: Vector2, road_y: float,
		regional: bool) -> void:
	var cover := _stands.get_noise_2d(at.x, at.y)
	if cover < -.32:
		return
	var height := _rng.randf_range(6.0, 11.7) if regional else _rng.randf_range(4.1, 8.2)
	if road_y >= 150.0:
		height *= .68
	_plant(type, at, height * (.82 if type == "broadleaf" else .60), height, TREE_COLORS[1])
	var younger := at + along * _rng.randf_range(-9.0, -5.0) + out * _rng.randf_range(4.5, 8.0)
	_plant(type, younger, height * .48, height * .67, TREE_COLORS[2])
	_plant("scrub", at - out * 5.6 + along * 4.5, 3.2, 1.45, TREE_COLORS[0])

func _grove(type: String, at: Vector2, along: Vector2, out: Vector2, road_y: float) -> void:
	var cover := _stands.get_noise_2d(at.x, at.y)
	if cover < -.23:
		return
	var count := 3 if cover < .12 else 5
	var height_scale := .72 if road_y >= 155.0 else 1.0
	for index: int in count:
		var point := at + along * (index * 5.8 + _rng.randf_range(-3.0, 3.0)) \
			+ out * _rng.randf_range(-7.0, 13.0)
		var height := _rng.randf_range(6.2, 13.1) * height_scale
		_plant(type, point, height * (.84 if type == "broadleaf" else .63), height,
			TREE_COLORS[index % TREE_COLORS.size()])

func _dry_bank(at: Vector2, along: Vector2, out: Vector2, rock_shelf: bool) -> void:
	_plant("scrub", at + along * 4.1, 3.55, 1.00, Color("#d0ba93"))
	_plant("dry_grass", at - along * 5.2 - out * 5.5, 2.40, .77, Color("#e4bc80"))
	if rock_shelf:
		_plant("ledge", at + out * 3.7, _rng.randf_range(11.0, 18.5), _rng.randf_range(3.0, 6.3),
			Color("#c89868"), atan2(-along.y, along.x))
		_plant("stone", at + out * 22.6 + along * 8.4, 6.3, 2.7, Color("#d4aa7f"))

func _city_landscape(city: Dictionary) -> void:
	var bounds: Rect2 = city.bounds.grow(-22.0)
	var style: String = city.style
	_rng.seed = String(city.id).hash()
	for edge: int in 4:
		# The cape already has bespoke planting and sightlines to the water.
		if style == "harbor" and edge == 3:
			continue
		var from := [bounds.position, Vector2(bounds.end.x, bounds.position.y),
			bounds.end, Vector2(bounds.position.x, bounds.end.y)][edge] as Vector2
		var along := [Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT, Vector2.UP][edge] as Vector2
		var out := along.rotated(-PI * .5)
		var span := bounds.size.x if edge % 2 == 0 else bounds.size.y
		for index: int in int(span / 24.0):
			var middle := from + along * (11.0 + index * 24.0 + _rng.randf_range(-6.0, 6.0))
			var setback := _rng.randf_range(12.0, 23.0)
			var at := middle + out * setback
			if style == "desert":
				_dry_bank(at, along, out, index % 3 == 1)
			else:
				var type := "pine" if style == "mountain" else "broadleaf"
				_wood_edge(type, at, along, out, float(city.center.y), true)
				if index % 3 == 0:
					_grove(type, middle + out * _rng.randf_range(35.0, 57.0), along, out,
						float(city.center.y))
	if style == "mountain":
		_sierra_slope(bounds)

func _sierra_slope(bounds: Rect2) -> void:
	var origin := Vector2(bounds.position.x - 210.0, bounds.end.y + 24.0)
	var width := ceili((bounds.size.x + 420.0) / SIERRA_FOREST_SPACING)
	var depth := ceili(388.0 / SIERRA_FOREST_SPACING)
	for row: int in depth:
		for column: int in width:
			var at := origin + Vector2(column, row) * SIERRA_FOREST_SPACING
			at += Vector2(_rng.randf_range(-3.37, 3.37), _rng.randf_range(-3.37, 3.37))
			var hollow := _sierra_hollows(at)
			var variation := _stands.get_noise_2d(at.x, at.y)
			var crest := _stands.get_noise_2d(at.x * .47 + 240.0, at.y * .43)
			var stocking := smoothstep(.15, .78, hollow * .83 + .10 + variation * .22 + crest * .15)
			if _rng.randf() > lerpf(.069, .94, stocking):
				continue
			var ground: float = _world.height_at(at.x, at.y)
			if ground < 66.0:
				continue
			var gradient := Vector2(_world.height_at(at.x + 3.0, at.y) - ground,
				_world.height_at(at.x, at.y + 3.0) - ground) / 3.0
			if gradient.length_squared() > 1.74:
				continue
			var age := _rng.randf()
			var height := lerpf(4.6, 16.4, pow(age, .77)) * lerpf(.79, 1.12, stocking)
			var fir := variation + hollow * .48 + _rng.randf_range(-.35, .35) > .32
			var type := "forest_fir" if fir else "forest_pine"
			if row < 4 and age > .56:
				type = "pine"
			var tint: Color = SIERRA_CANOPY[_rng.randi_range(0, SIERRA_CANOPY.size() - 1)]
			var crown := _rng.randf_range(.40, .57) if fir else _rng.randf_range(.54, .73)
			_plant(type, at, height * crown, height, tint)
			if stocking > .68 and row < 13 and age > .51:
				var growth := at + Vector2.from_angle(_rng.randf_range(0.0, TAU)) * 4.5
				var sapling := _rng.randf_range(3.2, 6.6)
				_plant(type, growth, sapling * crown, sapling, SIERRA_CANOPY[2])
			if row < 7 and age < .48:
				_plant("scrub", at + gradient.normalized() * 3.4, 2.85, 1.1, SIERRA_CANOPY[0])

func _sierra_hollows(at: Vector2) -> float:
	var p := at - Vector2(5472.0, 620.0)
	var folds := cos(p.x * .042 - p.y * .029 + sin(p.y * .024) * 1.23)
	var washes := sin(p.x * .019 + p.y * .051)
	return .5 + folds * .31 + washes * .19

func _plant(type: String, at: Vector2, width: float, height: float, color: Color, yaw := INF) -> void:
	if not _planting.is_clear(at, width * .66):
		return
	var ground: float = _world.height_at(at.x, at.y)
	if ground < 3.2 or _world.outside_world(Vector3(at.x, ground, at.y)):
		return
	var rigid := type in ["stone", "ledge"]
	var burial := height * .36 if rigid else .17
	var rotation := _rng.randf_range(0.0, TAU) if yaw == INF else yaw + _rng.randf_range(-.31, .31)
	var tint := Color.WHITE.lerp(color, _rng.randf_range(.45, .87))
	_planting.add(type, Vector3(at.x, ground - burial, at.y), width, height, rotation, tint)

func _mesa(at: Vector2) -> bool:
	var transition := _stands.get_noise_2d(at.x * .24, at.y * .29) * 140.0
	return at.x > 5780.0 + transition and at.x < 6550.0 + transition
