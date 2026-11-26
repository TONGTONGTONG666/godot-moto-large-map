extends Node3D
## Connected coastal island: heightfield, spline roads and real collisions.
var routes: Array[Dictionary] = []
var batches: Dictionary = {}
var mats: Dictionary = {}

func _ready() -> void:
	for pair: Array in [["asphalt", "#344047"], ["grass", "#6a8066"], ["white", "#e3e1ce"], ["orange", "#ed733c"], ["teal", "#70c9ba"], ["dark", "#263c43"], ["concrete", "#b6b8ac"], ["red", "#bf5144"], ["glass", "#456879"], ["sand", "#c6b68c"], ["dirt", "#9a805c"], ["water", "#3d8594"], ["cream", "#d7c5a4"], ["brick", "#aa6e59"], ["roof", "#596a6c"], ["leaf", "#466c57"]]:
		var material: StandardMaterial3D = StandardMaterial3D.new()
		material.albedo_color = Color(pair[1])
		material.roughness = 0.88
		mats[pair[0]] = material
	var environment: WorldEnvironment = WorldEnvironment.new()
	var settings: Environment = Environment.new()
	settings.background_mode = Environment.BG_SKY
	var sky: Sky = Sky.new()
	var atmosphere: PanoramaSkyMaterial = PanoramaSkyMaterial.new()
	atmosphere.panorama = load("res://assets/surfaces/coast_sky.hdr")
	atmosphere.energy_multiplier = .65
	sky.sky_material = atmosphere
	settings.sky = sky
	settings.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	settings.ambient_light_color = Color("#b7d4e2")
	settings.ambient_light_energy = 0.65
	settings.ambient_light_sky_contribution = 1.0
	settings.tonemap_mode = Environment.TONE_MAPPER_AGX
	settings.tonemap_exposure = 1.10
	settings.tonemap_agx_white = 14.0
	settings.ssao_enabled = true
	settings.ssao_radius = .58
	settings.ssao_intensity = 1.16
	settings.ssao_power = 1.38
	settings.ssao_detail = .48
	settings.ssao_light_affect = .08
	settings.fog_enabled = true
	settings.fog_light_color = Color("#adc7cb")
	settings.fog_density = 0.00025
	settings.fog_sky_affect = 0.12
	environment.environment = settings
	add_child(environment)
	var sun: DirectionalLight3D = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-38.0, -35.0, 0.0)
	sun.light_color = Color("#ffe3b3")
	sun.light_energy = 1.1
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 220.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_split_1 = .09
	sun.directional_shadow_split_2 = .25
	sun.directional_shadow_split_3 = .54
	sun.directional_shadow_blend_splits = true
	sun.shadow_blur = 1.08
	add_child(sun)
	_surface_materials()
	_build_terrain()
	_build_roads()
	_build_town()
	_build_landmarks()
	_build_vegetation()
	_build_coast_assets()
	_flush_batches()

static func height_at(x: float, z: float) -> float:
	var coast: float = sqrt(pow(x / (330.0 if x>0.0 else 410.0), 2.0) + pow(z / 490.0, 2.0))
	var hills: float = smoothstep(125.0, 250.0, -x) * (8.0 + 6.0 * sin(z / 65.0) + 3.0 * sin(x / 40.0))
	return hills * (1.0 - smoothstep(0.82, 1.04, coast)) - 12.0 * smoothstep(0.94, 1.14, coast)

