extends Node3D

const North = preload("res://scripts/north_coast_routes.gd")
const SaltWater = preload("res://assets/coast/salt_pan.gdshader")
const Masonry = preload("res://assets/coast/harbor_masonry.gdshader")
const STONE_TEXTURE = preload("res://assets/coast/ground1_albedo.png")
const BUSH = preload("res://assets/environment/wild_rooibos_bush.glb")
const ROCK = preload("res://assets/environment/boulder_01.glb")
const GRASS = preload("res://assets/environment/grass_bermuda_01.glb")
const CREAM := Color("#d6c5a5")
const STEEL := Color("#344f55")
const WOOD := Color("#7a6751")
const OCHRE := Color("#b68443")
const RUST := Color("#905349")
const INK := Color("#303a40")
const SALT := Color("#e1dac8")

var _world: Node3D
var _props: Node3D
var _layout: North
var _batches := {}
var _lights: Dictionary[Light3D, float] = {}
var _glazing := StandardMaterial3D.new()
var _optic := StandardMaterial3D.new()
var _mill: Node3D
var _barge: Node3D
var _trolley: Node3D
var _hoist: Node3D
var _cables: Array[MeshInstance3D] = []
var _beacon: Node3D
var _windsock: Node3D
var _clock := 0.0
var _salt_office: Node3D

func build(world: Node3D, land: Node3D, props: Node3D) -> void:
	_world = world
	_props = props
	_layout = land.north
	_glazing.albedo_color = Color("#435e64")
	_glazing.roughness = .24
	_glazing.metallic = .25
	_glazing.emission_enabled = true
	_glazing.emission = Color("#f5bd79")
	_glazing.emission_energy_multiplier = 0.0
	_optic.albedo_color = Color("#b5a985")
	_optic.roughness = .18
	_optic.emission_enabled = true
	_optic.emission = Color("#ffda93")
	_optic.emission_energy_multiplier = 0.0
	_saltworks()
	_quay()
	_dispatch_shed()
	_pilot_station()
	_service_yard()
	_flush_boxes()
	if DisplayServer.get_name() == "headless":
		set_process(false)
	else:
		_planting()
		_process(0.0)

func _process(delta: float) -> void:
	_clock += delta
	_mill.rotation.z = _clock*.79
	_barge.position.y = sin(_clock*.62)*.11
	_barge.rotation.x = sin(_clock*.71)*.009
	_barge.rotation.z = sin(_clock*.58)*.003
	_trolley.position.z = -1.4+2.9*sin(_clock*.22)
	_hoist.position.y = -1.7+.72*cos(_clock*.28)
	for cable: MeshInstance3D in _cables:
		cable.scale.y = -_hoist.position.y
		cable.position.y = _hoist.position.y*.5
	_beacon.rotation.y = fposmod(_clock*.64, TAU)
	_windsock.rotation.y = -.7+sin(_clock*.45)*.28
	_windsock.rotation.z = .15+sin(_clock*2.4)*.09

func set_dusk(enabled: bool) -> void:
	set_night_level(float(enabled))

func set_night_level(level: float) -> void:
	_glazing.emission_energy_multiplier = .58 * level
	_optic.emission_energy_multiplier = 2.2 * level
	for lamp: Light3D in _lights:
		lamp.light_energy = _lights[lamp] * level
		lamp.visible = level > 0.0

func add_vignettes(life: Node3D) -> void:
	life.add_saltworks(_salt_office.global_transform, North.QUAY_WALL_FACE,
		North.QUAY_HEIGHT, _world.height_at)
	life.add_distant_light(_salt_office.to_global(Vector3(2.08, 1.71, 2.38)), life.LampKind.WINDOW, .85)
	for lamp: Light3D in _lights:
		life.add_distant_light(lamp.global_position, life.LampKind.STREET, .87)

func _track_night_lamp(lamp: Light3D) -> void:
	_lights[lamp] = lamp.light_energy
	lamp.light_energy = 0.0

