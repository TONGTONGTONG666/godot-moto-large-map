extends RefCounted
## Original parametric assemblies. All parts are batched within their own moving group.
const Catalog = preload("res://scripts/bike_catalog.gd")
const BikeMaterials = preload("res://scripts/bike_materials.gd")
const FairingShapes = preload("res://scripts/bike_fairing_shapes.gd")
const Rider = preload("res://scripts/ride_rider.gd")
const Parts = preload("res://scripts/street_650_cockpit.gd")
const FleetCockpit = preload("res://scripts/fleet_cockpit.gd")
const Windscreen = preload("res://assets/models/bike_windscreen.gdshader")
const BODY_SLICES := 24
const FLANK_STRIPS := [0.0, .13, .31, .48, .65, .81, 1.0]
const TERRAIN_SHELLS := ["rally", "tower", "beak", "tour", "utility", "enduro", "fat_trail", "supermoto"]
const SKID_SETBACK := {"utility": .094, "enduro": .080, "fat_trail": .112}

var _batches := {}
var _finishes := {}
var _style: Dictionary
var _fairing_shape: Dictionary
var _shell: String
var _seat: float
var _front_z: float
var _rear_z: float
var _width: float
var _trail: bool
var _sport: bool
var _adv: bool
var _cruiser: bool
var _block_tread: bool

func build(profile: Dictionary) -> Node3D:
	_style = profile.visual
	_shell = _style.shell
	_seat = float(profile.specs.seat_height_mm) * .001
	_front_z = -float(profile.wheelbase) * .5
	_rear_z = -_front_z
	_width = _style.width
	_trail = profile.kind in ["dirt", "motard"]
	_sport = profile.kind == "sport"
	_adv = profile.kind in ["adv", "touring"]
	_cruiser = profile.kind == "cruiser"
	_block_tread = profile.kind in ["dirt", "adv"]
	_fairing_shape = FairingShapes.for_model(profile.id, profile.kind) if _sport or _adv else {}
	if _trail:
		_fairing_shape = FairingShapes.SHAPES.get(profile.id, {})
	var paint := Color(profile.color)
	BikeMaterials.paint(_material("Catalog body paint", paint, .16, .35), profile.kind, false, true)
	var fender := _material("front_fender", paint, .09, .44)
	fender.resource_name = "Catalog body paint"
	fender.cull_mode = BaseMaterial3D.CULL_DISABLED
	BikeMaterials.paint(fender, profile.kind, true, true)
	BikeMaterials.paint(_material("Accent", Color(_style.accent), .09, .43), profile.kind, true, true)
	BikeMaterials.molded_trim(_material("Molded trim", Color("#303437"), 0.0, .68), true)
	_finishes["Frame"] = BikeMaterials.hardware("Powder-coated frame", Color("#313638"), .29, .55, 1)
	_finishes["rear_hugger"] = _finishes.Frame
	_finishes["Engine"] = BikeMaterials.hardware("Cast engine alloy", Color("#596065"), .57, .51, 1)
	_finishes["Alloy"] = BikeMaterials.hardware("Brushed alloy", Color("#899091"), .75, .43, 2)
	_finishes["Rim spoked edge"] = _finishes.Alloy
	_finishes["Brake"] = BikeMaterials.hardware("Satin stainless", Color("#747977"), .75, .42, 2)
	_finishes["Exhaust"] = BikeMaterials.hardware("Drawn exhaust shell",
		Color("#888177" if _sport or _adv else "#787d7e"), .76, .39, 2)
	_finishes["Rotor"] = BikeMaterials.wheel(BikeMaterials.WheelFinish.ROTOR)
	var tread := BikeMaterials.WheelFinish.ROAD
	if _block_tread:
		tread = BikeMaterials.WheelFinish.BLOCK
	elif _sport or profile.kind == "motard":
		tread = BikeMaterials.WheelFinish.SPORT
	_finishes["Tire"] = BikeMaterials.wheel(tread)
	var saddle_color := Color("#37302c") if _shell in ["heritage", "classic"] else Color("#252629")
	_finishes["Saddle"] = BikeMaterials.hardware("Grained saddle vinyl", saddle_color, 0.0, .73, 1)
	_material("Seat stitch", saddle_color.lightened(.22 if _shell in ["heritage", "classic", "streamlined"] else .15), 0.0, .83)
	_material("Panel joint", Color("#24282a"), 0.0, .76)
	_material("Radiator fin", Color("#4b4d4c"), .30, .73)
	_material("Fork", Color("#b28a4f" if _style.get("gold_fork", false) else "#69747c"), .72, .33)
	var screen := ShaderMaterial.new()
	screen.shader = Windscreen
	screen.resource_name = "Formed polycarbonate"
	_finishes["Screen"] = screen
	_material("Optical reflector", Color("#76848b"), .84, .26)
	var cover := _material("Lamp cover", Color("#b1c8ce"), .04, .096)
	cover.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	cover.albedo_color.a = .16
	cover.clearcoat_enabled = true
	cover.clearcoat = .84
	_material("Smoked lens surround", Color("#303a41"), .16, .30)
	_material("LED", Color("#aac2cf"), .08, .23, .28)
	_material("Tail", Color("#8f1726"), 0.0, .24)
	_material("Signal", Color("#925226"), 0.0, .27)

	var root := Node3D.new()
	root.name = profile.id
	var body := _anchor(root, "Body", Vector3.ZERO)
	var front_section := _section(_style.front)
	var rear_section := _section(_style.rear)
	var rear_hub := Vector3(0, rear_section.y, _rear_z)
	var front_hub := Vector3(0, front_section.y, _front_z)
	var rake := deg_to_rad(float(_style.rake))
	var fork_axis := Vector3(0, cos(rake), sin(rake))
	var head_height := _seat + (.205 if _cruiser else (.08 if _sport else .135))
	var fork_length := (head_height - front_hub.y) / fork_axis.y
	var steering := _anchor(root, "Steering", front_hub + fork_axis * fork_length)
	_anchor(steering, "SteeringAxis", fork_axis)
	var axle := -fork_axis * fork_length
	var front_wheel := _anchor(steering, "FrontWheel", axle)
	var fork_lower := _anchor(steering, "FrontHardware", axle)
	var rear_wheel := _anchor(body, "RearWheel", rear_hub)
	var rear_hardware := _anchor(body, "RearHardware", rear_hub)
	_anchor(front_wheel, "FrontTireSection", Vector3(front_section.x, front_section.y, 0))
	_anchor(rear_wheel, "RearTireSection", Vector3(rear_section.x, rear_section.y, 0))
	var wide := maxf(front_section.x + .044, .103)
	var spoked: bool = _trail or profile.kind == "adv"
	_wheel(front_wheel, fork_lower, front_section, _style.front, wide, spoked, false)
	_wheel(rear_wheel, rear_hardware, rear_section, _style.rear, rear_section.x + .026, spoked, true)
	_forks(steering, fork_lower, axle, fork_axis, wide, head_height - front_hub.y)
	_tail_support(body, rear_hub, rear_section)
	_engine(body, profile, steering.position, fork_axis)
	_bodywork(body, steering, front_section, front_hub, profile.suspension)
	_controls(steering, body, profile.kind)

	for group: Node3D in _batches:
		var surfaces: Dictionary = _batches[group]
		for finish: String in surfaces:
			var instance := MeshInstance3D.new()
			instance.name = finish.replace(" ", "_")
			var surface: SurfaceTool = surfaces[finish]
			surface.index()
			instance.mesh = surface.commit()
			instance.material_override = _finishes[finish]
			if finish == "Tire":
				instance.set_instance_shader_parameter("tire_section", front_section if group == front_wheel else rear_section)
			elif finish == "Rotor":
				var rear := group == rear_wheel
				var size: Vector3 = _style.rear if rear else _style.front
				instance.set_instance_shader_parameter("rotor_radius", _rotor_radius(size.z * .0127, rear))
			elif finish == "Screen":
				instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			group.add_child(instance)
	return root

func _section(size: Vector3) -> Vector2:
	return Vector2(size.x * .0005, Catalog.tire_radius(size))

func _wheel(wheel: Node3D, hardware: Node3D, section: Vector2, size: Vector3,
		leg_spacing: float, spoked: bool, rear: bool) -> void:
	var rim := size.z * .0127
	var radius := section.y
	var half := section.x
	var spin := Basis(Vector3.BACK, PI * .5)
	_tire(wheel, section, rim)
	_ring(wheel, Vector3.ZERO, rim - .024, rim + .004, half * .78, "Frame", spin, 44)
	for side: float in [-1, 1]:
		_ring(wheel, Vector3(side * half * .77, 0, 0), rim - .013, rim - .006, .006,
			"Accent" if not spoked else "Rim spoked edge", spin, 44)
	var hub := rim * (.28 if rear and _style.get("drum", false) else .23)
	_cylinder(wheel, Vector3.LEFT * half * .92, Vector3.RIGHT * half * .92, hub, "Engine", 20)
	var spokes := 26 if spoked else (5 if _sport else 6)
	var spokes_mesh: Dictionary[Material, SurfaceTool] = {}
	for i: int in spokes:
		var angle := i * TAU / spokes
		if spoked:
			var twist := .17 if i % 2 == 0 else -.17
			var anchor := Vector3(0, cos(angle + twist), sin(angle + twist)) * hub
			anchor.x = (1.0 if i % 2 == 0 else -1.0) * half * .59
			var edge := Vector3(0, cos(angle), sin(angle)) * (rim - .012)
			_cylinder(wheel, anchor, edge, .0030, "Alloy", 7)
			_cylinder(wheel, edge.lerp(anchor, .052), edge, .0042, "Brake", 7)
		else:
			var plane := Basis(Vector3.RIGHT, angle) * Basis(Vector3.UP, PI * .5)
			var web := PackedVector2Array([
				Vector2(-.021, hub * .79), Vector2(-.015, rim * .48), Vector2(-.003, rim - .013),
				Vector2(.015, rim - .012), Vector2(.012, rim * .64),
				Vector2(.020, rim * .47), Vector2(.024, hub * .82),
			])
			Parts._beveled_outline(spokes_mesh, _finishes.Frame, Transform3D(plane, Vector3.ZERO),
				web, half * .79, .0037)
	if not spokes_mesh.is_empty():
		Parts._mount_mesh(wheel, "CastWheelSpokes", spokes_mesh)
	var rotor_size := _rotor_radius(rim, rear)
	for side: float in ([-1.0, 1.0] if not rear and _style.get("dual_disc", false) else [-1.0 if rear else 1.0]):
		var x := side * half * .83
		if rear and _style.get("drum", false):
			continue
		_rotor(wheel, x, rotor_size)
		for lug: int in 6:
			var angle := lug * TAU / 6.0
			var direction := Vector3(0, cos(angle), sin(angle))
			var center := Vector3(x, 0, 0)
			_cylinder(wheel, center + direction * hub, center + direction * rotor_size * .8, .009, "Engine", 5)
		var caliper := Vector3(side * (half + .012), .065, rotor_size * .82 * (-1 if rear else 1))
		var caliper_mount: Dictionary[Material, SurfaceTool] = {}
		var radial := Basis(Vector3.RIGHT, side * .18)
		var face := radial * Basis(Vector3.UP, side * PI * .5)
		Parts._rounded_shell(caliper_mount, _finishes.Engine, Transform3D(face, caliper),
			Vector3(.052, .077, .042), .013, .004)
		for height: float in [-.022, .022]:
			var pin := caliper + Vector3(side * .019, height, .004)
			Parts._socket_bolt(caliper_mount, _finishes.Alloy, _finishes.Frame, pin,
				Vector3.RIGHT * side, .0050, .0022)
		Parts._mount_mesh(hardware, "BrakeCaliper%d" % int(side), caliper_mount)
	_box(hardware, Vector3.ZERO, Vector3(leg_spacing * 2.0, .025, .034), "Alloy")
	if _block_tread:
		for i: int in 36:
			for side: float in [-1, 1]:
				var angle := (i + .19 * side) * TAU / 36.0
				var depth := radius - .006
				var at := Vector3(side * half * .40, cos(angle) * depth, sin(angle) * depth)
				var pitch := Basis(Vector3.RIGHT, angle) * Basis(Vector3.UP, side * .13)
				_box(wheel, at, Vector3(half * .65, .010, .028), "Tire", pitch)

