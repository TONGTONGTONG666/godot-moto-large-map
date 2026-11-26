extends RefCounted

const MILL := "mill_road"
const ORCHARD := "orchard_lane"
const RIVER := "willow_road"
const QUARRY := "quarry_rim"
const FLOOR := "quarry_floor"
const GRANITE := "granite_pass"
const QUARRY_SURFACE := "采石场 / 碎石"
const VALLEY_CENTER := Vector2(1295,-147)
const PIT_CENTER := Vector2(1442,-8)
const SLUICE := Vector2(1339,-39)
const RIVER_KNOTS := [
	Vector3(1258,15.1,-336), Vector3(1251,14.9,-308), Vector3(1258,14.7,-280),
	Vector3(1272,14.55,-247), Vector3(1269,14.4,-208), Vector3(1292,14.3,-176),
	Vector3(1307,14.2,-138), Vector3(1319,14.05,-95), Vector3(1331,14.0,-63),
	Vector3(1338,14.0,-44), Vector3(1342,10.6,-31), Vector3(1350,10.4,0),
	Vector3(1368,10.2,29), Vector3(1377,10.1,51), Vector3(1375,10.0,66),
]

var roads: Dictionary = {}
var stops: Dictionary = {}
var junctions := PackedVector3Array()
var river := PackedVector3Array()
var road_field: Dictionary = {}
var river_field: Dictionary = {}
var site_field: Dictionary = {}
var orchard_entry_field: Dictionary = {}
var junction_field: Dictionary = {}
var granite_view := PackedVector3Array()

