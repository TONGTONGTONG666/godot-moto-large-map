extends Node3D

const TrafficArt := preload("res://scripts/regional_traffic_art.gd")
const PersonModel := preload("res://scripts/regional_traffic_person_model.gd")
const LivingFX := preload("res://scripts/coastal_living_fx.gd")
const RoadFinish := preload("res://assets/weather/road_surface.gdshader")
const MarketStone := preload("res://assets/surfaces/aerial_rocks_02_color.jpg")
const MarketNormal := preload("res://assets/surfaces/aerial_rocks_02_normal.jpg")
const DistantLightShader := preload("res://assets/coast/distant_city_lights.gdshader")
const BOAT_RANGE := 680.0
const GUEST_RANGE := 92.0
const LIGHT_RANGE := 2500.0
const LIGHT_CULL_RADIUS := LIGHT_RANGE + 150.0
const LIGHT_CULL_STEP := 95.0
const LIGHT_BUFFER_STRIDE := 16
const DECK_TOP := .602
const MEET_TWILIGHT := .035
const MEET_RANGE := 75.0
const GUEST_CHEER_TIME := 1.65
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

enum GuestPose { WATCHING, CAMERA, SEATED, CHATTING }
enum LampKind { STREET, WINDOW, BEACON, NEON }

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
	var cheer_until := -1.0

class MooredBoat:
	var hull: MeshInstance3D
	var phase: float
	var waterline: float

var _boats: Array[Boat] = []
var _moored_boats: Array[MooredBoat] = []
var _guests: Array[Guest] = []
var _night_meets: Array[Node3D] = []
var _distant_buffer := PackedFloat32Array()
var _distant_lights: MultiMeshInstance3D
var _distant_finish: ShaderMaterial
var _light_cull_center := Vector3(INF, INF, INF)
var _fire_flames: Array[MeshInstance3D] = []
var _fire_light: OmniLight3D
var _fire_finish: StandardMaterial3D
var _twilight := 0.0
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
	_add_night_meet(site, Vector3(15.2, deck_y + .022, -5.7))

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

func add_mirror_reservoir(pier: Transform3D, lake: Vector2, radii: Vector2, waterline: float,
		height_at: Callable) -> void:
	var dock := _site("MirrorPierFestoon", pier)
	_posted_festoon(dock, Vector3(-5.58, DECK_TOP, -2.75), Vector3(-5.58, DECK_TOP, 5.46), .39)
	var point := lake + Vector2(radii.x * .982, -6.0)
	var camp := _site("MirrorShoreCamp", global_transform * Transform3D(Basis.IDENTITY,
		Vector3(point.x, 0, point.y)))
	_camp_tent(camp, Vector3(0, 0, -4.6), .23, "#d9774d", height_at)
	_camp_tent(camp, Vector3(1.7, 0, 3.8), -.41, "#308e94", height_at)
	var hearth := _grounded_site(camp, "StoneCampfire", Vector3(-3.1, 0, -.1), height_at)
	_campfire(hearth, height_at)
	for index: int in 2:
		var chair := _grounded_site(camp, "FoldingChair", Vector3(-.6, 0, -1.64 + index * 3.1), height_at)
		_chair(chair, Basis(Vector3.UP, PI * -.5 + (.32 if index == 0 else -.33)), height_at)
	_guest(camp, _floor_at(camp, Vector3(-2.2, 0, -2.65), height_at), -PI * .56, GuestPose.WATCHING, 6)
	_guest(camp, _floor_at(camp, Vector3(-4.5, 0, 1.85), height_at), PI * .7, GuestPose.CAMERA, 2)
	for index: int in 3:
		var berth := lake + Vector2(radii.x * .908 + index * 4.0, -17.0 + index * 10.5)
		_moor(camp, berth, waterline, -.58 + index * .48, ["#c86a46", "#41a39e", "#d5ac53"][index], .76)
	_add_night_meet(camp, Vector3(25.0, 0, 12.0), height_at)

func is_night_meet_near(at: Vector3) -> bool:
	for meet: Node3D in _night_meets:
		if meet.is_visible_in_tree() and meet.global_position.distance_squared_to(at) <= MEET_RANGE * MEET_RANGE:
			return true
	return false

func cheer_nearby(at: Vector3, radius: float) -> int:
	var count := 0
	for guest: Guest in _guests:
		if not guest.rig.body.is_visible_in_tree() or guest.rig.body.global_position.distance_squared_to(at) > radius * radius:
			continue
		guest.cheer_until = _clock + GUEST_CHEER_TIME
		count += 1
	return count

