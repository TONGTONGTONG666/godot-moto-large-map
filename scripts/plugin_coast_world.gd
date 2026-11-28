extends Node3D
const TireDynamics = preload("res://scripts/ride_dynamics.gd")
const Layout = preload("res://scripts/coast_layout.gd")
const Obstacle = preload("res://scripts/roadside_obstacle.gd")
const City = preload("res://scripts/coastal_city.gd")
const Landmarks = preload("res://scripts/coast_landmarks.gd")
const WorldLife = preload("res://scripts/world_life_vignettes.gd")
const TownTraffic = preload("res://scripts/coast_traffic.gd")
const TownRoutes = preload("res://scripts/town_routes.gd")
const Mainland = preload("res://scripts/mainland_coast.gd")
const TREE = preload("res://assets/environment/island_tree_ride.scn")
const SURFACE_CELL_METRES := 32.0
var routes: Array[Dictionary] = []
var pullouts: Array[Dictionary] = []
var trail_index: int
var terrain: Terrain3D
var highway: Node3D
var curve: Curve3D
var mats: Dictionary = {}
var batches: Dictionary = {}
var detailed_rail_segments: Dictionary = {}
var building: StaticBody3D
var lookout := AABB()
var lookout_frame := Transform3D.IDENTITY
var landmarks: Landmarks
var world_life: WorldLife
var town_traffic: TownTraffic
var town_lamps: Array[SpotLight3D] = []
var town_glazing: Array[ShaderMaterial] = []
var town_routes := TownRoutes.new()
var mainland: Mainland
var regional: Mainland.AmericanRoutes
var american: Mainland.AmericanRoutes:
	get:
		return regional
var _sun: DirectionalLight3D
var _lighting_settings: Environment
var _sea_material: ShaderMaterial
var _night_level := -1.0
var _surface_cells: Dictionary = {}

func _ready() -> void:
	_materials()
	_lighting()
	highway = load("res://assets/coast/coastal_highway.tscn").instantiate()
	terrain = highway.get_node("Terrain3D")
	terrain.collision_mode = 0
	add_child(highway)
	var road: RoadContainer = highway.get_node("RoadManager/CoastalRoad")
	road.setup_road_container()
	road.rebuild_segments(true)
	# Build full-map collision from the same heights used to draw the roads.
	town_routes.sculpt(terrain)
	terrain.collision_mode = 3
	curve = load("res://assets/coast/route.tres")
	var points := curve.get_baked_points()
	routes.append({"id":"island", "points":points,"width":8.1,"dirt":false,"closed":true})
	_road_details(points)
	_ocean()
	_scatter("coast_rocks_01",80,10.0,22.0,20.0,45.0)
	_scatter("boulder_01",150,3.0,9.0,16.0,36.0)
	_scatter("boulder_01",85,2.0,6.0,-30.0,-12.0)
	_scatter("wild_rooibos_bush",450,1.2,3.0,-48.0,-7.5)
	_scatter("wild_rooibos_bush",140,.7,1.5,9.0,18.0)
	_scatter("grass_bermuda_01",650,.7,1.5,-13.0,-5.5)
	_scatter("island_tree_01",28,5.0,8.0,-80.0,-24.0)
	# A concentrated, varied plant community on the opening coastal bend.
	_scatter("island_tree_01",8,4.5,7.2,-33.0,-14.0,true)
	_scatter("wild_rooibos_bush",155,1.0,2.5,-26.0,-7.5,true)
	_scatter("grass_bermuda_01",210,.55,1.15,-12.0,-5.8,true)
	_scatter("wild_rooibos_bush",65,.65,1.4,7.0,12.0,true)
	_near_trees()
	_cliff_section()
	_station()
	_lookout()
	if DisplayServer.get_name() != "headless":
		_create_world_life()
		world_life.add_lookout(global_transform * lookout_frame, Layout.road_height(-44.0) - .08)
	City.build(self)
	_trail()
	mainland = Mainland.new()
	add_child(mainland)
	mainland.setup(self)
	regional = mainland.regional
	landmarks = Landmarks.new()
	add_child(landmarks)
	landmarks.setup(self)
	_build_surface_index()
	mainland.scenery.build_east(self, mainland.east)
	if DisplayServer.get_name() != "headless":
		mainland.scenery.build_roadside(self, mainland)
	town_traffic = TownTraffic.new()
	add_child(town_traffic)
	town_traffic.setup(self)
	if world_life != null:
		var market := town_traffic.get_node("TownMarketSquare") as Node3D
		var moto_store := Transform3D(Basis.IDENTITY, Vector3(300, height_at(300, -120.25), -120.25))
		world_life.add_market(market, global_transform * moto_store)
		world_life.add_cruisers(height_at)
		_build_landmark_vignettes()
	if town_traffic.has_method("set_regional_network"):
		town_traffic.call("set_regional_network", regional.traffic_network())
	_flush_batches()

func _create_world_life() -> void:
	world_life = WorldLife.new()
	world_life.name = "WorldLifeVignettes"
	add_child(world_life)

func _build_landmark_vignettes() -> void:
	var scenery := mainland.scenery
	scenery._east.add_vignettes(world_life)
	scenery.get_node("InlandDistricts").add_vignette(world_life)
	scenery._north.add_vignettes(world_life)
	for stop: Dictionary in landmarks.stops:
		match String(stop.id):
			"south":
				var point: Vector3 = stop.bay.position
				var inland := (point - curve.get_closest_point(point)).slide(Vector3.UP).normalized()
				var lighthouse: Node3D = landmarks._lighthouse_lamp.get_parent()
				world_life.add_south_cape(lighthouse.global_transform, inland, height_at)
			"wind":
				world_life.add_wind_view(stop.bay.global_transform, height_at)
	world_life.add_distant_lights(self)
	world_life.set_night_level(maxf(_night_level, 0.0))

