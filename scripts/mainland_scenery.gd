extends Node3D

const TREE = preload("res://assets/environment/island_tree_ride.scn")
const ROCK = preload("res://assets/environment/boulder_01.glb")
const BUSH = preload("res://assets/environment/wild_rooibos_bush.glb")
const InlandScenery = preload("res://scripts/inland_scenery.gd")
const NorthScenery = preload("res://scripts/north_coast_scenery.gd")
const EastScenery = preload("res://scripts/east_scenery.gd")
const Planting = preload("res://assets/environment/roadside_planting.gd")
const RegionalLandscape = preload("res://scripts/regional_landscape.gd")
const RoadPath = preload("res://scripts/regional_traffic_network.gd").Path
const DEEP_GREEN := Color("#314e45")
const INDUSTRIAL_BLUE := Color("#425862")
const CLAY := Color("#8a5647")
const CONCRETE := Color("#98948a")
const CREAM := Color("#d3c6a9")
const TIMBER := Color("#79634e")
const CORRIDORS := {
	"island": ["coast", 27.0], "island_trail": ["forest", 25.0],
	"town_backstreet": ["coast", 30.0], "town_park_loop": ["forest", 24.0],
	"mainland": ["ridge", 42.0], "south_bay": ["coast", 32.0], "wind_trail": ["coast", 31.0],
	"observatory_road": ["ridge", 42.0], "camp_road": ["coast", 35.0],
	"mill_road": ["valley", 34.0], "orchard_lane": ["valley", 30.0], "willow_road": ["valley", 32.0],
	"quarry_rim": ["quarry", 34.0], "quarry_floor": ["quarry", 23.0], "granite_pass": ["ridge", 25.0],
	"salt_coast": ["salt", 30.0], "salt_quay": ["salt", 34.0], "pilot_cape": ["coast", 31.0],
	"yunridge_link": ["ridge", 37.0], "yunridge": ["ridge", 39.0], "weather_pass": ["ridge", 24.0],
	"pine_forest": ["forest", 30.0], "redbay_link": ["valley", 54.0], "redbay": ["coast", 62.0],
	"east_cliff": ["coast", 53.0], "east_quay": ["coast", 54.0], "redbay_harbor": ["coast", 47.0],
	"mirror_west": ["forest", 51.0], "mirror_east": ["forest", 62.0],
	"mirror_north": ["forest", 55.0], "mirror_south": ["valley", 52.0], "mirror_dam": ["ridge", 58.0],
	"redbay_dunes": ["salt", 43.0], "redbay_terrace": ["valley", 46.0], "mirror_orchard": ["valley", 47.0],
}
const SAMPLE_CORRIDORS := ["us20_cape", "i86_beacon_harbor", "beacon_harbor_access"]

var _world: Node3D
var _materials := {}
var _font: SystemFont
var _rotors: Array[Node3D] = []
var _fishing_boat: Node3D
var _beacon_glass := StandardMaterial3D.new()
var _night_lamps: Dictionary[OmniLight3D, float] = {}
var _dome: Node3D
var _camp_lantern: OmniLight3D
var _north: NorthScenery
var _east: EastScenery
var _window_glass := StandardMaterial3D.new()
var roadside_weather_materials: Array[ShaderMaterial]
var _clock := 0.0
var _night_level := 0.0

func build(world: Node3D, mainland: Node3D) -> void:
	_world = world
	_font = SystemFont.new()
	_font.font_names = PackedStringArray(["Microsoft YaHei UI", "Microsoft YaHei"])
	_build_ferry(mainland.stops[0].access[-1],mainland.FERRY_APRON)
	_build_overlook(mainland.stops[1].access[-1])
	_build_south_bay(mainland.stops[2].access[-1])
	_build_wind_farm(mainland.stops[3].access[-1])
	_build_gallery(mainland.gallery,mainland.stops[4].access)
	_build_observatory(mainland.observatory_site)
	_build_camp(mainland.camp_site,mainland.stops[6].access)
	var valley := InlandScenery.new()
	valley.name = "InlandDistricts"
	add_child(valley)
	valley.build(world,mainland,self)
	_north = NorthScenery.new()
	_north.name = "NorthCoastDistricts"
	add_child(_north)
	_north.build(world,mainland,self)
	if DisplayServer.get_name() == "headless":
		set_process(false)
	else:
		_scatter(mainland.loop,mainland.stops[1].access[-1],mainland.village_road,mainland.wind_trail)
		_landmark_planting(mainland)
		_process(0.0)

func _process(delta: float) -> void:
	_clock += delta
	for index: int in range(_rotors.size()):
		_rotors[index].rotation.z = fposmod(index*.57+_clock*(.68+index*.051),TAU)
	var phase := _clock*.085
	_fishing_boat.position = Vector3(1555+29*sin(phase),sin(_clock*1.4)*.16,563+17*cos(phase))
	_fishing_boat.rotation = Vector3(cos(_clock*1.1)*.04,atan2(-29*cos(phase),17*sin(phase)),sin(_clock*.87)*.04)
	if _night_level > 0.0:
		_update_beacon()
	_dome.rotation.y = -.46+sin(_clock*.035)*.28
	if _camp_lantern.visible:
		_camp_lantern.light_energy = _night_level * (1.42+sin(_clock*13.0)*.16+sin(_clock*21.0)*.07)

func _update_beacon() -> void:
	var phase := fposmod(_clock, 3.6)
	var pulse := smoothstep(0.0, .08, phase) * (1.0 - smoothstep(.48, .64, phase))
	_beacon_glass.emission_energy_multiplier = 2.4 * _night_level * pulse

func build_east(world: Node3D, routes) -> void:
	_east = EastScenery.new()
	_east.name = "EastCapeLandmarks"
	add_child(_east)
	_east.build(world, routes, self)
	_east.set_night_level(_night_level)

func build_roadside(world: Node3D, mainland: Node3D) -> void:
	var planting := Planting.new()
	for route: Dictionary in world.routes:
		var walk := float(route.get("sidewalk_width", 1.15 if route.get("city", false) else 0.0))
		planting.reserve_strip(route.points, float(route.width) * .5 + walk + 1.0)
	for bay: Dictionary in world.pullouts:
		planting.reserve_strip(bay.points, float(bay.get("width", 5.8)) * .5 + 1.8)
	for area: Rect2 in [
		world.TownRoutes.PAD, mainland.FERRY_APRON, mainland.NorthCoast.QUAY_APRON,
		Rect2(1431, 443, 172, 93), Rect2(1440, -46, 22, 62), Rect2(1318, -50, 43, 21),
		Rect2(4280, -212, 117, 106),
	]:
		planting.reserve_area(area)
	# Keep the existing buildings, staging areas, pullouts and the two scenery samples clear.
	var station: Vector3 = world.building.position
	planting.reserve_area(Rect2(Vector2(station.x, station.z) - Vector2(10, 14), Vector2(20, 28)))
	planting.reserve_area(Rect2(Vector2(world.lookout.position.x, world.lookout.position.z),
		Vector2(world.lookout.size.x, world.lookout.size.z)).grow(2.5))
	for city: Dictionary in mainland.regional.cities:
		planting.reserve_area(city.bounds.grow(-21.0))
	for stops: Dictionary in [mainland.inland.stops, mainland.north.stops, mainland.east.stops]:
		for stop: Dictionary in stops.values():
			var at: Vector3 = stop.access[-1]
			var radius := 15.0 if stop.id == "quarry_yard" else 19.0
			planting.reserve_area(Rect2(Vector2(at.x, at.z), Vector2.ZERO).grow(radius))
			if stop.has("site"):
				var site: Vector3 = stop.site
				planting.reserve_area(Rect2(Vector2(site.x, site.z), Vector2.ZERO).grow(15.0))
	for stop: Dictionary in mainland.stops:
		var at: Vector3 = stop.access[-1]
		planting.reserve_area(Rect2(Vector2(at.x, at.z), Vector2.ZERO).grow(19.0))
	world.City.landscape(world, planting)
	planting.reserve_area(Rect2(246, -239, 151, 113))
	for route: Dictionary in world.routes:
		var profile: Array = CORRIDORS.get(route.id, [])
		if not profile.is_empty():
			_plant_corridor(planting, route, profile[0], profile[1])
		elif route.get("regional", false) and not route.city and route.id not in SAMPLE_CORRIDORS:
			_plant_corridor(planting, route, "regional", 53.0 if route.category == "interstate" else 43.0)
	RegionalLandscape.new().populate(world, planting, mainland.regional.cities)
	var group := Node3D.new()
	group.name = "RoadsideScenery"
	world.add_child(group)
	planting.flush(group)
	roadside_weather_materials = planting.weather_materials()