func _add_night_meet(site: Node3D, at: Vector3, height_at := Callable()) -> void:
	var meet := Node3D.new()
	meet.name = "NightBikeMeet"
	meet.position = _floor_at(site, at, height_at) if height_at.is_valid() else at
	meet.visible = _twilight > 0.0
	site.add_child(meet)
	_night_meets.append(meet)
	for index: int in 3:
		var parked := Node3D.new()
		parked.name = "MeetBike%d" % index
		parked.position = Vector3(.78, .012, (index - 1) * 1.85)
		meet.add_child(parked)
		if height_at.is_valid():
			parked.position = _floor_at(meet, parked.position, height_at)
			var along := _floor_at(meet, parked.position + Vector3.RIGHT * .75, height_at) \
				- _floor_at(meet, parked.position - Vector3.RIGHT * .75, height_at)
			parked.rotation.z = atan2(along.y, along.x)
		var kit := TrafficArt.FixtureMesh.new()
		var glow := ["#f5a553", "#72c9ff", "#73e3d4"][index] as String
		_parked_motorcycle(kit, Vector3.ZERO, -PI * .5 + (.09 - index * .09),
			["#aa533b", "#254e78", "#247871"][index], glow)
		_mesh(parked, "ModifiedMotorcycle", kit.bake(), Vector3.ZERO, 135.0)
	for index: int in 2:
		var spot := Vector3(-1.00, .012, -.86 + index * 1.66)
		if height_at.is_valid():
			spot = _floor_at(meet, spot, height_at)
		_guest(meet, spot, .30 if index == 0 else PI - .32, GuestPose.CHATTING, index + 4)
	var warm := Vector3(.54, 0, -1.65)
	var blue := Vector3(.54, 0, 1.34)
	if height_at.is_valid():
		warm = _floor_at(meet, warm, height_at)
		blue = _floor_at(meet, blue, height_at)
	for entry: Array in [[warm, "#ffb465"], [blue, "#73c7ff"]]:
		var floor_point: Vector3 = entry[0]
		var light := _spill(meet, floor_point + Vector3.UP * .24, entry[1], 3.15, .68)
		light.light_energy = .68 * _twilight
		light.visible = _twilight > 0.0

func add_yun_view(frame: Transform3D) -> void:
	var site := _site("YunLookoutVignette", frame)
	var furniture := TrafficArt.FixtureMesh.new()
	_bistro(site, furniture, Vector3(-3.55, DECK_TOP, .42), PI * .5, "#3b859b", 1, .92, 1)
	var mount := Vector3(2.64, DECK_TOP, 4.55)
	var bronze := _finish("#778c8c", .30, .68)
	var ink := _finish("#28383e", .40, .39)
	var glass := _finish("#496e81", .15, .53)
	_form(furniture, _round_mesh, mount + Vector3.UP * .043, Vector3(.46, .086, .46), bronze)
	_form(furniture, _round_mesh, mount + Vector3.UP * .62, Vector3(.16, 1.17, .16), bronze)
	_form(furniture, _bulb_mesh, mount + Vector3.UP * 1.25, Vector3(.47, .29, .37), bronze)
	for side: float in [-1.0, 1.0]:
		var bore := mount + Vector3(side * .145, 1.34, 0)
		_member(furniture, bore + Vector3(0, .018, -.25), bore + Vector3(0, -.026, .29), .102, ink)
		_member(furniture, bore + Vector3(0, -.026, .282), bore + Vector3(0, -.027, .310), .080, glass)
	_guest(site, Vector3(2.64, DECK_TOP, 3.75), PI, GuestPose.WATCHING, 4)
	_guest(site, Vector3(-3.85, DECK_TOP, 4.46), PI - .23, GuestPose.CAMERA, 5)
	_mesh(site, "LookoutOpticsAndTerrace", furniture.bake(), Vector3.ZERO, 170.0)

func add_red_bay(frame: Transform3D, height_at: Callable) -> void:
	var site := _site("RedBayPortVignette", frame)
	var booth := _grounded_site(site, "PortRestBooth", Vector3(6.5, 0, -7.55), height_at)
	var furniture := TrafficArt.FixtureMesh.new()
	var bench := _floor_at(booth, Vector3(0, 0, .48), height_at)
	_bench(furniture, bench, Basis.IDENTITY, _footing(booth, height_at))
	_umbrella(furniture, _floor_at(booth, Vector3(0, 0, -.43), height_at) - Vector3.UP * .04,
		_finish("#b75346", .84, 0.0, true), 1.19)
	_mesh(booth, "CoveredSettee", furniture.bake(), Vector3.ZERO, 170.0)
	_guest(booth, bench, 0.0, GuestPose.SEATED, 3)
	_guest(site, _floor_at(site, Vector3(-6.6, 0, -8.3), height_at), -PI * .75, GuestPose.CAMERA, 6)
	_mounted_neon(site, "RED BAY PORT", Vector3(0, 4.85, -4.78), PI, .43, "#8bfde3", "#ff7d58", .18)
	_wall_festoon(site, Vector3(-7.2, 4.07, -5.06), Vector3(7.2, 4.07, -5.06), -4.60, .46)
	for window_x: float in [-4.65, 4.65]:
		add_distant_light(site.to_global(Vector3(window_x, 2.86, -4.93)), LampKind.WINDOW, .74)
	add_distant_light(site.to_global(Vector3(0, 4.86, -4.92)), LampKind.NEON, 1.09)

