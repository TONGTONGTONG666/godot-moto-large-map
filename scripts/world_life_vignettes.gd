extends Node3D

const TrafficArt := preload("res://scripts/regional_traffic_art.gd")
const PersonModel := preload("res://scripts/regional_traffic_person_model.gd")
const LivingFX := preload("res://scripts/coastal_living_fx.gd")
const RoadFinish := preload("res://assets/weather/road_surface.gdshader")
const MarketStone := preload("res://assets/surfaces/aerial_rocks_02_color.jpg")
const MarketNormal := preload("res://assets/surfaces/aerial_rocks_02_normal.jpg")
const BOAT_RANGE := 680.0
const GUEST_RANGE := 92.0
const WAKE_SHADER := """
shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled;
varying vec2 wake;
void vertex() {
	wake = vec2(VERTEX.x / 5.2, (VERTEX.z + 6.0) / 12.0);
}
void fragment() {
	float phase = wake.y * 54.0 - TIME * 3.1;
	float side = abs(wake.x);
	float arm = 0.15 + wake.y * 0.70 + sin(phase * 0.64) * 0.027;
	float crest = 1.0 - smoothstep(0.018, 0.093, abs(side - arm));
	float churn = exp(-side * side / (0.025 + wake.y * 0.12)) * (1.0 - smoothstep(0.10, 0.73, wake.y));
	float lace = 0.49 + 0.26 * sin(phase + wake.x * 31.0) + 0.15 * sin(phase * 1.71 - wake.x * 67.0);
	ALBEDO = mix(vec3(0.24, 0.46, 0.49), vec3(0.70, 0.88, 0.85), lace);
	ALPHA = (crest * 0.42 + churn * 0.25) * lace * smoothstep(0.0, 0.09, wake.y)
		* (1.0 - smoothstep(0.31, 1.0, wake.y));
}
"""

enum GuestPose { WATCHING, CAMERA, SEATED }

class Boat:
	var root: Node3D
	var hull: MeshInstance3D
	var center: Vector2
	var radii: Vector2
	var phase: float
	var clock: float
	var rate: float

class Guest:
	var rig: TrafficArt.Person
	var pose: GuestPose
	var phase: float

var _boats: Array[Boat] = []
var _guests: Array[Guest] = []
var market_paving: ShaderMaterial
var _glows: Dictionary[StandardMaterial3D, float] = {}
var _lights: Dictionary[OmniLight3D, float] = {}
var _art := TrafficArt.new()
var _swatches: Dictionary[String, StandardMaterial3D] = {}
var _box_mesh := BoxMesh.new()
var _round_mesh := CylinderMesh.new()
var _bulb_mesh := SphereMesh.new()
var _clock := 0.0
var _guest_tick := 0.0

func _ready() -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_round_mesh.top_radius = .5
	_round_mesh.bottom_radius = .5
	_round_mesh.height = 1.0
	_round_mesh.radial_segments = 16
	_round_mesh.rings = 0
	_bulb_mesh.radial_segments = 12
	_bulb_mesh.rings = 5

func add_lookout(frame: Transform3D, deck_y: float) -> void:
	var site := _site("BayLookoutVignette", frame)
	var furniture := TrafficArt.FixtureMesh.new()
	_bistro(site, furniture, Vector3(17.55, deck_y + .033, -10.25), PI * .5, "#cd6857", 0)
	_guest(site, Vector3(18.77, deck_y + .033, -6.50), -PI * .5, GuestPose.CAMERA, 2)
	_guest(site, Vector3(18.73, deck_y + .033, 10.70), -PI * .5 + .23, GuestPose.WATCHING, 5)
	_mesh(site, "LookoutFurniture", furniture.bake(), Vector3.ZERO, 155.0)

