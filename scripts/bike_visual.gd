extends Node3D
var profile: Dictionary = {"kind":"street", "color":"#ef8651"}
var front: Node3D
var front_wheel: Node3D
var rear_wheel: Node3D
var cockpit: Node3D
var display_label: Label3D
var mats: Dictionary = {}

func _ready() -> void:
	for pair: Array in [["paint", "#e9723e"], ["black", "#182126"], ["tire", "#151c20"], ["metal", "#93a4aa"], ["seat", "#263338"], ["screen", "#b8e8d8"], ["lamp", "#ffefcc"]]:
		var mat: StandardMaterial3D = StandardMaterial3D.new()
		mat.albedo_color = Color(pair[1])
		mat.roughness = 0.6 if pair[0] == "metal" else 0.82
		mat.metallic = 0.65 if pair[0] == "metal" else 0.0
		mats[pair[0]] = mat
	mats.paint.albedo_color = Color(profile.color)
	mats.paint.metallic = 0.35
	mats.paint.roughness = 0.3
	rear_wheel = wheel(self, Vector3(0.0, 0.32, 0.72), 0.18)
	front = Node3D.new()
	front.position = Vector3(0.0, 0.32, -0.76)
	add_child(front)
	front_wheel = wheel(front, Vector3.ZERO, 0.14)
	for side: float in [-1.0, 1.0]:
		rod(self, Vector3(side * 0.12, 0.35, 0.72), Vector3(side * 0.15, 0.61, -0.24), 0.045, "black")
		rod(self, Vector3(side * 0.15, 0.61, -0.24), Vector3(side * 0.09, 0.98, -0.55), 0.04, "metal")
		rod(front, Vector3(side * 0.10, 0.0, 0.0), Vector3(side * 0.10, 0.67, 0.18), 0.032, "metal")
	box(self, Vector3(0.46, 0.30, 0.42), Vector3(0.0, 0.53, 0.04), "metal")
	box(self, Vector3(0.24, 0.14, 0.60), Vector3(0.23, 0.34, 0.44), "black")
	var tank: MeshInstance3D = MeshInstance3D.new()
	var tank_mesh: SphereMesh = SphereMesh.new()
	tank_mesh.radius = 0.32
	tank_mesh.height = 0.42
	tank.mesh = tank_mesh
	tank.scale = Vector3(0.85, 1.0, 1.25)
	tank.position = Vector3(0.0, 0.92, -0.17)
	tank.material_override = mats["paint"]
	add_child(tank)
	box(self, Vector3(0.32, 0.09, 0.60), Vector3(0.0, 0.93, 0.41), "seat")
	box(self, Vector3(0.30, 0.12, 0.31), Vector3(0.0, 0.84, 0.72), "paint")
	box(self, Vector3(0.23, 0.04, 0.04), Vector3(0.0, 0.91, 0.90), "paint")
	cockpit = Node3D.new()
	cockpit.position = Vector3(0.0, 1.04, -0.55)
	add_child(cockpit)
	rod(cockpit, Vector3(-0.38, 0.0, 0.05), Vector3(0.38, 0.0, 0.05), 0.023, "metal")
	for side: float in [-1.0, 1.0]:
		box(cockpit, Vector3(0.17, 0.055, 0.07), Vector3(side * 0.35, 0.0, 0.045), "black")
		rod(cockpit, Vector3(side * 0.29, 0.0, 0.0), Vector3(side * 0.46, 0.03, -0.07), 0.012, "metal")
		rod(cockpit, Vector3(side * 0.28, 0.02, -0.015), Vector3(side * 0.43, 0.26, -0.12), 0.013, "black")
		box(cockpit, Vector3(0.16, 0.085, 0.04), Vector3(side * 0.43, 0.27, -0.12), "black")
	var dash: MeshInstance3D = box(cockpit, Vector3(0.22, 0.13, 0.055), Vector3(0.0, 0.10, -0.06), "black")
	dash.rotation_degrees.x = -18.0
	display_label = Label3D.new()
	display_label.text = "1  /  1400"
	display_label.font_size = 40
	display_label.pixel_size = 0.0008
	display_label.outline_size = 0
	display_label.modulate = Color("#bceedd")
	display_label.position = Vector3(0.0, 0.11, -0.02)
	display_label.rotation_degrees.x = -18.0
	cockpit.add_child(display_label)
	box(self, Vector3(0.20, 0.12, 0.10), Vector3(0.0, 0.90, -0.77), "lamp")
	box(self, Vector3(0.18, 0.04, 0.34), Vector3(0.0, 0.68, -0.77), "paint")

	_category_details()