func _tire(wheel: Node3D, section: Vector2, rim: float) -> void:
	var contour := PackedVector2Array([
		Vector2(-.71, 0.0), Vector2(-.84, .16), Vector2(-.97, .38), Vector2(-.98, .57),
		Vector2(-.88, .79), Vector2(-.67, .919), Vector2(-.43, .980), Vector2(0.0, 1.0),
		Vector2(.43, .980), Vector2(.67, .919), Vector2(.88, .79), Vector2(.98, .57),
		Vector2(.97, .38), Vector2(.84, .16), Vector2(.71, 0.0), Vector2(0.0, 0.0),
	])
	for index: int in contour.size():
		contour[index] = Vector2(contour[index].x * section.x, lerpf(rim - .008, section.y, contour[index].y))
	_wheel_band(wheel, "Tire", contour, 64)

func _rotor_radius(rim: float, rear: bool) -> float:
	return minf(rim - .035, .116 if rear else .154)

func _rotor(wheel: Node3D, offset: float, radius: float) -> void:
	var inner := radius * .74
	var contour := PackedVector2Array([
		Vector2(offset - .0014, inner), Vector2(offset - .0025, inner + .0015),
		Vector2(offset - .0025, radius - .0013), Vector2(offset - .0014, radius),
		Vector2(offset + .0014, radius), Vector2(offset + .0025, radius - .0013),
		Vector2(offset + .0025, inner + .0015), Vector2(offset + .0014, inner),
	])
	_wheel_band(wheel, "Rotor", contour, 40, false)

func _wheel_band(wheel: Node3D, finish: String, contour: PackedVector2Array, slices: int, smooth := true) -> void:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for band: int in contour.size():
		surface.set_smooth_group(0 if smooth else band)
		var inner := contour[band]
		var outer := contour[(band + 1) % contour.size()]
		for step: int in slices:
			var angle := step * TAU / slices
			var next := posmod(step + 1, slices) * TAU / slices
			var start := Vector3(0, cos(angle), sin(angle))
			var end := Vector3(0, cos(next), sin(next))
			_quad(surface, Vector3.RIGHT * inner.x + start * inner.y, Vector3.RIGHT * inner.x + end * inner.y,
				Vector3.RIGHT * outer.x + start * outer.y, Vector3.RIGHT * outer.x + end * outer.y)
	_surface_part(wheel, finish, surface)

func _forks(steering: Node3D, lower: Node3D, axle: Vector3, axis: Vector3,
		half_spacing: float, rise: float) -> void:
	for side: float in [-1, 1]:
		var x := Vector3(side * half_spacing, 0, 0)
		_cylinder(steering, x + axle + axis * (rise * .31), x + axis * .075, .022, "Alloy", 12)
		_cylinder(steering, x - axis * .185, x + axis * .076, .030, "Fork", 12)
		_cylinder(lower, x + axis * .01, x + axis * .215, .027, "Frame", 12)
		_cylinder(lower, x + axis * .205, x + axis * .223, .028, "Brake", 12)
		_cylinder(lower, x - Vector3.RIGHT * .025, x + Vector3.RIGHT * .025, .028, "Alloy", 12)
	_box(steering, -axis * .104, Vector3(half_spacing * 2.2, .036, .078), "Frame")
	var crown: Dictionary[Material, SurfaceTool] = {}
	var rake := Basis(Quaternion(Vector3.UP, axis)).scaled_local(Vector3(half_spacing / .105, .84, 1.0))
	Parts._upper_yoke(crown, Transform3D(rake, axis * .048 - rake.z * .018),
		_finishes.Engine, _finishes.Frame, _finishes.Alloy, _finishes.Saddle)
	Parts._mount_mesh(steering, "UpperTripleClamp", crown)

func _tail_support(body: Node3D, hub: Vector3, tire: Vector2) -> void:
	var pivot := _anchor(body, "RearSwingarm", Vector3(0, hub.y + .13, .13))
	var end := hub - pivot.position
	for side: float in [-1, 1]:
		var x := side * (tire.x + .032)
		_cylinder(pivot, Vector3(side * .11, 0, 0), end + Vector3(x, 0, 0), .029, "Engine", 8)
		_cylinder(pivot, end + Vector3(x - .020, 0, 0), end + Vector3(x + .020, 0, 0), .026, "Alloy", 10)
	_cylinder(pivot, Vector3.LEFT * .17, Vector3.RIGHT * .17, .032, "Frame", 12)
	var upper := Vector3(0, _seat - .08, .28)
	var lower := _anchor(pivot, "RearShockTarget", end * .5 + Vector3(0, .055, 0))
	var shock := _anchor(body, "RearShock", upper)
	var drop := pivot.position + lower.position - upper
	shock.basis = Basis(Quaternion(Vector3.UP, drop.normalized()))
	_cylinder(shock, Vector3.ZERO, Vector3.UP * drop.length(), .022, "Alloy", 12)
	var spring: Dictionary[Material, SurfaceTool] = {}
	var coil: Array[Vector3] = []
	for step: int in 72:
		var t := step / 71.0
		var angle := t * TAU * 6.5
		coil.append(Vector3(cos(angle) * .032, drop.length() * lerpf(.12, .74, t), sin(angle) * .032))
	Parts._cable(spring, _finishes.Accent, coil, .0046)
	for factor: float in [.105, .768]:
		Parts._boss(spring, _finishes.Brake, Vector3.UP * drop.length() * factor, .035, .013)
	Parts._mount_mesh(shock, "CoilOverSpring", spring)
	_chain_drive(pivot, body.get_node("RearWheel"), end, tire.x + .018)
	# The tail hugger follows the rear axle without spinning with the wheel.
	var hugger := body.get_node("RearHardware") as Node3D
	_guard(hugger, Vector3.ZERO, tire, -.96, .13, "rear_hugger")

func _chain_drive(swingarm: Node3D, wheel: Node3D, axle: Vector3, offset: float) -> void:
	var axle_basis := Basis(Vector3.BACK, PI * .5)
	var drive := Vector3(offset, .008, -.045)
	var rear := axle + Vector3.RIGHT * offset
	_ring(wheel, Vector3.RIGHT * offset, .069, .084, .0056, "Brake", axle_basis, 28)
	_ring(wheel, Vector3.RIGHT * offset, .046, .070, .0046, "Engine", axle_basis, 24)
	_ring(swingarm, drive, .037, .045, .005, "Engine", axle_basis, 20)
	var run := (rear - drive).normalized()
	var radial := run.cross(Vector3.RIGHT)
	var link_count := maxi(18, roundi(axle.length() / .018))
	for side: float in [-1.0, 1.0]:
		var from := drive + radial * .045 * side
		var to := rear + radial * .084 * side
		_cylinder(swingarm, from, to, .0045, "Frame", 6)
		for step: int in link_count:
			var link := from.lerp(to, float(step) / link_count)
			_cylinder(swingarm, link - Vector3.RIGHT * .006, link + Vector3.RIGHT * .006,
				.0037 if step % 2 == 0 else .0032, "Brake", 6)

func _engine(body: Node3D, profile: Dictionary, head: Vector3, fork_axis: Vector3) -> void:
	var cylinders: int = {"single": 1, "twin": 2, "triple": 3, "four": 4}[profile.sound]
	var engine_width := minf(_width * .84, .13 + .052 * cylinders)
	var center := Vector3(0, maxf(.40, minf(_seat - .28, .53)), -.07)
	var height := .155 if _cruiser else .16
	var engine_details: Dictionary[Material, SurfaceTool] = {}
	var dark := _finishes.Frame as Material
	var skid_setback: float = SKID_SETBACK.get(_shell, 0.0)
	# The two air-cooled trail singles expose their head fins in place of a water radiator.
	var air_cooled := bool(_style.get("drum", false))
	var case_front := -.245 if _shell == "fat_trail" else -.29
	var header := ShaderMaterial.new()
	header.shader = preload("res://assets/models/header_steel.gdshader")
	header.set_shader_parameter("port_height", center.y + height * .74)
	_loft(body, "Engine", [Vector4(.135, center.y - .045, engine_width * .36, .068),
		Vector4(.06, center.y, engine_width * .58, height * .55),
		Vector4(-.16, center.y + .025, engine_width * .48, height * .70),
		Vector4(case_front, center.y + .047, engine_width * .34, .074)], .85)
	for i: int in cylinders:
		var x := (float(i) - (cylinders - 1) * .5) * engine_width / cylinders
		_cylinder(body, Vector3(x, center.y, -.13), Vector3(x, center.y + height, -.175),
			engine_width / cylinders * .42, "Engine", 12)
		var start := Vector3(x, center.y + height * .74, -.24)
		var low := Vector3(x * .85 + .035, center.y - .13, -.29 + skid_setback * .89)
		var under := Vector3(x * .45 + .07, center.y - .155, -.02)
		Parts._cable(engine_details, header, [start, start.lerp(low, .57) + Vector3(0, 0, -.028 + skid_setback * .20),
			low, under, Vector3(.14, center.y - .12, .26)], .012 + .013 / cylinders)
		Parts._boss(engine_details, _finishes.Engine, start, .02 + .013 / cylinders, .013, Vector3.FORWARD, 14)
	if air_cooled:
		var fins := Transform3D(Basis(Vector3.RIGHT, -.22), Vector3(0, center.y + height * .56, -.165))
		for row: int in 10:
			var reach := .111 + sin(float(row) * PI / 10.0) * .050
			var at := fins.translated_local(Vector3(0, row * .013 - .065, -.006))
			Parts._rounded_shell(engine_details, _finishes.Engine if row < 4 else _finishes.Alloy, at,
				Vector3(reach, .004, .112), .0016, .0015)
		Parts._stamp(engine_details, _finishes.Engine, fins * Vector3(0, .075, 0), Vector3(.131, .032, .11), fins.basis)
	else:
		_water_cooled_head(engine_details, center.y, engine_width, height)
		if _trail:
			for side: float in [-1.0, 1.0]:
				var tilt := Basis(Vector3.UP, -.34 * side) * Basis(Vector3.RIGHT, -.14)
				var bank := Transform3D(tilt, Vector3(side * _width * .34, _seat - .193, -.282))
				_radiator(engine_details, bank, Vector2(.094, .168), center, side)
		else:
			var width := minf(_width * .91, engine_width * 1.16)
			var depth := .17 if _cruiser else (.21 if _sport or _adv else .185)
			var y := center.y + (.056 if _cruiser else .103)
			var radiator := Transform3D(Basis(Vector3.RIGHT, -.22 if _sport else -.13), Vector3(0, y, -.304))
			_radiator(engine_details, radiator, Vector2(width, depth), center, 1.0)
	for side: float in [-1, 1]:
		var x := side * engine_width * .47
		var cover := Vector3(x, center.y - .035, -.025)
		_cylinder(body, cover, cover + Vector3(side * .05, 0, 0), .082, "Frame", 22)
		var cover_face := cover + Vector3.RIGHT * side * .050
		Parts._boss(engine_details, _finishes.Engine, cover_face, .075, .008, Vector3.RIGHT * side, 36, .94)
		Parts._boss(engine_details, _finishes.Brake, cover_face + Vector3.RIGHT * side * .004,
			.045, .006, Vector3.RIGHT * side, 32, .98)
		for screw: int in 6:
			var point := Vector2.from_angle(TAU * screw / 6.0 + .18) * .062
			Parts._socket_bolt(engine_details, _finishes.Alloy, dark,
				cover_face + Vector3(side * .0045, point.x, point.y), Vector3.RIGHT * side, .0044, .0023)
		var rail_x := engine_width * (.44 if _sport or _adv else .51)
		var tube := .022 if _trail else (.026 if _sport or _adv else .032)
		var neck := head + Vector3(side * .056, -.055, .045)
		if _shell in TERRAIN_SHELLS:
			neck = head + Vector3(side * .025, -.024, .098)
		_line(body, [Vector3(side * .125, _seat - .114, .35), Vector3(side * .13, center.y - .06, .13),
			Vector3(side * rail_x, _seat - .10, -.24), neck], tube, "Frame")
		var rider_peg: Vector3 = Rider.PEGS[profile.kind]
		var peg := Vector3(side * rider_peg.x, rider_peg.y, rider_peg.z)
		_cylinder(body, peg - Vector3(side * .075, 0, -.025), peg, .019, "Frame", 10)
		_cylinder(body, peg, peg + Vector3(side * .045, 0, 0), .016, "Alloy", 10)
		for teeth: int in 4:
			var slot := peg + Vector3(side * (.006 + teeth * .010), .007, 0)
			Parts._stamp(engine_details, dark, slot, Vector3(.004, .009, .028), Basis.IDENTITY)
	var short := bool(_style.get("short_pipe", false))
	var pipe_sides := [-1.0, 1.0] if _style.get("dual_pipe", false) else [1.0]
	for side: float in pipe_sides:
		_exhaust_can(engine_details, center, engine_width, side, short)
	if _shell in TERRAIN_SHELLS:
		var bearing := Transform3D(Basis(Quaternion(Vector3.UP, fork_axis)), head)
		Parts._round_section(engine_details, dark, bearing, PackedVector2Array([
			Vector2(.024, -.060), Vector2(.031, -.055), Vector2(.032, .002),
			Vector2(.030, .012), Vector2(.022, .012), Vector2(.022, -.060),
		]), 24)
		_box(body, bearing * Vector3(0, -.020, .060), Vector3(.054, .041, .083), "Frame", bearing.basis)
	Parts._mount_mesh(body, "CoolingExhaustAndFasteners", engine_details)

