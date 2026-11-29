extends Control

const East = preload("res://scripts/east_routes.gd")
const Town = preload("res://scripts/town_routes.gd")
const ACCENT := Color("#63dccb")
const INK := Color("#0b1620")
const SEA := Color("#132d3a")
const LAND := Color("#29413e")
const TEXT := Color("#edf5f3")
const MUTED := Color("#9ab6bd")
const HIGHWAY_INK := Color("#efcb83")
const ARTERIAL_INK := Color("#cde2d3")
const COLORS := [TEXT, Color("#f4c781"), Color("#a8e0a5"), Color("#89cdf6"), Color("#dcb8ff"), ACCENT, Color("#f0a67c")]
const ORIGINAL_AREA := Rect2(-640, -1020, 5150, 2070)
const MAINS := ["island", "crossing", "mainland", "yunridge", "mirror_west", "mirror_east", "east_cliff"]
const REGIONS := [
	["海岸环岛", Vector2(0, 362), 0.0],
	["大陆海岸", Vector2(1570, 350), 0.0],
	["东岬半岛", Vector2(4040, 525), 0.0],
	["海滨城区", Vector2(304, -235), .30],
	["北岸盐田", Vector2(1524, -500), .26],
	["南湾", Vector2(1582, 545), .32],
	["云脊高地", Vector2(3210, -690), .24],
	["镜湖", Vector2(3160, -60), .24],
	["赤湾", Vector2(3850, 670), .24],
	["海峡大桥", Vector2(794, -171), .24],
]

var center := Vector2(1900, 0)
var zoom := .18
var pointer := Vector2.ZERO
var rider := Vector2.ZERO
var yaw := 0.0
var area := ORIGINAL_AREA
var selected: Dictionary = {}
var destination: Dictionary = {}
var filtered: Array[Dictionary] = []
var show_filtered := false
var guidance := PackedVector3Array()
var waypoints: Array[Dictionary] = []
var font: Font

var _land: Array[PackedVector2Array] = []
var _lake := PackedVector2Array()
var _river := PackedVector2Array()
var _pans: Array[Rect2] = []
var _roads: Array[Dictionary] = []
var _regions: Array = []
var _contour_major := PackedVector2Array()
var _contour_minor := PackedVector2Array()
var _monterey := false

func setup(world: Node3D) -> void:
	_land.clear()
	_lake.clear()
	_river.clear()
	_pans = []
	_roads.clear()
	_monterey = "is_monterey" in world
	if _monterey:
		area = world.bounds
		_land.assign(world.land_polygons)
		if _land.is_empty():
			_land.append(world.outline)
		_regions = [["Monterey · Cannery Row", Vector2.ZERO, 0.0]]
		for route: Dictionary in world.routes:
			_add_road(route.points, route.category == "arterial", false, false, false, false, route.category)
		for coast: PackedVector2Array in world.coastlines:
			var line := PackedVector3Array()
			for at: Vector2 in coast:
				line.append(Vector3(at.x, 0.0, at.y))
			_add_road(line, false, false, false, false, false, "shore")
		_build_contours(world)
		return
	_regions = REGIONS.duplicate()
	area = ORIGINAL_AREA
	var island := PackedVector2Array()
	var points: PackedVector3Array = world.routes[0].points
	for index: int in range(0, points.size()-1, 16):
		island.append(_flat(points[index])*1.046)
	_land.append(island)
	_land.append_array(Geometry2D.merge_polygons(world.mainland.outline, world.mainland.east.outline))
	_pans = world.mainland.north.PONDS
	for point: Vector3 in world.mainland.inland.river:
		_river.append(_flat(point))
	for index: int in 72:
		var angle := TAU*float(index)/72.0
		_lake.append(East.LAKE+Vector2(cos(angle),sin(angle))*East.LAKE_RADII*.91)
	for route: Dictionary in world.routes:
		var main: bool = route.id in MAINS or float(route.width) >= 8.1
		var kind := str(route.get("category", "")) if route.get("regional", false) else ""
		_add_road(route.points, main, route.dirt, route.id == "crossing" or route.get("bridge", false),
			route.get("closed", false), false, kind)
	for access: Dictionary in world.pullouts:
		_add_road(access.points, false, access.dirt, false, false, true)
	var regional: Variant = world.get("regional")
	if regional != null:
		_land.append(regional.legacy_outline)
		_land.append(regional.frontier_outline)
		area = area.merge(regional.bounds.grow(85.0))
		for city: Dictionary in regional.cities:
			var label_at := Vector2(city.center.x, city.bounds.position.y - 62.0)
			_regions.append([city.title, label_at, 0.0])
	for road: Dictionary in _roads:
		area = area.merge(road.bounds.grow(85.0))
	_build_contours(world)