func _plant_corridor(planting: Planting, route: Dictionary, profile: String, spacing: float) -> void:
	var path := RoadPath.new(route.points)
	var rng := RandomNumberGenerator.new()
	rng.seed = String(route.id).hash()
	var half := float(route.width) * .5
	var is_loop: bool = route.get("closed", false)
	var first := 3.0 if route.dirt else 8.0
	var stop := path.length - first
	for index: int in ceili(path.length / spacing):
		var station := float(index) * spacing + rng.randf_range(first, first + spacing * .46)
		if station >= stop and not is_loop:
			break
		var at: Vector3 = path.sample(station)
		# The original island arrival bend is already planted.
		if route.id == "island" and at.x > 370.0 and at.z > -85.0 and at.z < 132.0:
			continue
		var forward: Vector3 = path.direction(station, 2.0).slide(Vector3.UP).normalized()
		if forward.is_zero_approx():
			continue
		var right := forward.cross(Vector3.UP)
		var side := -1.0 if index % 2 == 0 else 1.0
		var left_height: float = _world.height_at(at.x - right.x * (half + 12.0), at.z - right.z * (half + 12.0))
		var right_height: float = _world.height_at(at.x + right.x * (half + 12.0), at.z + right.z * (half + 12.0))
		if absf(right_height - left_height) > 5.2 and profile in ["ridge", "quarry", "coast", "salt"]:
			side = signf(right_height - left_height)
		var habitat := profile
		if profile == "regional":
			habitat = "desert" if at.x >= 5775.0 and at.x < 6545.0 else ("ridge" if at.x < 5775.0 else "valley")
		_plant_group(planting, at, forward, right * side, half, habitat, index, rng)
		if habitat == "ridge" and not route.get("regional", false):
			_ridge_banks(planting, at, forward, -right * side, half, index, rng)
		if habitat == "desert" and route.get("category", "") == "interstate":
			_mesa_verge(planting, at, forward, -right * side, half, index, rng)
		if route.dirt and index % 3 == 0:
			# A second low patch marks the far shoulder of the unpaved tracks.
			_put_plant(planting, "dry_grass" if habitat in ["salt", "quarry", "ridge"] else "grass",
				at + forward * 5.0 - right * side * (half + 2.7), 1.30, .53, forward, Color("#d2cfab"), rng)
	if route.dirt:
		_plant_trail_mouth(planting, path, half, profile, rng)

func _plant_group(planting: Planting, at: Vector3, forward: Vector3, side: Vector3,
		half: float, habitat: String, index: int, rng: RandomNumberGenerator) -> void:
	var desert := habitat == "desert"
	var dry := desert or habitat in ["salt", "quarry"]
	var forest := habitat in ["forest", "valley", "coast"]
	var high_bank := at + side * (half + 12.0)
	var rise: float = _world.height_at(high_bank.x, high_bank.z) - at.y
	var scrub_tint := Color("#a8a189") if dry else Color("#b6c49c")
	var grass_tint := Color("#e0bc88") if dry else Color("#d1dab3")
	var stone_tint := Color("#ca9d72") if desert else Color("#c2bdb1")
	var setback := 3.2 if dry else 3.9
	for patch: int in range(2 if dry else 3):
		var place := at + forward * (float(patch) * 3.35 + rng.randf_range(-2.5, 1.5)) \
			+ side * (half + setback + rng.randf_range(0.0, 2.8))
		var spread := rng.randf_range(1.15, 2.15)
		_put_plant(planting, "dry_grass" if dry or habitat == "ridge" else "grass", place,
			spread, spread * rng.randf_range(.36, .54), forward, grass_tint, rng)
	_put_plant(planting, "scrub", at + forward * rng.randf_range(-4.0, 6.0) + side * (half + 6.6),
		rng.randf_range(1.75, 2.95), rng.randf_range(.54, 1.55), forward, scrub_tint, rng)
	if dry or absf(rise) > 3.0 or index % 3 == 1:
		var ledge := rise > 3.0 or (desert and index % 3 != 2) or habitat == "quarry"
		var span := rng.randf_range(7.0, 16.5) if ledge else rng.randf_range(2.15, 4.7)
		var offset := maxf(7.0, span * .73 + 2.0) + rng.randf_range(0.0, 7.5)
		var height := span * (.33 if desert else .51 if ledge else .46)
		_put_plant(planting, "ledge" if ledge else "stone",
			at + side * (half + offset) + forward * rng.randf_range(-5.0, 12.0),
			span, height, forward, stone_tint, rng)
		if ledge:
			_put_plant(planting, "stone", at + side * (half + offset - 2.1) - forward * 4.5,
				span * .27, height * .28, forward, stone_tint, rng)
			if rise > 5.0 and habitat in ["ridge", "quarry"]:
				_put_plant(planting, "ledge", at + side * (half + offset + 5.5) + forward * 8.0,
					span * .85, height * .61, forward, stone_tint, rng)
	if dry:
		if desert and index % 2 == 0:
			_put_plant(planting, "scrub", at + side * (half + 16.0) - forward * 4.0,
				rng.randf_range(3.1, 5.8), rng.randf_range(1.1, 2.1), forward, scrub_tint, rng)
		return
	if index % 4 != 3 and (forest or at.y < 155.0):
		var kind := "shore_pine" if habitat == "coast" else ("broadleaf" if habitat == "valley" else "pine")
		var height := rng.randf_range(4.6, 9.0)
		var width := height * (.68 if kind == "pine" else .89)
		var behind := at + side * (half + rng.randf_range(9.0, 18.0))
		_put_plant(planting, kind, behind, width, height, forward, scrub_tint, rng)
		if index % 3 != 1:
			_put_plant(planting, kind, behind + forward * rng.randf_range(4.7, 8.0) + side * 4.6,
				width * .81, height * .76, forward, scrub_tint, rng)

func _mesa_verge(planting: Planting, at: Vector3, forward: Vector3, side: Vector3,
		half: float, index: int, rng: RandomNumberGenerator) -> void:
	var ash := Color("#c9ad82")
	var sandstone := Color("#cb9a69")
	var foot := at + side * (half + 5.2) + forward * 12.0
	_put_plant(planting, "scrub", foot, 3.5, 1.6, forward, ash, rng)
	_put_plant(planting, "dry_grass", foot + forward * 2.8 - side * 1.15, 2.35, .94, forward, ash, rng)
	if index % 3 == 1:
		return
	var bed := at + side * (half + 24.0) + forward * 6.0
	_put_plant(planting, "ledge", bed, 17.5, 5.1, forward, sandstone, rng)
	_put_plant(planting, "ledge", bed + forward * 12.7 + side * 6.2, 16.1, 6.4, forward, sandstone, rng)
	_put_plant(planting, "stone", bed - forward * 8.1 - side * 7.2, 4.8, 2.4, forward, sandstone, rng)

func _ridge_banks(planting: Planting, at: Vector3, forward: Vector3, side: Vector3,
		half: float, index: int, rng: RandomNumberGenerator) -> void:
	var shoulder := at + side * (half + 3.3) + forward * rng.randf_range(1.5, 6.0)
	var shale := Color("#b2aea0")
	var scrub := Color("#a4ac84")
	_put_plant(planting, "dry_grass", shoulder, 1.65, .73, forward, Color("#d6c89f"), rng)
	_put_plant(planting, "stone", shoulder + side * 2.6 - forward * 3.3, 2.8, 1.02, forward, shale, rng)
	var slope := at + side * (half + rng.randf_range(13.7, 20.6)) + forward * rng.randf_range(-5.7, 2.4)
	_put_plant(planting, "scrub", slope, 3.5, 1.21, forward, scrub, rng)
	_put_plant(planting, "stone", slope + side * 2.5 + forward * 3.1, 3.6, 1.44, forward, shale, rng)
	if index % 3 != 0:
		var shelf := slope + side * 10.7 + forward * 9.1
		var fall := at.y - float(_world.height_at(shelf.x, shelf.z))
		if fall > 2.0 and fall < 18.0:
			_put_plant(planting, "pine", shelf, 4.55, 6.4, forward, scrub, rng)