func _exhaust_can(details: Dictionary[Material, SurfaceTool], center: Vector3, width: float,
		side: float, short: bool) -> void:
	var y := center.y - (.125 if short else .025)
	var x := side * (width * .53 + .054)
	var start := Vector3(x, y, .085 if short else .23)
	var end := Vector3(x, y + (.19 if _trail else .044), .36 if short else _rear_z + .075)
	var radius := .047 if short else .044 + width * .052
	var length := start.distance_to(end)
	var axis := (end - start) / length
	var face := Transform3D(Basis(Quaternion(Vector3.UP, axis)), end)
	var outer: Material = _finishes.Frame if _cruiser else _finishes.Exhaust
	var dark := _finishes["Panel joint"] as Material
	# The neck tapers into a thin shell with a recessed bore behind the end cap.
	Parts._round_section(details, outer, face, PackedVector2Array([
		Vector2(radius * .43, -length), Vector2(radius * .66, -length + .013),
		Vector2(radius * .92, -length + .039), Vector2(radius * .987, -length + .058),
		Vector2(radius * .987, -.020), Vector2(radius * .962, -.012),
		Vector2(radius * .864, -.010), Vector2(radius * .874, -.024),
		Vector2(radius * .865, -length + .049), Vector2(radius * .38, -length + .007),
	]), 32)
	Parts._round_section(details, _finishes.Brake, face, PackedVector2Array([
		Vector2(radius * .92, -.020), Vector2(radius, -.013), Vector2(radius * .992, -.004),
		Vector2(radius * .861, .008), Vector2(radius * .596, .013), Vector2(radius * .508, .010),
		Vector2(radius * .473, .003), Vector2(radius * .474, -.012),
		Vector2(radius * .737, -.023),
	]), 32)
	Parts._round_section(details, dark, face, PackedVector2Array([
		Vector2(radius * .49, -.014), Vector2(radius * .49, .001),
		Vector2(radius * .428, .003), Vector2(radius * .416, -.046),
		Vector2(0.0, -.047), Vector2(0.0, -.060),
	]), 26)
	if _trail or _adv or _cruiser:
		var shield_at := start.lerp(end, .55) + Vector3.RIGHT * side * (radius * .82)
		var shield := Transform3D(Basis(Quaternion(Vector3.BACK, axis)), shield_at)
		var shield_size := Vector3(.021, radius * 1.62, length * .62)
		Parts._rounded_shell(details, _finishes.Engine if _cruiser else _finishes.Alloy,
			shield, shield_size, .009, .004)
		for z: float in [-.35, .35]:
			Parts._socket_bolt(details, _finishes.Alloy, dark,
				shield * Vector3(side * .012, .003, shield_size.z * z), Vector3.RIGHT * side, .0037, .002)

func _water_cooled_head(details: Dictionary[Material, SurfaceTool], engine_y: float, width: float, rise: float) -> void:
	var bank := Transform3D(Basis(Vector3.RIGHT, -.24), Vector3(0, engine_y + rise * .74, -.156))
	var casting: Material = _finishes.Frame if _cruiser else _finishes.Engine
	Parts._rounded_shell(details, casting, bank, Vector3(width * .90, rise * .74, .123), .019, .006)
	var head := bank.translated_local(Vector3(0, rise * .38, -.004))
	Parts._rounded_shell(details, _finishes["Panel joint"], head, Vector3(width * 1.02, .019, .141), .005, .002)
	var cover := head.translated_local(Vector3(0, .022, 0))
	Parts._rounded_shell(details, _finishes.Engine, cover, Vector3(width * .99, .035, .132), .011, .005)
	for side: float in [-1.0, 1.0]:
		for z: float in [-.037, .037]:
			Parts._socket_bolt(details, _finishes.Alloy, _finishes.Frame,
				cover * Vector3(side * width * .39, .018, z), bank.basis.y, .0044, .002)

func _radiator(details: Dictionary[Material, SurfaceTool], frame: Transform3D, size: Vector2,
		engine: Vector3, hose_side: float) -> void:
	var dark := _finishes["Panel joint"] as Material
	var gray := _finishes["Radiator fin"] as Material
	var depth := .035
	Parts._rounded_shell(details, dark, frame, Vector3(size.x, size.y, depth), .009, .0038)
	var core := size - Vector2(.025, .025)
	var fins := clampi(roundi(core.y / .0076), 12, 25)
	for row: int in fins:
		var y := core.y * ((row + .5) / fins - .5)
		Parts._stamp(details, gray, frame * Vector3(0, y, -.019), Vector3(core.x, .0023, .004), frame.basis)
	for x: float in [-.28, 0.0, .28]:
		Parts._stamp(details, _finishes.Engine, frame * Vector3(core.x * x, 0, -.022),
			Vector3(.0035, core.y, .006), frame.basis)
	for side: float in [-1.0, 1.0]:
		var tank := frame.translated_local(Vector3(side * (size.x * .5 + .003), 0, 0))
		var tank_finish: Material = _finishes.Engine if _sport or _cruiser else _finishes.Alloy
		Parts._rounded_shell(details, tank_finish, tank, Vector3(.024, size.y * .93, .043), .008, .0036)
		for y: float in [-.38, .38]:
			Parts._socket_bolt(details, _finishes.Brake, dark,
				tank * Vector3(0, size.y * y, -.023), -frame.basis.z, .004, .002)
	var tap := frame * Vector3(hose_side * (size.x * .5 + .012), -size.y * .33, .013)
	var bend := tap + Vector3(hose_side * .020, -.061, .035)
	Parts._cable(details, dark, [tap, tap.lerp(bend, .62) + Vector3.RIGHT * hose_side * .006,
		bend, Vector3(bend.x * .72, engine.y - .003, -.133)], .0095 if _trail else .012)
	Parts._boss(details, _finishes.Brake, tap.lerp(bend, .24), .013, .007, (bend - tap).normalized(), 12)

func _bodywork(body: Node3D, steering: Node3D, front: Vector2, front_hub: Vector3, compliance: float) -> void:
	var paint := "Catalog body paint"
	var high_trail := _shell in ["enduro", "supermoto"]
	var seat_width := _width * (.34 if _trail else .42)
	var tank_y := _seat + (.10 if _cruiser else (.027 if _trail else .12))
	var roundness := 1.0 if _shell in ["classic", "bobber", "streamlined", "heritage"] else .64
	if (_adv or _sport) and _shell != "streamlined":
		roundness = lerpf(.59, .79, float(_fairing_shape.roundness))
	var crown := .071 if _trail else (.095 if _cruiser else .113)
	var tank := _tank(tank_y, crown, seat_width)
	if _shell in TERRAIN_SHELLS:
		_shape_tank_neck(tank, steering.position.z)
	elif _sport or _shell == "shrouds":
		_shape_tank_neck(tank, steering.position.z)
		# The inside grip moves down and back over the front shoulder at full lock.
		var shoulder_drop := [.046, .057, .029]
		var shoulder_width := [.88, .81, .89]
		for index: int in shoulder_drop.size():
			var ring := tank[index]
			ring.y -= shoulder_drop[index] * .72
			ring.w -= shoulder_drop[index] * .28
			ring.z *= shoulder_width[index]
			tank[index] = ring
	_loft(body, paint, tank, roundness, 0.0, Transform3D.IDENTITY, true)
	var cap := Vector3(0, tank_y + crown, -.16)
	FleetCockpit.build_fuel_cap(body, cap, clampf(_width * .124, .032, .049))
	_tank_trim(body, tank, roundness)
	var tail_offset: Vector3 = _fairing_shape.get("tail", Vector3.ZERO)
	var tail_tip := _rear_z + (.15 if _shell in ["low_rake", "utility"] else .06) + tail_offset.x
	var tail_y := _seat + (.105 if _sport or _shell == "heritage" else .025)
	tail_y += tail_offset.y
	_tail_and_seat(body, tail_tip, tail_y, seat_width, paint)
	_tail_lamp(body, Vector3(0, tail_y - .069, tail_tip), seat_width)
	if high_trail:
		var above_full_bump := front.y * 2.0 + .075 + .060 * compliance + .032 - steering.position.y
		var local_height := maxf(-.20 if _shell == "supermoto" else -.235, above_full_bump)
		var enduro := _shell == "enduro"
		_loft(steering, "front_fender", [
			Vector4(-.561 if enduro else -.433, local_height + (.018 if enduro else .004), .022 if enduro else .047, .008),
			Vector4(-.427 if enduro else -.351, local_height + .020, .051 if enduro else .078, .014),
			Vector4(-.249, local_height + .031, .065 if enduro else .075, .022),
			Vector4(-.103, local_height + .029, .057, .024),
			Vector4(.014, local_height + .013, .044, .016),
		], .68 if enduro else .44, 0.0, Transform3D.IDENTITY, true)
		_trail_fork_shields(steering, front.x, "Accent" if enduro else "Molded trim")
	else:
		var front_carrier := steering.get_node("FrontHardware") as Node3D
		_guard(front_carrier, Vector3.ZERO, front, -1.15 if _cruiser else -.88, .86, "front_fender")
	if _sport or _adv:
		var nose := Vector3(0, steering.position.y + (.075 if _adv else .016), front_hub.z + (.027 if _adv else -.082))
		if _shell == "tower":
			nose.y += .061
		_fairing(body, nose, paint)
		_headlamp(body, nose)
		var screen: float = _style.screen
		var screen_offset := .139 if _shell == "streamlined" else (.14 if _adv else .156)
		var screen_base := nose + Vector3(0, .065, screen_offset)
		_windscreen(body, screen_base, screen)
		var dash := screen_base + (Vector3(0, .047, .184) if _adv else Vector3(0, .002, .143))
		_instrument_mount(body, dash)
	else:
		_headlamp(steering, Vector3(0, .068 if _cruiser else .057, -.158))
		if _shell in ["shrouds", "enduro", "supermoto", "utility", "fat_trail"]:
			_shrouds(body, paint)
		else:
			_side_covers(body, paint)
	var cases: float = _style.get("cases", 0.0)
	if cases > 0.0:
		_panniers(body, cases, paint)
	if _shell in ["utility", "beak", "fat_trail", "rally"]:
		for side: float in [-1, 1]:
			_cylinder(body, Vector3(side * .12, tail_y - .02, .55), Vector3(side * .12, tail_y, tail_tip + .06), .014, "Brake")
		for i: int in 4:
			var z := tail_tip + .04 - i * .053
			_cylinder(body, Vector3(-.12, tail_y, z), Vector3(.12, tail_y, z), .012, "Brake")
	for side: float in [-1, 1]:
		var indicator := Vector3(side * (seat_width * .90 + .035), tail_y - .09, tail_tip - .048)
		_cylinder(body, Vector3(side * seat_width * .51, indicator.y, indicator.z - .025), indicator,
			.008, "Frame", 8)
		_lens(body, indicator, Vector2(.024, .012), "Signal", true)