func _build_terrain() -> void:
	var surface: SurfaceTool = SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for ix: int in range(150):
		for iz: int in range(180):
			var x: float = -450.0 + ix * 6.0
			var z: float = -540.0 + iz * 6.0
			for offset: Vector2 in [Vector2(0,0), Vector2(6,0), Vector2(0,6), Vector2(6,0), Vector2(6,6), Vector2(0,6)]:
				var px: float = x + offset.x
				var pz: float = z + offset.y
				var h: float = height_at(px,pz)
				var coast: float = sqrt(pow(px / 410.0,2) + pow(pz / 490.0,2))
				var tint: Color = Color("#708268").lerp(Color("#cebd95"), smoothstep(0.86,1.0,coast))
				tint = tint.darkened(0.025 * (1.0 + sin(px * 0.3) * cos(pz * 0.4)))
				surface.set_color(tint)
				surface.set_normal(Vector3(height_at(px-1,pz)-height_at(px+1,pz),2.0,height_at(px,pz-1)-height_at(px,pz+1)).normalized())
				surface.add_vertex(Vector3(px,h,pz))
	var terrain: MeshInstance3D = MeshInstance3D.new()
	terrain.mesh = surface.commit()
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 1.0
	terrain.material_override = mats["sand"]
	add_child(terrain)
	terrain.create_trimesh_collision()
	var ocean: MeshInstance3D = box(Vector3(4000,0.1,4000), Vector3(0,-1.55,0), "water")
	var shader: Shader = Shader.new()
	shader.code = "shader_type spatial; render_mode cull_disabled,world_vertex_coords; varying vec3 world; void vertex(){world=VERTEX;} void fragment(){ float a=sin(world.x*0.15+TIME)*sin(world.z*0.11-TIME*0.6); float coast=length(world.xz/vec2(410.0,490.0)); float foam=(1.0-smoothstep(1.004,1.025,coast))*smoothstep(0.985,1.004,coast); ALBEDO=mix(vec3(0.12,0.32,0.39),vec3(0.26,0.52,0.57),0.5+a*0.15)+foam*0.25; ROUGHNESS=0.3; }"
	var sea: ShaderMaterial = ShaderMaterial.new()
	sea.shader = shader
	ocean.material_override = sea

func _build_roads() -> void:
	var loop: Array[Vector3] = []
	for i: int in range(17):
		var a: float = i * TAU / 16.0
		loop.append(Vector3(sin(a)*300.0,0,cos(a)*370.0))
	road(loop, 15.0, false, true)
	for x: float in [-100.0,0.0,100.0]:
		road([Vector3(x,0,370.0*sqrt(1.0-pow(x/300.0,2.0))),Vector3(x,0,190),Vector3(x,0,100),Vector3(x,0,0),Vector3(x,0,-100),Vector3(x,0,-190),Vector3(x,0,-370.0*sqrt(1.0-pow(x/300.0,2.0)))],12.0)
	for z: float in [-100.0,0.0,100.0]:
		road([Vector3(-300.0*sqrt(1.0-pow(z/370.0,2.0)),0,z),Vector3(-220,0,z),Vector3(-100,0,z),Vector3(0,0,z),Vector3(100,0,z),Vector3(220,0,z),Vector3(300.0*sqrt(1.0-pow(z/370.0,2.0)),0,z)],12.0)
	# Dirt path connects back to paved roads at BOTH ends. Wide shoulders blend out.
	road([Vector3(-200,0,100),Vector3(-215,0,150),Vector3(-270,0,150),Vector3(-275,0,80),Vector3(-205,0,40),Vector3(-210,0,-30),Vector3(-220,0,-100),Vector3(-240,0,-180),Vector3(-170,0,-305)],8.0,true)
	box(Vector3(65,0.06,52),Vector3(38,0.03,145),"asphalt",true)
	for i: int in range(8):
		batch_box(Vector3(0.12,0.018,5),Vector3(10+i*7,0.07,163),"white")
	for i: int in range(5):
		cone(Vector3(24+i*5,0.07,139+(i%2)*5))
	ring(Vector3(44,0.071,145),11,0.12,"white")
	ground_text("GARAGE / START",Vector3(34,0.08,155),1.1,Color("#e1dec7"))