func add_mill_market(cafe: Transform3D, bay: Vector3, height_at: Callable) -> void:
	var cafe_site := _site("MillCafeTerrace", cafe)
	_ground_bistro(cafe_site, Vector3(-.90, 0, -7.75), height_at, "#428b7f", 2, 1)
	_wall_festoon(cafe_site, Vector3(-5.6, 3.0, -4.77), Vector3(5.6, 3.0, -4.77), -4.50, .47)
	_mounted_neon(cafe_site, "MILL CAFE", Vector3(0, 3.60, -4.64), PI, .34, "#ffce87", "#60d0b3", .14)
	var market := _site("MillMarketTerrace", global_transform * Transform3D(Basis.IDENTITY, bay))
	_ground_bistro(market, Vector3(-13.8, 0, .30), height_at, "#c16a48", 4, 1)
	_guest(market, _floor_at(market, Vector3(-13.0, 0, -2.30), height_at), PI * .36, GuestPose.WATCHING, 5)

func add_saltworks(frame: Transform3D, quay_face: float, quay_height: float, height_at: Callable) -> void:
	var shore := _site("SaltworksVisitorTerrace", frame)
	var picnic := _grounded_site(shore, "SaltPanPicnic", Vector3(-6.5, 0, -4.3), height_at)
	var furniture := TrafficArt.FixtureMesh.new()
	_picnic(furniture, _footing(picnic, height_at))
	_mesh(picnic, "TimberPicnicTable", furniture.bake(), Vector3.ZERO, 155.0)
	_guest(shore, _floor_at(shore, Vector3(-6.7, 0, -6.9), height_at), .30, GuestPose.CAMERA, 0)
	_guest(shore, _floor_at(shore, Vector3(-3.5, 0, -6.15), height_at), -.43, GuestPose.WATCHING, 7)
	_mounted_neon(shore, "SALTWORKS", Vector3(0, 2.61, -2.34), PI, .33, "#ffe1a3", "#76b6a8", .115)
	var quay := _site("SaltBreakwaterVignette", global_transform * Transform3D(Basis.IDENTITY,
		Vector3(0, quay_height - .025, quay_face + 1.0)))
	for span: Vector2 in [Vector2(1513, 1533), Vector2(1568, 1586)]:
		_posted_festoon(quay, Vector3(span.x, 0, 0), Vector3(span.y, 0, 0), .69)
	_moor(quay, Vector2(1521, quay_face - 27.0), 0.0, -.89, "#b97252", 1.24)
	_moor(quay, Vector2(1577, quay_face - 35.0), 0.0, -.38, "#427b8b", 1.37)

func add_south_cape(frame: Transform3D, inland: Vector3, height_at: Callable) -> void:
	var site := _site("SouthCapeLighthouseVignette", Transform3D(Basis.looking_at(-inland), frame.origin))
	_ground_bistro(site, Vector3(0, 0, 7.8), height_at, "#2f8193", 0, 0)
	for index: int in 2:
		var bike := _grounded_site(site, "LighthouseParkedBike", Vector3(2.6 + index * 1.28, 0, 4.35),
			height_at, true)
		var furniture := TrafficArt.FixtureMesh.new()
		_parked_motorcycle(furniture, Vector3.DOWN * .019, .27 + index * .16, ["#a94938", "#2a7079"][index])
		_mesh(bike, "LeaningMotorcycle", furniture.bake(), Vector3.ZERO, 155.0)
	_guest(site, _floor_at(site, Vector3(-3.5, 0, 5.35), height_at), .37, GuestPose.CAMERA, 2)
	_guest(site, _floor_at(site, Vector3(-4.55, 0, 6.72), height_at), -.12, GuestPose.WATCHING, 6)

func add_wind_view(frame: Transform3D, height_at: Callable) -> void:
	var site := _site("SaltPineWindVignette", frame)
	var rest := _grounded_site(site, "TurbineViewingBench", Vector3(5.3, 0, -1.72), height_at)
	var furniture := TrafficArt.FixtureMesh.new()
	_bench(furniture, Vector3.ZERO, Basis(Vector3.UP, -PI * .40), _footing(rest, height_at))
	_mesh(rest, "RidgeBench", furniture.bake(), Vector3.ZERO, 155.0)
	_guest(site, _floor_at(site, Vector3(6.15, 0, .30), height_at), PI * .44, GuestPose.CAMERA, 3)
	_guest(site, _floor_at(site, Vector3(5.0, 0, -3.70), height_at), PI * .49, GuestPose.WATCHING, 2)

func _floor_at(site: Node3D, at: Vector3, height_at: Callable) -> Vector3:
	var world := get_parent_node_3d()
	var point := world.to_local(site.to_global(at))
	point.y = height_at.call(point.x, point.z)
	return site.to_local(world.to_global(point))

func _grounded_site(site: Node3D, label: String, at: Vector3, height_at: Callable, align := false) -> Node3D:
	var fixture := Node3D.new()
	fixture.name = label
	fixture.position = _floor_at(site, at, height_at)
	if align:
		var span_x := _floor_at(site, at + Vector3.RIGHT * .60, height_at) \
			- _floor_at(site, at - Vector3.RIGHT * .60, height_at)
		var span_z := _floor_at(site, at + Vector3.BACK * .87, height_at) \
			- _floor_at(site, at - Vector3.BACK * .87, height_at)
		var up := span_z.cross(span_x).normalized()
		fixture.basis = Basis.looking_at(-span_z.normalized(), up)
	site.add_child(fixture, true)
	return fixture