func _tank(y: float, crown: float, seat_width: float) -> Array[Vector4]:
	var w := _width
	if _trail:
		var high_trail := _shell in ["enduro", "supermoto"]
		var shoulder := .35 if _shell == "fat_trail" else .46
		return [Vector4(-.449 if high_trail else -.414, y - .049, w * .24, .028),
			Vector4(-.319, y - .016, w * shoulder, .053),
			Vector4(-.16, y, w * (.41 if high_trail else .47), crown),
			Vector4(-.061, y - .011, w * .37, .056),
			Vector4(.061, y - (.043 if high_trail else .059), w * .29, .033),
			Vector4(.176, _seat - .055, seat_width * .71, .019)]
	if _cruiser:
		var bobber := _shell == "bobber"
		return [Vector4(-.48, y - .085, w * .19, .031), Vector4(-.36, y - .052, w * .39, .056),
			Vector4(-.257, y - .009, w * (.56 if bobber else .44), crown * .97),
			Vector4(-.16, y, w * (.54 if bobber else .47), crown),
			Vector4(-.031, y - .029, w * .42, .073), Vector4(.109, y - .068, w * .29, .050),
			Vector4(.227, _seat - .017, seat_width * .71, .025)]
	if _shell in ["heritage", "classic"]:
		var long_tank := _shell == "heritage"
		return [Vector4(-.48, y - .058, w * .24, .040), Vector4(-.36, y - .039, w * .41, .070),
			Vector4(-.24, y - .013, w * .50, .093), Vector4(-.16, y, w * .48, crown),
			Vector4(-.022, y - .015, w * (.45 if long_tank else .39), .090),
			Vector4(.095, y - .065, w * .34, .067), Vector4(.20, _seat - .026, seat_width * .80, .028)]
	var shoulder := .49
	var waist := .40
	var length_bias := 0.0
	match _shell:
		"streamlined":
			shoulder = .57
			waist = .47
			length_bias = .032
		"supersport", "tour":
			shoulder = .57
			waist = .39
		"tower":
			shoulder = .47
			waist = .31
			length_bias = -.016
		"rally", "beak":
			shoulder = .55
			waist = .36
		"angular":
			shoulder = .54
			waist = .35
	return [Vector4(-.49 - length_bias, y - .056, w * .24, .033),
		Vector4(-.39 - length_bias, y - .030, w * shoulder * .86, .083),
		Vector4(-.29, y - .019, w * shoulder, crown * .93), Vector4(-.16, y, w * lerpf(shoulder, waist, .24), crown),
		Vector4(-.04, y - .021, w * waist, crown * .86), Vector4(.077, y - .066, w * waist * .68, .069),
		Vector4(.186, _seat - .032, seat_width * .73, .026)]

func _shape_tank_neck(rings: Array[Vector4], head_z: float) -> void:
	# Keep the tank's broad shoulders behind the fork sweep around the steering head.
	var nose := rings[0]
	nose.x = maxf(nose.x, head_z + (.045 if _trail else .095))
	nose.z = minf(nose.z, .052)
	rings[0] = nose
	for index: int in [1, 2]:
		var ring := rings[index]
		ring.x = maxf(ring.x, rings[index - 1].x + .038)
		rings[index] = ring

func _tank_trim(body: Node3D, tank: Array[Vector4], exponent: float) -> void:
	var contour := _smooth_rings(tank)
	var pinstriped := _shell in ["heritage", "classic", "bobber"]
	for side: float in [-1.0, 1.0]:
		var seam := PI - .30 if side < 0.0 else .30
		var lower := PI + .52 if side < 0.0 else -.52
		if pinstriped:
			_ring_band(body, "Accent", contour.slice(2, -2), exponent, seam - .026, seam + .026, 0.0, .0009)
		else:
			_ring_band(body, "Panel joint", contour.slice(1, -1), exponent, lower - .025, lower + .025, 0.0, .0011)
			if not _trail:
				var knee := PI - .04 if side < 0.0 else .04
				_ring_band(body, "Molded trim", contour.slice(9, -2), exponent,
					knee - .18, knee + .18, 0.0, .0013)

func _tail_and_seat(body: Node3D, tail_tip: float, tail_y: float, width: float, paint: String) -> void:
	var tail_offset: Vector3 = _fairing_shape.get("tail", Vector3(0, 0, .68))
	var tip_width := width * tail_offset.z
	var shell_roundness := .87 if _cruiser or _shell == "streamlined" else .59
	var heritage := _shell == "heritage"
	var deck := .031 if _shell == "streamlined" else (.017 if _shell == "supersport" else 0.0)
	var deck_z := tail_tip - (.077 if _shell == "streamlined" else .106)
	var tail: Array[Vector4] = [Vector4(.13, _seat - .071, width * .82, .024),
		Vector4(.30, _seat - .077, width * .99, .032),
		Vector4(.51, tail_y - (.112 if heritage else .081), width * 1.03, .047 if _cruiser else .034),
		Vector4(deck_z, tail_y - .067 + deck * .25, tip_width * 1.26, .034 + deck),
		Vector4(tail_tip, tail_y - .069, tip_width * .86, .025)]
	_loft(body, paint, tail, shell_roundness, 0.0, Transform3D.IDENTITY, true)
	var flank := _smooth_rings(tail)
	_ring_band(body, "Panel joint", flank, shell_roundness, 3.42, 5.99, 0.0, .0008)
	if _sport or _shell in ["heritage", "low_rake", "enduro", "supermoto"]:
		_ring_band(body, "Accent", flank.slice(6, -1), shell_roundness, .17, .30, 0.0, .0012)
		_ring_band(body, "Accent", flank.slice(6, -1), shell_roundness, PI - .30, PI - .17, 0.0, .0012)
	var trail_seat := _trail or _shell in ["tower", "rally"]
	if _sport or _cruiser or _shell in ["tour", "beak"]:
		var split := .448 if not _cruiser else .412
		var passenger_start := split + (.035 if _shell == "bobber" else .013)
		var rider: Array[Vector4] = [Vector4(.112, _seat - .030, width * .61, .020),
			Vector4(.239, _seat - .032, width * .97, .033),
			Vector4(split - .094, _seat - .032, width, .032),
			Vector4(split, _seat - .022, width * .92, .027)]
		var pad_lift := .026 if _cruiser else .046
		var passenger: Array[Vector4] = [Vector4(passenger_start, _seat - .034 + pad_lift, width * .75, .031),
			Vector4(passenger_start + .068, tail_y - .039, width * .88, .033),
			Vector4(tail_tip - .161, tail_y - .033, width * .82, .031),
			Vector4(tail_tip - .084, tail_y - .043, width * .55, .023)]
		_saddle(body, rider, 0, .62)
		_saddle(body, passenger, 0, .69)
	elif heritage:
		_saddle(body, [Vector4(.113, _seat - .038, width * .54, .020),
			Vector4(.224, _seat - .034, width * .87, .032),
			Vector4(.368, _seat - .030, width * .98, .031),
			Vector4(.468, _seat + .001, width * .98, .036),
			Vector4(.546, _seat + .033, width * .96, .033),
			Vector4(tail_tip - .163, tail_y - .058, width * .91, .035),
			Vector4(tail_tip - .083, tail_y - .043, width * .64, .025)], 10, .71)
	else:
		var start := .041 if trail_seat else .113
		var y := _seat - .031
		var pad: Array[Vector4] = [Vector4(start, y + (.005 if trail_seat else -.011), width * .53, .020),
			Vector4(.207, y, width * .85, .029), Vector4(.346, y, width * .99, .031),
			Vector4(.529, y + .006, width * .97, .030),
			Vector4(tail_tip - .091, tail_y - .037, width * .67, .026)]
		_saddle(body, pad, 9 if _shell == "classic" else 0, .70)
	if _cruiser:
		var rear := body.get_node("RearHardware") as Node3D
		_cruiser_fender(rear, _section(_style.rear), paint)

func _cruiser_fender(rear: Node3D, tire: Vector2, paint: String) -> void:
	# The rear arc stays below the fixed tail lens with the swingarm fully compressed.
	_guard(rear, Vector3.ZERO, tire, 1.02 if _shell == "bobber" else .89,
		1.52 if _shell == "bobber" else 1.61, paint)
	var attach := (tire.y + .015) * Vector2.from_angle(1.23)
	for side: float in [-1.0, 1.0]:
		var x := side * (tire.x + .020)
		_cylinder(rear, Vector3(x, .020, .016), Vector3(x, attach.x, attach.y), .006, "Engine", 8)

func _saddle(body: Node3D, rings: Array[Vector4], pleats: int, exponent: float) -> void:
	_loft(body, "Saddle", rings, exponent, 0.0, Transform3D.IDENTITY, true)
	var contour := _smooth_rings(rings)
	_ring_band(body, "Seat stitch", contour, exponent, .25, .311, 0.0, .0012)
	_ring_band(body, "Seat stitch", contour, exponent, PI - .311, PI - .25, 0.0, .0012)
	if pleats <= 0:
		return
	for index: int in range(1, contour.size() - 1):
		var ring := contour[index]
		if ring.x > .2 and ring.x < .64 and index <= pleats + 1:
			var neighbor := ring.lerp(contour[index + 1], .035)
			_ring_band(body, "Seat stitch", [ring, neighbor], exponent, .45, PI - .45,
				0.0, .0013)

func _panniers(body: Node3D, cases: float, paint: String) -> void:
	var tapered: bool = _style.lamp == "mask"
	var y := _seat - .103
	var end := _rear_z + (.10 if tapered else .157)
	var start := .318 if tapered else .283
	var roundness := .49 if tapered else .30
	var shell: Array[Vector4]
	if tapered:
		shell = [Vector4(start, y + .025, .034, cases * .18),
			Vector4(start + .081, y - .012, .085, cases * .43),
			Vector4(start + .172, y - .014, .112, cases * .52),
			Vector4(end - .075, y + .026, .104, cases * .49),
			Vector4(end, y + .057, .062, cases * .28)]
	else:
		shell = [Vector4(start, y - .014, .073, cases * .33),
			Vector4(start + .048, y - .013, .115, cases * .48),
			Vector4(start + .126, y, .124, cases * .54),
			Vector4(end - .043, y + .005, .119, cases * .51),
			Vector4(end, y + .009, .088, cases * .36)]
	var contour := _smooth_rings(shell)
	var fittings: Dictionary[Material, SurfaceTool] = {}
	for side: float in [-1.0, 1.0]:
		var x := side * (_width * .52 + .067)
		var mount_x := x - side * .078
		var rail: Array[Vector3] = [Vector3(side * .121, _seat - .087, start - .032),
			Vector3(mount_x, y + .046, start + .083), Vector3(mount_x, y + .062, end - .094),
			Vector3(side * .124, _seat - .067, end - .122)]
		_line(body, rail, .013, "Frame")
		_cylinder(body, Vector3(side * .134, _seat - .184, start - .014),
			Vector3(mount_x, y - .055, start + .122), .013, "Alloy")
		_loft(body, "Molded trim", shell, roundness, x, Transform3D.IDENTITY, true)
		var angle := PI if side < 0.0 else 0.0
		var lid_edge := .38 if tapered else .58
		var lid_start := angle + (-lid_edge if side > 0.0 else -.88)
		var lid_end := angle + (.88 if side > 0.0 else lid_edge)
		_ring_band(body, paint, contour.slice(1, -1), roundness, lid_start, lid_end, x, .0018)
		var edge := lid_start if side > 0.0 else lid_end
		_ring_band(body, "Panel joint", contour.slice(1, -1), roundness, edge - .027, edge + .027, x, .0023)
		var latch_ring := contour[6]
		var latch := Transform3D(Basis(Vector3.UP, side * PI * .5),
			Vector3(x + side * (latch_ring.z + .001), latch_ring.y + .027, latch_ring.x))
		Parts._rounded_shell(fittings, _finishes["Panel joint"], latch, Vector3(.058, .033, .017), .007, .0025)
		Parts._socket_bolt(fittings, _finishes.Alloy, _finishes.Frame, latch.origin + Vector3.RIGHT * side * .010,
			Vector3.RIGHT * side, .0045, .0026)
		_box(body, Vector3(x, shell.back().y + .032, end + .002), Vector3(.073, .014, .007), "Signal")
	Parts._mount_mesh(body, "PannierFittings", fittings)