func setup(land: Node3D) -> void:
	var coast: PackedVector3Array = land.loop
	var mill := _road(land, MILL, [
		_nearest(land,coast,Vector2(1140,-218)), Vector3(1163,12.2,-220), Vector3(1188,14.8,-218),
		Vector3(1207,15.8,-199), Vector3(1216,16.0,-174), Vector3(1218,16.0,-136),
		Vector3(1220,16.0,-96), Vector3(1232,15.6,-64), Vector3(1240,15.6,-43),
		Vector3(1216,15.0,-23), Vector3(1184,13.6,-22), Vector3(1151,11.9,-14),
		_nearest(land,coast,Vector2(1125,4)),
	], 8.0, false, "mainland", "mainland", "石磨镇", "市集  ·  修车铺")
	var orchard := _road(land, ORCHARD, [
		_nearest(land,mill,Vector2(1186,-218)), Vector3(1174,15.5,-204), Vector3(1167,16.0,-184),
		Vector3(1167,16.1,-161), Vector3(1170,16.3,-141), Vector3(1171,16.3,-121),
		Vector3(1193,16.1,-112), _nearest(land,mill,Vector2(1219,-106)),
	], 6.0, true, MILL, MILL, "杏园农场", "果树  ·  温室")
	var willow := _road(land, RIVER, [
		_nearest(land,mill,Vector2(1233,-61)), Vector3(1258,15.8,-56), Vector3(1281,16.1,-43),
		Vector3(1305,16.6,-39), Vector3(1338,16.9,-39), Vector3(1361,17.1,-39),
		Vector3(1382,18.2,-62), Vector3(1375,18.8,-107), Vector3(1364,19.0,-155),
		Vector3(1347,20.4,-201), Vector3(1324,21.7,-243), Vector3(1313,23.8,-283),
		Vector3(1318,27.5,-319), Vector3(1309,29.0,-354), Vector3(1292,29.5,-380),
		_nearest(land,coast,Vector2(1278,-404)),
	], 7.8, false, MILL, "mainland", "柳湾河堤", "水闸  ·  北岭公路")
	var quarry := _road(land, QUARRY, [
		_nearest(land,willow,Vector2(1379,-78)), Vector3(1408,22,-79), Vector3(1442,28,-71),
		Vector3(1463,34,-44), Vector3(1479,39,-13), Vector3(1470,42,16), Vector3(1442,42,34),
		Vector3(1418,39,51), Vector3(1403,34,80), Vector3(1379,29,101), Vector3(1340,27,116),
		Vector3(1299,30,126), _nearest(land,land.wind_trail,Vector2(1251,140)),
	], 7.4, true, RIVER, "wind_trail", "北壁采石场", "碎石坡  ·  坑底回环")
	var floor := _road(land, FLOOR, [
		_nearest(land,quarry,Vector2(1434,-75)), Vector3(1420,26,-57), Vector3(1416,25,-32),
		Vector3(1419,24,-5), Vector3(1432,24,12), Vector3(1450,25.2,4), Vector3(1453,28.6,-15),
		Vector3(1447,32.0,-30), _nearest(land,quarry,Vector2(1460,-48)),
	], 6.2, true, QUARRY, QUARRY, "采石场坑底", "旧输送带  ·  急弯")
	# At these two merges the neighbouring road's wider grading used to
	# cross the new roadway, leaving a short, much steeper lip.
	land._add_corridor(junction_field, mill.slice(0, land.nearest_index(mill,Vector2(1188,-218))+1), 4.9, 12.0)
	land._add_corridor(junction_field, quarry.slice(land.nearest_index(quarry,Vector2(1300,126))), 4.8, 12.0)
	var middle := _nearest(land,coast,Vector2(1551,128))
	var observatory: PackedVector3Array = land.observatory_road
	var ridge := _road(land, GRANITE, [
		_nearest(land,quarry,Vector2(1478,-10)), Vector3(1484,42,9), Vector3(1477,47,36),
		Vector3(1474,54,61), Vector3(1477,64,88), Vector3(1494,72,113), Vector3(1526,middle.y-.45,127),
		middle, Vector3(1577,middle.y+.55,127), Vector3(1618,80,111),
		Vector3(1657,82,112), Vector3(1697,83,125), Vector3(1741,82,126),
		Vector3(1778,75,151), Vector3(1808,65,185), _nearest(land,observatory,Vector2(1847,214)),
	], 6.6, true, QUARRY, "observatory_road", "花岗岭穿越", "采石场  ·  天文台")
	roads[GRANITE].joins.append({"at": middle, "road": "mainland"})
	junctions.append(middle)
	land._add_corridor(junction_field,ridge,4.65,14.0)
	granite_view = land._pullout(ridge,Vector2(1697,125),Vector3.BACK)
	land._add_corridor(site_field,granite_view,5.2,16.0)
	land._add_corridor(site_field,PackedVector3Array([granite_view[-1],
		granite_view[-1]+Vector3.BACK*5.3]),5.9,13.0)
	_stop(land, "mill_market", "石磨镇市集", MILL, mill, Vector2(1217,-167), Vector3.LEFT,
		"从镇上主街驶入遮阳棚旁的金色停车位。")
	_stop(land, "orchard", "杏园农场", ORCHARD, orchard, Vector2(1167,-173), Vector3.RIGHT,
		"走果园碎石支路，停进温室南边的停车位。")
	_stop(land, "sluice", "柳湾水闸", RIVER, willow, Vector2(1296,-40), Vector3.BACK,
		"在水闸西侧的检修广场靠边停稳。")
	_stop(land, "willow", "柳湾河堤", RIVER, willow, Vector2(1317,-259), Vector3.LEFT,
		"沿东岸骑，在柳树与木栏旁的金框停车。")
	_stop(land, "quarry_rim", "北壁采石场观景台", QUARRY, quarry, Vector2(1447,32), Vector3.BACK,
		"沿外圈碎石坡上行，在高处停车俯瞰料场。")
	_stop(land, "quarry_yard", "采石场旧料场", FLOOR, floor, Vector2(1417,-24), Vector3.LEFT,
		"拐进坑底回环，在旧地磅旁的金框停稳。")
	# A shared ramp meets the two road grades through the whole turn.
	land._add_corridor(orchard_entry_field,PackedVector3Array([
		Vector3(1179,14.43,-222), Vector3(1182,15.51,-204),
	]),9.7,20.5)
	# Keep the parking turn on the orchard's grade where the lower loop runs alongside it.
	land._add_corridor(orchard_entry_field,stops["orchard"].access,6.8,17.5)
	land._add_corridor(site_field,PackedVector3Array([
		Vector3(1185,15.95,-195), Vector3(1195,16.0,-176),
	]),11.0,22.0)
	land._add_corridor(site_field,PackedVector3Array([
		Vector3(1392,24.8,-26), Vector3(1392,24.8,-10),
	]),11.0,20.0)
	land._add_corridor(site_field,PackedVector3Array([
		Vector3(1228,16.0,-198), Vector3(1228,16.0,-111),
	]),8.8,18.0)
	river = land._spline(PackedVector3Array(RIVER_KNOTS),false)
	var bed := PackedVector3Array()
	for index: int in range(river.size()):
		var point := river[index]
		var bank_cap := 1.0-smoothstep(0.0,7.0,float(mini(index,river.size()-1-index)))
		point.y += lerpf(-2.9,2.5,bank_cap)
		bed.append(point)
	land._add_corridor(river_field,bed,4.3,17.0)