func _add_road(points: PackedVector3Array, main: bool, dirt: bool, bridge: bool, loop: bool,
		access: bool = false, kind: String = "") -> void:
	if points.size() < 2:
		return
	var detail := PackedVector2Array()
	var broad := PackedVector2Array()
	var bounds := Rect2(_flat(points[0]), Vector2.ZERO)
	for index: int in range(0, points.size(), 2):
		var point := _flat(points[index])
		detail.append(point)
		if index % 8 == 0:
			broad.append(point)
		bounds = bounds.expand(point)
	var last := _flat(points[0] if loop else points[-1])
	detail.append(last)
	broad.append(last)
	_roads.append({"detail": detail, "broad": broad, "bounds": bounds.grow(1), "main": main,
		"dirt": dirt, "bridge": bridge, "access": access, "kind": kind})

func _build_contours(world: Node3D) -> void:
	const STEP := 28.0
	_contour_major.clear()
	_contour_minor.clear()
	var origin := ORIGINAL_AREA.position + ((area.position - ORIGINAL_AREA.position) / STEP).floor() * STEP
	var columns := ceili((area.end.x - origin.x) / STEP) + 1
	var rows := ceili((area.end.y - origin.y) / STEP) + 1
	var heights := PackedFloat32Array()
	heights.resize(columns*rows)
	for row: int in rows:
		for col: int in columns:
			var point := origin + Vector2(col, row) * STEP
			var land := false
			for shape: PackedVector2Array in _land:
				if Geometry2D.is_point_in_polygon(point, shape):
					land = true
					break
			var frontier: bool = point.x > 8064.0 or (point.x > 7640.0 and absf(point.y) > 1152.0)
			heights[row*columns+col] = world.mainland.height_at(point.x, point.y) \
				if land and frontier else (world.height_at(point.x, point.y) if land else 0.0)
	for row: int in rows-1:
		for col: int in columns-1:
			var index := row*columns+col
			var height := Vector4(heights[index], heights[index+1], heights[index+columns+1], heights[index+columns])
			var min_height := minf(minf(height.x,height.y),minf(height.z,height.w))
			var max_height := maxf(maxf(height.x,height.y),maxf(height.z,height.w))
			var bottom := maxi(1, ceili(min_height/20.0))
			var top := floori(max_height/20.0)
			if top < bottom:
				continue
			var point := origin + Vector2(col, row) * STEP
			var corners := [point,point+Vector2(STEP,0),point+Vector2(STEP,STEP),point+Vector2(0,STEP)]
			for tier: int in range(bottom,top+1):
				var level := 20.0*tier
				var edges := PackedVector2Array()
				for edge: int in 4:
					var next := (edge+1)%4
					if (height[edge] < level) != (height[next] < level):
						edges.append(corners[edge].lerp(corners[next], inverse_lerp(height[edge],height[next],level)))
				if tier%3 == 0:
					_contour_major.append_array(edges)
				else:
					_contour_minor.append_array(edges)

func screen(at: Vector2) -> Vector2:
	return (at-center)*zoom+size*.5

func world_at(at: Vector2) -> Vector2:
	return (at-size*.5)/zoom+center

