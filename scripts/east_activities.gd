extends RefCounted

const East = preload("res://scripts/east_routes.gd")
const IDS := ["yunridge_climb", "mirror_pace", "mirror_survey", "pine_climb", "redbay_supply",
	"cliff_sprint", "redbay_pace", "weather_survey", "orchard_delivery", "mirror_circuit"]
const NAMES := ["云脊爬坡计时", "镜湖南岸控速", "镜湖北堤巡检", "青松林道计时", "船厂早班补给",
	"东岬长弯计时", "赤湾巡航考核", "云脊气象巡查", "果园冷链", "镜湖双圈赛"]
const HINTS := [
	"从山门爬到云海观景台，可追个人影子。",
	"过蓝门时把速度维持在 42–56 km/h。",
	"按顺序停进取样框，每次停稳 1.2 秒。",
	"沿巡护碎石路爬坡，软一点给油。",
	"把备件送到船厂，从正门拐进蓝框。",
	"沿临海长弯跑一趟，回头追自己的影子。",
	"过门速度保持 55–70 km/h，超出会罚时。",
	"顺着山顶碎石路，到两处记录点停车。",
	"沿果园道稳稳送货，碎石段别超 38。",
	"坝顶起跑，沿南岸绕回 · 第二圈逐段比时。",
]

static func build(world: Node3D) -> Array[Dictionary]:
	var east: East = world.mainland.east
	var courses: Array[Dictionary] = [
		_drive(_section(east, East.RIDGE, Vector2(2369,-329),Vector2(3078,-803)), "trial", 87.0, 4.3),
		_drive(_section(east, East.SOUTH_LAKE), "pace", 91.0, 3.95, Vector2i(42,56)),
		_drive(_section(east, East.NORTH_LAKE), "survey", 130.0, 3.85),
		_drive(_section(east, East.FOREST, Vector2(2870,-428),Vector2(2541,-643)), "trial", 52.0, 3.25),
		_delivery(east, East.HARBOR, "red_yard", 51.0, 50.0),
		_drive(_section(east, East.CLIFF), "trial", 78.0, 4.15),
		_drive(_section(east, East.BAY, Vector2(4196,498),Vector2(3110,852)), "pace", 118.0, 4.5, Vector2i(55,70)),
		_drive(_section(east, East.WEATHER), "survey", 87.0, 3.2),
		_delivery(east, East.ORCHARD, "mirror_orchard", 66.0, 38.0),
		_mirror_circuit(east),
	]
	for course: Dictionary in courses:
		var points: PackedVector3Array = course.points
		var length := 0.0
		for i: int in range(points.size()):
			var point := points[i]
			point.y = world.height_at(point.x,point.z)
			points[i] = point
			if i > 0:
				length += point.distance_to(points[i-1])
		course.points = points
		course.length = length
	return courses

static func _mirror_circuit(east: East) -> Dictionary:
	var dam: PackedVector3Array = east.roads[East.DAM].points
	var line: int = east._land.nearest_index(dam, Vector2(3110,198))
	var south := _section(east, East.SOUTH_LAKE, Vector2(dam[-1].x,dam[-1].z), Vector2(dam[0].x,dam[0].z))
	var loop := dam.slice(line)
	var east_turn := loop.size()-1
	loop.append_array(south.slice(1))
	var west_turn := loop.size()-1
	loop.append_array(dam.slice(1,line+1))
	var course := _drive(loop,"circuit",73.0,3.5)
	# Require a checkpoint on each exit so the connections cannot be skipped.
	course.turns = {east_turn+5:"急弯转入南岸", west_turn+5:"急弯转上坝顶"}
	course.spawn = dam[line-8]
	return course

static func _section(east: East, road: String,
		start := Vector2.INF, finish := Vector2.INF) -> PackedVector3Array:
	var points: PackedVector3Array = east.roads[road].points
	var a: int = 6 if start == Vector2.INF else east._land.nearest_index(points,start)
	var b: int = points.size()-7 if finish == Vector2.INF else east._land.nearest_index(points,finish)
	var section := points.slice(mini(a,b),maxi(a,b)+1)
	if a > b:
		section.reverse()
	return section

static func _drive(points: PackedVector3Array, rule: String, spacing: float, width: float,
		band := Vector2i.ZERO) -> Dictionary:
	return {"points":points, "rule":rule, "spacing":spacing, "width":width, "band":band}

static func _delivery(east: East, road: String, stop: String, spacing: float, cargo_speed: float) -> Dictionary:
	var access: PackedVector3Array = east.stops[stop].access
	var points := _section(east, road, Vector2.INF, Vector2(access[0].x,access[0].z))
	points.append_array(access.slice(1))
	var course := _drive(points,"cargo",spacing,3.46)
	course.bay_size = Vector2(4.8,6.6)
	course.cargo_speed = cargo_speed
	return course
