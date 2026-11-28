extends Node3D
## Each block retains its skyline. Facade props and solid building bodies follow the rider.

const DETAIL_ENTER := 270.0
const DETAIL_EXIT := 335.0
const COLLIDER_ENTER := 165.0
const COLLIDER_EXIT := 225.0
const UPDATE_PERIOD := .20
const DETAILS_PER_FRAME := 2
const CITY_LIGHT_COUNT := 16
const CITY_LIGHT_DISTANCE := 94.0
const BOX := "box"
const GABLE := "gable"
const ROUND := "round"
const CONE := "cone"
const BALL := "ball"
const BRICK := "masonry"
const CONCRETE := "concrete"
const WINDOW := "window"
const STATION_PLAZA := "station_plaza"
const WINDOW_FRAME := "window_frame"
const CITY_TREE := "foliage"
const PORT_WALL := "harbor_clapboard"
const PORT_GLASS := "harbor_glazing"
const PORT_ROOF := "harbor_shingle"
const ADOBE := "adobe"
const ARCH := "stucco_arch"
const SHOP_GLASS := "shop_glass"
const SEAM_ROOF := "seam_roof"
const SEAM_PANEL := "seam_panel"
const SAWTOOTH := "sawtooth"
const CANVAS := "canvas"
const OPAL := "opal"
const TOWER_GLASS := "tower_glass"
const SHUTTER := "shutter"
const RUBBLE := "rubble"
const FACADE = preload("res://assets/coast/city_facade.gdshader")
const PORT_FINISH = preload("res://assets/coast/harbor_street.gdshader")
const PORT_WINDOWS = preload("res://assets/coast/harbor_windows.gdshader")
const PLASTER_SCAN = preload("res://assets/coast/city_apartment_modular_urban_apartments_facade_plaster_diff_1k.jpg")
const SHOP_WINDOW = preload("res://assets/coast/city_shop_window.gdshader")
const CityLandmarks = preload("res://scripts/city_landmarks.gd")
const TREE_SCENE = preload("res://assets/environment/island_tree_ride.scn")
const Planting = preload("res://assets/environment/roadside_planting.gd")
const DISTRICT_PLANTS := ["broadleaf", "pine", "scrub", "dry_grass", "stone"]
const GLASS := Color("#44585e")
const TRIM := Color("#d6c6ad")
const DARK := Color("#333e41")
const STEEL := Color("#65716d")
const BRONZE_PATINA := Color("#6f7d70")
const SIDEWALK_EDGES := [Vector2.UP, Vector2.LEFT, Vector2.DOWN, Vector2.RIGHT]
const HOUSE_BASES := {"harbor": RUBBLE, "mountain": RUBBLE, "desert": ADOBE,
	"industrial": BRICK, "metro": CONCRETE}
const STYLES := {
	"harbor": {"walls": ["#a47766", "#cec2a3", "#769895", "#a69678"], "roof": "#4e6065", "leaf": "#59764c"},
	"mountain": {"walls": ["#94765d", "#b9aa91", "#7f8165", "#a18170"], "roof": "#4b5750", "leaf": "#385e44"},
	"desert": {"walls": ["#bb8c72", "#d8b793", "#bfa689", "#ca9d80"], "roof": "#93604c", "leaf": "#74835a"},
	"industrial": {"walls": ["#935e4c", "#a29584", "#70796f", "#997363"], "roof": "#535c57", "leaf": "#566d4a"},
	"metro": {"walls": ["#b4ad9a", "#93988f", "#96786a", "#889a9b"], "roof": "#515e61", "leaf": "#4b754b"},
}
const STREET_FINISHES := {
	"harbor": {"joinery": "#466161", "base": "#79766a", "shade": "#526c68",
		"signs": ["The Net Loft", "Tide & Timber", "Harbor Provisions", "Quayside Bakery"]},
	"mountain": {"joinery": "#594a3a", "base": "#726757", "shade": "#545a44",
		"signs": ["Switchback Supply", "Juniper Coffee", "Summit Outfitters", "The Rail Mercantile"]},
	"desert": {"joinery": "#695648", "base": "#a78664", "shade": "#975f43",
		"signs": ["Mesa Ceramics", "Citrus Grocery", "La Sombra Cafe", "Suncrest Pantry"]},
	"industrial": {"joinery": "#3e4b46", "base": "#6d6258", "shade": "#565c55",
		"signs": ["Foundry Hardware", "Union Tool Repair", "Ironwood Printworks", "Alloy Supply"]},
	"metro": {"joinery": "#464c4c", "base": "#777369", "shade": "#465155",
		"signs": ["First Street Books", "Liberty Deli", "Union Florist", "Exchange Pharmacy"]},
}
const STREET_LAMP_TONES := {
	"harbor": Color("#f7d4a5"), "mountain": Color("#ffcc91"), "desert": Color("#f4c392"),
	"industrial": Color("#fbd198"), "metro": Color("#f6e5ce"),
}
# Each pair specifies a bay's use and its share of the frontage.
const SHOP_LAYOUTS := {
	"harbor": [
		[["display", 1.3], ["entry", .8], ["display", 1.05], ["panel", .65]],
		[["panel", .66], ["display", 1.42], ["display", 1.0], ["entry", .84]],
	],
	"mountain": [
		[["panel", .69], ["display", 1.22], ["entry", .86], ["display", 1.13]],
		[["entry", .8], ["display", 1.08], ["display", 1.29], ["panel", .72]],
	],
	"desert": [
		[["display", 1.13], ["entry", .79], ["display", 1.04], ["screen", .76]],
		[["screen", .74], ["display", 1.22], ["entry", .87], ["display", 1.06]],
	],
	"industrial": [
		[["loading", 1.26], ["entry", .69], ["display", 1.44]],
		[["display", 1.34], ["loading", 1.22], ["entry", .74]],
	],
	"metro": [
		[["display", 1.40], ["entry", .78], ["display", 1.22]],
		[["entry", .81], ["display", 1.23], ["panel", .66], ["display", .93]],
	],
}

class Block:
	var bounds: Rect2
	var origin: Vector3
	var root: Node3D
	var detail: Node3D
	var collision: StaticBody3D
	var skyline: Dictionary = {}
	var props: Dictionary = {}
	var solids: Array = []
	var sign_title := ""
	var sign_at := Vector3.ZERO
	var sign_yaw := 0.0
	var port_avenue := false
	var style := ""
	var access := PackedVector3Array()
	var frontage_signs: Array[Dictionary] = []
	var sidewalk_edges: Dictionary = {}
	var harbor_edge := Vector2.ZERO
	var variation: int

var _world: Node3D
var _blocks: Array[Block] = []
var _primitives: Dictionary = {}
var _vertex_material: StandardMaterial3D
var _finishes: Dictionary = {}
var _tree_basis := Transform3D.IDENTITY
var _tree_height := 1.0
var _tree_base := 0.0
var _elapsed := 0.0
var _rng := RandomNumberGenerator.new()
var _plants := Planting.new()
var _detail_queue: Array[Block]
var _lamp_mounts: Array[Dictionary]
var _streetlights: Array[SpotLight3D]
var _streetlight_sites: PackedInt32Array
var _evening := 0.0
var stream_revision := 0

func build(world: Node3D, cities: Array[Dictionary], segments: Array[Dictionary]) -> void:
	_world = world
	_prepare_meshes()
	# Register the storefront surfaces with the renderer during world creation.
	var storefront_materials := Node3D.new()
	storefront_materials.name = "StorefrontMaterials"
	storefront_materials.hide()
	var sample := [[Transform3D.IDENTITY, Color.WHITE]]
	_flush({SHOP_GLASS: sample, ARCH: sample, CANVAS: sample, SHUTTER: sample, OPAL: sample},
		storefront_materials, false)
	add_child(storefront_materials)
	var sidewalks := {}
	for segment: Dictionary in segments:
		if segment.category != "city":
			continue
		var points: PackedVector3Array = segment.points
		var midpoint := (points[0] + points[-1]) * .5
		sidewalks[Vector2(midpoint.x, midpoint.z)] = Vector2(float(segment.width) * .5, segment.sidewalk_width)
	for city: Dictionary in cities:
		var district := Node3D.new()
		district.name = city.id
		add_child(district)
		for zone: Dictionary in city.zones:
			_build_block(district, city, zone, sidewalks)
		_build_road_lamps(district, city, segments)
	_build_wayfinding(segments, cities)
	if DisplayServer.get_name() != "headless":
		_create_streetlights()

func _process(delta: float) -> void:
	_elapsed += delta
	if _elapsed >= UPDATE_PERIOD:
		_elapsed = 0.0
		var camera := get_viewport().get_camera_3d()
		if camera != null:
			update_streaming(camera.global_position)
	# Facades and street furniture can arrive in batches. Solid buildings must
	# be available immediately, so their collision bodies are handled below.
	for i: int in mini(DETAILS_PER_FRAME, _detail_queue.size()):
		_load_detail(_detail_queue.pop_front())
		stream_revision += 1

func update_streaming(at: Vector3) -> void:
	var flat := Vector2(at.x, at.z)
	_detail_queue.clear()
	for block: Block in _blocks:
		var offset := ((flat - block.bounds.get_center()).abs() - block.bounds.size * .5).max(Vector2.ZERO)
		var distance := offset.length_squared()
		if block.detail == null and distance <= DETAIL_ENTER * DETAIL_ENTER:
			_detail_queue.append(block)
		elif block.detail != null and distance > DETAIL_EXIT * DETAIL_EXIT:
			block.root.remove_child(block.detail)
			block.detail.queue_free()
			block.detail = null
			stream_revision += 1
		if block.collision == null and distance <= COLLIDER_ENTER * COLLIDER_ENTER:
			_load_collision(block)
			stream_revision += 1
		elif block.collision != null and distance > COLLIDER_EXIT * COLLIDER_EXIT:
			block.root.remove_child(block.collision)
			block.collision.queue_free()
			block.collision = null
			stream_revision += 1
	_detail_queue.sort_custom(func(a: Block, b: Block) -> bool:
		return a.origin.distance_squared_to(at) < b.origin.distance_squared_to(at))
	if _evening > .001 and not _streetlights.is_empty():
		_update_streetlights(at)

func _build_block(district: Node3D, city: Dictionary, zone: Dictionary, sidewalks: Dictionary) -> void:
	var block := Block.new()
	block.bounds = zone.bounds
	block.origin = _ground(block.bounds.get_center())
	block.root = Node3D.new()
	block.root.name = zone.id
	block.root.position = block.origin
	block.port_avenue = zone.id in ["beacon_harbor_2_1", "beacon_harbor_2_2"]
	block.variation = posmod(str(zone.id).hash(), 19)
	district.add_child(block.root)
	_blocks.append(block)
	_rng.seed = str(zone.id).hash()
	var style: String = city.style
	block.style = style
	var palette: Dictionary = STYLES[style]
	var site: Dictionary = zone.get("landmark", {})
	var residential: bool = site.is_empty() and zone.zone == "residential"
	if residential:
		var center := block.bounds.get_center()
		for side: Vector2 in SIDEWALK_EDGES:
			var midpoint := center + side * block.bounds.size * .5
			if sidewalks.has(midpoint):
				block.sidewalk_edges[side] = sidewalks[midpoint]
		if block.port_avenue:
			block.harbor_edge = Vector2(signf(float(city.center.x) - center.x), 0)
	if not site.is_empty():
		block.access = site.access
		_terminal(block, site, style, palette)
	else:
		match zone.zone:
			"residential": _residential(block, style, palette)
			"commercial": _commercial(block, style, palette)
			"industrial": _industrial(block, palette)
			"park": _park(block, style, palette)
	if residential:
		_residential_verge(block, palette)
	else:
		if style != "harbor":
			_streetscape(block, palette)
		_block_verges(block, palette)
	var city_bounds: Rect2 = city.bounds
	if is_equal_approx(block.bounds.position.y, city_bounds.position.y + 22.0):
		_first_street_frontage(block, city_bounds, palette)
	_flush(block.skyline, block.root, true)
	block.skyline.clear()

func _residential(block: Block, style: String, palette: Dictionary) -> void:
	var avenue_side := 1.0 if block.bounds.get_center().x < 4896.0 else -1.0
	for row: float in [-26.0, 26.0]:
		for column: float in [-28.0, 0.0, 28.0]:
			var at := Vector2(column + _rng.randf_range(-2.0, 2.0), row)
			var home := Vector3(_rng.randf_range(9.0, 13.0), _rng.randf_range(4.5, 7.5), 11.0)
			var yaw := PI if row > 0.0 else 0.0
			var roof := Color(palette.roof)
			var wall := _wall(palette)
			var faces_avenue := block.port_avenue and column * avenue_side > 0.0
			if faces_avenue:
				yaw = -avenue_side * PI * .5
				if row > 0.0:
					wall = Color("#a8a08a") if avenue_side > 0.0 else Color("#71817d")
					roof = Color("#4c5754") if avenue_side > 0.0 else Color("#665348")
				else:
					wall = Color("#976d5f") if avenue_side > 0.0 else Color("#929381")
			if style == "metro":
				home = Vector3(16, _rng.randf_range(14.0, 29.0), 14)
			if style == "desert":
				home.y = _rng.randf_range(3.9, 5.5)
			_building(block, at, home, wall, roof, yaw, style in ["mountain", "harbor", "industrial"],
				Color.TRANSPARENT, true)
			var tree_at := at + Vector2(9.0, -signf(row) * 13.0)
			_tree(block, tree_at, style, Color(palette.leaf))
			if block.port_avenue:
				_port_house_lot(block, at, home, yaw, signf(column))

func _commercial(block: Block, style: String, palette: Dictionary) -> void:
	for row: float in [-23.0, 23.0]:
		for column: float in [-23.0, 23.0]:
			var at := Vector2(column, row)
			var size := Vector3(26, _rng.randf_range(6.0, 12.0), 24)
			var yaw := PI if row > 0.0 else 0.0
			if style == "metro":
				size.y = _rng.randf_range(30.0, 67.0) if row < 0.0 else _rng.randf_range(16.0, 42.0)
				size.x = 22.0
			var wall := _wall(palette)
			var shade := Color.TRANSPARENT
			if style != "metro" or size.y < 38.0:
				shade = _wall(palette).darkened(.18)
			_building(block, at, size, wall, Color(palette.roof), yaw, style == "mountain", shade)
			if style == "metro" and size.y >= 38.0:
				block.solids.append([BOX, _base(block, at) + Vector3.UP * (size.y + 4.0),
					Vector3(16, 8, 18), 0.0])
	for x: float in [-24.0, 0.0, 24.0]:
		_tree(block, Vector2(x, 0), style, Color(palette.leaf))

func _industrial(block: Block, palette: Dictionary) -> void:
	for x: float in [-23.0, 23.0]:
		_building(block, Vector2(x, 9), Vector3(29, _rng.randf_range(7.5, 11.0), 35),
			_wall(palette), Color(palette.roof), 0.0, false)
		_container(block, Vector2(x - 8.0, -24.0), _wall(palette), 0.0)
		_container(block, Vector2(x + 7.0, -24.0), _wall(palette), PI * .5)
		_yard_tank(block, Vector2(x, 32), 5.2, 7.5)

func _park(block: Block, style: String, palette: Dictionary) -> void:
	var edge := Color("#9c885f") if style == "desert" else Color("#68784b")
	_place(block, false, BOX, _base(block, Vector2.ZERO) + Vector3.UP * .015, Vector3(64, .07, 60), edge)
	for z: float in [-23.0, 18.0]:
		for x: float in [-26.0, -13.0, 13.0, 26.0]:
			_tree(block, Vector2(x, z), style, Color(palette.leaf))
	_place(block, true, BOX, _base(block, Vector2.ZERO) + Vector3.UP * .075, Vector3(3.8, .08, 53), TRIM)
	_place(block, true, BOX, _base(block, Vector2.ZERO) + Vector3.UP * .08, Vector3(51, .08, 3.8), TRIM)
	for x: float in [-8.0, 8.0]:
		_lamp(block, Vector2(x, 0))