func add_market(plaza: Node3D, moto_store: Transform3D) -> void:
	var site := _site("TownMarketVignette", plaza.global_transform)
	_finish_market_paving(plaza.get_child(0) as MeshInstance3D)
	var furniture := TrafficArt.FixtureMesh.new()
	_bistro(site, furniture, Vector3(-12.28, .075, -1.98), 0.0, "#2a8c88", 1)
	_bistro(site, furniture, Vector3(12.28, .075, -1.98), 0.0, "#da9460", 3)
	_guest(site, Vector3(14.25, .075, -3.03), -.65, GuestPose.WATCHING, 4)
	for index: int in 3:
		_parked_motorcycle(furniture, Vector3(-14.52 + index * 1.27, .075, 6.02),
			-.12 + index * .11, ["#aa453d", "#276b70", "#d0a352"][index])
	_guest(site, Vector3(-14.15, .075, 7.40), .2, GuestPose.WATCHING, 6)
	_mesh(site, "MarketFurniture", furniture.bake(), Vector3.ZERO, 155.0)
	_festoon(site, Vector3(-11.63, 2.69, 1.34), Vector3(-2.63, 2.69, 1.34), .69)
	_festoon(site, Vector3(2.63, 2.69, 1.34), Vector3(11.63, 2.69, 1.34), .69)
	_neon(site, "NIGHT MARKET", Vector3(0, 3.01, 1.21), PI, .29, "#ffc780", "#3dcec5")
	var shop := _site("CoastMotoStorefront", moto_store)
	_neon(shop, "COAST MOTO", Vector3(0, 3.20, .29), 0.0, .38, "#85ffe5", "#fa6550")
	_festoon(shop, Vector3(-2.73, 2.21, 1.12), Vector3(2.73, 2.21, 1.12), .38)

func _finish_market_paving(slab: MeshInstance3D) -> void:
	var sandstone := slab.material_override as StandardMaterial3D
	market_paving = ShaderMaterial.new()
	market_paving.shader = RoadFinish
	market_paving.set_shader_parameter(&"surface_kind", 2)
	market_paving.set_shader_parameter(&"base_color", sandstone.albedo_color)
	market_paving.set_shader_parameter(&"base_map", MarketStone)
	market_paving.set_shader_parameter(&"normal_map", MarketNormal)
	market_paving.set_shader_parameter(&"normal_strength", .28)
	market_paving.set_shader_parameter(&"uv_scale", Vector3.ONE * .49)
	market_paving.set_shader_parameter(&"base_roughness", .76)
	slab.material_override = market_paving

func add_inn(frame: Transform3D) -> void:
	var site := _site("CapeInnVignette", frame)
	var furniture := TrafficArt.FixtureMesh.new()
	_bistro(site, furniture, Vector3(-3.52, .479, 4.33), 0.0, "#627db1", 0, .86)
	_bistro(site, furniture, Vector3(3.63, .479, 4.33), 0.0, "#c86754", 4, .86)
	_guest(site, Vector3(-1.50, .479, 4.68), PI * .94, GuestPose.CAMERA, 3)
	_mesh(site, "InnTerraceFurniture", furniture.bake(), Vector3.ZERO, 155.0)
	_festoon(site, Vector3(-5.36, 2.82, 4.94), Vector3(5.36, 2.82, 4.94), .43)
	_neon(site, "OPEN 24H", Vector3(3.08, 2.04, 4.98), 0.0, .25, "#ffd48a", "#f47658")

func add_coffee(frame: Transform3D) -> void:
	var site := _site("BreakwaterCoffeeVignette", frame)
	var furniture := TrafficArt.FixtureMesh.new()
	_bistro(site, furniture, Vector3(4.98, .453, -3.90), PI * .5, "#38a39a", 2, .88)
	_bistro(site, furniture, Vector3(4.98, .453, 3.90), PI * .5, "#de9862", 5, .88)
	_guest(site, Vector3(4.81, .453, -6.50), -PI * .5 - .15, GuestPose.WATCHING, 7)
	_mesh(site, "CoffeeVerandaFurniture", furniture.bake(), Vector3.ZERO, 155.0)
	_festoon(site, Vector3(6.01, 2.88, -6.65), Vector3(6.01, 2.88, -.65), .43)
	_festoon(site, Vector3(6.01, 2.88, .65), Vector3(6.01, 2.88, 6.65), .43)
	_neon(site, "HARBOR COFFEE", Vector3(6.24, 3.27, 0), PI * .5, .35, "#ffb572", "#43ddd0")

