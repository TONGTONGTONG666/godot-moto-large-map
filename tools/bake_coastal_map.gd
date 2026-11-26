extends SceneTree
const Layout = preload("res://scripts/coast_layout.gd")
var map: Node3D
const POINT_COUNT: int = 48
func _initialize() -> void:
	call_deferred("bake")

func own(node: Node) -> void:
	for child: Node in node.get_children():
		if child.get_script() != null and child.get_script().resource_path.ends_with("road_segment.gd"):
			child.owner = null
			continue
		child.owner = map
		if child is Terrain3D: continue # Native helper viewports are recreated by the extension.
		own(child)

func bake() -> void:
	DirAccess.make_dir_recursive_absolute("res://assets/coast/terrain_large")
	map = Node3D.new()
	map.name = "CoastalHighway"
	root.add_child(map)
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.current = true
	var terrain := Terrain3D.new()
	terrain.name = "Terrain3D"
	terrain.region_size = 256
	terrain.data_directory = "res://assets/coast/terrain_large"
	terrain.free_editor_textures = false
	terrain.collision_mode = 3 # Full game collision: also reliable far from the camera in tests.
	terrain.material = Terrain3DMaterial.new()
	terrain.material.auto_shader_enabled = true
	terrain.material.world_background = 0
	terrain.assets = Terrain3DAssets.new()
	for i: int in range(2):
		var asset := Terrain3DTextureAsset.new()
		asset.name = "Coastal scrub" if i == 0 else "Weathered rock"
		asset.albedo_texture = load("res://assets/coast/ground%d_albedo.png" % i)
		asset.normal_texture = load("res://assets/coast/ground%d_normal.png" % i)
		asset.uv_scale = .18 if i == 0 else .12
		asset.normal_depth = .6
		asset.detiling_rotation = .5
		terrain.assets.set_texture_asset(i, asset)
	map.add_child(terrain)
	terrain.set_camera(camera)
	terrain.material.set_shader_param("auto_slope", 2.8)
	terrain.material.set_shader_param("auto_base_texture", 1) # Rock on steep faces.
	terrain.material.set_shader_param("auto_overlay_texture", 0) # Scrub on flatter ground.
	terrain.material.set_shader_param("auto_height_reduction", 0.0)
	terrain.material.set_shader_param("macro_variation1", Color(.68,.73,.57))
	terrain.material.set_shader_param("macro_variation2", Color(.88,.83,.7))
	var heights := Image.create(1536,1536,false,Image.FORMAT_RF)
	for z: int in range(1536):
		for x: int in range(1536):
			heights.set_pixel(x,z,Color(Layout.height_at(x-768,z-768),0,0))
	var maps: Array[Image] = [heights,null,null]
	terrain.data.import_images(maps,Vector3(-768,0,-768),0,1)
	var manager := RoadManager.new()
	manager.name = "RoadManager"
	map.add_child(manager)
	var container := RoadContainer.new()
	container.name = "CoastalRoad"
	container.density = 2.0
	container.material_resource = load("res://assets/coast/asphalt.tres")
	container.collider_group_name = "road"
	manager.add_child(container)
	var points: Array[RoadPoint] = []
	for i: int in range(POINT_COUNT):
		var angle: float = i * TAU / POINT_COUNT
		var p := RoadPoint.new()
		p.name = "Coast_%02d" % i
		p.traffic_dir = [RoadPoint.LaneDir.REVERSE,RoadPoint.LaneDir.FORWARD]
		p.lane_width = 3.4
		p.shoulder_width_l = .65
		p.shoulder_width_r = .65
		container.add_child(p)
		p.position = Layout.road_point(angle)
		var tangent: Vector3 = (Layout.road_point(angle+.001)-Layout.road_point(angle-.001))/.002
		p.basis = Basis.looking_at(-tangent.normalized(),Vector3.UP)
		p.next_mag = tangent.length() * (4.0/3.0)*tan(PI/(POINT_COUNT*2.0))
		p.prior_mag = p.next_mag
		points.append(p)
	for i: int in range(points.size()):
		points[i].next_pt_init = points[i].get_path_to(points[(i+1)%POINT_COUNT])
		points[i].prior_pt_init = points[i].get_path_to(points[(i+POINT_COUNT-1)%POINT_COUNT])
	await process_frame
	container.setup_road_container()
	container.rebuild_segments(true)
	for i in range(3): await process_frame
	var route := Curve3D.new()
	for p: RoadPoint in points:
		route.add_point(p.position,-p.basis.z*p.prior_mag,p.basis.z*p.next_mag)
	var first: RoadPoint = points[0]
	route.add_point(first.position,-first.basis.z*first.prior_mag,first.basis.z*first.next_mag)
	route.bake_interval = 1.5
	ResourceSaver.save(route,"res://assets/coast/route.tres")
	var connector := RoadTerrain3DConnector.new()
	connector.name = "TerrainRoadConnector"
	connector.terrain = terrain
	connector.road_manager = manager
	connector.offset = -.16
	connector.edge_falloff = 5.0
	map.add_child(connector)
	connector.do_full_refresh()
	for i in range(5): await physics_frame
	terrain.data.save_directory("res://assets/coast/terrain_large")
	terrain.assets.save("res://assets/coast/terrain_assets.tres")
	terrain.material.save("res://assets/coast/terrain_material.tres")
	own(map)
	var packed := PackedScene.new()
	var err: int = packed.pack(map)
	if err == OK: err = ResourceSaver.save(packed,"res://assets/coast/coastal_highway.tscn")
	print("COAST_BAKED segments=",container.get_segments().size()," regions=",terrain.data.region_locations.size()," error=",err)
	map.queue_free()
	for i in range(4): await process_frame
	camera.queue_free()
	quit(err)