func _terminal(block: Block, site: Dictionary, style: String, palette: Dictionary) -> void:
	# All footprints start beyond the access and leave room to turn out of the bay.
	var front := Vector2(0, 5)
	var paved_at := Vector2(0, -13)
	_place(block, false, STATION_PLAZA, _base(block, paved_at) + Vector3.UP * .02,
		Vector3(25, .04, 15), Color("#a7a29a"))
	match site.job_kind:
		"market":
			var size := Vector3(45, 8, 24)
			_building(block, front, size, _wall(palette), Color(palette.roof), 0.0, style == "mountain")
			for x: float in [-29.0, 29.0]:
				_tree(block, Vector2(x, -9), style, Color(palette.leaf))
		"depot":
			_building(block, front, Vector3(45, 12, 27), _wall(palette), Color(palette.roof), 0.0, false)
			for x: float in [-27.0, 27.0]:
				_container(block, Vector2(x, -16), _wall(palette), PI * .5)
			if style in ["harbor", "industrial"]:
				_crane(block, Vector2(26, 23))
		"landmark":
			_landmark(block, front, style, palette)
			var pavilion := _base(block, Vector2(-30.0, 13.0))
			if _lot_clear(block, pavilion, 5.55):
				_street_shelter(block, Transform3D(Basis(Vector3.UP, PI * .5), pavilion))
	_lamp(block, Vector2(-11, -23))
	_lamp(block, Vector2(11, -23))
	block.sign_title = site.title
	block.sign_at = _base(block, Vector2(0, -11)) + Vector3(0, 2.7, 0)
	block.sign_yaw = PI
	_place(block, true, BOX, block.sign_at + Vector3(0, 0, .14), Vector3(7.3, .82, .23), DARK)
	for x: float in [-3.1, 3.1]:
		_place(block, true, BOX, block.sign_at + Vector3(x, -.95, .14), Vector3(.11, 2.1, .11), STEEL)
	if site.job_kind in ["depot", "market"]:
		_passenger_forecourt(block, site, palette, front.y - (13.5 if site.job_kind == "depot" else 12.0))

func _passenger_forecourt(block: Block, site: Dictionary, palette: Dictionary, face: float) -> void:
	var bay := Transform3D(Basis(Vector3.UP, site.yaw), Vector3(site.at) - block.origin)
	var paint := Color("#b9dcd0")
	var teal := Color("#42c8b9")
	for side: float in [-1.0, 1.0]:
		# 永久漆线位于任务青色角标外侧，前端中央留开口。
		_sidewalk_piece(BOX, Vector3(side * 1.69, .077, 0), Vector3(.10, .008, 5.48), paint, block, bay)
		_sidewalk_piece(BOX, Vector3(side * 1.39, .077, 2.71), Vector3(.52, .008, .10), paint, block, bay)
		var post := bay * Vector3(side * 5.35, 0, 3.0)
		post = _base(block, Vector2(post.x, post.z))
		if _lot_clear(block, post, .21):
			_place(block, true, ROUND, post + Vector3.UP * .31, Vector3(.26, .62, .26), DARK)
			_place(block, true, ROUND, post + Vector3.UP * .52, Vector3(.27, .085, .27), teal)
		var bed := _base(block, Vector2(side * 20.2, face - 1.95))
		if _lot_clear(block, bed, 1.58):
			var stone := Color(STREET_FINISHES[block.style].base)
			_place(block, true, RUBBLE, bed + Vector3.UP * .22, Vector3(2.88, .44, .98), stone)
			_place(block, true, BOX, bed + Vector3.UP * .45, Vector3(2.95, .10, 1.04), stone.lightened(.13))
			_place(block, true, "scrub", bed + Vector3.UP * .47, Vector3(2.62, .70, .90),
				Color.WHITE.lerp(Color(palette.leaf), .38))
	_sidewalk_piece(BOX, Vector3(0, .077, -2.71), Vector3(3.28, .008, .10), paint, block, bay)
	var pole := bay.translated_local(Vector3(6.1, 0, -.65))
	pole.origin = _base(block, Vector2(pole.origin.x, pole.origin.z))
	if _lot_clear(block, pole.origin, .65):
		preload("res://scripts/sidewalk_furniture.gd").passenger_sign(_sidewalk_piece.bind(block, pole))
	var hood := block.sign_at + Vector3(0, .52, -.11)
	_place(block, true, BOX, hood, Vector3(7.5, .12, .54), DARK)
	_place(block, true, OPAL, hood + Vector3(0, -.08, -.18), Vector3(6.92, .06, .09), Color("#dfb780"))

func _landmark(block: Block, at: Vector2, style: String, palette: Dictionary) -> void:
	var base := _base(block, at)
	match style:
		"harbor":
			_place(block, false, ROUND, base + Vector3.UP, Vector3(14, 2, 14), TRIM, 0.0, true)
			_place(block, false, ROUND, base + Vector3.UP * 9.0, Vector3(6.6, 16, 6.6), Color("#e2d5b7"), 0.0, true)
			for y: float in [6.1, 12.8]:
				_place(block, false, ROUND, base + Vector3.UP * y, Vector3(6.69, 2.2, 6.69), Color("#a26452"))
			_place(block, false, ROUND, base + Vector3.UP * 19.0, Vector3(8.3, 1.3, 8.3), DARK)
			_place(block, false, ROUND, base + Vector3.UP * 20.6, Vector3(4.95, 2.2, 4.95), Color("#4d5651"))
			_place(block, false, CONE, base + Vector3.UP * 23.0, Vector3(7.2, 3.4, 7.2), Color("#805446"))
		"mountain":
			_building(block, at, Vector3(43, 7, 20), Color("#997252"), Color("#485641"), 0.0, true)
			_place(block, false, BOX, base + Vector3.UP * 10.5, Vector3(8, 14, 8), TRIM, 0.0, true)
			_place(block, false, CONE, base + Vector3.UP * 20.0, Vector3(10, 5, 10), Color("#435248"))
		"desert":
			_building(block, at, Vector3(29, 8, 22), Color("#e0bd98"), Color("#ae644d"), 0.0, false)
			for x: float in [-12.0, 12.0]:
				_place(block, false, BOX, base + Vector3(x, 8, -4), Vector3(6, 16, 7),
					Color("#e2c7a4"), 0.0, true)
				_place(block, false, BALL, base + Vector3(x, 16, -4), Vector3(7, 5, 7), Color("#b77658"))
			_place(block, false, GABLE, base + Vector3(0, 9.5, 0), Vector3(15, 3, 16), Color("#b2765d"))
		"industrial":
			_building(block, at, Vector3(42, 11, 25), Color("#9a604c"), Color("#595d58"), 0.0, false)
			for x: float in [-16.0, 16.0]:
				_place(block, false, ROUND, base + Vector3(x, 15.0, 9), Vector3(4.5, 30, 4.5),
					Color("#7a5547"), 0.0, true)
				_place(block, false, ROUND, base + Vector3(x, 29.0, 9), Vector3(5.4, 1.7, 5.4), DARK)
			_yard_tank(block, at + Vector2(26, 8), 7.0, 10.0)
		"metro":
			_building(block, at + Vector2(0, 5), Vector3(44, 16, 23), Color("#bdb6a0"), STEEL, 0.0, false)
			_place(block, false, BOX, base + Vector3(0, 24, 8), Vector3(22, 44, 17), Color("#aaa99f"), 0.0, true)
			_place(block, false, BOX, base + Vector3(0, 47.5, 8), Vector3(15, 5, 13), Color("#c4bdab"), 0.0, true)
			for x: float in [-16.0, -8.0, 0.0, 8.0, 16.0]:
				_place(block, false, ROUND, base + Vector3(x, 6.5, -11), Vector3(1.7, 13, 1.7),
					Color("#d4cab6"), 0.0, true)
			_place(block, false, BOX, base + Vector3(0, 13.6, -11), Vector3(40, 1.6, 5), TRIM)
	CityLandmarks.new().build(style, func(kind: String, offset: Vector3, size: Vector3, color: Color,
			detailed: bool, yaw: float, tilt: Vector3) -> void:
		_place(block, detailed, kind, base + offset, size, color, yaw, false, tilt))
	for x: float in [-28.0, 28.0]:
		_tree(block, at + Vector2(x, -11), style, Color(palette.leaf))

func _building(block: Block, at: Vector2, size: Vector3, wall: Color, roof: Color, yaw: float,
		gable: bool, shade := Color.TRANSPARENT, residential := false) -> void:
	var base := _base(block, at)
	var variant := posmod(roundi(at.x * 13.0 + at.y * 31.0) + block.variation, 4)
	var facade_kind := CONCRETE if size.y > 20.0 or wall.s < .20 else BRICK
	if block.port_avenue:
		facade_kind = PORT_WALL
	elif block.style == "desert":
		facade_kind = ADOBE
	var center := base + Vector3.UP * (size.y * .5)
	var outer_wall := PORT_WALL if block.style == "harbor" else facade_kind
	var tint := wall
	if block.style == "harbor" and not block.port_avenue:
		tint = wall.lerp(Color("#8a8b7b"), .23)
	elif block.style == "industrial":
		tint = wall.lerp(Color("#746358"), .29)
	if residential and block.style == "mountain":
		outer_wall = PORT_WALL if variant % 2 == 0 else CONCRETE
		var timber_tones := [Color("#777e6d"), Color("#b3a88c"), Color("#937e65"), Color("#9b9d8b")]
		tint = tint.lerp(timber_tones[variant], .83)
	_place(block, false, outer_wall, center, size, tint, yaw)
	block.solids.append([facade_kind, center, size, yaw])
	if residential:
		var footing := Color(STREET_FINISHES[block.style].base).lerp(wall, .16)
		var plinth_height := .78 if block.style == "metro" else .59
		var plinth := Vector3(size.x + .19, plinth_height, size.z + .19)
		_place(block, false, HOUSE_BASES[block.style], base + Vector3.UP * (plinth_height * .5 - .035),
			plinth, footing, yaw)
		_place(block, false, BOX, base + Vector3.UP * (plinth_height - .027),
			Vector3(size.x + .25, .082, size.z + .25), footing.lightened(.13), yaw)
	else:
		var plinth := Vector3(size.x + .24, .44, size.z + .24)
		_place(block, false, HOUSE_BASES[block.style], base + Vector3.UP * .20, plinth,
			Color(STREET_FINISHES[block.style].base).lerp(wall, .17), yaw)
	if gable:
		var roof_kind := GABLE
		var pitch := 2.4
		if block.style == "harbor":
			roof_kind = PORT_ROOF
			pitch = 2.65 + variant * .32
		elif block.style == "mountain":
			roof_kind = SEAM_ROOF
			pitch = 2.80 + variant * .37
		elif block.style == "industrial":
			roof_kind = SEAM_ROOF
			pitch = 2.16 + variant * .29
		_place(block, false, roof_kind, base + Vector3.UP * (size.y + pitch * .5),
			Vector3(size.x + .78, pitch, size.z + .88), roof, yaw)
		if not block.port_avenue:
			_eaves(block, base, size, yaw, wall.lerp(roof, .32).lerp(TRIM, .30))
	else:
		_place(block, false, BOX, base + Vector3.UP * (size.y + .14),
			Vector3(size.x + .3, .28, size.z + .3), roof, yaw)
		for side: float in [-1.0, 1.0]:
			var lip := Vector3(0.0,size.y+.44,side*size.z*.50).rotated(Vector3.UP,yaw)
			_place(block, false, BOX, base+lip, Vector3(size.x+.39,.54,.24), wall.lightened(.13), yaw)
			lip = Vector3(side*size.x*.50,size.y+.44,0.0).rotated(Vector3.UP,yaw)
			_place(block, false, BOX, base+lip, Vector3(.24,.54,size.z+.39), wall.lightened(.13), yaw)
		if size.x >= 17.0 and block.style != "industrial" and not (block.style == "metro" and size.y >= 38.0):
			_place(block, false, BOX, base+Vector3.UP*(size.y+1.45), Vector3(4.7,2.3,5.8),
				roof.lightened(.11), yaw)
	var columns := clampi(floori(size.x / 3.8), 2, 11)
	var floors := clampi(floori(size.y / 3.35), 1, 19)
	var tower := block.style == "metro" and floors >= 4
	if tower and variant % 2 == 0:
		columns = clampi(roundi(size.x / 2.45), 3, 11)
	var step := size.x / float(columns + 1)
	var rise := size.y / float(floors)
	var trim := wall.lightened(.18).lerp(TRIM,.29)
	var side_bays := clampi(floori(size.z/4.25),2,8)
	var window_kind := PORT_GLASS if block.style == "harbor" else WINDOW
	var shop := size.x > 18.0 or (tower and floors < 9 and variant == 1 and block.access.is_empty())
	var yard := shop and size.z >= 26.0 and block.style in ["harbor", "industrial"]
	var banded := shop and variant % 2 == 1 and block.style in ["industrial", "metro"]
	var frame := Transform3D(Basis(Vector3.UP, yaw), base)
	_roof_profile(block, frame, size, tint, roof, variant, gable)
	if not gable:
		_rooftop_equipment(block, frame, size, roof, trim, variant)
	var street_side := signf(at.x) * signf(cos(yaw))
	var wrap := shop and not yard and absf(at.x) > 15.0 and block.access.is_empty()
	var wrap_span := minf(13.4, size.z * .67)
	var wrap_center := -size.z * .145
	var entry_width := minf(2.9, size.x * .28)
	var entry_x := 0.0
	var house := residential and not shop
	var rotated_to_avenue := absf(frame.basis.z.x) > .5
	var side_entry := house and absf(at.x) > 24.0 and not rotated_to_avenue
	var cross_street_entry := house and rotated_to_avenue
	var cross_street_side := signf(at.y * frame.basis.x.z)
	var porch_bay := side_bays - 1
	var cross_bay := floori(float(side_bays) * .5)
	if house:
		entry_width = 1.24 + .14 * (variant % 2)
		entry_x = (float(variant % 3) - 1.0) * .62
	for floor_index: int in floors:
		var y := rise * (float(floor_index) + (.66 if yard else .55))
		for column: int in columns:
			var x := -size.x * .5 + step * float(column + 1)
			var glazing := GLASS.darkened(.23 - float((floor_index * 5 + column + variant) % 4) * .072)
			var window := _window_size(block.style, step, rise, variant, tower, yard)
			if tower and variant == 2 and column % 3 == 1:
				window.x *= .67
				x -= step * .084
			var back := Vector3(x,y,size.z*.5+.11).rotated(Vector3.UP,yaw)
			_place(block, true, window_kind, base + back, window, glazing.darkened(.14), yaw)
			_window_surround(block, base + back, window, yaw, trim, 1.0, floor_index)
			if floor_index == 0:
				if house and columns <= 3:
					x = signf(x) * size.x * (.31 if variant % 2 == 0 else .34)
				var opening := (entry_width + window.x) * .5 + .24 if house else 1.18
				if shop or absf(x - entry_x) < opening:
					continue
			elif banded:
				if column % 2 == 1:
					continue
				if column + 1 < columns:
					x += step * .5
					window.x = step * 1.61
				glazing = glazing.lerp(Color("#57636a"), .51)
			var front := frame * Vector3(x, y, -size.z * .5 - .11)
			_place(block, true, window_kind, front, window, glazing, yaw)
			_window_surround(block, front, window, yaw, trim, -1.0, floor_index)
		for side: float in [-1.0, 1.0]:
			for bay: int in side_bays:
				var z := -size.z*.5+size.z*(float(bay)+.5)/float(side_bays)
				if floor_index == 0 and wrap and side == street_side and absf(z - wrap_center) < wrap_span * .5 + 1.1:
					continue
				if floor_index == 0 and ((side_entry and side == street_side and bay == porch_bay)
						or (cross_street_entry and side == cross_street_side and bay == cross_bay)):
					continue
				var side_at := Vector3(side*(size.x*.5+.105), y, z).rotated(Vector3.UP,yaw)
				var side_window := _window_size(block.style, size.z / side_bays, rise, variant, tower, yard)
				var value := .06 * float((bay + floor_index) % 3) + (.23 if block.style != "harbor" else .0)
				_place(block, true, window_kind, base + side_at, side_window, GLASS.darkened(value), yaw+PI*.5)
				_window_surround(block, base + side_at, side_window, yaw + PI * .5, trim, side, floor_index)
		if floor_index == 0 or (floors > 5 and floor_index % 4 == 2):
			var cornice := Vector3(size.x+.35,.19,size.z+.35)
			_place(block, false, BOX, base+Vector3.UP*(rise*(floor_index+1)-.29), cornice, trim, yaw)
			_place(block, true, BOX, base + Vector3.UP * (rise * (floor_index + 1) - .17),
				Vector3(size.x + .59, .075, size.z + .59), trim.lightened(.13), yaw)
	var finishes: Dictionary = STREET_FINISHES[block.style]
	if shop:
		_shopfront(block, frame, -size.z * .5, size.x, finishes, tint, shade, variant, false, yard)
		if wrap:
			var wrap_yaw := yaw - street_side * PI * .5
			var wrap_frame := Transform3D(Basis(Vector3.UP, wrap_yaw), frame * Vector3(0, 0, wrap_center))
			_shopfront(block, wrap_frame, -size.x * .5, wrap_span, finishes, tint, shade, variant, true, false)
			_shop_corner(block, frame, size, -street_side, Color(finishes.base))
		if not tower:
			_commercial_wall_trim(block, frame, size, tint, trim, outer_wall, variant)
		if residential:
			var frontage := Transform3D(frame.basis, frame * Vector3(0, 0, -size.z * .5))
			_lot_paving(block, frontage, 0.0, .22, _frontage_room(block, frontage) + .015,
				size.x * .73, Color(finishes.base).lerp(TRIM, .46))
	elif house:
		var frontage := Transform3D(frame.basis, frame * Vector3(entry_x, 0, -size.z * .5))
		var span := minf(8.9, size.x * (.67 if side_entry or variant % 2 == 0 else .81))
		_house_frontage(block, frontage, span, entry_width, trim, roof, variant)
		if side_entry or cross_street_entry:
			var side := street_side if side_entry else cross_street_side
			var bay := porch_bay if side_entry else cross_bay
			var side_yaw := yaw - side * PI * .5
			var z := size.z * ((float(bay) + .5) / side_bays - .5)
			var threshold := frame * Vector3(side * size.x * .5, 0, z)
			var secondary := Transform3D(Basis(Vector3.UP, side_yaw), threshold)
			_house_frontage(block, secondary, minf(7.6, size.z * .70), 1.20, trim, roof, variant + 1)
			var return_side := street_side if side_entry else -cross_street_side
			var return_face := frame * Vector3(return_side * size.x * .15, 0, size.z * .5)
			var return_frame := Transform3D(Basis(Vector3.UP, yaw + PI), return_face)
			if cross_street_entry:
				var inside := frame * Vector3(return_side * size.x * .5, 0, -size.z * .09)
				return_frame = Transform3D(Basis(Vector3.UP, yaw - return_side * PI * .5), inside)
			_house_porch(block, return_frame, minf(8.0, (size.x if side_entry else size.z) * .73),
				1.74, trim, roof, variant + 2, true)
		elif absf(at.x) < 4.0 and block.style != "metro" and variant != 0:
			var drive_side := -1.0 if variant % 2 == 0 else 1.0
			var drive_room := _frontage_room(block, frontage)
			var paving := Color(finishes.base).lerp(DARK, .20)
			_lot_paving(block, frontage, drive_side * (size.x * .5 + 1.89) - entry_x,
				-2.7, drive_room + .015, 3.02, paving)
	else:
		var door := frame * Vector3(entry_x, 1.22, -size.z * .5 - .15)
		_entry(block, door, entry_width, yaw, trim)
	if not residential and not block.port_avenue:
		_side_foundations(block, base, size, yaw, wall, trim)
	if floors >= 2 and not tower and (variant != 3 or shop):
		_facade_utilities(block, frame, size, rise, variant, roof, gable)
	if tower:
		_tower_order(block, frame, size, tint, trim, variant)