func road(points: Array[Vector3], width: float, dirt: bool = false, loop: bool = false) -> void:
	var curve: Curve3D = Curve3D.new()
	curve.bake_interval = 3.0
	for i: int in range(points.size()):
		var before: Vector3 = points[maxi(0,i-1)]
		var after: Vector3 = points[mini(points.size()-1,i+1)]
		if loop and (i == 0 or i == points.size()-1):
			before = points[points.size()-2]
			after = points[1]
		var tangent: Vector3 = (after-before)/6.0
		curve.add_point(points[i],-tangent,tangent)
	var baked: PackedVector3Array = curve.get_baked_points()
	routes.append({"points": baked, "width": width, "dirt": dirt})
	_ribbon(baked,width+4.0,"dirt" if dirt else "sand",0.025)
	_ribbon(baked,width,"dirt" if dirt else "asphalt",0.065,true)
	if not dirt:
		for i: int in range(0,baked.size()-1,4):
			var p: Vector3 = baked[i]
			var tangent: Vector3 = (baked[i+1]-p).normalized()
			# Stop markings at city crossroads.
			if absf(p.x)<120 and absf(p.z)<120 and (fmod(absf(p.x),100.0)<8.0 and fmod(absf(p.z),100.0)<8.0):
				continue
			p.y = height_at(p.x,p.z)+0.095
			batch_box(Vector3(0.13,0.012,3.5),p,"white",atan2(tangent.x,tangent.z))
		if loop:
			for edge: float in [-1.0,1.0]:
				var line: PackedVector3Array = PackedVector3Array()
				for j: int in range(baked.size()):
					var tangent: Vector3 = (baked[mini(j+1,baked.size()-1)]-baked[maxi(j-1,0)]).normalized()
					line.append(baked[j]+Vector3(tangent.z,0,-tangent.x)*(width*.5-.4)*edge)
				_ribbon(line,.16,"white",.095)
			for i: int in range(0,baked.size()-1,4):
				var tangent: Vector3 = (baked[i+1]-baked[i]).normalized()
				var side: Vector3 = Vector3(tangent.z,0,-tangent.x)
				var p: Vector3 = baked[i]+side*(width*.5+1.2)
				p.y = height_at(p.x,p.z)
				batch_box(Vector3(.15,1.0,.15),p+Vector3.UP*.5,"metal" if mats.has("metal") else "concrete")
				batch_box(Vector3(.18,.25,11.7),p+Vector3.UP*.75,"concrete",atan2(tangent.x,tangent.z))

func _ribbon(points: PackedVector3Array,width: float, material: String, lift: float, solid: bool = false) -> void:
	var surface: SurfaceTool = SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i: int in range(points.size()-1):
		var a: Vector3 = points[i]
		var b: Vector3 = points[i+1]
		var before: Vector3 = points[maxi(0,i-1)]
		var after: Vector3 = points[mini(points.size()-1,i+2)]
		var ta: Vector3 = (b-before).normalized()
		var tb: Vector3 = (after-a).normalized()
		var sa: Vector3 = Vector3(ta.z,0,-ta.x)*width*.5
		var sb: Vector3 = Vector3(tb.z,0,-tb.x)*width*.5
		var v: Array[Vector3] = [a-sa,a+sa,b-sb,b+sb]
		for j: int in [0,1,2,1,3,2]:
			var p: Vector3 = v[j]
			p.y = height_at(p.x,p.z)+lift
			surface.add_vertex(p)
	surface.generate_normals()
	var node: MeshInstance3D = MeshInstance3D.new()
	node.mesh = surface.commit()
	node.material_override = mats[material]
	add_child(node)
	if solid:
		node.create_trimesh_collision()

func surface_at(at: Vector3) -> String:
	for route: Dictionary in routes:
		if route.dirt:
			continue
		if route_distance(at,route.points) < float(route.width)*0.5+0.5:
			return "铺装路面"
	if at.x>5 and at.x<71 and at.z>119 and at.z<172:
		return "车库练习场"
	for route: Dictionary in routes:
		if route.dirt and route_distance(at,route.points)<6.0:
			return "林间土路"
	return "草地 / 越野"

func route_distance(at: Vector3, points: PackedVector3Array) -> float:
	var best: float = INF
	var q: Vector2 = Vector2(at.x,at.z)
	for i: int in range(points.size()-1):
		var a: Vector2 = Vector2(points[i].x,points[i].z)
		var b: Vector2 = Vector2(points[i+1].x,points[i+1].z)
		best = minf(best,q.distance_to(Geometry2D.get_closest_point_to_segment(q,a,b)))
	return best