func height_at(x: float,z: float) -> float:
	if mainland != null:
		if mainland.on_deck(x,z):
			return mainland.deck_height(x)
		if mainland.contains_ground(x,z):
			return mainland.regional.deck_height(Vector2(x,z), mainland.height_at(x,z))
	if terrain != null:
		var h: float = terrain.data.get_surface_height(Vector3(x,0,z))
		if not is_nan(h): return h
	return Layout.height_at(x,z)

func surface_at(at: Vector3) -> String:
	if lookout.has_point(at+Vector3.UP*.5): return "铺装路面"
	if Mainland.FERRY_APRON.has_point(Vector2(at.x,at.z)): return "铺装路面"
	if Mainland.NorthCoast.QUAY_APRON.has_point(Vector2(at.x,at.z)): return "铺装路面"
	var position_2d := Vector2(at.x,at.z)
	if mainland.harbor_corridor.parking_contains(position_2d):
		return "咖啡馆停车区"
	var cell := Vector2i((position_2d/SURFACE_CELL_METRES).floor())
	if _surface_cells.has(cell):
		for strip: Dictionary in _surface_cells[cell]:
			var edges: PackedVector2Array = strip.edges
			var radius_squared: float = strip.radius_squared
			for index: int in range(0,edges.size(),2):
				var from := edges[index]
				var span := edges[index+1]-from
				var t := clampf((position_2d-from).dot(span)/maxf(span.length_squared(),.001),0.0,1.0)
				if position_2d.distance_squared_to(from+span*t) <= radius_squared:
					return strip.surface
	return "草地 / 越野"

func _build_surface_index() -> void:
	# Preserve road priority at junctions while checking only the local segments.
	for route: Dictionary in routes:
		var surface: String = route.get("surface","林间土路" if route.dirt else "铺装路面")
		_index_surface(route.points,route.width*.5+.4,surface)
	for pullout: Dictionary in pullouts:
		_index_surface(pullout.points,float(pullout.get("width",5.8))*.5,
			"林间土路" if pullout.dirt else "铺装路面")

func _index_surface(points: PackedVector3Array, radius: float, surface: String) -> void:
	var local_cells: Dictionary = {}
	var padding := Vector2.ONE*radius
	for index: int in range(1,points.size()):
		var from := Vector2(points[index-1].x,points[index-1].z)
		var to := Vector2(points[index].x,points[index].z)
		var first := Vector2i(((from.min(to)-padding)/SURFACE_CELL_METRES).floor())
		var last := Vector2i(((from.max(to)+padding)/SURFACE_CELL_METRES).floor())
		for x: int in range(first.x,last.x+1):
			for z: int in range(first.y,last.y+1):
				var cell := Vector2i(x,z)
				if not local_cells.has(cell):
					local_cells[cell] = PackedVector2Array()
				var segments: PackedVector2Array = local_cells[cell]
				segments.append(from)
				segments.append(to)
	for cell: Vector2i in local_cells:
		if not _surface_cells.has(cell):
			_surface_cells[cell] = []
		_surface_cells[cell].append({"edges":local_cells[cell], "radius_squared":radius*radius, "surface":surface})

func outside_world(at: Vector3) -> bool:
	return at.y < -4.0 or at.x < -740.0 or at.x >= Mainland.GRID_ORIGIN.x + Mainland.TILES.x * Mainland.TILE \
		or absf(at.z) > (-Mainland.GRID_ORIGIN.y - 40.0 if at.x > 2050.0 else 740.0) \
		or mainland.inland.submerged(at) or mainland.north.submerged(at) or mainland.east.submerged(at)

func region_name(at: Vector3) -> String:
	if TownRoutes.PAD.has_point(Vector2(at.x, at.z)):
		return "海滨练习场"
	if TownRoutes.DISTRICT.has_point(Vector2(at.x, at.z)):
		return "松坡林地" if at.x < 157.0 or at.z > -103.0 else "海滨城区"
	if at.x >= 4448.0:
		var city_title := regional.region_at(Vector2(at.x, at.z))
		return city_title if not city_title.is_empty() else "Continental Coast"
	var east_region := mainland.east.region(at)
	if not east_region.is_empty():
		return east_region
	var north_region := mainland.north.region(at)
	if not north_region.is_empty():
		return north_region
	var inland_region := mainland.inland.region(at)
	if not inland_region.is_empty():
		return inland_region
	if at.x > 1430 and at.x < 1678 and at.z > 459:
		return "南湾渔村"
	if at.x > 1215 and at.x < 1441 and at.z > 92 and at.z < 385 and at.y > 25.0:
		return "盐松风电场"
	if at.x > 1090.0:
		return "山脊公路" if at.y > 44.0 else ("东岸渡口" if at.z < -115.0 else "大陆海岸")
	if at.x > 462.0 and absf(at.z-Mainland.BRIDGE_Z) < 11.0:
		return "海峡大桥"
	return "海滨城区" if at.x > 220.0 and at.x < 408.0 and at.z > -234.0 and at.z < -101.0 else "海岸环岛"

static func route_distance(at: Vector3,points: PackedVector3Array) -> float:
	var distance: float = INF
	var p := Vector2(at.x,at.z)
	for i: int in range(points.size()-1):
		var a := Vector2(points[i].x,points[i].z)
		var b := Vector2(points[i+1].x,points[i+1].z)
		var t: float = clampf((p-a).dot(b-a)/maxf((b-a).length_squared(),.001),0,1)
		distance = minf(distance,p.distance_to(a+(b-a)*t))
	return distance