func _footing(site: Node3D, height_at: Callable) -> Callable:
	return func(at: Vector3) -> Vector3: return _floor_at(site, at, height_at)

func _ground_bistro(site: Node3D, at: Vector3, height_at: Callable, color: String, style: int, guests: int) -> void:
	var terrace := _grounded_site(site, "BistroSet", at, height_at)
	var furniture := TrafficArt.FixtureMesh.new()
	_bistro(terrace, furniture, Vector3.ZERO, PI * .5, color, style, 1.0, guests, _footing(terrace, height_at))
	_mesh(terrace, "BistroFurniture", furniture.bake(), Vector3.ZERO, 155.0)

func _camp_tent(site: Node3D, at: Vector3, yaw: float, color: String, height_at: Callable) -> void:
	var tent := _grounded_site(site, "AFrameTent", at, height_at)
	tent.rotation.y = yaw
	var corners := PackedVector3Array()
	for point: Vector3 in [Vector3(-1.26, 0, -1.40), Vector3(1.26, 0, -1.40),
			Vector3(-1.26, 0, 1.40), Vector3(1.26, 0, 1.40)]:
		corners.append(_floor_at(tent, point, height_at))
	var front := corners[0].lerp(corners[1], .5) + Vector3.UP * 1.47
	var back := corners[2].lerp(corners[3], .5) + Vector3.UP * 1.40
	var tarp := SurfaceTool.new()
	tarp.begin(Mesh.PRIMITIVE_TRIANGLES)
	_quad(tarp, corners[0], corners[2], front, back)
	_quad(tarp, front, back, corners[1], corners[3])
	for point: Vector3 in [corners[2], back, corners[3]]:
		tarp.add_vertex(point)
	tarp.generate_normals()
	var kit := TrafficArt.FixtureMesh.new()
	kit.add(tarp.commit(), Transform3D.IDENTITY, _finish(color, .88, 0.0, true))
	var alloy := _finish("#dbc9a6", .57, .16)
	var canvas := _finish("#312c29", .91, 0.0, true)
	var entrance := SurfaceTool.new()
	entrance.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sill := corners[0].lerp(corners[1], .5)
	for point: Vector3 in [sill.lerp(corners[0], .77), front - Vector3.UP * .27, sill.lerp(corners[1], .77)]:
		entrance.add_vertex(point + Vector3.BACK * .055)
	entrance.generate_normals()
	kit.add(entrance.commit(), Transform3D.IDENTITY, canvas)
	for index: int in 4:
		var corner := corners[index]
		var tip := front if index < 2 else back
		_member(kit, corner, tip, .031, alloy)
		var stake := _floor_at(tent, corner * 1.19, height_at)
		_member(kit, tip.lerp(corner, .42), stake + Vector3.UP * .047, .009, alloy)
	_mesh(tent, "StitchedCanvasAndGuyLines", kit.bake(), Vector3.ZERO, 170.0)

func _campfire(site: Node3D, height_at: Callable) -> void:
	var stone := TrafficArt.FixtureMesh.new()
	for index: int in 12:
		var angle := index * TAU / 12.0
		var rim := _floor_at(site, Vector3(cos(angle), 0, sin(angle)) * .65, height_at)
		_form(stone, _bulb_mesh, rim + Vector3.UP * .124, Vector3(.35, .29, .38),
			_finish(["#79736d", "#9b8e7a", "#656661"][index % 3], .94), Basis(Vector3.UP, angle))
	var soil := _finish("#36302a", .96)
	_form(stone, _round_mesh, Vector3(0, .029, 0), Vector3(1.14, .12, 1.14), soil)
	for index: int in 5:
		var angle := index * TAU / 5.0
		var radial := Vector3(cos(angle), 0, sin(angle))
		_member(stone, radial * .40 + Vector3.UP * .14,
			radial * -.23 + Vector3.UP * (.19 + index * .029), .087, _finish("#493024", .92))
	_mesh(site, "FireRingAndLogs", stone.bake(), Vector3.ZERO, 140.0)
	_fire_finish = _glow("#ff8230", 2.9)
	var flame_mesh := SphereMesh.new()
	flame_mesh.radial_segments = 7
	flame_mesh.rings = 3
	for index: int in 5:
		var radial := Vector2.from_angle(index * TAU / 5.0) * (.08 + index * .037)
		var flame := _mesh(site, "CampfireFlame", flame_mesh, Vector3(radial.x, .27, radial.y), 105.0)
		flame.material_override = _fire_finish
		_fire_flames.append(flame)
	_fire_light = _spill(site, Vector3(0, .48, 0), "#ff9b52", 4.25, .86)
	_pose_fire()

func _pose_fire() -> void:
	for index: int in _fire_flames.size():
		var flame := _fire_flames[index]
		var phase := _clock * (10.7 + index * 1.35) + index * 2.41
		var jump := .41 + .10 * sin(phase) + .048 * sin(phase * 1.83)
		flame.scale = Vector3(.21, jump, .18)
		flame.position.y = .18 + jump * .34
		flame.rotation.z = .32 * sin(phase * .77)
	_fire_finish.emission_energy_multiplier = _twilight * (2.92 + .26 * sin(_clock * 14.3))
	_fire_light.light_energy = _twilight * (.82 + .14 * sin(_clock * 11.1) + .06 * sin(_clock * 19.5))