func _plant_trail_mouth(planting: Planting, path: RoadPath, half: float,
		habitat: String, rng: RandomNumberGenerator) -> void:
	if path.length < 38.0:
		return
	var dry := habitat in ["ridge", "quarry", "salt"]
	var tint := Color("#d7bf98") if dry else Color("#b8c59e")
	for station: float in [13.0, 27.0, path.length - 18.0]:
		var at: Vector3 = path.sample(station)
		var forward: Vector3 = path.direction(station, 2.0).slide(Vector3.UP).normalized()
		var right := forward.cross(Vector3.UP)
		for side: float in [-1.0, 1.0]:
			var offset := at + right * side * (half + 3.1)
			_put_plant(planting, "dry_grass" if dry else "grass", offset, 2.1, .88, forward, tint, rng)
			_put_plant(planting, "scrub", offset + right * side * 2.2 + forward * 2.0,
				2.8, 1.10, forward, tint, rng)
			_put_plant(planting, "stone", offset + right * side * 1.1 + forward * 5.4,
				2.45, .83, forward, Color("#b5aea0"), rng)

func _put_plant(planting: Planting, kind: String, point: Vector3, width: float, height: float,
		forward: Vector3, palette: Color, rng: RandomNumberGenerator) -> void:
	var flat := Vector2(point.x, point.z)
	var radius := width * .72
	if not planting.is_clear(flat, radius):
		return
	var at := _ground(flat)
	if at.y < 1.3 or _world.outside_world(at):
		return
	var stony := kind in ["ledge", "stone"]
	if stony:
		var downhill := forward.cross(Vector3.UP) * (width * .25)
		var relief := absf(_world.height_at(at.x + downhill.x, at.z + downhill.z)
			- _world.height_at(at.x - downhill.x, at.z - downhill.z))
		at.y -= minf(height * .56, height * .20 + relief * .24)
	else:
		at.y -= minf(.19, height * .15)
	var yaw := atan2(-forward.z, forward.x) + rng.randf_range(-.52, .52) if stony else rng.randf_range(0.0, TAU)
	var tint := Color.WHITE.lerp(palette, rng.randf_range(.25, .77))
	planting.add(kind, at, width, height, yaw, tint)

func set_dusk(enabled: bool) -> void:
	set_night_level(float(enabled))

func set_night_level(level: float) -> void:
	_night_level = level
	_window_glass.emission_energy_multiplier = 1.2 * level
	_update_beacon()
	_north.set_night_level(level)
	if _east != null:
		_east.set_night_level(level)
	for lamp: OmniLight3D in _night_lamps:
		lamp.light_energy = _night_lamps[lamp] * level
		lamp.visible = level > 0.0

func register_night_lamp(lamp: OmniLight3D) -> void:
	_night_lamps[lamp] = lamp.light_energy
	lamp.light_energy *= _night_level
	lamp.visible = _night_level > 0.0

func _build_gallery(points: PackedVector3Array, pullout: PackedVector3Array) -> void:
	var limestone := Color("#9a9b91")
	var roof := SurfaceTool.new()
	var wall := SurfaceTool.new()
	roof.begin(Mesh.PRIMITIVE_TRIANGLES)
	wall.begin(Mesh.PRIMITIVE_TRIANGLES)
	for index: int in range(points.size()-1):
		var a := _road_frame(points,index)
		var b := _road_frame(points,index+1)
		var outer_a := a*Vector3(-6.15,5.0,0)
		var outer_b := b*Vector3(-6.15,5.0,0)
		var inner_a := a*Vector3(6.05,5.95,0)
		var inner_b := b*Vector3(6.05,5.95,0)
		_panel(roof,outer_a,inner_a,outer_b,inner_b)
		_panel(roof,outer_a+Vector3.UP*.55,inner_a+Vector3.UP*.55,outer_b+Vector3.UP*.55,inner_b+Vector3.UP*.55)
		_panel(roof,outer_a,outer_a+Vector3.UP*.55,outer_b,outer_b+Vector3.UP*.55)
		_panel(roof,inner_a,inner_a+Vector3.UP*.55,inner_b,inner_b+Vector3.UP*.55)
		var low_a := a*Vector3(5.83,-1.1,0)
		var low_b := b*Vector3(5.83,-1.1,0)
		var high_a := a*Vector3(5.83,6.15,0)
		var high_b := b*Vector3(5.83,6.15,0)
		_panel(wall,low_a,high_a,low_b,high_b)
		var panel := Node3D.new()
		panel.transform = Transform3D(Basis.looking_at((low_b-low_a).slide(Vector3.UP).normalized()),
			(low_a+low_b)*.5+Vector3.UP*3.55)
		add_child(panel)
		_collider(panel,Vector3(.18,0,0),Vector3(.35,7.1,low_a.distance_to(low_b)+.04))
		if index % 3 != 0:
			continue
		var pier := Node3D.new()
		pier.transform = a
		add_child(pier)
		var tip := _ground(Vector2(outer_a.x,outer_a.z))
		var base := minf(-.30,tip.y-a.origin.y-.20)
		var col_height := 5.27-base
		var center := Vector3(-5.72,base+col_height*.5,0)
		var size := Vector3(.58,col_height,.82)
		_box(pier,center,size,limestone)
		_box(pier,Vector3(-5.72,4.75,0),Vector3(.95,.39,1.27),limestone.darkened(.08))
		_collider(pier,center,size)
		_box(pier,Vector3(5.69,1.26,0),Vector3(.13,.20,.88),Color("#efbd6b"))
		if index % 6 == 0:
			var fixture := _box(pier,Vector3(0,5.28,0),Vector3(1.85,.10,.27),CREAM)
			var glow := fixture.material_override.duplicate() as StandardMaterial3D
			glow.emission_enabled = true
			glow.emission = Color("#ffdc9d")
			glow.emission_energy_multiplier = .75
			fixture.material_override = glow
			_lamp(pier,Vector3(0,4.86,0),Color("#ffd0a0"),.85,12.0)
	_gallery_surface(roof,"StoneGalleryRoof",limestone,false)
	_gallery_surface(wall,"StoneGalleryRetainingWall",Color("#96968d"),true)
	for index: int in [0,points.size()-1]:
		var portal := Node3D.new()
		portal.transform = _road_frame(points,index)
		if index > 0:
			portal.rotate_y(PI)
		add_child(portal)
		_box(portal,Vector3(0,5.36,0),Vector3(12.24,.85,1.05),limestone.darkened(.12))
		_box(portal,Vector3(0,5.36,.55),Vector3(3.98,.62,.09),Color("#45565a"))
		_label(portal,Vector3(0,5.38,.61),0.0,"北岭石廊",.0105)
	var rest := _road_frame(pullout,pullout.size()-1)
	var seat := rest*Vector3(4.05,.47,-3.0)
	seat.y = _world.height_at(seat.x,seat.z)+.47
	var bench := _box(self,seat,Vector3(1.0,.16,3.05),TIMBER)
	bench.basis = rest.basis
	var stone := _box(self,seat-Vector3.UP*.26,Vector3(.61,.44,2.8),limestone)
	stone.basis = rest.basis

func _gallery_surface(surface: SurfaceTool, title: String, color: Color, stone: bool) -> void:
	surface.generate_normals()
	var instance := _mesh(self,surface.commit(),Vector3.ZERO,color)
	instance.name = title
	var finish := instance.material_override.duplicate() as StandardMaterial3D
	finish.cull_mode = BaseMaterial3D.CULL_DISABLED
	if stone:
		finish.albedo_texture = preload("res://assets/coast/ground1_albedo.png")
		finish.uv1_triplanar = true
		finish.uv1_scale = Vector3.ONE*.31
	instance.material_override = finish

