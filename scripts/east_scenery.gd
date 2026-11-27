extends Node3D

const East = preload("res://scripts/east_routes.gd")
const LAKE_SHADER = preload("res://assets/coast/mirror_lake.gdshader")
const PINE := Color("#355951")
const TIMBER := Color("#745d4d")
const STONE := Color("#98998c")
const PLASTER := Color("#d8d2ba")
const STEEL := Color("#4d6066")
const RUST := Color("#974f42")
const TRIM := Color("#d2b779")
const INK := Color("#29383d")
const GLASS := Color("#729eaa")
const WINDOW_LIGHT_ENERGY := 1.13

var _world: Node3D
var _font := SystemFont.new()
var _materials: Dictionary = {}
var _cube := BoxMesh.new()
var _window := StandardMaterial3D.new()
var _lit_windows: Array[OmniLight3D] = []
var _beacon: MeshInstance3D
var _clock := 0.0
var _lake_material: ShaderMaterial

func build(world: Node3D, east: East, planting: Node3D) -> void:
	_world = world
	_font.font_names = PackedStringArray(["Microsoft YaHei UI", "Microsoft YaHei"])
	_window.albedo_color = GLASS
	_window.metallic = .38
	_window.roughness = .22
	_window.emission_enabled = true
	_window.emission = Color("#ffd298")
	_window.emission_energy_multiplier = 0.0
	_cook_lake()
	for stop: Dictionary in east.stops.values():
		var site: Vector3 = stop.site
		var root := Node3D.new()
		root.name = "East_"+stop.id
		root.transform = Transform3D(Basis.looking_at(-stop.forward), _at(site))
		add_child(root)
		_build_site(root, stop)
	_dam_face(east)
	_terraces(east.stops.red_terrace.site)
	if DisplayServer.get_name() != "headless":
		_plant(east, planting)

func set_dusk(enabled: bool) -> void:
	set_night_level(float(enabled))

func set_night_level(level: float) -> void:
	_window.emission_energy_multiplier = .72 * level
	_lake_material.set_shader_parameter(&"night_reflection", level)
	for lamp: OmniLight3D in _lit_windows:
		lamp.light_energy = WINDOW_LIGHT_ENERGY * level
		lamp.visible = level > 0.0

func set_sun_direction(direction: Vector3) -> void:
	_lake_material.set_shader_parameter(&"sun_direction", direction)

func add_vignettes(life: Node3D) -> void:
	var pier := get_node("East_mirror_pier") as Node3D
	var summit := get_node("East_yun_lookout") as Node3D
	var yard := get_node("East_red_yard") as Node3D
	life.add_mirror_reservoir(pier.global_transform, East.LAKE, East.LAKE_RADII, East.LAKE_LEVEL, _world.height_at)
	life.add_yun_view(summit.global_transform)
	life.add_red_bay(yard.global_transform, _world.height_at)

func _process(delta: float) -> void:
	if _beacon != null:
		_clock += delta
		_beacon.rotation.y = fposmod(_clock*.81, TAU)

