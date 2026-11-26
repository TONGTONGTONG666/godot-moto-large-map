extends RefCounted

const NORTH_LINK := "yunridge_link"
const SOUTH_LINK := "redbay_link"
const RIDGE := "yunridge"
const WEATHER := "weather_pass"
const FOREST := "pine_forest"
const CLIFF := "east_cliff"
const BAY := "redbay"
const WEST_LAKE := "mirror_west"
const EAST_LAKE := "mirror_east"
const NORTH_LAKE := "mirror_north"
const SOUTH_LAKE := "mirror_south"
const DAM := "mirror_dam"
const HARBOR := "redbay_harbor"
const DUNES := "redbay_dunes"
const TERRACE := "redbay_terrace"
const QUAY := "east_quay"
const ORCHARD := "mirror_orchard"
const GRAVEL := "东岬 / 碎石"
const LAKE := Vector2(3160, -48)
const LAKE_RADII := Vector2(437, 220)
const LAKE_LEVEL := 46.0
const WEST_EDGE := 1920.0

var roads: Dictionary = {}
var stops: Dictionary = {}
var junctions := PackedVector3Array()
var outline := PackedVector2Array()
var _road_field: Dictionary = {}
var _site_field: Dictionary = {}
var _rescue_roadbed: Dictionary = {}
var _land: Node3D