func _materials() -> void:
	for item: Array in [["white","#d2cec0"],["metal","#929ca3"],["dark","#252b2d"],["orange","#db6230"],["wood","#83745d"],["sand","#a29579"]]:
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(item[1])
		mat.roughness = .8
		mats[item[0]] = mat
	mats.metal.metallic = .72
	mats.metal.roughness = .34
	mats.asphalt = load("res://assets/coast/asphalt.tres")
	var dirt: StandardMaterial3D = mats.asphalt.duplicate()
	dirt.albedo_color = Color(.85,.78,.64)
	dirt.albedo_texture = load("res://assets/surfaces/brown_mud_rocks_01_color.jpg")
	dirt.normal_texture = load("res://assets/surfaces/brown_mud_rocks_01_normal.jpg")
	dirt.roughness_texture = load("res://assets/surfaces/brown_mud_rocks_01_roughness.jpg")
	mats.dirt = dirt

func _lighting() -> void:
	var env := WorldEnvironment.new()
	var settings := Environment.new()
	settings.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var panorama := PanoramaSkyMaterial.new()
	panorama.panorama = load("res://assets/surfaces/coast_sky.hdr")
	panorama.energy_multiplier = .7
	sky.sky_material = panorama
	settings.sky = sky
	settings.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	settings.ambient_light_energy = .4
	settings.tonemap_mode = Environment.TONE_MAPPER_AGX
	settings.tonemap_agx_white = 14.0
	settings.tonemap_exposure = 1.08
	settings.ssao_enabled = true
	settings.ssao_radius = .55
	settings.ssao_intensity = 1.18
	settings.ssao_power = 1.38
	settings.ssao_detail = .48
	settings.ssao_light_affect = .08
	settings.ssil_enabled = true
	settings.ssil_radius = 2.8
	settings.ssil_intensity = .72
	settings.ssil_sharpness = .85
	settings.ssil_normal_rejection = 1.0
	if DisplayServer.get_name() != "headless":
		RenderingServer.environment_set_ssil_quality(RenderingServer.ENV_SSIL_QUALITY_LOW, true, .5, 2, 50.0, 300.0)
	settings.ssr_enabled = true
	settings.ssr_max_steps = 52
	settings.ssr_depth_tolerance = .28
	settings.ssr_fade_in = .07
	settings.glow_enabled = true
	settings.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	settings.glow_intensity = .10
	settings.glow_hdr_threshold = 1.48
	settings.glow_hdr_scale = .95
	settings.set_glow_level(0, .52)
	settings.set_glow_level(1, .32)
	settings.set_glow_level(2, .13)
	settings.set_glow_level(3, .03)
	settings.set_glow_level(4, 0.0)
	settings.fog_enabled = true
	settings.fog_light_color = Color("#b7cbd4")
	settings.fog_density = .00065
	settings.fog_sky_affect = .18
	env.environment = settings
	_lighting_settings = settings
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-23,-110,0)
	sun.light_color = Color("#ffe0ae")
	sun.light_energy = 1.5
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 220.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_split_1 = .09
	sun.directional_shadow_split_2 = .25
	sun.directional_shadow_split_3 = .54
	sun.directional_shadow_blend_splits = true
	sun.shadow_blur = 1.08
	_sun = sun
	add_child(sun)

func weather_surface_materials() -> Array[ShaderMaterial]:
	var surfaces := mainland.regional_roads.harbor_materials.duplicate()
	surfaces.append_array(mainland.harbor_corridor.weather_materials)
	surfaces.append_array(mainland.scenery.roadside_weather_materials)
	if world_life != null and world_life.market_paving != null:
		surfaces.append(world_life.market_paving)
	if is_instance_valid(regional._scenery):
		surfaces.append_array(regional._scenery.weather_surface_materials())
	return surfaces

func set_night_level(level: float) -> void:
	level = clampf(level, 0.0, 1.0)
	if level == _night_level:
		return
	_night_level = level
	landmarks.set_night_level(level)
	if world_life != null:
		world_life.set_night_level(level)
	if mainland.regional_roads.showcase_asphalt != null:
		mainland.regional_roads.showcase_asphalt.set_shader_parameter("evening", level)
	for lamp: SpotLight3D in town_lamps:
		lamp.light_energy = level * 1.78
		lamp.visible = level > .001
	for glass: ShaderMaterial in town_glazing:
		glass.set_shader_parameter("evening", level)
	mainland.scenery.set_night_level(level)
	mainland.scenery.get_node("InlandDistricts").set_night_level(level)
	mainland.harbor_corridor.set_night_level(level)
	if is_instance_valid(regional._scenery):
		regional._scenery.set_evening(level * .86)

func set_dusk(enabled: bool) -> void:
	set_night_level(float(enabled))
	_sun.rotation_degrees = Vector3(-9,-102,0) if enabled else Vector3(-23,-110,0)
	set_sea_sun_direction(_sun.global_basis.z)
	_sun.light_color = Color("#ffc393") if enabled else Color("#ffe0ae")
	_sun.light_energy = 1.32 if enabled else 1.5
	var panorama := _lighting_settings.sky.sky_material as PanoramaSkyMaterial
	if panorama != null:
		panorama.energy_multiplier = .44 if enabled else .7
	_lighting_settings.fog_light_color = Color("#d3aaa1") if enabled else Color("#b7cbd4")
	_lighting_settings.fog_density = .0010 if enabled else .00065

func set_sea_sun_direction(direction: Vector3) -> void:
	if _sea_material != null:
		_sea_material.set_shader_parameter(&"sea_sun_direction", direction)
	if mainland != null and mainland.scenery != null and mainland.scenery._east != null:
		mainland.scenery._east.set_sun_direction(direction)