func _build_observatory(site: Vector3) -> void:
	var station := Node3D.new()
	station.name = "EastRidgeObservatory"
	station.position = _ground(Vector2(site.x,site.z))
	station.rotation.y = PI*.46
	add_child(station)
	var shell := Color("#dddcd0")
	var blue := Color("#344c60")
	_post(station,Vector3(0,.04,0),7.7,7.7,.39,CONCRETE)
	_post(station,Vector3(0,1.24,0),6.32,6.32,2.42,shell)
	_post(station,Vector3(0,2.76,0),6.34,6.34,.65,blue)
	_post(station,Vector3(0,3.19,0),6.65,6.65,.28,CREAM)
	for index: int in range(24):
		var angle := index*TAU/24.0
		var point := Vector3(sin(angle)*6.35,2.77,cos(angle)*6.35)
		_box(station,point,Vector3(.075,.64,.085),shell).rotation.y = angle
	_box(station,Vector3(0,1.1,6.33),Vector3(2.12,2.2,.22),blue)
	_box(station,Vector3(-.08,1.25,6.46),Vector3(.05,2.04,.055),shell)
	_box(station,Vector3(0,2.37,6.65),Vector3(2.8,.13,.89),blue)
	_label(station,Vector3(0,2.54,6.41),0.0,"东岭天文台",.0085)
	var body := StaticBody3D.new()
	body.add_to_group("large_building")
	var collider := CollisionShape3D.new()
	var cylinder := CylinderShape3D.new()
	cylinder.radius = 6.33
	cylinder.height = 3.3
	collider.shape = cylinder
	collider.position.y = 1.65
	body.add_child(collider)
	station.add_child(body)
	_dome = Node3D.new()
	_dome.position.y = 3.31
	station.add_child(_dome)
	var hemisphere := SphereMesh.new()
	hemisphere.radius = 6.18
	hemisphere.height = 6.18
	hemisphere.is_hemisphere = true
	hemisphere.radial_segments = 72
	hemisphere.rings = 28
	var cap := _mesh(_dome,hemisphere,Vector3.ZERO,shell)
	cap.position.y = -hemisphere.get_aabb().position.y
	var paint := cap.material_override.duplicate() as StandardMaterial3D
	paint.metallic = .30
	paint.roughness = .42
	cap.material_override = paint
	var shutter := SurfaceTool.new()
	shutter.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Leave clearance for each straight panel between points on the arc.
	var shutter_radius := 6.27
	for index: int in range(18):
		var a := lerpf(.07,3.08,index/18.0)
		var b := lerpf(.07,3.08,(index+1)/18.0)
		var start := Vector3(0,shutter_radius*sin(a),shutter_radius*cos(a))
		var finish := Vector3(0,shutter_radius*sin(b),shutter_radius*cos(b))
		_panel(shutter,start+Vector3.LEFT*.82,start+Vector3.RIGHT*.82,
			finish+Vector3.LEFT*.82,finish+Vector3.RIGHT*.82)
	shutter.generate_normals()
	var hatch := _mesh(_dome,shutter.commit(),Vector3.ZERO,blue)
	var hatch_paint := hatch.material_override.duplicate() as StandardMaterial3D
	hatch_paint.cull_mode = BaseMaterial3D.CULL_DISABLED
	hatch.material_override = hatch_paint
	register_night_lamp(_lamp(station,Vector3(0,2.25,6.73),Color("#ffcc8b"),2.1,11.0,false))
	var deck := Node3D.new()
	deck.position = _ground(Vector2(site.x+.7,site.z-9.7))
	add_child(deck)
	_post(deck,Vector3(0,-.12,0),2.33,2.4,.65,CONCRETE)
	_post(deck,Vector3.UP*.62,.20,.18,.86,blue)
	var telescope := Node3D.new()
	telescope.position = Vector3.UP*1.13
	telescope.rotation = Vector3(.62,-.86,0)
	deck.add_child(telescope)
	_post(telescope,Vector3.ZERO,.23,.29,1.12,shell).rotation.x = PI*.5
	_post(telescope,Vector3(0,0,-.59),.24,.24,.13,blue).rotation.x = PI*.5
	_post(telescope,Vector3(0,0,.67),.10,.14,.21,blue).rotation.x = PI*.5
	for x: float in [-6.3,-2.7]:
		var panel := Node3D.new()
		var at := station.to_global(Vector3(x,0,-8.4))
		panel.position = _ground(Vector2(at.x,at.z))
		panel.rotation.y = station.rotation.y
		add_child(panel)
		_box(panel,Vector3(0,.65,0),Vector3(.2,1.3,.2),INDUSTRIAL_BLUE)
		var rack := _box(panel,Vector3(0,1.3,0),Vector3(3.1,.12,2.2),blue)
		rack.rotation.x = -.29
		for i: int in range(6):
			for j: int in range(3):
				_box(rack,Vector3((i-2.5)*.492,.071,(j-1)*.686),Vector3(.463,.027,.65),
					Color("#28445e").lightened(float((i+j)%3)*.047))

func _build_camp(site: Vector3, access: PackedVector3Array) -> void:
	var reception := Node3D.new()
	reception.name = "WhiteSandCamp"
	reception.position = _ground(Vector2(site.x-5.5,site.z-2.9))
	reception.rotation.y = PI
	add_child(reception)
	var green := Color("#4c665f")
	for x: float in [-2.7,2.7]:
		for z: float in [-1.42,1.42]:
			_box(reception,Vector3(x,1.34,z),Vector3(.19,2.68,.19),TIMBER)
	_box(reception,Vector3(0,.49,.68),Vector3(5.2,.97,.33),green)
	_box(reception,Vector3(0,.99,.76),Vector3(5.32,.16,.73),TIMBER)
	_box(reception,Vector3(0,1.07,1.47),Vector3(3.9,.65,.13),green)
	_label(reception,Vector3(0,1.08,1.549),0.0,"白沙露营地",.009)
	_box(reception,Vector3(0,2.74,0),Vector3(6.05,.17,3.71),green).rotation.x = -.11
	_collider(reception,Vector3(0,.50,.68),Vector3(5.2,1.0,.44))
	register_night_lamp(_lamp(reception,Vector3(0,2.2,1.38),Color("#ffd99f"),1.7,12.0,false))
	_tent(Vector2(site.x+3.0,site.z+.7),PI-.21,Color("#c2a37a"))
	_tent(Vector2(site.x+9.0,site.z+4.3),PI+.34,Color("#507c79"))
	_tent(Vector2(site.x-1.8,site.z+6.5),PI-.52,Color("#b1835f"))
	var patio := _ground(Vector2(site.x+3.8,site.z-5.5))
	for direction: float in [-1.0,1.0]:
		_box(self,patio+Vector3(0,.43,direction*.82),Vector3(2.62,.14,.46),TIMBER)
		for x: float in [-.91,.91]:
			_box(self,patio+Vector3(x,.20,direction*.82),Vector3(.10,.4,.39),green)
	_box(self,patio+Vector3.UP*.77,Vector3(2.58,.13,.97),TIMBER)
	for x: float in [-.91,.91]:
		_box(self,patio+Vector3(x,.39,0),Vector3(.10,.78,.72),green)
	_box(self,patio+Vector3(.61,.96,0),Vector3(.19,.26,.19),Color("#d3bd91"))
	_camp_lantern = _lamp(self,patio+Vector3(.61,1.13,0),Color("#ffbb79"),1.42,9.0,false)
	register_night_lamp(_camp_lantern)
	var meet := _road_frame(access,access.size()-1)
	for offset: float in [-4.8,4.8]:
		var at := meet*Vector3(offset,0,-4.75)
		var foot := _ground(Vector2(at.x,at.z))
		_post(self,foot+Vector3.UP*.38,.15,.15,.76,TIMBER)
		_post(self,foot+Vector3.UP*.65,.154,.154,.095,CREAM)

func _tent(at: Vector2, yaw: float, canvas: Color) -> void:
	var tent := Node3D.new()
	tent.position = _ground(at)
	tent.rotation.y = yaw
	add_child(tent)
	_box(tent,Vector3(0,.085,0),Vector3(3.11,.17,4.19),TIMBER)
	var incline := Vector2(1.60,2.15)
	for side: float in [-1.0,1.0]:
		var fabric := _box(tent,Vector3(side*.80,1.23,0),Vector3(incline.length(),.055,4.24),canvas)
		fabric.rotation.z = -side*incline.angle()
	_box(tent,Vector3(0,2.32,0),Vector3(.09,.074,4.36),canvas.darkened(.19))
	var ends := SurfaceTool.new()
	ends.begin(Mesh.PRIMITIVE_TRIANGLES)
	for z: float in [-2.07,2.07]:
		for point: Vector3 in [Vector3(-1.56,.18,z),Vector3(0,2.31,z),Vector3(1.56,.18,z)]:
			ends.add_vertex(point)
	ends.generate_normals()
	var end_panels := _mesh(tent,ends.commit(),Vector3.ZERO,canvas.darkened(.22))
	var cloth := end_panels.material_override.duplicate() as StandardMaterial3D
	cloth.cull_mode = BaseMaterial3D.CULL_DISABLED
	end_panels.material_override = cloth
	_box(tent,Vector3(0,.72,2.085),Vector3(.90,1.07,.034),Color("#3f4745"))
	_box(tent,Vector3(0,.72,2.109),Vector3(.036,1.08,.023),canvas.lightened(.18))
	for side: float in [-1.0,1.0]:
		for end: float in [-1.0,1.0]:
			var peg := tent.to_global(Vector3(side*2.48,0,end*2.26))
			peg.y = _world.height_at(peg.x,peg.z)+.06
			var eyelet := tent.to_global(Vector3(side*.75,1.32,end*2.11))
			_member(eyelet,peg,.018,Color("#a89b83"))

func _road_frame(points: PackedVector3Array,index: int) -> Transform3D:
	var delta := points[mini(points.size()-1,index+1)]-points[maxi(0,index-1)]
	var at := points[index]
	return Transform3D(Basis.looking_at(delta.slide(Vector3.UP).normalized()),_ground(Vector2(at.x,at.z)))