func setup(land: Node3D) -> void:
	_land = land
	var north_gate := Vector3(2355, 84, -300)
	var south_gate := Vector3(2400, 40, 281)
	var northeast := Vector3(4035, 66, -574)
	var cape := Vector3(4248, 22, 288)
	_road(NORTH_LINK, "云脊联络线", 8.4, false, [
		Vector3(1743, 94, -252), Vector3(1811, 87, -282), Vector3(1903, 70, -300),
		Vector3(2006, 65, -331), Vector3(2116, 65, -375), Vector3(2223, 72, -361),
		Vector3(2311, 79, -323), north_gate,
	], "mainland")
	_road(SOUTH_LINK, "赤湾联络线", 8.6, false, [
		Vector3(1892, 68, 231), Vector3(1983, 66, 218), Vector3(2090, 57, 234),
		Vector3(2201, 47, 275), Vector3(2309, 38, 297), south_gate,
	], "observatory_road")
	_road(RIDGE, "云脊公路", 8.5, false, [
		north_gate, Vector3(2402, 96, -386), Vector3(2460, 112, -514),
		Vector3(2531, 127, -649), Vector3(2638, 145, -715), Vector3(2761, 161, -778),
		Vector3(2901, 174, -838), Vector3(3052, 180, -814), Vector3(3190, 181, -755),
		Vector3(3335, 174, -804), Vector3(3476, 151, -806), Vector3(3609, 125, -725),
		Vector3(3720, 109, -642), Vector3(3867, 94, -615), northeast,
	], NORTH_LINK)
	_road(CLIFF, "东岬滨海路", 8.2, false, [
		northeast, Vector3(4141, 52, -493), Vector3(4182, 41, -367),
		Vector3(4251, 30, -253), Vector3(4312, 24, -129), Vector3(4310, 24, 8),
		Vector3(4241, 25, 116), Vector3(4279, 23, 205), cape,
	], RIDGE)
	_road(BAY, "赤湾海岸公路", 9.0, false, [
		cape, Vector3(4206, 22, 435), Vector3(4170, 24, 594), Vector3(4038, 20, 746),
		Vector3(3906, 16, 820), Vector3(3745, 15, 843), Vector3(3549, 21, 781),
		Vector3(3382, 23, 772), Vector3(3206, 24, 855), Vector3(3062, 28, 845),
		Vector3(2904, 32, 747), Vector3(2741, 33, 684), Vector3(2632, 37, 580),
		Vector3(2534, 44, 465), Vector3(2425, 43, 390), south_gate,
	], CLIFF, SOUTH_LINK)
	_road(WEST_LAKE, "镜湖西岸公路", 7.8, false, [
		north_gate, Vector3(2470, 79, -282), Vector3(2574, 65, -203),
		Vector3(2596, 59, -38), Vector3(2645, 56, 97), Vector3(2638, 54, 193),
		Vector3(2566, 49, 253), south_gate,
	], NORTH_LINK, SOUTH_LINK)
	_road(EAST_LAKE, "镜湖东岸公路", 7.8, false, [
		Vector3(4155, 48, -465), Vector3(4034, 60, -407), Vector3(3898, 66, -292),
		Vector3(3781, 62, -208), Vector3(3713, 57, -69), Vector3(3738, 54, 85),
		Vector3(3811, 52, 235), Vector3(3847, 44, 374), Vector3(3896, 29, 551),
		Vector3(3906, 16, 820),
	], CLIFF, BAY)
	_road(NORTH_LAKE, "镜湖北堤路", 7.6, false, [
		Vector3(2519, 72, -250), Vector3(2618, 75, -329), Vector3(2731, 71, -391),
		Vector3(2872, 70, -410), Vector3(3038, 66, -361), Vector3(3214, 64, -348),
		Vector3(3398, 62, -343), Vector3(3537, 61, -297), Vector3(3680, 62, -240),
		Vector3(3781, 62, -208),
	], WEST_LAKE, EAST_LAKE)
	_road(SOUTH_LAKE, "镜湖南岸公路", 7.8, false, [
		Vector3(2637, 54, 193), Vector3(2742, 55, 274), Vector3(2874, 53, 316),
		Vector3(3019, 51, 272), Vector3(3184, 51, 239), Vector3(3343, 51, 270),
		Vector3(3473, 50, 317), Vector3(3630, 50, 362), Vector3(3847, 44, 374),
	], WEST_LAKE, EAST_LAKE)
	_road(WEATHER, "云脊气象站支路", 6.1, true, [
		Vector3(2638, 145, -715), Vector3(2635, 153, -817), Vector3(2737, 168, -897),
		Vector3(2868, 185, -923), Vector3(2982, 187, -908), Vector3(3082, 176, -844),
		Vector3(3144, 180, -772),
	], RIDGE, RIDGE)
	_road(FOREST, "青松巡护道", 6.5, true, [
		Vector3(2530, 127, -649), Vector3(2623, 117, -618), Vector3(2746, 107, -601),
		Vector3(2830, 94, -535), Vector3(2869, 80, -461), Vector3(2872, 70, -410),
	], RIDGE, NORTH_LAKE)
	_road(DAM, "镜湖坝顶", 7.0, false, [
		Vector3(2874, 53, 316), Vector3(2947, 55, 243), Vector3(3072, 55, 202),
		Vector3(3265, 55, 194), Vector3(3380, 54, 211), Vector3(3473, 50, 317),
	], SOUTH_LAKE, SOUTH_LAKE)
	_road(QUAY, "东岬外港路", 7.4, false, [
		Vector3(4251, 30, -253), Vector3(4329, 19, -253), Vector3(4374, 11, -198),
		Vector3(4381, 10, -96), Vector3(4363, 13, 6), Vector3(4328, 22, 79),
		Vector3(4247, 25, 108),
	], CLIFF, CLIFF)
	_road(HARBOR, "赤湾船厂路", 7.8, false, [
		Vector3(4170, 24, 594), Vector3(4215, 19, 672), Vector3(4177, 11, 762),
		Vector3(4086, 9, 833), Vector3(3971, 9, 892), Vector3(3893, 12, 886),
		Vector3(3841, 15, 835),
	], BAY, BAY)
	_road(DUNES, "白脊沙丘道", 6.4, true, [
		Vector3(3745, 15, 843), Vector3(3660, 13, 897), Vector3(3508, 13, 906),
		Vector3(3377, 14, 933), Vector3(3251, 13, 937), Vector3(3139, 17, 912),
		Vector3(3062, 28, 845),
	], BAY, BAY)
	_road(TERRACE, "赤湾梯田道", 6.6, true, [
		Vector3(3206, 24, 855), Vector3(3168, 32, 751), Vector3(3066, 42, 662),
		Vector3(2953, 50, 573), Vector3(2831, 53, 489), Vector3(2725, 48, 452),
		Vector3(2624, 43, 474), Vector3(2534, 44, 465),
	], BAY, BAY)
	_road(ORCHARD, "镜湖果园道", 6.7, true, [
		Vector3(2400, 40, 281), Vector3(2503, 47, 341), Vector3(2659, 51, 350),
		Vector3(2773, 51, 380), Vector3(2923, 55, 410), Vector3(3114, 53, 397),
		Vector3(3303, 51, 369), Vector3(3427, 50, 335), Vector3(3473, 50, 317),
	], SOUTH_LINK, SOUTH_LAKE)

	_stop("yun_gate", "云脊山门", "gate", NORTH_LINK, Vector2(2278,-341), Vector3.FORWARD)
	_stop("yun_lodge", "云脊驿馆", "lodge", RIDGE, Vector2(2611,-698), Vector3.LEFT)
	_stop("yun_radio", "云脊气象站", "weather", WEATHER, Vector2(2854,-919), Vector3.BACK)
	_stop("yun_lookout", "云海观景台", "view", RIDGE, Vector2(3042,-818), Vector3.FORWARD)
	_stop("yun_rescue", "高地救援站", "rescue", RIDGE, Vector2(3444,-816), Vector3.BACK)
	var ridge: PackedVector3Array = roads[RIDGE].points
	var west: int = land.nearest_index(ridge, Vector2(3380,-814))
	var east: int = land.nearest_index(ridge, Vector2(3490,-799))
	land._add_corridor(_rescue_roadbed, ridge.slice(west,east+1), 4.7, 10.0)
	_stop("yun_pine", "青松巡护站", "forest", FOREST, Vector2(2788,-578), Vector3.RIGHT)
	_stop("yun_cut", "石脊垭口", "cut", RIDGE, Vector2(3702,-648), Vector3.FORWARD)
	_stop("mirror_gate", "镜湖入口", "info", WEST_LAKE, Vector2(2579,-159), Vector3.LEFT)
	_stop("mirror_north", "北堤水文站", "sample", NORTH_LAKE, Vector2(3072,-351), Vector3.BACK)
	_stop("mirror_pier", "镜湖浮桥", "pier", EAST_LAKE, Vector2(3713,-53), Vector3.LEFT)
	_stop("mirror_dam", "镜湖调洪闸", "dam", DAM, Vector2(3193,197), Vector3.BACK)
	_stop("mirror_lab", "镜湖检测室", "lab", SOUTH_LAKE, Vector2(2855,312), Vector3.BACK)
	_stop("mirror_orchard", "镜湖果园", "orchard", ORCHARD, Vector2(3130,394), Vector3.BACK)
	_stop("mirror_camp", "镜湖南营地", "camp", SOUTH_LAKE, Vector2(3590,353), Vector3.BACK)
	_stop("red_entry", "赤湾公交站", "bus", SOUTH_LINK, Vector2(2247,291), Vector3.BACK)
	_stop("red_terrace", "赤湾梯田", "terrace", TERRACE, Vector2(3043,643), Vector3.LEFT)
	_stop("red_dunes", "白脊观沙台", "dune", DUNES, Vector2(3428,925), Vector3.BACK)
	_stop("red_fish", "赤湾鱼市", "market", BAY, Vector2(3672,839), Vector3.BACK)
	_stop("red_yard", "赤湾修船厂", "yard", HARBOR, Vector2(4066,850), Vector3.BACK)
	_stop("red_beacon", "东岬灯塔", "beacon", CLIFF, Vector2(4292,26), Vector3.RIGHT)
	_stop("red_quay", "外港调度站", "quay", QUAY, Vector2(4378,-114), Vector3.LEFT)
	_make_outline()

