extends Node3D

const Inland = preload("res://scripts/inland_routes.gd")
const LightProp = preload("res://scripts/roadside_obstacle.gd")
const RiverShader = preload("res://assets/coast/inland_river.gdshader")
const RiverBed = preload("res://assets/surfaces/aerial_rocks_02_color.jpg")
const MILL_CAFE := Vector2(1231, -171)
const STEEL := Color("#3f5255")
const PLASTER := Color("#b7ac96")
const STONE := Color("#858477")
const WOOD := Color("#79644e")
const GREEN := Color("#56654b")
const CLAY := Color("#9a5845")
const OCHRE := Color("#b39252")
const INK := Color("#303a3c")
const GRANARY_BRICK := Color("#8a6655")
const CELL_SIZE := 64.0

var _world: Node3D
var _land: Node3D
var _props: Node3D
var _layout: Inland
var _batches: Dictionary = {}
var _river_material: ShaderMaterial
var _market_lamps := PackedVector3Array()

func build(world: Node3D, land: Node3D, props: Node3D) -> void:
	_world = world
	_land = land
	_props = props
	_layout = land.inland
	_prepare_surfaces()
	_town()
	_farm()
	_river_water()
	_sluice()
	_river_bend()
	_quarry()
	_granite_view()
	_flush_boxes()
	if DisplayServer.get_name() != "headless":
		_planting()

func set_night_level(level: float) -> void:
	_river_material.set_shader_parameter(&"night_reflection", level)

func add_vignette(life: Node3D) -> void:
	var cafe := Transform3D(Basis(Vector3.UP, -PI * .5), _ground(MILL_CAFE))
	life.add_mill_market(_world.global_transform * cafe, _bay("mill_market"), _world.height_at)
	for at: Vector3 in _market_lamps:
		life.add_distant_light(_world.to_global(at), life.LampKind.STREET, .76)
	for child: Node3D in _props.get_children().filter(func(node): return node is Node3D):
		if not Rect2(1227, -193, 25, 80).has_point(Vector2(child.position.x, child.position.z)):
			continue
		for window: Node in child.get_children():
			if window is MeshInstance3D and window.material_override == _props._window_glass:
				life.add_distant_light(child.to_global(window.position + Vector3.BACK * .09),
					life.LampKind.WINDOW, .67)

func _town() -> void:
	var center := _bay("mill_market")
	_apron(Vector2(center.x-5.0,center.z-10.0),Vector2(center.x-5.0,center.z+10.0),13.0)
	_apron(Vector2(1224.9,-197.0),Vector2(1226.5,-114.0),3.3)
	_apron(Vector2(1210.0,-192.0),Vector2(1212.0,-144.0),2.8)
	for house: Array in [
		[Vector2(1229,-187),11.4,9.5,Color("#cfb99a"),CLAY,"石磨粮行"],
		[MILL_CAFE,12.6,9.0,Color("#bfc3a8"),STEEL,"河谷咖啡"],
		[Vector2(1230,-154),11.0,8.2,Color("#d6c3a9"),CLAY,""],
		[Vector2(1231,-138),12.4,9.1,Color("#b0b4a5"),GREEN,"石磨邮局"],
		[Vector2(1233,-118),13.2,10.3,Color("#b9a38a"),INK,""],
		[Vector2(1249,-180),12.0,9.7,Color("#b8ad9a"),GREEN,""],
	]:
		_props._cottage(house[0],house[1],house[2],house[3],house[4],house[5],-PI*.5)
	_granary()
	_props._market_stall(Vector2(center.x-7.0,center.z-6.5),CLAY,"山货")
	_props._market_stall(Vector2(center.x-8.0,center.z+4.3),GREEN,"果蔬")
	_repair_shop()
	for z: float in [-188.0,-165.0,-140.0,-115.0]:
		_market_lamps.append(_street_light(Vector2(1223.1+(z+188.0)*.045,z)))
	var plinth := _ground(Vector2(1197,-172))
	var wheel := CylinderMesh.new()
	wheel.height = .46
	wheel.top_radius = 1.44
	wheel.bottom_radius = 1.44
	wheel.radial_segments = 24
	var millstone: MeshInstance3D = _props._mesh(self,wheel,plinth+Vector3.UP*1.46,STONE)
	millstone.rotation.z = PI*.5
	_box_at(plinth+Vector3.UP*.31,Vector3(1.9,.62,2.8),STONE)
	_box_at(plinth+Vector3(0,1.41,0),Vector3(.54,.31,.31),INK)
	_board(Vector2(1199,-183),-PI*.5,"石磨镇市集",GREEN,4.5)
	for z: float in [-193.8,-180.4,-159.8,-146.9,-127.7,-112.6]:
		var foot := _ground(Vector2(1225+(z+190.0)*.014,z))
		_box_at(foot+Vector3.UP*.32,Vector3(.80,.64,1.34),STONE)
		_box_at(foot+Vector3.UP*.68,Vector3(.81,.09,1.32),GREEN)
	_power_line([Vector2(1200,-194),Vector2(1206,-176),Vector2(1210,-132),Vector2(1209,-97)])