func _saltworks() -> void:
	var colors: Array[Color] = [
		Color("#376b6c"), Color("#4f7c70"), Color("#9d7568"), Color("#aa8379"),
		Color("#5c7f76"), Color("#8c8663"), Color("#a0746f"), Color("#8c816a"),
	]
	for index: int in range(North.PONDS.size()):
		var pond := North.PONDS[index]
		var water := PlaneMesh.new()
		water.size = pond.size
		var material := ShaderMaterial.new()
		material.shader = SaltWater
		material.set_shader_parameter("brine",colors[index])
		material.set_shader_parameter("pond_size",pond.size)
		var center := pond.get_center()
		var surface: MeshInstance3D = _props._mesh(self,water,Vector3(center.x,North.BRINE_LEVEL,center.y),CREAM)
		surface.material_override = material
		surface.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_sluice(Vector2(center.x,pond.end.y+2.45) if index < 4 else Vector2(center.x,pond.position.y-2.55))

	var berm: StandardMaterial3D = _world.mats.dirt.duplicate()
	berm.albedo_color = Color("#b4a58a")
	_world.mats["salt_berm"] = berm
	_track(Vector2(1235,-587),Vector2(1440,-587),1.85,"salt_berm",.069)
	_track(Vector2(1235,-541.5),Vector2(1368,-541.5),1.7,"salt_berm",.069)
	_track(Vector2(1253,-506.5),Vector2(1448,-506.5),1.85,"salt_berm",.069)
	for x: float in [1278.0,1332.0,1389.0]:
		_track(Vector2(x,-587),Vector2(x,-542.4),1.7,"salt_berm",.073)
	for x: float in [1301.0,1356.0,1409.0]:
		_track(Vector2(x,-507),Vector2(x,-472),1.8,"salt_berm",.073)

	var hut := _frame("SaltworksOffice",Vector2(1376,-538),0.0)
	_salt_office = hut
	var frame := hut.transform
	_wall(hut,Vector3(0,1.45,0),Vector3(8.1,3.25,4.45),CREAM)
	_roof(frame,8.9,4.95,3.14,.69,STEEL)
	_glass(hut,Vector3(2.08,1.71,2.25),Vector3(2.19,1.38,.08),false)
	_part(frame,Vector3(-2.28,1.16,2.26),Vector3(1.23,2.32,.11),WOOD)
	_part(frame,Vector3(0,2.83,2.29),Vector3(5.1,.49,.13),STEEL)
	_props._label(hut,Vector3(0,2.83,2.38),0.0,"北 岸 盐 务 站",.011)
	_part(frame,Vector3(0,-.06,2.68),Vector3(8.4,.20,.81),WOOD)
	_track_night_lamp(_props._lamp(hut,Vector3(-2.3,2.52,2.55),Color("#ffd39d"),1.22,8.0,false))
	for row: int in range(3):
		_salt_heap(Vector2(1450+row*7.55,-563-row*2.6),4.3-row*.54,2.6-row*.33,row)
	_salt_heap(Vector2(1447,-548),3.0,1.57,4)
	# Raised drying trays cast a pattern under the roof beside the salt piles.
	for row: int in range(3):
		var rack := _frame("SaltDryingRack",Vector2(1454+row*3.9,-552.8),-.08)
		var shelf := rack.transform
		for x: float in [-1.40,1.40]:
			for z: float in [-1.03,1.03]:
				_part(shelf,Vector3(x,.36,z),Vector3(.15,.74,.15),STEEL)
		for slat: int in range(8):
			_part(shelf,Vector3(0,.72,-.98+slat*.28),Vector3(3.1,.09,.22),WOOD)
		_part(shelf,Vector3(0,.82,0),Vector3(2.16,.12,1.19),SALT)
	var pump := _frame("WindPump",Vector2(1280,-540),-.18)
	for side: float in [-1.0,1.0]:
		_beam(pump.transform,Vector3(side*1.26,-.22,0),Vector3(side*.25,7.05,0),.10,.13,STEEL)
		_beam(pump.transform,Vector3(0,-.22,side*1.36),Vector3(0,7.05,side*.25),.10,.13,STEEL)
	for tier: int in range(3):
		var y := .45+tier*2.17
		var cross := 1.21-tier*.31
		_beam(pump.transform,Vector3(-cross,y,0),Vector3(cross-.31,y+2.17,0),.075,.075,RUST)
		_beam(pump.transform,Vector3(cross,y,0),Vector3(-cross+.31,y+2.17,0),.075,.075,RUST)
		_part(pump.transform,Vector3(0,y,0),Vector3(cross*2.0,.10,.16),STEEL)
	_props._collider(pump,Vector3(0,2.0,0),Vector3(1.95,4.0,.95))
	_mill = Node3D.new()
	_mill.position = Vector3(0,7.25,.35)
	pump.add_child(_mill)
	_props._box(_mill,Vector3.ZERO,Vector3(.52,.52,.34),RUST)
	for index: int in range(14):
		var blade := Node3D.new()
		blade.rotation.z = TAU*index/14.0
		_mill.add_child(blade)
		_props._box(blade,Vector3(0,1.82,0),Vector3(.39,1.29,.054),CREAM if index%2 == 0 else RUST)
		_props._box(blade,Vector3(0,.75,0),Vector3(.059,1.15,.054),STEEL)
	_props._box(pump,Vector3(0,7.15,-1.45),Vector3(.13,.12,2.85),STEEL)
	_props._box(pump,Vector3(0,7.36,-2.69),Vector3(.065,.68,.84),RUST)

func _sluice(at: Vector2) -> void:
	var frame := Transform3D(Basis.IDENTITY,_ground(at))
	for x: float in [-.95,.95]:
		_part(frame,Vector3(x,.14,0),Vector3(.31,.82,2.7),CREAM)
		_part(frame,Vector3(x,.83,0),Vector3(.18,1.03,.29),STEEL)
	_part(frame,Vector3(0,.42,0),Vector3(1.83,.65,.12),WOOD)
	_part(frame,Vector3(0,1.26,0),Vector3(2.13,.15,.24),STEEL)
	_part(frame,Vector3(0,1.38,0),Vector3(.57,.07,.10),RUST)