func _panel(surface: SurfaceTool,a: Vector3,b: Vector3,c: Vector3,d: Vector3) -> void:
	for point: Vector3 in [a,b,c,b,d,c]:
		surface.add_vertex(point)

func _lamp(parent: Node3D, at: Vector3, color: Color, energy: float, radius: float, lit := true) -> OmniLight3D:
	var lamp := OmniLight3D.new()
	lamp.position = at
	lamp.light_color = color
	lamp.light_energy = energy
	lamp.omni_range = radius
	lamp.visible = lit
	parent.add_child(lamp)
	return lamp

func _landmark_planting(mainland: Node3D) -> void:
	var rocks: Array[Transform3D] = []
	var shrubs: Array[Transform3D] = []
	var trees: Array[Transform3D] = []
	var rng := RandomNumberGenerator.new()
	rng.seed = 2119
	for index: int in range(1,mainland.gallery.size()-1,3):
		var frame := _road_frame(mainland.gallery,index)
		for side: float in [-1.0,1.0]:
			var point := frame*Vector3(side*rng.randf_range(10.0,18.0),0,rng.randf_range(-2.0,2.0))
			var foot := _ground(Vector2(point.x,point.z))
			var size := rng.randf_range(1.2,2.1)
			var pose := Transform3D(Basis(Vector3.UP,rng.randf_range(0,TAU)).scaled(Vector3.ONE*size),foot)
			if side > 0.0 and index%2 == 1:
				rocks.append(pose)
			else:
				trees.append(pose)
	for index: int in range(55):
		var site: Vector3 = mainland.camp_site if index < 36 else mainland.observatory_site
		var angle := rng.randf_range(0,TAU)
		var radius := rng.randf_range(11.0,43.0)
		var foot := _ground(Vector2(site.x+cos(angle)*radius,site.z+sin(angle)*radius))
		if foot.y < 3.5 or _world.route_distance(foot,mainland.camp_road) < 6.2 or \
				_world.route_distance(foot,mainland.observatory_road) < 7.0 or \
				_world.route_distance(foot,mainland.stops[6].access) < 4.2 or \
				_world.route_distance(foot,mainland.stops[5].access) < 4.2:
			continue
		var size := rng.randf_range(.7,1.6)
		shrubs.append(Transform3D(Basis(Vector3.UP,angle).scaled(Vector3.ONE*size),foot))
	_instances(ROCK,rocks,380.0)
	_instances(TREE,trees,435.0)
	_instances(BUSH,shrubs,145.0,true)

func _build_south_bay(view_bay: Vector3) -> void:
	_window_glass.albedo_color = Color("#465a64")
	_window_glass.roughness = .43
	_window_glass.emission_enabled = true
	_window_glass.emission = Color("#ffe2ab")
	_window_glass.emission_energy_multiplier = 0.0
	_box(self,Vector3(1553,1.35,545),Vector3(5.8,.34,24.0),TIMBER)
	_box(self,Vector3(1559.8,1.35,556.8),Vector3(19.2,.34,5.4),TIMBER)
	for z: float in [534.0,541.0,548.0,555.0]:
		for x: float in [1550.6,1555.4]:
			_post(self,Vector3(x,-.5,z),.28,.24,4.0,DEEP_GREEN)
	for x: float in [1559.0,1564.0,1568.5]:
		_post(self,Vector3(x,-.5,555),.28,.24,4.0,DEEP_GREEN)
		_post(self,Vector3(x,-.5,559),.28,.24,4.0,DEEP_GREEN)
	for index: int in range(24):
		_box(self,Vector3(1553,1.53,533.5+index),Vector3(5.75,.023,.033),Color("#564940"))
	var beacon_foot := Vector3(1568,1.53,556.7)
	_post(self,beacon_foot+Vector3.UP*1.2,.49,.31,2.4,CLAY)
	_post(self,beacon_foot+Vector3.UP*2.42,.35,.32,.2,CREAM)
	_beacon_glass.albedo_color = Color("#ef7859")
	_beacon_glass.emission = Color("#ff7759")
	_beacon_glass.emission_enabled = true
	_beacon_glass.emission_energy_multiplier = 0.0
	_post(self,beacon_foot+Vector3.UP*2.58,.26,.23,.19,CLAY).material_override = _beacon_glass
	_build_fishing_boat()
	_build_pier_landing()

	for frontage: Vector2 in [Vector2(1486,1510),Vector2(1538,1625)]:
		var walkway := PackedVector3Array()
		for x: int in range(int(frontage.x),int(frontage.y)+1):
			walkway.append(_ground(Vector2(x,494.1)))
		_world.City.road(_world,walkway,3.6,"port_concrete",.058,4)
	_cottage(Vector2(1487,481.8),10.6,7.6,Color("#c3b48c"),CLAY,"")
	_cottage(Vector2(1503,483.5),11.4,7.9,Color("#8baca2"),INDUSTRIAL_BLUE,"船具修理")
	_cottage(Vector2(1541,479.6),18.6,9.8,Color("#e1c9a1"),Color("#325f64"),"南湾鱼市")
	_cottage(Vector2(1564,484.3),12.2,8.7,Color("#cbc5aa"),CLAY,"")
	_cottage(Vector2(1581,485.3),10.3,7.8,Color("#a8b1a0"),INDUSTRIAL_BLUE,"南湾食堂")
	_cottage(Vector2(1597,485.1),11.4,8.0,Color("#b48972"),Color("#5c5c57"),"")
	_cottage(Vector2(1613,483.7),11.8,7.8,Color("#c7bb9e"),Color("#6e4e42"),"")
	_market_stall(Vector2(1536.6,489.7),Color("#32686e"),"鲜鱼")
	_market_stall(Vector2(1544.1,490.3),Color("#a95740"),"海产")
	var board := _ground(Vector2(1530.1,495.4))
	_box(self,board+Vector3.UP*1.2,Vector3(.11,2.4,.11),DEEP_GREEN)
	_box(self,board+Vector3.UP*2.38,Vector3(3.28,.74,.12),DEEP_GREEN)
	_label(self,board+Vector3(0,2.39,.079),0.0,"← 鱼市收货",.008)
	for x: float in [1497.0,1548.0,1576.0,1608.0]:
		var base := _ground(Vector2(x,493))
		_post(self,base+Vector3.UP*2.2,.075,.043,4.4,DEEP_GREEN)
		_box(self,base+Vector3(0,4.39,.30),Vector3(.16,.16,.76),DEEP_GREEN)
		_box(self,base+Vector3(0,4.31,.67),Vector3(.37,.13,.36),CREAM).material_override = _window_glass
		var lamp := OmniLight3D.new()
		lamp.position = base+Vector3(0,4.25,.69)
		lamp.light_color = Color("#ffc993")
		lamp.light_energy = 1.25
		lamp.omni_range = 13.0
		lamp.hide()
		register_night_lamp(lamp)
		add_child(lamp)
	for index: int in range(8):
		var x := view_bay.x-11.0+index*3.6
		var base := _ground(Vector2(x,view_bay.z+5.8))
		_post(self,base+Vector3.UP*.44,.12,.11,.88,TIMBER)
		_collider(self,base+Vector3.UP*.44,Vector3(.25,.88,.25))
	for x: float in [1541.0,1587.0]:
		var at := _ground(Vector2(x,518))
		_box(self,at+Vector3.UP*.43,Vector3(2.6,.16,.57),TIMBER)
		for side: float in [-1.0,1.0]:
			_box(self,at+Vector3(side*.9,.225,0),Vector3(.13,.45,.42),INDUSTRIAL_BLUE)

func _market_stall(at: Vector2, canvas: Color, title: String) -> void:
	var stall := Node3D.new()
	stall.position = _ground(at)+Vector3.UP*.08
	add_child(stall)
	for x: float in [-2.65,2.65]:
		for z: float in [-1.34,1.34]:
			_box(stall,Vector3(x,1.35,z),Vector3(.11,2.75,.11),DEEP_GREEN)
	for stripe: int in range(9):
		var panel := _box(stall,Vector3((stripe-4)*.62,2.78,0),Vector3(.62,.10,2.99),
			canvas if stripe % 2 == 0 else CREAM)
		panel.rotation.x = .095
		_box(stall,Vector3((stripe-4)*.62,2.55,1.49),Vector3(.62,.20,.08),canvas)
	_box(stall,Vector3(0,2.45,1.44),Vector3(1.65,.34,.11),DEEP_GREEN)
	_label(stall,Vector3(0,2.44,1.505),0.0,title,.007)
	_box(stall,Vector3(0,.46,.56),Vector3(4.75,.88,.85),canvas.darkened(.34))
	_box(stall,Vector3(0,.94,.56),Vector3(4.88,.13,.95),TIMBER)
	for x: float in [-1.6,-.8,0.0,.8,1.6]:
		_fish_crate(stall,Vector3(x,1.02,.54),CREAM if x < 0.0 else INDUSTRIAL_BLUE)
	_fish_crate(stall,Vector3(-1.79,.04,-.68),CLAY)
	_fish_crate(stall,Vector3(-1.71,.246,-.67),CLAY)