func _granary() -> void:
	var house := _frame(Vector2(1249,-153),-PI*.5,"MillGranary")
	var frame := house.transform
	_solid(frame,Vector3(0,3.46,0),Vector3(18.0,6.92,11.5),GRANARY_BRICK)
	_place(frame,Vector3(0,.19,0),Vector3(18.35,1.25,11.83),STONE)
	var span := Vector2(6.1,1.43)
	for side: float in [-1.0,1.0]:
		var slope := Transform3D(Basis(Vector3.RIGHT,side*span.angle()),Vector3(0,7.59,side*3.0))
		_place(frame*slope,Vector3.ZERO,Vector3(18.9,.21,span.length()),STEEL)
		for offset: int in range(-9,10):
			_place(frame*slope,Vector3(offset,.12,0),Vector3(.041,.052,span.length()),INK)
	_place(frame,Vector3(0,8.36,0),Vector3(18.85,.12,.27),STEEL)
	_place(frame,Vector3(0,2.98,5.83),Vector3(18.0,.15,.19),PLASTER)
	for x: float in [-8.1,-4.1,0.0,4.1,8.1]:
		_place(frame,Vector3(x,3.50,5.854),Vector3(.42,6.9,.28),GRANARY_BRICK.lightened(.13))
	for x: float in [-6.13,-2.04,2.04,6.13]:
		_place(frame,Vector3(x,4.78,5.89),Vector3(2.43,1.92,.25),STONE)
		_place(frame,Vector3(x,4.78,6.02),Vector3(2.1,1.61,.11),INK)
		for dx: float in [-.68,0.0,.68]:
			_place(frame,Vector3(x+dx,4.78,6.09),Vector3(.048,1.64,.05),STONE)
		_place(frame,Vector3(x,4.80,6.10),Vector3(2.13,.067,.049),STONE)
		_place(frame,Vector3(x,6.89,5.93),Vector3(.26,.31,.87),WOOD)
	_place(frame,Vector3(0,6.20,6.02),Vector3(8.8,1.04,.12),INK)
	_props._label(house,Vector3(0,6.23,6.10),0.0,"石 磨 粮 仓",.017)
	_solid(frame,Vector3(0,.36,6.36),Vector3(9.75,.72,1.36),STONE)
	_place(frame,Vector3(0,1.49,5.81),Vector3(3.98,2.98,.15),STEEL)

func _power_line(positions: Array[Vector2]) -> void:
	var prior := Vector3.ZERO
	for at: Vector2 in positions:
		var foot := _ground(at)
		_solid(Transform3D(Basis.IDENTITY,foot),Vector3.UP*3.26,Vector3(.15,6.52,.17),WOOD)
		var tip := foot+Vector3.UP*6.22
		_box_at(tip,Vector3(1.19,.08,.09),WOOD)
		if not prior.is_zero_approx():
			for x: float in [-.48,.48]:
				var last := prior+Vector3.RIGHT*x
				for step: int in range(1,7):
					var t := step/6.0
					var next := prior.lerp(tip,t)+Vector3(x,-sin(PI*t)*.48,0)
					_beam(last,next,.025,.025,INK)
					last = next
		prior = tip