func _salt_heap(at: Vector2, radius: float, height: float, phase: int) -> void:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var center := _ground(at)
	var crown := center+Vector3(radius*.16,height,-.35)
	var rim := PackedVector3Array()
	for index: int in range(16):
		var dir := Vector2.from_angle(TAU*index/16.0)
		var reach := radius*(.88+.13*cos(index*2.4+phase))
		var point := _ground(at+dir*Vector2(reach,reach*.73))
		point.y -= .13
		rim.append(point)
	for index: int in range(16):
		var a := rim[index]
		var b := rim[(index+1)%16]
		var shoulder := center.lerp(a,.56)+Vector3.UP*height*(.40+.09*sin(index*3.16+phase))
		var next_shoulder := center.lerp(b,.56)+Vector3.UP*height*(.40+.09*sin(((index+1)%16)*3.16+phase))
		_props._panel(surface,a,b,shoulder,next_shoulder)
		for point: Vector3 in [shoulder,next_shoulder,crown]:
			surface.add_vertex(point)
	surface.generate_normals()
	_props._mesh(self,surface.commit(),Vector3.ZERO,SALT).material_override = _masonry(SALT)

func _quay() -> void:
	var apron := North.QUAY_APRON
	var deck: StandardMaterial3D = _world.mats.asphalt.duplicate()
	deck.albedo_color = Color("#b4ada0")
	_world.mats["salt_quay_deck"] = deck
	var path := PackedVector3Array()
	for x: int in range(int(apron.position.x),int(apron.end.x)+1,2):
		path.append(_ground(Vector2(x,apron.get_center().y)))
	_world.City.road(_world,path,apron.size.y,"salt_quay_deck",.061,16)
	var edge := North.QUAY_EDGE
	var face := North.QUAY_WALL_FACE
	var middle := (edge+face)*.5
	var thickness := edge-face+.42
	var quay_wall: MeshInstance3D = _props._box(self,Vector3(1548,1.15,middle),Vector3(89.0,10.9,thickness),CREAM)
	quay_wall.material_override = _masonry(Color("#b0a38d"))
	_part(Transform3D.IDENTITY,Vector3(1548,6.43,middle),Vector3(89.1,.29,thickness+.32),CREAM)
	for x: int in range(1508,1591,7):
		_part(Transform3D.IDENTITY,Vector3(x,2.8,face-.32),Vector3(.36,4.97,.39),INK)
		_part(Transform3D.IDENTITY,Vector3(x,6.72,edge+.40),Vector3(.29,.21,.20),OCHRE)
		_part(Transform3D.IDENTITY,Vector3(x,6.84,edge+.40),Vector3(.43,.08,.25),INK)
	for x: float in [1515.0,1525.0,1580.0]:
		var foot := _ground(Vector2(x,-604))
		_part(Transform3D.IDENTITY,foot+Vector3.UP*2.75,Vector3(.14,5.5,.14),STEEL)
		_part(Transform3D.IDENTITY,foot+Vector3(0,5.42,-.34),Vector3(.49,.16,.85),STEEL)
		_track_night_lamp(_props._lamp(self,foot+Vector3(0,5.32,-.42),Color("#ffd0a2"),2.0,12.0,false))
	var shed := _frame("SaltFreightWarehouse",Vector2(1547,-574),PI)
	var frame := shed.transform
	_wall(shed,Vector3(0,2.74,0),Vector3(30.5,5.75,10.8),STEEL)
	_part(frame,Vector3(0,.56,0),Vector3(30.8,1.31,11.06),CREAM.darkened(.28))
	_roof(frame,31.7,11.9,5.48,1.49,INK)
	for x: float in [-10.3,0.0,10.3]:
		_part(frame,Vector3(x,1.55,5.48),Vector3(5.4,3.1,.14),INK)
		for rung: int in range(12):
			_part(frame,Vector3(x,.13+rung*.245,5.56),Vector3(5.28,.069,.08),STEEL.lightened(.14))
		_glass(shed,Vector3(x,3.67,5.48),Vector3(3.15,.72,.13),false)
	for x: float in [-15.1,-6.5,6.5,15.1]:
		_part(frame,Vector3(x,2.79,5.49),Vector3(.23,5.5,.23),CREAM.darkened(.16))
	_part(frame,Vector3(0,3.26,6.42),Vector3(30.75,.14,2.08),STEEL)
	_part(frame,Vector3(0,4.81,5.7),Vector3(12.6,.90,.21),INK)
	_props._label(shed,Vector3(0,4.80,5.84),0.0,"北 岸 盐 运 仓 库",.019)
	_track_night_lamp(_props._lamp(shed,Vector3(1,4.35,6.31),Color("#ffd4a8"),2.4,15.0,false))
	_container(Vector2(1518,-608),Color("#616f6b"),.0)
	_container(Vector2(1529,-608),RUST,.0)
	_container(Vector2(1529,-608),Color("#c0aa79"),2.68)
	_crane()
	_ship()

