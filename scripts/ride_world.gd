extends Node3D
## Locally generated scenery: no downloaded assets or external dependencies.
var mats: Dictionary = {}

func _ready() -> void:
	for pair: Array in [["asphalt", "#344047"], ["grass", "#6a8066"], ["white", "#e3e1ce"], ["orange", "#ed733c"], ["teal", "#70c9ba"], ["dark", "#263c43"], ["concrete", "#b6b8ac"], ["red", "#bf5144"], ["glass", "#456879"]]:
		var material: StandardMaterial3D = StandardMaterial3D.new()
		material.albedo_color = Color(pair[1])
		material.roughness = 0.88
		mats[pair[0]] = material
	var environment: WorldEnvironment = WorldEnvironment.new()
	var settings: Environment = Environment.new()
	settings.background_mode = Environment.BG_SKY
	var sky: Sky = Sky.new()
	var atmosphere: ProceduralSkyMaterial = ProceduralSkyMaterial.new()
	atmosphere.sky_top_color = Color("#43647e")
	atmosphere.sky_horizon_color = Color("#c5d8d7")
	atmosphere.ground_bottom_color = Color("#4b625c")
	atmosphere.ground_horizon_color = Color("#c5d8d7")
	sky.sky_material = atmosphere
	settings.sky = sky
	settings.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	settings.ambient_light_color = Color("#b7d4e2")
	settings.ambient_light_energy = 0.35
	settings.ambient_light_sky_contribution = 0.0
	settings.tonemap_mode = Environment.TONE_MAPPER_AGX
	settings.tonemap_exposure = 1.16
	settings.tonemap_agx_white = 12.0
	settings.ssao_enabled = true
	settings.ssao_radius = .45
	settings.ssao_intensity = 1.12
	settings.ssao_power = 1.35
	settings.ssao_detail = .48
	settings.ssao_light_affect = .08
	settings.fog_enabled = true
	settings.fog_light_color = Color("#adc7cb")
	settings.fog_density = 0.0008
	environment.environment = settings
	add_child(environment)
	var sun: DirectionalLight3D = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-38.0, -35.0, 0.0)
	sun.light_color = Color("#ffe3b3")
	sun.light_energy = 0.8
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 210.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_split_1 = .09
	sun.directional_shadow_split_2 = .25
	sun.directional_shadow_split_3 = .54
	sun.directional_shadow_blend_splits = true
	sun.shadow_blur = 1.08
	add_child(sun)
	box(Vector3(700.0, 0.6, 700.0), Vector3(0.0, -0.35, 0.0), "grass", true)
	box(Vector3(200.0, 0.12, 290.0), Vector3(0.0, -0.04, 0.0), "asphalt", true)
	# Solid perimeter, with painted alternating curb segments.
	box(Vector3(1.0, 0.9, 292.0), Vector3(-101.0, 0.45, 0.0), "concrete", true)
	box(Vector3(1.0, 0.9, 292.0), Vector3(101.0, 0.45, 0.0), "concrete", true)
	box(Vector3(204.0, 0.9, 1.0), Vector3(0.0, 0.45, -146.0), "concrete", true)
	box(Vector3(204.0, 0.9, 1.0), Vector3(0.0, 0.45, 146.0), "concrete", true)
	for index: int in range(73):
		for side: float in [-1.0, 1.0]:
			box(Vector3(0.9, 0.10, 3.8), Vector3(side * 98.5, 0.04, -144.0 + index * 4.0), "white" if index % 2 == 0 else "teal")
	for index: int in range(50):
		for side: float in [-1.0, 1.0]:
			box(Vector3(3.8, 0.10, 0.9), Vector3(-98.0 + index * 4.0, 0.04, side * 143.5), "white" if index % 2 == 0 else "teal")
	# Long acceleration/braking lane on the left side of the yard.
	for side: float in [-1.0, 1.0]:
		box(Vector3(0.12, 0.015, 220.0), Vector3(-55.0 + side * 7.5, 0.035, 0.0), "white")
	for index: int in range(22):
		box(Vector3(0.12, 0.018, 4.0), Vector3(-55.0, 0.04, -105.0 + index * 10.0), "white")
	for distance: int in [0, 25, 50, 75, 100, 150, 200]:
		var at: float = 110.0 - distance
		box(Vector3(14.0, 0.018, 0.22), Vector3(-55.0, 0.045, at), "orange" if distance >= 150 else "white")
		ground_text(str(distance) + " m", Vector3(-67.0, 0.06, at), 1.0, Color("#e3e1ce"))
	ground_text("BRAKE", Vector3(-55.0, 0.06, -97.0), 2.2, Color("#ed9a68"))
	# Skid pad: two concentric circles and an open practice center.
	ring(Vector3(42.0, 0.045, -40.0), 23.0, 0.17, "white")
	ring(Vector3(42.0, 0.046, -40.0), 37.0, 0.17, "white")
	for index: int in range(20):
		var angle: float = index * TAU / 20.0
		cone(Vector3(42.0 + cos(angle) * 21.0, 0.0, -40.0 + sin(angle) * 21.0))
	ground_text("LEAN / 02", Vector3(42.0, 0.06, -40.0), 2.3, Color("#a8bdbb"))
	# Slalom in front of the starting bay.
	for index: int in range(8):
		cone(Vector3(-3.0 if index % 2 == 0 else 3.0, 0.0, 85.0 - index * 12.0))
	for index: int in range(12):
		box(Vector3(0.12, 0.016, 2.0), Vector3(0.0, 0.04, 100.0 - index * 10.0), "teal")
	ground_text("SLALOM / 01", Vector3(0.0, 0.06, 99.0), 1.7, Color("#a6c9c3"))
	# Starting grid and a large, readable landmark.
	for index: int in range(10):
		box(Vector3(0.9, 0.02, 0.9), Vector3(-4.5 + index, 0.05, 107.0), "white" if index % 2 == 0 else "dark")
	for x: float in [-8.5, 8.5]:
		box(Vector3(0.45, 5.8, 0.45), Vector3(x, 2.9, 106.0), "dark", true)
	box(Vector3(17.5, 1.4, 0.65), Vector3(0.0, 5.5, 106.0), "dark")
	standing_text("MOTO  /  YARD", Vector3(0.0, 5.5, 106.4), 0.012, Color("#c8f1e7"))
	# Workshop outside the practice perimeter.
	for index: int in range(3):
		var x: float = -45.0 + index * 28.0
		box(Vector3(25.0, 7.5, 14.0), Vector3(x, 3.7, 166.0), "dark")
		box(Vector3(25.5, 0.35, 15.0), Vector3(x, 7.7, 166.0), "orange")
		box(Vector3(18.0, 5.3, 0.1), Vector3(x, 2.8, 158.9), "glass")
	# Deterministic low-poly trees and distant hills provide visual parallax.
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 2741
	for index: int in range(65):
		var side: float = -1.0 if index % 2 == 0 else 1.0
		var pos: Vector3 = Vector3(side * rng.randf_range(115.0, 220.0), 0.0, rng.randf_range(-230.0, 210.0))
		cylinder(0.26, 0.32, 3.0, pos + Vector3.UP * 1.5, "dark")
		cylinder(0.0, rng.randf_range(2.5, 4.5), rng.randf_range(6.0, 11.0), pos + Vector3.UP * 6.0, "grass")
	for index: int in range(14):
		var hill: MeshInstance3D = MeshInstance3D.new()
		var shape: SphereMesh = SphereMesh.new()
		shape.radius = rng.randf_range(45.0, 85.0)
		shape.height = shape.radius * 2.0
		shape.radial_segments = 12
		shape.rings = 6
		hill.mesh = shape
		hill.material_override = mats["grass"]
		hill.position = Vector3(-400.0 + index * 60.0, -30.0, -310.0 - rng.randf_range(0.0, 60.0))
		hill.scale.y = 0.65
		add_child(hill)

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
		for vertex: int in [0, 2, 1, 1, 2, 3]:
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
