extends Node3D
const TireDynamics = preload("res://scripts/ride_dynamics.gd")

const BRIDGE_Z := -140.0
const BRIDGE_END := 1088.0
const BRIDGE_WIDTH := 10.8
const BRIDGE_OVERLAP := 12.0
const BRIDGE_PAVEMENT_LIFT := .073
const LAND_ROAD_WIDTH := 8.2
const FERRY_APRON := Rect2(1036, -254, 88, 60)
const VILLAGE_WIDTH := 7.2
const WIND_TRAIL_WIDTH := 5.8
const VILLAGE_ID := "south_bay"
const WIND_TRAIL_ID := "wind_trail"
const OBSERVATORY_ID := "observatory_road"
const CAMP_ID := "camp_road"
const OBSERVATORY_WIDTH := 7.4
const CAMP_WIDTH := 6.4
const BAY_CENTER_X := 1550.0
const GRID_ORIGIN := Vector2(896, -1920)
const LEGACY_GRID_ORIGIN := Vector2(896, -1152)
const TILE := 128
const STEP := 4
const TILES := Vector2i(78, 30)
const REGIONAL_EDGE := 4608.0
const FIELD_CELL := 32.0
const GROUND_SHADER = preload("res://assets/coast/mainland_ground.gdshader")
const Scenery = preload("res://scripts/mainland_scenery.gd")
const Inland = preload("res://scripts/inland_routes.gd")
const NorthCoast = preload("res://scripts/north_coast_routes.gd")
const East = preload("res://scripts/east_routes.gd")
const AmericanRoutes = preload("res://scripts/american_routes.gd")
const AmericanRoadMesh = preload("res://scripts/american_road_mesh.gd")
const AmericanCityscape = preload("res://scripts/american_cityscape.gd")
const HarborCorridor = preload("res://scripts/harbor_corridor.gd")
const FrontierScenery = preload("res://scripts/frontier_scenery.gd")
const LOOP_KNOTS := [
	Vector3(1140,11,-140), Vector3(1140,11,-236), Vector3(1180,16,-335),
	Vector3(1280,29,-405), Vector3(1430,47,-437), Vector3(1570,64,-408),
	Vector3(1687,80,-325), Vector3(1748,94,-215), Vector3(1706,100,-110),
	Vector3(1576,93,-27), Vector3(1514,82,56), Vector3(1570,72,154),
	Vector3(1685,63,209), Vector3(1782,47,256), Vector3(1739,32,351),
	Vector3(1610,23,412), Vector3(1460,15,430), Vector3(1300,11,405),
	Vector3(1150,10,340), Vector3(1100,10,250), Vector3(1098,10,130),
	Vector3(1123,11,22), Vector3(1139,11,-65),
]

var bridge := PackedVector3Array()
var loop := PackedVector3Array()
var village_road := PackedVector3Array()
var wind_trail := PackedVector3Array()
var gallery := PackedVector3Array()
var observatory_road := PackedVector3Array()
var camp_road := PackedVector3Array()
var observatory_site: Vector3
var camp_site: Vector3
var supply_access := PackedVector3Array()
var scenery: Scenery
var inland := Inland.new()
var north := NorthCoast.new()
var east := East.new()
var regional := AmericanRoutes.new()
var regional_roads: AmericanRoadMesh
var harbor_corridor: HarborCorridor
var stops: Array[Dictionary] = []
var outline := PackedVector2Array()
var _world: Node3D
var _island_end: Vector3
var _field: Dictionary = {}
var _branch_field: Dictionary = {}
var _district_field: Dictionary = {}
var _heights := PackedFloat32Array()
var _height_columns: int
var _ground: ShaderMaterial
var _frontier_ground: ShaderMaterial
var _concrete: StandardMaterial3D
var _bridge_steel: StandardMaterial3D
var _paint: StandardMaterial3D
var _sign_font: SystemFont
var _rail_parts := {}

static func is_bridge_opening(at: Vector3) -> bool:
	return at.x > 380.0 and absf(at.z-BRIDGE_Z) < 8.5

func setup(world: Node3D) -> void:
	_world = world
	var junction: Vector3 = world.Layout.road_point(asin(BRIDGE_Z/555.0))
	_island_end = world.curve.get_closest_point(junction)
	_island_end.z = BRIDGE_Z
	loop = _spline(PackedVector3Array(LOOP_KNOTS), true)
	_make_branches()
	_make_stops()
	_add_corridor(_field, loop, 7.0, 44.0)
	for stop: Dictionary in stops:
		var field := _field if stop.road == "mainland" else _branch_field
		_add_corridor(field, stop.access, 5.0, 23.0)
	_add_corridor(_branch_field, supply_access, 5.5, 17.0)
	_add_corridor(_branch_field, village_road, 8.0, 31.0)
	_add_corridor(_branch_field, wind_trail, 5.8, 25.0)
	_make_new_districts()
	inland.setup(self)
	north.setup(self)
	east.setup(self)
	var quay: PackedVector3Array = east.roads[East.QUAY].points
	var gateway := quay[nearest_index(quay, Vector2(4381, -161))]
	regional.prepare(gateway)
	var landing := PackedVector3Array()
	for x: int in range(1000, 1141, 4):
		landing.append(Vector3(x, _bridge_height(x), BRIDGE_Z))
	_add_corridor(_field, landing, 6.3, 34.0)
	_prepare_materials()
	_build_terrain()
	var frontier_scenery := FrontierScenery.new()
	frontier_scenery.name = "FrontierScenery"
	add_child(frontier_scenery)
	_build_bridge(junction)
	_build_road(loop, LAND_ROAD_WIDTH, .071)
	_ridge_rails()
	_north_coast_rails()
	_flush_rail_meshes()
	var connection := PackedVector3Array()
	for x: int in range(int(BRIDGE_END), 1141, 2):
		connection.append(Vector3(x,height_at(x,BRIDGE_Z),BRIDGE_Z))
	_build_road(connection, BRIDGE_WIDTH-1.4, BRIDGE_PAVEMENT_LIFT)
	bridge.append_array(connection.slice(1))
	world.routes.append({"id":"crossing", "points":bridge, "width":BRIDGE_WIDTH, "dirt":false,
		"joins":[{"at":bridge[0],"road":"island"}]})
	world.routes.append({"id":"mainland", "points":loop, "width":LAND_ROAD_WIDTH, "dirt":false,
		"closed":true,"joins":[{"at":loop[0],"road":"crossing"}]})
	_build_district_roads()
	_build_inland_roads()
	_build_north_coast_roads()
	_build_east_roads()
	_pass_chevrons(observatory_road,OBSERVATORY_WIDTH,Vector2(1880,285))
	_pass_chevrons(inland.roads[Inland.GRANITE].points,inland.roads[Inland.GRANITE].width,Vector2(1494,113))
	_pass_chevrons(east.roads[East.WEATHER].points,east.roads[East.WEATHER].width,Vector2(2635,-817))
	_pass_chevrons(east.roads[East.RIDGE].points,east.roads[East.RIDGE].width,Vector2(3190,-755))
	regional.finish(world)
	frontier_scenery.build(world, self)
	regional_roads = AmericanRoadMesh.new()
	regional_roads.name = "RegionalRoads"
	add_child(regional_roads)
	regional_roads.build(world, regional)
	var regional_scenery := AmericanCityscape.new()
	regional_scenery.name = "RegionalCityscape"
	add_child(regional_scenery)
	regional_scenery.build(world, regional.cities, regional.segments)
	regional.attach_scenery(regional_scenery)
	harbor_corridor = HarborCorridor.new()
	harbor_corridor.name = "HarborCorridor"
	add_child(harbor_corridor)
	harbor_corridor.build(world, regional.segments)
	scenery = Scenery.new()
	add_child(scenery)
	scenery.build(world, self)
	_build_outline()