func animate(speed_mps: float, angle: float, rpm: float, gear: int, delta: float) -> void:
	front.rotation.y = angle
	cockpit.rotation.y = angle * 0.7
	front_wheel.rotate_x(-speed_mps / 0.31 * delta)
	rear_wheel.rotate_x(-speed_mps / 0.31 * delta)
	display_label.text = "%s  /  %04d" % ["N" if gear == 0 else str(gear), roundi(rpm)]

func wheel(parent: Node3D, at: Vector3, width: float) -> Node3D:
	var spin: Node3D = Node3D.new()
	spin.position = at
	parent.add_child(spin)
	var tire: MeshInstance3D = MeshInstance3D.new()
	var mesh: TorusMesh = TorusMesh.new()
	mesh.inner_radius = 0.205
	mesh.outer_radius = 0.32
	mesh.rings = 32
	mesh.ring_segments = 12
	tire.scale.y = width / 0.115
	tire.mesh = mesh
	tire.rotation_degrees.z = 90.0
	tire.material_override = mats["tire"]
	spin.add_child(tire)
	for side: float in [-1.0, 1.0]:
		var rim: MeshInstance3D = MeshInstance3D.new()
		var disc: CylinderMesh = CylinderMesh.new()
		disc.top_radius = 0.165
		disc.bottom_radius = 0.165
		disc.height = 0.018
		disc.radial_segments = 24
		rim.mesh = disc
		rim.material_override = mats["metal"]
		rim.rotation_degrees.z = 90.0
		rim.position.x = side * (width * 0.5 + 0.005)
		spin.add_child(rim)
	for i: int in range(8):
		var a: float = i * TAU / 8.0
		rod(spin,Vector3(0,cos(a)*.06,sin(a)*.06),Vector3(0,cos(a+.12)*.245,sin(a+.12)*.245),.013,"metal")
	var rim_ring: MeshInstance3D = MeshInstance3D.new()
	var torus: TorusMesh = TorusMesh.new()
	torus.inner_radius=.224
	torus.outer_radius=.245
	torus.rings=32
	torus.ring_segments=8
	rim_ring.mesh=torus
	rim_ring.material_override=mats["metal"]
	rim_ring.rotation.z=PI*.5
	spin.add_child(rim_ring)
	if profile.kind in ["dirt","adv"]:
		for i: int in range(28):
			var a: float = i*TAU/28.0
			var tread: MeshInstance3D = box(spin,Vector3(width*.85,.028,.055),Vector3(0,cos(a)*.32,sin(a)*.32),"tire")
			tread.rotation.x=a
	return spin

func box(parent: Node3D, size: Vector3, at: Vector3, material: String) -> MeshInstance3D:
	var node: MeshInstance3D = MeshInstance3D.new()
	var mesh: BoxMesh = BoxMesh.new()
	mesh.size = size
	node.mesh = mesh
	node.position = at
	node.material_override = mats[material]
	parent.add_child(node)
	return node

func rod(parent: Node3D, start: Vector3, end: Vector3, radius: float, material: String) -> void:
	var node: MeshInstance3D = MeshInstance3D.new()
	var mesh: CylinderMesh = CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = start.distance_to(end)
	mesh.radial_segments = 8
	node.mesh = mesh
	node.position = (start + end) * 0.5
	node.quaternion = Quaternion(Vector3.UP, (end - start).normalized())
	node.material_override = mats[material]
	parent.add_child(node)

