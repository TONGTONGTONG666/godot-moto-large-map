extends Node3D

const Events = preload("res://scripts/ride_events.gd")
const East = preload("res://scripts/east_routes.gd")
const PIN_COLOR := Color("#d8afff")
const SITES := [
	{"id":"coast_start", "title":"海岸起步段", "road":"island", "near":Vector2(422,-94),
		"heading":Vector3.FORWARD, "goals":Vector3i(45,65,85)},
	{"id":"mirror_levee", "title":"镜湖北堤", "road":East.NORTH_LAKE, "near":Vector2(3280,-349),
		"heading":Vector3.RIGHT, "goals":Vector3i(60,90,120)},
	{"id":"east_cliff", "title":"东岬滨海", "road":East.CLIFF, "near":Vector2(4319,-59),
		"heading":Vector3.BACK, "goals":Vector3i(65,90,115)},
	{"id":"redbay_coast", "title":"赤湾海岸", "road":East.BAY, "near":Vector2(3810,841),
		"heading":Vector3.LEFT, "goals":Vector3i(65,95,130)},
]

var locations: Array[Dictionary] = []
var last_silver_or_gold := 0
var _events: Events
var _font := SystemFont.new()
var _sign_material := StandardMaterial3D.new()

func setup(world: Node3D, events: Events) -> void:
	_events = events
	_font.font_names = PackedStringArray(["Microsoft YaHei UI", "Microsoft YaHei"])
	_sign_material.albedo_color = Color("#483865")
	_sign_material.roughness = .62
	_sign_material.emission_enabled = true
	_sign_material.emission = Color("#7b5da4")
	_sign_material.emission_energy_multiplier = .3
	for site: Dictionary in SITES:
		var road: Dictionary = world.routes[0] if site.road == "island" else world.mainland.east.roads[site.road]
		var points: PackedVector3Array = road.points
		var index: int = world.mainland.nearest_index(points,site.near)
		var along := (points[index+1]-points[index-1]).slide(Vector3.UP).normalized()
		var direction := 1 if along.dot(site.heading) >= 0.0 else -1
		var point := points[index]
		point.y = world.height_at(point.x,point.z)
		var gate := Events._gate(point,along*direction,road.width*.5)
		var marker := site.duplicate()
		marker.gate = gate
		locations.append(marker)
		var approach := index
		var distance := 0.0
		while distance < 34.0:
			var next := posmod(approach-direction,points.size())
			distance += points[approach].distance_to(points[next])
			approach = next
		var facing := (points[approach+1]-points[approach-1]).slide(Vector3.UP).normalized()*direction
		_build_markers(world,marker,points[approach],facing)

func cross_line(previous: Vector3, current: Vector3, speed_before: float, speed_after: float,
		heading: Vector3, kind: String) -> String:
	last_silver_or_gold = 0
	for marker: Dictionary in locations:
		var gate: Dictionary = marker.gate
		if heading.dot(gate.forward) < .75:
			continue
		var fraction := Events._cross_fraction(gate, previous, current)
		if fraction < 0.0:
			continue
		var speed := roundi(lerpf(speed_before,speed_after,fraction))
		if speed < 12:
			continue
		var best := best_for(marker,kind)
		var record := speed > best
		if record:
			_events.records.set_value("speed_"+marker.id,kind,speed)
			_events.save_records()
		var goals: Vector3i = marker.goals
		if speed >= goals.y:
			last_silver_or_gold = speed
		var medal := "金牌" if speed >= goals.z else ("银牌" if speed >= goals.y else "铜牌")
		if speed < goals.x:
			medal = "铜牌目标 %d" % goals.x
		var comparison := "新纪录" if record else "最佳 %d" % best
		return "%s · %d km/h · %s · %s" % [marker.title,speed,medal,comparison]
	return ""

func best_for(marker: Dictionary, kind: String) -> int:
	return int(_events.records.get_value("speed_"+marker.id,kind,0))

func nearby(at: Vector2) -> Dictionary:
	var best := 140.0*140.0
	var nearest := {}
	for marker: Dictionary in locations:
		var point: Vector3 = marker.gate.position
		var distance := at.distance_squared_to(Vector2(point.x,point.z))
		if distance < best:
			best = distance
			nearest = marker
	return nearest

func _build_markers(world: Node3D, marker: Dictionary, approach: Vector3, facing: Vector3) -> void:
	var gate: Dictionary = marker.gate
	var side := facing.cross(Vector3.UP)
	var shoulder: Vector3 = approach+side*(gate.half_width+2.2)
	var sign := _roadside_node(world, shoulder, facing)
	var panel_y := maxf(2.39,approach.y-sign.position.y+2.65)
	var pole_height := panel_y+.16
	for x: float in [-1.27,1.27]:
		Events._box(sign,Vector3(.095,pole_height,.095),Vector3(x,pole_height*.5,0),world.mats.metal)
	Events._box(sign,Vector3(3.45,1.08,.105),Vector3(0,panel_y,0),world.mats.white)
	Events._box(sign,Vector3(3.34,.97,.045),Vector3(0,panel_y,.055),_sign_material)
	var label := Label3D.new()
	label.font = _font
	label.font_size = 48
	label.pixel_size = .008
	label.outline_size = 0
	var goals: Vector3i = marker.goals
	label.text = "前方测速\n%d / %d / %d km/h" % [goals.x,goals.y,goals.z]
	label.position = Vector3(0,panel_y,.085)
	sign.add_child(label)

	var forward: Vector3 = gate.forward
	var right := forward.cross(Vector3.UP)
	for edge: float in [-1.0,1.0]:
		var at: Vector3 = gate.position+right*edge*(gate.half_width+.65)
		var post := _roadside_node(world,at,forward)
		var camera_y := maxf(1.84,at.y-post.position.y+1.65)
		Events._box(post,Vector3(.11,camera_y,.11),Vector3(0,camera_y*.5,0),world.mats.metal)
		Events._box(post,Vector3(.26,.52,.22),Vector3(0,camera_y,0),_sign_material)
		Events._box(post,Vector3(.16,.10,.024),Vector3(0,camera_y+.04,.118),world.mats.white)

func _roadside_node(world: Node3D, at: Vector3, forward: Vector3) -> Node3D:
	var node := Node3D.new()
	at.y = world.height_at(at.x,at.z)
	node.transform = Transform3D(Basis.looking_at(forward),at)
	add_child(node)
	return node