func _repair_shop() -> void:
	var shop := _frame(Vector2(1195,-84),PI*.5,"MillMotorWorkshop")
	_apron(Vector2(1199,-89.5),Vector2(1213,-89.5),17.5)
	var frame := shop.transform
	_place(frame,Vector3(0,3.9,0),Vector3(14.8,.22,9.2),STEEL)
	for offset: float in [-6.9,6.9]:
		_solid(frame,Vector3(offset,1.95,0),Vector3(.4,3.9,8.7),PLASTER)
	_solid(frame,Vector3(0,1.95,-4.15),Vector3(13.8,3.9,.38),STONE)
	_solid(frame,Vector3(0,1.85,3.84),Vector3(.40,3.7,.50),STEEL)
	_place(frame,Vector3(0,3.47,4.43),Vector3(14.25,.83,.27),STEEL)
	_props._label(shop,Vector3(0,3.46,4.60),0.0,"石磨机车维修",.015)
	_place(frame,Vector3(-3.52,2.94,3.83),Vector3(5.7,1.23,.13),INK)
	for row: int in range(7):
		_place(frame,Vector3(-3.52,2.33+.17*row,3.92),Vector3(5.68,.03,.049),STONE)
	_solid(frame,Vector3(3.76,.51,-2.87),Vector3(4.0,1.02,.86),CLAY)
	_place(frame,Vector3(3.76,1.06,-2.87),Vector3(4.07,.11,.96),WOOD)
	_place(frame,Vector3(-3.3,.23,-1.25),Vector3(2.2,.46,3.64),INK)
	for x: float in [-1.03,1.03]:
		_place(frame,Vector3(-3.30+x,.48,-1.25),Vector3(.12,.08,3.72),OCHRE)
	_props.register_night_lamp(_props._lamp(shop,Vector3(3.6,3.52,1.7),Color("#ffe0bd"),2.1,10.0,false))
	for z: float in [-87.5,-81.6]:
		_drum(Vector2(1203,z),CLAY)

func _farm() -> void:
	_greenhouse(Vector2(1186,-189),.16,16.5)
	_greenhouse(Vector2(1198,-183),.16,13.6)
	_board(Vector2(1181,-161),-.84,"杏园农场",GREEN,3.85)
	_props._cottage(Vector2(1184,-139),7.4,6.3,PLASTER,STEEL,"农具棚",-.75)
	for x: float in [1153.8,1157.1,1160.4]:
		var bed := PackedVector3Array()
		for z: int in range(-194,-145):
			bed.append(_ground(Vector2(x,z)))
		_world.City.road(_world,bed,1.05,"dirt",.056,3)
	for index: int in range(16):
		var at := _ground(Vector2(1151.5,-196.0+index*3.8))
		_box_at(at+Vector3.UP*.43,Vector3(.12,.86,.14),WOOD)
		if index > 0:
			var previous := _ground(Vector2(at.x,at.z-3.8))
			_beam(previous+Vector3.UP*.65,at+Vector3.UP*.65,.11,.105,WOOD)
	for x: float in [1185.0,1186.2,1187.4]:
		var crate := _ground(Vector2(x,-150))
		_box_at(crate+Vector3.UP*.24,Vector3(.91,.48,.7),WOOD)
		_box_at(crate+Vector3.UP*.50,Vector3(.92,.07,.72),OCHRE)

func _greenhouse(at: Vector2, yaw: float, length: float) -> void:
	var house := _frame(at,yaw,"OrchardGreenhouse")
	var cover := StandardMaterial3D.new()
	cover.albedo_color = Color(.46,.66,.61,.34)
	cover.roughness = .37
	cover.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	cover.cull_mode = BaseMaterial3D.CULL_DISABLED
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var frame := house.transform
	for rib: int in range(9):
		var z := length*(float(rib)/8.0-.5)
		for section: int in range(8):
			var angle := PI*section/8.0
			var next := PI*(section+1)/8.0
			var a := Vector3(cos(angle)*3.5,1.15+sin(angle)*2.6,z)
			var b := Vector3(cos(next)*3.5,1.15+sin(next)*2.6,z)
			_beam(frame*a,frame*b,.055,.055,STEEL)
			if rib == 0:
				_beam(frame*a,frame*(a+Vector3.BACK*length),.045,.045,STEEL)
				var c := a+Vector3.BACK*length
				var d := b+Vector3.BACK*length
				_props._panel(surface,a,b,c,d)
		for side: float in [-1.0,1.0]:
			_place(frame,Vector3(3.50*side,.56,z),Vector3(.075,1.12,.075),STEEL)
	for side: float in [-1.0,1.0]:
		var edge := 3.5*side
		_props._panel(surface,Vector3(edge,0,-length*.5),Vector3(edge,1.15,-length*.5),
			Vector3(edge,0,length*.5),Vector3(edge,1.15,length*.5))
		_solid(frame,Vector3(edge,.16,0),Vector3(.13,.32,length),STONE)
		_place(frame,Vector3(1.46*side,.39,0),Vector3(1.62,.78,length-.8),WOOD)
		for index: int in range(11):
			_place(frame,Vector3(1.46*side,.87,(index-5)*(length-.9)/11.0),
				Vector3(1.19,.26,.62),GREEN.lightened((index%3)*.075))
	surface.generate_normals()
	var skin: MeshInstance3D = _props._mesh(house,surface.commit(),Vector3.ZERO,GREEN)
	skin.material_override = cover
	skin.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for x: float in [-1.0,1.0]:
		_place(frame,Vector3(x,1.31,length*.5),Vector3(.095,2.63,.095),STEEL)
	_place(frame,Vector3(0,2.64,length*.5),Vector3(2.1,.095,.10),STEEL)