func _fish_crate(parent: Node3D, at: Vector3, paint: Color) -> void:
	_box(parent,at+Vector3.UP*.035,Vector3(.66,.07,.48),paint.darkened(.15))
	for side: float in [-1.0,1.0]:
		_box(parent,at+Vector3(side*.31,.133,0),Vector3(.047,.14,.49),paint)
		_box(parent,at+Vector3(0,.133,side*.22),Vector3(.65,.14,.046),paint)

func _build_pier_landing() -> void:
	var top := _ground(Vector2(1553.0,522.2))+Vector3.UP*.16
	var foot := Vector3(1553.0,1.55,533.3)
	for index: int in range(24):
		var tread := top.lerp(foot,(index+.5)/24.0)
		_box(self,tread-Vector3.UP*.11,Vector3(2.25,.22,.49),TIMBER)
	for side: float in [-1.0,1.0]:
		var edge := Vector3.RIGHT*side*1.04
		for t: float in [0.0,.25,.5,.75,1.0]:
			var point := top.lerp(foot,t)+edge
			_box(self,point+Vector3.UP*.5,Vector3(.095,1.04,.095),DEEP_GREEN)
		_member(top+edge+Vector3.UP,foot+edge+Vector3.UP,.09,DEEP_GREEN)
	for x: float in [1557.5,1558.33,1559.16]:
		_fish_crate(self,Vector3(x,1.53,557.4),CLAY)
	_fish_crate(self,Vector3(1557.53,1.736,557.42),INDUSTRIAL_BLUE)
	for x: float in [1556.7,1562.3,1567.0]:
		_post(self,Vector3(x,1.7,559.13),.19,.19,.36,DEEP_GREEN)
		var bumper := _post(self,Vector3(x,1.34,559.5),.38,.38,.23,Color("#343c3d"))
		bumper.rotation.x = PI*.5

func _cottage(at: Vector2, width: float, depth: float, wall: Color, roof: Color, shop: String, yaw := 0.0) -> void:
	var house := Node3D.new()
	house.position = _ground(at)
	house.rotation.y = yaw
	add_child(house)
	var front := depth*.5
	var store := not shop.is_empty()
	var wall_height := 4.05 if store else 4.6
	_box(house,Vector3(0,-.17,0),Vector3(width+.22,.94,depth+.30),CONCRETE)
	_box(house,Vector3(0,wall_height*.5,0),Vector3(width,wall_height,depth),wall)
	_box(house,Vector3(0,.31,front+.024),Vector3(width,.34,.049),Color("#88887b"))
	var rise := 1.5
	var slope := atan2(rise,front)
	var canopy_span := Vector2(front+.32,rise+.12).length()
	for side: float in [-1.0,1.0]:
		var eave := _box(house,Vector3(0,wall_height+rise*.49,side*(front+.32)*.5),
			Vector3(width+.75,.16,canopy_span),roof)
		eave.rotation.x = side*slope
		for index: int in range(ceili(width/.81)):
			var x := -width*.5+index*.81
			var rib := _box(house,Vector3(x,wall_height+rise*.49+.10,side*(front+.32)*.5),
				Vector3(.036,.036,canopy_span),roof.darkened(.16))
			rib.rotation.x = side*slope
		var gable := SurfaceTool.new()
		gable.begin(Mesh.PRIMITIVE_TRIANGLES)
		var end := side*width*.5
		var vertices := [Vector3(end,wall_height,front),Vector3(end,wall_height,-front),
			Vector3(end,wall_height+rise,0)]
		for vertex: int in ([0,1,2] if side < 0.0 else [1,0,2]):
			gable.add_vertex(vertices[vertex])
		gable.generate_normals()
		var mesh := MeshInstance3D.new()
		mesh.mesh = gable.commit()
		mesh.material_override = _materials[wall]
		house.add_child(mesh)
	_box(house,Vector3(0,wall_height+rise+.075,0),Vector3(width+.78,.12,.22),roof)
	_box(house,Vector3(0,1.15,front+.085),Vector3(1.36,2.3,.16),Color("#3c4c4d"))
	for side: float in [-1.0,1.0]:
		var x := side*width*.27
		var y := 1.65 if store else 2.8
		var opening := 2.78 if store else 1.49
		_box(house,Vector3(x,y,front+.061),Vector3(opening+.16,1.44,.105),CREAM)
		_box(house,Vector3(x,y,front+.122),Vector3(opening,1.24,.04),INDUSTRIAL_BLUE).material_override = _window_glass
		_box(house,Vector3(x,y,front+.152),Vector3(.073,1.25,.06),CREAM)
		_box(house,Vector3(x,y,front+.153),Vector3(opening,.066,.05),CREAM)
		_box(house,Vector3(x,y-.74,front+.16),Vector3(opening+.35,.12,.28),roof)
		if not store:
			for shutter: float in [-1.0,1.0]:
				_box(house,Vector3(x+shutter*(opening*.5+.31),y,front+.091),
					Vector3(.45,1.31,.09),roof)
	if store:
		var awning := _box(house,Vector3(0,2.76,front+.74),Vector3(width*.88,.16,1.62),roof)
		awning.rotation.x = .14
		for index: int in range(11):
			_box(house,Vector3(width*.8*(index/10.0-.5),2.59,front+1.56),
				Vector3(width*.073,.21,.09),CREAM if index%2 == 0 else roof)
		_box(house,Vector3(0,3.37,front+.12),Vector3(width*.55,.70,.16),DEEP_GREEN)
		_label(house,Vector3(0,3.37,front+.213),0.0,shop,.0105)
		_box(house,Vector3(0,.115,front+.47),Vector3(width*.77,.23,.98),CONCRETE)
		for side: float in [-1.0,1.0]:
			_box(house,Vector3(side*(width*.5-1.2),.41,front+.94),Vector3(1.15,.59,.78),TIMBER)
	_collider(house,Vector3(0,wall_height*.5,0),Vector3(width,wall_height+.1,depth))

func _build_wind_farm(bay: Vector3) -> void:
	for index: int in range(3):
		var at: Vector2 = [Vector2(1227,153),Vector2(1346,181),Vector2(1399,269)][index]
		var tower := Node3D.new()
		tower.position = _ground(at)
		tower.rotation.y = .53+index*.12
		add_child(tower)
		var height := 39.0+index*2.0
		_post(tower,Vector3(0,-.6,0),3.25,3.0,3.2,CONCRETE)
		_post(tower,Vector3.UP*(height*.5-1.0),1.56,.83,height+1.8,CREAM)
		_box(tower,Vector3(0,height,-.2),Vector3(2.32,1.51,4.3),CREAM)
		_collider(tower,Vector3.UP*2.8,Vector3(3.1,6.0,3.1))
		var rotor := Node3D.new()
		rotor.position = Vector3(0,height,2.20)
		tower.add_child(rotor)
		_rotors.append(rotor)
		var hub := _post(rotor,Vector3(0,0,.30),.98,.60,1.06,CREAM)
		hub.rotation.x = PI*.5
		for angle: float in [0.0,TAU/3.0,TAU*2.0/3.0]:
			var blade := Node3D.new()
			blade.rotation.z = angle
			rotor.add_child(blade)
			_post(blade,Vector3(0,2.85,.13),.34,.55,4.0,CREAM)
			_post(blade,Vector3(.07,10.4,.13),.72,.39,12.0,CREAM).scale.z = .38
			_post(blade,Vector3(.07,17.65,.13),.39,.14,2.5,CLAY).scale.z = .38
			_post(blade,Vector3(.07,19.75,.13),.14,.05,1.7,CREAM).scale.z = .38
	var station := _ground(Vector2(bay.x+8.4,bay.z+3.5))
	_box(self,station+Vector3.UP*1.4,Vector3(5.4,2.83,4.45),Color("#89938e"))
	_box(self,station+Vector3.UP*2.87,Vector3(5.75,.20,4.8),DEEP_GREEN)
	_box(self,station+Vector3(-2.76,1.2,.5),Vector3(.14,2.32,1.35),INDUSTRIAL_BLUE)
	_label(self,station+Vector3(-2.83,2.22,0),-PI*.5,"盐松风电",.008)
	_collider(self,station+Vector3.UP*1.4,Vector3(5.4,2.8,4.45))