func _draw() -> void:
	if font == null or _land.is_empty():
		return
	draw_polygon(PackedVector2Array([Vector2.ZERO, Vector2(size.x,0), size, Vector2(0,size.y)]),
		PackedColorArray([SEA,Color("#112a37"),Color("#193744"),Color("#183643")]))
	var visible_world := Rect2(world_at(Vector2.ZERO),size/zoom).grow(45.0/zoom)
	for coast: PackedVector2Array in _land:
		var outline := _project(coast)
		draw_colored_polygon(outline, LAND)
		outline.append(outline[0])
		draw_polyline(outline, Color("#77acaa"), 1.25, true)
	# Elevations come from the rideable terrain. Minor contours join at town scale.
	if zoom >= .26 and _contour_minor.size() > 1:
		draw_multiline(_project(_contour_minor), Color("#3b5650"), 1.0, true)
	if _contour_major.size() > 1:
		draw_multiline(_project(_contour_major), Color("#48695c"), 1.1, true)
	if _lake.size() >= 3:
		var lake := _project(_lake)
		draw_colored_polygon(lake, Color("#214650"))
		lake.append(lake[0])
		draw_polyline(lake, Color("#5c9395"), 1.15, true)
	if _river.size() > 1:
		draw_polyline(_project(_river), Color("#4c8088"), clampf(zoom*13.0, 1.6, 7.0), true)
	for pan: Rect2 in _pans:
		draw_rect(Rect2(screen(pan.position),pan.size*zoom),Color("#527877"))
	if not _monterey and zoom > .55:
		var pad := Rect2(screen(Town.PAD.position),Town.PAD.size*zoom)
		draw_rect(pad, Color("#3a5255"))
		draw_rect(pad, Color("#8ebac3"),false,1.2)
	_draw_grid(visible_world)
	_draw_roads(visible_world)
	_draw_guidance()
	_draw_symbols()
	_draw_route_markers()
	if _monterey:
		_draw_monterey_extent()
	_draw_reference()
	_draw_reticle()

func _draw_monterey_extent() -> void:
	# 遮住测绘边界以外的底图和道路，避免将场景外误画成海湾。
	var extent := Rect2(screen(area.position), area.size * zoom).intersection(Rect2(Vector2.ZERO, size))
	var unmapped := Color("#111e27")
	draw_rect(Rect2(0.0, 0.0, size.x, extent.position.y), unmapped)
	draw_rect(Rect2(0.0, extent.end.y, size.x, size.y - extent.end.y), unmapped)
	draw_rect(Rect2(0.0, extent.position.y, extent.position.x, extent.size.y), unmapped)
	draw_rect(Rect2(extent.end.x, extent.position.y, size.x - extent.end.x, extent.size.y), unmapped)

func _draw_grid(visible_world: Rect2) -> void:
	var step := 500 if zoom < .35 else (200 if zoom < .82 else 100)
	var lines := PackedVector2Array()
	for x: int in range(floori(visible_world.position.x/step)*step, ceili(visible_world.end.x), step):
		var x_pixel := screen(Vector2(x,0)).x
		lines.append(Vector2(x_pixel,0))
		lines.append(Vector2(x_pixel,size.y))
	for y: int in range(floori(visible_world.position.y/step)*step, ceili(visible_world.end.y), step):
		var y_pixel := screen(Vector2(0,y)).y
		lines.append(Vector2(0,y_pixel))
		lines.append(Vector2(size.x,y_pixel))
	draw_multiline(lines,Color(.59,.77,.76,.09),1.0)

func _draw_roads(visible: Rect2) -> void:
	for hierarchy: int in 3:
		_draw_road_layer(visible, hierarchy)

func _draw_road_layer(visible: Rect2, hierarchy: int) -> void:
	for road: Dictionary in _roads:
		var highway: bool = road.kind in ["freeway", "motorway", "highway", "interstate"]
		var arterial: bool = road.kind in ["arterial", "national", "trunk", "us_route", "us_highway"]
		var layer := 2 if highway else (1 if arterial or road.main else 0)
		if layer != hierarchy:
			continue
		if not visible.intersects(road.bounds):
			continue
		if (road.access and zoom < .65) or (road.kind == "city" and not road.main and zoom < .16):
			continue
		var points: PackedVector2Array = road.detail if zoom >= .35 else road.broad
		var line := _project(points)
		if road.kind == "shore":
			draw_polyline(line, Color("#618990"), 1.5, true)
			continue
		var width := 3.0 if road.main else 1.7
		width += clampf((zoom-.22)*1.55,0.0,3.2)
		var tint := Color("#bbd3cb") if road.main else Color("#91aaa1")
		if highway:
			width += 1.7
			tint = HIGHWAY_INK
		elif arterial:
			width += .7
			tint = ARTERIAL_INK
		if road.dirt: tint = Color("#c7a678")
		if road.bridge: tint = Color("#9de1e7")
		if road.access: tint = tint.darkened(.23)
		draw_polyline(line, INK, width+2.0, true)
		draw_polyline(line, tint, width, true)