func _river_water() -> void:
	var points := _layout.river
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var distance := 0.0
	for index: int in range(points.size()-1):
		var a := points[index]
		var b := points[index+1]
		var side_a := _water_side(points,index)
		var side_b := _water_side(points,index+1)
		var next := distance+a.distance_to(b)
		var corners := [a-side_a,a+side_a,b-side_b,b+side_b]
		for vertex: int in [0,1,2,1,3,2]:
			surface.set_uv(Vector2(float(vertex%2)*2.0-1.0,next if vertex>1 else distance))
			surface.set_normal(Vector3.UP)
			surface.add_vertex(corners[vertex])
		distance = next
	surface.generate_tangents()
	_river_material = ShaderMaterial.new()
	_river_material.shader = RiverShader
	_river_material.set_shader_parameter(&"pebble_bed", RiverBed)
	var water: MeshInstance3D = _props._mesh(self,surface.commit(),Vector3.ZERO,STEEL)
	water.name = "WillowRiver"
	water.material_override = _river_material
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _water_side(points: PackedVector3Array, index: int) -> Vector3:
	var tangent := (points[mini(index+1,points.size()-1)]-points[maxi(index-1,0)]).slide(Vector3.UP).normalized()
	var cap := smoothstep(0.0,5.0,float(mini(index,points.size()-1-index)))
	return Vector3(tangent.z,0,-tangent.x)*lerpf(1.0,17.5,cap)

func _sluice() -> void:
	var deck := _ground(Inland.SLUICE)
	var aligned := Transform3D.IDENTITY
	_solid(aligned,Vector3(deck.x,13.45,-46.35),Vector3(32.5,5.95,1.8),STONE)
	_solid(aligned,Vector3(deck.x+2.1,12.86,-30.75),Vector3(29.5,7.7,2.4),STONE)
	for x: float in [1328.5,1335.3,1342.1,1348.9]:
		_box_at(Vector3(x,15.25,-46.96),Vector3(1.1,6.8,2.60),PLASTER)
		_box_at(Vector3(x,18.74,-46.96),Vector3(1.5,.21,2.78),STONE)
	for x: float in [1331.9,1338.7,1345.5]:
		_box_at(Vector3(x,13.86,-47.47),Vector3(5.64,3.7,.28),STEEL)
		for rib: float in [-1.80,-.6,.6,1.8]:
			_box_at(Vector3(x+rib,13.89,-47.65),Vector3(.085,3.48,.095),INK)
		_box_at(Vector3(x,16.93,-47.47),Vector3(.14,2.65,.14),INK)
	_box_at(Vector3(1338.65,18.66,-46.96),Vector3(22.1,.26,1.78),STEEL)
	for x: int in range(1328,1351,3):
		_box_at(Vector3(x,19.23,-47.78),Vector3(.075,1.0,.075),OCHRE)
	_box_at(Vector3(1339,19.74,-47.79),Vector3(22.0,.08,.08),OCHRE)
	for z: float in [-44.0,-34.0]:
		for x: int in range(1321,1357,5):
			_rail(Vector2(x,z),Vector2(x+5,z))
	var bay := _bay("sluice")
	_apron(Vector2(bay.x-6,bay.z+1.7),Vector2(bay.x+12,bay.z+1.7),10.0)
	_props._cottage(Vector2(bay.x+14.0,bay.z+4.2),8.1,5.8,PLASTER,STEEL,"柳湾水闸",PI)
	_board(Vector2(bay.x-7.6,bay.z+1.5),-.4,"水闸检修区",STEEL,3.8)
	_street_light(Vector2(1311,-45.6))
	_street_light(Vector2(1362,-45.7))
	for side: float in [-1.0,1.0]:
		var wing := _ground(Vector2(deck.x+18.4*side,-45.6))
		_box_at(wing+Vector3(0,-.12,0),Vector3(7.9,.94,3.25),STONE)

