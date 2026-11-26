extends Node3D

const RegionalTraffic = preload("res://scripts/regional_traffic.gd")
const TrafficArt = preload("res://scripts/regional_traffic_art.gd")
const TireDynamics = preload("res://scripts/ride_dynamics.gd")
const CORNERS := [Vector3(392,0,-140), Vector3(250,0,-140), Vector3(250,0,-190), Vector3(392,0,-190)]
const TURN_LENGTH := 8.0
const LANE_OFFSET := 1.85
const ASPHALT_LIFT := .065

var cars: Array[Dictionary] = []
var walkers: Array[Dictionary] = []
var _world: Node3D
var _route := Curve3D.new()
var _clock := 0.0
var _art := TrafficArt.new()
var _night_level := 0.0
var _materials := {}
var _font: SystemFont
var _pavement_query := PhysicsRayQueryParameters3D.new()
var regional: RegionalTraffic

func setup(world: Node3D) -> void:
	_world = world
	_pavement_query.collision_mask = TireDynamics.TIRE_SURFACE_LAYER
	_font = SystemFont.new()
	_font.font_names = PackedStringArray(["Microsoft YaHei UI", "Microsoft YaHei"])
	_build_route()
	for index: int in range(4):
		_add_car(index)
	for index: int in range(4):
		_add_walker(index)
	_business(Vector3(300, 0, -120.25), "海风修车铺", Color("#32515d"), true)
	_business(Vector3(370, 0, -158.75), "今日鲜鱼", Color("#395e68"), false)
	_business(Vector3(275, 0, -158.75), "环岛杂货", Color("#764d3d"), false)
	_build_square()

func set_regional_network(network: Dictionary) -> void:
	if regional == null:
		regional = RegionalTraffic.new()
		regional.name = "RegionalTraffic"
		add_child(regional)
	regional.configure(network, _world)
	regional.set_night_level(_night_level)

func set_night_level(level: float) -> void:
	var strength := clampf(level, 0.0, 1.0)
	if strength == _night_level:
		return
	_night_level = strength
	_art.set_night_level(strength)
	if regional != null:
		regional.set_night_level(strength)

func speed_limit_at(at: Vector3) -> float:
	return regional.speed_limit_at(at) if regional != null else 0.0

func upcoming_signal(at: Vector3, forward: Vector3) -> Dictionary:
	return regional.upcoming_signal(at, forward) if regional != null else {}

func crossed_red_signal(previous: Vector3, at: Vector3) -> bool:
	return regional != null and regional.crossed_red_signal(previous, at)

func step(delta: float, bike: Vector3, traffic_allowed: bool) -> void:
	if regional != null:
		regional.step(delta, bike, traffic_allowed)
	_clock += delta
	var traffic_visible := traffic_allowed and bike.distance_squared_to(Vector3(321,12,-165)) < 330.0*330.0
	var camera := get_viewport().get_camera_3d() if traffic_visible else null
	var space := get_world_3d().direct_space_state if traffic_visible else null
	var length := _route.get_baked_length()
	for car: Dictionary in cars:
		var body: AnimatableBody3D = car.body
		var distance := (body.position-bike).slide(Vector3.UP).length_squared()
		var room_to_spawn := distance > 49.0 and not TrafficArt.in_near_view(camera, body.position, distance)
		var show_car := traffic_visible and (body.visible or room_to_spawn)
		var waking := show_car and not body.visible
		if body.visible != show_car:
			body.visible = show_car
			body.collision_layer = 1 if show_car else 0
		if not traffic_visible:
			continue
		if not show_car:
			car.distance = fposmod(car.distance + car.cruise*delta, length)
			_place_car(car)
			continue
		var at := _route.sample_baked(car.distance)
		var forward := (_route.sample_baked(fposmod(car.distance+2.4, length))-at).normalized()
		var right := forward.cross(Vector3.UP)
		var offset := (bike-at).slide(Vector3.UP)
		var gap := offset.dot(forward)
		var yielding: bool = gap >= -1.0 and gap < 12.0 and absf(offset.dot(right)) < 2.55
		var target_speed: float = car.cruise*clampf((gap-5.0)/7.0,0.0,1.0) if yielding else car.cruise
		for other: Dictionary in cars:
			if other.body == body:
				continue
			var following_gap := fposmod(float(other.distance)-float(car.distance), length)
			if following_gap < 12.0:
				target_speed = minf(target_speed, float(other.speed)*clampf((following_gap-5.0)/5.0,0.0,1.0))
		var rig: TrafficArt.Vehicle = car.rig
		if waking:
			rig.reset_visuals()
		var previous_speed: float = car.speed
		car.speed = move_toward(previous_speed, target_speed, delta*(8.0 if target_speed < previous_speed else 1.9))
		var travel := float(car.speed) * delta
		car.distance = fposmod(car.distance + travel, length)
		_place_car(car, space, travel)
		rig.update_brakes(previous_speed, target_speed, car.speed, delta)
		if waking:
			body.reset_physics_interpolation()
	for person: Dictionary in walkers:
		var body: Node3D = person.body
		var waking := traffic_visible and not body.visible
		body.visible = traffic_visible
		if traffic_visible:
			_walk(person, 0.0 if waking else delta)
			if waking:
				body.reset_physics_interpolation()