func _roof_profile(block: Block, frame: Transform3D, size: Vector3, wall: Color, roof: Color,
		variant: int, gable: bool) -> void:
	var yaw := frame.basis.get_euler().y
	match block.style:
		"harbor":
			if gable:
				var dormers := [-.23, .23] if variant < 2 else [.16]
				for step: float in dormers:
					var at := Vector3(step * size.x, size.y + 1.93, -size.z * .29)
					_place(block, false, PORT_WALL, frame * at, Vector3(1.68, 1.89, 2.06),
						wall.lerp(TRIM, .58), yaw)
					_place(block, false, PORT_ROOF, frame * (at + Vector3.UP * 1.18),
						Vector3(1.96, .73, 2.33), roof, yaw)
					_place(block, false, PORT_GLASS, frame * (at + Vector3(0, .26, -1.08)),
						Vector3(.98, .96, .11), GLASS, yaw)
			elif size.x >= 22.0:
				var at := Vector3(0, size.y + .98, -size.z * .5 + .15)
				_place(block, false, PORT_WALL, frame * at, Vector3(size.x * .83, 1.39, .54), wall, yaw)
				_place(block, false, BOX, frame * (at + Vector3.UP * .73),
					Vector3(size.x * .84, .18, .70), roof.lightened(.14), yaw)
		"mountain":
			if size.x >= 18.0 and block.access.is_empty():
				var cap := Vector3(0, size.y + 2.27, -size.z * .32)
				_place(block, false, PORT_WALL, frame * cap, Vector3(4.94, 2.48, 4.15),
					wall.darkened(.22), yaw)
				_place(block, false, SEAM_ROOF, frame * (cap + Vector3.UP * 1.64),
					Vector3(5.28, 1.07, 4.56), roof, yaw)
				_place(block, false, WINDOW, frame * (cap + Vector3(0, .39, -2.10)),
					Vector3(3.45, .99, .13), GLASS, yaw)
		"desert":
			if not block.access.is_empty() or variant == 3:
				return
			var at := Vector3(0, size.y + .73, -size.z * .5 + .17)
			var span := size.x * (.59 + variant * .12)
			_place(block, false, ADOBE, frame * at, Vector3(span, 1.14, .61), wall.lightened(.07), yaw)
			_place(block, false, BOX, frame * (at + Vector3.UP * .60),
				Vector3(span + .22, .18, .71), roof.lerp(wall, .37), yaw)
		"industrial":
			if gable or size.x < 25.0:
				return
			var bay := size.x / 3.0
			for tooth: int in [-1, 0, 1]:
				var height := 2.9 + variant * .37
				var at := Vector3(tooth * bay, size.y + .29 + height * .5, 0)
				_place(block, false, SAWTOOTH, frame * at,
					Vector3(bay + .09, height, size.z + .39), roof, yaw)
				_place(block, false, TOWER_GLASS, frame * (at + Vector3(bay * .26, -.15, -size.z * .5 - .207)),
					Vector3(bay * .38, height * .39, .10), GLASS.darkened(.14), yaw)
		"metro":
			if size.y < 38.0:
				return
			var tier := Vector3(16.0, 8.0, 18.0)
			var at := Vector3(0, size.y, 0)
			_place(block, false, CONCRETE, frame * (at + Vector3.UP * 4.0),
				tier, wall.darkened(.095), yaw)
			for side: float in [-1.0, 1.0]:
				_place(block, false, TOWER_GLASS,
					frame * (at + Vector3(0, 4.21, side * (tier.z * .5 + .06))),
					Vector3(tier.x * .82, 6.66, .17), GLASS, yaw)
				_place(block, false, TOWER_GLASS,
					frame * (at + Vector3(side * (tier.x * .5 + .06), 4.21, 0)),
					Vector3(tier.z * .83, 6.66, .17), GLASS, yaw + PI * .5)
			_place(block, false, BOX, frame * (at + Vector3.UP * 8.23),
				Vector3(16.58, .58, 18.50), roof.lerp(wall, .28), yaw)
			var crown := 2.40 if variant % 2 == 0 else 4.85
			_place(block, false, BOX, frame * (at + Vector3.UP * (8.41 + crown * .5)),
				Vector3(10.4, crown, 10.7), roof.lerp(BRONZE_PATINA, .50), yaw)
			_place(block, false, BOX, frame * (at + Vector3.UP * (8.43 + crown)),
				Vector3(10.68, .22, 10.98), roof.lightened(.17), yaw)

func _window_size(style: String, bay: float, rise: float, variant: int, tower: bool, yard: bool) -> Vector3:
	var ratios := Vector2(.70, .53)
	match style:
		"harbor": ratios = Vector2(.61 if variant % 2 == 0 else .71, .56)
		"mountain": ratios = Vector2(.57, .59)
		"desert": ratios = Vector2(.51 if variant % 2 == 0 else .65, .42)
		"industrial": ratios = Vector2(.80, .39 if yard else .51)
		"metro":
			ratios = Vector2(.52, .63) if tower and variant % 2 == 0 else Vector2(.84, .48)
	return Vector3(minf(bay * ratios.x, 3.36), minf(rise * ratios.y, 2.32), .11)

func _eaves(block: Block, base: Vector3, size: Vector3, yaw: float, fascia: Color) -> void:
	var frame := Transform3D(Basis(Vector3.UP, yaw), base)
	for side: float in [-1.0, 1.0]:
		var edge := side * (size.z * .5 + .26)
		_place(block, false, BOX, frame * Vector3(0, size.y + .02, edge),
			Vector3(size.x + .76, .15, .16), fascia, yaw)
		_place(block, true, BOX, frame * Vector3(0, size.y + .067, edge + side * .079),
			Vector3(size.x + .72, .087, .096), fascia.darkened(.45), yaw)
		var pipe_x := side * (size.x * .5 - .23)
		var pipe_z := side * (size.z * .5 + .082)
		var zinc := fascia.lerp(STEEL, .71).darkened(.24)
		_place(block, true, ROUND, frame * Vector3(pipe_x, size.y * .5 + .13, pipe_z),
			Vector3(.079, size.y - .18, .079), zinc, yaw)
		_place(block, true, BOX, frame * Vector3(pipe_x, size.y - .02, pipe_z + side * .099),
			Vector3(.096, .094, .265), zinc, yaw)
		for height: float in [.89, size.y - .56]:
			_place(block, true, ROUND, frame * Vector3(pipe_x, height, pipe_z),
				Vector3(.095, .080, .095), zinc.lightened(.19), yaw)
	if size.x < 18.0:
		var ridge := frame * Vector3(size.x * -.19, size.y + 2.62, 0.0)
		_place(block, false, BRICK, ridge, Vector3(.62, .81, .72), fascia.darkened(.25), yaw)
		_place(block, false, BOX, ridge + Vector3.UP * .41,
			Vector3(.77, .12, .86), fascia.darkened(.38), yaw)

func _rooftop_equipment(block: Block, frame: Transform3D, size: Vector3, roof: Color,
		trim: Color, variant: int) -> void:
	var roof_frame := frame.translated_local(Vector3.UP * size.y)
	var coping := roof.lerp(trim, .65)
	for side: float in [-1.0, 1.0]:
		_sidewalk_piece(BOX, Vector3(0, .77, side * size.z * .50),
			Vector3(size.x + .53, .13, .40), coping, block, roof_frame)
		_sidewalk_piece(BOX, Vector3(side * size.x * .50, .77, 0),
			Vector3(.40, .13, size.z - .40), coping, block, roof_frame)
	if block.style == "industrial" and size.x >= 25.0:
		return
	var equipment := Color("#a3a69c").lerp(roof, .44)
	var large_service_roof := size.x >= 17.0 and block.style != "industrial" \
		and not (block.style == "metro" and size.y >= 38.0)
	for side: float in [-1.0, 1.0]:
		var at := Vector3(side * size.x * .31, .90, size.z * .23)
		_cooling_unit(block, roof_frame.translated_local(at), Vector3(2.17, .96, 1.42), equipment, large_service_roof)
		_sidewalk_piece(BOX, at + Vector3(-side * 1.68, -.40, .12),
			Vector3(1.34, .37, .59), equipment.darkened(.19), block, roof_frame)
	if size.x >= 15.0 and size.y >= 8.0 and variant % 2 == 0 and size.y < 38.0:
		_water_tower(block, roof_frame.translated_local(Vector3(-size.x * .27, .28, -size.z * .26)),
			variant == 2 and block.style != "harbor")
	if variant != 0 and size.y >= 10.0:
		var aerial := Vector3(size.x * .29, .28, -size.z * .24)
		if block.style == "metro" and size.y >= 38.0:
			aerial = Vector3(2.95, 8.54 + (2.40 if variant % 2 == 0 else 4.85), 1.2)
		_roof_aerial(block, roof_frame.translated_local(aerial))

func _cooling_unit(block: Block, frame: Transform3D, size: Vector3, paint: Color, skyline := false) -> void:
	var yaw := frame.basis.get_euler().y
	var grille := paint.darkened(.59)
	_place(block, not skyline, BOX, frame.origin, size, paint, yaw)
	_sidewalk_piece(BOX, Vector3(0, size.y * .52, 0), Vector3(size.x * 1.04, .08, size.z * 1.05),
		paint.lightened(.18), block, frame)
	_sidewalk_piece(BOX, Vector3(0, -.01, -size.z * .51), Vector3(size.x * .84, size.y * .70, .046),
		grille, block, frame)
	for slat: int in 4:
		_sidewalk_piece(BOX, Vector3(0, size.y * (-.25 + slat * .16), -size.z * .54),
			Vector3(size.x * .80, .034, .033), paint, block, frame)

func _water_tower(block: Block, frame: Transform3D, steel: bool) -> void:
	var tank := Color("#778582") if steel else Color("#856449")
	var band := Color("#414a47")
	_sidewalk_piece(ROUND, Vector3(0, 2.88, 0), Vector3(2.57, 2.00, 2.57), tank, block, frame)
	_sidewalk_piece(ROUND, Vector3(0, 3.94, 0), Vector3(2.83, .16, 2.83), band, block, frame)
	_sidewalk_piece(ROUND, Vector3(0, 4.07, 0), Vector3(2.43, .14, 2.43), tank.darkened(.29), block, frame)
	for height: float in [1.97, 2.51, 3.13, 3.70]:
		_sidewalk_piece(ROUND, Vector3(0, height, 0), Vector3(2.64, .073, 2.64), band, block, frame)
	for z: float in [-.82, .82]:
		for x: float in [-.82, .82]:
			_sidewalk_piece(BOX, Vector3(x, .95, z), Vector3(.16, 1.91, .16), band, block, frame)
		_place(block, true, BOX, frame * Vector3(0, .94, z), Vector3(.092, 2.26, .089),
			band, frame.basis.get_euler().y, false, Vector3(0, 0, signf(z) * .69))

func _roof_aerial(block: Block, frame: Transform3D) -> void:
	var yaw := frame.basis.get_euler().y
	var zinc := Color("#8c9992")
	for side: float in [-1.0, 1.0]:
		_place(block, true, BOX, frame * Vector3(side * .32, 1.11, 0), Vector3(.065, 2.24, .079),
			zinc, yaw, false, Vector3(0, 0, side * .23))
	for height: float in [.25, .83, 1.43, 1.99]:
		_sidewalk_piece(BOX, Vector3(0, height, 0), Vector3(.98 - height * .44, .058, .10), zinc, block, frame)
	_sidewalk_piece(ROUND, Vector3(0, 2.32, 0), Vector3(.069, 1.17, .069), zinc, block, frame)
	_sidewalk_piece(BOX, Vector3(0, 2.69, 0), Vector3(1.32, .049, .049), DARK, block, frame)
	_sidewalk_piece(BOX, Vector3(0, 2.48, 0), Vector3(.86, .044, .044), zinc, block, frame)