func _windscreen(body: Node3D, at: Vector3, rise: float) -> void:
	var span := 1.0
	var sweep := 1.0
	match _shell:
		"tower":
			span = .89
			sweep = .73
		"tour":
			span = 1.13 if _style.lamp == "twin" else 1.04
			sweep = .84
		"streamlined":
			span = .83
			sweep = .90
		"supersport":
			span = .95
			sweep = 1.07
	var sections := PackedVector3Array([
		Vector3(.31, 0.0, -.034), Vector3(.46, .18, -.003), Vector3(.48, .39, .033),
		Vector3(.46, .63, .070), Vector3(.40, .86, .106), Vector3(.30, .98, .126),
	])
	var rows: Array[PackedVector3Array]
	var segments := 20
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for section: Vector3 in sections:
		var row := PackedVector3Array()
		for step: int in segments + 1:
			var across := float(step) * 2.0 / segments - 1.0
			var crown := across * across
			row.append(at + Vector3(across * _width * span * section.x, rise * section.y - crown * .014,
				section.z * sweep + crown * .036))
		rows.append(row)
	for row: int in rows.size() - 1:
		for column: int in segments:
			_quad(surface, rows[row][column], rows[row][column + 1],
				rows[row + 1][column], rows[row + 1][column + 1])
	_surface_part(body, "Screen", surface)
	var assembly: Dictionary[Material, SurfaceTool] = {}
	for side: int in [0, segments]:
		var edge: Array[Vector3] = []
		for row: PackedVector3Array in rows:
			edge.append(row[side])
		Parts._cable(assembly, _finishes.Frame, edge, .0013)
	var lip: Array[Vector3] = []
	for point: Vector3 in rows.back():
		lip.append(point)
	Parts._cable(assembly, _finishes.Frame, lip, .0013)
	for side: float in [-1.0, 1.0]:
		var bracket := at + Vector3(side * _width * span * .27, rise * .096, -.007)
		Parts._cable(assembly, _finishes.Frame, [bracket + Vector3(0, -.066, -.026),
			bracket + Vector3(0, -.024, -.012), bracket], .007)
		Parts._socket_bolt(assembly, _finishes.Alloy, _finishes.Saddle, bracket, Vector3.BACK, .0045, .002)
	Parts._mount_mesh(body, "ScreenStays", assembly)

func _tail_lamp(body: Node3D, at: Vector3, seat_width: float) -> void:
	var half_size := Vector2(seat_width * (.69 if _adv else .61), .014)
	var shape := .48 if _sport else .64
	if _cruiser:
		half_size = Vector2(seat_width * .46, .023)
		shape = 1.0
	elif _trail:
		half_size = Vector2(seat_width * .48, .019)
	_loft(body, "Frame", [
		Vector4(at.z - .019, at.y, half_size.x + .014, half_size.y + .008),
		Vector4(at.z + .014, at.y, half_size.x + .005, half_size.y + .005),
	], shape)
	var face := at + Vector3.BACK * .013
	if _shell == "streamlined":
		_lens(body, face, Vector2(half_size.x * .96, .018), "Tail", true, .87)
	elif _sport and _style.lamp != "stack":
		for side: float in [-1.0, 1.0]:
			_lens(body, face + Vector3(side * half_size.x * .51, 0, 0),
				Vector2(half_size.x * .48, half_size.y), "Tail", true, shape)
	else:
		_lens(body, face, half_size, "Tail", true, shape)

func _fairing(body: Node3D, nose: Vector3, paint: String) -> void:
	var roundness: float = _fairing_shape.roundness
	var streamlined := _shell == "streamlined"
	var enclosed := _fairing_shape.has("face")
	var rings := _cowl_rings(nose)
	var finish: String = _fairing_shape.get("nose_finish", paint)
	_loft(body, finish, rings, roundness, 0.0, Transform3D.IDENTITY, true,
		not (streamlined or enclosed), not enclosed)
	var shoulder_rim: Vector4 = rings.back() if streamlined or enclosed else Vector4.ZERO
	for side: float in [-1.0, 1.0]:
		_fairing_flank(body, paint, side, shoulder_rim)
	if enclosed:
		_cowl_optics(body, rings[0], finish)
	if _sport:
		_fairing_belly(body, paint)
		if _shell == "supersport":
			_lens(body, nose + Vector3(0, .040, -.040), Vector2(.047, .015), "Panel joint", false, .47)
		elif streamlined:
			_streamlined_optics(body, rings[0], roundness, paint)
	elif _shell != "tour":
		_skid_guard(body)
		if _shell == "beak":
			_beak(body, nose, paint)

func _cowl_rings(nose: Vector3) -> Array[Vector4]:
	var rings: Array[Vector4] = []
	for shape: Vector4 in _fairing_shape.nose:
		rings.append(Vector4(nose.z + shape.x, nose.y + shape.y, _width * shape.z, shape.w))
	return rings

func _beak(body: Node3D, nose: Vector3, paint: String) -> void:
	var shell: Array[Vector4] = [
		Vector4(nose.z - .178, nose.y - .127, .025, .008),
		Vector4(nose.z - .117, nose.y - .123, .055, .014),
		Vector4(nose.z - .038, nose.y - .109, .086, .024),
		Vector4(nose.z + .041, nose.y - .098, .115, .033),
		Vector4(nose.z + .120, nose.y - .086, .133, .036),
	]
	_loft(body, paint, shell, .49, 0.0, Transform3D.IDENTITY, true)
	_ring_band(body, "Molded trim", _smooth_rings(shell), .49, 3.45, 5.97, 0.0, .0015)

func _fairing_flank(body: Node3D, paint: String, side: float, rim: Vector4) -> void:
	var sections: Array[PackedVector3Array] = []
	var joined := rim.z > 0.0
	if joined:
		var shoulder := PackedVector3Array()
		for strip: int in FLANK_STRIPS.size():
			var point := _point(rim, (3 - strip) * TAU / BODY_SLICES, _fairing_shape.roundness, 0.0)
			point.x *= side
			shoulder.append(point)
		sections.append(shoulder)
	var relief: float = _fairing_shape.relief
	var soft := smoothstep(.40, .96, float(_fairing_shape.roundness))
	for pair: Array in _fairing_shape.flank:
		var shoulder := _fairing_point(pair[0], side)
		var hem := _fairing_point(pair[1], side)
		var section := PackedVector3Array()
		for across: float in FLANK_STRIPS:
			var crease := minf(across / .31, (1.0 - across) / .69)
			var crown := lerpf(crease, sin(PI * across), soft)
			section.append(shoulder.lerp(hem, across) + Vector3.RIGHT * (side * relief * crown))
		sections.append(section)
	var panels: Dictionary[String, SurfaceTool] = {}
	var stripe: Vector3i = _fairing_shape.stripe
	var vent: Vector2i = _fairing_shape.vent
	var trim_from: int = _fairing_shape.trim_from
	var last_strip := FLANK_STRIPS.size() - 1
	var last_section := sections.size() - 1
	var lining := _fairing_surface(panels, "Panel joint")
	var deck := _fairing_shape.has("face")
	if deck:
		_fairing_deck(_fairing_surface(panels, paint), sections, side, rim)
	for station: int in last_section:
		var front := sections[station]
		var rear := sections[station + 1]
		for strip: int in last_strip:
			var finish := "Molded trim" if strip >= trim_from else paint
			if strip == stripe.z and station >= stripe.x and station < stripe.y:
				finish = "Accent"
			var sheet := _fairing_surface(panels, finish)
			var patch := PackedVector3Array([front[strip], rear[strip], rear[strip + 1], front[strip + 1]])
			if Vector2i(station, strip) == vent:
				_fairing_vent(sheet, lining, _fairing_surface(panels, "Radiator fin"), patch, side)
			else:
				_skin_quad(sheet, patch[0], patch[1], patch[2], patch[3], side)
		if not deck:
			_fairing_lip(lining, front[0], rear[0], side)
		_fairing_lip(lining, rear[last_strip], front[last_strip], side)
	for strip: int in last_strip:
		if not joined:
			_fairing_lip(lining, sections[0][strip + 1], sections[0][strip], side)
		_fairing_lip(lining, sections[last_section][strip], sections[last_section][strip + 1], side)
	for finish: String in panels:
		_surface_part(body, finish, panels[finish])

func _fairing_deck(sheet: SurfaceTool, sections: Array[PackedVector3Array], side: float, rim: Vector4) -> void:
	var inner := _point(rim, TAU / 6.0, _fairing_shape.roundness, 0.0)
	inner.x *= side
	for station: int in sections.size() - 1:
		var shoulder := sections[station][0]
		var rear := sections[station + 1][0]
		var fold := Vector3(rear.x * .62, rear.y + .016, rear.z + .013)
		if side > 0.0:
			_quad(sheet, inner, fold, shoulder, rear)
		else:
			_quad(sheet, shoulder, rear, inner, fold)
		inner = fold

func _cowl_optics(body: Node3D, rim: Vector4, paint: String) -> void:
	var panels: Dictionary[String, SurfaceTool] = {}
	var fascia := _fairing_surface(panels, paint)
	var bezel := _fairing_surface(panels, "Panel joint")
	var lens := _fairing_surface(panels, "Smoked lens surround")
	var center := Vector3(0, rim.y, rim.x + .017)
	var roundness: float = _fairing_shape.roundness
	var face: Vector3 = _fairing_shape.face
	for slice: int in BODY_SLICES:
		var angle := slice * TAU / BODY_SLICES
		var next := (slice + 1) * TAU / BODY_SLICES
		var edge := _cowl_lamp_edge(rim, angle, face)
		var next_edge := _cowl_lamp_edge(rim, next, face)
		var inset := Vector3(edge.x * .92, lerpf(edge.y, rim.y, .08), center.z)
		var next_inset := Vector3(next_edge.x * .92, lerpf(next_edge.y, rim.y, .08), center.z)
		_quad(fascia, _point(rim, angle, roundness, 0.0), edge,
			_point(rim, next, roundness, 0.0), next_edge)
		_quad(bezel, edge, inset, next_edge, next_inset)
		lens.add_vertex(center)
		lens.add_vertex(inset)
		lens.add_vertex(next_inset)
	for finish: String in panels:
		_surface_part(body, finish, panels[finish])
	for lamp: Vector4 in _fairing_shape.lamps:
		var at := center + Vector3(lamp.x, lamp.y, 0)
		var size := Vector2(lamp.z, lamp.w)
		var is_quad: bool = _style.lamp == "quad"
		var shape := .93 if is_quad else .44
		_optical_cell(body, at, size, shape)

func _cowl_lamp_edge(rim: Vector4, angle: float, face: Vector3) -> Vector3:
	var rise := sin(angle)
	var across := cos(angle)
	return Vector3(signf(across) * pow(absf(across), .49) * rim.z * face.x * (1.0 + rise * face.z),
		rim.y + signf(rise) * pow(absf(rise), .61) * rim.w * face.y, rim.x + .004)

func _streamlined_optics(body: Node3D, rim: Vector4, roundness: float, paint: String) -> void:
	var panels: Dictionary[String, SurfaceTool] = {}
	var fascia := _fairing_surface(panels, paint)
	var bezel := _fairing_surface(panels, "Panel joint")
	var lens := _fairing_surface(panels, "Smoked lens surround")
	var center := Vector3(0, rim.y, rim.x + .020)
	for slice: int in BODY_SLICES:
		var angle := slice * TAU / BODY_SLICES
		var next := (slice + 1) * TAU / BODY_SLICES
		var opening := _streamlined_lamp_edge(rim, angle)
		var next_opening := _streamlined_lamp_edge(rim, next)
		var inset := opening.lerp(center, .085) + Vector3.BACK * .006
		var next_inset := next_opening.lerp(center, .085) + Vector3.BACK * .006
		_quad(fascia, _point(rim, angle, roundness, 0.0), opening,
			_point(rim, next, roundness, 0.0), next_opening)
		_quad(bezel, opening, inset, next_opening, next_inset)
		lens.add_vertex(center)
		lens.add_vertex(inset)
		lens.add_vertex(next_inset)
	for finish: String in panels:
		_surface_part(body, finish, panels[finish])
	var lower := Vector3(0, rim.y - .026, rim.x + .015)
	_lens(body, lower + Vector3.BACK * .004, Vector2(.032, .020), "Optical reflector", false, .60)
	_lens(body, lower, Vector2(.023, .011), "LED", false, .62)
	_lens(body, Vector3(0, rim.y + .042, rim.x + .021), Vector2(.038, .008), "LED", false, .52)