func _chair(site: Node3D, axes: Basis, height_at: Callable) -> void:
	var kit := TrafficArt.FixtureMesh.new()
	var oak := _finish("#a6744d", .73)
	_form(kit, _box_mesh, axes * Vector3(0, .40, 0), Vector3(.58, .076, .47), oak, axes)
	for side: float in [-1.0, 1.0]:
		var leg_x := side * .232
		_member(kit, _floor_at(site, axes * Vector3(leg_x, 0, -.245), height_at),
			axes * Vector3(leg_x, .81, .293), .029, oak)
		_member(kit, _floor_at(site, axes * Vector3(leg_x, 0, .258), height_at),
			axes * Vector3(leg_x, .41, -.228), .029, oak)
	_form(kit, _box_mesh, axes * Vector3(0, .70, .267), Vector3(.57, .17, .052), oak, axes)
	_mesh(site, "FoldingOakSeat", kit.bake(), Vector3.ZERO, 155.0)

func _bench(kit: TrafficArt.FixtureMesh, at: Vector3, axes: Basis, floor_at: Callable) -> void:
	var oak := _finish("#a77951", .76)
	var metal := _finish("#3c4a47", .57, .30)
	for leg_x: float in [-.74, .74]:
		for leg_z: float in [-.19, .19]:
			var foot: Vector3 = floor_at.call(at + axes * Vector3(leg_x, 0, leg_z))
			_member(kit, foot, at + axes * Vector3(leg_x, .44, leg_z), .041, metal)
		_member(kit, at + axes * Vector3(leg_x, .42, .19), at + axes * Vector3(leg_x, .93, .29), .035, metal)
	for index: int in 3:
		_form(kit, _box_mesh, at + axes * Vector3(0, .435, (index - 1) * .144),
			Vector3(1.93, .055, .132), oak, axes)
	for height: float in [.68, .84]:
		_form(kit, _box_mesh, at + axes * Vector3(0, height, .21 + (height - .60) * .18),
			Vector3(1.93, .125, .044), oak, axes)

func _picnic(kit: TrafficArt.FixtureMesh, floor_at: Callable) -> void:
	var oak := _finish("#aa8058", .76)
	var braces := _finish("#765641", .78)
	for leg_x: float in [-.67, .67]:
		for side: float in [-1.0, 1.0]:
			_member(kit, floor_at.call(Vector3(leg_x, 0, side * .66)), Vector3(leg_x, .75, side * .27), .065, braces)
		_member(kit, Vector3(leg_x, .40, -.78), Vector3(leg_x, .40, .78), .053, braces)
	for index: int in 5:
		_form(kit, _box_mesh, Vector3(0, .755, (index - 2) * .155), Vector3(1.98, .08, .144), oak)
	for side: float in [-1.0, 1.0]:
		for index: int in 2:
			_form(kit, _box_mesh, Vector3(0, .454, side * (.53 + index * .146)), Vector3(1.98, .066, .135), oak)

func _posted_festoon(site: Node3D, start: Vector3, end: Vector3, sag: float) -> void:
	var kit := TrafficArt.FixtureMesh.new()
	var metal := _finish("#454c48", .56, .37)
	for at: Vector3 in [start, end]:
		_form(kit, _round_mesh, at + Vector3.UP * .055, Vector3(.29, .11, .29), metal)
		_member(kit, at, at + Vector3.UP * 2.75, .049, metal)
	_mesh(site, "FestoonMounts", kit.bake(), Vector3.ZERO, 175.0)
	_festoon(site, start + Vector3.UP * 2.71, end + Vector3.UP * 2.71, sag)

func _wall_festoon(site: Node3D, start: Vector3, end: Vector3, wall_z: float, sag: float) -> void:
	var kit := TrafficArt.FixtureMesh.new()
	for at: Vector3 in [start, end]:
		_member(kit, at, Vector3(at.x, at.y, wall_z), .038, _finish("#434743", .57, .34))
	_mesh(site, "WallFestoonBrackets", kit.bake(), Vector3.ZERO, 175.0)
	_festoon(site, start, end, sag)

func _mounted_neon(site: Node3D, message: String, at: Vector3, yaw: float, height: float,
		ink: String, trim: String, wall_depth: float) -> void:
	var kit := TrafficArt.FixtureMesh.new()
	var inward := Vector3.FORWARD.rotated(Vector3.UP, yaw)
	_member(kit, at, at + inward * wall_depth, .095, _finish("#322f2b", .69, .28))
	_mesh(site, "SignWallMount", kit.bake(), Vector3.ZERO, 170.0)
	_neon(site, message, at, yaw, height, ink, trim)

func _moor(site: Node3D, at: Vector2, waterline: float, yaw: float, paint: String, size: float) -> void:
	var boat := MooredBoat.new()
	var mooring := Node3D.new()
	mooring.name = "MooredSkiff"
	site.add_child(mooring, true)
	mooring.global_transform = global_transform * Transform3D(Basis(Vector3.UP, yaw),
		Vector3(at.x, waterline, at.y))
	boat.hull = _mesh(mooring, "PaintedWoodSkiff", _skiff(paint), Vector3.ZERO, BOAT_RANGE)
	boat.hull.scale = Vector3.ONE * size
	boat.phase = _moored_boats.size() * 1.87
	boat.waterline = size * .038
	_moored_boats.append(boat)
	_rock_moored_boat(boat)