func add_cruisers(height_at: Callable) -> void:
	var yacht := _boat_mesh(false)
	var sailboat := _boat_mesh(true)
	var wake := PlaneMesh.new()
	wake.size = Vector2(10.4, 12.0)
	var wake_finish := ShaderMaterial.new()
	var shader := Shader.new()
	shader.code = WAKE_SHADER
	wake_finish.shader = shader
	wake_finish.render_priority = 2
	_add_flotilla("Lookout", Vector2(555, 38), Vector2(37, 106), Vector2.RIGHT,
		height_at, yacht, sailboat, wake, wake_finish)
	_add_flotilla("EastCape", Vector2(4498, -277), Vector2(55, 34), Vector2.UP,
		height_at, yacht, sailboat, wake, wake_finish)
	_add_flotilla("BeaconHarbor", Vector2(4880, -930), Vector2(51, 42), Vector2.UP,
		height_at, yacht, sailboat, wake, wake_finish)

func _add_flotilla(area: String, preferred: Vector2, radii: Vector2, seaward: Vector2, height_at: Callable,
		yacht: ArrayMesh, sailboat: ArrayMesh, wake: PlaneMesh, wake_finish: ShaderMaterial) -> void:
	# 沿完整航线取样船体和尾浪的净空，避开礁石、浅滩和跨海桥。
	var center := preferred
	for attempt: int in 11:
		center = preferred + seaward * (attempt * 22.0)
		if _open_water(center, radii, height_at):
			break
		if attempt == 10:
			return
	for index: int in 4:
		var boat := Boat.new()
		boat.root = Node3D.new()
		boat.root.name = "%sCruiser%d" % [area, index + 1]
		add_child(boat.root)
		boat.center = center
		boat.radii = radii + Vector2.ONE * ((index - 1.5) * 7.5)
		boat.phase = index * TAU / 4.0 + .32
		boat.clock = index * .97
		boat.rate = 2.18 / boat.radii.length()
		var under_sail := index % 2 == 0
		boat.hull = _mesh(boat.root, "BoatHull", sailboat if under_sail else yacht, Vector3.ZERO, BOAT_RANGE)
		boat.hull.scale = Vector3.ONE * (1.03 + index * .071)
		var foam := _mesh(boat.root, "SternWake", wake, Vector3(0, .052, 8.5), BOAT_RANGE)
		foam.material_override = wake_finish
		_pose_boat(boat)
		_boats.append(boat)

func _open_water(center: Vector2, radii: Vector2, height_at: Callable) -> bool:
	for index: int in 96:
		var radial := Vector2.from_angle(index * TAU / 96.0)
		for clearance: float in [-21.0, -14.0, -7.0, 0.0, 7.0, 14.0, 21.0]:
			var point := center + radial * (radii + Vector2.ONE * clearance)
			if float(height_at.call(point.x, point.y)) > -1.65:
				return false
	return true

func _pose_boat(boat: Boat) -> void:
	var phase := Vector2.from_angle(boat.phase)
	var at := boat.center + phase * boat.radii
	var heading := Vector2(-phase.y, phase.x) * boat.radii
	boat.root.position = Vector3(at.x, 0, at.y)
	boat.root.rotation.y = atan2(-heading.x, -heading.y)
	boat.hull.position.y = .05 + sin(boat.clock * 1.18) * .115
	boat.hull.rotation = Vector3(sin(boat.clock * .84) * .024, 0, sin(boat.clock * 1.09 + .91) * .049)