func _streamlined_lamp_edge(rim: Vector4, angle: float) -> Vector3:
	var height := sin(angle)
	var across := cos(angle)
	return Vector3(signf(across) * pow(absf(across), .68) * (.061 + .010 * height),
		rim.y + signf(height) * pow(absf(height), .75) * .082,
		rim.x + .012 + .014 * height)

func _fairing_point(point: Vector3, side: float) -> Vector3:
	return Vector3(point.x * _width * side, _seat + point.y, lerpf(_front_z, _rear_z, point.z))

func _fairing_surface(panels: Dictionary[String, SurfaceTool], finish: String) -> SurfaceTool:
	if not panels.has(finish):
		var surface := SurfaceTool.new()
		surface.begin(Mesh.PRIMITIVE_TRIANGLES)
		surface.set_smooth_group(0)
		panels[finish] = surface
	return panels[finish]

func _fairing_lip(surface: SurfaceTool, a: Vector3, b: Vector3, side: float) -> void:
	var sink := Vector3.RIGHT * side * .009
	var start := b if side > 0.0 else a
	var end := a if side > 0.0 else b
	_quad(surface, start, end, start - sink, end - sink)

func _skin_quad(surface: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, side: float) -> void:
	_panel_triangle(surface, a, b, d, side)
	_panel_triangle(surface, b, c, d, side)

func _fairing_vent(sheet: SurfaceTool, lining: SurfaceTool, fins: SurfaceTool, patch: PackedVector3Array,
		side: float) -> void:
	var center := (patch[0] + patch[1] + patch[2] + patch[3]) * .25
	var opening := PackedVector3Array()
	var recess := PackedVector3Array()
	for point: Vector3 in patch:
		opening.append(point.lerp(center, .21))
		recess.append(point.lerp(center, .31) - Vector3.RIGHT * side * .016)
	for edge: int in 4:
		var next := (edge + 1) % 4
		_skin_quad(sheet, patch[edge], patch[next], opening[next], opening[edge], side)
		_skin_quad(lining, opening[edge], opening[next], recess[next], recess[edge], side)
	_skin_quad(lining, recess[0], recess[1], recess[2], recess[3], side)
	var slat_height := .071
	var lift := Vector3.RIGHT * side * .004
	for height: float in [.31, .57, .80]:
		_skin_quad(fins, recess[0].lerp(recess[3], height) + lift,
			recess[1].lerp(recess[2], height) + lift,
			recess[1].lerp(recess[2], height + slat_height) + lift,
			recess[0].lerp(recess[3], height + slat_height) + lift, side)

func _fairing_belly(body: Node3D, paint: String) -> void:
	var section: Vector4 = _fairing_shape.belly
	var y := _seat + section.x
	var half := _width * section.y
	var front := lerpf(_front_z, _rear_z, section.z)
	var rear := lerpf(_front_z, _rear_z, section.w)
	_loft(body, paint if _shell == "streamlined" else "Molded trim", [
		Vector4(front, y + .047, half * .70, .025),
		Vector4(lerpf(front, rear, .24), y + .011, half, .042),
		Vector4(lerpf(front, rear, .78), y + .012, half * .98, .047),
		Vector4(rear, y + .047, half * .77, .028),
	], float(_fairing_shape.roundness), 0.0, Transform3D.IDENTITY, true)

func _shrouds(body: Node3D, paint: String) -> void:
	var x := _width * (.50 if _trail else .54)
	var compact: bool = _shell == "shrouds" and _style.lamp == "mask"
	var cowl: Array[Vector3]
	match _shell:
		"utility":
			cowl = [Vector3(.85, .022, -.284), Vector3(1.04, -.060, -.289),
				Vector3(1.04, -.160, -.261), Vector3(.93, -.165, -.116),
				Vector3(.76, -.075, .096), Vector3(.89, .031, -.075)]
		"fat_trail":
			cowl = [Vector3(.82, .011, -.306), Vector3(1.04, -.047, -.310),
				Vector3(1.08, -.148, -.270), Vector3(1.04, -.156, -.104),
				Vector3(.89, -.105, .019), Vector3(.88, .006, -.004)]
		"enduro":
			cowl = [Vector3(.76, .034, -.317), Vector3(1.24, -.025, -.325),
				Vector3(1.28, -.121, -.309), Vector3(1.12, -.221, -.268),
				Vector3(.99, -.127, -.095), Vector3(.71, -.028, .125),
				Vector3(.85, .036, -.144)]
		"supermoto":
			cowl = [Vector3(.82, .033, -.281), Vector3(1.25, -.018, -.297),
				Vector3(1.31, -.100, -.279), Vector3(1.16, -.173, -.215),
				Vector3(.87, -.134, -.041), Vector3(.70, -.035, .136),
				Vector3(.88, .040, -.118)]
		_:
			if compact:
				cowl = [Vector3(.85, .029, -.364), Vector3(.99, -.025, -.385),
					Vector3(1.12, -.132, -.241), Vector3(.91, -.112, -.100),
					Vector3(.78, -.047, -.051), Vector3(.98, .036, -.196)]
			else:
				cowl = [Vector3(.83, .005, -.460), Vector3(.98, -.135, -.353),
					Vector3(1.13, -.211, -.243), Vector3(.92, -.159, -.079),
					Vector3(.83, -.065, .043), Vector3(.99, .047, -.170)]
	for index: int in cowl.size():
		var shape := cowl[index]
		cowl[index] = Vector3(shape.x * x, _seat + shape.y, shape.z)
	for side: float in [-1.0, 1.0]:
		var vented: bool = _style.get("vented_intake", false)
		var finish := "Frame" if vented else ("Accent" if compact else paint)
		_side_panel(body, finish, cowl, side, .019 if _trail else .027,
			4 if vented else (-1 if compact else 2), .20 if _shell == "fat_trail" else .13)
		if vented:
			var lip := Vector3(side * (x + .028), _seat - .058, -.249)
			var rake := Basis(Vector3.RIGHT, -.26) * Basis(Vector3.UP, side * .08)
			_box(body, lip, Vector3(.009, .071, .127), "Panel joint", rake)
			for slat: int in 4:
				_box(body, lip + rake * Vector3(side * .005, -.025 + slat * .016, 0),
					Vector3(.007, .005, .105 - .006 * absf(1.5 - slat)), "Radiator fin", rake)
		if _shell in ["enduro", "supermoto"]:
			var duct: Array[Vector3] = [
				Vector3(x * .97, _seat - .094, -.314),
				Vector3(x * 1.04, _seat - .244, -.283),
				Vector3(x * .94, _seat - .222, -.190),
				Vector3(x * .82, _seat - .130, -.112),
			]
			_side_panel(body, "Molded trim", duct, side, .014, -1, .15)
		elif _shell == "shrouds":
			var liner: Array[Vector3] = [
				Vector3(x * .81, _seat - .081, -.344), Vector3(x * .94, _seat - .226, -.300),
				Vector3(x * .93, _seat - .211, -.154), Vector3(x * .82, _seat - .097, -.113),
			]
			_side_panel(body, "Molded trim", liner, side, .016, -1, .12)
	if _trail:
		_skid_guard(body)
		_side_covers(body, paint)

func _side_covers(body: Node3D, paint: String) -> void:
	var w := _width * (.39 if _trail else .45)
	var depth := .116 if _trail else (.167 if _cruiser else .145)
	var edge: Array[Vector3] = [
		Vector3(w * .80, _seat - .050, .102),
		Vector3(w * .96, _seat - depth, .153),
		Vector3(w * .92, _seat - depth - .021, .265),
		Vector3(w * .72, _seat - .101, .446 if _trail else .322),
		Vector3(w * .76, _seat - .058, .359 if _trail else .309),
	]
	if _shell == "low_rake":
		edge = [Vector3(w * .88, _seat - .031, .082), Vector3(w * .95, _seat - .203, .173),
			Vector3(w * .92, _seat - .176, .339), Vector3(w * .65, _seat - .103, .442),
			Vector3(w * .66, _seat - .044, .363)]
	elif _shell == "bobber":
		edge = [Vector3(w * .82, _seat - .039, .115), Vector3(w * .99, _seat - .136, .136),
			Vector3(w * .91, _seat - .165, .269), Vector3(w * .69, _seat - .125, .350),
			Vector3(w * .72, _seat - .043, .326)]
	var finish := "Accent" if _trail else (paint if _shell in ["classic", "low_rake"] else "Molded trim")
	var seam := 3 if _shell in ["classic", "heritage"] else -1
	if _shell in ["enduro", "supermoto"]:
		var motard := _shell == "supermoto"
		edge = [Vector3(w * .81, _seat - .048, .151), Vector3(w * 1.22, _seat - .152, .212),
			Vector3(w * 1.23, _seat - (.168 if motard else .198), .330),
			Vector3(w * .86, _seat - .116, .502 if motard else .548),
			Vector3(w * .90, _seat - .048, .446), Vector3(w * .97, _seat - .041, .296)]
		if motard:
			finish = paint
			seam = 2
	elif _shell == "fat_trail":
		edge = [Vector3(w * .88, _seat - .054, .130), Vector3(w * 1.10, _seat - .135, .180),
			Vector3(w * 1.04, _seat - .164, .307), Vector3(w * .91, _seat - .123, .464),
			Vector3(w * .87, _seat - .050, .434)]
	for side: float in [-1.0, 1.0]:
		_side_panel(body, finish, edge, side, .017 if _trail else .024, seam)

func _skid_guard(body: Node3D) -> void:
	var width := minf(.147, _width * (.49 if _trail else .38))
	var y := .303 if _trail else .275
	var setback: float = SKID_SETBACK.get(_shell, 0.0)
	var pan: Array[Vector4] = [Vector4(-.359 + setback, y + .095, width * .68, .022),
		Vector4(-.279 + setback * .52, y + .030, width * .96, .084), Vector4(-.163, y, width, .083),
		Vector4(.055, y, width, .060), Vector4(.147, y + .029, width * .81, .033)]
	var plate := SurfaceTool.new()
	plate.begin(Mesh.PRIMITIVE_TRIANGLES)
	for station: int in pan.size() - 1:
		var a := pan[station]
		var b := pan[station + 1]
		_quad(plate, Vector3(-a.z * .69, a.y, a.x), Vector3(a.z * .69, a.y, a.x),
			Vector3(-b.z * .69, b.y, b.x), Vector3(b.z * .69, b.y, b.x))
		for side: float in [-1.0, 1.0]:
			var floor_start := Vector3(side * a.z * .69, a.y, a.x)
			var floor_end := Vector3(side * b.z * .69, b.y, b.x)
			var lip_start := Vector3(side * a.z, a.y + a.w, a.x)
			var lip_end := Vector3(side * b.z, b.y + b.w, b.x)
			_skin_quad(plate, floor_start, floor_end, lip_end, lip_start, side)
	_surface_part(body, "Engine" if _shell in ["utility", "fat_trail"] else "Alloy", plate)
	for side: float in [-1.0, 1.0]:
		var bead: Array[Vector3] = []
		for station: Vector4 in pan:
			bead.append(Vector3(side * station.z, station.y + station.w, station.x))
		_line(body, bead, .0031, "Brake")

func _trail_fork_shields(steering: Node3D, tire_half_width: float, finish: String) -> void:
	var carrier := steering.get_node("FrontHardware") as Node3D
	var axis: Vector3 = steering.get_node("SteeringAxis").position
	var span := maxf(tire_half_width + .044, .103) + .009
	var rake := Basis(Quaternion(Vector3.BACK, axis))
	var shell: Array[Vector4] = [
		Vector4(.037, .026, .026, .011), Vector4(.072, .030, .035, .014),
		Vector4(.175, .031, .034, .013), Vector4(.228, .029, .023, .009),
	]
	for side: float in [-1.0, 1.0]:
		_loft(carrier, finish, shell, .56, 0.0, Transform3D(rake, Vector3.RIGHT * side * span), true)