func _skiff(paint: String) -> ArrayMesh:
	var kit := TrafficArt.FixtureMesh.new()
	var stations := PackedVector3Array([Vector3(.032, .47, -2.45), Vector3(.38, .33, -1.83),
		Vector3(.71, .25, -.72), Vector3(.73, .225, .55), Vector3(.52, .27, 1.91)])
	var planks := SurfaceTool.new()
	planks.begin(Mesh.PRIMITIVE_TRIANGLES)
	var trim := _finish("#e0b17d", .68)
	for index: int in range(stations.size() - 1):
		var front := stations[index]
		var back := stations[index + 1]
		for side: float in [-1.0, 1.0]:
			var rail_a := Vector3(front.x * side, front.y, front.z)
			var rail_b := Vector3(back.x * side, back.y, back.z)
			var bottom_a := Vector3(rail_a.x * .65, -.19, rail_a.z)
			var bottom_b := Vector3(rail_b.x * .65, -.19, rail_b.z)
			_quad(planks, rail_a, bottom_a, rail_b, bottom_b)
			_member(kit, rail_a, rail_b, .046, trim)
		_quad(planks, Vector3(-front.x * .65, -.19, front.z), Vector3(front.x * .65, -.19, front.z),
			Vector3(-back.x * .65, -.19, back.z), Vector3(back.x * .65, -.19, back.z))
	_quad(planks, Vector3(-.52, .27, 1.91), Vector3(.52, .27, 1.91),
		Vector3(-.34, -.19, 1.91), Vector3(.34, -.19, 1.91))
	planks.generate_normals()
	kit.add(planks.commit(), Transform3D.IDENTITY, _finish(paint, .45, 0.0, true))
	for seat_z: float in [-1.24, -.18, 1.04]:
		_form(kit, _box_mesh, Vector3(0, .131, seat_z), Vector3(.99, .076, .28), trim)
	var oak := _finish("#946445", .69)
	_member(kit, Vector3(-.24, .20, -1.51), Vector3(.32, .20, 1.27), .027, oak)
	_form(kit, _box_mesh, Vector3(.36, .20, 1.49), Vector3(.17, .06, .47), trim, Basis(Vector3.UP, .19))
	return kit.bake()

func _rock_moored_boat(boat: MooredBoat) -> void:
	var phase := _clock + boat.phase
	boat.hull.position.y = boat.waterline + sin(phase * 1.23) * .055
	boat.hull.rotation = Vector3(sin(phase * .79) * .025, sin(phase * .41) * .042, sin(phase * 1.04) * .048)

func add_distant_light(at: Vector3, kind: LampKind, energy: float) -> void:
	var index := float(_distant_buffer.size()) / LIGHT_BUFFER_STRIDE
	var variant := fposmod(index * .61803399, 1.0)
	var phase := 0.0 if kind == LampKind.BEACON else variant
	var diameter := 1.24 if kind == LampKind.BEACON else lerpf(.67, 1.05, variant)
	var origin := to_local(at)
	# 三行实例变换之后依次写入灯型、相位、直径及亮度。
	_distant_buffer.append_array(PackedFloat32Array([
		1.0, 0.0, 0.0, origin.x,
		0.0, 1.0, 0.0, origin.y,
		0.0, 0.0, 1.0, origin.z,
		float(kind) / 3.0, phase, diameter, energy,
	]))