func _build_town() -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 904
	for x: float in [-150.0,-50.0,50.0,150.0]:
		for z: float in [-150.0,-50.0,50.0]:
			for side: float in [-1.0,1.0]:
				var pos: Vector3 = Vector3(x+side*20.0,0,z)
				var height: float = rng.randf_range(8.0,21.0)
				pos.y = height_at(pos.x,pos.z)
				var color: String = ["cream","brick","concrete"][rng.randi_range(0,2)]
				box(Vector3(29,height,32),pos+Vector3.UP*height*.5,color,true)
				batch_box(Vector3(30,.45,33),pos+Vector3.UP*(height+.2),"roof")
				batch_box(Vector3(31,.15,37),pos+Vector3(0,.08,0),"concrete")
				for floor_index: int in range(1,int(height/3)):
					for col: int in range(4):
						for face: float in [-1.0,1.0]:
							batch_box(Vector3(3,1.65,.10),pos+Vector3(-10+col*6.5,floor_index*3,face*16.06),"glass")
							batch_box(Vector3(3.4,.13,.30),pos+Vector3(-10+col*6.5,floor_index*3-.9,face*16.12),"cream")
							batch_box(Vector3(.08,1.65,.12),pos+Vector3(-10+col*6.5,floor_index*3,face*16.14),"concrete")
				batch_box(Vector3(10,2.8,.12),pos+Vector3(0,1.4,16.1),"glass")
				batch_box(Vector3(12,.18,2.5),pos+Vector3(0,3.0,16.8),"orange" if side>0 else "teal")
				batch_box(Vector3(2.5,1.1,2.5),pos+Vector3(7,height+.8,0),"concrete")
	# Pedestrian crossings, parking bays and street lamps.
	for x: float in [-100.0,0.0,100.0]:
		for z: float in [-100.0,0.0,100.0]:
			for j: int in range(6):
				batch_box(Vector3(1,.012,3),Vector3(x-4+j*1.6,.10,z+10),"white")
		for z: float in [-75.0,25.0,125.0]:
			batch_box(Vector3(.18,6,.18),Vector3(x+9,3,z),"dark")
			batch_box(Vector3(2.5,.2,.65),Vector3(x+8,6,z),"cream")
	for x: float in [-85.0,85.0]:
		for z: float in [-90.0,10.0,110.0]:
			cylinder(.25,.30,3.5,Vector3(x,1.75,z),"dark")
			cylinder(.3,2.3,5.5,Vector3(x,5,z),"leaf")
			batch_box(Vector3(3,.15,.7),Vector3(x+4,.6,z),"brick")
			batch_box(Vector3(.2,.6,.5),Vector3(x+3,.3,z),"dark")
			batch_box(Vector3(.2,.6,.5),Vector3(x+5,.3,z),"dark")
	# Starting garage: open frontage and independent solid side walls.
	box(Vector3(26,6,12),Vector3(40,3,184),"dark",true)
	batch_box(Vector3(27,.4,14),Vector3(40,6.3,184),"orange")
	batch_box(Vector3(20,4.4,.2),Vector3(40,2.3,177.8),"glass")
	standing_text("COAST MOTOR WORKS",Vector3(40,5.3,177.6),.015,Color("#f2dbac")).rotation.y=PI

func _build_landmarks() -> void:
	# Ocean promenade, lookout, lighthouse and a pier.
	box(Vector3(25,.16,65),Vector3(330,.08,30),"sand",true)
	box(Vector3(72,.3,8),Vector3(377,.05,45),"concrete",true)
	cylinder(3.0,4.5,22.0,Vector3(330,11,-190),"cream")
	cylinder(3.15,3.15,2.0,Vector3(330,15,-190),"red")
	cylinder(4.0,4.0,2.5,Vector3(330,23,-190),"glass")
	cylinder(0.0,5.0,3.0,Vector3(330,26,-190),"roof")
	for p: Vector3 in [Vector3(12,0,215),Vector3(220,0,12),Vector3(-190,0,112),Vector3(12,0,-220)]:
		var h: float = height_at(p.x,p.z)
		batch_box(Vector3(.25,3.6,.25),p+Vector3.UP*(h+1.8),"dark")
		box(Vector3(8,1.7,.18),p+Vector3.UP*(h+3.4),"dark")
		standing_text("COAST LOOP / TRAIL",p+Vector3(0,h+3.4,.11),.006,Color("#ddeddd"))
	# Solid low retaining barrier is also a reliable collision test location.
	box(Vector3(1,.9,40),Vector3(78,.45,145),"concrete",true)