func _side_panel(body: Node3D, finish: String, points: Array[Vector3], side: float,
		bulge: float, accent_edge := -1, corner := .16) -> void:
	var center := Vector3.ZERO
	var outline: Array[Vector3] = []
	for index: int in points.size():
		var point := points[index]
		center += Vector3(point.x * side, point.y, point.z)
		var start := point.lerp(points[posmod(index - 1, points.size())], corner)
		var end := point.lerp(points[(index + 1) % points.size()], corner)
		for sample: float in [0.0, .5, 1.0]:
			var vertex := start.lerp(point, sample).lerp(point.lerp(end, sample), sample)
			outline.append(Vector3(vertex.x * side, vertex.y, vertex.z))
	center /= float(points.size())
	var crown := center + Vector3.RIGHT * side * bulge
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var lip := SurfaceTool.new()
	lip.begin(Mesh.PRIMITIVE_TRIANGLES)
	var seam := SurfaceTool.new()
	seam.begin(Mesh.PRIMITIVE_TRIANGLES)
	for edge: int in outline.size():
		var first := outline[edge]
		var last := outline[(edge + 1) % outline.size()]
		var inside := first.lerp(center, .105) + Vector3.RIGHT * side * bulge * .49
		var next_inside := last.lerp(center, .105) + Vector3.RIGHT * side * bulge * .49
		var inner := first.lerp(center, .55) + Vector3.RIGHT * side * bulge * .92
		var next_inner := last.lerp(center, .55) + Vector3.RIGHT * side * bulge * .92
		_panel_triangle(surface, crown, inner, next_inner, side)
		_panel_triangle(surface, inner, inside, next_inner, side)
		_panel_triangle(surface, next_inner, inside, next_inside, side)
		var border := seam if edge == accent_edge * 3 + 2 else surface
		_panel_triangle(border, first, inside, last, side)
		_panel_triangle(border, last, inside, next_inside, side)
		# Turn down the molded lip so the panel has a visible edge at oblique angles.
		var sink := Vector3.RIGHT * side * .016
		var flip := (last - first).cross(center - first).x * side < 0.0
		var from := first if flip else last
		var to := last if flip else first
		_quad(lip, from, to, from - sink, to - sink)
	_surface_part(body, finish, surface)
	_surface_part(body, "Panel joint", lip)
	if accent_edge >= 0:
		_surface_part(body, "Accent", seam)

func _panel_triangle(surface: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, side: float) -> void:
	var facing := (c - a).cross(b - a).x * side > 0.0
	surface.add_vertex(a)
	surface.add_vertex(b if facing else c)
	surface.add_vertex(c if facing else b)

func _headlamp(parent: Node3D, at: Vector3) -> void:
	if _shell == "streamlined" or _fairing_shape.has("face"):
		if _trail:
			_trail_headlamp(parent, at)
		for side: float in [-1.0, 1.0]:
			_front_signal(parent, at, side)
		return
	var optic: String = _style.lamp
	var case_size := Vector2(maxf(_width * .46, .107), .058)
	var shape := .53
	match optic:
		"round", "quad_round":
			case_size = Vector2(.109, .100)
			shape = 1.0
		"oval":
			case_size = Vector2(.102, .067)
			shape = .87
		"square":
			case_size = Vector2(.104, .069)
			shape = .34
		"quad":
			case_size = Vector2(.119, .094)
			shape = .42
		"stack":
			case_size = Vector2(case_size.x * (.60 if _sport else .72), .085)
			shape = .47
	_loft(parent, "Frame", [
		Vector4(at.z - .037, at.y, case_size.x * .94, case_size.y * .89),
		Vector4(at.z - .026, at.y, case_size.x, case_size.y),
		Vector4(at.z + .020, at.y - .004, case_size.x * .94, case_size.y * .94),
		Vector4(at.z + .070, at.y - .017, case_size.x * .63, case_size.y * .68),
	], shape, 0.0, Transform3D.IDENTITY, true)
	if _trail:
		_loft(parent, "Catalog body paint", [
			Vector4(at.z - .023, at.y - .004, case_size.x * 1.05, case_size.y * 1.28),
			Vector4(at.z + .027, at.y - .022, case_size.x * 1.04, case_size.y * 1.34),
			Vector4(at.z + .089, at.y - .030, case_size.x * .80, case_size.y * 1.11),
		], .61)
	match optic:
		"round", "oval", "square":
			var rim := "Brake" if optic == "round" else "Engine"
			_projector(parent, at, case_size * .89, shape, rim)
		"quad", "quad_round":
			for x: float in [-1.0, 1.0]:
				for y: float in [-1.0, 1.0]:
					var center := at + Vector3(x * case_size.x * .38, y * case_size.y * .37, 0)
					_projector(parent, center, Vector2(.029, .027), 1.0, "Engine")
		"stack":
			for y: float in [-.041, .038]:
				_projector(parent, at + Vector3(0, y, 0), Vector2(.039, .028), .80, "Engine")
		_:
			for side: float in [-1.0, 1.0]:
				var twin := optic == "twin"
				var light := Vector2(case_size.x * (.45 if twin else .41), .023 if twin else .012)
				var height := -.003 if _shell == "supersport" else .015
				_projector(parent, at + Vector3(side * case_size.x * .49, height, 0), light,
					.40 if _shell == "supersport" else .59, "Panel joint")
			if optic != "twin":
				var center := Vector2(.028, .020) if _shell == "supersport" else Vector2(.037, .025)
				_projector(parent, at + Vector3(0, -.027, 0), center, .89, "Engine")
	for side: float in [-1, 1]:
		if not (_sport or _adv):
			_cylinder(parent, at + Vector3(side * .064, -.083, .147),
				at + Vector3(side * case_size.x * .83, -.015, .025), .010, "Frame", 10)
		_front_signal(parent, at, side)

func _trail_headlamp(steering: Node3D, at: Vector3) -> void:
	var rings := _cowl_rings(at)
	var paint := "Catalog body paint"
	_loft(steering, paint, rings, _fairing_shape.roundness, 0.0, Transform3D.IDENTITY, true, false)
	_cowl_optics(steering, rings[0], paint)
	var rear: Vector4 = rings.back()
	for side: float in [-1.0, 1.0]:
		_cylinder(steering, Vector3(side * rear.z * .77, rear.y - .016, rear.x - .010),
			Vector3(side * .075, .012, .018), .010, "Frame", 10)

func _front_signal(parent: Node3D, at: Vector3, side: float) -> void:
	var indicator := at + Vector3(side * (_width * .58 + .033), -.031, .029)
	_cylinder(parent, at + Vector3(side * _width * .28, -.021, .067), indicator, .008, "Frame", 8)
	_lens(parent, indicator, Vector2(.025, .012), "Signal")

func _projector(parent: Node3D, at: Vector3, size: Vector2, shape: float, finish: String) -> void:
	_loft(parent, finish, [
		Vector4(at.z - .041, at.y, size.x * .96, size.y * .96),
		Vector4(at.z - .034, at.y, size.x, size.y),
		Vector4(at.z - .025, at.y, size.x, size.y),
	], shape, at.x)
	_optical_cell(parent, at + Vector3.FORWARD * .042, size * .91, shape)

func _optical_cell(parent: Node3D, at: Vector3, size: Vector2, shape: float) -> void:
	var depth := clampf(size.y * .37, .005, .024)
	var bowl: Array[Vector4] = []
	var cover: Array[Vector4] = []
	for ring: Vector2 in [Vector2(1, 1), Vector2(.82,.62), Vector2(.54,.29), Vector2(.24,.08)]:
		bowl.append(Vector4(at.z - depth * ring.y, at.y, size.x * ring.x, size.y * ring.x))
	_loft(parent, "Optical reflector", bowl, shape, at.x, Transform3D.IDENTITY, false, false, false)
	_finishes["Optical reflector"].cull_mode = BaseMaterial3D.CULL_DISABLED
	_lens(parent, at + Vector3.FORWARD * .004, size * .31, "LED", false, .90)
	for ring: Vector2 in [Vector2(.03,1.48),Vector2(.54,1.39),Vector2(.87,1.20),Vector2(1,1)]:
		cover.append(Vector4(at.z - depth * ring.y, at.y, size.x * ring.x, size.y * ring.x))
	_loft(parent, "Lamp cover", cover, shape, at.x, Transform3D.IDENTITY, false, true, false)
	_line(parent, [at + Vector3(-size.x*.65,size.y*.60,-depth),
		at + Vector3(0,size.y*.79,-depth), at + Vector3(size.x*.65,size.y*.60,-depth)],
		clampf(size.y*.060,.0012,.003), "LED")

func _controls(steering: Node3D, body: Node3D, category: String) -> void:
	var bar := float(_style.bars) * .5
	var riser := .068 if _shell == "tower" else (.041 if _adv else 0.0)
	var y := .084 if _sport else (.125 if _cruiser else .106 + riser)
	var z := .076 if _cruiser else (.048 if _adv else .025)
	var bar_center := Vector3(0, .067 + riser, .028 + (.019 if _adv else 0.0))
	var grip_finish := BikeMaterials.hardware("Textured grip rubber", Color("#242629"), 0.0, .79, 0)
	grip_finish.set_shader_parameter("grip_center", Vector3(bar - .066, y, z))
	grip_finish.set_shader_parameter("grip_sweep", 0.0)
	_finishes["Grip"] = grip_finish
	if not _sport and not _adv:
		var dash := Vector3(0, .117, -.065)
		if _trail:
			dash += Vector3(0, .011, -.009)
		_instrument_mount(steering, dash)
	var assembly: Dictionary[Material, SurfaceTool] = {}
	var bar_finish := BikeMaterials.hardware("Drawn and brushed handlebar", Color("#686e6f"), .76, .44,
		Parts.SurfaceDetail.HANDLEBAR)
	var grips: Array[Node3D] = []
	for side: float in [-1, 1]:
		var grip := Vector3(side * (bar - .066), y, z)
		if _sport:
			Parts._cable(assembly, bar_finish, [Vector3(side * .110, y - .006, .010),
				Vector3(side * .157, y - .002, .013), grip + Vector3(side * .069, 0, 0)], .014)
			Parts._boss(assembly, _finishes.Engine, Vector3(side * .110, y - .020, .012),
				.024, .028, Vector3.UP, 20, .90)
		else:
			Parts._cable(assembly, bar_finish, [bar_center, bar_center + Vector3.RIGHT * (side * .083),
				Vector3(side * .151, lerpf(bar_center.y, y, .67), z - .010),
				grip + Vector3(side * .068, 0, 0)], .015)
			var clamp_at := bar_center + Vector3(side * .055, .001, 0)
			if _adv:
				Parts._cable(assembly, _finishes.Engine,
					[Vector3(side * .055, .044, .018), clamp_at - Vector3.UP * .010], .018)
			Parts._rounded_shell(assembly, _finishes.Engine,
				Transform3D(Basis(Vector3.RIGHT, -PI * .5), clamp_at - Vector3.UP * .009),
				Vector3(.036, .044, .028), .007, .0035)
			for bolt_z: float in [-.014, .014]:
				Parts._socket_bolt(assembly, _finishes.Alloy, _finishes.Saddle,
					clamp_at + Vector3(0, .010, bolt_z), Vector3.UP, .0045, .002)
		_cylinder(steering, grip - Vector3(side * .052, 0, 0), grip + Vector3(side * .061, 0, 0), .022, "Grip", 16)
		var end := grip + Vector3(side * .062, 0.0, 0.0)
		Parts._boss(assembly, _finishes.Engine, end, .0195, .014, Vector3.RIGHT * side, 24, .90)
		Parts._socket_bolt(assembly, _finishes.Alloy, _finishes.Saddle,
			end + Vector3.RIGHT * side * .007, Vector3.RIGHT * side, .006, .0023)
		grips.append(_anchor(steering, "GripLeft" if side < 0.0 else "GripRight", grip))
	Parts._mount_mesh(steering, "HandlebarAndClamps", assembly)
	FleetCockpit.mount_controls(steering, grips, category, true)
	_mirrors(steering, body, grips, bar)