func _container(at: Vector2, color: Color, stack: float) -> void:
	var base := _ground(at)+Vector3.UP*stack
	var frame := Transform3D(Basis.IDENTITY,base)
	var size := Vector3(8.15,2.72,2.82)
	if is_zero_approx(stack):
		var carrier := Node3D.new()
		carrier.position = base
		add_child(carrier)
		_props._collider(carrier,Vector3.UP*1.33,size)
	_part(frame,Vector3.UP*1.33,size,color)
	for index: int in range(18):
		var x := -3.88+index*.456
		for side: float in [-1.0,1.0]:
			_part(frame,Vector3(x,1.34,side*1.45),Vector3(.102,2.52,.052),color.darkened(.17))
	for x: float in [-4.05,4.05]:
		for z: float in [-1.35,1.35]:
			_part(frame,Vector3(x,1.34,z),Vector3(.19,2.74,.21),color.lightened(.18))
		_part(frame,Vector3(x,1.36,0),Vector3(.20,2.47,.054),color.darkened(.25))
		for z: float in [-.91,-.27,.27,.91]:
			_part(frame,Vector3(x*1.025,1.36,z),Vector3(.088,2.2,.062),color.lightened(.25))
			_part(frame,Vector3(x*1.029,.84,z),Vector3(.11,.07,.27),STEEL)

func _dispatch_shed() -> void:
	var shed := _frame("QuayDispatch", Vector2(North.SERVICE_PICKUP.x, -612), 0.0)
	var frame := shed.transform
	_part(frame, Vector3(0,.05,0), Vector3(9.3,.23,4.3), CREAM.darkened(.22))
	_wall(shed, Vector3(0,1.21,-1.83), Vector3(8.8,2.53,.24), STEEL)
	_roof(frame, 9.5, 4.42, 2.72, .52, INK)
	for x: float in [-4.21, -.42, 4.21]:
		_wall(shed, Vector3(x,1.39,1.68), Vector3(.19,2.82,.19), STEEL)
		_part(frame, Vector3(x,.27,1.68), Vector3(.22,.48,.22), OCHRE)
		_beam(frame, Vector3(x,2.47,1.68), Vector3(x,2.71,.77), .11, .14, STEEL)
	_part(frame, Vector3(0,2.54,1.88), Vector3(8.64,.33,.18), STEEL)
	_part(frame, Vector3(1.73,2.53,2.00), Vector3(3.83,.41,.10), OCHRE.darkened(.38))
	_props._label(shed, Vector3(1.73,2.54,2.065), 0.0, "北 岸 取 件 棚", .009)
	_part(frame, Vector3(1.72,.99,-.74), Vector3(3.7,.19,1.18), WOOD)
	for x: float in [.13,3.3]:
		_part(frame, Vector3(x,.53,-.74), Vector3(.14,.98,1.03), STEEL)
	for index: int in range(4):
		_case(frame, Vector3(-3.22+float(index%2)*.93,.23+floorf(index/2.0)*.58,-.79),
			WOOD if index < 2 else OCHRE.darkened(.22))
	_case(frame, Vector3(2.44,1.09,-.7), STEEL.lightened(.13))
	_track_night_lamp(_props._lamp(shed, Vector3(1.74,2.58,1.14), Color("#ffd1a1"), 2.1, 9.0, false))
	for x: float in [1537.5,1546.5]:
		var bollard := _frame("DispatchBollard", Vector2(x,-605.4), 0.0)
		_wall(bollard, Vector3.UP*.365, Vector3(.16,.77,.16), OCHRE)
		_part(bollard.transform, Vector3.UP*.52, Vector3(.166,.13,.166), INK)

func _case(frame: Transform3D, bottom: Vector3, paint: Color) -> void:
	_part(frame, bottom+Vector3.UP*.26, Vector3(.84,.52,.65), paint)
	_part(frame, bottom+Vector3.UP*.521, Vector3(.87,.071,.68), paint.lightened(.11))
	for x: float in [-.29,.29]:
		_part(frame, bottom+Vector3(x,.267,.329), Vector3(.073,.44,.021), INK)
		_part(frame, bottom+Vector3(x,.467,.345), Vector3(.109,.11,.026), CREAM.darkened(.25))

func _crane() -> void:
	var crane := _frame("QuayGantry",Vector2(1584,-610),0.0)
	var frame := crane.transform
	for x: float in [-4.1,4.1]:
		for z: float in [-3.07,4.71]:
			_wall(crane,Vector3(x,.35,z),Vector3(1.43,.93,1.43),INK)
			_beam(frame,Vector3(x,.42,z),Vector3(x*.81,12.7,z),.44,.60,OCHRE)
		for z: float in [-3.45,4.45]:
			_part(frame,Vector3(x*.81,12.6,z-1.65),Vector3(.29,.97,8.9),OCHRE)
		_beam(frame,Vector3(x,1.8,4.68),Vector3(x*.8,7.5,-3.03),.20,.23,RUST)
		_beam(frame,Vector3(x,1.8,-3.03),Vector3(x*.8,7.5,4.68),.20,.23,RUST)
	for z: float in [-8.3,-5.24,-2.18,.88,3.94,6.54]:
		_part(frame,Vector3(0,12.6,z),Vector3(6.95,.32,.47),RUST)
	_part(frame,Vector3(3.87,10.37,2.22),Vector3(1.9,2.01,2.30),CREAM)
	_glass(crane,Vector3(3.75,10.67,1.04),Vector3(1.53,1.19,.084),true)
	_trolley = Node3D.new()
	_trolley.position.y = 12.05
	crane.add_child(_trolley)
	_props._box(_trolley,Vector3.ZERO,Vector3(3.8,.51,1.40),INK)
	for x: float in [-.68,.68]:
		_cables.append(_props._box(_trolley,Vector3(x,-.5,0),Vector3(.04,1.0,.04),INK))
	_hoist = Node3D.new()
	_trolley.add_child(_hoist)
	_props._box(_hoist,Vector3(0,-.02,0),Vector3(2.65,.24,1.20),OCHRE)
	_props._box(_hoist,Vector3(0,-.65,0),Vector3(2.51,1.05,1.07),WOOD)
	for x: float in [-.92,.92]:
		_props._box(_hoist,Vector3(x,-.64,.55),Vector3(.13,1.04,.08),OCHRE)
	_track_night_lamp(_props._lamp(crane,Vector3(2.5,11.65,-3.24),Color("#ffd3a2"),3.2,17.0,false))