func contains_ground(x: float, z: float) -> bool:
	var grid := Vector2(x,z)-GRID_ORIGIN
	return grid.x >= 0.0 and grid.y >= 0.0 and grid.x < TILES.x*TILE and grid.y < TILES.y*TILE

func on_deck(x: float, z: float) -> bool:
	return x >= _island_end.x and x <= BRIDGE_END and absf(z-BRIDGE_Z) <= BRIDGE_WIDTH*.5

func _bridge_height(x: float) -> float:
	var crest := _island_end.y - .14 + 8.8*smoothstep(_island_end.x+5.0, _island_end.x+155.0, x)
	return lerpf(crest, 11.0, smoothstep(916.0, BRIDGE_END, x))

func deck_height(x: float) -> float:
	return _bridge_height(x)

func road_recovery(from: Vector3, heading: Vector3) -> Transform3D:
	var nearest := INF
	var point := bridge[0]
	var direction := Vector3.RIGHT
	var selected: Dictionary = {}
	for route: Dictionary in _world.routes:
		var road: PackedVector3Array = route.points
		if not contains_ground(road[0].x,road[0].z) and route.id != "crossing":
			continue
		for i: int in range(1,road.size()-1):
			var at := road[i]
			var distance := Vector2(at.x-from.x,at.z-from.z).length_squared()
			if distance < nearest:
				nearest = distance
				point = at
				direction = (road[i+1]-road[i-1]).slide(Vector3.UP).normalized()
				selected = route
	if direction.dot(heading) < 0.0:
		direction = -direction
	if selected.get("regional", false):
		# Restore in the right travel lane, clear of the I-86 barrier and cross traffic.
		var lane_offset := (float(selected.lane_width) + float(selected.median_width)) * .5
		point += direction.cross(Vector3.UP) * lane_offset
	point.y = _world.height_at(point.x,point.z)+.17
	return Transform3D(Basis.looking_at(direction),point)

func height_at(x: float, z: float) -> float:
	var at := Vector2(x, z)
	var origin := LEGACY_GRID_ORIGIN if AmericanRoutes.Frontier.legacy_edge(at) <= 0.0 else GRID_ORIGIN
	var grid := (at - origin) / STEP
	var cell := Vector2i(grid.floor())
	var offset := grid-Vector2(cell)
	var row := cell.y + int((origin.y - GRID_ORIGIN.y) / STEP)
	var index := row * _height_columns + cell.x
	var a := _heights[index]
	var b := _heights[index+1]
	var c := _heights[index+_height_columns]
	var d := _heights[index+_height_columns+1]
	if offset.x+offset.y <= 1.0:
		return a+(b-a)*offset.x+(c-a)*offset.y
	return d+(c-d)*(1.0-offset.x)+(b-d)*(1.0-offset.y)

func _spline(knots: PackedVector3Array, closed: bool) -> PackedVector3Array:
	var result := PackedVector3Array()
	for i: int in range(knots.size() if closed else knots.size()-1):
		var previous := knots[posmod(i-1,knots.size()) if closed else maxi(0,i-1)]
		var from := knots[i]
		var to := knots[(i+1)%knots.size()]
		var following := knots[(i+2)%knots.size() if closed else mini(knots.size()-1,i+2)]
		var outgoing := from+(to-previous)/6.0
		var incoming := to-(following-from)/6.0
		var steps := ceili(from.distance_to(to)/3.0)
		for sample: int in range(steps):
			result.append(from.bezier_interpolate(outgoing,incoming,to,float(sample)/steps))
	result.append(knots[0] if closed else knots[-1])
	return result

func nearest_index(points: PackedVector3Array, near: Vector2) -> int:
	var best := INF
	var closest := 0
	for i: int in range(points.size()):
		var distance := near.distance_squared_to(Vector2(points[i].x,points[i].z))
		if distance < best:
			best = distance
			closest = i
	return closest