func _build_fishing_boat() -> void:
	_fishing_boat = Node3D.new()
	add_child(_fishing_boat)
	var nose := _post(_fishing_boat,Vector3(0,.35,-2.6),1.31,.10,3.7,CLAY)
	nose.rotation.x = -PI*.5
	nose.scale.z = .61
	_box(_fishing_boat,Vector3(0,.38,.82),Vector3(2.54,1.13,4.1),CLAY)
	_box(_fishing_boat,Vector3(0,.97,.36),Vector3(2.49,.18,4.99),TIMBER)
	_box(_fishing_boat,Vector3(0,1.57,.63),Vector3(1.79,1.26,1.98),CREAM)
	_box(_fishing_boat,Vector3(0,2.23,.63),Vector3(2.16,.13,2.19),INDUSTRIAL_BLUE)
	_box(_fishing_boat,Vector3(0,1.83,-.385),Vector3(1.49,.47,.06),INDUSTRIAL_BLUE)
	_post(_fishing_boat,Vector3(.52,2.94,.74),.05,.035,1.63,CREAM)
	for side: float in [-1.0,1.0]:
		_box(_fishing_boat,Vector3(side*1.28,.84,.57),Vector3(.076,.22,4.44),CREAM)
		_box(_fishing_boat,Vector3(side*.92,1.82,.49),Vector3(.045,.43,1.28),INDUSTRIAL_BLUE)

func _post(parent: Node3D, at: Vector3, bottom: float, top: float, length: float, paint: Color) -> MeshInstance3D:
	var column := CylinderMesh.new()
	column.bottom_radius = bottom
	column.top_radius = top
	column.height = length
	column.radial_segments = 16
	column.rings = 1
	return _mesh(parent,column,at,paint)

func _build_ferry(bay: Vector3, apron: Rect2) -> void:
	_ferry_apron(apron)
	_warehouse(Vector2(bay.x-23.0,bay.z-10.0),Vector3(16,5.45,24),INDUSTRIAL_BLUE,"东岸渡口")
	_warehouse(Vector2(1064,-241),Vector3(18,6.4,25),CLAY,"海峡货运")
	for index: int in range(8):
		var point := Vector2(1070.0+(index%3)*4.1,-207.0+(index/3)*10.0)
		_cargo_box(point, [INDUSTRIAL_BLUE,CLAY,DEEP_GREEN][index%3], index in [1,5])
	# A small wharf and a traveling crane give the ferry district a readable silhouette.
	var wharf := Vector3(992,4.2,-236)
	_box(self,wharf,Vector3(42,.6,13.0),CONCRETE)
	for x: float in [974.0,984.0,994.0,1004.0]:
		for z: float in [-240.9,-231.1]:
			_box(self,Vector3(x,.6,z),Vector3(1.15,7.2,1.15),INDUSTRIAL_BLUE)
	for x: float in [978.0,987.0,996.0,1005.0]:
		_box(self,Vector3(x,4.75,-242.1),Vector3(.29,.65,.33),DEEP_GREEN)
	var crane := Vector3(996,4.5,-235.7)
	for side: float in [-1.0,1.0]:
		var base := crane+Vector3(side*3.0,0,0)
		_member(base+Vector3(0,0,-3.8),base+Vector3(0,14.5,-2.35),.5,CLAY)
		_member(base+Vector3(0,0,3.8),base+Vector3(0,14.5,2.35),.5,CLAY)
		_box(self,base+Vector3(0,7.05,0),Vector3(.42,.45,6.4),CLAY)
	_box(self,crane+Vector3(-4.8,15.0,0),Vector3(18,1.06,1.24),CLAY)
	_box(self,crane+Vector3(-10.9,8.85,0),Vector3(.06,11.2,.07),INDUSTRIAL_BLUE)
	_box(self,crane+Vector3(-10.9,3.33,0),Vector3(.92,.45,.69),CLAY)
	_small_ferry(Vector3(982,0,-250))
	for x: float in [1050.0,1113.0]:
		for z: float in [-249.0,-198.0]:
			var base := _ground(Vector2(x,z))
			_box(self,base+Vector3.UP*.24,Vector3(.57,.48,.57),CONCRETE)
			_box(self,base+Vector3.UP*3.6,Vector3(.15,7.2,.15),INDUSTRIAL_BLUE)
			_box(self,base+Vector3.UP*7.06,Vector3(1.34,.16,.32),INDUSTRIAL_BLUE)
			for offset: float in [-.52,.52]:
				_box(self,base+Vector3(offset,7.03,0),Vector3(.34,.16,.53),CREAM)

func _ferry_apron(apron: Rect2) -> void:
	var concrete: StandardMaterial3D = _world.mats.asphalt.duplicate()
	concrete.albedo_color = Color("#a29b8a")
	concrete.normal_scale = .22
	_world.mats["port_concrete"] = concrete
	var yard := PackedVector3Array()
	for x: int in range(int(apron.position.x),int(apron.end.x)+1,2):
		yard.append(_ground(Vector2(x,apron.get_center().y)))
	_world.City.road(_world,yard,apron.size.y,"port_concrete",.084,20)
	for x: float in [1079.0,1082.2,1085.4,1088.6,1091.8]:
		var marking := PackedVector3Array()
		for z: int in range(-250,-243):
			marking.append(_ground(Vector2(x,z)))
		_world.City.road(_world,marking,.14,"white",.111)

func _warehouse(point: Vector2, size: Vector3, paint: Color, title: String) -> void:
	var warehouse := Node3D.new()
	warehouse.position = _ground(point)
	add_child(warehouse)
	_box(warehouse,Vector3(0,(size.y-.65)*.5-.65,0),
		Vector3(size.x,size.y+.65,size.z),paint)
	_box(warehouse,Vector3(0,size.y-.65,0),Vector3(size.x+.35,.46,size.z+.65),INDUSTRIAL_BLUE)
	for side: float in [-1.0,1.0]:
		var roof := _box(warehouse,Vector3(side*size.x*.25,size.y-.15,0),
			Vector3(size.x*.53,.19,size.z+.85),INDUSTRIAL_BLUE)
		roof.rotation.z = -side*.112
	var facade := size.x*.5
	for z: float in [-size.z*.275,size.z*.275]:
		_box(warehouse,Vector3(facade+.025,1.37,z),Vector3(.10,2.94,4.5),INDUSTRIAL_BLUE)
		for i: int in range(9):
			_box(warehouse,Vector3(facade+.09,.22+i*.291,z),Vector3(.035,.07,4.26),CONCRETE)
	for z: float in [-size.z*.41,0.0,size.z*.41]:
		_box(warehouse,Vector3(facade+.092,size.y-.99,z),Vector3(.075,.29,1.35),CREAM)
	_box(warehouse,Vector3(facade+.10,size.y-1.54,0),Vector3(.14,1.08,5.92),DEEP_GREEN)
	_label(warehouse,Vector3(facade+.185,size.y-1.49,0),PI*.5,title,.009)
	_collider(warehouse,Vector3(0,(size.y-.65)*.5-.65,0),
		Vector3(size.x,size.y+.65,size.z))

func _cargo_box(point: Vector2, paint: Color, stacked: bool) -> void:
	var pile := Node3D.new()
	pile.position = _ground(point)
	add_child(pile)
	for level: int in range(2 if stacked else 1):
		var y := 1.16+level*2.27
		_box(pile,Vector3(0,y,0),Vector3(2.53,2.32,6.26),paint)
		for side: float in [-1.0,1.0]:
			_box(pile,Vector3(0,y+side*1.13,0),Vector3(2.60,.11,6.34),INDUSTRIAL_BLUE)
			_box(pile,Vector3(side*.59,y,3.16),Vector3(.038,2.12,.058),CREAM)
	_collider(pile,Vector3(0,2.27 if stacked else 1.16,0),Vector3(2.53,4.54 if stacked else 2.32,6.26))