func add_distant_lights(world: Node3D) -> void:
	var land: Node3D = world.mainland
	for side: float in [-1.0, 1.0]:
		var edge: float = land.BRIDGE_Z + side * (land.BRIDGE_WIDTH * .5 + .06)
		for rail_x: int in range(ceili(land.bridge[0].x) + 15, int(land.BRIDGE_END) - 8, 15):
			add_distant_light(world.to_global(Vector3(rail_x, land._bridge_height(rail_x) + 1.10, edge)),
				LampKind.STREET, .92)
		for tower_x: float in [620.0, 884.0]:
			var cap := Vector3(tower_x, land._bridge_height(tower_x) + 35.25, land.BRIDGE_Z + side * 6.85)
			add_distant_light(world.to_global(cap), LampKind.BEACON, 1.35)
	for rotor: Node3D in land.scenery._rotors:
		var hub: Node3D = rotor.get_parent_node_3d()
		add_distant_light(hub.to_global(Vector3(0, rotor.position.y + .93, -.20)), LampKind.BEACON, 1.24)
	for lamp: SpotLight3D in world.town_lamps:
		add_distant_light(lamp.global_position, LampKind.STREET, .94)
	for home: Node in world.get_children():
		if not home is Node3D or home.get_child_count() == 0 \
				or home.get_child(0).scene_file_path != world.City.APARTMENT.resource_path:
			continue
		for index: int in 4:
			var window := Vector3(-3.28 + index * 2.17, 3.75 + float(index % 3) * 1.47, 5.07)
			var kind := LampKind.WINDOW if index % 3 != 0 else LampKind.STREET
			add_distant_light(home.to_global(window), kind, .85)
	var cityscape: Node3D = world.regional._scenery
	for mount: Dictionary in cityscape._lamp_mounts:
		var bulb: Transform3D = mount.pose
		add_distant_light(world.to_global(bulb.origin), LampKind.STREET, .88)
	for block in cityscape._blocks:
		var windows: Array = []
		for kind: String in ["window", "harbor_glazing", "tower_glass", "shop_glass"]:
			windows.append_array(block.props.get(kind, []))
		var count := mini(windows.size(), 3)
		for index: int in count:
			var selected := floori((index + .25 + .11 * (block.variation % 5)) * windows.size() / count)
			var pane: Transform3D = windows[selected][0]
			var kind := LampKind.STREET if (block.variation + index) % 3 == 0 else LampKind.WINDOW
			if block.style == "harbor" and index == 0 and block.variation % 2 == 0:
				kind = LampKind.NEON
			add_distant_light(block.root.to_global(_window_lamp(pane, block.solids)), kind, .87)

	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_custom_data = true
	batch.mesh = QuadMesh.new()
	batch.instance_count = int(float(_distant_buffer.size()) / LIGHT_BUFFER_STRIDE)
	batch.buffer = _distant_buffer
	_distant_finish = ShaderMaterial.new()
	_distant_finish.shader = DistantLightShader
	_distant_lights = MultiMeshInstance3D.new()
	_distant_lights.name = "ContinentalDistantLights"
	_distant_lights.multimesh = batch
	_distant_lights.material_override = _distant_finish
	_distant_lights.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_distant_lights.visibility_range_end = LIGHT_RANGE
	_distant_lights.ignore_occlusion_culling = true
	_distant_lights.hide()
	add_child(_distant_lights)

func _window_lamp(pane: Transform3D, solids: Array) -> Vector3:
	var closest := INF
	var outward := pane.basis.z.normalized()
	var pane_normal := outward
	for solid: Array in solids:
		var basis := Basis(Vector3.UP, solid[3])
		var relative := basis.inverse() * (pane.origin - Vector3(solid[1]))
		var half: Vector3 = solid[2] * .5
		var clamped := relative.clamp(-half, half)
		var offset := basis * (relative - clamped)
		var distance := offset.length_squared()
		if distance < .00001 or distance >= closest:
			continue
		if absf(offset.normalized().dot(pane_normal)) > .78:
			outward = pane_normal * signf(offset.dot(pane_normal))
			closest = distance
	return pane.origin + outward * (pane.basis.z.length() * .5 + .045)

func _update_light_culling(eye: Vector3) -> void:
	var center := _distant_lights.to_local(eye)
	if center.distance_squared_to(_light_cull_center) <= LIGHT_CULL_STEP * LIGHT_CULL_STEP:
		return
	_light_cull_center = center
	# 全图批次共用一个包围盒，逐灯的实际可见距离在顶点着色器计算。
	var extent := Vector3.ONE * LIGHT_CULL_RADIUS
	_distant_lights.custom_aabb = AABB(center - extent, extent * 2.0)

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
		style: int, canopy_scale := 1.0, guest_count := 2, floor_at := Callable()) -> void:
	var axes := Basis(Vector3.UP, yaw)
	var metal := _finish("#424b50", .42, .45)
	var wood := _finish("#b8885e", .65)
	var enamel := _finish("#ebddc4", .54)
	_form(kit, _round_mesh, at + Vector3.UP * .73, Vector3(.81, .058, .81), wood)
	_form(kit, _round_mesh, at + Vector3.UP * .345, Vector3(.055, .69, .055), metal)
	var foot_size := Vector3(.21, .087, .21) if floor_at.is_valid() else Vector3(.52, .077, .52)
	_form(kit, _round_mesh, at + Vector3.UP * (.031 if floor_at.is_valid() else .041), foot_size, metal)
	var umbrella_at := at - Vector3.UP * .04 if floor_at.is_valid() else at
	_umbrella(kit, umbrella_at, _finish(stripe, .89, 0.0, true), canopy_scale)
	for side: float in [-1.0, 1.0]:
		var seat := at + axes.x * side * .89
		if floor_at.is_valid():
			seat = floor_at.call(seat)
		var chair := Basis.looking_at(-axes.x * side)
		_form(kit, _round_mesh, seat + Vector3.UP * .437, Vector3(.47, .066, .42), wood, chair)
		for leg_side: float in [-1.0, 1.0]:
			for depth: float in [-1.0, 1.0]:
				var foot := seat + chair * Vector3(leg_side * .18, .024, depth * .158)
				var joint := foot + Vector3.UP * .406
				if floor_at.is_valid():
					foot = floor_at.call(foot)
				_member(kit, foot, joint, .018, metal)
			var back := seat + chair * Vector3(leg_side * .176, .43, .173)
			_member(kit, back, back + chair * Vector3(0, .37, .055), .019, metal)
		_form(kit, _box_mesh, seat + chair * Vector3(0, .741, .217), Vector3(.40, .116, .038), wood, chair)
		var cup := at + axes.x * side * .258 + axes.z * .12
		_form(kit, _round_mesh, cup + Vector3.UP * .766, Vector3(.115, .015, .115), enamel)
		_form(kit, _round_mesh, cup + Vector3.UP * .798, Vector3(.063, .055, .063), enamel)
		_form(kit, _round_mesh, cup + Vector3.UP * .827, Vector3(.047, .004, .047), _finish("#694735", .57))
		if guest_count > int(side > 0.0):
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

