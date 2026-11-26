extends RefCounted

const Network := preload("res://scripts/regional_traffic_network.gd")
const Reflector := preload("res://assets/coast/road_reflector.gdshader")
const SECTION := [Vector2(.045,.46), Vector2(-.050,.52), Vector2(-.050,.56),
	Vector2(.043,.625), Vector2(-.050,.69), Vector2(-.050,.73), Vector2(.045,.79)]

static func _surface() -> SurfaceTool:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	return surface

static func _quad(surface: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, tint: Color) -> void:
	var normal := (c-a).cross(b-a).normalized()
	for vertex: Vector3 in [a,b,c,b,d,c]:
		surface.set_normal(normal)
		surface.set_color(tint)
		surface.add_vertex(vertex)

static func _frame(path: Network.Path, station: float) -> Transform3D:
	return Transform3D(Basis.looking_at(path.direction(station, 2.0).slide(Vector3.UP).normalized()), path.sample(station))

static func _post(surface: SurfaceTool, frame: Transform3D, width: float, height: float, depth: float) -> void:
	var tint := Color(.38,.42,.43)
	var left := Vector3.LEFT * width * .5
	var back := Vector3.BACK * depth
	var top := Vector3.UP * height
	_quad(surface,frame*left,frame*(-left),frame*(left+top),frame*(top-left),tint)
	for end: Vector3 in [left,-left]:
		_quad(surface,frame*end,frame*(end+back),frame*(end+top),frame*(end+top+back),tint)

static func build(parent: Node3D, points: PackedVector3Array, side: float, collide := false) -> void:
	if points.size() < 2:
		return
	var anchor := points[0]
	var local := PackedVector3Array()
	for point in points:
		local.append(point-anchor)
	var path := Network.Path.new(local)
	var steel := _surface()
	var foil := _surface()
	var grass := _surface()
	var structure := Node3D.new()
	structure.name = "FormedGuardrail"
	structure.position = anchor
	parent.add_child(structure)
	var barrier: StaticBody3D
	if collide:
		barrier = StaticBody3D.new()
		barrier.name = "SlidingBarrier"
		barrier.add_to_group("guardrail")
		structure.add_child(barrier)
	var strongest := 0.0
	var apex := -1.0
	for index in range(local.size()-1):
		var start := _frame(path,path.meters[index])
		var end := _frame(path,path.meters[index+1])
		for rib in range(SECTION.size()-1):
			var lower: Vector2 = SECTION[rib]
			var upper: Vector2 = SECTION[rib+1]
			var low := Vector3(lower.x*side,lower.y,0)
			var high := Vector3(upper.x*side,upper.y,0)
			_quad(steel,start*low,end*low,start*high,end*high,Color(.49,.53,.54))
		if collide:
			var span := end.origin-start.origin
			var frame := Transform3D(Basis.looking_at(span.normalized()),(end.origin+start.origin)*.5)
			var shape := BoxShape3D.new()
			shape.size = Vector3(.19,.85,span.length()+.03)
			var collider := CollisionShape3D.new()
			collider.shape = shape
			collider.transform = frame.translated_local(Vector3.UP*.405)
			barrier.add_child(collider)
	for meter in range(8,int(path.length)-8,2):
		var incoming := path.direction(meter-6.0,4.0)
		var outgoing := path.direction(meter+6.0,4.0)
		var bend := -side*outgoing.dot(incoming.cross(Vector3.UP))
		if bend > strongest:
			strongest = bend
			apex = meter
	for index in range(ceili(path.length/3.8)):
		var frame := _frame(path,index*3.8)
		frame = frame.translated_local(Vector3(side*.09,-.09,0))
		_post(steel,frame,.10,.96,.085)
		if index % 2 == 0:
			var top := frame.translated_local(Vector3(0,.84,-.003))
			for face: float in [-.005,.09]:
				_quad(foil,top*Vector3(-.045,0,face),top*Vector3(.045,0,face),
					top*Vector3(-.045,.082,face),top*Vector3(.045,.082,face),Color(.92,.60,.16))
		if index % 3 != 1:
			for blade in 13:
				var angle := blade * 2.399 + index
				var base := Vector3(sin(angle)*.15+side*.12,.07,cos(angle)*.25)
				var tip := base+Vector3(sin(angle)*.10,.11+.12*absf(sin(blade*3.3+index)),cos(angle)*.12)
				_quad(grass,frame*(base+Vector3.LEFT*.015),frame*(base+Vector3.RIGHT*.015),
					frame*tip,frame*(tip+Vector3.RIGHT*.002),Color(.16,.18,.074))
	if strongest > .035 and path.length > 19.0:
		var center := clampf(apex,9.0,path.length-9.0)
		structure.set_meta("chevron_center",anchor+_frame(path,center).translated_local(Vector3(side*.36,1.77,0)).origin)
		for shift: float in [-8.0,0.0,8.0]:
			var frame := _frame(path,center+shift).translated_local(Vector3(side*.36,0,0))
			_post(steel,frame,.074,1.64,.065)
			for face: float in [-1.0,1.0]:
				var board := frame.translated_local(Vector3(0,1.77,face*.052))
				if face < 0:
					board.basis *= Basis(Vector3.UP,PI)
				_quad(foil,board*Vector3(-.32,-.43,0),board*Vector3(.32,-.43,0),
					board*Vector3(-.32,.43,0),board*Vector3(.32,.43,0),Color(.97,.58,.012))
				var arrow := -side*face
				for vertical: float in [-1.0,1.0]:
					_quad(foil,board*Vector3(-.26*arrow,.40*vertical,.003),board*Vector3(-.055*arrow,.40*vertical,.003),
						board*Vector3(.025*arrow,0,.003),board*Vector3(.24*arrow,0,.003),Color(.009,.012,.013))
	for surface: SurfaceTool in [steel,foil,grass]:
		var instance := MeshInstance3D.new()
		instance.mesh = surface.commit()
		if surface == foil:
			var finish := ShaderMaterial.new()
			finish.shader = Reflector
			instance.material_override = finish
		else:
			var finish := StandardMaterial3D.new()
			finish.vertex_color_use_as_albedo = true
			finish.cull_mode = BaseMaterial3D.CULL_DISABLED
			finish.metallic = .72 if surface == steel else 0.0
			finish.roughness = .37 if surface == steel else .93
			instance.material_override = finish
		instance.visibility_range_end = 110 if surface == grass else 330
		if surface == grass:
			instance.layers = preload("res://scripts/ride_mirrors.gd").VERGE_DETAIL_LAYER
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		structure.add_child(instance)