func _facade_utilities(block: Block, frame: Transform3D, size: Vector3, rise: float,
		variant: int, roof: Color, gable: bool) -> void:
	var side := -1.0 if variant % 2 == 0 else 1.0
	var paint := Color("#b3b4a5").lerp(roof, .37)
	var back := Transform3D(frame.basis.rotated(Vector3.UP, PI),
		frame * Vector3(side * size.x * .31, rise * 1.17, size.z * .5 + .24))
	_cooling_unit(block, back, Vector3(1.13, .49, .43), paint)
	for offset: float in [-.40, .40]:
		_sidewalk_piece(BOX, Vector3(offset, -.28, .02), Vector3(.065, .075, .56), DARK, block, back)
	if not gable:
		var downpipe := Vector3(side * (size.x * .5 - .29), 0, size.z * .5 + .10)
		_sidewalk_piece(ROUND, downpipe + Vector3.UP * (size.y * .48 + .34),
			Vector3(.102, size.y * .96, .102), paint.darkened(.43), block, frame)
		for height: float in [1.10, rise + .40, size.y - .42]:
			_sidewalk_piece(ROUND, downpipe + Vector3.UP * height, Vector3(.129, .095, .129),
				paint.darkened(.20), block, frame)

func _window_surround(block: Block, at: Vector3, pane: Vector3, yaw: float, trim: Color,
		outward: float, floor_index: int) -> void:
	if floor_index >= 3:
		return
	if block.port_avenue:
		_port_window(block, at, pane, yaw, trim, outward)
		return
	var rotation := Basis(Vector3.UP, yaw)
	var normal := rotation.z * outward
	var border := .26 if block.style in ["desert", "metro"] else .17
	var surround := trim.darkened(.24 if block.style == "industrial" else .10)
	_place(block, true, WINDOW_FRAME, at + normal * .034, Vector3(pane.x + border, pane.y + border, .22), surround, yaw)
	_place(block, true, BOX, at - Vector3.UP * (pane.y * .51) + normal * .085,
		Vector3(pane.x + border * 1.5, .12, .35), trim, yaw)
	_place(block, true, BOX, at - Vector3.UP * (pane.y * .51 - .077) + normal * .107,
		Vector3(pane.x + border * 1.7, .055, .40), trim.lightened(.12), yaw)
	if pane.x > 1.15:
		_place(block, true, BOX, at + Vector3.UP * (pane.y * .19) + normal * .067,
			Vector3(pane.x, .045, .033), surround.darkened(.26), yaw)
	if block.style == "mountain" and pane.x < 2.8:
		for edge: float in [-1.0, 1.0]:
			_place(block, true, PORT_WALL, at + rotation.x * (edge * (pane.x * .5 + .26)) - normal * .030,
				Vector3(.32, pane.y + .03, .137), Color("#525949").lerp(trim, .20), yaw)

func _entry(block: Block, at: Vector3, width: float, yaw: float, trim: Color, pad := true) -> void:
	var basis := Basis(Vector3.UP, yaw)
	var door := Vector3(width, 2.41, .14)
	_place(block, true, WINDOW, at, door, DARK.lightened(.06), yaw)
	_place(block, true, BOX, at + basis.z * .061,
		Vector3(width + .18, door.y + .19, .084), trim.darkened(.19), yaw)
	_place(block, true, BOX, at - basis.z * .080 - Vector3.UP * .69,
		Vector3(width, .94, .052), trim.darkened(.33), yaw)
	_place(block, true, BOX, at - basis.z * .13 + basis.x * (width * .24) - Vector3.UP * .12,
		Vector3(.036, .27, .058), STEEL, yaw)
	var landing := at - Vector3.UP * 1.18 - basis.z * .61
	if pad and _lot_clear(block, landing, .54, false):
		_place(block, true, CONCRETE, landing, Vector3(width + .43, .21, 1.24), trim.darkened(.20), yaw)

func _side_foundations(block: Block, base: Vector3, size: Vector3, yaw: float, wall: Color, trim: Color) -> void:
	var base_color := wall.lerp(Color("#868276"), .52).darkened(.17)
	var rotation := Basis(Vector3.UP, yaw)
	for side: float in [-1.0, 1.0]:
		var sideline := base + rotation.x * (side * (size.x * .5 + .06))
		_place(block, true, CONCRETE, sideline + Vector3.UP * .38,
			Vector3(.17, .58, size.z + .12), base_color, yaw)
		var garden := sideline + rotation.x * (side * 2.65) + rotation.z * (size.z * .30)
		if _lot_clear(block, garden, 1.25):
			_place(block, true, CONCRETE, garden + Vector3.UP * .17,
				Vector3(1.14, .38, 2.32), trim.darkened(.24), yaw)
			var plant_kind := "dry_grass" if block.style == "desert" else "scrub"
			_place(block, true, plant_kind, garden + Vector3.UP * .29,
				Vector3(1.09, .57, 1.35), Color("#c6c6a5"), yaw)

func _commercial_wall_trim(block: Block, frame: Transform3D, size: Vector3, wall: Color,
		trim: Color, surface: String, variant: int) -> void:
	var yaw := frame.basis.get_euler().y
	var corner := Color(STREET_FINISHES[block.style].base).lerp(wall, .57)
	var height := size.y - .49
	var breadth := .49 if block.style == "industrial" else .34
	for side: float in [-1.0, 1.0]:
		for end: float in [-1.0, 1.0]:
			var x := side * size.x * .5
			var z := end * size.z * .5
			_place(block, true, surface, frame * Vector3(x - side * breadth * .18, height * .5 + .17, z),
				Vector3(breadth, height, .19), corner, yaw)
			_place(block, true, surface, frame * Vector3(x, height * .5 + .17, z - end * breadth * .37),
				Vector3(.18, height, breadth * 1.28), corner, yaw)
		var service_z := size.z * (.31 if variant % 2 == 0 else .37)
		var conduit_x := side * (size.x * .5 + .049)
		var metal := STEEL.lerp(trim, .28).darkened(.21)
		var meter := frame * Vector3(conduit_x, 1.25, service_z)
		_place(block, true, BOX, meter, Vector3(.14, .36, .25), metal, yaw)
		_place(block, true, BOX, meter + frame.basis.x * side * .082,
			Vector3(.034, .27, .19), metal.lightened(.14), yaw)
		_place(block, true, ROUND, frame * Vector3(conduit_x, .59, service_z),
			Vector3(.041, 1.16, .041), metal, yaw)

func _shopfront(block: Block, frame: Transform3D, face: float, width: float, finishes: Dictionary,
		wall: Color, shade: Color, variant: int, side_wall: bool, yard: bool) -> void:
	var yaw := frame.basis.get_euler().y
	var joinery := Color(finishes.joinery).lerp(wall, .14)
	var stone := Color(finishes.base)
	var canopy := Color(finishes.shade)
	if shade.a > .0:
		canopy = canopy.lerp(shade, .21)
	var span := width - (1.32 if side_wall else 1.75)
	var desert := block.style == "desert"
	var timber := block.style in ["harbor", "mountain"]
	var height := 3.45 if block.style == "metro" or yard else 3.08
	var base_kind := ADOBE if desert else (BRICK if yard else CONCRETE)
	var frame_kind := PORT_WALL if timber else base_kind
	var layout: Array = SHOP_LAYOUTS[block.style][variant % 2]
	if side_wall:
		layout = [["display", 1.24], ["screen" if desert else "panel", .72], ["display", 1.06]]
	elif yard:
		layout = [["loading", 1.23], ["entry", .63], ["loading", 1.23], ["panel", .66]]
	var continuous := not side_wall and not yard and block.access.is_empty() and (desert or variant != 3)
	if continuous:
		_storefront_canopy(block, frame, face, span, height, canopy, joinery)
	var shares := 0.0
	for spec: Array in layout:
		shares += float(spec[1])
	var start := -span * .5
	var entry_x := 0.0
	var fascia := wall.lerp(stone, .37).darkened(.12)
	_place(block, true, base_kind, frame * Vector3(0, height * .5, face - .057),
		Vector3(span + .25, height, .108), fascia, yaw)
	for i: int in layout.size():
		var spec: Array = layout[i]
		var use: String = spec[0]
		var bay := span * float(spec[1]) / shares
		var x := start + bay * .5
		var opening := bay - (.76 if desert else .56)
		if use == "entry":
			entry_x = x
			_shop_entry(block, frame, x, face, opening, height, joinery)
			if not side_wall:
				var lantern := frame * Vector3(x + minf(opening * .39, 1.46), 2.34, face - .31)
				_place(block, true, BOX, lantern + Vector3.UP * .15, Vector3(.24, .09, .30), joinery, yaw)
				_place(block, true, OPAL, lantern, Vector3(.145, .21, .16), Color("#cbb088"), yaw)
		elif use == "loading":
			_rolling_door(block, frame, x, face, opening, joinery, variant + i)
		elif use in ["display", "screen"]:
			_shop_display(block, frame, x, face, opening, height, joinery, use == "screen")
		else:
			_place(block, true, frame_kind, frame * Vector3(x, 1.46, face - .148),
				Vector3(opening, 2.66, .19), stone.lerp(joinery, .37), yaw)
		if desert:
			_shop_arch(block, frame, x, face, bay, height, wall.lerp(stone, .34))
		else:
			_place(block, true, frame_kind, frame * Vector3(start, height * .5, face - .153),
				Vector3(.37 if timber else .48, height, .24), joinery if timber else fascia.lightened(.05), yaw)
		if not continuous and (use == "entry" or (i == variant % 2 and use == "display" and timber)):
			_shop_shelter(block, frame, x, face, opening, height, canopy, joinery, side_wall)
		start += bay
	if not desert:
		_place(block, true, frame_kind, frame * Vector3(span * .5, height * .5, face - .153),
			Vector3(.37 if timber else .48, height, .24), joinery if timber else fascia.lightened(.05), yaw)
	if not side_wall:
		_shop_sign(block, frame, entry_x, face, span, height, finishes.signs, variant, joinery, wall)

func _storefront_canopy(block: Block, frame: Transform3D, face: float, span: float, height: float,
		shade: Color, joinery: Color) -> void:
	var yaw := frame.basis.get_euler().y
	var desert := block.style == "desert"
	var depth := 1.78 if desert else 1.57
	var surface := BOX
	var slope := -.16
	match block.style:
		"harbor":
			surface = CANVAS
			slope = -.22
		"mountain", "industrial":
			surface = SEAM_PANEL
		"metro":
			slope = -.045
	var edge := height - .13 + depth * .5 * sin(slope)
	var paint := shade.lerp(joinery, .23)
	_place(block, false, surface, frame * Vector3(0, height - .13, face - depth * .47),
		Vector3(span + .44, .126, depth), paint, yaw, false, Vector3(slope, 0, 0))
	_place(block, false, surface, frame * Vector3(0, edge - .026, face - depth * .965),
		Vector3(span + .46, .23 if surface == CANVAS else .144, .086), paint.darkened(.08), yaw)
	var piers := maxi(2, roundi(span / 5.1))
	for index: int in range(piers + 1):
		var x := lerpf(-span * .48, span * .48, float(index) / piers)
		if desert:
			var foot := frame * Vector3(x, 0, face - depth * .88)
			if _lot_clear(block, foot, .31, false):
				_place(block, false, ADOBE, foot + Vector3.UP * (edge * .5),
					Vector3(.26, edge, .26), joinery.lerp(TRIM, .71), yaw)
			continue
		_place(block, true, BOX, frame * Vector3(x, edge - .23, face - depth * .42),
			Vector3(.105, .13, depth * .88), joinery.darkened(.22), yaw, false, Vector3(.31, 0, 0))
		if index in [0, piers]:
			var foot := frame * Vector3(x, 0, face - depth * .90)
			if _lot_clear(block, foot, .25):
				var ground := _base(block, Vector2(foot.x, foot.z))
				var rise := frame.origin.y + edge - ground.y
				_place(block, true, ROUND, ground + Vector3.UP * (rise * .5),
					Vector3(.084, rise, .084), BRONZE_PATINA.darkened(.25), yaw)
				_place(block, true, ROUND, ground + Vector3.UP * .12, Vector3(.145, .25, .145), STEEL, yaw)
	var apron := frame * Vector3(0, .031, face - depth * .49)
	if _lot_clear(block, apron, depth * .51, false):
		var paving := Color(STREET_FINISHES[block.style].base).lerp(TRIM, .35)
		_place(block, false, CONCRETE, apron, Vector3(span + .32, .064, depth * 1.01), paving, yaw)

func _shop_display(block: Block, frame: Transform3D, x: float, face: float, opening: float, height: float,
		paint: Color, screen: bool) -> void:
	var yaw := frame.basis.get_euler().y
	var style := block.style
	var sill := .46 if style == "metro" else (.85 if style in ["industrial", "desert"] else .72)
	var top := height - (.40 if style == "desert" else .51)
	var center := (top + sill) * .5
	var frame_kind := PORT_WALL if style in ["harbor", "mountain"] else BOX
	var glass_tint := paint.lerp(Color("#788179"), .46)
	_place(block, true, frame_kind, frame * Vector3(x, center, face - .13),
		Vector3(opening + .19, top - sill + .16, .17), paint.darkened(.29), yaw)
	_place(block, true, SHOP_GLASS, frame * Vector3(x, center, face - .208),
		Vector3(opening - .11, top - sill, .09), glass_tint.darkened(.28) if screen else glass_tint, yaw)
	_place(block, true, frame_kind, frame * Vector3(x, sill - .052, face - .201),
		Vector3(opening + .22, .112, .29), paint.lightened(.10), yaw)
	if style != "desert":
		var split := top - (.32 if style == "harbor" else .44)
		_place(block, true, frame_kind, frame * Vector3(x, split, face - .254),
			Vector3(opening, .057, .10), paint, yaw)
		for mullion: float in [-.17, .17]:
			_place(block, true, frame_kind, frame * Vector3(x + opening * mullion, center, face - .249),
				Vector3(.068, top - sill, .084), paint, yaw)
	if screen:
		for rail: float in [-.30, -.15, .0, .15, .30]:
			_place(block, true, BOX, frame * Vector3(x + opening * rail, center - .08, face - .30),
				Vector3(.044, top - sill - .28, .045), paint.darkened(.28), yaw)
	if style in ["harbor", "mountain"]:
		_place(block, true, PORT_WALL, frame * Vector3(x, sill * .55, face - .156),
			Vector3(opening, sill * .68, .17), paint.darkened(.11), yaw)

func _shop_arch(block: Block, frame: Transform3D, x: float, face: float, bay: float, height: float, plaster: Color) -> void:
	var yaw := frame.basis.get_euler().y
	var spring := height - .82
	_place(block, true, ARCH, frame * Vector3(x, spring + .27, face - .24),
		Vector3(bay - .47, .92, .19), plaster.darkened(.31), yaw)
	_place(block, true, ARCH, frame * Vector3(x, spring + .39, face - .34),
		Vector3(bay - .47, .88, .30), plaster.lightened(.14), yaw)
	for side: float in [-1.0, 1.0]:
		var pier := x + side * (bay - .47) * .5
		_place(block, true, ADOBE, frame * Vector3(pier, spring * .5, face - .34),
			Vector3(.28, spring + .04, .30), plaster.lightened(.09), yaw)
		_place(block, true, ADOBE, frame * Vector3(pier, .29, face - .36),
			Vector3(.35, .48, .34), plaster.darkened(.24), yaw)