func _build_route() -> void:
	for index: int in range(CORNERS.size()):
		var here: Vector3 = CORNERS[index]
		var inbound: Vector3 = (here-CORNERS[posmod(index-1,CORNERS.size())]).normalized()
		var outbound: Vector3 = (CORNERS[(index+1)%CORNERS.size()]-here).normalized()
		var entry := here-inbound*TURN_LENGTH+inbound.cross(Vector3.UP)*LANE_OFFSET
		var exit := here+outbound*TURN_LENGTH+outbound.cross(Vector3.UP)*LANE_OFFSET
		var middle := here+(inbound+outbound).cross(Vector3.UP)*LANE_OFFSET
		for step: int in range(10):
			var t := float(step)/9.0
			_route.add_point(entry.lerp(middle,t).lerp(middle.lerp(exit,t),t))
	_route.add_point(_route.get_point_position(0))

func _add_car(index: int) -> void:
	var rig := _art.vehicle(self, index, true)
	rig.body.name = "TownCar%d" % index
	var cruise := [7.4,7.9,6.9,7.65][index] as float
	var car := {"body":rig.body,"rig":rig,"brakes":rig.brake,"distance":_route.get_baked_length()*[.035,.21,.48,.76][index],
		"cruise":cruise,"speed":cruise}
	cars.append(car)
	_place_car(car)

func _place_car(car: Dictionary, space: PhysicsDirectSpaceState3D = null, travel := 0.0) -> void:
	var rig: TrafficArt.Vehicle = car.rig
	var length := _route.get_baked_length()
	var at := _route.sample_baked(car.distance)
	var tip := _route.sample_baked(fposmod(car.distance + 1.2, length))
	rig.body.transform = TrafficArt.on_pavement(at, tip - at, _pavement_height.bind(space),
		TrafficArt.TOWN_TIRE_RADIUS - TrafficArt.TOWN_HUB_HEIGHT, rig.axles, rig.half_track)
	if rig.body.visible:
		var lead := _route.sample_baked(fposmod(car.distance + 2.4, length))
		rig.roll_wheels(travel, tip - at, lead - tip)

func _pavement_height(x: float, z: float, space: PhysicsDirectSpaceState3D) -> float:
	var asphalt: float = _world.height_at(x, z) + ASPHALT_LIFT
	if space == null:
		return asphalt
	# Broad road ribbons in the original town can bridge small dips in the terrain.
	_pavement_query.from = Vector3(x, asphalt + .45, z)
	_pavement_query.to = Vector3(x, asphalt - .45, z)
	var hit := space.intersect_ray(_pavement_query)
	return asphalt if hit.is_empty() else float(hit.position.y)

func _add_walker(index: int) -> void:
	var rig := _art.person(self, index, false)
	var z: float = [-134.7,-145.15,-184.65,-195.3][index]
	var start_x: float = [263.0,329.0,263.0,329.0][index]
	walkers.append({"body":rig.body,"rig":rig,"z":z,"start":start_x,"offset":index*7.1})

func _walk(person: Dictionary, delta: float) -> void:
	var body: Node3D = person.body
	var phase := _clock*1.15+float(person.offset)
	var direction := 1.0 if fposmod(phase,80.0)<40.0 else -1.0
	var x := float(person.start)+pingpong(phase,40.0)
	body.position = Vector3(x,_world.height_at(x,person.z)+.035,person.z)
	body.rotation.y = -direction*PI*.5
	var rig: TrafficArt.Person = person.rig
	rig.pose(phase / TrafficArt.WALK_STRIDE, 1.0, delta)

func _business(at: Vector3, title: String, color: Color, faces_south: bool) -> void:
	at.y = _world.height_at(at.x,at.z)
	var front := Node3D.new()
	front.position = at
	front.rotation.y = 0.0 if faces_south else PI
	add_child(front)
	_box(front, Vector3(0,2.68,.2), Vector3(5.6,.58,.11), color)
	_box(front, Vector3(0,2.26,.63), Vector3(5.6,.14,.96), color)
	for i: int in range(-4,5):
		_box(front, Vector3(i*.6,2.14,1.09),Vector3(.58,.14,.13),color if i%2 == 0 else Color("#cbbf9f"))
	var sign := Label3D.new()
	sign.font = _font
	sign.text = title
	sign.font_size = 52
	sign.outline_size = 3
	sign.pixel_size = .009
	sign.position = Vector3(0,2.69,.27)
	sign.modulate = Color("#f1deae")
	sign.visibility_range_end = 120.0
	front.add_child(sign)