func _ocean() -> void:
	var sea := MeshInstance3D.new()
	sea.name = "CoastalOcean"
	var plane := PlaneMesh.new()
	var east := Mainland.GRID_ORIGIN.x + Mainland.TILES.x * Mainland.TILE
	plane.size = Vector2(east + 740.0 + 8400.0, Mainland.TILES.y * Mainland.TILE + 8400.0)
	sea.position.x = (east - 740.0) * .5
	sea.mesh = plane
	sea.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_sea_material = ShaderMaterial.new()
	_sea_material.shader = load("res://assets/coast/ocean.gdshader")
	_sea_material.render_priority = -4
	set_sea_sun_direction(_sun.global_basis.z)
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = .035
	noise.fractal_octaves = 4
	var normals := NoiseTexture2D.new()
	normals.width = 512
	normals.height = 512
	normals.seamless = true
	normals.as_normal_map = true
	normals.bump_strength = 16.0
	normals.noise = noise
	_sea_material.set_shader_parameter("ripple_normal",normals)
	sea.material_override = _sea_material
	add_child(sea)

func _road_details(points: PackedVector3Array) -> void:
	var edge_left := PackedVector3Array()
	var edge_right := PackedVector3Array()
	var rails := PackedVector3Array()
	var shoulder := PackedVector3Array()
	for i: int in range(points.size()):
		var p: Vector3 = points[i]
		var t: Vector3 = (points[mini(i+1,points.size()-1)]-points[maxi(0,i-1)]).normalized()
		var outward := Vector3(t.z,0,-t.x).normalized()
		edge_left.append(p-outward*3.35)
		edge_right.append(p+outward*3.35)
		rails.append(p+outward*5.15)
		shoulder.append(p+outward*4.55)
		if i % 6 < 2 and i < points.size()-1 and not Mainland.is_bridge_opening(p):
			_ribbon(PackedVector3Array([p,points[i+1]]),.12,"white",.025,false)
	_ribbon(edge_left,.13,"white",.025,false)
	_ribbon(edge_right,.13,"white",.025,false)
	_ribbon(shoulder,1.05,"dirt",.025,false)
	_detailed_rail(rails)
	_guardrail(rails)
	_roadside_delineators(points)
	for i: int in range(0,rails.size()-1,4):
		var p: Vector3 = rails[i]
		if detailed_rail_segments.has(i): continue
		if p.x>0 and p.z>-62 and p.z<-26: continue
		if Mainland.is_bridge_opening(p): continue
		var t: Vector3 = (rails[i+1]-p).normalized()
		batch_box(Vector3(.09,.85,.11),p+Vector3.UP*.40,"metal",atan2(t.x,t.z))
		if i%16==0:
			batch_box(Vector3(.13,.07,.035),p+Vector3.UP*.82,"orange",atan2(t.x,t.z))

func _roadside_delineators(points: PackedVector3Array) -> void:
	# Discrete roadside posts make the test bend readable from the rider's view.
	# They are visual markers, outside the carriageway, not hidden solid walls.
	for i: int in range(0,points.size()-1,28):
		var p: Vector3 = points[i]
		if p.x < 0 or p.z < 0 or p.z > 110: continue
		var t: Vector3 = (points[i+1]-points[maxi(0,i-1)]).normalized()
		var side := Vector3(t.z,0,-t.x).normalized()
		var base: Vector3 = p-side*5.1
		base.y = height_at(base.x,base.z)
		var yaw := atan2(t.x,t.z)
		batch_box(Vector3(.16,.95,.14),base+Vector3.UP*.48,"white",yaw)
		batch_box(Vector3(.17,.22,.15),base+Vector3.UP*.73,"dark",yaw)
		batch_box(Vector3(.175,.08,.155),base+Vector3.UP*.74,"orange",yaw)

func _detailed_rail(points: PackedVector3Array) -> void:
	# CC0 modular rail, instanced in short chords only on the demonstration bend.
	# The original continuous physical rail stays in place.
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file("res://assets/coast/guardrail_cc0.glb",state) != OK: return
	var model: Node3D = doc.generate_scene(state)
	var transforms: Array[Transform3D] = []
	var i := 0
	while i < points.size() - 1:
		var a: Vector3 = points[i]
		if a.x < 0 or a.z < 15 or a.z > 100:
			i += 1
			continue
		var j := i + 1
		while j < points.size() - 1 and points[i].distance_to(points[j]) < 11.0 and points[j].x > 0 and points[j].z >= 15 and points[j].z <= 100:
			j += 1
		if points[j].x <= 0 or points[j].z < 15 or points[j].z > 100:
			i += 1
			continue
		var b: Vector3 = points[j]
		var direction: Vector3 = (b-a).normalized()
		var axis_x := direction
		var axis_z: Vector3 = axis_x.cross(Vector3.UP).normalized()
		var axis_y: Vector3 = axis_z.cross(axis_x).normalized()
		var basis := Basis(axis_x,axis_y,axis_z)
		basis.x *= a.distance_to(b) / 12.0
		transforms.append(Transform3D(basis,(a+b)*.5 + Vector3.UP*.08))
		for index: int in range(i,j): detailed_rail_segments[index] = true
		i = j
	for piece: MeshInstance3D in model.find_children("*","MeshInstance3D",true,false):
		var multi := MultiMesh.new()
		multi.transform_format = MultiMesh.TRANSFORM_3D
		multi.mesh = piece.mesh
		multi.instance_count = transforms.size()
		for k: int in range(transforms.size()): multi.set_instance_transform(k,transforms[k]*piece.transform)
		var instance := MultiMeshInstance3D.new()
		instance.name = "DetailedGuardrail_" + piece.name
		instance.multimesh = multi
		instance.visibility_range_end = 300
		instance.visibility_range_end_margin = 20
		add_child(instance)
	model.free()