func _river_bend() -> void:
	var bay := _bay("willow")
	var bend := _frame(Vector2(bay.x-6.5,bay.z+1),-PI*.5,"WillowBendRest")
	var frame := bend.transform
	for x: float in [-2.9,2.9]:
		for z: float in [-1.42,1.42]:
			_place(frame,Vector3(x,1.61,z),Vector3(.16,3.22,.16),WOOD)
	_place(frame,Vector3(0,3.29,0),Vector3(6.64,.22,3.46),GREEN)
	_place(frame,Vector3(0,2.76,1.50),Vector3(3.9,.38,.1),GREEN)
	_props._label(bend,Vector3(0,2.76,1.56),0.0,"柳湾河堤",.009)
	_bench(frame,Vector3(0,.0,-.88))
	_props.register_night_lamp(_props._lamp(bend,Vector3(0,2.86,0),Color("#ffd393"),1.8,9.0,false))
	for step: int in range(5):
		var at := Vector2(bay.x-10.8,bay.z-9.0+step*3.2)
		_rail(at,at+Vector2(0,3.2),true)

func _quarry() -> void:
	var low := _bay("quarry_yard")
	var high := _bay("quarry_rim")
	_board(Vector2(low.x-6.4,low.z+2.4),-1.27,"旧料场  ·  地磅",STEEL,4.7)
	_props._cottage(Vector2(low.x-11.6,low.z-3.8),7.2,5.8,STONE,STEEL,"地磅房",PI*.5)
	_apron(Vector2(low.x-5.7,low.z-10.1),Vector2(low.x-5.7,low.z+4.0),8.5)
	var scale := _frame(Vector2(low.x-6.3,low.z-2.8),0.0,"QuarryWeighbridge")
	_place(scale.transform,Vector3(0,.085,0),Vector3(3.28,.125,7.76),STEEL)
	for edge: float in [-1.0,1.0]:
		_place(scale.transform,Vector3(edge*1.56,.17,0),Vector3(.12,.11,7.92),OCHRE)
	for offset: int in range(-6,7):
		_place(scale.transform,Vector3(0,.163,offset*.56),Vector3(2.92,.041,.065),INK)
	_hopper(Vector2(1436,-21))
	var crusher := _ground(Vector2(1441,1))
	var transfer := _ground(Vector2(1442,-17))
	_conveyor(transfer+Vector3.UP*3.6,crusher+Vector3.UP*9.0)
	_solid(Transform3D(Basis.IDENTITY,crusher),Vector3(0,2.0,0),Vector3(4.8,4.0,4.1),INK)
	_box_at(crusher+Vector3.UP*4.24,Vector3(5.35,.35,4.31),OCHRE)
	_box_at(crusher+Vector3(0,5.55,-.21),Vector3(3.45,2.6,3.2),STEEL)
	_street_light(Vector2(1429,-25))
	for x: float in [1432.0,1434.6,1437.2]:
		_drum(Vector2(x,-9.0),OCHRE)
	var overlook := _frame(Vector2(high.x-1.0,high.z+5.4),PI,"QuarryRimView")
	_board(Vector2(high.x+4.6,high.z+4.0),PI,"北壁采石场",STEEL,4.8)
	_bench(overlook.transform,Vector3(-2.0,0,0))
	_bench(overlook.transform,Vector3(2.0,0,0))
	for index: int in range(6):
		var at := Vector2(high.x-9.0+index*3.0,high.z+7.7)
		_rail(at,at+Vector2(3.0,0))

func _granite_view() -> void:
	var access := _layout.granite_view.duplicate()
	for i: int in access.size():
		access[i] = _ground(Vector2(access[i].x,access[i].z))
	var end := access[-1]
	_world.City.road(_world,access,5.6,"dirt",.106,6)
	_world.pullouts.append({"points":access,"dirt":true,"width":5.6})
	var frame := _frame(Vector2(end.x,end.z+5.1),PI,"GranitePassShelter").transform
	for x: float in [-2.8,2.8]:
		for z: float in [-1.4,1.4]:
			_place(frame,Vector3(x,1.2,z),Vector3(.15,2.4,.16),WOOD)
	_place(frame,Vector3(0,2.46,0),Vector3(6.25,.23,3.44),GREEN)
	_bench(frame,Vector3.ZERO)
	_board(Vector2(end.x-4.3,end.z+3.9),PI,"花岗岭休息亭",GREEN,4.15)