func _ship() -> void:
	_barge = Node3D.new()
	_barge.name = "SaltFreighter"
	_barge.position = Vector3(1558,0,-626.7)
	add_child(_barge)
	var sheer: Array[Vector2] = [
		Vector2(20.5,0), Vector2(13.6,3.12), Vector2(5.1,3.94), Vector2(-13.4,3.91),
		Vector2(-17.1,2.89), Vector2(-17.1,-2.89), Vector2(-13.4,-3.91), Vector2(5.1,-3.94),
		Vector2(13.6,-3.12),
	]
	_hull_band(sheer,-.95,.76,.58,.95,RUST)
	_hull_band(sheer,.76,3.73,.95,1.0,STEEL)
	_hull_band(sheer,3.73,4.13,1.0,1.0,CREAM)
	var deck := SurfaceTool.new()
	deck.begin(Mesh.PRIMITIVE_TRIANGLES)
	for index: int in range(sheer.size()):
		var a := sheer[index]
		var b := sheer[(index+1)%sheer.size()]
		for point: Vector3 in [Vector3(0,4.10,0),Vector3(a.x,4.10,a.y),Vector3(b.x,4.10,b.y)]:
			deck.add_vertex(point)
	deck.generate_normals()
	_props._mesh(_barge,deck.commit(),Vector3.ZERO,WOOD)
	_props._box(_barge,Vector3(-11.5,5.2,0),Vector3(7.9,2.16,5.98),CREAM)
	_props._box(_barge,Vector3(-9.66,7.20,0),Vector3(4.56,2.12,5.31),CREAM)
	_props._box(_barge,Vector3(-9.44,8.34,0),Vector3(5.35,.21,5.94),STEEL)
	for z: float in [-1.64,0.0,1.64]:
		var window: MeshInstance3D = _props._box(_barge,Vector3(-7.33,7.39,z),Vector3(.096,1.03,1.40),STEEL)
		window.material_override = _glazing
		var aft: MeshInstance3D = _props._box(_barge,Vector3(-11.99,7.39,z),Vector3(.096,.78,1.23),STEEL)
		aft.material_override = _glazing
	for z: float in [-2.69,2.69]:
		var window: MeshInstance3D = _props._box(_barge,Vector3(-9.88,7.37,z),Vector3(2.62,1.04,.10),STEEL)
		window.material_override = _glazing
	_props._box(_barge,Vector3(-11.36,9.85,0),Vector3(.13,3.16,.13),INK)
	_props._box(_barge,Vector3(-11.36,10.57,0),Vector3(.14,.13,3.17),STEEL)
	for side: float in [-1.0,1.0]:
		for x: float in [-14.2,-11.2,-8.2,-5.2,-2.2,.8,3.8,6.8,9.8,12.8]:
			_props._box(_barge,Vector3(x,4.49,side*3.12),Vector3(.065,.74,.071),CREAM)
		_props._box(_barge,Vector3(-.66,4.84,side*3.12),Vector3(27.12,.06,.064),CREAM)
	for x: float in [-13.3,-7.7,-2.0,3.1,8.7]:
		var tire := TorusMesh.new()
		tire.inner_radius = .30
		tire.outer_radius = .56
		tire.rings = 16
		tire.ring_segments = 10
		var fender: MeshInstance3D = _props._mesh(_barge,tire,Vector3(x,2.49,4.0),INK)
		fender.rotation.x = PI*.5
	for x: float in [-.62,7.89]:
		_props._box(_barge,Vector3(x,4.25,0),Vector3(7.53,.30,5.12),INK)
		_props._box(_barge,Vector3(x,4.55,0),Vector3(7.36,.29,4.94),RUST)
		for rib: int in range(6):
			_props._box(_barge,Vector3(x-3.33+rib*1.32,4.71,0),Vector3(.15,.12,4.91),RUST.darkened(.18))
	_props._label(_barge,Vector3(10.2,3.1,3.5),.16,"盐 运 07",.015)

func _hull_band(ring: Array[Vector2], lower: float, upper: float, foot: float, lip: float, color: Color) -> void:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for index: int in range(ring.size()):
		var a := ring[index]
		var b := ring[(index+1)%ring.size()]
		_props._panel(surface,Vector3(a.x,lower,a.y*foot),Vector3(b.x,lower,b.y*foot),
			Vector3(a.x,upper,a.y*lip),Vector3(b.x,upper,b.y*lip))
	surface.generate_normals()
	_props._mesh(_barge,surface.commit(),Vector3.ZERO,color)