func _make_branches() -> void:
	var west := loop[nearest_index(loop,Vector2(1438,428))]
	var east := loop[nearest_index(loop,Vector2(1654,397))]
	var trailhead := loop[nearest_index(loop,Vector2(1123,22))]
	village_road = _spline(PackedVector3Array([
		west, Vector3(1449,12.1,462), Vector3(1474,9.7,492), Vector3(1510,9.3,501),
		Vector3(1560,9.3,502), Vector3(1608,10.0,501), Vector3(1647,12.6,480),
		Vector3(1659,19.5,442), east,
	]), false)
	wind_trail = _spline(PackedVector3Array([
		trailhead, Vector3(1169,17,49), Vector3(1214,27,91), Vector3(1252,41,141),
		Vector3(1295,53,188), Vector3(1340,52,242), Vector3(1350,43,299),
		Vector3(1377,30,347), Vector3(1415,17,391), west,
	]), false)
	supply_access = _pullout(village_road,Vector2(1517,501),Vector3.FORWARD)

func _make_stops() -> void:
	stops.append({"id":"ferry","title":"东岸渡口","clue":"过桥后沿港区公路，驶入仓库旁的金框。",
		"road":"mainland","access":_pullout(loop,Vector2(1140,-205),Vector3.LEFT)})
	stops.append({"id":"ridge","title":"山脊观景台","clue":"沿盘山路上坡，驶入山脊护栏旁的金框。",
		"road":"mainland","access":_pullout(loop,Vector2(1710,-112),Vector3.LEFT)})
	stops.append({"id":"south_bay","title":"南湾渔村","clue":"驶入鱼市斜对面的海边停车位。",
		"road":VILLAGE_ID,"access":_pullout(village_road,Vector2(1556,502),Vector3.BACK)})
	stops.append({"id":"wind","title":"盐松风电场","clue":"松油走碎石弯，在风机旁的金框停稳。",
		"road":WIND_TRAIL_ID,"dirt":true,"access":_pullout(wind_trail,Vector2(1323,221),Vector3.RIGHT)})

func _make_new_districts() -> void:
	var gallery_start := nearest_index(loop,Vector2(1304,-414))
	var gallery_end := nearest_index(loop,Vector2(1419,-436))
	gallery = loop.slice(gallery_start,gallery_end+1)
	var gallery_access := _pullout(loop,Vector2(1451,-435),Vector3.FORWARD)
	stops.append({"id":"gallery","title":"北岭石廊","clue":"穿过山腰明洞，在石廊东侧的停车位停稳。",
		"road":"mainland","access":gallery_access})
	_add_corridor(_district_field,gallery_access,5.3,23.0)

	var summit_entry := loop[nearest_index(loop,Vector2(1754,229))]
	var summit_exit := loop[nearest_index(loop,Vector2(1756,333))]
	observatory_road = _spline(PackedVector3Array([
		summit_entry, Vector3(1809,57,229), Vector3(1850,64,213),
		Vector3(1889,68,224), Vector3(1901,69,253), Vector3(1881,65,286),
		Vector3(1834,51,311), summit_exit,
	]),false)
	var summit_access := _pullout(observatory_road,Vector2(1900,251),Vector3.LEFT)
	observatory_site = summit_access[-1]+Vector3(-14.0,0.0,-2.0)
	stops.append({"id":"observatory","title":"东岭天文台","clue":"沿白色穹顶的上山路，驶入观测台旁的金框。",
		"road":OBSERVATORY_ID,"access":summit_access})
	_add_corridor(_district_field,observatory_road,6.0,28.0)
	_add_corridor(_district_field,summit_access,5.1,19.0)
	_level_site(observatory_site,10.0,24.0)

	var camp_entry := loop[nearest_index(loop,Vector2(1724,368))]
	var camp_exit := village_road[nearest_index(village_road,Vector2(1645,482))]
	camp_road = _spline(PackedVector3Array([
		camp_entry, Vector3(1763,27,390), Vector3(1796,23,436),
		Vector3(1801,16,481), Vector3(1764,12.3,510), Vector3(1705,11.5,516),
		Vector3(1677,11.9,508), camp_exit,
	]),false)
	var camp_access := _pullout(camp_road,Vector2(1754,512),Vector3.BACK)
	camp_site = camp_access[-1]+Vector3(6.0,0.0,11.5)
	stops.append({"id":"camp","title":"白沙露营地","clue":"顺着海边碎石路，在营地接待棚旁的金框停稳。",
		"road":CAMP_ID,"access":camp_access})
	_add_corridor(_district_field,camp_road,5.6,25.0)
	_add_corridor(_district_field,camp_access,5.0,18.0)
	_level_site(camp_site,9.0,19.5)

func _level_site(center: Vector3, width: float, margin: float) -> void:
	_add_corridor(_district_field,PackedVector3Array([center-Vector3.RIGHT*3.0,center+Vector3.RIGHT*3.0]),
		width,margin)

func _pullout(road: PackedVector3Array, near: Vector2, toward: Vector3) -> PackedVector3Array:
	var closest := clampi(nearest_index(road,near),4,road.size()-5)
	var forward := (road[closest+1]-road[closest-1]).slide(Vector3.UP).normalized()
	var side := forward.cross(Vector3.UP)
	if side.dot(toward) < 0.0:
		side = -side
	var center := road[closest]
	var bay := Vector3(center.x,center.y,center.z)+side*14.0+forward*8.0
	return PackedVector3Array([road[closest-4], road[closest-1]+side*4.0,
		center+side*10.0+forward*4.0,bay])

func _add_corridor(field: Dictionary, points: PackedVector3Array, flat: float, margin: float) -> void:
	for i: int in range(points.size()-1):
		var a := points[i]
		var b := points[i+1]
		var corner := Vector2(minf(a.x,b.x)-margin,minf(a.z,b.z)-margin)
		var opposite := Vector2(maxf(a.x,b.x)+margin,maxf(a.z,b.z)+margin)
		var first := Vector2i((corner/FIELD_CELL).floor())
		var last := Vector2i((opposite/FIELD_CELL).floor())
		var segment := {"a":a,"b":b,"flat":flat,"margin":margin}
		for z: int in range(first.y,last.y+1):
			for x: int in range(first.x,last.x+1):
				var cell := Vector2i(x,z)
				if not field.has(cell):
					field[cell] = []
				field[cell].append(segment)