func _build_site(root: Node3D, stop: Dictionary) -> void:
	match String(stop.style):
		"gate", "info", "bus":
			_shelter(root, stop.title, PINE if stop.style != "bus" else RUST, stop.style == "bus")
		"lodge":
			_hall(root, stop.title, 14.0, 9.8, 5.7, TIMBER, STEEL)
			_box(root, Vector3(0,.15,-7.1), Vector3(13,.30,4.3), STONE)
			_bench(root, Vector3(-4.6,.30,-7.2))
			_bench(root, Vector3(4.6,.30,-7.2))
			_lamp(root, Vector3(0,3.5,-5.1))
		"weather":
			_hall(root, stop.title, 8.6, 6.6, 3.2, PLASTER, RUST)
			_tower(root, Vector3(9,0,2), 11.0)
			_cylinder(root, Vector3(-7,1.04,1.4), .56, .63, 2.0, PLASTER)
			for row: int in range(4):
				_cylinder(root, Vector3(-7,1.08+row*.18,1.4), .67,.73,.12,STEEL)
		"view", "dune", "pier":
			_deck(root, stop.title, stop.style)
		"rescue":
			_hall(root, stop.title, 12.0, 8.4, 4.8, PLASTER, RUST, true)
			_lamp(root, Vector3(0,4.0,-4.4))
			_box(root, Vector3(0,4.02,-4.25), Vector3(2.8,.18,.13), RUST)
			_box(root, Vector3(0,4.02,-4.25), Vector3(.18,.73,.13), RUST)
		"forest":
			_hall(root, stop.title, 8.8, 6.5, 3.35, TIMBER, PINE)
			for layer: int in range(3):
				for index: int in range(5-layer):
					_cylinder(root, Vector3(6.4+index*.48+layer*.24, .26+layer*.36, -.8),
						.22,.26,3.8,TIMBER).rotation.x = PI*.5
			_box(root, Vector3(-6.0,.8,-3.5),Vector3(.92,1.6,.8),PINE,true)
		"cut":
			_shelter(root,stop.title,STEEL,false)
			_cylinder(root,Vector3(5.0,1.65,1.2),.61,.94,3.3,STONE,7)
			_cylinder(root,Vector3(-5.0,1.43,1.2),.58,.97,2.8,STONE,7)
		"sample", "lab", "dam":
			_hall(root, stop.title, 9.0 if stop.style == "sample" else 13.0, 7.0, 3.8, PLASTER, STEEL)
			var tanks := 2 if stop.style != "sample" else 1
			for index: int in range(tanks):
				var at := Vector3(8.1,1.54,index*3.0-.9)
				_cylinder(root,at,1.14,1.14,3.05,STEEL)
				_cylinder(root,at+Vector3.UP*1.6,.82,1.20,.30,PLASTER)
			if stop.style == "lab":
				_solar(root, Vector3(-9,1.7,1))
		"orchard":
			_hall(root, stop.title, 9.5, 7.8, 3.9, PLASTER, PINE)
			_greenhouse(root, Vector3(10,0,2))
		"camp":
			_shelter(root,stop.title,PINE,false)
			_tent(root,Vector3(7.5,0,1.1),TRIM)
			_tent(root,Vector3(-7.1,0,2),RUST)
			_bench(root,Vector3(-3.2,0,3.8))
		"terrace":
			_shelter(root,stop.title,TIMBER,false)
			_greenhouse(root,Vector3(9,0,3))
		"market":
			_hall(root,stop.title,12.8,7.0,4.1,PLASTER,RUST)
			for index: int in range(3):
				var at := Vector3((index-1)*4.1,0,-6.3)
				_market_stall(root,at,[PINE,TRIM,RUST][index])
			_lamp(root,Vector3(0,3.48,-4.4))
		"yard", "quay":
			_hall(root,stop.title,16.0,9.2,5.8,STEEL,INK,true)
			_crane(root,Vector3(11,0,2.6))
			_container(root,Vector3(-12,0,2.4),RUST)
			_container(root,Vector3(-12,2.1,2.4),PINE)
			_lamp(root,Vector3(-4,4.2,-4.9))
		"beacon":
			_hall(root,stop.title,8.2,6.6,3.0,PLASTER,RUST)
			_lighthouse(root,Vector3(9.5,0,1.2))

func _cook_lake() -> void:
	var plane := PlaneMesh.new()
	plane.size = East.LAKE_RADII*2.16
	var water := MeshInstance3D.new()
	water.name = "MirrorReservoir"
	water.mesh = plane
	_lake_material = ShaderMaterial.new()
	_lake_material.shader = LAKE_SHADER
	_lake_material.set_shader_parameter(&"sun_direction", _world._sun.global_basis.z)
	water.material_override = _lake_material
	water.position = Vector3(East.LAKE.x,East.LAKE_LEVEL,East.LAKE.y)
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(water)

func _dam_face(east: East) -> void:
	var center: Vector3 = east.roads[East.DAM].points[east.roads[East.DAM].points.size()/2]
	var body := Node3D.new()
	body.position = _at(center)+Vector3(0,0,-11)
	add_child(body)
	_box(body,Vector3(0,-4.4,0),Vector3(52,8.2,4.8),STONE)
	for x: float in [-19.5,-6.5,6.5,19.5]:
		_box(body,Vector3(x,-2.6,-2.8),Vector3(10.8,5.2,.4),STEEL)
		for i: int in range(7):
			_box(body,Vector3(x,-4.72+i*.66,-3.06),Vector3(10.8,.13,.3),INK)
	for x: float in [-26,-13,0,13,26]:
		_box(body,Vector3(x,-3.75,-2.73),Vector3(1.65,9,2.2),PLASTER)
	for y: float in [.28,.67]:
		_box(body,Vector3(0,y,-2.73),Vector3(52.0,.14,.24),STEEL,true)
	for x: float in [-22.0,-17.4,-8.7,-4.3,4.3,8.7,17.4,22.0]:
		_box(body,Vector3(x,.30,-2.73),Vector3(.17,.98,.21),STEEL)