func _category_details() -> void:
	# Rounded engine covers, exhaust headers, swing arm, chain and brake calipers.
	for side: float in [-1.0,1.0]:
		var cover: MeshInstance3D = sphere(self,Vector3(side*.23,.55,.03),Vector3(.07,.16,.16),"black")
		cover.name="EngineCover"
		box(front,Vector3(.07,.14,.10),Vector3(side*.115,.07,.14),"paint")
		rod(self,Vector3(side*.20,.34,.71),Vector3(side*.20,.47,.12),.035,"metal")
		rod(self,Vector3(side*.16,.50,-.2),Vector3(side*.16,.26,-.12),.026,"metal")
		rod(self,Vector3(side*.16,.26,-.12),Vector3(side*.22,.28,.45),.025,"metal")
	rod(self,Vector3(.25,.31,.35),Vector3(.27,.48,.86),.075,"metal")
	box(self,Vector3(.025,.05,.62),Vector3(-.19,.34,.42),"black")
	for i: int in range(6):
		box(self,Vector3(.48,.017,.25),Vector3(0,.46+i*.028,-.05),"black")
	var kind: String = profile.kind
	if kind == "sport":
		for side: float in [-1.0,1.0]:
			fairing(Vector3(side*.23,.64,-.27),Vector3(.15,.38,.64),"paint")
			rod(self,Vector3(side*.29,.88,-.75),Vector3(side*.08,.87,-.86),.025,"lamp")
		fairing(Vector3(0,1.0,-.66),Vector3(.34,.19,.36),"paint")
		windshield(Vector3(0,1.20,-.69),Vector3(.48,.34,.035))
		fairing(Vector3(0,.93,.64),Vector3(.20,.10,.36),"paint")
	elif kind == "adv":
		windshield(Vector3(0,1.34,-.67),Vector3(.43,.54,.035))
		for side: float in [-1.0,1.0]:
			box(self,Vector3(.23,.34,.43),Vector3(side*.34,.88,.66),"metal")
			box(self,Vector3(.24,.04,.45),Vector3(side*.34,1.07,.66),"black")
			rod(self,Vector3(side*.3,.38,-.22),Vector3(side*.3,.8,-.34),.025,"metal")
			box(cockpit,Vector3(.2,.10,.10),Vector3(side*.36,.03,-.04),"paint")
		box(self,Vector3(.4,.04,.40),Vector3(0,.28,0),"metal")
		fairing(Vector3(0,.85,-.84),Vector3(.18,.05,.30),"paint")
	elif kind == "dirt":
		fairing(Vector3(0,.92,-.78),Vector3(.14,.05,.43),"paint")
		box(self,Vector3(.24,.25,.04),Vector3(0,1.05,-.70),"paint")
		box(self,Vector3(.22,.065,.75),Vector3(0,1.01,.28),"seat")
		for side: float in [-1.0,1.0]:
			box(cockpit,Vector3(.2,.1,.1),Vector3(side*.36,.03,-.04),"paint")
			fairing(Vector3(side*.18,.76,-.19),Vector3(.05,.22,.29),"paint")
	else:
		fairing(Vector3(0,1.03,-.71),Vector3(.20,.14,.14),"black")
		rod(self,Vector3(-.13,.95,-.85),Vector3(.13,.95,-.85),.027,"lamp")
		windshield(Vector3(0,1.16,-.65),Vector3(.28,.14,.03))

func sphere(parent: Node3D,at: Vector3,dimensions: Vector3,material: String) -> MeshInstance3D:
	var node: MeshInstance3D = MeshInstance3D.new()
	var mesh: SphereMesh = SphereMesh.new()
	mesh.radius=1.0
	mesh.height=2.0
	mesh.radial_segments=20
	mesh.rings=10
	node.mesh=mesh
	node.scale=dimensions
	node.position=at
	node.material_override=mats[material]
	parent.add_child(node)
	return node

func windshield(at: Vector3,dimensions: Vector3) -> void:
	var panel: MeshInstance3D = box(self,dimensions,at,"screen")
	panel.rotation.x=deg_to_rad(24)
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color=Color(.16,.31,.35,.26)
	mat.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.roughness=.15
	mat.cull_mode=BaseMaterial3D.CULL_DISABLED
	panel.material_override=mat

func fairing(at: Vector3,dimensions: Vector3,material: String) -> void:
	var node: MeshInstance3D = MeshInstance3D.new()
	var surface: SurfaceTool = SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for ring: int in range(3):
		var z1: float = [-1.0,-.5,.45,1.0][ring]
		var z2: float = [-1.0,-.5,.45,1.0][ring+1]
		var r1: float = [.15,1.0,.85,.12][ring]
		var r2: float = [.15,1.0,.85,.12][ring+1]
		for i: int in range(8):
			var a: float = i*TAU/8
			var b: float = (i+1)*TAU/8
			var v: Array[Vector3] = [Vector3(cos(a)*r1,sin(a)*r1,z1),Vector3(cos(b)*r1,sin(b)*r1,z1),Vector3(cos(a)*r2,sin(a)*r2,z2),Vector3(cos(b)*r2,sin(b)*r2,z2)]
			for j: int in [0,2,1,1,2,3]:
				surface.add_vertex(v[j]*dimensions)
	surface.generate_normals()
	node.mesh=surface.commit()
	node.material_override=mats[material]
	node.position=at
	add_child(node)