func _shore(z: float) -> float:
	return 996.0+22.0*sin((z+123.0)*.010)+21.0*cos(z*.004)

func south_shore(x: float) -> float:
	return 566.0-43.0*exp(-pow((x-BAY_CENTER_X)/91.0,2.0))

func _natural_height(x: float, z: float) -> float:
	var expansion := East.natural_height(x, z)
	if x >= 2110.0:
		return expansion
	var land := minf(x-_shore(z), minf(2058.0-x, minf(z-NorthCoast.shoreline(x), south_shore(x)-z)))
	var hill := 78.0*exp(-Vector2((x-1745.0)/242.0,(z+189.0)/280.0).length_squared())
	hill += 56.0*exp(-Vector2((x-1820.0)/278.0,(z-183.0)/245.0).length_squared())
	hill += 34.0*exp(-Vector2((x-1470.0)/224.0,(z+340.0)/240.0).length_squared())
	var rock := 7.0*sin(x*.028+z*.010)*cos(z*.035)+3.5*sin(x*.090+z*.046)*cos(z*.069)
	var inland := smoothstep(55.0,155.0,land)
	return maxf(expansion, lerpf(-10.0,10.7+inland*(hill+rock),smoothstep(-38.0,46.0,land)))

func _shaped_height(x: float, z: float) -> float:
	var at := Vector2(x,z)
	if absf(z) > AmericanRoutes.Frontier.LEGACY_HALF_DEPTH and x < REGIONAL_EDGE:
		return -10.0
	if x >= REGIONAL_EDGE:
		return regional.ground_height(at)
	var cell := Vector2i((at/FIELD_CELL).floor())
	var height := _natural_height(x,z)
	if x > 2000.0:
		return regional.legacy_height(at, east.grade(at, height, cell))
	height = east.grade(at, north.shape(at, inland.shape(at, height)), cell)
	height = _grade(at,height,inland.site_field.get(cell,[]))
	height = _grade(at,height,inland.river_field.get(cell,[]))
	height = _grade(at,height,inland.road_field.get(cell,[]))
	height = inland.spillway_height(at,height)
	height = _grade(at,height,_district_field.get(cell,[]))
	height = north.grade(self,at,height,cell)
	height = _grade(at,height,_field.get(cell,[]))
	height = _grade(at,height,inland.orchard_entry_field.get(cell,[]))
	height = _grade(at,height,_branch_field.get(cell,[]))
	return _grade(at,height,inland.junction_field.get(cell,[]))

func _grade(at: Vector2, height: float, segments: Array) -> float:
	var nearest := INF
	var bed := height
	var weight := 0.0
	for segment: Dictionary in segments:
		var a: Vector3 = segment.a
		var b: Vector3 = segment.b
		var from := Vector2(a.x,a.z)
		var delta := Vector2(b.x-a.x,b.z-a.z)
		var t := clampf((at-from).dot(delta)/maxf(.01,delta.length_squared()),0.0,1.0)
		var distance := at.distance_to(from+delta*t)
		if distance >= nearest or distance >= float(segment.margin):
			continue
		nearest = distance
		bed = lerpf(a.y,b.y,t)
		weight = 1.0-smoothstep(segment.flat,segment.margin,distance)
	return lerpf(height,bed,weight)

func _prepare_materials() -> void:
	_ground = ShaderMaterial.new()
	_ground.shader = GROUND_SHADER
	_ground.set_shader_parameter("scrub",preload("res://assets/coast/ground0_albedo.png"))
	_ground.set_shader_parameter("stone",preload("res://assets/coast/ground1_albedo.png"))
	_ground.set_shader_parameter("harbor_rock",
		preload("res://assets/environment/rock_face_02_rock_face_02_diff_2k.jpg"))
	_ground.set_shader_parameter("dune_center",Vector2(camp_site.x+13.0,camp_site.z+13.0))
	_ground.set_shader_parameter("quarry_center",Inland.PIT_CENTER)
	_frontier_ground = FrontierScenery.ground_material()
	_concrete = _material(Color("#8b8d83"),.89)
	_bridge_steel = _material(Color("#42676a"),.62,.32)
	_paint = _material(Color("#dcd6be"),.85)
	_sign_font = SystemFont.new()
	_sign_font.font_names = PackedStringArray(["Microsoft YaHei UI","Microsoft YaHei"])

func _build_terrain() -> void:
	_height_columns = TILES.x*TILE/STEP+1
	var rows := TILES.y*TILE/STEP+1
	_heights.resize(rows*_height_columns)
	for row: int in range(rows):
		for column: int in range(_height_columns):
			_heights[row*_height_columns+column] = _shaped_height(GRID_ORIGIN.x+column*STEP,GRID_ORIGIN.y+row*STEP)
	var faces := PackedVector3Array()
	for z: int in range(TILES.y):
		for x: int in range(TILES.x):
			var tile := _build_tile(x*TILE/STEP,z*TILE/STEP)
			if tile == null:
				continue
			var tile_faces := tile.mesh.get_faces()
			for index: int in range(tile_faces.size()):
				tile_faces[index] += tile.position
			faces.append_array(tile_faces)
	# Rendering can cull each tile, while physics sees shared triangle edges across tiles.
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	var ground := StaticBody3D.new()
	ground.name = "MainlandGround"
	ground.add_to_group("mainland_ground")
	var collider := CollisionShape3D.new()
	collider.shape = shape
	ground.add_child(collider)
	add_child(ground)

