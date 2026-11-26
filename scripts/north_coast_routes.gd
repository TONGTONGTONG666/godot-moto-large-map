extends RefCounted

const COAST := "salt_coast"
const DOCK := "salt_quay"
const CAPE := "pilot_cape"
const CAPE_SURFACE := "海岬 / 碎石"
const SALT_STOP := "saltworks"
const DOCK_STOP := "salt_dock"
const CAPE_STOP := "pilot_station"
const BRINE_LEVEL := 3.15
const QUAY_EDGE := -617.0
const QUAY_WALL_FACE := -622.0
const QUAY_HEIGHT := 6.6
const QUAY_APRON := Rect2(1510,-617,74,38)
const PILOT_STATION := Vector3(1755,11.5,-639)
const SERVICE_PICKUP := Vector3(1542, QUAY_HEIGHT, -600)
const SERVICE_BERTH := Vector3(1748, 11.5, -637)

# Alternating concentration and evaporation beds, separated by earth berms.
const PONDS: Array[Rect2] = [
	Rect2(1232,-581,41,36), Rect2(1283,-581,45,36),
	Rect2(1338,-581,46,33), Rect2(1394,-581,45,33),
	Rect2(1252,-499,44,28), Rect2(1306,-499,45,27),
	Rect2(1361,-499,43,27), Rect2(1414,-497,36,25),
]

var roads: Dictionary = {}
var stops: Dictionary = {}
var junctions := PackedVector3Array()
var road_field: Dictionary = {}
var pullout_field: Dictionary = {}
var junction_field: Dictionary = {}
var service_path := PackedVector3Array()
var service_apron := PackedVector3Array()

func setup(land: Node3D) -> void:
	var loop: PackedVector3Array = land.loop
	var coast := _road(land,COAST,[
		_nearest(land,loop,Vector2(1223,-372)),
		Vector3(1218,21,-402), Vector3(1198,17,-439), Vector3(1197,11.8,-479),
		Vector3(1219,8.0,-511), Vector3(1256,6.8,-525), Vector3(1307,6.8,-525),
		Vector3(1361,6.8,-525), Vector3(1427,6.9,-525), Vector3(1468,7.6,-537),
		Vector3(1501,8.0,-555), Vector3(1543,8.1,-560), Vector3(1590,8.4,-548),
		Vector3(1630,9.0,-550), Vector3(1663,10.1,-563), Vector3(1695,11.1,-569),
		Vector3(1721,13.5,-554), Vector3(1743,18.5,-523), Vector3(1737,25.4,-486),
		Vector3(1709,34.5,-461), Vector3(1669,42.5,-464), Vector3(1630,50.6,-475),
		Vector3(1597,58.0,-455), Vector3(1584,62.8,-428),
		_nearest(land,loop,Vector2(1583,-402)),
	],8.1,false,"mainland","mainland","北岸盐田公路","盐田  ·  运盐码头  ·  灯岬")
	var dock := _road(land,DOCK,[
		_nearest(land,coast,Vector2(1481,-544)),
		Vector3(1495,7.4,-570), Vector3(1517,6.7,-591), Vector3(1542,6.6,-594),
		Vector3(1567,6.6,-594), Vector3(1590,7.2,-578),
		_nearest(land,coast,Vector2(1607,-547)),
	],7.4,false,COAST,COAST,"运盐码头","仓库  ·  装车区")
	var cape := _road(land,CAPE,[
		_nearest(land,coast,Vector2(1628,-550)),
		Vector3(1642,8.8,-579), Vector3(1672,8.7,-599), Vector3(1707,9,-607),
		Vector3(1742,10.5,-616), Vector3(1771,12.7,-606), Vector3(1781,15.4,-583),
		Vector3(1771,17.4,-553), Vector3(1757,18.8,-534),
		_nearest(land,coast,Vector2(1741,-525)),
	],6.5,true,COAST,COAST,"灯岬碎石路","引航站  ·  临海弯道")
	_stop(land,SALT_STOP,"北岸盐田",COAST,coast,Vector2(1382,-525),Vector3.FORWARD,
		"沿盐堤骑到盐务站，驶入盐池旁的金框。")
	_stop(land,DOCK_STOP,"运盐码头",DOCK,dock,Vector2(1548,-594),Vector3.FORWARD,
		"从仓库侧面进入码头，在吊机西侧的金框停稳。")
	_stop(land,CAPE_STOP,"灯岬引航站",CAPE,cape,Vector2(1735,-615),Vector3.FORWARD,
		"走碎石岬角路，从护栏开口驶入引航站停车位。")
	_service_route(land, dock, coast, cape)
	roads[CAPE].surface = CAPE_SURFACE
	# Both approaches share a broad grade where the cape track rejoins the climb.
	land._add_corridor(junction_field,PackedVector3Array([
		Vector3(1755,18.9,-533), Vector3(1742,18.35,-524), Vector3(1743,19.9,-514),
	]),6.3,17.0)