func _hopper(at: Vector2) -> void:
	var hopper := _frame(at,.12,"QuarryHopper")
	var frame := hopper.transform
	for x: float in [-2.72,2.72]:
		for z: float in [-2.0,2.0]:
			_solid(frame,Vector3(x,2.21,z),Vector3(.32,4.42,.32),STEEL)
		_beam(frame*Vector3(x,.63,-2.0),frame*Vector3(x,4.37,2.0),.16,.16,STEEL)
	for side: float in [-1.0,1.0]:
		_place(frame,Vector3(side*3.10,5.8,0),Vector3(.15,2.45,5.68),STEEL)
		_place(frame,Vector3(0,5.8,side*2.80),Vector3(6.29,2.45,.15),STEEL)
		var face: MeshInstance3D = _props._box(hopper,Vector3(side*1.9,4.14,0),Vector3(2.64,.2,5.4),OCHRE)
		face.rotation.z = side*.45
		for rib: int in range(5):
			_place(frame,Vector3(side*3.22,5.8,-2.0+rib),Vector3(.13,2.49,.12),INK)
	_place(frame,Vector3(0,3.59,0),Vector3(3.06,.32,3.03),INK)
	_props._label(hopper,Vector3(0,6.20,-2.91),PI,"北壁料仓",.013)

func _conveyor(a: Vector3, b: Vector3) -> void:
	var frame := Transform3D(Basis.looking_at((b-a).normalized()),(a+b)*.5)
	var length := a.distance_to(b)
	_place(frame,Vector3(0,.08,0),Vector3(1.25,.18,length),INK)
	for side: float in [-1.0,1.0]:
		var x := side*.77
		_place(frame,Vector3(x,.38,0),Vector3(.14,.16,length),STEEL)
		_place(frame,Vector3(x,-.36,0),Vector3(.14,.14,length),STEEL)
		for index: int in range(7):
			var z := (index/7.0-.5)*length
			_beam(frame*Vector3(x,.37,z),frame*Vector3(x,-.34,z+length/7.0),.068,.068,OCHRE)
		var crown := frame*Vector3(x,-.38,-length*.18)
		var ground := _ground(Vector2(crown.x,crown.z))
		_solid(Transform3D(Basis.IDENTITY,ground),Vector3(0,(crown.y-ground.y)*.5,0),
			Vector3(.27,crown.y-ground.y,.27),STEEL)

func _planting() -> void:
	var trees: Array[Transform3D] = []
	var orchard_trees: Array[Transform3D] = []
	var rocks: Array[Transform3D] = []
	var bushes: Array[Transform3D] = []
	var rng := RandomNumberGenerator.new()
	rng.seed = 5619
	for z: int in range(-194,-145,6):
		for x: float in [1153.8,1157.1,1160.4]:
			orchard_trees.append(_pose(_ground(Vector2(x,z)),rng.randf_range(.42,.65),rng.randf_range(0,TAU)))
	for at: Vector2 in [Vector2(1204,-192),Vector2(1258,-186),Vector2(1243,-117),Vector2(1201,-132)]:
		trees.append(_pose(_ground(at),rng.randf_range(1.3,1.7),rng.randf_range(0,TAU)))
	for index: int in range(5,_layout.river.size()-8,5):
		var point := _layout.river[index]
		for side: float in [-1.0,1.0]:
			var offset := _water_side(_layout.river,index).normalized()*side
			var at := point+offset*rng.randf_range(12.0,20.0)
			at = _ground(Vector2(at.x,at.z))
			if absf(at.z+39.0) < 17.0 or absf(at.y-point.y) < .4 or not _clear_of_roads(at,9.0):
				continue
			trees.append(_pose(at,rng.randf_range(1.4,2.3),rng.randf_range(0,TAU)))
			for i: int in range(3):
				var foot := at+Vector3(rng.randf_range(-3,3),0,rng.randf_range(-3,3))
				bushes.append(_pose(_ground(Vector2(foot.x,foot.z)),rng.randf_range(.8,1.35),rng.randf_range(0,TAU)))
	for index: int in range(80):
		var angle := rng.randf_range(0,TAU)
		var rim := rng.randf_range(.72,1.40)
		var at := _ground(Inland.PIT_CENTER+Vector2(cos(angle)*67.0,sin(angle)*82.0)*rim)
		if _clear_of_roads(at,9.0):
			rocks.append(_pose(at,rng.randf_range(1.1,3.5),angle))
	_props._instances(_props.TREE,trees,400.0)
	_props._instances(_props.TREE,orchard_trees,250.0)
	_props._instances(_props.ROCK,rocks,340.0)
	_props._instances(_props.BUSH,bushes,150.0,true)