func _road(land: Node3D, id: String, knots: Array[Vector3], width: float, dirt: bool,
		start_road: String, end_road: String, title: String, subtitle: String) -> PackedVector3Array:
	var points: PackedVector3Array = land._spline(PackedVector3Array(knots),false)
	roads[id] = {"id":id,"points":points,"width":width,"dirt":dirt,"title":title,"subtitle":subtitle,
		"joins":[{"at":points[0],"road":start_road},{"at":points[-1],"road":end_road}]}
	if id == QUARRY or id == FLOOR:
		roads[id].surface = QUARRY_SURFACE
	junctions.append(points[0])
	junctions.append(points[-1])
	land._add_corridor(road_field,points,width*.5+1.7,17.0 if id == FLOOR else 23.0)
	return points

func _stop(land: Node3D, id: String, title: String, road: String, points: PackedVector3Array,
		near: Vector2, toward: Vector3, clue: String) -> void:
	var access: PackedVector3Array = land._pullout(points,near,toward)
	var stop := {"id":id,"title":title,"road":road,"access":access,"clue":clue}
	stops[id] = stop
	land.stops.append(stop)
	land._add_corridor(road_field,access,4.9,12.5)

func _nearest(land: Node3D, points: PackedVector3Array, at: Vector2) -> Vector3:
	return points[land.nearest_index(points,at)]

func shape(at: Vector2, natural: float) -> float:
	var valley := (at-VALLEY_CENTER)/Vector2(205.0,230.0)
	var lowland := 16.3+valley.length_squared()*5.0+1.1*sin(at.x*.065)*cos(at.y*.069)
	var height := lerpf(natural,lowland,.92*(1.0-smoothstep(.57,1.3,valley.length())))
	var pit := ((at-PIT_CENTER)/Vector2(61.0,82.0)).length()
	if pit < 1.3:
		var bench := 24.5+4.8*smoothstep(.36,.46,pit)+6.0*smoothstep(.56,.67,pit)
		bench += 5.3*smoothstep(.78,.90,pit)+1.2*sin(at.x*.34+at.y*.087)*cos(at.y*.19)
		height = lerpf(height,bench,1.0-smoothstep(.93,1.3,pit))
	return height

func spillway_height(at: Vector2, height: float) -> float:
	var offset := at.y-SLUICE.y
	if absf(offset) > 28.0 or absf(at.x-SLUICE.x) > 28.0:
		return height
	var center := SLUICE.x+offset*.28
	var channel := 1.0-smoothstep(9.3,18.8,absf(at.x-center))
	var upstream := smoothstep(-27.0,-15.0,offset)*(1.0-smoothstep(-9.0,-5.0,offset))
	var downstream := smoothstep(7.0,11.0,offset)*(1.0-smoothstep(18.0,27.0,offset))
	var bed := 11.15 if offset < 0.0 else 8.05
	return lerpf(height,minf(height,bed),channel*maxf(upstream,downstream))

func region(at: Vector3) -> String:
	var point := Vector2(at.x,at.z)
	if Rect2(1555,67,260,119).has_point(point):
		return "花岗岭"
	if Rect2(1389,-107,113,211).has_point(point) or Rect2(1315,95,87,39).has_point(point):
		return "北壁采石场"
	if Rect2(1149,-212,42,116).has_point(point):
		return "杏园农场"
	if Rect2(1178,-224,79,204).has_point(point):
		return "石磨镇"
	if Rect2(1246,-345,143,421).has_point(point):
		return "柳湾河谷"
	return ""

func submerged(at: Vector3) -> bool:
	if at.y > 14.5 or not Rect2(1237,-340,156,408).has_point(Vector2(at.x,at.z)):
		return false
	var point := Vector2(at.x,at.z)
	for index: int in range(river.size()-1):
		var a := river[index]
		var b := river[index+1]
		var from := Vector2(a.x,a.z)
		var span := Vector2(b.x-a.x,b.z-a.z)
		var fraction := clampf((point-from).dot(span)/span.length_squared(),0.0,1.0)
		if point.distance_squared_to(from+span*fraction) < 10.0*10.0 \
				and at.y < lerpf(a.y,b.y,fraction)-.65:
			return true
	return false