func _guardrail(points: PackedVector3Array) -> void:
	# Swept W-beam profile, continuous through bends. Posts have no snagging colliders.
	var profile: Array[Vector2] = [Vector2(0,.55),Vector2(.065,.59),Vector2(.085,.65),Vector2(.01,.72),Vector2(.085,.79),Vector2(.065,.85),Vector2(0,.89)]
	var s := SurfaceTool.new()
	s.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i: int in range(points.size()-1):
		var a: Vector3 = points[i]
		var b: Vector3 = points[i+1]
		if a.x>0 and a.z>-62 and a.z<-26: continue # Lookout access bay.
		if Mainland.is_bridge_opening((a+b)*.5): continue
		var t: Vector3 = (b-a).normalized()
		var side := Vector3(t.z,0,-t.x)
		if not detailed_rail_segments.has(i):
			for j: int in range(profile.size()-1):
				var v: Array[Vector3] = [a+side*profile[j].x+Vector3.UP*profile[j].y,b+side*profile[j].x+Vector3.UP*profile[j].y,a+side*profile[j+1].x+Vector3.UP*profile[j+1].y,b+side*profile[j+1].x+Vector3.UP*profile[j+1].y]
				for k: int in [0,2,1,1,2,3]: s.add_vertex(v[k])
		var body := StaticBody3D.new()
		body.add_to_group("guardrail")
		body.name = "Guardrail"
		var col := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = Vector3(.14,1.0,a.distance_to(b)+.035)
		col.shape = shape
		body.add_child(col)
		body.position = (a+b)*.5+Vector3.UP*.48
		body.basis = Basis.looking_at(t,Vector3.UP)
		add_child(body)
	s.generate_normals()
	var mesh := MeshInstance3D.new()
	mesh.mesh = s.commit()
	var mat: StandardMaterial3D = mats.metal.duplicate()
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mesh.material_override = mat
	add_child(mesh)

func _trail() -> void:
	var pts := PackedVector3Array()
	for i: int in range(121):
		var angle: float = lerpf(-.55,.55,i/120.0)
		var p := Vector3(Layout.trail_x(angle),0,555.0*sin(angle))
		p.y = height_at(p.x,p.z)
		pts.append(p)
	trail_index = routes.size()
	routes.append({"id":"island_trail","points":pts,"width":4.5,"dirt":true,
		"joins":[{"at":pts[0],"road":"island"},{"at":pts[-1],"road":"island"}]})
	_ribbon(pts,4.5,"dirt",.035,false) # Terrain3D supplies the authoritative ground collision.

func _station() -> void:
	var at := Vector3(435,0,-35)
	at.x = Layout.mapped_x(at.x,at.z)
	at.y = height_at(at.x,at.z)
	if ResourceLoader.exists("res://assets/coast/rest_station.glb"):
		var station: Node3D = load("res://assets/coast/rest_station.glb").instantiate()
		station.position = at
		add_child(station)
	building = StaticBody3D.new()
	building.name = "RestStationBuilding"
	building.add_to_group("large_building")
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(8,4.5,14)
	col.shape = shape
	col.position.y = 2.0
	building.add_child(col)
	building.position = at
	add_child(building)
	for i: int in range(5):
		var p := Vector3(438.5+i*.16,0,43+i*2.1)
		p.x = Layout.mapped_x(p.x,p.z)
		p.y = height_at(p.x,p.z)
		_spawn_cone(p)
	for z: float in [-20.0,-22.0]:
		var x: float = Layout.mapped_x(439,z)
		var p := Vector3(x,height_at(x,z),z)
		_spawn_barrel(p)
	for z: float in [-95.0,-180.0]:
		var x: float = Layout.mapped_x(450*sqrt(1-pow(z/555,2)) - 5.0,z)
		var p := Vector3(x,height_at(x,z),z)
		box(Vector3(.08,2.3,.08),p+Vector3.UP*1.1,"metal")
		var panel := box(Vector3(1.4,.85,.07),p+Vector3.UP*2.1,"dark")
		panel.rotation.y = -.25
		var sign := Label3D.new()
		sign.text = "海岸公路\nCOAST  /  40"
		sign.font_size = 48
		sign.pixel_size = .007
		sign.position = p+Vector3(0,2.1,.05)
		sign.rotation.y = -.25
		sign.modulate = Color("#ece9d8")
		add_child(sign)

func _spawn_cone(at: Vector3) -> Node3D:
	var prop = Obstacle.new()
	prop.name = "BreakableCone"
	prop.mass = 2.8
	prop.break_speed_kph = 10
	prop.position = at
	var body_mesh := MeshInstance3D.new()
	var cone := CylinderMesh.new()
	cone.top_radius = .035
	cone.bottom_radius = .19
	cone.height = .62
	cone.radial_segments = 32
	body_mesh.mesh = cone
	body_mesh.position.y = .34
	body_mesh.material_override = mats.orange
	prop.add_child(body_mesh)
	var base := MeshInstance3D.new()
	var base_mesh := BoxMesh.new()
	base_mesh.size = Vector3(.46,.065,.46)
	base.mesh = base_mesh
	base.position.y = .035
	base.material_override = mats.dark
	prop.add_child(base)
	var stripe := MeshInstance3D.new()
	var band := CylinderMesh.new()
	band.top_radius = .091
	band.bottom_radius = .125
	band.height = .13
	band.radial_segments = 32
	stripe.mesh = band
	stripe.position.y = .39
	stripe.material_override = mats.white
	prop.add_child(stripe)
	var col := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = .22
	shape.height = .7
	col.shape = shape
	col.position.y = .35
	prop.add_child(col)
	add_child(prop)
	return prop