func _build_vegetation() -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 1274
	var trunk: CylinderMesh = CylinderMesh.new()
	trunk.top_radius=.23
	trunk.bottom_radius=.38
	trunk.height=3.4
	trunk.radial_segments=7
	var crown: SphereMesh = SphereMesh.new()
	crown.radius=2.5
	crown.height=6.8
	crown.radial_segments=8
	crown.rings=4
	var transforms: Array[Transform3D] = []
	var leaves: Array[Transform3D] = []
	for i: int in range(450):
		var p: Vector3 = Vector3(rng.randf_range(-350,350),0,rng.randf_range(-430,430))
		if p.x > 0.0 or (absf(p.x)<190 and absf(p.z)<200):
			continue
		if sqrt(pow(p.x/400,2)+pow(p.z/480,2))>.91:
			continue
		var clear: bool = true
		for route: Dictionary in routes:
			if route_distance(p,route.points)<route.width*.5+7:
				clear=false
		if not clear:
			continue
		p.y=height_at(p.x,p.z)
		transforms.append(Transform3D(Basis.IDENTITY,p+Vector3.UP*1.7))
		var scale: float = rng.randf_range(.8,1.4)
		leaves.append(Transform3D(Basis.IDENTITY.scaled(Vector3.ONE*scale),p+Vector3.UP*(3.4+scale*2)))
	_multimesh(trunk,transforms,"dark")
	_multimesh(crown,leaves,"leaf")

func batch_box(size: Vector3, at: Vector3, material: String, yaw: float = 0.0) -> void:
	if not batches.has(material):
		batches[material]=[]
	batches[material].append(Transform3D(Basis(Vector3.UP,yaw).scaled_local(size),at))

func _flush_batches() -> void:
	for material: String in batches:
		var mesh: BoxMesh = BoxMesh.new()
		mesh.size=Vector3.ONE
		_multimesh(mesh,batches[material],material)
	batches.clear()

func _multimesh(mesh: Mesh, transforms: Array, material: String) -> void:
	var multi: MultiMesh = MultiMesh.new()
	multi.transform_format=MultiMesh.TRANSFORM_3D
	multi.mesh=mesh
	multi.instance_count=transforms.size()
	for i: int in range(transforms.size()):
		multi.set_instance_transform(i,transforms[i])
	var node: MultiMeshInstance3D = MultiMeshInstance3D.new()
	node.multimesh=multi
	node.material_override=mats[material]
	add_child(node)

func box(size: Vector3, at: Vector3, material: String, solid: bool = false) -> MeshInstance3D:
	var node: MeshInstance3D = MeshInstance3D.new()
	var mesh: BoxMesh = BoxMesh.new()
	mesh.size = size
	node.mesh = mesh
	node.material_override = mats[material]
	node.position = at
	add_child(node)
	if solid:
		var body: StaticBody3D = StaticBody3D.new()
		var collision: CollisionShape3D = CollisionShape3D.new()
		var shape: BoxShape3D = BoxShape3D.new()
		shape.size = size
		collision.shape = shape
		body.position = at
		body.add_child(collision)
		add_child(body)
	return node

func cylinder(top: float, bottom: float, height: float, at: Vector3, material: String) -> MeshInstance3D:
	var node: MeshInstance3D = MeshInstance3D.new()
	var mesh: CylinderMesh = CylinderMesh.new()
	mesh.top_radius = top
	mesh.bottom_radius = bottom
	mesh.height = height
	mesh.radial_segments = 12
	node.mesh = mesh
	node.material_override = mats[material]
	node.position = at
	add_child(node)
	return node

func cone(at: Vector3) -> void:
	box(Vector3(0.48, 0.045, 0.48), at + Vector3.UP * 0.05, "dark")
	cylinder(0.035, 0.18, 0.56, at + Vector3.UP * 0.33, "orange")
	cylinder(0.08, 0.11, 0.12, at + Vector3.UP * 0.40, "white")

func ring(at: Vector3, radius: float, width: float, material: String) -> void:
	var surface: SurfaceTool = SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for index: int in range(160):
		var a: float = index * TAU / 160.0
		var b: float = (index + 1) * TAU / 160.0
		var vertices: Array[Vector3] = [Vector3(cos(a) * radius, 0.0, sin(a) * radius), Vector3(cos(a) * (radius + width), 0.0, sin(a) * (radius + width)), Vector3(cos(b) * radius, 0.0, sin(b) * radius), Vector3(cos(b) * (radius + width), 0.0, sin(b) * (radius + width))]
		for vertex: int in [0, 1, 2, 1, 3, 2]:
			surface.set_normal(Vector3.UP)
			surface.add_vertex(vertices[vertex])
	var node: MeshInstance3D = MeshInstance3D.new()
	node.mesh = surface.commit()
	node.material_override = mats[material]
	node.position = at
	add_child(node)