func _small_ferry(at: Vector3) -> void:
	var hull := Node3D.new()
	hull.position = at
	add_child(hull)
	_box(hull,Vector3(0,.79,0),Vector3(6.9,2.30,22.9),INDUSTRIAL_BLUE)
	_box(hull,Vector3(0,1.96,0),Vector3(6.72,.46,22.55),CREAM)
	_box(hull,Vector3(0,3.02,1.4),Vector3(5.6,2.18,12.5),CREAM)
	_box(hull,Vector3(0,4.21,1.4),Vector3(6.15,.34,13.05),DEEP_GREEN)
	_box(hull,Vector3(0,5.12,-.93),Vector3(3.55,1.43,4.5),CREAM)
	_box(hull,Vector3(0,5.24,-3.2),Vector3(3.30,.83,.14),INDUSTRIAL_BLUE)
	_box(hull,Vector3(0,6.82,-.60),Vector3(.19,2.19,.22),CREAM)
	for side: float in [-1.0,1.0]:
		for i: int in range(6):
			_box(hull,Vector3(side*2.81,3.29,-3.28+i*1.78),Vector3(.065,.66,1.24),INDUSTRIAL_BLUE)

func _build_overlook(bay: Vector3) -> void:
	var center := _ground(Vector2(bay.x-12.0,bay.z-1.6))
	var hut := Node3D.new()
	hut.position = center
	add_child(hut)
	_box(hut,Vector3(0,.16,0),Vector3(5.65,.35,4.9),CONCRETE)
	_box(hut,Vector3(0,1.36,1.55),Vector3(5.15,2.61,.29),TIMBER)
	for x: float in [-2.37,2.37]:
		for z: float in [-1.73,1.52]:
			_box(hut,Vector3(x,1.50,z),Vector3(.21,2.8,.21),TIMBER)
	var roof := _box(hut,Vector3(0,2.88,0),Vector3(5.91,.23,4.65),DEEP_GREEN)
	roof.rotation.x = .10
	_box(hut,Vector3(0,.72,.6),Vector3(3.76,.15,.75),TIMBER)
	_box(hut,Vector3(0,.43,.6),Vector3(3.5,.52,.59),CONCRETE)
	_label(hut,Vector3(2.63,2.24,0),PI*.5,"山脊观景台",.008)
	_collider(hut,Vector3(0,1.26,0),Vector3(5.7,2.52,4.9))
	for side: float in [-1.0,1.0]:
		var seat := _ground(Vector2(center.x-2.9,center.z+side*6.1))
		_box(self,seat+Vector3.UP*.51,Vector3(.56,.18,2.6),TIMBER)
		_box(self,seat+Vector3.UP*.23,Vector3(.43,.46,2.1),CONCRETE)
		var marker := _ground(Vector2(center.x-6.4,center.z+side*5.0))
		_box(self,marker+Vector3.UP*.56,Vector3(.45,1.12,.49),CONCRETE)

func _scatter(road: PackedVector3Array, overlook: Vector3,
		village: PackedVector3Array, trail: PackedVector3Array) -> void:
	var trees: Array[Transform3D] = []
	var rocks: Array[Transform3D] = []
	var shrubs: Array[Transform3D] = []
	var rng := RandomNumberGenerator.new()
	rng.seed = 1767
	for index: int in range(180):
		var point := Vector2(rng.randf_range(1082,2035),rng.randf_range(-545,514))
		if point.x < 1190.0 and point.y > -297.0 and point.y < -101.0:
			continue
		var place := _ground(point)
		if not _world.mainland.north.region(place).is_empty():
			continue
		if place.y < 8.0 or _world.route_distance(place,road) < 18.0 or \
				_world.route_distance(place,village) < 26.0 or _world.route_distance(place,trail) < 9.0:
			continue
		var size := rng.randf_range(.64,1.36)
		var pose := Transform3D(Basis(Vector3.UP,rng.randf_range(0,TAU)).scaled(Vector3.ONE*size),place)
		if index%4 == 0:
			rocks.append(pose.scaled_local(Vector3.ONE*1.8))
		else:
			trees.append(pose)
	# Keep the ridge stop's view open and plant groves along the approach bends.
	for index: int in range(120,road.size()-100,7):
		var center := road[index]
		if absf(sin(index*.051)) < .5:
			continue
		var tangent := (road[index+1]-road[index-1]).slide(Vector3.UP).normalized()
		var offset := tangent.cross(Vector3.UP)*rng.randf_range(10.0,30.0)*(-1 if index%2 == 0 else 1)
		var place := _ground(Vector2(center.x+offset.x,center.z+offset.z))
		if not _world.mainland.north.region(place).is_empty():
			continue
		if place.distance_to(overlook) < 25.0 or _world.route_distance(place,road) < 9.0:
			continue
		var size := rng.randf_range(.7,1.3)
		var pose := Transform3D(Basis(Vector3.UP,rng.randf_range(0,TAU)).scaled(Vector3.ONE*size),place)
		if index%3 == 0:
			rocks.append(pose.scaled_local(Vector3.ONE*1.4))
		else:
			trees.append(pose)
	for index: int in range(14,trail.size()-15,3):
		var forward := (trail[index+1]-trail[index-1]).slide(Vector3.UP).normalized()
		for side: float in [-1.0,1.0]:
			var offset := trail[index]+forward.cross(Vector3.UP)*side*rng.randf_range(7.5,14.0)
			var place := _ground(Vector2(offset.x,offset.z))
			var size := rng.randf_range(.5,1.15)
			shrubs.append(Transform3D(Basis(Vector3.UP,rng.randf_range(0,TAU)).scaled(Vector3.ONE*size),place))
	_instances(TREE,trees,520.0)
	_instances(ROCK,rocks,500.0)
	_instances(BUSH,shrubs,130.0,true)

func _instances(asset: PackedScene, transforms: Array[Transform3D], range_limit: float, single_variant := false) -> void:
	var source: Node3D = asset.instantiate()
	var cells := {}
	for pose: Transform3D in transforms:
		var cell := Vector2i(floori(pose.origin.x/128.0),floori(pose.origin.z/128.0))
		if not cells.has(cell):
			cells[cell] = []
		cells[cell].append(pose)
	var pieces := source.find_children("*","MeshInstance3D",true,false)
	if single_variant:
		pieces = pieces.slice(0,1)
	for piece: MeshInstance3D in pieces:
		var local := piece.transform
		var ancestor := piece.get_parent() as Node3D
		while ancestor != source:
			local = ancestor.transform*local
			ancestor = ancestor.get_parent() as Node3D
		if single_variant:
			var bounds := local*piece.get_aabb()
			local.origin -= Vector3(bounds.get_center().x,bounds.position.y,bounds.get_center().z)
		for cell: Vector2i in cells:
			var group: Array = cells[cell]
			var center := Vector3((cell.x+.5)*128,0,(cell.y+.5)*128)
			var batch := MultiMesh.new()
			batch.transform_format = MultiMesh.TRANSFORM_3D
			batch.mesh = piece.mesh
			batch.instance_count = group.size()
			for index: int in range(group.size()):
				var pose: Transform3D = group[index]*local
				pose.origin -= center
				batch.set_instance_transform(index,pose)
			var instance := MultiMeshInstance3D.new()
			instance.multimesh = batch
			instance.position = center
			instance.visibility_range_end = range_limit
			instance.visibility_range_end_margin = 32.0
			add_child(instance)
	source.free()

func _ground(point: Vector2) -> Vector3:
	return Vector3(point.x,_world.height_at(point.x,point.y),point.y)

func _label(parent: Node3D, at: Vector3, yaw: float, text: String, pixel_size: float) -> void:
	var label := Label3D.new()
	label.font = _font
	label.font_size = 52
	label.outline_size = 5
	label.text = text
	label.pixel_size = pixel_size
	label.position = at
	label.rotation.y = yaw
	label.modulate = CREAM
	label.visibility_range_end = 220.0
	parent.add_child(label)

func _member(from: Vector3, to: Vector3, thickness: float, paint: Color) -> void:
	var mesh := _box(self,(from+to)*.5,Vector3(thickness,thickness,from.distance_to(to)),paint)
	mesh.basis = Basis.looking_at((to-from).normalized())

func _box(parent: Node3D, at: Vector3, size: Vector3, paint: Color) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	return _mesh(parent,mesh,at,paint)

func _mesh(parent: Node3D, mesh: Mesh, at: Vector3, paint: Color) -> MeshInstance3D:
	if not _materials.has(paint):
		var material := StandardMaterial3D.new()
		material.albedo_color = paint
		material.roughness = .84
		_materials[paint] = material
	var object := MeshInstance3D.new()
	object.mesh = mesh
	object.material_override = _materials[paint]
	object.position = at
	parent.add_child(object)
	return object

func _collider(parent: Node3D, center: Vector3, size: Vector3) -> void:
	var object := StaticBody3D.new()
	object.add_to_group("large_building")
	var shape := BoxShape3D.new()
	shape.size = size
	var collision := CollisionShape3D.new()
	collision.shape = shape
	collision.position = center
	object.add_child(collision)
	parent.add_child(object)