func _build_tile(start_x: int, start_z: int) -> MeshInstance3D:
	var edge := TILE/STEP+1
	var above_water := false
	for row: int in range(edge):
		var offset := (start_z+row)*_height_columns+start_x
		for column: int in range(edge):
			if _heights[offset+column] > -3.5:
				above_water = true
				break
		if above_water:
			break
	if not above_water:
		return null
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	for row: int in range(edge):
		for column: int in range(edge):
			var gx := start_x+column
			var gz := start_z+row
			var index := gz*_height_columns+gx
			var here := _heights[index]
			var left := _heights[index-1] if gx > 0 else here
			var right := _heights[index+1] if gx < _height_columns-1 else here
			var front := _heights[index-_height_columns] if gz > 0 else here
			var back := _heights[index+_height_columns] if index+_height_columns < _heights.size() else here
			vertices.append(Vector3(column*STEP,here,row*STEP))
			normals.append(Vector3(left-right,2*STEP,front-back).normalized())
			if row < edge-1 and column < edge-1:
				var local := row*edge+column
				indices.append_array(PackedInt32Array([local,local+1,local+edge,
					local+edge+1,local+edge,local+1]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	var at := GRID_ORIGIN + Vector2(start_x, start_z) * STEP
	var is_frontier := AmericanRoutes.Frontier.legacy_edge(at + Vector2.ONE * TILE * .5) > 0.0
	var tile := _add_mesh(self, mesh, Vector3(at.x, 0, at.y), _frontier_ground if is_frontier else _ground)
	tile.name = "MainlandTerrain"
	return tile

func _build_bridge(junction: Vector3) -> void:
	var length := BRIDGE_END-_island_end.x
	var segments := ceili(length/5.5)
	var deck := SurfaceTool.new()
	deck.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sides := SurfaceTool.new()
	sides.begin(Mesh.PRIMITIVE_TRIANGLES)
	var lift := Vector3.UP*BRIDGE_PAVEMENT_LIFT
	var side := Vector3(0,0,BRIDGE_WIDTH*.5)
	for step: int in range(segments+1):
		var x := _island_end.x+length*float(step)/segments
		bridge.append(Vector3(x,_bridge_height(x),BRIDGE_Z))
	for i: int in range(bridge.size()-1):
		var a := bridge[i]
		var b := bridge[i+1]
		_quad(deck,a+side+lift,a-side+lift,b+side+lift,b-side+lift)
		for sign_value: float in [-1.0,1.0]:
			var e0 := a+side*sign_value
			var e1 := b+side*sign_value
			_quad(sides,e0+lift,e0+lift-Vector3.UP*.72,e1+lift,e1+lift-Vector3.UP*.72)
			if i >= 2 and i < bridge.size()-2:
				_bridge_rail(e0,e1)
	deck.generate_normals()
	var pavement := _add_mesh(self,deck.commit(),Vector3.ZERO,_world.mats.asphalt)
	pavement.name = "CrossingDeck"
	TireDynamics.add_tire_surface(pavement, false)
	_build_bridge_collision()
	sides.generate_normals()
	var edge_material: StandardMaterial3D = _concrete.duplicate()
	edge_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_add_mesh(self,sides.commit(),Vector3.ZERO,edge_material)
	_road_markings(bridge, BRIDGE_WIDTH-.8, BRIDGE_PAVEMENT_LIFT+.024, false)
	for x: float in [494.0,558.0,674.0,746.0,818.0,946.0,1012.0]:
		var height := _bridge_height(x)
		_box(self,Vector3(x,(height-.8)*.5-2.4,BRIDGE_Z),Vector3(4.8,height+4.0,5.7),_concrete)
		_box(self,Vector3(x,height-1.1,BRIDGE_Z),Vector3(6.2,.9,9.1),_concrete)
	for x: float in [620.0,884.0]:
		_bridge_tower(x)
	_road_sign(Vector3(junction.x-8.7,junction.y,BRIDGE_Z+12.0),0.0,
		"跨海大桥  →","东岸渡口 · 盘山公路")
	_road_sign(Vector3(_island_end.x+29.0,_bridge_height(_island_end.x+29.0),BRIDGE_Z+6.7),-PI*.5,
		"海峡大桥","东岸渡口   约 0.8 km")
	_road_sign(Vector3(1121,11,BRIDGE_Z+6.9),-PI*.5,
		"东岸渡口   ←","山脊公路   ←     海岸路   →")

func _build_bridge_collision() -> void:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rows := PackedFloat32Array()
	for i: int in range(6,0,-1):
		rows.append(_island_end.x-BRIDGE_OVERLAP*i/6.0)
	for point: Vector3 in bridge:
		rows.append(point.x)
	# The mainland approach already meets the deck at BRIDGE_END. Extending a
	# second floor past that join leaves overlapping triangles under the bike.
	for i: int in range(rows.size()-1):
		for strip: int in range(6):
			var left := BRIDGE_Z+BRIDGE_WIDTH*(.5-strip/6.0)
			var right := left-BRIDGE_WIDTH/6.0
			_quad(surface,_bridge_collision_point(rows[i],left),_bridge_collision_point(rows[i],right),
				_bridge_collision_point(rows[i+1],left),_bridge_collision_point(rows[i+1],right))
	var body := StaticBody3D.new()
	body.name = "CrossingDeckCollision"
	var collider := CollisionShape3D.new()
	collider.shape = surface.commit().create_trimesh_shape()
	body.add_child(collider)
	add_child(body)

func _bridge_collision_point(x: float, z: float) -> Vector3:
	var deck := _bridge_height(x)
	if x < _island_end.x:
		var ground: float = _world.terrain.data.get_surface_height(Vector3(x,0,z))
		if is_nan(ground):
			ground = _world.Layout.height_at(x,z)
		# Bury the edge under the road approach so a wheel can meet only the slope.
		deck = lerpf(deck,ground-.24,smoothstep(0.0,BRIDGE_OVERLAP,_island_end.x-x))
	return Vector3(x,deck,z)

func _ridge_rails() -> void:
	var shoulder := PackedVector3Array()
	for i: int in range(1,loop.size()-2):
		var a := loop[i]
		var b := loop[i+1]
		# The viewing bay sits west of the road near z = -112.
		if a.x < 1660.0 or a.y < 73.0 or a.z > -154.0 or a.z < -284.0:
			_finish_roadside_rail(shoulder,1.0)
			continue
		var start_normal := (b-loop[i-1]).slide(Vector3.UP).normalized().cross(Vector3.UP)
		var end_normal := (loop[i+2]-a).slide(Vector3.UP).normalized().cross(Vector3.UP)
		a += start_normal*4.37
		b += end_normal*4.37
		a.y = height_at(a.x,a.z)
		b.y = height_at(b.x,b.z)
		_bridge_rail(a,b,true)
		if shoulder.is_empty():
			shoulder.append(a)
		shoulder.append(b)
	_finish_roadside_rail(shoulder,1.0)

func _north_coast_rails() -> void:
	var route: Dictionary = north.roads[NorthCoast.CAPE]
	var points: PackedVector3Array = route.points
	var offset := float(route.width)*.5+1.12
	var shoulder := PackedVector3Array()
	for index: int in range(1,points.size()-2):
		var a := points[index]
		var b := points[index+1]
		if not north.has_cape_rail((a+b)*.5):
			_finish_roadside_rail(shoulder,-1.0)
			continue
		var normal_a := (b-points[index-1]).slide(Vector3.UP).normalized().cross(Vector3.UP)
		var normal_b := (points[index+2]-a).slide(Vector3.UP).normalized().cross(Vector3.UP)
		a -= normal_a*offset
		b -= normal_b*offset
		a = _world_point(Vector2(a.x,a.z))
		b = _world_point(Vector2(b.x,b.z))
		_bridge_rail(a,b,true)
		if shoulder.is_empty():
			shoulder.append(a)
		shoulder.append(b)
	_finish_roadside_rail(shoulder,-1.0)
	for x: int in range(1512,1584,4):
		_bridge_rail(_world_point(Vector2(x,NorthCoast.QUAY_EDGE+1.0)),
			_world_point(Vector2(x+4,NorthCoast.QUAY_EDGE+1.0)))

func _finish_roadside_rail(points: PackedVector3Array, side: float) -> void:
	if points.size() > 1:
		preload("res://scripts/formed_guardrail.gd").build(self,points,side)
	points.clear()

func _pass_chevrons(points: PackedVector3Array, width: float, bend: Vector2) -> void:
	var path := preload("res://scripts/regional_traffic_network.gd").Path.new(points)
	var apex := path.meters[nearest_index(points,bend)]
	var outside := -signf(path.direction(apex+8).dot(path.direction(apex-8).cross(Vector3.UP)))
	var shoulder := PackedVector3Array()
	for offset in range(-21,22,3):
		var station := apex+offset
		var lateral := path.direction(station,2.).slide(Vector3.UP).normalized().cross(Vector3.UP)
		var at := path.sample(station)+lateral*(width*.5+1.32)*outside
		shoulder.append(_world_point(Vector2(at.x,at.z)))
	preload("res://scripts/formed_guardrail.gd").build(self,shoulder,outside,true)

func _bridge_rail(from: Vector3, to: Vector3, formed := false) -> void:
	var at := (from+to)*.5
	var axis := (to-from).normalized()
	var basis := Basis.looking_at(axis)
	var rail := StaticBody3D.new()
	rail.name = "BridgeGuardrail"
	rail.add_to_group("guardrail")
	rail.transform = Transform3D(basis,at)
	var collider := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(.18,1.08,from.distance_to(to)+.028)
	collider.shape = shape
	collider.position.y = .55
	rail.add_child(collider)
	add_child(rail)
	if formed:
		return
	var cell := floori(at.x/112.0)
	if not _rail_parts.has(cell):
		_rail_parts[cell] = [[],[]]
	var parts: Array = _rail_parts[cell]
	_rail_part(parts[0],rail.transform,Vector3(0,.17,0),Vector3(.25,.34,shape.size.z))
	_rail_part(parts[1],rail.transform,Vector3(0,.76,0),Vector3(.13,.14,shape.size.z))
	_rail_part(parts[1],rail.transform,Vector3(0,1.07,0),Vector3(.15,.12,shape.size.z))
	for z: float in [-shape.size.z*.25,shape.size.z*.25]:
		_rail_part(parts[1],rail.transform,Vector3(0,.64,z),Vector3(.12,.99,.11))

func _rail_part(parts: Array, frame: Transform3D, at: Vector3, size: Vector3) -> void:
	parts.append(frame*Transform3D(Basis.from_scale(size),at))

func _flush_rail_meshes() -> void:
	var cube := BoxMesh.new()
	for cell: int in _rail_parts:
		var groups: Array = _rail_parts[cell]
		for group: int in range(2):
			var transforms: Array = groups[group]
			var batch := MultiMesh.new()
			batch.transform_format = MultiMesh.TRANSFORM_3D
			batch.mesh = cube
			batch.instance_count = transforms.size()
			for index: int in range(transforms.size()):
				batch.set_instance_transform(index,transforms[index])
			var instance := MultiMeshInstance3D.new()
			instance.multimesh = batch
			instance.material_override = _concrete if group == 0 else _bridge_steel
			add_child(instance)
	_rail_parts.clear()

func _bridge_tower(x: float) -> void:
	var deck_y := _bridge_height(x)
	var top := deck_y+35.0
	for side: float in [-1.0,1.0]:
		var z := BRIDGE_Z+side*6.85
		_box(self,Vector3(x,top*.5-3.0,z),Vector3(3.35,top+6.0,2.3),_concrete)
		_box(self,Vector3(x,top-.4,z),Vector3(3.7,.8,2.75),_bridge_steel)
		for sign_value: float in [-1.0,1.0]:
			for tier: int in range(4):
				var anchor_x := x+sign_value*(17.0+tier*14.0)
				_beam(Vector3(x,top-8.0+tier*1.65,z),Vector3(anchor_x,_bridge_height(anchor_x),BRIDGE_Z+side*5.8),
					Vector2(.15,.15),_bridge_steel)
	_box(self,Vector3(x,top-7.5,BRIDGE_Z),Vector3(2.6,2.1,15.5),_concrete)
	_box(self,Vector3(x,deck_y-2.5,BRIDGE_Z),Vector3(3.2,2.7,15.5),_concrete)

func _build_road(points: PackedVector3Array, width: float, lift: float) -> void:
	_world.City.road(_world,points,width,"asphalt",lift,6)
	_road_markings(points,width,lift+.022,true)

func _build_district_roads() -> void:
	# Both roads follow one terrain collider through the junctions and shoulders.
	_world.City.road(_world,village_road,VILLAGE_WIDTH,"asphalt",.086,6)
	_road_markings(village_road.slice(4,village_road.size()-5),VILLAGE_WIDTH,.11,true)
	_world.City.road(_world,wind_trail,WIND_TRAIL_WIDTH,"dirt",.057,6)
	var delivery_lane := _drape(supply_access,5.0)
	_world.City.road(_world,delivery_lane,5.9,"asphalt",.079,6)
	_world.pullouts.append({"points":delivery_lane,"dirt":false})
	_world.routes.append({"id":VILLAGE_ID,"points":village_road,"width":VILLAGE_WIDTH,"dirt":false,
		"joins":[{"at":village_road[0],"road":"mainland"},{"at":village_road[-1],"road":"mainland"}]})
	_world.routes.append({"id":WIND_TRAIL_ID,"points":wind_trail,"width":WIND_TRAIL_WIDTH,"dirt":true,
		"joins":[{"at":wind_trail[0],"road":"mainland"},{"at":wind_trail[-1],"road":VILLAGE_ID}]})
	var first := wind_trail[0]
	_road_sign(_world_point(Vector2(first.x-7.0,first.z-11.0)),PI,
		"盐松风电场  ←","碎石路  ·  减速通过")
	var west := village_road[0]
	_road_sign(_world_point(Vector2(west.x+2.0,west.z+12.3)),-.57,
		"南湾渔村","鱼市  ·  码头")
	var east := village_road[-1]
	_road_sign(_world_point(Vector2(east.x+3.5,east.z+10.0)),PI,
		"南湾渔村  ←","鱼市  ·  码头")
	_build_new_route(OBSERVATORY_ID,observatory_road,OBSERVATORY_WIDTH,false,"mainland","东岭天文台","观测平台  ·  山顶支路")
	_build_new_route(CAMP_ID,camp_road,CAMP_WIDTH,true,VILLAGE_ID,"白沙露营地","海边碎石路  ·  南湾渔村")

func _build_inland_roads() -> void:
	var quarry_dust: StandardMaterial3D = _world.mats.dirt.duplicate()
	quarry_dust.albedo_color = Color(.78,.79,.79)
	quarry_dust.roughness_texture = null
	quarry_dust.roughness = .97
	quarry_dust.metallic_specular = .19
	_world.mats["quarry_dust"] = quarry_dust
	for route: Dictionary in inland.roads.values():
		var points: PackedVector3Array = route.points
		var lift := .096 if route.id == Inland.FLOOR else .089
		var surface := "dirt" if route.dirt else "asphalt"
		if route.id in [Inland.QUARRY,Inland.FLOOR]:
			surface = "quarry_dust"
		_world.City.road(_world,points,route.width,surface,lift,6)
		if not route.dirt:
			_road_markings(points,route.width,lift+.025,true)
		_world.routes.append(route)
		for step: int in [1,-1]:
			var index := 5 if step > 0 else points.size()-6
			var direction := (points[index+step]-points[index]).slide(Vector3.UP).normalized()
			var sign: Vector3 = points[index]+direction.cross(Vector3.UP)*(route.width*.5+2.0)
			_road_sign(_world_point(Vector2(sign.x,sign.z)),atan2(-direction.x,-direction.z),route.title,route.subtitle)

func _build_north_coast_roads() -> void:
	var shingle: StandardMaterial3D = _world.mats.dirt.duplicate()
	shingle.albedo_color = Color("#c3bdad")
	_world.mats["cape_shingle"] = shingle
	for route: Dictionary in north.roads.values():
		var points: PackedVector3Array = _drape(route.points,0.0)
		var material := "cape_shingle" if route.dirt else "asphalt"
		_world.City.road(_world,points,route.width,material,.094,6)
		if route.id == NorthCoast.COAST:
			_road_markings(points,route.width,.116,true)
		_world.routes.append(route)
		for step: int in [1,-1]:
			var index := 11 if step > 0 else points.size()-12
			var forward := (points[index+step]-points[index]).slide(Vector3.UP).normalized()
			var at: Vector3 = points[index]+forward.cross(Vector3.UP)*(route.width*.5+1.95)
			_road_sign(_world_point(Vector2(at.x,at.z)),atan2(-forward.x,-forward.z),route.title,route.subtitle)

func _build_east_roads() -> void:
	var gravel: StandardMaterial3D = _world.mats.dirt.duplicate()
	gravel.albedo_color = Color("#aaa08b")
	_world.mats["east_gravel"] = gravel
	for route: Dictionary in east.roads.values():
		var points: PackedVector3Array = route.points
		_world.City.road(_world, points, route.width, "east_gravel" if route.dirt else "asphalt", .093, 6)
		if not route.dirt:
			_road_markings(points, route.width, .12, true)
		_world.routes.append(route)
		for approach: int in [1, -1]:
			var index := 8 if approach == 1 else points.size()-9
			var direction := (points[index+approach]-points[index]).slide(Vector3.UP).normalized()
			var shoulder: Vector3 = points[index]+direction.cross(Vector3.UP)*(route.width*.5+2.0)
			_road_sign(_world_point(Vector2(shoulder.x, shoulder.z)), atan2(-direction.x,-direction.z),
				route.title, "东岬  ·  碎石道" if route.dirt else "东岬  ·  双向通行")

func _build_new_route(id: String, points: PackedVector3Array, width: float, dirt: bool,
		return_road: String, title: String, subtitle: String) -> void:
	_world.City.road(_world,points,width,"dirt" if dirt else "asphalt",.091,6)
	if not dirt:
		_road_markings(points.slice(5,points.size()-6),width,.113,true)
	_world.routes.append({"id":id,"points":points,"width":width,"dirt":dirt,
		"joins":[{"at":points[0],"road":"mainland"},{"at":points[-1],"road":return_road}]})
	for approach: int in [1,-1]:
		var index := 5 if approach > 0 else points.size()-6
		var direction := ((points[index+approach]-points[index]).slide(Vector3.UP)).normalized()
		var sign := points[index]+direction.cross(Vector3.UP)*(width*.5+2.1)
		_road_sign(_world_point(Vector2(sign.x,sign.z)),atan2(-direction.x,-direction.z),title,subtitle)

func _drape(path: PackedVector3Array, extension: float) -> PackedVector3Array:
	var result := PackedVector3Array()
	for index: int in range(path.size()-1):
		var count := ceili(path[index].distance_to(path[index+1]))
		for step: int in range(count):
			var point := path[index].lerp(path[index+1],float(step)/count)
			result.append(_world_point(Vector2(point.x,point.z)))
	var forward := (path[-1]-path[-2]).normalized()
	for step: int in range(ceili(extension)+1):
		var point := path[-1]+forward*step
		result.append(_world_point(Vector2(point.x,point.z)))
	return result

func _world_point(at: Vector2) -> Vector3:
	return Vector3(at.x,height_at(at.x,at.y),at.y)

func supply_route(on_gravel: bool) -> PackedVector3Array:
	var start := nearest_index(loop,Vector2(1140,-211))
	var fork := nearest_index(loop,Vector2(wind_trail[0].x,wind_trail[0].z))
	var merge := nearest_index(loop,Vector2(village_road[0].x,village_road[0].z))
	var finish := nearest_index(village_road,Vector2(supply_access[0].x,supply_access[0].z))
	var points := loop.slice(0,start+1)
	points.reverse()
	var coast := loop.slice(merge if not on_gravel else fork,loop.size()-1)
	coast.reverse()
	points.append_array(coast)
	if on_gravel:
		points.append_array(wind_trail.slice(1))
	points.append_array(village_road.slice(1,finish))
	points.append_array(_drape(supply_access,0.0))
	return points

func _road_markings(points: PackedVector3Array, width: float, lift: float, drape: bool) -> void:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i: int in range(points.size()-1):
		var a := points[i]
		var b := points[i+1]
		if drape and _at_branch_junction((a+b)*.5):
			continue
		var ta := (b-points[maxi(0,i-1)]).normalized()
		var tb := (points[mini(points.size()-1,i+2)]-a).normalized()
		var sa := Vector3(ta.z,0,-ta.x).normalized()
		var sb := Vector3(tb.z,0,-tb.x).normalized()
		for lateral: float in [-width*.5+.4,width*.5-.4,0.0]:
			if lateral == 0.0 and i%5 >= 2:
				continue
			if (absf(a.x-1140.0) < 12.0 and absf(a.z-BRIDGE_Z) < 6.2) or (not drape and i == 0):
				continue
			var corners: Array[Vector3] = [a+sa*(lateral-.06),a+sa*(lateral+.06),b+sb*(lateral-.06),b+sb*(lateral+.06)]
			for index: int in [0,1,2,1,3,2]:
				var point := corners[index]
				point.y = (height_at(point.x,point.z) if drape else _bridge_height(point.x))+lift
				surface.add_vertex(point)
	surface.generate_normals()
	var mesh := _add_mesh(self,surface.commit(),Vector3.ZERO,_paint)
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _at_branch_junction(point: Vector3) -> bool:
	for at: Vector3 in inland.junctions:
		if Vector2(at.x-point.x,at.z-point.z).length_squared() < 7.5*7.5:
			return true
	for at: Vector3 in north.junctions:
		if Vector2(at.x-point.x,at.z-point.z).length_squared() < 9.0*9.0:
			return true
	for at: Vector3 in east.junctions:
		if Vector2(at.x-point.x,at.z-point.z).length_squared() < 9.0*9.0:
			return true
	return false

func _build_outline() -> void:
	for z: int in range(-600,561,32):
		outline.append(Vector2(_shore(z)+13.0,z))
	for x: int in range(1120,2020,30):
		outline.append(Vector2(x,south_shore(x)-5.0))
	outline.append(Vector2(2022,552))
	outline.append(Vector2(2052,504))
	outline.append(Vector2(2052,-552))
	for x: int in range(2014,1100,-14):
		outline.append(Vector2(x,NorthCoast.shoreline(x)+3.0))

func _road_sign(at: Vector3, yaw: float, title: String, subtitle: String) -> void:
	var sign := Node3D.new()
	sign.transform = Transform3D(Basis(Vector3.UP,yaw),at)
	add_child(sign)
	for x: float in [-1.03,1.03]:
		_box(sign,Vector3(x,1.37,0),Vector3(.085,2.74,.085),_bridge_steel)
	_box(sign,Vector3(0,2.36,0),Vector3(3.68,1.12,.095),_paint)
	_box(sign,Vector3(0,2.36,.059),Vector3(3.58,1.02,.04),_bridge_steel)
	var label := Label3D.new()
	label.font = _sign_font
	label.text = "%s\n%s" % [title,subtitle]
	label.font_size = 50
	label.pixel_size = .0077
	label.outline_size = 0
	label.modulate = Color("#f4ecd9")
	label.position = Vector3(0,2.38,.086)
	sign.add_child(label)

func _beam(from: Vector3, to: Vector3, width: Vector2, mat: Material) -> void:
	var beam := _box(self,(from+to)*.5,Vector3(width.x,width.y,from.distance_to(to)),mat)
	beam.basis = Basis.looking_at((to-from).normalized())

func _box(parent: Node3D, point: Vector3, size: Vector3, mat: Material) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	return _add_mesh(parent,mesh,point,mat)

func _add_mesh(parent: Node3D, mesh: Mesh, point: Vector3, mat: Material) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.position = point
	instance.material_override = mat
	parent.add_child(instance)
	return instance

static func _material(color: Color, roughness: float, metallic := 0.0) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = roughness
	material.metallic = metallic
	return material

static func _quad(surface: SurfaceTool,a: Vector3,b: Vector3,c: Vector3,d: Vector3) -> void:
	for vertex: Vector3 in [a,b,c,b,d,c]:
		surface.add_vertex(vertex)