func _solid_box(size: Vector3,at: Vector3,material: String) -> void:
	box(size,at,material)
	var body := StaticBody3D.new()
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	col.shape = shape
	body.add_child(col)
	body.position = at
	add_child(body)

func _lookout() -> void:
	var existing: Array[Node] = get_children()
	var batch_start: Dictionary = {}
	for material: String in batches: batch_start[material] = batches[material].size()
	var z: float = -44
	var road_x: float = Layout.mapped_x(450*sqrt(1-pow(z/555,2)),z)
	var y: float = Layout.road_height(z)-.08
	var tangent: Vector3 = Layout.road_point(asin((z+1)/555))-Layout.road_point(asin((z-1)/555))
	var frame := Transform3D(Basis(Vector3.UP,atan2(tangent.x,tangent.z)),Vector3(road_x,0,z))
	lookout_frame = frame
	var center := Vector3(12,y,0)
	lookout = frame*AABB(center-Vector3(8,.5,15),Vector3(16,5,30))
	box(Vector3(16,.24,30),center-Vector3.UP*.12,"wood")
	for j: int in range(150):
		batch_box(Vector3(15.96,.025,.185),center+Vector3(0,.015,-14.9+j*.2),"wood")
	# Wide road-side apron bridges the terrain cut without a step.
	var apron := SurfaceTool.new()
	apron.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k: int in range(30):
		var vertices: Array[Vector3] = []
		for zz: float in [float(k-15),float(k-14)]:
			var inner := Vector3(2.7,0,zz)
			inner.y = curve.get_closest_point(frame*inner).y-.02
			vertices.append(inner)
			vertices.append(Vector3(4.2,y,zz))
		for index: int in [0,1,2,1,3,2]: apron.add_vertex(vertices[index])
	apron.generate_normals()
	var ramp := MeshInstance3D.new()
	ramp.mesh = apron.commit()
	ramp.material_override = mats.asphalt
	add_child(ramp)
	# One continuous riding surface across the apron and deck. Separate shapes
	# create an internal edge that a wheel box can catch when approaching diagonally.
	var deck := SurfaceTool.new()
	deck.begin(Mesh.PRIMITIVE_TRIANGLES)
	var columns: Array[float] = [1.45, 2.4, 3.2, 4.0, 20.0]
	for row: int in range(30):
		for column: int in range(columns.size()-1):
			var vertices: Array[Vector3] = []
			for zz: float in [float(row-15),float(row-14)]:
				for x: float in [columns[column], columns[column+1]]:
					var point := frame*Vector3(x,0,zz)
					var ground: float = height_at(point.x,point.z)-.025
					vertices.append(Vector3(x,lerpf(ground,y,smoothstep(1.45,4.0,x)),zz))
			for index: int in [0,1,2,1,3,2]:
				deck.add_vertex(vertices[index])
	var deck_shape := ConcavePolygonShape3D.new()
	deck_shape.set_faces(deck.commit().get_faces())
	deck_shape.backface_collision = true
	var deck_body := StaticBody3D.new()
	var deck_collision := CollisionShape3D.new()
	deck_collision.shape = deck_shape
	deck_body.name = "LookoutDriveSurface"
	deck_body.add_child(deck_collision)
	add_child(deck_body)
	for side: int in [-1,1]:
		for i: int in range(9):
			var p: Vector3 = center+Vector3(-8+i*2,0,side*15)
			_solid_box(Vector3(.1,1.05,.1),p+Vector3.UP*.53,"metal")
		_solid_box(Vector3(16,.07,.07),center+Vector3(0,1.06,side*15),"metal")
		for row: float in [.38,.72]: batch_box(Vector3(16,.018,.018),center+Vector3(0,row,side*15),"metal")
	for i: int in range(16):
		var p: Vector3 = center+Vector3(8,0,-15+i*2)
		_solid_box(Vector3(.10,1.05,.10),p+Vector3.UP*.53,"metal")
	_solid_box(Vector3(.07,.07,30),center+Vector3(8,1.06,0),"metal")
	for row: float in [.38,.72]: batch_box(Vector3(.018,.018,30),center+Vector3(8,row,0),"metal")
	for offset: Vector3 in [Vector3(6,0,-12),Vector3(6,0,12),Vector3(-6,0,-12),Vector3(-6,0,12)]:
		var p: Vector3 = center+offset
		var world_p: Vector3 = frame*p
		var floor_y: float = height_at(world_p.x,world_p.z)
		box(Vector3(.45,y-floor_y,.45),Vector3(p.x,(y+floor_y)*.5,p.z),"dark")
	for zz: float in [-7,7]:
		for slat: int in range(4): batch_box(Vector3(.12,.07,2.4),center+Vector3(4+slat*.14,.48,zz),"wood")
		for dz: float in [-.9,.9]: batch_box(Vector3(.5,.45,.09),center+Vector3(4.2,.23,zz+dz),"metal")
	var sign := Label3D.new()
	sign.text = "海湾观景台\nBAY LOOKOUT"
	sign.font_size = 64
	sign.pixel_size = .01
	sign.position = center+Vector3(-4,1.4,14)
	add_child(sign)
	# Helpers above create local components; transform the whole bay into the road frame.
	for child: Node in get_children():
		if child is Node3D and not existing.has(child): child.transform = frame*child.transform
	for material: String in batches:
		for i: int in range(int(batch_start.get(material,0)),batches[material].size()):
			batches[material][i] = frame*batches[material][i]