func _pilot_station() -> void:
	var site := North.PILOT_STATION
	var tower := _frame("PilotStation",Vector2(site.x,site.z),0.0)
	var wall := _masonry(CREAM)
	_cylinder(tower,Vector3.UP*.37,3.55,3.55,.92,CREAM.darkened(.2),24).material_override = wall
	_cylinder(tower,Vector3.UP*5.55,2.32,3.15,10.45,CREAM,24).material_override = wall
	for y: float in [1.16,4.86,8.79]:
		var radius := 3.18-(y-.36)*.079
		_cylinder(tower,Vector3.UP*y,radius,radius+.04,.19,CREAM.darkened(.23),24)
	_cylinder(tower,Vector3.UP*10.75,3.38,2.62,.86,RUST,24)
	_cylinder(tower,Vector3.UP*11.19,3.46,3.46,.25,INK,24)
	_cylinder(tower,Vector3.UP*11.52,2.12,2.49,.53,RUST,16)
	_cylinder(tower,Vector3.UP*12.57,2.03,2.03,1.68,STEEL,12).material_override = _glazing
	_cylinder(tower,Vector3.UP*13.50,2.38,2.39,.26,RUST,16)
	_cylinder(tower,Vector3.UP*14.34,.56,2.42,1.50,STEEL,16)
	_cylinder(tower,Vector3.UP*15.31,.058,.112,1.13,INK,12)
	_part(tower.transform,Vector3(0,1.40,3.02),Vector3(1.27,2.14,.20),STEEL)
	_glass(tower,Vector3(0,7.01,2.67),Vector3(.55,1.03,.13),false)
	for index: int in range(16):
		var angle := TAU*index/16.0
		var along := Vector3(sin(angle),0,cos(angle))
		_part(tower.transform,along*3.24+Vector3.UP*11.64,Vector3(.072,.92,.072),STEEL)
		var next := Vector3(sin(angle+TAU/16.0),0,cos(angle+TAU/16.0))
		_beam(tower.transform,along*3.24+Vector3.UP*12.09,next*3.24+Vector3.UP*12.09,.08,.08,STEEL)
		if index%2 == 0:
			_part(tower.transform,along*2.04+Vector3.UP*12.67,Vector3(.12,1.65,.12),RUST)
	var body := StaticBody3D.new()
	body.add_to_group("large_building")
	var collision := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = 3.16
	shape.height = 11.25
	collision.shape = shape
	collision.position.y = 5.3
	body.add_child(collision)
	tower.add_child(body)
	_beacon = Node3D.new()
	_beacon.position.y = 12.58
	tower.add_child(_beacon)
	var lens := _cylinder(_beacon,Vector3(0,0,-1.98),.58,.58,.15,CREAM,20)
	lens.rotation.x = PI*.5
	lens.material_override = _optic
	var lamp := SpotLight3D.new()
	lamp.position.z = -2.18
	lamp.rotation.x = -.15
	lamp.light_color = Color("#ffddaf")
	lamp.light_energy = 4.6
	lamp.spot_range = 100.0
	lamp.spot_angle = 10.0
	lamp.hide()
	_beacon.add_child(lamp)
	_track_night_lamp(lamp)
	var office := _frame("PilotOffice",Vector2(site.x+8.7,site.z-2.6),.16)
	_wall(office,Vector3.UP*1.44,Vector3(9.1,3.11,5.8),CREAM)
	_roof(office.transform,9.7,6.18,3.0,.83,STEEL)
	_glass(office,Vector3(-2.55,1.58,2.94),Vector3(2.35,1.19,.13),false)
	_glass(office,Vector3(2.88,1.58,2.94),Vector3(2.03,1.19,.13),false)
	_part(office.transform,Vector3(.4,1.10,2.94),Vector3(1.48,2.24,.17),STEEL)
	_part(office.transform,Vector3(.2,2.72,2.973),Vector3(6.51,.49,.14),RUST)
	_props._label(office,Vector3(.2,2.72,3.07),0.0,"灯 岬 引 航 站",.013)
	_track_night_lamp(_props._lamp(office,Vector3(.46,2.52,3.22),Color("#ffd3a6"),1.37,8.5,false))
	var bench := _frame("PilotLookoutBench",Vector2(1732,-640),-.47)
	for x: float in [-1.0,1.0]:
		_part(bench.transform,Vector3(x,.19,0),Vector3(.22,.46,.57),STEEL)
		_part(bench.transform,Vector3(x,.60,-.23),Vector3(.087,.85,.12),STEEL)
	for row: int in range(3):
		_part(bench.transform,Vector3(0,.44,-.20+row*.19),Vector3(2.6,.096,.16),WOOD)
		_part(bench.transform,Vector3(0,.64+row*.15,-.24),Vector3(2.6,.11,.09),WOOD)