func _draw_guidance() -> void:
	if guidance.size() >= 2:
		var trail := PackedVector2Array()
		for point: Vector3 in guidance:
			trail.append(screen(_flat(point)))
		var tint := ACCENT if not destination.is_empty() else Color("#f1c487")
		draw_polyline(trail, Color("#102f31"), 10.0, true)
		draw_polyline(trail, tint, 5.0, true)

func _draw_route_markers() -> void:
	var tint := ACCENT if not destination.is_empty() else Color("#f1c487")
	for index: int in waypoints.size():
		var at := screen(_flat(waypoints[index].at))
		draw_circle(at, 12.0, INK, true, -1.0, true)
		draw_circle(at, 10.0, tint, false, 1.8, true)
		draw_string(font, at+Vector2(-4,5),str(index+1),HORIZONTAL_ALIGNMENT_LEFT,-1,13,tint)
	if not destination.is_empty() and waypoints.is_empty():
		var pin := screen(_flat(guidance[-1] if not guidance.is_empty() else destination.at))
		draw_circle(pin, 13.0, INK, true, -1.0, true)
		draw_circle(pin, 10.0, ACCENT, false, 3.0, true)
		draw_circle(pin, 3.0, ACCENT, true, -1.0, true)

func _draw_symbols() -> void:
	var interior := Rect2(Vector2(18,18),size-Vector2(36,36))
	var occupied: Array[Rect2] = []
	var pins: Array[Vector2] = []
	for region: Array in _regions:
		if zoom < float(region[2]):
			continue
		var point := screen(region[1])
		var label_size := 18 if float(region[2]) == 0.0 else 15
		var width := font.get_string_size(region[0], HORIZONTAL_ALIGNMENT_LEFT, -1, label_size).x
		_place_label(point-Vector2(width*.5,10),region[0],label_size,Color("#bbd2ce"),occupied,interior)
	for place: Dictionary in filtered:
		var pixel := screen(_flat(place.at))
		if not interior.has_point(pixel) or place == selected:
			continue
		if not show_filtered and zoom < float(place.get("minzoom",0.0)):
			continue
		var crowd := false
		for other: Vector2 in pins:
			if other.distance_squared_to(pixel) < 225.0:
				crowd = true
				break
		if crowd:
			continue
		pins.append(pixel)
		_symbol(pixel, place.category, 7.0, bool(place.get("visited",false)))
		if zoom >= .42 or place.category == 5:
			_place_label(pixel+Vector2(12,-10),place.title,13,TEXT,occupied,interior)
	if not selected.is_empty():
		var at := screen(_flat(selected.at))
		if interior.has_point(at):
			draw_circle(at, 13.0, TEXT, false, 1.5, true)
			_symbol(at, selected.category, 9.0, bool(selected.get("visited",false)))
	var pose := screen(rider)
	if interior.has_point(pose):
		var forward := Vector2(-sin(yaw),-cos(yaw))
		var side := forward.orthogonal()
		draw_circle(pose, 12.0, INK, true, -1.0, true)
		draw_colored_polygon(PackedVector2Array([pose+forward*10,pose-forward*6+side*6,
			pose-forward*3,pose-forward*6-side*6]),TEXT)