func _clear_of_roads(at: Vector3, space: float) -> bool:
	for route: Dictionary in _layout.roads.values():
		if _world.route_distance(at,route.points) < space:
			return false
	for stop: Dictionary in _layout.stops.values():
		if _world.route_distance(at,stop.access) < space:
			return false
	return _world.route_distance(at,_land.loop) > space

func _pose(at: Vector3, size: float, yaw: float) -> Transform3D:
	return Transform3D(Basis(Vector3.UP,yaw).scaled(Vector3.ONE*size),at)

func _bay(id: String) -> Vector3:
	var point: Vector3 = _layout.stops[id].access[-1]
	return _ground(Vector2(point.x,point.z))

func _ground(at: Vector2) -> Vector3:
	return Vector3(at.x,_world.height_at(at.x,at.y),at.y)

func _frame(at: Vector2, yaw: float, title: String) -> Node3D:
	var frame := Node3D.new()
	frame.name = title
	frame.transform = Transform3D(Basis(Vector3.UP,yaw),_ground(at))
	add_child(frame)
	return frame

func _board(at: Vector2, yaw: float, text: String, paint: Color, width: float) -> void:
	var sign := _frame(at,yaw,"DistrictSign")
	for side: float in [-1.0,1.0]:
		_place(sign.transform,Vector3(side*(width*.5-.22),1.12,0),Vector3(.09,2.24,.10),WOOD)
	_place(sign.transform,Vector3(0,2.14,0),Vector3(width,.73,.115),paint)
	_props._label(sign,Vector3(0,2.15,.073),0.0,text,.0095)

func _street_light(at: Vector2) -> Vector3:
	var base := _ground(at)
	_box_at(base+Vector3.UP*2.12,Vector3(.095,4.24,.095),STEEL)
	_box_at(base+Vector3(-.33,4.18,0),Vector3(.73,.104,.101),STEEL)
	_box_at(base+Vector3(-.63,4.10,0),Vector3(.29,.12,.31),PLASTER)
	var bulb := base + Vector3(-.63, 4.0, 0)
	_props.register_night_lamp(_props._lamp(self,bulb,Color("#ffd6a0"),1.67,15.0,false))
	return bulb

func _bench(frame: Transform3D, at: Vector3) -> void:
	for x: float in [-.89,.89]:
		_place(frame,at+Vector3(x,.24,0),Vector3(.13,.48,.50),STEEL)
		_place(frame,at+Vector3(x,.76,-.25),Vector3(.11,.55,.11),STEEL)
	_place(frame,at+Vector3(0,.49,0),Vector3(2.39,.12,.56),WOOD)
	_place(frame,at+Vector3(0,.93,-.25),Vector3(2.39,.28,.11),WOOD)

func _rail(a: Vector2, b: Vector2, timber := false) -> void:
	var begin := _ground(a)
	var end := _ground(b)
	var color := WOOD if timber else STEEL
	for height: float in [.40,.79]:
		var beam := _beam(begin+Vector3.UP*height,end+Vector3.UP*height,.16,.115,color)
		_collision(beam,Vector3.ZERO,Vector3(.16,.115,begin.distance_to(end)),"guardrail")
	_box_at(begin+Vector3.UP*.43,Vector3(.13,.86,.14),color)
	_box_at(end+Vector3.UP*.43,Vector3(.13,.86,.14),color)

func _apron(a: Vector2, b: Vector2, width: float) -> void:
	var points := PackedVector3Array()
	for sample: int in range(1+ceili(a.distance_to(b))):
		points.append(_ground(a.lerp(b,float(sample)/ceili(a.distance_to(b)))))
	_world.City.road(_world,points,width,"valley_paving",.070,8)
	_world.pullouts.append({"points":points,"dirt":false,"width":width})