func _service_yard() -> void:
	var concrete: StandardMaterial3D = _world.mats.asphalt.duplicate()
	concrete.albedo_color = Color("#aca698")
	_world.mats["pilot_yard"] = concrete
	var apron: PackedVector3Array = _layout.service_apron
	var paving: PackedVector3Array = _world.mainland._drape(apron, 0.0)
	_world.City.road(_world, paving, 11.4, "pilot_yard", .109, 10)
	_world.pullouts.append({"points":paving, "width":11.4, "dirt":false})
	var service := _frame("PilotServiceRoom", Vector2(1742.5,-642.2),-.12)
	var frame := service.transform
	var front: MeshInstance3D = _props._box(service, Vector3(0,1.16,0), Vector3(5.6,2.58,3.85), CREAM)
	front.material_override = _masonry(CREAM.darkened(.10))
	var footing: MeshInstance3D = _props._box(service, Vector3(0,-.58,0), Vector3(5.66,1.08,3.91), CREAM)
	footing.material_override = _masonry(CREAM.darkened(.27))
	_props._collider(service, Vector3(0,1.16,0), Vector3(5.6,2.58,3.85))
	_roof(frame, 6.12, 4.36, 2.59, .55, STEEL)
	_part(frame, Vector3(-.95,1.15,1.95), Vector3(2.98,2.30,.10), INK)
	for slat: int in range(10):
		_part(frame, Vector3(-.95,.17+slat*.214,2.01), Vector3(2.85,.063,.056), STEEL.lightened(.18))
	_glass(service, Vector3(1.79,1.52,1.96), Vector3(1.11,.93,.11), false)
	_part(frame, Vector3(-.30,2.43,2.08), Vector3(4.28,.41,.12), STEEL)
	_props._label(service, Vector3(-.30,2.43,2.17), 0.0, "引 航 通 讯", .010)
	_track_night_lamp(_props._lamp(service, Vector3(-.55,2.30,2.4), Color("#ffd6a5"), 1.85, 9.0, false))

	var fender := _frame("ServiceBerthFender", Vector2(North.SERVICE_BERTH.x,-641.0),0.0)
	var bumper := Vector3(3.60,.57,.30)
	_wall(fender, Vector3.UP*.40, bumper, STEEL)
	for stripe: int in range(7):
		var band := Transform3D(Basis(Vector3.BACK,-.37),Vector3(-1.43+stripe*.48,.42,.158))
		_part(fender.transform*band, Vector3.ZERO, Vector3(.18,.51,.023), OCHRE)
	for x: float in [-1.65,1.65]:
		_part(fender.transform, Vector3(x,.38,0), Vector3(.22,1.13,.40), STEEL)
		_part(fender.transform, Vector3(x,.92,.22), Vector3(.15,.17,.08), OCHRE)

	var mast := _frame("CapeWindsock", Vector2(1756.5,-625.4),0.0)
	_wall(mast, Vector3.UP*.25, Vector3(.55,.59,.55), STEEL)
	_cylinder(mast, Vector3.UP*2.82, .057, .084, 5.64, STEEL, 12)
	_cylinder(mast, Vector3.UP*5.67, .15, .11, .28, INK, 12)
	_windsock = Node3D.new()
	_windsock.position.y = 5.48
	mast.add_child(_windsock)
	for index: int in range(5):
		var radius := .36-.052*index
		var sleeve := _cylinder(_windsock, Vector3(.28+index*.38,0,0), radius, radius-.052,
			.382, RUST.lightened(.12) if index%2 == 0 else CREAM, 16)
		sleeve.rotation.z = PI*.5

func _track(from: Vector2, to: Vector2, width: float, material: String, lift: float) -> void:
	var path := PackedVector3Array()
	var steps := ceili(from.distance_to(to)/2.0)
	for index: int in range(steps+1):
		path.append(_ground(from.lerp(to,float(index)/steps)))
	_world.City.road(_world,path,width,material,lift,3)

func _planting() -> void:
	var shrubs: Array[Transform3D] = []
	var rocks: Array[Transform3D] = []
	var sedge: Array[Transform3D] = []
	var rng := RandomNumberGenerator.new()
	rng.seed = 19658
	for index: int in range(156):
		var cape := index < 105
		var point := Vector2(rng.randf_range(1632,1819),rng.randf_range(-665,-550)) if cape else \
			Vector2(rng.randf_range(1170,1500),rng.randf_range(-600,-466))
		var at := _ground(point)
		if at.y < 2.9 or point.distance_to(Vector2(North.PILOT_STATION.x,North.PILOT_STATION.z)) < 21.0 \
				or _layout.submerged(at) or _near_road(at):
			continue
		var chance := rng.randf()
		var size := rng.randf_range(.54,1.13)
		var pose := Transform3D(Basis(Vector3.UP,rng.randf_range(0,TAU)).scaled(Vector3.ONE*size),at)
		if cape and chance < .42:
			rocks.append(pose.scaled_local(Vector3.ONE*2.2))
		elif chance > .24:
			shrubs.append(pose)
	for index: int in range(14):
		var at := Vector3(1609+index*.47,-.5+index*.036, -625-index*1.91)
		var size := rng.randf_range(2.0,3.5)
		rocks.append(Transform3D(Basis(Vector3.UP,rng.randf_range(0,TAU)).scaled(Vector3.ONE*size),at))
	for index: int in range(205):
		var pond: Rect2 = North.PONDS[index%North.PONDS.size()]
		var edge := pond.position.y if index%3 == 0 else pond.end.y
		var at := _ground(Vector2(pond.position.x+rng.randf_range(1.0,pond.size.x-1.0),
			edge+(-1.0 if index%3 == 0 else 1.0)*rng.randf_range(1.0,4.9)))
		if at.y < 3.15 or _near_road(at):
			continue
		var size := rng.randf_range(.76,1.75)
		sedge.append(Transform3D(Basis(Vector3.UP,rng.randf_range(0,TAU)).scaled(Vector3(size,size*1.9,size)),at))
	_props._instances(BUSH,shrubs,190.0,true)
	_props._instances(ROCK,rocks,420.0)
	_props._instances(GRASS,sedge,154.0,true)