func _build_square() -> void:
	var plaza := Node3D.new()
	plaza.name = "TownMarketSquare"
	plaza.position = Vector3(350,_world.height_at(350,-126),-126)
	add_child(plaza)
	var sandstone := Color("#9b9183")
	var border := Color("#c4b8a4")
	_box(plaza, Vector3(0,.028,-.25), Vector3(32,.073,17.45), sandstone)
	for side: float in [-1.0,1.0]:
		_box(plaza,Vector3(side*15.5,.065,-.25),Vector3(.36,.017,17.25),border)
	for x: int in range(-14,15,2):
		_box(plaza,Vector3(x,.068,-7.96),Vector3(1.82,.017,1.05),border)
	for index: int in range(3):
		var x := -9.0+9.0*index
		var facade := Node3D.new()
		facade.position = Vector3(x,.08,3.0)
		plaza.add_child(facade)
		var color := Color(["#ad5137","#2d5c65","#b88a56"][index])
		_market_stall(facade,["海盐面包","海边集市","山路补给"][index],color)
	for x: float in [-12.0,-4.0,4.0,12.0]:
		_box(plaza,Vector3(x,.4,-4.8),Vector3(2.65,.13,.48),Color("#886749"))
		for side: float in [-1.0,1.0]:
			_box(plaza,Vector3(x+side*.94,.21,-4.8),Vector3(.12,.4,.35),Color("#45494a"))
	for x: float in [-14.5,14.5]:
		_box(plaza,Vector3(x,.36,.5),Vector3(1.7,.65,1.8),Color("#b29d88"))
		var tree: Node3D = preload("res://assets/environment/island_tree_ride.scn").instantiate()
		tree.position = Vector3(x,.6,.5)
		tree.scale = Vector3.ONE*.64
		plaza.add_child(tree)

func _market_stall(stall: Node3D, title: String, tint: Color) -> void:
	var timber := Color("#6a5342")
	_box(stall, Vector3(0,1.38,1.28), Vector3(5.6,2.56,.16), timber)
	_box(stall, Vector3(0,2.69,0), Vector3(5.95,.18,3.25), tint)
	_box(stall, Vector3(0,2.55,-1.61), Vector3(5.98,.4,.105), tint)
	for side: float in [-1.0,1.0]:
		for z: float in [-1.24,1.23]:
			_box(stall,Vector3(side*2.59,1.36,z),Vector3(.13,2.7,.14),timber)
	for stripe: int in range(-4,5):
		_box(stall,Vector3(stripe*.65,2.32,-1.71),Vector3(.625,.12,.25),tint if stripe%2 == 0 else Color("#e7dbc3"))
	_box(stall,Vector3(0,.82,-.47),Vector3(4.75,.12,.81),Color("#b89971"))
	_box(stall,Vector3(0,.43,-.46),Vector3(4.52,.72,.67),timber)
	for x: float in [-1.68,-.83,.48,1.62]:
		_box(stall,Vector3(x,1.02,-.47),Vector3(.52,.24,.44),Color("#9a7252"))
		for z: float in [-.59,-.39]:
			_sphere(stall,Vector3(x-.12,1.15,z),Vector3(.17,.14,.15),Color("#c89051"))
			_sphere(stall,Vector3(x+.12,1.15,z),Vector3(.17,.14,.15),Color("#b7a857"))
	var sign := Label3D.new()
	sign.text = title
	sign.font = _font
	sign.font_size = 48
	sign.outline_size = 2
	sign.pixel_size = .009
	sign.rotation.y = PI
	sign.position = Vector3(0,2.55,-1.685)
	sign.modulate = Color("#ffffe7")
	stall.add_child(sign)
	var solid := StaticBody3D.new()
	solid.add_to_group("large_building")
	var shape := BoxShape3D.new()
	shape.size = Vector3(5.6,2.45,2.79)
	var collider := CollisionShape3D.new()
	collider.shape = shape
	collider.position = Vector3(0,1.26,0)
	solid.add_child(collider)
	stall.add_child(solid)

func _sphere(parent: Node3D, at: Vector3, size: Vector3, color: Color) -> void:
	var sphere := SphereMesh.new()
	sphere.radial_segments = 10
	sphere.rings = 5
	_mesh(parent,sphere,at,color).scale = size

func _box(parent: Node3D, at: Vector3, size: Vector3, color: Color) -> void:
	var box := BoxMesh.new()
	box.size = size
	_mesh(parent,box,at,color)

func _mesh(parent: Node3D, mesh: Mesh, at: Vector3, color: Color) -> MeshInstance3D:
	var key := color.to_html()
	if not _materials.has(key):
		var material := StandardMaterial3D.new()
		material.albedo_color = color
		material.roughness = .57
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
		_materials[key] = material
	var object := MeshInstance3D.new()
	object.mesh = mesh
	object.position = at
	object.material_override = _materials[key]
	parent.add_child(object)
	return object