func _instrument_mount(parent: Node3D, at: Vector3) -> void:
	for side: float in [-1.0, 1.0]:
		var x := side * (.048 if _adv else .036)
		_line(parent, [at + Vector3(x, -.070, -.047), at + Vector3(x, -.043, -.028),
			at + Vector3(x, -.015, -.008)], .010 if _adv else .008, "Frame")
	_anchor(parent, "RideDial", at)

func _mirrors(steering: Node3D, body: Node3D, grips: Array[Node3D], half_bar: float) -> void:
	var target := body if _sport else steering
	var glasses := SurfaceTool.new()
	glasses.begin(Mesh.PRIMITIVE_TRIANGLES)
	glasses.set_material(Parts._finish("Mirror glass", "#708890", .86, .24))
	var assembly: Dictionary[Material, SurfaceTool] = {}
	for grip: Node3D in grips:
		var side := signf(grip.position.x)
		var base := grip.position + Vector3(-side * .077, .005, -.025)
		var at := Vector3(side * (half_bar + .030), base.y + (.145 if _cruiser else .171), base.z - .051)
		if _sport:
			base = Vector3(side * _width * .325, steering.position.y + .017, _front_z + .027)
			at = Vector3(side * (half_bar + .065), base.y + .116, base.z + .131)
		var face := Basis(Vector3.UP, -side * .13) * Basis(Vector3.RIGHT, -.15)
		var frame := Transform3D(face, at)
		Parts._cable(assembly, _finishes.Frame, [base, base + Vector3(side * .007, .028, -.010),
			base.lerp(at, .58), at - face.z * .014], .010 if _sport else .008)
		Parts._socket_bolt(assembly, _finishes.Alloy, _finishes.Saddle,
			base + Vector3.UP * .009, Vector3.UP, .005, .0023)
		var size := Vector2(.141, .063) if _cruiser else Vector2(.130, .067)
		var outline := PackedVector2Array()
		if _sport or _adv or _trail:
			outline = Parts._smooth_outline(PackedVector2Array([
				Vector2(-.48, -.19), Vector2(-.28, -.47), Vector2(.30, -.44), Vector2(.50, -.18),
				Vector2(.43, .31), Vector2(.14, .48), Vector2(-.38, .37), Vector2(-.50, .08),
			]))
			for index: int in outline.size():
				outline[index] *= size
		else:
			for index: int in 32:
				outline.append(Vector2.from_angle(TAU * index / 32.0) * size * .5)
		var outer := outline.duplicate()
		for index: int in outer.size():
			outer[index] *= Vector2(1.13, 1.20)
		Parts._beveled_outline(assembly, _finishes.Frame, frame.translated_local(Vector3(0, 0, -.013)),
			outer, .024, .004)
		for index: int in outline.size():
			for point: Vector2 in [Vector2.ZERO, outline[(index + 1) % outline.size()], outline[index]]:
				glasses.set_normal(face.z)
				glasses.set_uv(Vector2(point.x, -point.y) / size + Vector2(.5, .5))
				glasses.set_uv2(Vector2((1.0 + side) * .5, 0))
				glasses.add_vertex(frame * Vector3(point.x, point.y, .002 if point == Vector2.ZERO else 0.0))
	Parts._mount_mesh(target, "MirrorHousings", assembly)
	var mirror_glass := MeshInstance3D.new()
	mirror_glass.name = "StreetMirrorGlass"
	mirror_glass.mesh = glasses.commit()
	mirror_glass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	target.add_child(mirror_glass)

func _guard(parent: Node3D, at: Vector3, tire: Vector2, start: float, end: float, finish: String) -> void:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var count := 16
	for step: int in count:
		var a := lerpf(start, end, float(step) / count)
		var b := lerpf(start, end, float(step + 1) / count)
		for band: int in 9:
			var u := float(band) / 9.0 * 2.0 - 1.0
			var v := float(band + 1) / 9.0 * 2.0 - 1.0
			var r1 := tire.y + .033 - absf(u) * .020
			var r2 := tire.y + .033 - absf(v) * .020
			var p := at + Vector3(u * (tire.x + .018), cos(a) * r1, sin(a) * r1)
			var q := at + Vector3(v * (tire.x + .018), cos(a) * r2, sin(a) * r2)
			var r := at + Vector3(u * (tire.x + .018), cos(b) * r1, sin(b) * r1)
			var s := at + Vector3(v * (tire.x + .018), cos(b) * r2, sin(b) * r2)
			_quad(surface, p, r, q, s)
	_surface_part(parent, finish, surface)

func _lens(parent: Node3D, center: Vector3, size: Vector2, finish: String, rear := false, shape := 1.0) -> void:
	var depth := .005 if finish == "LED" else .008
	var facets: Array[Vector4] = [Vector4(center.z - depth, center.y, size.x * (.78 if rear else .96), size.y * .88),
		Vector4(center.z + depth, center.y, size.x * (.96 if rear else .78), size.y * .91)]
	_loft(parent, finish, facets, shape, center.x)

func _loft(parent: Node3D, finish: String, rings: Array[Vector4], exponent: float, x := 0.0,
		frame := Transform3D.IDENTITY, smooth_profile := false, cap_front := true, cap_rear := true) -> void:
	if rings[0].x > rings[-1].x:
		rings = rings.duplicate()
		rings.reverse()
	if smooth_profile:
		rings = _smooth_rings(rings)
	var slices := BODY_SLICES if rings.size() > 3 else 16
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.set_smooth_group(0)
	for i: int in rings.size() - 1:
		for j: int in slices:
			var a := float(j) / slices * TAU
			var b := float(j + 1) / slices * TAU
			_quad(surface, _point(rings[i], a, exponent, x), _point(rings[i], b, exponent, x),
				_point(rings[i + 1], a, exponent, x), _point(rings[i + 1], b, exponent, x))
	for i: int in [0, rings.size() - 1]:
		if (i == 0 and not cap_front) or (i != 0 and not cap_rear):
			continue
		surface.set_smooth_group(-1)
		var ring := rings[i]
		for j: int in slices:
			var a := float(j) / slices * TAU
			var b := float(j + 1) / slices * TAU
			surface.add_vertex(Vector3(x, ring.y, ring.x))
			surface.add_vertex(_point(ring, a if i == 0 else b, exponent, x))
			surface.add_vertex(_point(ring, b if i == 0 else a, exponent, x))
	_surface_part(parent, finish, surface, frame)

func _smooth_rings(rings: Array[Vector4]) -> Array[Vector4]:
	var contour: Array[Vector4] = []
	for index: int in rings.size() - 1:
		var start := rings[index]
		var end := rings[index + 1]
		contour.append(start)
		for sample: int in [1, 2]:
			var weight := sample / 3.0
			var blend := start.cubic_interpolate(end, rings[maxi(0, index - 1)],
				rings[mini(rings.size() - 1, index + 2)], weight)
			blend.x = lerpf(start.x, end.x, weight)
			contour.append(blend)
	contour.append(rings[-1])
	return contour

func _ring_band(parent: Node3D, finish: String, rings: Array[Vector4], exponent: float,
		start: float, end: float, x: float, lift: float) -> void:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.set_smooth_group(0)
	# Follow the same facets and diagonal as the underlying loft so shallow seams sit on its surface.
	var step := TAU / BODY_SLICES
	for slice: int in range(floori(start / step), ceili(end / step)):
		var theta := slice * step
		var u := clampf((start - theta) / step, 0.0, 1.0)
		var v := clampf((end - theta) / step, 0.0, 1.0)
		if v - u < .00001:
			continue
		var offset_a := Vector3(cos(theta), sin(theta), 0) * lift
		var offset_b := Vector3(cos(theta + step), sin(theta + step), 0) * lift
		for index: int in rings.size() - 1:
			var a := _point(rings[index], theta, exponent, x) + offset_a
			var b := _point(rings[index], theta + step, exponent, x) + offset_b
			var c := _point(rings[index + 1], theta, exponent, x) + offset_a
			var d := _point(rings[index + 1], theta + step, exponent, x) + offset_b
			if u == 0.0 and v == 1.0:
				_quad(surface, a, b, c, d)
				continue
			var low := a.lerp(b, u)
			var high := a.lerp(b, v)
			var diagonal_u := c.lerp(b, u)
			var diagonal_v := c.lerp(b, v)
			var top_u := c.lerp(d, u)
			var top_v := c.lerp(d, v)
			for vertex: Vector3 in [low, diagonal_u, high, diagonal_v, top_u, top_v]:
				surface.add_vertex(vertex)
			if v < 1.0:
				for vertex: Vector3 in [high, diagonal_u, diagonal_v]:
					surface.add_vertex(vertex)
			if u > 0.0:
				for vertex: Vector3 in [diagonal_u, top_u, diagonal_v]:
					surface.add_vertex(vertex)
	_surface_part(parent, finish, surface)

func _point(ring: Vector4, theta: float, exponent: float, x: float) -> Vector3:
	var a := cos(theta)
	var b := sin(theta)
	return Vector3(x + signf(a) * pow(absf(a), exponent) * ring.z,
		ring.y + signf(b) * pow(absf(b), exponent) * ring.w, ring.x)

func _quad(surface: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	for point: Vector3 in [a, c, b, b, c, d]:
		surface.add_vertex(point)

func _line(parent: Node3D, points: Array[Vector3], radius: float, finish: String) -> void:
	for i: int in points.size() - 1:
		_cylinder(parent, points[i], points[i + 1], radius, finish, 10)

func _cylinder(parent: Node3D, a: Vector3, b: Vector3, radius: float, finish: String, facets := 12) -> void:
	var mesh := CylinderMesh.new()
	mesh.height = a.distance_to(b)
	mesh.radial_segments = facets
	mesh.rings = 0
	mesh.bottom_radius = radius
	mesh.top_radius = radius
	_part(parent, finish, mesh, (a + b) * .5, Basis(Quaternion(Vector3.UP, (b - a).normalized())))

func _ring(parent: Node3D, at: Vector3, inner: float, outer: float, half: float,
		finish: String, basis: Basis, sections: int) -> void:
	var mesh := TorusMesh.new()
	mesh.inner_radius = inner
	mesh.outer_radius = outer
	mesh.rings = sections
	mesh.ring_segments = 10
	var cross_section := maxf((outer - inner) * .5, .001)
	_part(parent, finish, mesh, at, basis.scaled_local(Vector3(1, half / cross_section, 1)))

func _box(parent: Node3D, at: Vector3, size: Vector3, finish: String, basis := Basis.IDENTITY) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	_part(parent, finish, mesh, at, basis)

func _anchor(parent: Node3D, node_name: String, at: Vector3) -> Node3D:
	var node := Node3D.new()
	node.name = node_name
	node.position = at
	parent.add_child(node)
	return node

func _material(finish: String, color: Color, metallic: float, roughness: float, glow := 0.0) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.resource_name = finish
	material.albedo_color = color
	material.metallic = metallic
	material.roughness = roughness
	if color.a < 1.0:
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if finish == "Catalog body paint" or finish == "Screen":
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
	if glow > 0.0:
		material.emission_enabled = true
		material.emission = color
		material.emission_energy_multiplier = glow
	_finishes[finish] = material
	return material

func _surface_part(parent: Node3D, finish: String, surface: SurfaceTool, frame := Transform3D.IDENTITY) -> void:
	surface.generate_normals()
	# Keep custom panels indexed before combining them with indexed primitive meshes.
	surface.index()
	_part(parent, finish, surface.commit(), frame.origin, frame.basis)

func _part(parent: Node3D, finish: String, mesh: Mesh, at: Vector3, basis := Basis.IDENTITY) -> void:
	if not _batches.has(parent):
		_batches[parent] = {}
	var finishes: Dictionary = _batches[parent]
	if not finishes.has(finish):
		var surface := SurfaceTool.new()
		surface.begin(Mesh.PRIMITIVE_TRIANGLES)
		finishes[finish] = surface
	finishes[finish].append_from(mesh, 0, Transform3D(basis, at))