func _shop_entry(block: Block, frame: Transform3D, x: float, face: float, width: float, height: float,
		paint: Color) -> void:
	var yaw := frame.basis.get_euler().y
	var doorway := minf(width * .76, 2.74)
	var entry_height := height - .49
	_place(block, true, BOX, frame * Vector3(x, entry_height * .5 + .12, face - .138),
		Vector3(doorway + .25, entry_height + .22, .17), paint.darkened(.36), yaw)
	_place(block, true, WINDOW, frame * Vector3(x, entry_height * .5 + .10, face - .176),
		Vector3(doorway, entry_height, .14), paint.lerp(Color("#56605a"), .43).darkened(.17), yaw)
	_place(block, true, BOX, frame * Vector3(x, .29, face - .258), Vector3(doorway, .40, .046), paint, yaw)
	_place(block, true, BOX, frame * Vector3(x, entry_height - .32, face - .263),
		Vector3(doorway, .066, .05), paint, yaw)
	for side: float in [-1.0, 1.0]:
		_place(block, true, BOX, frame * Vector3(x + side * .092, 1.08, face - .29),
			Vector3(.045, .29, .053), Color("#a4a08f"), yaw)
		if width - doorway > .85:
			_place(block, true, SHOP_GLASS, frame * Vector3(x + side * (width + doorway) * .254, 1.52, face - .178),
				Vector3((width - doorway) * .43, 1.96, .13), paint.lightened(.11), yaw)

func _rolling_door(block: Block, frame: Transform3D, x: float, face: float, span: float, paint: Color,
		index: int) -> void:
	var yaw := frame.basis.get_euler().y
	var metal := paint.lerp(Color("#87847b"), .63)
	_place(block, true, BRICK, frame * Vector3(x, 1.51, face - .127),
		Vector3(span + .30, 3.05, .19), metal.darkened(.50), yaw)
	_place(block, true, SHUTTER, frame * Vector3(x, 1.49, face - .18), Vector3(span, 2.84, .17), metal, yaw)
	_place(block, true, BOX, frame * Vector3(x, 2.90, face - .23),
		Vector3(span + .18, .26, .28), metal.darkened(.33), yaw)
	var bumper := x + (.42 if index % 2 == 0 else -.42) * span
	_place(block, true, BOX, frame * Vector3(bumper, .54, face - .25),
		Vector3(.14, 1.07, .27), Color("#827153"), yaw)

func _shop_shelter(block: Block, frame: Transform3D, x: float, face: float, width: float, height: float,
		shade: Color, joinery: Color, side_wall: bool) -> void:
	var yaw := frame.basis.get_euler().y
	match block.style:
		"harbor":
			var depth := .69 if side_wall else 1.32
			var canvas := shade.lerp(Color("#25494a"), .42)
			_place(block, true, CANVAS, frame * Vector3(x, height - .11, face - depth * .49),
				Vector3(width + .29, .065, depth), canvas, yaw, false, Vector3(-.29, 0, 0))
			_place(block, true, CANVAS, frame * Vector3(x, height - .37, face - depth * .98),
				Vector3(width + .31, .22, .065), canvas.lightened(.08), yaw)
			_place(block, true, BOX, frame * Vector3(x, height - .463, face - depth * 1.01),
				Vector3(width + .30, .033, .027), Color("#a59b7d"), yaw)
		"mountain":
			var timber := joinery.lerp(Color("#4a372a"), .38)
			var depth := .86 if side_wall else 1.37
			_place(block, true, SEAM_PANEL, frame * Vector3(x, height + .10, face - depth * .46),
				Vector3(width + .68, .143, depth), shade.darkened(.14), yaw, false, Vector3(-.34, 0, 0))
			_place(block, true, PORT_WALL, frame * Vector3(x, height - .18, face - depth * .92),
				Vector3(width + .64, .23, .15), timber, yaw)
			for edge: float in [-.44, .44]:
				var at := x + edge * width
				_place(block, true, PORT_WALL, frame * Vector3(at, height - .53, face - depth * .46),
					Vector3(.175, .16, depth * .84), timber, yaw, false, Vector3(.63, 0, 0))
				_place(block, true, PORT_WALL, frame * Vector3(at, height - .66, face - .135),
					Vector3(.22, .83, .21), timber, yaw)
		"industrial":
			_place(block, true, BRICK, frame * Vector3(x, height - .37, face - .23),
				Vector3(width + .21, .30, .45), joinery.lightened(.15), yaw)
		"metro":
			var bronze := Color("#827a60")
			_place(block, true, BOX, frame * Vector3(x, height - .18, face - .57),
				Vector3(width + .55, .14, 1.17), joinery.darkened(.25), yaw)
			_place(block, true, BOX, frame * Vector3(x, height - .238, face - 1.17),
				Vector3(width + .55, .042, .061), bronze, yaw)

func _shop_sign(block: Block, frame: Transform3D, x: float, face: float, span: float, height: float,
		names: Array, variant: int, paint: Color, wall: Color) -> void:
	if block.frontage_signs.size() >= 2 or not block.access.is_empty():
		return
	var yaw := frame.basis.get_euler().y
	var at := frame * Vector3(x * .65, height + .41, face - .236)
	var title: String = names[(variant + block.variation + block.frontage_signs.size()) % names.size()]
	var width := minf(span * .68, maxf(3.3, float(title.length()) * .25 + .69))
	var board := paint.darkened(.23) if block.style != "desert" else wall.darkened(.38)
	var timber := block.style in ["harbor", "mountain"]
	_place(block, true, PORT_WALL if timber else BOX, at,
		Vector3(width, .67, .131), board, yaw)
	block.frontage_signs.append({"at": at - frame.basis.z * .078, "yaw": yaw + PI, "title": title})
	var blade_x := span * (.43 if x >= 0.0 else -.43)
	var blade := Vector3(blade_x, height + .83, face - .70)
	for offset: float in [-.66, .66]:
		_sidewalk_piece(BOX, blade + Vector3(0, offset, .19), Vector3(.11, .10, 1.11),
			board.darkened(.30), block, frame)
	_sidewalk_piece(BOX, blade, Vector3(.157, 1.65, .93), board.darkened(.23), block, frame)
	_sidewalk_piece(OPAL, blade, Vector3(.187, 1.49, .78),
		Color("#edab60") if variant % 2 == 0 else Color("#81c9be"), block, frame)

func _shop_corner(block: Block, frame: Transform3D, size: Vector3, side: float, stone: Color) -> void:
	var offset := frame * Vector3(side * (size.x * .5 + 1.36), 0, -size.z * .5 + 2.03)
	var base := _base(block, Vector2(offset.x, offset.z))
	if not _lot_clear(block, base, 1.18):
		return
	var yaw := frame.basis.get_euler().y
	_place(block, true, CONCRETE, base + Vector3.UP * .025, Vector3(2.13, .062, 1.96), stone, yaw)
	_curb_bollard(block, base - frame.basis.z * .72, yaw)
	match block.style:
		"harbor", "industrial":
			var wood := Color("#80694e") if block.style == "harbor" else Color("#705e4e")
			_place(block, true, PORT_WALL, base + Vector3.UP * .22, Vector3(1.23, .44, .91), wood, yaw)
			_place(block, true, PORT_WALL, base + frame.basis * Vector3(-.08, .59, .09),
				Vector3(.92, .30, .75), wood.lightened(.12), yaw + .11)
			for edge: float in [-.42, .42]:
				_place(block, true, BOX, base + frame.basis * Vector3(edge, .24, -.46),
					Vector3(.096, .41, .047), wood.lightened(.11), yaw)
		"desert":
			var clay := Color("#956650")
			_place(block, true, ROUND, base + Vector3.UP * .26, Vector3(.65, .53, .65), clay, yaw)
			_place(block, true, "dry_grass", base + Vector3.UP * .49, Vector3(.72, .61, .72), Color("#b4a086"), yaw)
			_place(block, true, ROUND, base + frame.basis.x * .59 + Vector3.UP * .19,
				Vector3(.42, .39, .42), clay.lightened(.10), yaw)
		"mountain", "metro":
			_verge_bench(block, base + Vector3.UP * .05, yaw, stone)

func _frontage_direction(frame: Transform3D) -> Vector2:
	return Vector2(-frame.basis.z.x, -frame.basis.z.z).round()

func _frontage_room(block: Block, frame: Transform3D, include_sidewalk := true) -> float:
	var side := _frontage_direction(frame)
	var street: Vector2 = block.sidewalk_edges.get(side, Vector2(6.5, 2.2))
	var distance := side.abs().dot(block.bounds.size * .5) - side.dot(Vector2(frame.origin.x, frame.origin.z))
	return distance - street.x - (street.y if include_sidewalk else 0.0)

func _house_frontage(block: Block, frame: Transform3D, span: float, entry_width: float, trim: Color,
		roof: Color, variant: int) -> void:
	var protected := _frontage_direction(frame) == block.harbor_edge
	var room := _frontage_room(block, frame) - (2.88 if protected else 0.0)
	var depth := minf(1.94 + (variant % 2) * .45, room - .41)
	var grounded := depth >= .93
	if not grounded:
		depth = minf(1.43, _frontage_room(block, frame, false) - .31)
	if depth > .23:
		_house_porch(block, frame, span, depth, trim, roof, variant, grounded)
	var yaw := frame.basis.get_euler().y
	_entry(block, frame * Vector3(0, 1.23, -.15), entry_width, yaw, trim, false)
	var stone := Color(STREET_FINISHES[block.style].base).lerp(TRIM, .43)
	_lot_paving(block, frame, 0.0, depth + .25 if grounded else .14,
		room + (.025 if not protected else 0.0), 1.54 if block.style != "metro" else 2.12, stone)

func _house_porch(block: Block, frame: Transform3D, span: float, depth: float, trim: Color,
		roof: Color, variant: int, grounded: bool) -> void:
	var yaw := frame.basis.get_euler().y
	var style := block.style
	var finishes: Dictionary = STREET_FINISHES[style]
	var base_kind: String = HOUSE_BASES[style]
	var timber := style in ["harbor", "mountain"]
	var arch := style == "desert"
	var beam := (3.18 if style == "metro" else 2.78) + float(variant % 3) * .135
	var edge := -depth + .115
	var joinery := Color(finishes.joinery)
	var stone := Color(finishes.base).lerp(trim, .25)
	var fascia := trim.lerp(joinery, .21) if style == "harbor" else joinery
	var post_kind := PORT_WALL if timber else (ADOBE if arch else BOX)
	var roof_kind := SEAM_PANEL
	var pitch := -.16
	var rise := .20
	if timber and variant % 3 != 2:
		roof_kind = PORT_ROOF if style == "harbor" else SEAM_ROOF
		rise = .77 if variant % 2 == 0 else 1.10
		pitch = 0.0
	elif arch or style == "metro":
		roof_kind = BOX
		pitch = -.04
	var roof_color := roof.lerp(Color(finishes.shade), .32)
	_place(block, false, roof_kind, frame * Vector3(0, beam + rise * .5, -depth * .47),
		Vector3(span + .32, rise, depth + .30), roof_color, yaw, false, Vector3(pitch, 0, 0))
	_place(block, false, post_kind, frame * Vector3(0, beam - .035, -depth - .035),
		Vector3(span + .40, .19, .14), fascia, yaw)
	if grounded:
		var deck_kind := PORT_WALL if timber else base_kind
		_place(block, false, deck_kind, frame * Vector3(0, .123, -depth * .49),
			Vector3(span + .12, .246, depth + .11), stone, yaw)
		_place(block, false, CONCRETE, frame * Vector3(0, .051, -depth - .17),
			Vector3(minf(2.18, span * .62), .102, .36), stone.lightened(.09), yaw)
		var bays := 3 if arch and span > 5.6 else 1
		for index: int in range(bays + 1):
			var x := span * (float(index) / bays - .5) * .91
			var pier_size := .30 if arch or style == "industrial" else .19
			var pier := joinery.lerp(trim, .68) if arch or style == "harbor" else joinery
			_place(block, false, base_kind, frame * Vector3(x, .40, edge),
				Vector3(pier_size + .15, .78, pier_size + .17), stone, yaw)
			_place(block, false, post_kind, frame * Vector3(x, (beam + .68) * .5, edge),
				Vector3(pier_size, beam - .58, pier_size), pier, yaw)
		if arch:
			var bay_width := span * .91 / bays
			for index: int in bays:
				var x := bay_width * (float(index) + .5 - float(bays) * .5)
				_place(block, false, ARCH, frame * Vector3(x, beam - .32, edge),
					Vector3(bay_width + .16, .68, .35), trim.lerp(stone, .26), yaw)
		elif timber and span >= 4.8:
			var rail := trim.lerp(joinery, .44)
			var clear_entry := minf(1.18, span * .24)
			var end := span * .455
			var length := end - clear_entry
			for side: float in [-1.0, 1.0]:
				var center := side * (clear_entry + end) * .5
				_place(block, false, PORT_WALL, frame * Vector3(center, .99, edge),
					Vector3(length, .071, .116), rail, yaw)
				_place(block, true, PORT_WALL, frame * Vector3(center, .413, edge),
					Vector3(length, .071, .089), rail.darkened(.16), yaw)
				var spindles := int(length / .24)
				for index: int in spindles:
					var x := side * lerpf(clear_entry, end, (float(index) + .5) / spindles)
					_place(block, true, BOX, frame * Vector3(x, .693, edge),
						Vector3(.048, .57, .054), rail, yaw)
	else:
		for x: float in [-.40, .40]:
			_place(block, false, post_kind, frame * Vector3(x * span, beam - .26, -depth * .42),
				Vector3(.143, .18, depth * .86), fascia, yaw, false, Vector3(.40, 0, 0))
	_place(block, true, OPAL, frame * Vector3(0, beam - .15, -depth * .44),
		Vector3(.29, .13, .23), Color("#cbb18a"), yaw)

func _lot_paving(block: Block, frame: Transform3D, x: float, near: float, far: float, width: float,
		tint: Color) -> void:
	if far - near < .13:
		return
	var head := frame * Vector3(x, 0, -near)
	var foot := frame * Vector3(x, 0, -far)
	var start := _base(block, Vector2(head.x, head.z))
	var finish := _base(block, Vector2(foot.x, foot.z))
	var yaw := frame.basis.get_euler().y
	var pitch := atan2(finish.y - start.y, far - near)
	_place(block, true, CONCRETE, (start + finish) * .5 + Vector3.UP * .046,
		Vector3(width, .08, start.distance_to(finish)), tint, yaw, false, Vector3(pitch, 0, 0))

func _tower_order(block: Block, frame: Transform3D, size: Vector3, wall: Color, trim: Color, variant: int) -> void:
	var yaw := frame.basis.get_euler().y
	var stone := wall.darkened(.17)
	if variant % 2 == 0:
		var rise := minf(size.y - .39, 24.0)
		for edge: float in [-1.0, 1.0]:
			for x: float in [-.469, .469]:
				_place(block, true, CONCRETE, frame * Vector3(size.x * x, rise * .5, edge * (size.z * .5 + .12)),
					Vector3(.43 if variant == 0 else .27, rise, .28), trim.lerp(stone, .33), yaw)
			for z: float in [-.47, .47]:
				_place(block, true, CONCRETE, frame * Vector3(edge * (size.x * .5 + .12), rise * .5, size.z * z),
					Vector3(.29, rise, .35), trim.lerp(stone, .33), yaw)
	else:
		for elevation: float in [3.84, 8.45, 16.3]:
			if elevation < size.y - .4:
				_place(block, true, CONCRETE, frame * Vector3(0, elevation, 0),
					Vector3(size.x + .53, .17 if elevation > 4.0 else .30, size.z + .43), stone, yaw)

func _port_window(block: Block, at: Vector3, pane: Vector3, yaw: float, trim: Color, direction: float) -> void:
	var normal := Vector3(0, 0, direction).rotated(Vector3.UP, yaw)
	_place(block, true, WINDOW_FRAME, at + normal * .038, Vector3(pane.x + .15, pane.y + .15, .23), trim, yaw)
	_place(block, true, BOX, at - Vector3.UP * (pane.y * .51) + normal * .085,
		Vector3(pane.x + .29, .12, .34), trim, yaw)
	_place(block, true, BOX, at - Vector3.UP * (pane.y * .51 - .075) + normal * .107,
		Vector3(pane.x + .33, .054, .40), trim.lightened(.12), yaw)
	_place(block, true, BOX, at + normal * .063, Vector3(.043, pane.y + .01, .04), trim, yaw)
	for side: float in [-1.0, 1.0]:
		var shutter := Vector3(side * (pane.x * .50 + .21), 0, 0).rotated(Vector3.UP, yaw)
		_place(block, true, PORT_WALL, at + shutter, Vector3(.34, pane.y + .09, .095), trim.darkened(.48), yaw)