func _terraces(site: Vector3) -> void:
	for row: int in range(3):
		var start := site+Vector3(-17.0-row*10.0,0,15.0)
		for plot: int in range(5):
			var at := _at(start+Vector3(0,0,plot*5.3-13.0))
			_box(self,at+Vector3.UP*.25,Vector3(8.3,.8,5.0),TIMBER)
			_box(self,at+Vector3.UP*.74,Vector3(7.5,.30,4.2),PINE)

func _hall(root: Node3D, title: String, width: float, depth: float, height: float,
		wall: Color, roof: Color, roller := false) -> void:
	_box(root, Vector3(0,.10,0),Vector3(width+.55,.34,depth+.55), STONE)
	_box(root, Vector3(0,height*.5,0),Vector3(width,height,depth),wall,true)
	_box(root, Vector3(0,.45,-depth*.5-.04),Vector3(width,.63,.14),STONE)
	_roof(root,Vector3(0,height,0),width+.84,depth+.95,roof,wall)
	var door_width := 3.9 if roller else 1.5
	var door_height := 3.3 if roller else 2.25
	_box(root,Vector3(0,door_height*.5+.08,-depth*.5-.093),Vector3(door_width,door_height,.16),INK)
	if roller:
		for line: int in range(10):
			_box(root,Vector3(0,.37+line*.288,-depth*.5-.19),Vector3(door_width-.09,.096,.06),STEEL)
	else:
		_box(root,Vector3(0,1.56,-depth*.5-.18),Vector3(1.10,.89,.038),GLASS).material_override = _window
	for side: float in [-1,1]:
		var position := Vector3(side*width*.31,height*.48,-depth*.5-.115)
		_glazing(root,position,Vector2(minf(2.68,width*.23),1.32))
		var flank := Node3D.new()
		flank.position = Vector3(side*(width*.5+.12),height*.48,0)
		flank.rotation.y = -side*PI*.5
		root.add_child(flank)
		for z: float in [-depth*.27,depth*.27]:
			_glazing(flank,Vector3(z,0,0),Vector2(1.5,1.25))
	var fascia_y := minf(height-.30,door_height+.64)
	_box(root,Vector3(0,fascia_y,-depth*.5-.125),Vector3(minf(width*.76,7.1),.56,.17),roof)
	_sign(root,Vector3(0,fascia_y,-depth*.5-.225),title,.0075)

func _glazing(root: Node3D, at: Vector3, size: Vector2) -> void:
	_box(root,at,Vector3(size.x+.15,size.y+.15,.12),INK)
	_box(root,at+Vector3.FORWARD*.079,Vector3(size.x,size.y,.06),GLASS).material_override = _window
	_box(root,at+Vector3.FORWARD*.12,Vector3(.084,size.y,.049),INK)
	_box(root,at+Vector3.FORWARD*.12,Vector3(size.x,.067,.049),INK)

func _roof(root: Node3D, at: Vector3, width: float, depth: float, tint: Color, gable_color: Color) -> void:
	for side: float in [-1,1]:
		var roof := _box(root,at+Vector3(side*width*.25,.62,0),Vector3(width*.532,.16,depth),tint)
		roof.rotation.z = -side*.29
	_box(root,at+Vector3.UP*(.62+width*.072),Vector3(.26,.22,depth+.13),tint)
	for z: float in [-depth*.5,depth*.5]:
		for x: float in [-width*.5,width*.5]:
			_beam(root,at+Vector3(x,.57-width*.073,z),at+Vector3(0,.57+width*.073,z),.13,tint)
	var gables := SurfaceTool.new()
	gables.begin(Mesh.PRIMITIVE_TRIANGLES)
	for side: float in [-1,1]:
		var z := side*(depth-.91)*.5
		var triangle := [Vector3(-(width-.83)*.5,-.04,z),Vector3(0,.59+width*.067,z),
			Vector3((width-.83)*.5,-.04,z)]
		for i: int in ([0,1,2] if side > 0 else [2,1,0]):
			gables.add_vertex(triangle[i])
	gables.generate_normals()
	var infill := MeshInstance3D.new()
	infill.position = at
	infill.mesh = gables.commit()
	infill.material_override = _mat(gable_color)
	root.add_child(infill)