func _boat_mesh(under_sail: bool) -> ArrayMesh:
	var kit := TrafficArt.FixtureMesh.new()
	var enamel := _finish("#f2f1e1", .32)
	var sheer := _finish("#365a6b", .38)
	var glass := _finish("#18394e", .20)
	var teak := _finish("#ad835c", .63)
	var metal := _finish("#9fabb0", .31, .69)
	var stations := PackedVector3Array([
		Vector3(.03, 1.13, -4.13), Vector3(.60, .92, -3.38), Vector3(1.03, .79, -2.12),
		Vector3(1.24, .75, -.59), Vector3(1.28, .73, 1.24), Vector3(1.04, .70, 3.19),
	])
	var hull := SurfaceTool.new()
	hull.begin(Mesh.PRIMITIVE_TRIANGLES)
	for index: int in range(stations.size() - 1):
		var front := stations[index]
		var rear := stations[index + 1]
		for side: float in [-1.0, 1.0]:
			var rail_a := Vector3(side * front.x, front.y, front.z)
			var rail_b := Vector3(side * rear.x, rear.y, rear.z)
			var chine_a := Vector3(side * front.x * .69, -.14, front.z + .19)
			var chine_b := Vector3(side * rear.x * .69, -.14, rear.z)
			if side > 0.0:
				_quad(hull, rail_b, rail_a, chine_b, chine_a)
			else:
				_quad(hull, rail_a, rail_b, chine_a, chine_b)
			_member(kit, rail_a.lerp(chine_a, .17), rail_b.lerp(chine_b, .17), .023, sheer)
		_quad(hull, Vector3(-front.x, front.y, front.z), Vector3(front.x, front.y, front.z),
			Vector3(-rear.x, rear.y, rear.z), Vector3(rear.x, rear.y, rear.z))
	_quad(hull, Vector3(-1.04, .70, 3.19), Vector3(1.04, .70, 3.19),
		Vector3(-.718, -.14, 3.19), Vector3(.718, -.14, 3.19))
	hull.generate_normals()
	kit.add(hull.commit(), Transform3D.IDENTITY, enamel)
	_form(kit, _box_mesh, Vector3(0, .786, .99), Vector3(1.73, .07, 3.76), teak)
	if under_sail:
		var mast := Vector3(0, .86, -.81)
		_member(kit, mast, mast + Vector3.UP * 5.70, .045, metal)
		_member(kit, mast + Vector3.UP * .60, Vector3(0, 1.40, 1.81), .031, metal)
		_member(kit, mast + Vector3.UP * 5.60, Vector3(0, .98, -3.72), .009, metal)
		_sail(kit, mast + Vector3(0, .64, .025), 4.87, 2.62)
		_sail(kit, Vector3(0, 1.26, -3.03), 3.70, 1.92, 1.77)
	else:
		_form(kit, _box_mesh, Vector3(0, 1.01, -.12), Vector3(1.95, .40, 3.45), enamel)
		_form(kit, _box_mesh, Vector3(0, 1.48, .04), Vector3(1.79, .59, 2.78), glass,
			Basis(Vector3.RIGHT, -.09))
		_form(kit, _box_mesh, Vector3(0, 1.86, .11), Vector3(1.99, .17, 2.94), enamel,
			Basis(Vector3.RIGHT, -.04))
		_form(kit, _box_mesh, Vector3(0, 2.13, .17), Vector3(1.47, .37, 1.47), glass)
		_form(kit, _box_mesh, Vector3(0, 2.37, .37), Vector3(1.69, .12, 1.96), enamel)
		_member(kit, Vector3(0, 2.42, .50), Vector3(0, 3.22, .50), .032, metal)
	for side: float in [-1.0, 1.0]:
		var nav := _glow("#ef5042" if side < 0.0 else "#4ce8a3", 2.4)
		_form(kit, _bulb_mesh, Vector3(side * 1.13, 1.03, -.30), Vector3.ONE * .16, nav)
	var masthead := Vector3(0, 6.58, -.81) if under_sail else Vector3(0, 3.24, .50)
	_form(kit, _bulb_mesh, masthead, Vector3.ONE * .13, _glow("#fff0cf", 2.5))
	return kit.bake()