func _port_house_lot(block: Block, at: Vector2, size: Vector3, yaw: float, end: float) -> void:
	var base := _base(block, at)
	var chimney_offset := Vector3(size.x * -.26, 0, -.48).rotated(Vector3.UP, yaw)
	var chimney := base + chimney_offset + Vector3.UP * (size.y + 2.31)
	_place(block, false, BOX, chimney, Vector3(.66, 1.52, .88), Color("#685647"), yaw)
	_place(block, false, BOX, chimney + Vector3.UP * .71, Vector3(.85, .15, 1.06), Color("#8e8374"), yaw)
	var yard_edge := -1.0 if at.y < 0.0 else 1.0
	var bank := at + Vector2(end * 4.6, -yard_edge * (size.z * .5 + 5.9))
	_tree(block, bank, "harbor", Color("#586a45"))

func _tree(block: Block, at: Vector2, style: String, leaf: Color) -> void:
	var base := _base(block, at)
	var size := _rng.randf_range(3.5, 6.8)
	var yaw := at.x * .073 + at.y * .094
	match style:
		"harbor":
			var enlargement := size / _tree_height
			var rotation := Basis(Vector3.UP, yaw).scaled_local(Vector3.ONE * enlargement)
			var pose := Transform3D(rotation, base + Vector3.DOWN * _tree_base * enlargement)
			if not block.props.has(CITY_TREE):
				block.props[CITY_TREE] = []
			block.props[CITY_TREE].append([pose * _tree_basis, Color.WHITE])
		"desert":
			_place(block, true, "scrub", base - Vector3.UP * .07, Vector3(size * .64, size * .30, size * .64),
				Color("#a9a089"), yaw)
		_:
			var kind := "pine" if style == "mountain" else "broadleaf"
			var tint := Color.WHITE.lerp(leaf, .20)
			var width := size * (.63 if kind == "pine" else .88)
			_place(block, true, kind, base - Vector3.UP * .07, Vector3(width, size, width), tint, yaw)

func _lot_clear(block: Block, at: Vector3, radius: float, check_building: bool = true) -> bool:
	var position := at + block.origin
	var point := Vector2(position.x, position.z)
	if not block.bounds.grow(-9.30 - radius).has_point(point):
		return false
	for index: int in range(1, block.access.size()):
		var a := Vector2(block.access[index - 1].x, block.access[index - 1].z)
		var b := Vector2(block.access[index].x, block.access[index].z)
		if point.distance_to(Geometry2D.get_closest_point_to_segment(point, a, b)) < 4.2 + radius:
			return false
	if check_building:
		for solid: Array in block.solids:
			var center: Vector3 = solid[1]
			var size: Vector3 = solid[2]
			var offset := (at - center).rotated(Vector3.UP, -float(solid[3]))
			if absf(offset.x) < size.x * .5 + radius and absf(offset.z) < size.z * .5 + radius:
				return false
	return true

func _residential_verge(block: Block, palette: Dictionary) -> void:
	var style := block.style
	var stone := Color(STREET_FINISHES[style].base)
	var leaf := Color(palette.leaf)
	var dry := style == "desert"
	var half := block.bounds.size * .5
	for edge: int in SIDEWALK_EDGES.size():
		var side: Vector2 = SIDEWALK_EDGES[edge]
		if not block.sidewalk_edges.has(side) or side == block.harbor_edge:
			continue
		var yaw := float(edge) * PI * .5
		var basis := Basis(Vector3.UP, yaw)
		var street: Vector2 = block.sidewalk_edges[side]
		var setback := side.abs().dot(half) - street.x - street.y
		var slots := [-17.0, 17.0] if side.x == 0.0 else [-10.2, 9.7]
		for index: int in slots.size():
			var long := (index + block.variation + edge) % 2 == 0
			var span := 7.0 if long else 4.4
			var depth := 1.65 if long else 1.43
			var room := .72 if long else 1.15
			var point := basis * Vector3(slots[index], 0, -setback + depth * .5 + room)
			var base := _base(block, Vector2(point.x, point.z))
			var frame := Transform3D(basis, base)
			var rise := .43 if long else .31
			_place(block, true, HOUSE_BASES[style], frame * Vector3(0, rise * .43, 0),
				Vector3(span, rise, depth), stone, yaw)
			_place(block, true, CONCRETE, frame * Vector3(0, rise, 0),
				Vector3(span + .12, .11, depth + .16), stone.lightened(.13), yaw)
			_place(block, true, BOX, frame * Vector3(0, rise + .056, 0),
				Vector3(span - .24, .018, depth - .24), stone.lerp(Color("#4b4b3f"), .70), yaw)
			var plant := "dry_grass" if dry else "scrub"
			var tint := Color("#bcad88") if dry else Color.WHITE.lerp(leaf, .31)
			var tall := (index + edge + block.variation) % 3 != 0 and not dry
			for position: float in [-.29, -.02, .28]:
				var height := lerpf(.33, .98, fposmod(position * 7.4 + block.variation * .29, 1.0))
				_place(block, true, plant, frame * Vector3(span * position, rise + .045, .04),
					Vector3(span * .24, height, depth * .75), tint.lerp(leaf, absf(position) * .25),
					yaw + position * 3.5)
			if tall:
				var kind := "pine" if style == "mountain" and long else "broadleaf"
				var scale := 1.10 if long else .88
				_place(block, true, kind, frame * Vector3(span * .25, rise, .07),
					Vector3(2.98, 5.15, 2.98) * scale, Color.WHITE.lerp(leaf, .23), yaw + edge * .39)

func _streetscape(block: Block, palette: Dictionary) -> void:
	for side: float in [-1.0, 1.0]:
		for x: float in [-31.5, -12.0, 3.8, 24.0]:
			var base := _base(block, Vector2(x, side * (30.6 if absf(x) < 20.0 else 32.0)))
			if not _lot_clear(block, base, 2.45):
				continue
			var leaf := Color(palette.leaf)
			var yaw := x * .17 + side * 1.37
			if block.style == "desert":
				_place(block, true, "stone", base - Vector3.UP * .14, Vector3(1.69, .65, 1.69), Color("#ad8a67"), yaw)
				var clumps: Array[Vector3] = [Vector3(-1.15, -.04, .13), Vector3(1.05, -.04, -.45 * side)]
				_place(block, true, "scrub", base + clumps[0], Vector3(1.62, .77, 1.62), Color("#aea488"), yaw)
				_place(block, true, "dry_grass", base + clumps[1], Vector3(1.66, .74, 1.66), Color("#d3ba94"), yaw + .48)
			else:
				var formal := block.style == "metro"
				var tree_kind := "pine" if block.style == "mountain" else "broadleaf"
				var width := 3.18 if tree_kind == "pine" else 3.85
				var height := 5.25 + fposmod(x * .54, 1.35)
				if formal:
					var stone := Color("#9f9880")
					_tree_pit(block, base, stone, leaf)
				_place(block, true, tree_kind, base + Vector3.UP * (.38 if formal else -.09),
					Vector3(width, height, width), Color.WHITE.lerp(leaf, .20), yaw)
				_place(block, true, "scrub", base + Vector3(.96, .22 if formal else -.05, -.47 * side),
					Vector3(1.20, .69, 1.20), Color.WHITE.lerp(leaf, .33), yaw + 1.5)

func _tree_pit(block: Block, at: Vector3, stone: Color, leaf: Color) -> void:
	_place(block, true, CONCRETE, at + Vector3.UP * .14, Vector3(2.48, .35, 2.48), stone.darkened(.13))
	_place(block, true, BOX, at + Vector3.UP * .31, Vector3(2.21, .08, 2.21), DARK.lerp(leaf, .38))
	for side: float in [-1.0, 1.0]:
		_place(block, true, BOX, at + Vector3(0, .35, side * 1.12),
			Vector3(2.56, .13, .29), stone.lightened(.12))
		_place(block, true, BOX, at + Vector3(side * 1.12, .35, 0),
			Vector3(.29, .13, 1.95), stone.lightened(.12))

func _curb_bollard(block: Block, at: Vector3, yaw: float) -> void:
	_place(block, true, ROUND, at + Vector3.UP * .32, Vector3(.19, .66, .19), DARK, yaw)
	_place(block, true, ROUND, at + Vector3.UP * .52, Vector3(.199, .055, .199), Color("#d6ad69"), yaw)
	_place(block, true, ROUND, at + Vector3.UP * .64, Vector3(.214, .061, .214), STEEL, yaw)

func _block_verges(block: Block, palette: Dictionary) -> void:
	var leaf := Color(palette.leaf)
	var palette_wall := Color(palette.walls[1])
	var stone := Color("#938d7c").lerp(palette_wall, .34)
	var half := block.bounds.size * .5
	for edge: int in 4:
		var yaw := float(edge) * PI * .5
		var direction := Vector3.FORWARD.rotated(Vector3.UP, yaw)
		var across := Vector3.RIGHT.rotated(Vector3.UP, yaw)
		var setback := (half.y if edge % 2 == 0 else half.x) - 12.5
		var midpoint := direction * setback
		var installed := 0
		for offset: float in [-25.6, 23.8, -12.9, 10.7, 1.8]:
			var probe := midpoint + across * offset
			var base := _base(block, Vector2(probe.x, probe.z))
			if not _lot_clear(block, base, 2.25):
				continue
			var frame := Transform3D(Basis(Vector3.UP, yaw), base)
			_verge_paving(block, frame, Vector2(3.46, 2.74), stone)
			var layout := posmod(edge + installed + block.variation, 3)
			_verge_seating(block, frame * Transform3D(Basis.IDENTITY, Vector3(0, .066, .19)),
				stone, leaf, layout)
			installed += 1
			if installed >= 2:
				break

func _verge_paving(block: Block, frame: Transform3D, size: Vector2, stone: Color) -> void:
	var yaw := frame.basis.get_euler().y
	_place(block, true, CONCRETE, frame * Vector3(0, .019, 0),
		Vector3(size.x, .12, size.y), stone.darkened(.26), yaw)
	_place(block, true, CONCRETE, frame * Vector3(0, .071, .055),
		Vector3(size.x - .26, .056, size.y - .28), stone.lerp(TRIM, .32), yaw)
	_place(block, true, CONCRETE, frame * Vector3(0, .043, -size.y * .5 + .03),
		Vector3(size.x - .18, .070, .19), stone.lightened(.16), yaw)

func _verge_seating(block: Block, frame: Transform3D, stone: Color, leaf: Color, layout: int) -> void:
	var yaw := frame.basis.get_euler().y
	if layout == 1 and block.style != "industrial":
		_verge_bench(block, frame * Vector3(-.28, .047, -.29), yaw, stone)
		_place(block, true, ROUND, frame * Vector3(1.07, .43, .14), Vector3(.36, .79, .36),
			Color("#585c52"), yaw)
		_place(block, true, ROUND, frame * Vector3(1.07, .84, .14), Vector3(.39, .054, .39),
			Color("#888877"), yaw)
	elif layout == 2 and block.style == "desert":
		var clay := Color("#9f6b4f")
		_place(block, true, ROUND, frame * Vector3(-.63, .278, .10), Vector3(.71, .52, .71), clay, yaw)
		_place(block, true, ROUND, frame * Vector3(.24, .204, .14), Vector3(.46, .39, .46), clay.lightened(.13), yaw)
		_place(block, true, "dry_grass", frame * Vector3(-.63, .46, .10),
			Vector3(.78, .75, .73), Color("#b5a080"), yaw)
	elif layout == 2 and block.style == "industrial":
		var paint := Color("#535e56")
		_place(block, true, CONCRETE, frame * Vector3(.26, .13, 0), Vector3(1.48, .22, .96), stone.darkened(.24), yaw)
		_place(block, true, BOX, frame * Vector3(.25, .63, -.023), Vector3(1.31, .82, .71), paint, yaw)
		_place(block, true, BOX, frame * Vector3(.25, 1.063, -.021), Vector3(1.37, .061, .78), paint.lightened(.10), yaw)
		_place(block, true, BOX, frame * Vector3(.72, .71, -.395), Vector3(.045, .15, .042), STEEL, yaw)
	else:
		var rim := stone.darkened(.24)
		var material: String = HOUSE_BASES[block.style]
		_place(block, true, material, frame * Vector3(0, .25, -.06), Vector3(2.25, .45, 1.39), rim, yaw)
		_place(block, true, BOX, frame * Vector3(0, .492, -.06), Vector3(2.33, .084, 1.47), rim.lightened(.11), yaw)
		var plant := "dry_grass" if block.style == "desert" else "scrub"
		_place(block, true, plant, frame * Vector3(.32, .507, .12),
			Vector3(1.17, .79, .91), Color.WHITE.lerp(leaf, .30), yaw)
		_place(block, true, plant, frame * Vector3(-.49, .499, -.17),
			Vector3(.94, .53, .78), Color.WHITE.lerp(leaf, .46), yaw + 1.4)