func _prepare_surfaces() -> void:
	var paving: StandardMaterial3D = _world.mats.port_concrete.duplicate()
	paving.albedo_color = Color("#7f7a72")
	paving.roughness_texture = null
	paving.roughness = .91
	paving.metallic_specular = .25
	paving.uv1_scale = Vector3.ONE*.52
	_world.mats["valley_paving"] = paving

func _drum(at: Vector2, color: Color) -> void:
	var prop := LightProp.new()
	prop.position = _ground(at)+Vector3.UP*.52
	prop.break_speed_kph = 24.0
	prop.mass = 19.0
	var drum := CylinderMesh.new()
	drum.height = 1.04
	drum.top_radius = .34
	drum.bottom_radius = .34
	drum.radial_segments = 18
	_props._mesh(prop,drum,Vector3.ZERO,color)
	for offset: float in [-.32,.32]:
		var rib := drum.duplicate() as CylinderMesh
		rib.height = .053
		rib.top_radius = .35
		rib.bottom_radius = .35
		_props._mesh(prop,rib,Vector3.UP*offset,INK)
	var shape := CylinderShape3D.new()
	shape.height = 1.04
	shape.radius = .34
	var collider := CollisionShape3D.new()
	collider.shape = shape
	prop.add_child(collider)
	add_child(prop)

func _solid(frame: Transform3D, at: Vector3, size: Vector3, paint: Color) -> void:
	var transform := frame.translated_local(at)
	_place(frame,at,size,paint)
	_collision(transform,Vector3.ZERO,size,"large_building")

func _collision(frame: Transform3D, center: Vector3, size: Vector3, group: String) -> void:
	var body := StaticBody3D.new()
	body.transform = frame
	body.add_to_group(group)
	var shape := BoxShape3D.new()
	shape.size = size
	var collider := CollisionShape3D.new()
	collider.position = center
	collider.shape = shape
	body.add_child(collider)
	add_child(body)

func _beam(a: Vector3, b: Vector3, width: float, height: float, paint: Color) -> Transform3D:
	var frame := Transform3D(Basis.looking_at((b-a).normalized()),(a+b)*.5)
	_place(frame,Vector3.ZERO,Vector3(width,height,a.distance_to(b)),paint)
	return frame

func _box_at(at: Vector3, size: Vector3, paint: Color) -> void:
	_place(Transform3D.IDENTITY,at,size,paint)

func _place(frame: Transform3D, at: Vector3, size: Vector3, paint: Color) -> void:
	var center := frame*at
	var cell := Vector2i(floori(center.x/CELL_SIZE),floori(center.z/CELL_SIZE))
	var key := Vector3i(cell.x,cell.y,paint.to_rgba32())
	if not _batches.has(key):
		_batches[key] = {"paint":paint,"transforms":[]}
	_batches[key].transforms.append(Transform3D(frame.basis*Basis.from_scale(size),center))

func _flush_boxes() -> void:
	var unit := BoxMesh.new()
	for key: Vector3i in _batches:
		var batch: Dictionary = _batches[key]
		var origin := Vector3((key.x+.5)*CELL_SIZE,0,(key.y+.5)*CELL_SIZE)
		var instances := MultiMesh.new()
		instances.transform_format = MultiMesh.TRANSFORM_3D
		instances.mesh = unit
		instances.instance_count = batch.transforms.size()
		for index: int in range(batch.transforms.size()):
			var pose: Transform3D = batch.transforms[index]
			pose.origin -= origin
			instances.set_instance_transform(index,pose)
		var piece := MultiMeshInstance3D.new()
		piece.multimesh = instances
		piece.position = origin
		var paint: Color = batch.paint
		if not _props._materials.has(paint):
			var material := StandardMaterial3D.new()
			material.albedo_color = paint
			material.roughness = .86
			_props._materials[paint] = material
		if paint == GRANARY_BRICK or paint == STONE:
			var finish: StandardMaterial3D = _world.mats.valley_paving.duplicate()
			finish.albedo_color = paint.lightened(.19)
			piece.material_override = finish
		else:
			piece.material_override = _props._materials[paint]
		piece.visibility_range_end = 350.0
		piece.visibility_range_end_margin = 45.0
		add_child(piece)
	_batches.clear()