func _near_road(at: Vector3) -> bool:
	if _world.route_distance(at,_layout.service_apron) < 8.5:
		return true
	for route: Dictionary in _layout.roads.values():
		if _world.route_distance(at,route.points) < float(route.width)*.5+3.2:
			return true
	for stop: Dictionary in _layout.stops.values():
		if _world.route_distance(at,stop.access) < 5.9:
			return true
	return false

func _frame(title: String, at: Vector2, yaw: float) -> Node3D:
	var site := Node3D.new()
	site.name = title
	site.transform = Transform3D(Basis(Vector3.UP,yaw),_ground(at))
	add_child(site)
	return site

func _ground(at: Vector2) -> Vector3:
	return Vector3(at.x,_world.height_at(at.x,at.y),at.y)

func _masonry(color: Color) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = Masonry
	material.set_shader_parameter("stone",STONE_TEXTURE)
	material.set_shader_parameter("plaster",color)
	return material

func _cylinder(parent: Node3D, at: Vector3, top: float, bottom: float, height: float,
		color: Color, sides: int) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = top
	mesh.bottom_radius = bottom
	mesh.height = height
	mesh.radial_segments = sides
	mesh.rings = 1
	return _props._mesh(parent,mesh,at,color)

func _roof(frame: Transform3D, width: float, depth: float, eave: float, rise: float, color: Color) -> void:
	var pitch := atan2(rise,depth*.5)
	for side: float in [-1.0,1.0]:
		var slope := Transform3D(Basis(Vector3.RIGHT,side*pitch),Vector3(0,eave+rise*.5,side*depth*.25))
		var slant := Vector2(depth*.5,rise).length()+.13
		_part(frame*slope,Vector3.ZERO,Vector3(width,.14,slant),color)
		for index: int in range(ceili(width/.68)):
			_part(frame*slope,Vector3(-width*.5+index*.68,.087,0),Vector3(.045,.051,slant),color.lightened(.14))
		# Close the triangular end walls underneath the standing seam.
		for end: float in [-1.0,1.0]:
			var surface := SurfaceTool.new()
			surface.begin(Mesh.PRIMITIVE_TRIANGLES)
			var x := end*(width*.5-.35)
			var a := frame*Vector3(x,eave-.18,0)
			var b := frame*Vector3(x,eave-.18,side*(depth*.5-.25))
			var peak := frame*Vector3(x,eave+rise-.12,0)
			for point: Vector3 in [a,b,peak,peak,b,a]:
				surface.add_vertex(point)
			surface.generate_normals()
			_props._mesh(self,surface.commit(),Vector3.ZERO,color)
	_part(frame,Vector3(0,eave+rise+.024,0),Vector3(width,.13,.25),color)

func _glass(parent: Node3D, at: Vector3, size: Vector3, reverse: bool) -> void:
	_part(parent.transform,at+Vector3.BACK*(.058 if reverse else -.058),Vector3(size.x+.19,size.y+.17,.073),INK)
	var pane: MeshInstance3D = _props._box(parent,at,size,STEEL)
	pane.material_override = _glazing
	_part(parent.transform,at+Vector3(0,0,-.068 if reverse else .068),Vector3(.05,size.y,.045),CREAM.darkened(.2))

func _wall(parent: Node3D, at: Vector3, size: Vector3, color: Color) -> void:
	_part(parent.transform,at,size,color)
	_props._collider(parent,at,size)

func _beam(frame: Transform3D, a: Vector3, b: Vector3, width: float, height: float, color: Color) -> void:
	var member := Transform3D(Basis.looking_at((b-a).normalized()),(a+b)*.5)
	_part(frame*member,Vector3.ZERO,Vector3(width,height,a.distance_to(b)),color)

func _part(frame: Transform3D, at: Vector3, size: Vector3, color: Color) -> void:
	var pose := frame*Transform3D(Basis.from_scale(size),at)
	var cell := Vector2i(floori(pose.origin.x/64.0),floori(pose.origin.z/64.0))
	var key := [cell,color]
	if not _batches.has(key):
		_batches[key] = []
	_batches[key].append(pose)

func _flush_boxes() -> void:
	var mesh := BoxMesh.new()
	for key: Array in _batches:
		var transforms: Array = _batches[key]
		var multi := MultiMesh.new()
		multi.transform_format = MultiMesh.TRANSFORM_3D
		multi.mesh = mesh
		multi.instance_count = transforms.size()
		for i: int in range(transforms.size()):
			multi.set_instance_transform(i,transforms[i])
		var node := MultiMeshInstance3D.new()
		node.multimesh = multi
		var material := StandardMaterial3D.new()
		material.albedo_color = key[1]
		material.roughness = .78
		node.material_override = material
		add_child(node)
	_batches.clear()