func _first_street_frontage(block: Block, city_bounds: Rect2, palette: Dictionary) -> void:
	# The north side of First Street has a sidewalk and a municipal setback.
	var street := block.bounds.position.y
	var span := street - city_bounds.position.y
	var half_width := block.bounds.size.x * .5
	var metro := block.style == "metro"
	var arid := block.style == "desert"
	var west_end := is_equal_approx(block.bounds.position.x, city_bounds.position.x + 22.0)
	var stone := Color(STREET_FINISHES[block.style].base)
	var leaf := Color(palette.leaf)
	for offset: float in [-22.0, .4, 23.6]:
		# Keep the turnout around each crossing and the through lanes open.
		if half_width - absf(offset) < 12.0:
			continue
		var pad_depth := 4.8 if metro else 3.65
		var set_back := 11.0 if metro else 10.7
		var center := Vector2(block.origin.x + offset, street - set_back)
		var apron := Rect2(center - Vector2(7.3, pad_depth * .5), Vector2(14.6, pad_depth))
		if span < 18.0 or not city_bounds.encloses(apron):
			continue
		var pad := _ground(center) - block.origin
		var approach := _base(block, Vector2(offset + 1.1, street - block.origin.z - 7.26))
		var frame := Transform3D(Basis(Vector3.UP, PI), pad)
		_verge_paving(block, frame, Vector2(13.9 if metro else 9.6, pad_depth), stone)
		_place(block, true, CONCRETE, approach + Vector3.UP * .017, Vector3(2.0, .055, 3.7), stone.lerp(TRIM,.29))
		if west_end and offset > 20.0:
			_street_shelter(block, Transform3D(Basis(Vector3.UP, PI), pad - Vector3(0, 0, .55)))
			continue
		var seating := Transform3D(frame.basis, pad + Vector3(-1.48, .075, -.26))
		if offset < 0.0:
			preload("res://scripts/sidewalk_furniture.gd").cafe(_sidewalk_piece.bind(block,seating))
			preload("res://scripts/sidewalk_furniture.gd").bin(_sidewalk_piece.bind(block,frame.translated_local(Vector3(-3.32,.08,.25))))
		else:
			_verge_seating(block, seating, stone, leaf, posmod(roundi(offset) + block.variation, 3))
			preload("res://scripts/sidewalk_furniture.gd").hydrant(_sidewalk_piece.bind(block,frame.translated_local(Vector3(-3.53,.08,.85))))
		if offset < 1.0:
			var pole := pad + Vector3(-4.1,0,-2.18)
			_place(block,true,ROUND,pole+Vector3.UP*3.64,Vector3(.18,7.28,.18),Color("#745941"))
			_place(block,true,BOX,pole+Vector3.UP*7.03,Vector3(.14,.15,1.3),Color("#785d46"))
			if offset > 0.0:
				var previous := _ground(Vector2(block.origin.x-22.0,center.y))-block.origin+Vector3(-4.1,0,-2.18)
				for strand: float in [-.49,.49]:
					var last := previous+Vector3(0,7.14,strand)
					for segment in range(1,9):
						var t := segment/8.0
						var end := previous.lerp(pole,t)+Vector3(0,7.14-.72*4.0*t*(1.0-t),strand)
						var line := end-last
						_place(block,true,BOX,(end+last)*.5,Vector3(.025,.025,line.length()),DARK,
							0,false,Basis.looking_at(line.normalized()).get_euler())
						last = end
		var garden := _base(block, Vector2(offset + 3.1, street - block.origin.z - 14.3))
		if arid:
			_place(block, true, "stone", garden, Vector3(3.42, .94, 2.8), Color("#b09371"), offset)
			_place(block, true, "dry_grass", garden + Vector3(1.73, -.012, .18),
				Vector3(2.35, 1.43, 1.65), Color("#baa689"), offset * .13)
			_place(block, true, "scrub", garden + Vector3(-2.21, 0, -.06),
				Vector3(2.50, 1.62, 2.16), Color("#b9b098"), offset)
		else:
			var tree_kind := "pine" if block.style == "mountain" else "broadleaf"
			var tree_width := 5.4 if metro else (3.65 if tree_kind == "pine" else 4.5)
			var height := 6.75 + fposmod(offset * .89 + block.variation, 1.25)
			var tree_base := garden - Vector3.UP * .035
			if block.style == "harbor" and _lot_clear(block, garden, 1.41):
				_tree_pit(block, garden, stone, leaf)
				tree_base = garden + Vector3.UP * .31
			_place(block, true, tree_kind, tree_base,
				Vector3(tree_width, height, tree_width), Color.WHITE.lerp(leaf, .22), offset * .23)
			_place(block, true, "scrub", garden + Vector3(-2.94, 0, -.77),
				Vector3(4.1 if metro else 2.8, 1.25, 1.87), Color.WHITE.lerp(leaf, .27), offset)
		if metro:
			var back := _base(block, Vector2(offset - .73, street - block.origin.z - 17.1))
			_place(block, true, CONCRETE, back + Vector3.UP * .19, Vector3(12.85, .37, 1.29), stone)
			_place(block, true, CONCRETE, back + Vector3.UP * .421,
				Vector3(13.01, .10, 1.42), stone.lightened(.18))
			for post: float in [-5.73, 0.0, 5.73]:
				_place(block, true, CONCRETE, back + Vector3(post, .61, 0), Vector3(.39, .58, .50), stone.lightened(.07))
			_place(block, true, BOX, back + Vector3.UP * .67, Vector3(11.56, .095, .075), DARK)
			_place(block, true, "scrub", back + Vector3(-2.0, .364, 0),
				Vector3(5.44, .89, 1.10), Color.WHITE.lerp(leaf,.24), .0)

func _sidewalk_piece(kind: String, at: Vector3, size: Vector3, tint: Color, block: Block, frame: Transform3D) -> void:
	_place(block,true,kind,frame*at,size,tint,frame.basis.get_euler().y)

func _street_shelter(block: Block, frame: Transform3D) -> void:
	var style := block.style
	var finishes: Dictionary = STREET_FINISHES[style]
	var yaw := frame.basis.get_euler().y
	var paving := Color(finishes.base).lerp(TRIM, .27)
	var structure := Color(finishes.joinery)
	var roof := Color(STYLES[style].roof)
	var lantern := Color("#cfb388")
	var shade := style == "desert"
	var timber := style in ["harbor", "mountain"]
	var post := PORT_WALL if timber else (ADOBE if shade else BOX)
	_place(block,true,BOX,frame*Vector3(-3.83,1.51,.67),Vector3(.13,1.62,.87),DARK,yaw)
	_place(block,true,OPAL,frame*Vector3(-3.75,1.52,.67),Vector3(.035,1.43,.69),lantern,yaw)
	_place(block,true,BOX,frame*Vector3(-3.725,1.75,.67),Vector3(.024,.065,.55),structure,yaw)
	_place(block, false, CONCRETE, frame * Vector3(0, .075, 0),
		Vector3(9.72, .15, 3.61), paving, yaw)
	for x: float in [-4.11, 4.11]:
		for z: float in [-1.18, 1.18]:
			_place(block, false, post, frame * Vector3(x, 1.62, z),
				Vector3(.29 if shade else .16, 3.10, .29 if shade else .16), structure, yaw)
			_place(block, false, CONCRETE, frame * Vector3(x, .23, z), Vector3(.43, .36, .41), paving, yaw)
		var planter := frame * Vector3(x * .91, .34, .85)
		_place(block, true, ADOBE if shade else CONCRETE, planter, Vector3(1.24, .53, .97), paving.darkened(.15), yaw)
		_place(block, true, "dry_grass" if shade else "scrub", planter + Vector3.UP * .20,
			Vector3(.88, .70, .71), Color("#b5af89"), yaw)
	var fascia := structure.lerp(roof, .43)
	for z: float in [-1.18, 1.18]:
		_place(block, false, post, frame * Vector3(0, 3.10, z), Vector3(9.04, .31, .22), fascia, yaw)
	if shade:
		for slat: int in 15:
			_place(block, false, PORT_WALL, frame * Vector3(-4.28 + .61 * slat, 3.31, 0),
				Vector3(.19, .15, 3.08), roof, yaw)
	else:
		_place(block, false, SEAM_PANEL, frame * Vector3(0, 3.36, 0),
			Vector3(9.24, .20, 3.16), roof, yaw, false, Vector3(-.07, 0, 0))
		for x: float in [-2.76, 2.76]:
			_place(block, true, OPAL, frame * Vector3(x, 3.14, -.42),
				Vector3(.84, .08, .23), lantern, yaw)
		_add_lamp_mount(block.origin + frame * Vector3(0, 3.07, -.49),
			frame.basis * Vector3(0, -3.07, -.75), STREET_LAMP_TONES[style], 1.46)
	if style == "metro":
		for x: float in [-2.68, 0.0, 2.68]:
			_place(block, false, WINDOW, frame * Vector3(x, 1.71, 1.23),
				Vector3(2.55, 2.04, .14), Color("#778383"), yaw)
			_place(block, false, BOX, frame * Vector3(x, .54, 1.24),
				Vector3(2.55, .29, .18), BRONZE_PATINA, yaw)
	elif style == "industrial":
		_place(block, false, BRICK, frame * Vector3(0, .57, 1.16), Vector3(7.17, .84, .29),
			Color("#815e51"), yaw)
		_place(block, false, BOX, frame * Vector3(0, 1.03, 1.16), Vector3(7.23, .13, .39), fascia, yaw)
	elif timber:
		_place(block, false, PORT_WALL, frame * Vector3(0, .81, 1.20), Vector3(6.88, 1.36, .18),
			structure.lerp(paving, .21), yaw)
	_verge_bench(block, frame * Vector3(0, .15, .51), yaw, paving)

func _verge_bench(block: Block, origin: Vector3, yaw: float, stone: Color) -> void:
	var timber := Color("#776550").lerp(stone, .29)
	var frame := Transform3D(Basis(Vector3.UP, yaw), origin)
	for side: float in [-1.0, 1.0]:
		var leg := frame * Vector3(side * .64, .26, 0)
		_place(block, true, BOX, leg, Vector3(.085, .51, .43), DARK, yaw)
		_place(block, true, BOX, leg + frame.basis.z * .19 + Vector3.UP * .37,
			Vector3(.072, .58, .072), DARK, yaw)
	for board: int in 3:
		_place(block, true, PORT_WALL, frame * Vector3(0, .49, -.16 + board * .151),
			Vector3(1.68, .067, .138), timber, yaw)
	for rest: float in [.65, .81]:
		_place(block, true, PORT_WALL, frame * Vector3(0, rest, .20),
			Vector3(1.68, .138, .055), timber, yaw)

func _lamp(block: Block, at: Vector2) -> void:
	var base := _base(block, at)
	_place(block, true, ROUND, base + Vector3.UP * 2.35, Vector3(.16, 4.7, .16), STEEL)
	_place(block, true, BOX, base + Vector3(.37, 4.63, 0), Vector3(.92, .13, .08), STEEL)
	_place(block, true, BOX, base + Vector3(.76, 4.64, 0), Vector3(.35, .12, .36), DARK)
	_place(block, true, OPAL, base + Vector3(.76, 4.56, 0), Vector3(.27, .09, .28), Color("#c7bc99"))
	_add_lamp_mount(block.origin + base + Vector3(.76, 4.5, 0), Vector3(1.9, -4.5, 0),
		STREET_LAMP_TONES[block.style], 1.55)

func _build_road_lamps(district: Node3D, city: Dictionary, segments: Array[Dictionary]) -> void:
	var poles := Node3D.new()
	poles.name = "StreetPoles"
	poles.position = city.center
	district.add_child(poles)
	var fixtures := {}
	var tint: Color = STREET_LAMP_TONES[city.style]
	var metal := Color("#515b55") if city.style == "mountain" else STEEL.darkened(.25)
	for segment: Dictionary in segments:
		if segment.city_id != city.id or segment.id == "beacon_harbor_ave_2_2":
			continue
		var points: PackedVector3Array = segment.points
		var forward := (points[-1] - points[0]).slide(Vector3.UP).normalized()
		var arterial: bool = segment.lanes_each_way > 1
		var pole_count := 2 if arterial else 1
		var side := 1.0 if posmod(String(segment.id).hash(), 2) == 0 else -1.0
		var verge: float = float(segment.width) * .5 + float(segment.sidewalk_width) - .37
		for index: int in pole_count:
			var fraction := (.27 + .46 * index) if arterial else .50
			var outward := forward.cross(Vector3.UP) * side
			var base := points[0].lerp(points[-1], fraction) + outward * verge
			base.y = _world.height_at(base.x, base.z) + float(segment.sidewalk_offset)
			var height := 6.05 if arterial else 5.05
			var pole := Transform3D(Basis(Vector3.UP, atan2(outward.x, outward.z)), base - poles.position)
			for part: Array in [
				[ROUND, Vector3(0, .19, 0), Vector3(.27, .37, .27), metal.darkened(.11)],
				[ROUND, Vector3(0, height * .5, 0), Vector3(.109, height, .109), metal],
				[BOX, Vector3(0, height - .055, -.57), Vector3(.080, .074, 1.17), metal],
				[BOX, Vector3(0, height - .03, -1.15), Vector3(.286, .11, .48), metal.darkened(.15)],
				[OPAL, Vector3(0, height - .09, -1.17), Vector3(.22, .048, .37), tint.darkened(.21)],
			]:
				var parts: Array = fixtures.get_or_add(part[0], [])
				parts.append([Transform3D(pole.basis.scaled_local(part[2]), pole * part[1]), part[3]])
			_add_lamp_mount(base + Vector3.UP * (height - .13) - outward * 1.17,
				-outward * (4.8 if arterial else 3.25) - Vector3.UP * height, tint, 2.7 if arterial else 2.15)
			side = -side
	_flush(fixtures, poles, true)

func _add_lamp_mount(origin: Vector3, aim: Vector3, tint: Color, energy: float) -> void:
	_lamp_mounts.append({"pose": Transform3D(Basis.looking_at(aim), origin), "tint": tint, "energy": energy})

func _create_streetlights() -> void:
	var lights := Node3D.new()
	lights.name = "NearbyStreetLighting"
	add_child(lights)
	_streetlight_sites.resize(CITY_LIGHT_COUNT)
	_streetlight_sites.fill(-1)
	for index: int in CITY_LIGHT_COUNT:
		var lamp := SpotLight3D.new()
		lamp.name = "StreetLight%d" % index
		lamp.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		lamp.spot_range = 25.0
		lamp.spot_angle = 56.0
		lamp.spot_angle_attenuation = 1.56
		lamp.spot_attenuation = .94
		lamp.light_specular = .58
		lamp.distance_fade_enabled = true
		lamp.distance_fade_begin = 58.0
		lamp.distance_fade_length = CITY_LIGHT_DISTANCE - lamp.distance_fade_begin
		lamp.hide()
		lights.add_child(lamp)
		_streetlights.append(lamp)

func _update_streetlights(at: Vector3) -> void:
	var nearby: Array[int] = []
	var distances: Dictionary[int, float] = {}
	for site_index: int in _lamp_mounts.size():
		var site := _lamp_mounts[site_index]
		var distance: float = site.pose.origin.distance_squared_to(at)
		if distance < CITY_LIGHT_DISTANCE * CITY_LIGHT_DISTANCE:
			nearby.append(site_index)
			distances[site_index] = distance
	if nearby.size() > _streetlights.size():
		nearby.sort_custom(func(a: int, b: int) -> bool: return distances[a] < distances[b])
		nearby.resize(_streetlights.size())
	# A change in distance rank must not move lights that are still in range.
	for slot: int in _streetlight_sites.size():
		if _streetlight_sites[slot] >= 0 and not nearby.has(_streetlight_sites[slot]):
			_streetlights[slot].hide()
			_streetlight_sites[slot] = -1
	for site_index: int in nearby:
		if _streetlight_sites.has(site_index):
			continue
		var slot := _streetlight_sites.find(-1)
		var lamp := _streetlights[slot]
		var site := _lamp_mounts[site_index]
		_streetlight_sites[slot] = site_index
		lamp.global_transform = site.pose
		lamp.light_color = site.tint
		lamp.light_energy = float(site.energy) * _evening
		lamp.show()

func _container(block: Block, at: Vector2, color: Color, yaw: float) -> void:
	var base := _base(block, at)
	var size := Vector3(9.8, 2.5, 2.7)
	_place(block, false, BOX, base + Vector3.UP * 1.25, size, color, yaw, true)
	for x: float in [-4.5, -3.6, -2.7, -1.8, -.9, 0.0, .9, 1.8, 2.7, 3.6, 4.5]:
		var rib := Vector3(x, 1.26, -1.35).rotated(Vector3.UP, yaw)
		_place(block, true, BOX, base + rib, Vector3(.095, 2.42, .10), color.lightened(.12), yaw)

func _yard_tank(block: Block, at: Vector2, diameter: float, height: float) -> void:
	var base := _base(block, at)
	var enamel := Color("#919489") if block.style == "harbor" else Color("#a49b85")
	var seam := enamel.darkened(.17)
	_place(block, false, ROUND, base + Vector3.UP * (height * .5),
		Vector3(diameter, height, diameter), enamel, 0.0, true)
	_place(block, false, ROUND, base + Vector3.UP * (height + .16),
		Vector3(diameter + .34, .32, diameter + .34), STEEL)
	_place(block, false, ROUND, base + Vector3.UP * .19,
		Vector3(diameter + .24, .38, diameter + .24), seam.darkened(.16))
	for fraction: float in [.26, .51, .76]:
		_place(block, true, ROUND, base + Vector3.UP * (height * fraction),
			Vector3(diameter + .042, .068, diameter + .042), seam)

	# The service ladder and pipe work stream with the block's nearby details.
	var face := diameter * .5
	var ladder := Vector3(-diameter * .17, 0, face + .15)
	for side: float in [-1.0, 1.0]:
		_place(block, true, BOX, base + ladder + Vector3(side * .245, height * .5 + .19, 0),
			Vector3(.052, height + .66, .062), DARK)
		for fraction: float in [.14, .50, .88]:
			_place(block, true, BOX, base + ladder + Vector3(side * .245, height * fraction, -.24),
				Vector3(.085, .085, .51), DARK)
	for rung: int in int(height / .33):
		_place(block, true, BOX, base + ladder + Vector3(0, .40 + rung * .33, 0),
			Vector3(.49, .039, .044), STEEL.lightened(.16))

	var pipe := base + Vector3(diameter * .21, 0, face + .14)
	var inlet_height := height * .46
	_place(block, true, ROUND, pipe + Vector3.UP * (inlet_height * .5),
		Vector3(.23, inlet_height, .23), seam.darkened(.18))
	_place(block, true, ROUND, pipe + Vector3(0, inlet_height - .04, -.25),
		Vector3(.23, .58, .23), seam.darkened(.18), 0.0, false, Vector3(PI * .5, 0, 0))
	_place(block, true, BALL, pipe + Vector3.UP * (inlet_height - .04),
		Vector3(.23, .23, .23), seam.darkened(.18))
	for y: float in [.62, inlet_height - .45]:
		_place(block, true, ROUND, pipe + Vector3.UP * y, Vector3(.31, .09, .31), DARK)
	_place(block, true, ROUND, base + Vector3(diameter * .16, height + .51, -.58),
		Vector3(.30, .62, .30), DARK)
	_place(block, true, ROUND, base + Vector3(diameter * .16, height + .81, -.58),
		Vector3(.47, .14, .47), STEEL)