func _shelter(root: Node3D, title: String, tint: Color, transit: bool) -> void:
	_box(root,Vector3(0,.10,0),Vector3(8,.22,4.2),STONE)
	for x: float in [-3.6,3.6]:
		for z: float in [-1.8,1.5]:
			_box(root,Vector3(x,1.52,z),Vector3(.14,3.04,.14),INK)
	_box(root,Vector3(0,1.27,1.66),Vector3(7.45,2.48,.18),tint,true)
	_box(root,Vector3(0,2.99,-.04),Vector3(8.3,.20,4.15),tint)
	_box(root,Vector3(0,2.78,-2.16),Vector3(8.28,.39,.15),tint)
	_sign(root,Vector3(0,2.78,-2.28),title,.007)
	_bench(root,Vector3(0,.2,.89))
	if transit:
		_box(root,Vector3(-2.6,1.46,1.53),Vector3(.88,1.28,.06),PLASTER)
		_sign(root,Vector3(-2.60,1.46,1.46),"赤湾线\n驿馆 · 鱼市",.0035)

func _deck(root: Node3D, title: String, style: String) -> void:
	var tint := TIMBER if style == "dune" else STEEL
	_box(root,Vector3(0,.31,1.25),Vector3(12.0,.46,9.8),tint)
	for index: int in range(15):
		_box(root,Vector3(0,.56,-3.4+index*.66),Vector3(11.9,.084,.60),TIMBER)
	for side: float in [-1,1]:
		for z: float in [-2.8,1.3,5.6]:
			_box(root,Vector3(side*5.8,1.15,z),Vector3(.15,1.26,.14),INK)
		_box(root,Vector3(side*5.8,1.71,1.28),Vector3(.13,.12,8.7),tint)
	_box(root,Vector3(0,1.71,5.6),Vector3(11.7,.12,.15),tint)
	_bench(root,Vector3(0,.61,3.7))
	_sign(root,Vector3(0,1.55,5.62),title,.0082)
	if style == "pier":
		for x: float in [-3.6,3.6]:
			_box(root,Vector3(x,-.93,5.05),Vector3(.54,2.85,.53),INK)

func _bench(root: Node3D, at: Vector3) -> void:
	_box(root,at+Vector3.UP*.52,Vector3(2.8,.115,.57),TIMBER)
	_box(root,at+Vector3(0,.94,.26),Vector3(2.8,.32,.10),TIMBER)
	for x: float in [-1.09,1.09]:
		_box(root,at+Vector3(x,.27,0),Vector3(.15,.54,.46),INK)

func _tower(root: Node3D, at: Vector3, height: float) -> void:
	for x: float in [-1.64,1.64]:
		for z: float in [-1.64,1.64]:
			_beam(root,at+Vector3(x,0,z),at+Vector3(x*.28,height,z*.28),.14,STEEL)
	for lev: int in range(4):
		var y := height*float(lev)/4.0
		var next := y+height*.25
		var w := lerpf(1.64,.46,y/height)
		var top := lerpf(1.64,.46,next/height)
		for side: float in [-1,1]:
			_beam(root,at+Vector3(-w,y,side*w),at+Vector3(top,next,side*top),.09,RUST)
			_beam(root,at+Vector3(w,y,side*w),at+Vector3(-top,next,side*top),.09,RUST)
	_box(root,at+Vector3.UP*height,Vector3(1.94,.16,1.94),STEEL)
	for x: float in [-.61,.61]:
		_cylinder(root,at+Vector3(x,height+.9,0),.053,.063,1.8,PLASTER,12)

func _solar(root: Node3D, at: Vector3) -> void:
	var panel := _box(root,at,Vector3(4.04,.12,2.42),INK)
	panel.rotation.x = -.42
	for x: int in range(5):
		for z: int in range(3):
			_box(panel,Vector3((x-2)*.194,.57,(z-1)*.315),Vector3(.18,.10,.29),STEEL)
	_box(root,at-Vector3.UP*.88,Vector3(.143,1.75,.14),STEEL)