func _sail(kit: TrafficArt.FixtureMesh, origin: Vector3, height: float, foot: float, rake := .12) -> void:
	var canvas := _finish("#f8f4df", .80, 0.0, true)
	var cloth := SurfaceTool.new()
	cloth.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rows := 14
	for row: int in rows:
		var base := float(row) / rows
		var top := float(row + 1) / rows
		for strip: int in 8:
			var left := float(strip) / 8.0
			var right := float(strip + 1) / 8.0
			_quad(cloth, _sail_point(origin, height, foot, rake, base, left),
				_sail_point(origin, height, foot, rake, base, right),
				_sail_point(origin, height, foot, rake, top, left),
				_sail_point(origin, height, foot, rake, top, right))
		if row in [3, 7, 11]:
			var seam := _finish("#d2cfc0", .84)
			for strip: int in 8:
				_member(kit, _sail_point(origin, height, foot, rake, base, float(strip) / 8.0),
					_sail_point(origin, height, foot, rake, base, float(strip + 1) / 8.0), .011, seam)
	cloth.generate_normals()
	kit.add(cloth.commit(), Transform3D.IDENTITY, canvas)

func _sail_point(origin: Vector3, height: float, foot: float, rake: float, rise: float, width: float) -> Vector3:
	var belly := sin(width * PI) * (.21 + .13 * sin(rise * PI)) * (1.0 - rise)
	return origin + Vector3(belly, rise * height, rise * rake + width * foot * (1.0 - rise))

func _bistro(site: Node3D, kit: TrafficArt.FixtureMesh, at: Vector3, yaw: float, stripe: String,
		style: int, canopy_scale := 1.0) -> void:
	var axes := Basis(Vector3.UP, yaw)
	var metal := _finish("#424b50", .42, .45)
	var wood := _finish("#b8885e", .65)
	var enamel := _finish("#ebddc4", .54)
	_form(kit, _round_mesh, at + Vector3.UP * .73, Vector3(.81, .058, .81), wood)
	_form(kit, _round_mesh, at + Vector3.UP * .345, Vector3(.055, .69, .055), metal)
	_form(kit, _round_mesh, at + Vector3.UP * .041, Vector3(.52, .077, .52), metal)
	_umbrella(kit, at, _finish(stripe, .89, 0.0, true), canopy_scale)
	for side: float in [-1.0, 1.0]:
		var seat := at + axes.x * side * .89
		var chair := Basis.looking_at(-axes.x * side)
		_form(kit, _round_mesh, seat + Vector3.UP * .437, Vector3(.47, .066, .42), wood, chair)
		for leg_side: float in [-1.0, 1.0]:
			for depth: float in [-1.0, 1.0]:
				var foot := seat + chair * Vector3(leg_side * .18, .024, depth * .158)
				_member(kit, foot, foot + Vector3.UP * .406, .018, metal)
			var back := seat + chair * Vector3(leg_side * .176, .43, .173)
			_member(kit, back, back + chair * Vector3(0, .37, .055), .019, metal)
		_form(kit, _box_mesh, seat + chair * Vector3(0, .741, .217), Vector3(.40, .116, .038), wood, chair)
		var cup := at + axes.x * side * .258 + axes.z * .12
		_form(kit, _round_mesh, cup + Vector3.UP * .766, Vector3(.115, .015, .115), enamel)
		_form(kit, _round_mesh, cup + Vector3.UP * .798, Vector3(.063, .055, .063), enamel)
		_form(kit, _round_mesh, cup + Vector3.UP * .827, Vector3(.047, .004, .047), _finish("#694735", .57))
		_guest(site, seat, atan2(chair.z.x, chair.z.z), GuestPose.SEATED, style + int(side > 0.0))