func _parked_motorcycle(kit: TrafficArt.FixtureMesh, at: Vector3, yaw: float, paint: String, trim := "") -> void:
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
		_finish("#d7d9c8", .22) if trim.is_empty() else _glow("#e0f1ff", 2.4), frame.basis)
	_form(kit, _box_mesh, frame * Vector3(0, .74, .69), Vector3(.16, .062, .046),
		_finish("#a84143", .30) if trim.is_empty() else _glow("#f55d53", 1.65), frame.basis)
	if not trim.is_empty():
		for side: float in [-1.0, 1.0]:
			_form(kit, _box_mesh, frame * Vector3(side * .15, .49, .05), Vector3(.035, .047, .78),
				_glow(trim, 2.1), frame.basis)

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
	var shoulder := Quaternion.IDENTITY
	var elbow := Quaternion.IDENTITY
	match guest.pose:
		GuestPose.CAMERA:
			shoulder = Quaternion.from_euler(Vector3(1.17 + lean, -.13, -.20))
			elbow = Quaternion(Vector3.RIGHT, .87 + turn * .053)
		GuestPose.SEATED:
			shoulder = Quaternion(Vector3.RIGHT, .12)
			elbow = Quaternion(Vector3.RIGHT, 1.20 + turn * .24)
			figure.set_bone_pose_rotation(PersonModel.LEFT_ELBOW, Quaternion(Vector3.RIGHT, 1.14))
		GuestPose.CHATTING:
			shoulder = Quaternion.from_euler(Vector3(.31 + .15 * sin(time * 1.2), -.10, -.25))
			elbow = Quaternion(Vector3.RIGHT, .75 + .26 * turn)
	var seated := guest.pose == GuestPose.SEATED
	figure.position.y = -.425 if seated else 0.0
	if guest.cheer_until > _clock:
		var elapsed := GUEST_CHEER_TIME - (guest.cheer_until - _clock)
		var blend := smoothstep(0.0, .21, elapsed) * (1.0 - smoothstep(1.10, GUEST_CHEER_TIME, elapsed))
		shoulder = shoulder.slerp(Quaternion.from_euler(Vector3(.96, -.19, -.82 + sin(elapsed * 15.0) * .21)), blend)
		elbow = elbow.slerp(Quaternion(Vector3.RIGHT, .91), blend)
		if not seated:
			figure.position.y = sin(PI * minf(elapsed / .44, 1.0)) * .12
	figure.set_bone_pose_rotation(PersonModel.RIGHT_SHOULDER, shoulder)
	figure.set_bone_pose_rotation(PersonModel.RIGHT_ELBOW, elbow)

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

func _spill(parent: Node3D, at: Vector3, tint: String, distance: float, energy: float) -> OmniLight3D:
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
	return light

func set_night_level(level: float) -> void:
	_twilight = smoothstep(MEET_TWILIGHT, .82, level)
	for meet: Node3D in _night_meets:
		meet.visible = _twilight > 0.0
	for material: StandardMaterial3D in _glows:
		material.emission_energy_multiplier = _glows[material] * _twilight
	for light: OmniLight3D in _lights:
		light.light_energy = _lights[light] * _twilight
		light.visible = _twilight > 0.0
	if _distant_lights != null:
		_distant_lights.visible = _twilight > 0.0
		_distant_finish.set_shader_parameter(&"night_level", _twilight)
		var camera := get_viewport().get_camera_3d()
		if _distant_lights.visible and camera != null:
			_update_light_culling(camera.global_position)
	if _fire_light != null:
		_pose_fire()

func _process(delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var eye := camera.global_position
	if _distant_lights != null and _distant_lights.visible:
		_update_light_culling(eye)
	for boat: Boat in _boats:
		if boat.root.global_position.distance_squared_to(eye) < BOAT_RANGE * BOAT_RANGE:
			boat.phase = fposmod(boat.phase + boat.rate * delta, TAU)
			boat.clock += delta
			_pose_boat(boat)
	_clock += delta
	for boat: MooredBoat in _moored_boats:
		if boat.hull.global_position.distance_squared_to(eye) < BOAT_RANGE * BOAT_RANGE:
			_rock_moored_boat(boat)
	if _fire_light != null and _fire_light.global_position.distance_squared_to(eye) < 120.0 * 120.0:
		_pose_fire()
	_guest_tick += delta
	if _guest_tick < .045:
		return
	_guest_tick = fposmod(_guest_tick, .045)
	for guest: Guest in _guests:
		if guest.rig.body.is_visible_in_tree() and guest.rig.body.global_position.distance_squared_to(eye) < GUEST_RANGE * GUEST_RANGE:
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
	material.emission_energy_multiplier = energy * _twilight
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