func _service_route(land: Node3D, dock: PackedVector3Array, coast: PackedVector3Array,
		cape: PackedVector3Array) -> void:
	var dock_join: int = land.nearest_index(dock, Vector2(1569, -593))
	var coast_start: int = land.nearest_index(coast, Vector2(dock[-1].x, dock[-1].z))
	var coast_end: int = land.nearest_index(coast, Vector2(cape[0].x, cape[0].z))
	var cape_exit: int = land.nearest_index(cape, Vector2(1749, -614))
	service_path = land._spline(PackedVector3Array([
		Vector3(1528, QUAY_HEIGHT, -599), SERVICE_PICKUP,
		Vector3(1554, QUAY_HEIGHT, -600), Vector3(1563, QUAY_HEIGHT, -597),
		dock[dock_join],
	]), false)
	service_path.append_array(dock.slice(dock_join+1))
	service_path.append_array(coast.slice(coast_start+1, coast_end+1))
	service_path.append_array(cape.slice(1, cape_exit+1))
	service_apron = PackedVector3Array([
		cape[cape_exit], Vector3(1749.8, 11.5, -624.5), Vector3(1748, 11.5, -629.5),
		SERVICE_BERTH, SERVICE_BERTH+Vector3.FORWARD*3.8,
	])
	service_path.append_array(service_apron.slice(1, -1))
	land._add_corridor(pullout_field, service_apron, 5.8, 13.0)

func _road(land: Node3D, id: String, knots: Array[Vector3], width: float, dirt: bool,
		start_road: String, end_road: String, title: String, subtitle: String) -> PackedVector3Array:
	var points: PackedVector3Array = land._spline(PackedVector3Array(knots),false)
	roads[id] = {"id":id,"points":points,"width":width,"dirt":dirt,"title":title,"subtitle":subtitle,
		"joins":[{"at":points[0],"road":start_road},{"at":points[-1],"road":end_road}]}
	junctions.append(points[0])
	junctions.append(points[-1])
	land._add_corridor(road_field,points,width*.5+3.1,34.0 if id == COAST else 22.0)
	return points

func _stop(land: Node3D, id: String, title: String, road: String, points: PackedVector3Array,
		near: Vector2, toward: Vector3, clue: String) -> void:
	var access: PackedVector3Array = land._pullout(points,near,toward)
	var stop := {"id":id,"title":title,"road":road,"access":access,"clue":clue}
	stops[id] = stop
	land.stops.append(stop)
	land._add_corridor(pullout_field,access,5.6,14.0)

func _nearest(land: Node3D, points: PackedVector3Array, at: Vector2) -> Vector3:
	return points[land.nearest_index(points,at)]

static func shoreline(x: float) -> float:
	var cape := 63.0*exp(-pow((x-1754.0)/63.0,2.0))
	var harbor := 13.0*exp(-pow((x-1556.0)/54.0,2.0))
	return -609.0-cape-harbor

func shape(at: Vector2, natural: float) -> float:
	if not Rect2(1130,-660,710,219).has_point(at):
		return natural
	var lowland := ((at-Vector2(1372,-527))/Vector2(275,81)).length()
	var marsh := 6.6+.52*sin(at.x*.043)*cos(at.y*.059)
	var height := lerpf(natural,marsh,1.0-smoothstep(.66,1.02,lowland))
	for pond: Rect2 in PONDS:
		var delta := (at-pond.get_center()).abs()-pond.size*.5
		var edge := maxf(delta.x,delta.y)
		height = lerpf(height,1.60,1.0-smoothstep(-3.5,5.0,edge))
	var quay_pad := Rect2(1502,QUAY_EDGE-2.5,95,52.5)
	var dock_edge := (at-quay_pad.get_center()).abs()-quay_pad.size*.5
	height = lerpf(height,QUAY_HEIGHT,1.0-smoothstep(0.0,12.0,maxf(dock_edge.x,dock_edge.y)))
	# The wall meets the water below the apron on the same terrain collider.
	var face := (1.0-smoothstep(43.0,52.0,absf(at.x-1548.0))) \
		*smoothstep(0.0,4.0,QUAY_EDGE-at.y)
	height = lerpf(height,-3.4,face)
	var station := Vector2(PILOT_STATION.x,PILOT_STATION.z)
	var station_pad := 1.0-smoothstep(8.0,21.0,at.distance_to(station))
	return lerpf(height,PILOT_STATION.y,station_pad)

func grade(land: Node3D, at: Vector2, height: float, cell: Vector2i) -> float:
	height = land._grade(at,height,road_field.get(cell,[]))
	height = land._grade(at,height,pullout_field.get(cell,[]))
	return land._grade(at,height,junction_field.get(cell,[]))

func region(at: Vector3) -> String:
	var point := Vector2(at.x,at.z)
	if Rect2(1636,-681,163,133).has_point(point):
		return "灯岬海岸"
	if Rect2(1484,-648,127,101).has_point(point):
		return "运盐码头"
	if Rect2(1190,-588,278,121).has_point(point):
		return "北岸盐田"
	if Rect2(1566,-549,197,124).has_point(point):
		return "北岸盘山路"
	return ""

func submerged(at: Vector3) -> bool:
	if at.y > BRINE_LEVEL-.25 or not Rect2(1230,-583,222,115).has_point(Vector2(at.x,at.z)):
		return false
	for pond: Rect2 in PONDS:
		if pond.has_point(Vector2(at.x,at.z)):
			return true
	return false

func has_cape_rail(midpoint: Vector3) -> bool:
	# Only the seaward side has a rail. Leave the full parking approach open.
	return midpoint.z < -592.0 and ((midpoint.x >= 1668.0 and midpoint.x <= 1711.0)
		or (midpoint.x >= 1764.0 and midpoint.x <= 1779.0))