func _umbrella(kit: TrafficArt.FixtureMesh, at: Vector3, stripe: StandardMaterial3D, radius_scale: float) -> void:
	var wood := _finish("#846050", .64)
	_member(kit, at + Vector3.UP * .04, at + Vector3.UP * 2.29, .027, wood)
	var ivory := _finish("#eee7d1", .86, 0.0, true)
	var solids: Array[SurfaceTool] = [SurfaceTool.new(), SurfaceTool.new()]
	for surface in solids:
		surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var peak := at + Vector3.UP * 2.29
	for panel: int in 16:
		var start := Vector2.from_angle(panel * TAU / 16.0)
		var end := Vector2.from_angle((panel + 1) * TAU / 16.0)
		var rim_a := at + Vector3(start.x * radius_scale, 1.99, start.y * radius_scale)
		var rim_b := at + Vector3(end.x * radius_scale, 1.99, end.y * radius_scale)
		var mid_a := peak.lerp(rim_a, .55) + Vector3.UP * .058
		var mid_b := peak.lerp(rim_b, .55) + Vector3.UP * .058
		var fabric := solids[panel % 2]
		for point: Vector3 in [peak, mid_a, mid_b]:
			fabric.add_vertex(point)
		_quad(fabric, mid_a, rim_a, mid_b, rim_b)
		_quad(fabric, rim_a, rim_a - Vector3.UP * .083, rim_b, rim_b - Vector3.UP * .083)
	for index: int in solids.size():
		solids[index].generate_normals()
		kit.add(solids[index].commit(), Transform3D.IDENTITY, stripe if index == 0 else ivory)

func _parked_motorcycle(kit: TrafficArt.FixtureMesh, at: Vector3, yaw: float, paint: String) -> void:
	var frame := Transform3D(Basis(Vector3.UP, yaw) * Basis(Vector3.BACK, .111), at + Vector3.UP * .031)
	var rubber := _finish("#222729", .88)
	var steel := _finish("#818d90", .35, .72)
	var body := _finish(paint, .26, .27)
	var axle := frame.basis * Vector3.RIGHT
	for wheel_z: float in [-.72, .72]:
		var hub := frame * Vector3(0, .299, wheel_z)
		_member(kit, hub - axle * .069, hub + axle * .069, .296, rubber)
		_member(kit, hub - axle * .071, hub + axle * .071, .194, steel)
		_member(kit, hub - axle * .073, hub + axle * .073, .099, rubber)
	_member(kit, frame * Vector3(0, .30, -.72), frame * Vector3(0, .96, -.33), .037, steel)
	_member(kit, frame * Vector3(-.31, .98, -.34), frame * Vector3(.31, .98, -.34), .023, rubber)
	_member(kit, frame * Vector3(0, .30, .71), frame * Vector3(0, .65, -.22), .082, steel)
	_form(kit, _bulb_mesh, frame * Vector3(0, .73, -.22), Vector3(.44, .39, .82), body, frame.basis)
	_form(kit, _box_mesh, frame * Vector3(0, .76, .33), Vector3(.34, .10, .67), rubber, frame.basis)
	_form(kit, _bulb_mesh, frame * Vector3(0, .86, -.55), Vector3(.24, .23, .13),
		_finish("#d7d9c8", .22), frame.basis)
	_form(kit, _box_mesh, frame * Vector3(0, .74, .69), Vector3(.16, .062, .046),
		_finish("#a84143", .30), frame.basis)

func _guest(site: Node3D, at: Vector3, yaw: float, pose: GuestPose, style: int) -> void:
	var guest := Guest.new()
	guest.rig = _art.person(site, style, false)
	guest.pose = pose
	guest.phase = _guests.size() * 1.43
	guest.rig.body.position = at
	guest.rig.body.rotation.y = yaw
	var figure := guest.rig.figure
	var visual := figure.get_child(0) as MeshInstance3D
	visual.visibility_range_end = GUEST_RANGE
	if pose == GuestPose.SEATED:
		figure.position.y = -.425
		for hip: int in [PersonModel.LEFT_HIP, PersonModel.RIGHT_HIP]:
			figure.set_bone_pose_rotation(hip, Quaternion(Vector3.RIGHT, PI * .5))
			figure.set_bone_pose_rotation(hip + 1, Quaternion(Vector3.RIGHT, -PI * .5 + .12))
			figure.set_bone_pose_rotation(hip + 2, Quaternion(Vector3.RIGHT, -.12))
		for shoulder: int in [PersonModel.LEFT_SHOULDER, PersonModel.RIGHT_SHOULDER]:
			figure.set_bone_pose_rotation(shoulder, Quaternion(Vector3.RIGHT, .12))
	elif pose == GuestPose.CAMERA:
		var socket := BoneAttachment3D.new()
		socket.bone_name = &"RightElbow"
		figure.add_child(socket)
		var phone := _mesh(socket, "CameraPhone", _box_mesh, Vector3(.009, -.238, -.019), GUEST_RANGE)
		phone.scale = Vector3(.075, .126, .013)
		phone.rotation.x = -1.28
		phone.material_override = _finish("#303e48", .35, .30)
	_pose_guest(guest)
	guest.rig.body.show()
	_guests.append(guest)