func ground_text(text: String, at: Vector3, height: float, color: Color) -> void:
	var label: Label3D = standing_text(text, at, height / 64.0, color)
	label.rotation_degrees.x = -90.0

func standing_text(text: String, at: Vector3, pixel: float, color: Color) -> Label3D:
	var label: Label3D = Label3D.new()
	label.text = text
	label.font_size = 64
	label.pixel_size = pixel
	label.modulate = color
	label.outline_size = 0
	label.position = at
	add_child(label)
	return label

func _surface_materials() -> void:
	for entry: Array in [["asphalt","asphalt_02",.20],["dirt","brown_mud_rocks_01",.22],["sand","aerial_rocks_02",.10]]:
		var mat: StandardMaterial3D = StandardMaterial3D.new()
		mat.albedo_texture=load("res://assets/surfaces/%s_color.jpg" % entry[1])
		mat.normal_enabled=true
		mat.normal_texture=load("res://assets/surfaces/%s_normal.jpg" % entry[1])
		mat.normal_scale=.35
		mat.albedo_color=Color(.42,.42,.42) if entry[0]=="asphalt" else Color(.7,.7,.7)
		mat.roughness_texture=load("res://assets/surfaces/%s_roughness.jpg" % entry[1])
		mat.texture_filter=BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		mat.uv1_triplanar=true
		mat.uv1_world_triplanar=true
		mat.uv1_scale=Vector3.ONE*float(entry[2])
		mats[entry[0]]=mat

func _build_coast_assets() -> void:
	for asset: String in ["coast_rocks_01","shrub_01"]:
		var doc: GLTFDocument = GLTFDocument.new()
		var state: GLTFState = GLTFState.new()
		if doc.append_from_file("res://assets/environment/%s.glb" % asset,state)!=OK:
			continue
		var source: Node3D = doc.generate_scene(state)
		var pieces: Array[Node] = source.find_children("*","MeshInstance3D",true,false)
		var rng: RandomNumberGenerator = RandomNumberGenerator.new()
		rng.seed=648 if asset=="shrub_01" else 729
		var bounds: AABB = AABB()
		var transforms: Array[Transform3D] = []
		for piece: MeshInstance3D in pieces:
			var local: Transform3D = piece.transform
			var parent: Node = piece.get_parent()
			while parent != source and parent is Node3D:
				local = parent.transform * local
				parent = parent.get_parent()
			transforms.append(local)
			var box_bounds: AABB = local * piece.get_aabb()
			bounds = box_bounds if transforms.size()==1 else bounds.merge(box_bounds)
		var extent: float = maxf(bounds.size.x,maxf(bounds.size.y,bounds.size.z))
		var origin: Vector3 = Vector3(bounds.get_center().x,bounds.position.y,bounds.get_center().z)
		var piece_index: int = 0
		for piece: MeshInstance3D in pieces:
			var multi: MultiMesh = MultiMesh.new()
			multi.transform_format=MultiMesh.TRANSFORM_3D
			multi.mesh=piece.mesh
			multi.instance_count=90 if asset=="shrub_01" else 38
			for i: int in range(multi.instance_count):
				var z: float = rng.randf_range(-250,260)
				var road_x: float = 300.0*sqrt(1.0-pow(z/370.0,2.0))
				var x: float = road_x+rng.randf_range(20,65) if asset=="coast_rocks_01" else road_x-rng.randf_range(12,40)
				var scale: float = rng.randf_range(4.0,9.0) if asset=="coast_rocks_01" else rng.randf_range(.7,1.8)
				scale /= maxf(extent,.01)
				var pos: Vector3 = Vector3(x,height_at(x,z)-.15,z)
				multi.set_instance_transform(i,Transform3D(Basis(Vector3.UP,rng.randf_range(0,TAU)).scaled(Vector3.ONE*scale),pos)*Transform3D(Basis.IDENTITY,-origin)*transforms[piece_index])
			var node: MultiMeshInstance3D = MultiMeshInstance3D.new()
			node.multimesh=multi
			node.visibility_range_end=360.0
			add_child(node)
			piece_index+=1
		source.free()