func _crane(block: Block, at: Vector2) -> void:
	var base := _base(block, at)
	var paint := Color("#aa753c")
	_place(block, false, BOX, base + Vector3.UP * 9.5, Vector3(2.2, 19, 2.2), paint, 0.0, true)
	_place(block, false, BOX, base + Vector3(-7, 19, 0), Vector3(19, .85, 1.4), paint)
	_place(block, true, BOX, base + Vector3(-15.0, 15, 0), Vector3(.09, 8.0, .09), DARK)

func _build_wayfinding(segments: Array[Dictionary], cities: Array[Dictionary]) -> void:
	var signs := Block.new()
	signs.root = Node3D.new()
	signs.root.name = "RouteSigns"
	add_child(signs.root)
	for segment: Dictionary in segments:
		if segment.category == "city":
			continue
		var points: PackedVector3Array = segment.points
		var labels := [segment.title.get_slice(" · ", 0), segment.title.get_slice(" · ", 1)]
		if segment.category == "interstate":
			for city: Dictionary in cities:
				if segment.to == city.id + "_junction":
					labels[1] = city.title + "   •   NEXT RIGHT"
		var index := points.size() - 10 if segment.category == "interstate" else 11
		var at := points[index]
		var direction := (points[index + 1] - points[index - 1]).slide(Vector3.UP).normalized()
		var right := direction.cross(Vector3.UP)
		var p := at + right * (float(segment.width) * .5 + 3.5)
		var base := _ground(Vector2(p.x, p.z))
		var yaw := atan2(-direction.x, -direction.z)
		var color := Color("#396754") if segment.category == "interstate" else Color("#475767")
		var sign_at := base + Vector3.UP * 3.15
		_place(signs, false, BOX, sign_at, Vector3(5.8, 1.24, .24), color, yaw)
		for offset: float in [-1.9, 1.9]:
			_place(signs, false, BOX, base + Vector3.UP * 1.59 + right * offset, Vector3(.13, 3.18, .13), STEEL)
		_label(signs.root, sign_at - direction * .128, yaw, "\n".join(labels), .012, 128.0)
	_flush(signs.skyline, signs.root, true)

func _wall(palette: Dictionary) -> Color:
	return Color(palette.walls[_rng.randi_range(0, palette.walls.size() - 1)])

func _ground(at: Vector2) -> Vector3:
	return Vector3(at.x, _world.height_at(at.x, at.y), at.y)

func _base(block: Block, offset: Vector2) -> Vector3:
	var at := Vector2(block.origin.x, block.origin.z) + offset
	return _ground(at) - block.origin

func _place(block: Block, detailed: bool, kind: String, at: Vector3, size: Vector3, color: Color,
		yaw: float = 0.0, solid: bool = false, pitch_roll: Vector3 = Vector3.ZERO) -> void:
	var figures := block.props if detailed else block.skyline
	if not figures.has(kind):
		figures[kind] = []
	var rotation := Basis.from_euler(pitch_roll + Vector3(0, yaw, 0))
	figures[kind].append([Transform3D(rotation.scaled_local(size), at), color])
	if solid:
		block.solids.append([kind, at, size, yaw])

func _prepare_meshes() -> void:
	var cylinder := CylinderMesh.new()
	cylinder.radial_segments = 12
	cylinder.rings = 0
	cylinder.height = 1.0
	cylinder.top_radius = .5
	cylinder.bottom_radius = .5
	var cone := cylinder.duplicate() as CylinderMesh
	cone.top_radius = 0.0
	var ball := SphereMesh.new()
	ball.radial_segments = 10
	ball.rings = 5
	ball.height = 1.0
	ball.radius = .5
	var box := BoxMesh.new()
	box.size = Vector3.ONE
	var roof := PrismMesh.new()
	roof.size = Vector3.ONE
	var shed := PrismMesh.new()
	shed.size = Vector3.ONE
	shed.left_to_right = .82
	_primitives = {BOX: box, GABLE: roof, ROUND: cylinder, CONE: cone, BALL: ball}
	# 站前板面保留原有尺寸与批次，按真实米制生成接缝。
	var plaza := ShaderMaterial.new()
	plaza.shader = preload("res://assets/weather/harbor_paving.gdshader")
	plaza.set_shader_parameter("surface_kind", 5)
	plaza.set_shader_parameter("gravel", preload("res://assets/surfaces/brown_mud_rocks_01_color.jpg"))
	plaza.set_shader_parameter("gravel_normal_map", preload("res://assets/surfaces/brown_mud_rocks_01_normal.jpg"))
	_primitives[STATION_PLAZA] = box
	_finishes[STATION_PLAZA] = plaza
	var frame := SurfaceTool.new()
	frame.begin(Mesh.PRIMITIVE_TRIANGLES)
	for edge: float in [-1.0, 1.0]:
		frame.append_from(box, 0, Transform3D(Basis.from_scale(Vector3(.065, 1, 1)), Vector3(edge * .4675, 0, 0)))
		frame.append_from(box, 0, Transform3D(Basis.from_scale(Vector3(.87, .072, 1)), Vector3(0, edge * .464, 0)))
	_primitives[WINDOW_FRAME] = frame.commit()
	var surface_kinds := {BRICK: 0, CONCRETE: 1, WINDOW: 2, SEAM_ROOF: 3, SEAM_PANEL: 3, SAWTOOTH: 3,
		CANVAS: 4, OPAL: 5, TOWER_GLASS: 6, SHUTTER: 7}
	var surface_meshes := {SEAM_ROOF: roof, SAWTOOTH: shed}
	var facade_finishes: Dictionary = {}
	for kind: String in surface_kinds:
		_primitives[kind] = surface_meshes.get(kind, box)
		var surface: int = surface_kinds[kind]
		if not facade_finishes.has(surface):
			var finish := ShaderMaterial.new()
			finish.shader = FACADE
			finish.set_shader_parameter("surface_kind", surface)
			if surface <= 1:
				finish.set_shader_parameter("plaster_scan", PLASTER_SCAN)
			facade_finishes[surface] = finish
		_finishes[kind] = facade_finishes[surface]
	var glass := ShaderMaterial.new()
	glass.shader = SHOP_WINDOW
	var display := BoxMesh.new()
	display.material = glass
	_primitives[SHOP_GLASS] = display
	_finishes[SHOP_GLASS] = glass
	_primitives[PORT_GLASS] = box
	var port_glass := ShaderMaterial.new()
	port_glass.shader = PORT_WINDOWS
	port_glass.set_shader_parameter("projected_panes", true)
	_finishes[PORT_GLASS] = port_glass
	for kind: String in [PORT_WALL, PORT_ROOF, RUBBLE]:
		_primitives[kind] = roof if kind == PORT_ROOF else box
		var finish := ShaderMaterial.new()
		finish.shader = PORT_FINISH
		finish.set_shader_parameter("finish", {PORT_WALL: 1, PORT_ROOF: 2, RUBBLE: 5}[kind])
		finish.set_shader_parameter("masonry", preload("res://assets/surfaces/brown_mud_rocks_01_color.jpg"))
		_finishes[kind] = finish
	_primitives[ADOBE] = box
	var adobe := ShaderMaterial.new()
	adobe.shader = PORT_FINISH
	adobe.set_shader_parameter("finish", 6)
	adobe.set_shader_parameter("masonry", PLASTER_SCAN)
	_finishes[ADOBE] = adobe
	_primitives[ARCH] = _arch_mesh()
	_finishes[ARCH] = adobe
	var tree := TREE_SCENE.instantiate() as Node3D
	var model := tree.get_node("Tree") as MeshInstance3D
	_tree_basis = model.transform
	var tree_bounds := _tree_basis * model.get_aabb()
	_tree_height = maxf(.05, tree_bounds.size.y)
	_tree_base = tree_bounds.position.y
	_primitives[CITY_TREE] = model.mesh
	tree.free()
	_vertex_material = StandardMaterial3D.new()
	_vertex_material.vertex_color_use_as_albedo = true
	_vertex_material.vertex_color_is_srgb = true
	_vertex_material.roughness = .88

func _arch_mesh() -> ArrayMesh:
	var mesh := SurfaceTool.new()
	mesh.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(12):
		var angle := PI * i / 12.0
		var next := PI * (i + 1) / 12.0
		var x := -.5 * cos(angle)
		var end := -.5 * cos(next)
		var arch := -.50 + sin(angle) * .64
		var end_arch := -.50 + sin(next) * .64
		for side: float in [-.5, .5]:
			_arch_quad(mesh, Vector3(x, arch, side), Vector3(end, end_arch, side),
				Vector3(end, .5, side), Vector3(x, .5, side), Vector3(0, 0, signf(side)))
		_arch_quad(mesh, Vector3(x, arch, -.5), Vector3(end, end_arch, -.5),
			Vector3(end, end_arch, .5), Vector3(x, arch, .5), Vector3.DOWN)
	_arch_quad(mesh, Vector3(-.5, .5, -.5), Vector3(.5, .5, -.5), Vector3(.5, .5, .5),
		Vector3(-.5, .5, .5), Vector3.UP)
	for x: float in [-.5, .5]:
		_arch_quad(mesh, Vector3(x, -.5, -.5), Vector3(x, -.5, .5), Vector3(x, .5, .5),
			Vector3(x, .5, -.5), Vector3(signf(x), 0, 0))
	mesh.index()
	return mesh.commit()

func _arch_quad(mesh: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, outward: Vector3) -> void:
	var normal := (c - a).cross(b - a).normalized()
	var flip := normal.dot(outward) < 0.0
	mesh.set_normal(-normal if flip else normal)
	for vertex: Vector3 in ([a, c, b, a, d, c] if flip else [a, b, c, a, c, d]):
		mesh.add_vertex(vertex)

func _flush(figures: Dictionary, parent: Node3D, shadow: bool) -> void:
	for kind: String in figures:
		var rows: Array = figures[kind]
		if kind in DISTRICT_PLANTS:
			var tree := kind in ["pine", "broadleaf"]
			_plants.build_batch(parent, kind, rows, Vector3.ZERO, 186.0 if tree else 116.0, tree)
			continue
		var mesh := MultiMesh.new()
		mesh.transform_format = MultiMesh.TRANSFORM_3D
		mesh.use_colors = kind != CITY_TREE
		mesh.mesh = _primitives[kind]
		mesh.instance_count = rows.size()
		mesh.buffer = _batch_buffer(rows, mesh.use_colors, _finishes.has(kind))
		var group := MultiMeshInstance3D.new()
		group.name = kind
		group.multimesh = mesh
		if kind == CITY_TREE:
			group.visibility_range_end = 215.0
			group.visibility_range_end_margin = 28.0
		elif kind != SHOP_GLASS:
			group.material_override = _finishes.get(kind, _vertex_material)
		if not shadow or kind in [OPAL, WINDOW, PORT_GLASS, TOWER_GLASS]:
			group.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(group)

func _batch_buffer(rows: Array, with_color: bool, linear: bool) -> PackedFloat32Array:
	var stride := 16 if with_color else 12
	var buffer := PackedFloat32Array()
	buffer.resize(stride * rows.size())
	var offset := 0
	for row: Array in rows:
		var pose: Transform3D = row[0]
		var basis := pose.basis
		var at := pose.origin
		buffer[offset] = basis.x.x
		buffer[offset + 1] = basis.y.x
		buffer[offset + 2] = basis.z.x
		buffer[offset + 3] = at.x
		buffer[offset + 4] = basis.x.y
		buffer[offset + 5] = basis.y.y
		buffer[offset + 6] = basis.z.y
		buffer[offset + 7] = at.y
		buffer[offset + 8] = basis.x.z
		buffer[offset + 9] = basis.y.z
		buffer[offset + 10] = basis.z.z
		buffer[offset + 11] = at.z
		if with_color:
			var tint: Color = row[1].srgb_to_linear() if linear else row[1]
			buffer[offset + 12] = tint.r
			buffer[offset + 13] = tint.g
			buffer[offset + 14] = tint.b
			buffer[offset + 15] = tint.a
		offset += stride
	return buffer

func weather_surface_materials() -> Array[ShaderMaterial]:
	return [_finishes[BRICK], _finishes[CONCRETE], _finishes[PORT_WALL],
		_finishes[PORT_ROOF], _finishes[RUBBLE], _finishes[ADOBE], _finishes[STATION_PLAZA]]

func set_evening(amount: float) -> void:
	if amount == _evening:
		return
	var was_lit := _evening > .001
	_evening = amount
	if _finishes.has(WINDOW):
		for kind: String in [WINDOW, PORT_GLASS, SHOP_GLASS, TOWER_GLASS, OPAL]:
			_finishes[kind].set_shader_parameter("evening", amount)
	if _streetlights.is_empty():
		return
	if _evening <= .001:
		if was_lit:
			for lamp: SpotLight3D in _streetlights:
				lamp.hide()
			_streetlight_sites.fill(-1)
	elif not was_lit:
		var camera := get_viewport().get_camera_3d()
		if camera != null:
			_update_streetlights(camera.global_position)
	else:
		for slot: int in _streetlight_sites.size():
			var site_index := _streetlight_sites[slot]
			if site_index >= 0:
				_streetlights[slot].light_energy = float(_lamp_mounts[site_index].energy) * _evening

func _load_detail(block: Block) -> void:
	block.detail = Node3D.new()
	block.detail.name = "FacadeDetail"
	_flush(block.props, block.detail, false)
	if not block.sign_title.is_empty():
		_label(block.detail, block.sign_at, block.sign_yaw, block.sign_title, .018, 98.0)
	for sign_data: Dictionary in block.frontage_signs:
		_label(block.detail, sign_data.at, sign_data.yaw, sign_data.title, .010, 76.0)
	block.root.add_child(block.detail)

func _load_collision(block: Block) -> void:
	block.collision = StaticBody3D.new()
	block.collision.name = "BuildingCollision"
	block.collision.add_to_group("regional_building")
	block.collision.add_to_group("large_building")
	for solid: Array in block.solids:
		var size: Vector3 = solid[2]
		var collider := CollisionShape3D.new()
		if solid[0] == ROUND:
			var cylinder := CylinderShape3D.new()
			cylinder.height = size.y
			cylinder.radius = size.x * .5
			collider.shape = cylinder
		else:
			var box := BoxShape3D.new()
			box.size = size
			collider.shape = box
		collider.position = solid[1]
		collider.rotation.y = solid[3]
		block.collision.add_child(collider)
	block.root.add_child(block.collision)

func _label(parent: Node3D, at: Vector3, yaw: float, title: String, pixel: float, distance: float) -> void:
	var label := Label3D.new()
	label.text = title
	label.position = at
	label.rotation.y = yaw
	label.pixel_size = pixel
	label.font_size = 34
	label.outline_size = 2
	label.modulate = Color("#fcf2d9")
	label.visibility_range_end = distance
	parent.add_child(label)