func _road(id: String, title: String, width: float, dirt: bool, knots: Array[Vector3],
		start_road: String, end_road := "") -> void:
	knots[0] = _junction(start_road, knots[0])
	var joins: Array[Dictionary] = [{"at":knots[0], "road":start_road}]
	junctions.append(knots[0])
	if not end_road.is_empty():
		knots[-1] = _junction(end_road, knots[-1])
		joins.append({"at":knots[-1], "road":end_road})
		junctions.append(knots[-1])
	var points: PackedVector3Array = _land._spline(PackedVector3Array(knots), false)
	var road := {"id":id, "title":title, "points":points, "width":width, "dirt":dirt, "joins":joins}
	if dirt:
		road.surface = GRAVEL
	roads[id] = road
	_land._add_corridor(_road_field, points, width*.5+3.6, 31.0 if dirt else 42.0)

func _junction(id: String, near: Vector3) -> Vector3:
	var points: PackedVector3Array
	match id:
		"mainland": points = _land.loop
		"observatory_road": points = _land.observatory_road
		_: points = roads[id].points
	return points[_land.nearest_index(points, Vector2(near.x, near.z))]

func _stop(id: String, title: String, style: String, road: String, near: Vector2, outward: Vector3) -> void:
	var access: PackedVector3Array = _land._pullout(roads[road].points, near, outward)
	var forward := (access[-1]-access[-2]).slide(Vector3.UP).normalized()
	var site := access[-1]+forward*13.0
	var stop := {"id":id, "title":title, "style":style, "road":road, "access":access,
		"site":site, "forward":forward, "clue":"从路肩拐入%s的金框停稳。" % title}
	stops[id] = stop
	_land.stops.append(stop)
	_land._add_corridor(_site_field, access, 5.5, 13.0)
	var side := forward.cross(Vector3.UP)
	_land._add_corridor(_site_field, PackedVector3Array([site-side*5.0,site+side*5.0]), 6.7, 14.0)