func _pose_guest(guest: Guest) -> void:
	var figure := guest.rig.figure
	var time := _clock + guest.phase
	var turn := sin(time * .58)
	var lean := sin(time * 1.73) * .022
	figure.set_bone_pose_rotation(PersonModel.CHEST, Quaternion.from_euler(Vector3(lean, turn * .059, lean * .52)))
	figure.set_bone_pose_rotation(PersonModel.HEAD, Quaternion.from_euler(Vector3(lean * 1.65, turn * .14, -.024)))
	match guest.pose:
		GuestPose.CAMERA:
			figure.set_bone_pose_rotation(PersonModel.RIGHT_SHOULDER,
				Quaternion.from_euler(Vector3(1.17 + lean, -.13, -.20)))
			figure.set_bone_pose_rotation(PersonModel.RIGHT_ELBOW, Quaternion(Vector3.RIGHT, .87 + turn * .053))
		GuestPose.SEATED:
			figure.set_bone_pose_rotation(PersonModel.RIGHT_ELBOW, Quaternion(Vector3.RIGHT, 1.20 + turn * .24))
			figure.set_bone_pose_rotation(PersonModel.LEFT_ELBOW, Quaternion(Vector3.RIGHT, 1.14))

func _festoon(site: Node3D, start: Vector3, end: Vector3, sag: float) -> void:
	var kit := TrafficArt.FixtureMesh.new()
	var wire := _finish("#353536", .70)
	var last := start
	for index: int in range(1, 33):
		var at := _cable_point(start, end, sag, float(index) / 32.0)
		_member(kit, last, at, .013, wire)
		last = at
	var bulbs: Array[Transform3D] = []
	var count := ceili(start.distance_to(end) / .61)
	for index: int in count:
		var at := _cable_point(start, end, sag, (index + .5) / count)
		_form(kit, _round_mesh, at - Vector3.UP * .033, Vector3(.058, .068, .058), wire)
		bulbs.append(Transform3D(Basis.from_scale(Vector3(.113, .148, .113)), at - Vector3.UP * .113))
		if index % 6 == 2:
			_spill(site, at - Vector3.UP * .18, "#ffbb72", 3.8, .58)
	_mesh(site, "FestoonCable", kit.bake(), Vector3.ZERO, 175.0)
	var batch := LivingFX.make_batch("WarmFestoonBulbs", _bulb_mesh, _glow("#ffd19a", 3.0), bulbs, 175.0)
	site.add_child(batch)

func _cable_point(start: Vector3, end: Vector3, sag: float, t: float) -> Vector3:
	return start.lerp(end, t) - Vector3.UP * (4.0 * sag * t * (1.0 - t))

func _neon(site: Node3D, text: String, at: Vector3, yaw: float, height: float, ink: String, trim: String) -> void:
	var sign := Node3D.new()
	sign.name = text.to_pascal_case()
	sign.position = at
	sign.rotation.y = yaw
	site.add_child(sign)
	var letters := TextMesh.new()
	letters.text = text
	letters.font = ThemeDB.fallback_font
	letters.font_size = 72
	letters.pixel_size = height / 72.0
	letters.depth = .016
	var legend := _mesh(sign, "NeonLetters", letters, Vector3(0, 0, .043), 170.0)
	legend.material_override = _glow(ink, 2.8)
	var width := letters.get_aabb().size.x + .30
	var surround := TrafficArt.FixtureMesh.new()
	_form(surround, _box_mesh, Vector3.ZERO, Vector3(width, height + .17, .062), _finish("#23323a", .37, .29))
	var tube := _glow(trim, 2.5)
	for side: float in [-1.0, 1.0]:
		var edge := side * (height * .44 + .031)
		_member(surround, Vector3(-width * .5 + .069, edge, .042), Vector3(width * .5 - .069, edge, .042), .016, tube)
		var tip := side * (width * .5 - .040)
		_member(surround, Vector3(tip, -height * .44, .042), Vector3(tip, height * .44, .042), .016, tube)
	_mesh(sign, "NeonEnamelFrame", surround.bake(), Vector3.ZERO, 170.0)
	_spill(sign, Vector3(-width * .22, -.16, .34), ink, 5.5, .95)
	_spill(sign, Vector3(width * .22, -.16, .34), trim, 5.5, .95)