func _spawn_barrel(at: Vector3) -> Node3D:
	var prop = Obstacle.new()
	prop.name = "BreakableBarrel"
	prop.mass = 18
	prop.break_speed_kph = 25
	prop.position = at
	for part: int in range(4):
		var mesh := MeshInstance3D.new()
		var cylinder := CylinderMesh.new()
		cylinder.radial_segments = 48
		cylinder.top_radius = .27 if part == 0 else .285
		cylinder.bottom_radius = cylinder.top_radius
		cylinder.height = .82 if part == 0 else .035
		mesh.mesh = cylinder
		mesh.position.y = .44 if part == 0 else [.07,.3,.68][part-1]
		mesh.material_override = mats.dark if part == 0 else mats.metal
		prop.add_child(mesh)
	var collision := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = .29
	shape.height = .87
	collision.position.y = .435
	collision.shape = shape
	prop.add_child(collision)
	add_child(prop)
	return prop

func _near_trees() -> void:
	for point: Vector2 in [Vector2(282,58),Vector2(279,30),Vector2(280,4),Vector2(271,-64),Vector2(270,102)]:
		var tree := TREE.instantiate()
		for mesh: MeshInstance3D in tree.find_children("*","MeshInstance3D",true,false):
			for surface: int in range(mesh.mesh.get_surface_count()):
				mesh.set_surface_override_material(surface,mesh.mesh.surface_get_material(surface))
		var x: float = Layout.mapped_x(point.x+150,point.y)
		tree.position = Vector3(x,height_at(x,point.y)-.08,point.y)
		tree.rotation.y = point.y*.1
		tree.scale = Vector3.ONE*1.15
		add_child(tree)
		var body := StaticBody3D.new()
		body.add_to_group("large_building")
		body.position = tree.position
		var col := CollisionShape3D.new()
		var shape := CylinderShape3D.new()
		shape.radius = .22
		shape.height = 3.0
		col.position.y = 1.5
		col.shape = shape
		body.add_child(col)
		add_child(body)

func _cliff_section() -> void:
	# A short, composed rock cutting beside the opening S bend, with low shore shelves.
	for i: int in range(7):
		var z: float = 84-i*12
		var road_x: float = Layout.mapped_x(450*sqrt(1-pow(z/555,2)),z)
		_place_rock("rock_face_02",Vector3(road_x-13,0,z),6.5+sin(i*2.0),1.6+sin(i)*.15)
	for i: int in range(8):
		var z: float = 95-i*22
		var road_x: float = Layout.mapped_x(450*sqrt(1-pow(z/555,2)),z)
		_place_rock("coast_land_rocks_02",Vector3(road_x+30,0,z),22.0,i*.37)

func _place_rock(asset: String,at: Vector3,size: float,yaw: float) -> void:
	var source: Node3D = load("res://assets/environment/%s.glb"%asset).instantiate()
	var pieces: Array[Node] = source.find_children("*","MeshInstance3D",true,false)
	var bounds := AABB()
	for i: int in range(pieces.size()):
		var mesh: MeshInstance3D = pieces[i]
		bounds = mesh.get_aabb() if i==0 else bounds.merge(mesh.get_aabb())
	var scale: float = size/maxf(bounds.size.x,maxf(bounds.size.y,bounds.size.z))
	var wrapper := Node3D.new()
	wrapper.position = Vector3(at.x,height_at(at.x,at.z)-1.25,at.z)
	wrapper.rotation.y = yaw
	wrapper.scale = Vector3.ONE*scale
	add_child(wrapper)
	source.position = -Vector3(bounds.get_center().x,bounds.position.y,bounds.get_center().z)
	wrapper.add_child(source)
	for mesh: MeshInstance3D in pieces:
		for surface: int in range(mesh.mesh.get_surface_count()):
			var mat: StandardMaterial3D = mesh.get_active_material(surface).duplicate()
			mat.normal_scale = .35
			mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
			mesh.set_surface_override_material(surface,mat)