func _place_label(at: Vector2, text: String, pixels: int, tint: Color,
		occupied: Array[Rect2], interior: Rect2) -> void:
	var label_size := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels)
	var bounds := Rect2(at, Vector2(label_size.x, pixels+4)).grow(3)
	if not interior.encloses(bounds) or bounds.has_point(pointer):
		return
	for used: Rect2 in occupied:
		if used.intersects(bounds):
			return
	occupied.append(bounds)
	var baseline := at+Vector2(0,pixels)
	draw_string_outline(font,baseline,text,HORIZONTAL_ALIGNMENT_LEFT,-1,pixels,4, INK)
	draw_string(font,baseline,text,HORIZONTAL_ALIGNMENT_LEFT,-1,pixels,tint)

func _symbol(at: Vector2, category: int, radius: float, visited: bool) -> void:
	var tint: Color = COLORS[category] if not visited else Color("#83cca4")
	draw_circle(at,radius+2.0,INK,true,-1.0,true)
	match category:
		1:
			draw_colored_polygon(PackedVector2Array([at+Vector2(0,-radius),at+Vector2(radius,0),
				at+Vector2(0,radius),at+Vector2(-radius,0)]),tint)
		2:
			draw_rect(Rect2(at-Vector2.ONE*radius*.70,Vector2.ONE*radius*1.4),tint)
		3:
			draw_colored_polygon(PackedVector2Array([at+Vector2(0,-radius),
				at+Vector2(radius,radius*.66),at+Vector2(-radius,radius*.66)]),tint)
		4:
			draw_circle(at,radius*.77,tint,false,2.0,true)
			draw_circle(at,2.1,tint,true,-1.0,true)
		5:
			draw_arc(at, radius*.87, 0.0, TAU, 6, tint, 2.1, true)
			draw_circle(at, 2.1, tint, true, -1.0, true)
		6:
			draw_arc(at, radius * .80, PI * .25, TAU + PI * .25, 4, tint, 2.1, true)
			draw_circle(at, 2.1, tint, true, -1.0, true)
		_:
			draw_circle(at,radius*.55,tint,true,-1.0,true)

func _draw_reference() -> void:
	var at := Vector2(size.x-36,39)
	draw_circle(at,22,INK,true,-1.0,true)
	draw_colored_polygon(PackedVector2Array([at+Vector2(0,-9),at+Vector2(5,5),at+Vector2(0,2),at+Vector2(-5,5)]),TEXT)
	draw_string(font,at+Vector2(-4,16),"N",HORIZONTAL_ALIGNMENT_LEFT,-1,10,TEXT)
	var target := 104.0/zoom
	var magnitude := pow(10.0, floor(log(target)/log(10.0)))
	var relative := target/magnitude
	var metres := magnitude*(5.0 if relative >= 5.0 else (2.0 if relative >= 2.0 else 1.0))
	var scale_origin := Vector2(18,size.y-20)
	var stop := scale_origin+Vector2(metres*zoom,0)
	draw_rect(Rect2(scale_origin-Vector2(7,24),Vector2(maxf(87,metres*zoom+14),36)),INK)
	draw_line(scale_origin,stop,TEXT,1.4,true)
	draw_line(scale_origin,scale_origin+Vector2(0,-5),TEXT,1.4,true)
	draw_line(stop,stop+Vector2(0,-5),TEXT,1.4,true)
	var label := "%d m" % int(metres) if metres < 1000.0 else "%.1f km" % (metres/1000.0)
	draw_string(font,scale_origin+Vector2(0,-9),label,HORIZONTAL_ALIGNMENT_LEFT,-1,12,MUTED)

func _draw_reticle() -> void:
	var start := pointer
	for direction: Vector2 in [Vector2.LEFT,Vector2.RIGHT,Vector2.UP,Vector2.DOWN]:
		draw_line(start+direction*7.0,start+direction*17.0,INK,4.0,true)
		draw_line(start+direction*7.0,start+direction*17.0,TEXT,1.6,true)
	draw_circle(start,2.0,TEXT,true,-1.0,true)

func _project(points: PackedVector2Array) -> PackedVector2Array:
	var pixels := PackedVector2Array()
	pixels.resize(points.size())
	var shift := size*.5-center*zoom
	for index: int in points.size():
		pixels[index] = points[index]*zoom+shift
	return pixels

static func _flat(point: Vector3) -> Vector2:
	return Vector2(point.x,point.z)