func _spill(parent: Node3D, at: Vector3, tint: String, distance: float, energy: float) -> void:
	var light := OmniLight3D.new()
	light.position = at
	light.light_color = Color(tint)
	light.light_specular = .90
	light.omni_range = distance
	light.omni_attenuation = 1.33
	light.distance_fade_enabled = true
	light.distance_fade_begin = 75.0
	light.distance_fade_length = 23.0
	light.hide()
	parent.add_child(light)
	_lights[light] = energy

func set_night_level(level: float) -> void:
	var twilight := smoothstep(.035, .82, level)
	for material: StandardMaterial3D in _glows:
		material.emission_energy_multiplier = _glows[material] * twilight
	for light: OmniLight3D in _lights:
		light.light_energy = _lights[light] * twilight
		light.visible = twilight > 0.0

func _process(delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var eye := camera.global_position
	for boat: Boat in _boats:
		if boat.root.global_position.distance_squared_to(eye) < BOAT_RANGE * BOAT_RANGE:
			boat.phase = fposmod(boat.phase + boat.rate * delta, TAU)
			boat.clock += delta
			_pose_boat(boat)
	_clock += delta
	_guest_tick += delta
	if _guest_tick < .045:
		return
	_guest_tick = fposmod(_guest_tick, .045)
	for guest: Guest in _guests:
		if guest.rig.body.global_position.distance_squared_to(eye) < GUEST_RANGE * GUEST_RANGE:
			_pose_guest(guest)

func _site(label: String, frame: Transform3D) -> Node3D:
	var site := Node3D.new()
	site.name = label
	add_child(site)
	site.global_transform = frame
	return site

func _finish(tint: String, roughness: float, metallic := 0.0, two_sided := false) -> StandardMaterial3D:
	var key := "%s/%s/%s/%s" % [tint, roughness, metallic, two_sided]
	if not _swatches.has(key):
		var material := StandardMaterial3D.new()
		material.albedo_color = Color(tint)
		material.roughness = roughness
		material.metallic = metallic
		material.cull_mode = BaseMaterial3D.CULL_DISABLED if two_sided else BaseMaterial3D.CULL_BACK
		_swatches[key] = material
	return _swatches[key]

func _glow(tint: String, energy: float) -> StandardMaterial3D:
	var material := _finish(tint, .24)
	material.emission_enabled = true
	material.emission = Color(tint)
	material.emission_energy_multiplier = 0.0
	_glows[material] = energy
	return material

func _mesh(parent: Node3D, label: String, mesh: Mesh, at: Vector3, distance: float) -> MeshInstance3D:
	var visual := MeshInstance3D.new()
	visual.name = label
	visual.mesh = mesh
	visual.position = at
	visual.visibility_range_end = distance
	visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(visual)
	return visual

func _form(kit: TrafficArt.FixtureMesh, mesh: Mesh, at: Vector3, size: Vector3, finish: Material,
		axes := Basis.IDENTITY) -> void:
	kit.add(mesh, Transform3D(axes.scaled_local(size), at), finish)

func _member(kit: TrafficArt.FixtureMesh, start: Vector3, end: Vector3, radius: float, finish: Material) -> void:
	var axis := end - start
	_form(kit, _round_mesh, start.lerp(end, .5), Vector3(radius * 2.0, axis.length(), radius * 2.0),
		finish, Basis(Quaternion(Vector3.UP, axis.normalized())))

func _quad(surface: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	for point: Vector3 in [a, b, c, b, d, c]:
		surface.add_vertex(point)