func _scatter(asset: String,count: int,min_size: float,max_size: float,min_offset: float,max_offset: float,focused: bool = false) -> void:
	var source: Node3D = TREE.instantiate() if asset == "island_tree_01" else load("res://assets/environment/%s.glb" % asset).instantiate()
	var pieces: Array[Node] = source.find_children("*","MeshInstance3D",true,false)
	# These packs contain separate variants laid out in a row, not parts of one plant.
	if asset == "wild_rooibos_bush": pieces = [pieces[0]]
	if asset == "grass_bermuda_01":
		for piece: Node in pieces:
			if piece.name == "grass_bermuda_01_medium_c":
				pieces = [piece]
				break
	var transforms: Array[Transform3D] = []
	var bounds := AABB()
	for piece: MeshInstance3D in pieces:
		for surface: int in range(piece.mesh.get_surface_count()):
			var original: Material = piece.get_active_material(surface)
			if original is StandardMaterial3D:
				var material: StandardMaterial3D = original.duplicate()
				material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
				material.normal_scale = .35
				if asset in ["wild_rooibos_bush","grass_bermuda_01"] or (asset == "island_tree_01" and "leaves" in material.resource_name):
					material.albedo_texture = load("res://assets/coast/%s_rgba.png" % asset)
					material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
					material.alpha_scissor_threshold = .45
					material.alpha_antialiasing_mode = BaseMaterial3D.ALPHA_ANTIALIASING_ALPHA_TO_COVERAGE
					material.alpha_antialiasing_edge = .25
					material.cull_mode = BaseMaterial3D.CULL_DISABLED
				piece.mesh.surface_set_material(surface,material)
		var local: Transform3D = piece.transform
		var parent: Node = piece.get_parent()
		while parent != source and parent is Node3D:
			local = parent.transform*local
			parent = parent.get_parent()
		transforms.append(local)
		var b: AABB = local*piece.get_aabb()
		bounds = b if transforms.size()==1 else bounds.merge(b)
	var extent: float = maxf(bounds.size.x,maxf(bounds.size.y,bounds.size.z))
	var origin := Vector3(bounds.get_center().x,bounds.position.y,bounds.get_center().z)
	var rng := RandomNumberGenerator.new()
	rng.seed = count*97
	var placements: Array[Transform3D] = []
	var focus_points: PackedVector3Array = curve.get_baked_points() if focused else PackedVector3Array()
	var focus_indices: Array[int] = []
	if focused:
		for i: int in range(1,focus_points.size()-1):
			if focus_points[i].x > 0 and focus_points[i].z >= 2 and focus_points[i].z <= 110:
				focus_indices.append(i)
	for i: int in range(count):
		var offset: float = rng.randf_range(min_offset,max_offset)
		var p: Vector3
		if focused and not focus_indices.is_empty():
			var index: int = focus_indices[rng.randi_range(0,focus_indices.size()-1)]
			var tangent: Vector3 = (focus_points[index+1]-focus_points[index-1]).normalized()
			var side := Vector3(tangent.z,0,-tangent.x).normalized()
			p = focus_points[index]+side*offset
		else:
			var angle: float = rng.randf_range(-PI,PI)
			p = Vector3((450+offset)*cos(angle),0,(555+offset)*sin(angle))
			p.x = Layout.mapped_x(p.x,p.z)
		if p.x > 220 and p.x < 430 and p.z > -240 and p.z < -80: continue
		if Mainland.is_bridge_opening(p): continue
		p.y = height_at(p.x,p.z)-.12
		var scale: float = rng.randf_range(min_size,max_size)/maxf(extent,.01)
		placements.append(Transform3D(Basis(Vector3.UP,rng.randf_range(0,TAU)).scaled(Vector3.ONE*scale),p)*Transform3D(Basis.IDENTITY,-origin))
	# Range culling applies to a whole MultiMesh, so keep batches local to 64m cells.
	var cells: Dictionary = {}
	for j: int in range(placements.size()):
		var p: Vector3 = placements[j].origin
		var cell := Vector2i(floori(p.x/64),floori(p.z/64))
		if not cells.has(cell): cells[cell] = []
		cells[cell].append(j)
	for cell: Vector2i in cells:
		var center := Vector3(cell.x*64+32,0,cell.y*64+32)
		for i: int in range(pieces.size()):
			var multi := MultiMesh.new()
			multi.transform_format = MultiMesh.TRANSFORM_3D
			multi.mesh = pieces[i].mesh
			multi.instance_count = cells[cell].size()
			for k: int in range(cells[cell].size()):
				multi.set_instance_transform(k,Transform3D(Basis.IDENTITY,-center)*placements[cells[cell][k]]*transforms[i])
			var instance := MultiMeshInstance3D.new()
			instance.name = asset
			instance.position = center
			instance.multimesh = multi
			instance.visibility_range_end = 400 if asset in ["coast_rocks_01","boulder_01","island_tree_01"] else 150
			instance.visibility_range_end_margin = 15
			add_child(instance)
	source.free()

func _ribbon(points: PackedVector3Array,width: float,material: String,lift: float,solid: bool) -> void:
	var s := SurfaceTool.new()
	s.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i: int in range(points.size()-1):
		var a: Vector3 = points[i]
		var b: Vector3 = points[i+1]
		var ta: Vector3 = (b-points[maxi(0,i-1)]).normalized()
		var tb: Vector3 = (points[mini(points.size()-1,i+2)]-a).normalized()
		var sa := Vector3(ta.z,0,-ta.x).normalized()*width*.5
		var sb := Vector3(tb.z,0,-tb.x).normalized()*width*.5
		var strips: int = 8 if material == "dirt" else 1
		for strip: int in range(strips):
			var left: float = -1.0+2.0*strip/strips
			var right: float = -1.0+2.0*(strip+1)/strips
			var v: Array[Vector3] = [a+sa*left,a+sa*right,b+sb*left,b+sb*right]
			for j: int in [0,1,2,1,3,2]:
				var p: Vector3 = v[j]+Vector3.UP*lift
				if material == "dirt": p.y = height_at(p.x,p.z)+lift
				s.add_vertex(p)
	s.generate_normals()
	var node := MeshInstance3D.new()
	node.mesh = s.commit()
	node.material_override = mats[material]
	add_child(node)
	if solid: node.create_trimesh_collision()
	elif material == "dirt" and width >= 2.5:
		TireDynamics.add_tire_surface(node, true)

func box(size: Vector3,at: Vector3,material: String) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	node.mesh = mesh
	node.material_override = mats[material]
	node.position = at
	add_child(node)
	return node

func batch_box(size: Vector3,at: Vector3,material: String,yaw: float=0) -> void:
	if not batches.has(material): batches[material] = []
	batches[material].append(Transform3D(Basis(Vector3.UP,yaw).scaled(size),at))

func _flush_batches() -> void:
	for material: String in batches:
		var multi := MultiMesh.new()
		multi.transform_format = MultiMesh.TRANSFORM_3D
		var mesh := BoxMesh.new()
		mesh.size = Vector3.ONE
		multi.mesh = mesh
		multi.instance_count = batches[material].size()
		for i: int in range(multi.instance_count): multi.set_instance_transform(i,batches[material][i])
		var node := MultiMeshInstance3D.new()
		node.multimesh = multi
		node.material_override = mats[material]
		add_child(node)
	batches.clear()