func _greenhouse(root: Node3D, at: Vector3) -> void:
	_box(root,at+Vector3.UP*.4,Vector3(4.0,.8,5.0),STONE)
	for side: float in [-1,1]:
		_box(root,at+Vector3(side*1.90,1.37,0),Vector3(.14,1.32,4.9),GLASS).material_override = _window
		for z: float in [-2.42,0,2.42]:
			_beam(root,at+Vector3(side*2.0,.44,z),at+Vector3(side*2.0,2.27,z),.10,STEEL)
			_beam(root,at+Vector3(side*2.0,2.27,z),at+Vector3(0,3.19,z),.10,STEEL)
		var pane := _box(root,at+Vector3(side*1.0,2.70,0),Vector3(2.22,.06,4.98),GLASS)
		pane.rotation.z = -side*.417
		pane.material_override = _window

func _tent(root: Node3D, at: Vector3, tint: Color) -> void:
	for side: float in [-1,1]:
		_box(root,at+Vector3(side*.83,.88,0),Vector3(2.34,.045,3.6),tint).rotation.z = -side*.79
		_beam(root,at+Vector3(side*1.62,.06,-1.8),at+Vector3(side*2.79,.08,-2.69),.029,INK)
	_box(root,at+Vector3(0,.05,0),Vector3(3.2,.12,3.55),TIMBER)

func _market_stall(root: Node3D, at: Vector3, tint: Color) -> void:
	for x: float in [-1.65,1.65]:
		for z: float in [-.84,.84]:
			_box(root,at+Vector3(x,1.22,z),Vector3(.10,2.44,.10),INK)
	_box(root,at+Vector3(0,.89,-.22),Vector3(3.6,.12,1.40),TIMBER)
	for stripe: int in range(9):
		_box(root,at+Vector3((stripe-4)*.44,2.48,-.18),
			Vector3(.44,.08,2.11),tint if stripe%2 == 0 else PLASTER).rotation.x = .14
	for x: float in [-1.2,0,1.2]:
		_box(root,at+Vector3(x,1.10,-.47),Vector3(.73,.31,.55),PINE)

func _crane(root: Node3D, at: Vector3) -> void:
	for side: float in [-1,1]:
		_beam(root,at+Vector3(side*2.33,0,0),at+Vector3(side*1.44,8.2,0),.34,TRIM)
		_beam(root,at+Vector3(side*2.26,.6,0),at+Vector3(-side*1.5,7.9,0),.19,RUST)
	_box(root,at+Vector3(-.9,8.20,0),Vector3(9.7,.43,.62),TRIM)
	_box(root,at+Vector3(-4.3,6.76,0),Vector3(.07,2.76,.07),INK)
	_box(root,at+Vector3(-4.3,5.31,0),Vector3(.47,.23,.43),STEEL)

func _container(root: Node3D, at: Vector3, tint: Color) -> void:
	_box(root,at+Vector3.UP*1.05,Vector3(3.05,2.10,6.08),tint,true)
	for side: float in [-1,1]:
		for i: int in range(12):
			_box(root,at+Vector3(side*1.53,1.05,(i-5.5)*.47),Vector3(.08,1.96,.12),tint.lightened(.09))

func _lighthouse(root: Node3D, at: Vector3) -> void:
	_cylinder(root,at+Vector3.UP*4.4,1.61,2.14,8.8,PLASTER)
	var structure := StaticBody3D.new()
	structure.position = at+Vector3.UP*4.4
	var collision := CollisionShape3D.new()
	var solid := CylinderShape3D.new()
	solid.height = 8.8
	solid.radius = 1.92
	collision.shape = solid
	structure.add_child(collision)
	root.add_child(structure)
	_cylinder(root,at+Vector3.UP*8.48,2.04,1.81,.47,RUST)
	_cylinder(root,at+Vector3.UP*9.60,1.53,1.70,1.91,GLASS,12).material_override = _window
	_cylinder(root,at+Vector3.UP*10.77,.20,1.90,.97,STEEL,12)
	_beacon = _box(root,at+Vector3.UP*9.67,Vector3(1.18,.24,.33),TRIM)
	_beacon.material_override = _window
	_lamp(root,at+Vector3.UP*9.6)