func grade(at: Vector2, height: float, cell: Vector2i) -> float:
	height = _land._grade(at, height, _road_field.get(cell, []))
	height = _land._grade(at, height, _site_field.get(cell, []))
	return _land._grade(at, height, _rescue_roadbed.get(cell, []))

static func natural_height(x: float, z: float) -> float:
	if x < WEST_EDGE-38.0:
		return -10.0
	var coast := minf(x-WEST_EDGE, minf(east_shore(z)-x, minf(z-north_shore(x),south_shore(x)-z)))
	if coast < -40.0:
		return -10.0
	var point := Vector2(x,z)
	var ridge := 130.0*exp(-((point-Vector2(3100,-780))/Vector2(930,280)).length_squared())
	var weather_shelf := 48.0*exp(-((point-Vector2(2860,-904))/Vector2(269,128)).length_squared())
	var lake_hills := 39.0*exp(-((point-LAKE)/Vector2(830,590)).length_squared())
	var bay_hills := 22.0*exp(-((point-Vector2(3060,480))/Vector2(620,250)).length_squared())
	var crags := 6.3*sin(x*.031+z*.011)*cos(z*.037)+2.6*sin(x*.105-z*.063)
	var plateau := 17.0+lake_hills+ridge+weather_shelf+bay_hills+crags
	var lake_edge := ((point-LAKE)/LAKE_RADII).length()
	plateau = lerpf(LAKE_LEVEL-9.5, maxf(plateau, LAKE_LEVEL+3.4), smoothstep(.78,1.055,lake_edge)) \
		if lake_edge < 1.13 else plateau
	return lerpf(-10.0, plateau, smoothstep(-32.0,65.0,coast))

static func north_shore(x: float) -> float:
	return lerpf(-478.0,-1001.0,smoothstep(1920.0,2700.0,x))+26.0*sin(x*.006)

static func south_shore(x: float) -> float:
	return lerpf(415.0,1015.0,smoothstep(2060.0,3010.0,x))+34.0*sin(x*.0059)

static func east_shore(z: float) -> float:
	return 4428.0-.000106*pow(z+40.0,2.0)+39.0*cos(z*.004)

func _make_outline() -> void:
	for x: int in range(1940,4260,64):
		outline.append(Vector2(x,north_shore(x)+14.0))
	for z: int in range(-930,981,64):
		outline.append(Vector2(east_shore(z)-14.0,z))
	for x: int in range(4210,1939,-64):
		outline.append(Vector2(x,south_shore(x)-14.0))

func region(at: Vector3) -> String:
	if at.x < 2070.0:
		return ""
	if at.z > 422.0:
		return "赤湾海岸"
	if at.x > 4045.0:
		return "东岬滨海路"
	if at.z < -465.0:
		return "云脊山口"
	if at.x > 2480.0:
		return "镜湖水库"
	return "东岬联络线"

func submerged(at: Vector3) -> bool:
	return at.y < LAKE_LEVEL-.3 and ((Vector2(at.x,at.z)-LAKE)/LAKE_RADII).length_squared() < 1.0