func _plant(east: East, planting: Node3D) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 83451
	var trees: Array[Transform3D] = []
	var stones: Array[Transform3D] = []
	var shrubs: Array[Transform3D] = []
	for route: Dictionary in east.roads.values():
		var points: PackedVector3Array = route.points
		for index: int in range(16,points.size()-13,8):
			var forward := (points[index+1]-points[index-1]).slide(Vector3.UP).normalized()
			for side: float in [-1,1]:
				var at := _at(points[index]+forward.cross(Vector3.UP)*side*rng.randf_range(15.0,54.0))
				if at.y < 2.0 or east.submerged(at) or _near_access(at,east):
					continue
				if _world.surface_at(at) != "草地 / 越野":
					continue
				var alpine := at.y > 139.0
				var shore := at.z > 815.0 or at.x > 4270.0
				var roll := rng.randf()
				var scale_factor := rng.randf_range(2.1,4.3) if (alpine or shore) else rng.randf_range(3.0,6.0)
				var pose := Transform3D(Basis(Vector3.UP,rng.randf_range(0,TAU)).scaled(Vector3.ONE*scale_factor),at)
				if alpine or (shore and roll < .44):
					stones.append(pose.scaled_local(Vector3(1.07,.72,1.04)))
				elif shore or roll < .23:
					shrubs.append(pose.scaled_local(Vector3.ONE*.22))
				else:
					trees.append(pose)
	planting._instances(planting.TREE,trees,480.0)
	planting._instances(planting.ROCK,stones,390.0)
	planting._instances(planting.BUSH,shrubs,125.0,true)

func _near_access(at: Vector3, east: East) -> bool:
	for stop: Dictionary in east.stops.values():
		if Vector2(at.x-stop.site.x,at.z-stop.site.z).length_squared() < 22.0*22.0:
			return true
		if Vector2(at.x-stop.access[-1].x,at.z-stop.access[-1].z).length_squared() < 15.0*15.0:
			return true
	return false

func _at(point: Vector3) -> Vector3:
	point.y = _world.height_at(point.x,point.z)
	return point

func _mat(tint: Color) -> StandardMaterial3D:
	if not _materials.has(tint):
		var material := StandardMaterial3D.new()
		material.albedo_color = tint
		material.roughness = .81
		material.metallic = .24 if tint in [INK,STEEL] else .02
		_materials[tint] = material
	return _materials[tint]

func _box(root: Node3D, at: Vector3, dimensions: Vector3, tint: Color, solid := false) -> MeshInstance3D:
	var model := MeshInstance3D.new()
	model.mesh = _cube
	model.material_override = _mat(tint)
	model.position = at
	model.scale = dimensions
	root.add_child(model)
	if solid:
		var body := StaticBody3D.new()
		body.add_to_group("large_building")
		var shape := BoxShape3D.new()
		shape.size = dimensions
		var collider := CollisionShape3D.new()
		collider.shape = shape
		body.position = at
		body.add_child(collider)
		root.add_child(body)
	return model

func _cylinder(root: Node3D, at: Vector3, top: float, bottom: float, height: float,
		tint: Color, segments := 24) -> MeshInstance3D:
	var model := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = top
	mesh.bottom_radius = bottom
	mesh.height = height
	mesh.radial_segments = segments
	model.mesh = mesh
	model.material_override = _mat(tint)
	model.position = at
	root.add_child(model)
	return model

func _beam(root: Node3D, a: Vector3, b: Vector3, width: float, tint: Color) -> void:
	var beam := _box(root, (a+b)*.5, Vector3(width,width,a.distance_to(b)), tint)
	var direction := (b-a).normalized()
	var up := Vector3.RIGHT if absf(direction.y) > .99 else Vector3.UP
	beam.basis = Basis.looking_at(direction,up) * Basis.from_scale(beam.scale)

func _sign(root: Node3D, at: Vector3, title: String, pixel: float) -> void:
	var text := Label3D.new()
	text.text = title
	text.position = at
	text.rotation.y = PI
	text.font = _font
	text.font_size = 56
	text.pixel_size = pixel
	text.outline_size = 0
	text.modulate = Color("#efe7cc")
	text.visibility_range_end = 110.0
	root.add_child(text)

func _lamp(root: Node3D, at: Vector3) -> void:
	var light := OmniLight3D.new()
	light.position = at
	light.light_color = Color("#ffd4a5")
	light.light_energy = 0.0
	light.omni_range = 12.8
	light.distance_fade_enabled = true
	light.distance_fade_begin = 105.0
	light.visible = false
	root.add_child(light)
	_lit_windows.append(light)
