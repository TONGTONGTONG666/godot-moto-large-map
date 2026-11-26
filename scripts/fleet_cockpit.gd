extends Node3D

const Parts = preload("res://scripts/street_650_cockpit.gd")
const Materials = preload("res://scripts/bike_materials.gd")
const Display = preload("res://assets/models/bike_instrument.gdshader")
const DialGlass = preload("res://assets/cape_showcase/cockpit/speedometer_glass.gdshader")

var speed_readout: Label3D
var gear_readout: Label3D
var _rpm_readout: Label3D
var _display: ShaderMaterial
var _needle: Node3D
var _redline: float
var _speed_ceiling: float

func build(legacy: Label3D, profile: Dictionary, factory_case: bool) -> void:
	basis = legacy.basis
	position.y = .006
	_redline = profile.redline
	_speed_ceiling = ceilf(float(profile.limit) / 20.0) * 20.0
	var shell: String = profile.get("visual", {}).get("shell", "")
	var category: String = profile.kind
	var analog := category == "cruiser" or shell in ["classic", "heritage"]
	var enclosure := Materials.hardware("Glass-filled instrument enclosure", Color("#24292d"), .12, .58,
		Parts.SurfaceDetail.STIPPLE)
	var bezel := Materials.hardware("Machined instrument bezel", Color("#555c60"), .66, .44,
		Parts.SurfaceDetail.BRUSHED)
	if analog:
		_build_analog(profile, enclosure, bezel)
	else:
		_build_digital(profile, enclosure, bezel, factory_case)
	update_readout(0.0, 1400.0, "1")

func _build_digital(profile: Dictionary, enclosure: ShaderMaterial, bezel: ShaderMaterial,
		factory_case: bool) -> void:
	var category: String = profile.kind
	var rally := category in ["adv", "touring"]
	var trail := category in ["dirt", "motard"]
	var sport := category == "sport"
	var size := Vector2(.166, .082)
	if rally:
		size = Vector2(.179, .097)
	elif trail:
		size = Vector2(.110, .057)
	elif category == "city":
		size = Vector2(.136, .068)
	if factory_case:
		size = {
			"bmw_s1000rr": Vector2(.145, .066), "yamaha_mt07": Vector2(.127, .066),
			"honda_crf1100l": Vector2(.166, .068),
		}.get(profile.id, size)
	var gasket := Parts._finish("Bonded display seal", "#171a1b", .0, .77)
	var housing: Dictionary[Material, SurfaceTool] = {}
	if not factory_case:
		Parts._rounded_shell(housing, enclosure, Transform3D(Basis.IDENTITY, Vector3(0, 0, -.009)),
			Vector3(size.x + .026, size.y + .027, .032), .013, .005)
		Parts._rounded_shell(housing, bezel, Transform3D.IDENTITY,
			Vector3(size.x + .014, size.y + .015, .011), .009, .003)
		for side: float in [-1.0, 1.0]:
			Parts._socket_bolt(housing, bezel, gasket,
				Vector3(side * (size.x * .5 + .008), 0, .001), Vector3.BACK, .0022, .0018)
	Parts._rounded_shell(housing, gasket, Transform3D(Basis.IDENTITY, Vector3(0, 0, .004)),
		Vector3(size.x + .006, size.y + .006, .004), .006, .001)
	Parts._mount_mesh(self, "InstrumentHousing", housing)
	var face := MeshInstance3D.new()
	face.name = "InstrumentLens"
	face.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var quad := QuadMesh.new()
	quad.size = size
	face.mesh = quad
	face.position.z = .0065
	_display = ShaderMaterial.new()
	_display.shader = Display
	var ink := Color("#a9c5a9") if trail else (Color("#a9d3dc") if rally else Color("#d3dedc"))
	_display.set_shader_parameter("ink", ink)
	_display.set_shader_parameter("lcd", trail or category == "city")
	face.material_override = _display
	add_child(face)
	speed_readout = Parts._instrument_label(self, "", Vector3(-size.x * .215, -size.y * .043, .0075),
		size.y * .36, ink.lightened(.15))
	gear_readout = Parts._instrument_label(self, "", Vector3(size.x * .347, -size.y * .038, .0075),
		size.y * .30, ink)
	_rpm_readout = Parts._instrument_label(self, "", Vector3(size.x * .16, -size.y * .32, .0075),
		size.y * .139, ink.darkened(.19))
	Parts._instrument_label(self, "km/h", Vector3(-size.x * .215, -size.y * .32, .0075),
		size.y * .138, ink.darkened(.24))
	Parts._instrument_label(self, "GEAR", Vector3(size.x * .348, size.y * .169, .0075),
		size.y * .104, ink.darkened(.27))
	var tach := "x1000 r/min" if not sport else "RPM"
	Parts._instrument_label(self, tach, Vector3(-size.x * .305, size.y * .40, .0075),
		size.y * .095, ink.darkened(.32))

func _build_analog(profile: Dictionary, enclosure: ShaderMaterial, bezel: ShaderMaterial) -> void:
	var radius := .059 if profile.kind == "cruiser" else .061
	var warm: bool = profile.kind == "cruiser"
	var ink := Color("#dac9a4") if warm else Color("#d2d3c2")
	var gasket := Parts._finish("Dial seal", "#141819", .0, .77)
	var face := Parts._finish("Printed speedometer face", "#212525", .06, .73)
	var index_finish := Parts._instrument_finish("Backlit indices", "#d6ccb0", "#bfa97e", .12)
	var housing: Dictionary[Material, SurfaceTool] = {}
	var axis := Transform3D(Basis(Vector3.RIGHT, PI * .5), Vector3.ZERO)
	Parts._boss(housing, enclosure, Vector3(0, 0, -.010), radius + .006, .032, Vector3.BACK, 56)
	Parts._round_section(housing, bezel, axis, PackedVector2Array([
		Vector2(radius + .003, -.007), Vector2(radius + .007, -.004), Vector2(radius + .007, .007),
		Vector2(radius + .004, .014), Vector2(radius + .000, .014), Vector2(radius - .001, .010),
		Vector2(radius - .001, .005),
	]), 56)
	Parts._boss(housing, face, Vector3(0, 0, .005), radius, .003, Vector3.BACK, 56)
	Parts._rounded_shell(housing, gasket, Transform3D(Basis.IDENTITY, Vector3(0, -.027, .008)),
		Vector3(.050, .018, .003), .003, .001)
	for speed: int in range(0, int(_speed_ceiling) + 1, 5):
		var angle := _speed_angle(speed)
		var major := speed % 20 == 0
		var point := Vector2.from_angle(angle)
		var notch := point * (radius - .005)
		Parts._stamp(housing, index_finish, Vector3(notch.x, notch.y, .007),
			Vector3(.005 if major else .0027, .0012 if major else .00065, .0005),
			Basis(Vector3.BACK, angle))
		if major:
			var mark := point * (radius - .015)
			Parts._instrument_label(self, str(speed), Vector3(mark.x, mark.y, .0078), .009, ink)
	Parts._boss(housing, enclosure, Vector3(0, 0, .010), .007, .006, Vector3.BACK, 24)
	Parts._mount_mesh(self, "SpeedometerHousing", housing)
	Parts._instrument_label(self, "km/h", Vector3(0, .022, .0078), .0085, ink.darkened(.17))
	gear_readout = Parts._instrument_label(self, "", Vector3(-.015, -.026, .0105), .012, ink)
	_rpm_readout = Parts._instrument_label(self, "", Vector3(.008, -.026, .0105), .0095, ink)
	_needle = Node3D.new()
	_needle.name = "SpeedNeedle"
	_needle.position.z = .011
	add_child(_needle)
	var pointer: Dictionary[Material, SurfaceTool] = {}
	var needle_paint := Parts._instrument_finish("Vermilion pointer", "#d95535", "#be3f25", .21)
	Parts._beveled_outline(pointer, needle_paint, Transform3D.IDENTITY, PackedVector2Array([
		Vector2(-.012, -.002), Vector2(.007, -.002), Vector2(radius - .006, 0.0),
		Vector2(.007, .002), Vector2(-.012, .002),
	]), .0018, .0003)
	Parts._mount_mesh(_needle, "Pointer", pointer, false)
	var glass := ShaderMaterial.new()
	glass.shader = DialGlass
	glass.render_priority = 1
	var lens: Dictionary[Material, SurfaceTool] = {}
	Parts._round_section(lens, glass, axis, PackedVector2Array([
		Vector2(0, .017), Vector2(radius * .62, .0167), Vector2(radius, .015),
		Vector2(radius, .0145), Vector2(0, .0145),
	]), 56)
	Parts._mount_mesh(self, "SpeedometerGlass", lens, false)

func _speed_angle(speed_kph: float) -> float:
	return deg_to_rad(225.0 - clampf(speed_kph / _speed_ceiling, 0.0, 1.0) * 270.0)

func update_readout(speed_kph: float, rpm: float, gear: String) -> void:
	if _needle != null:
		_needle.rotation.z = _speed_angle(speed_kph)
	else:
		speed_readout.text = "%02d" % roundi(speed_kph)
		_display.set_shader_parameter("rpm_ratio", clampf(rpm / _redline, 0.0, 1.0))
	gear_readout.text = gear
	gear_readout.modulate = Color("#a8da9e") if gear == "N" else (
		Color("#eab384") if gear == "R" else Color("#d3decf"))
	_rpm_readout.text = "%04d" % (roundi(rpm / 10.0) * 10)

static func raise_trail_instrument(front: Node3D, dial: Node3D) -> void:
	var frame := Parts._finish("Powder coated instrument bracket", "#383d3e", .16, .60)
	var rubber := Parts._finish("Instrument isolators", "#252828", .0, .76)
	var geometry: Dictionary[Material, SurfaceTool] = {}
	var low := dial.position
	dial.position += Vector3(0, .112, -.069)
	for side: float in [-1.0, 1.0]:
		var foot := low + Vector3(side * .041, .018, -.008)
		var top := dial.position + Vector3(side * .042, -.017, .004)
		Parts._cable(geometry, frame, [foot, foot.lerp(top, .56) + Vector3.BACK * .009, top], .006)
		Parts._boss(geometry, rubber, top, .010, .009, Vector3.UP, 12)
	Parts._mount_mesh(front, "TrailInstrumentCarrier", geometry)

static func replace_rear_lamp(body: Node3D, category: String) -> void:
	var is_city := category == "city"
	var original := body.get_node_or_null("body_13" if is_city else "body_16") as MeshInstance3D
	if original == null:
		return
	var lens := original.get_active_material(0)
	var holder := Parts._finish("Rear lamp gasket", "#22272b", .12, .66)
	var at := Vector3(0, .841, -.844) if is_city else Vector3(0, .938, -.811)
	var frame := Transform3D(Basis(Vector3.UP, PI) * Basis(Vector3.RIGHT, -.13), at)
	var size := Vector3(.119, .030, .020) if is_city else Vector3(.113, .025, .017)
	var batches: Dictionary[Material, SurfaceTool] = {}
	Parts._rounded_shell(batches, holder, frame, size + Vector3(.012, .010, .002), .011, .0045)
	for side: float in [-1.0, 1.0]:
		var optic := frame * Transform3D(Basis.IDENTITY, Vector3(side * size.x * .252, 0, size.z * .60))
		Parts._rounded_shell(batches, lens, optic, Vector3(size.x * .485, size.y, .008), .007, .0028)
	Parts._mount_mesh(body, "RearCombinationLamp", batches)
	original.free()

static func mount_mirrors(front: Node3D, body: Node3D, category: String) -> void:
	var mount := front
	var origin: Vector3
	var lens_size: Vector2
	match category:
		"adv", "touring":
			origin = Vector3(.403, .286, -.052)
			lens_size = Vector2(.103, .060)
		"cruiser":
			origin = Vector3(.4585, .338, -.191)
			lens_size = Vector2(.145, .063)
		"city":
			origin = Vector3(.4025, .419, -.152)
			lens_size = Vector2(.130, .077)
		"sport":
			mount = body
			origin = Vector3(.352, 1.118, .628)
			lens_size = Vector2(.157, .061)
		_:
			return
	var glass := Parts._finish("Rear view glass", "#637984", .83, .22)
	var geometry := SurfaceTool.new()
	geometry.begin(Mesh.PRIMITIVE_TRIANGLES)
	geometry.set_material(glass)
	var supports: Dictionary[Material, SurfaceTool] = {}
	var housing := Parts._finish("Mirror housing", "#222930", .18, .38)
	for side: float in [-1.0, 1.0]:
		var at := origin * Vector3(side, 1, 1)
		var frame := Transform3D(Basis(Vector3.UP, PI), at)
		var outline := PackedVector2Array()
		if category == "sport":
			frame.basis *= Basis(Vector3.UP, side * -.14) * Basis(Vector3.RIGHT, -.12)
			var arm := Vector3(side * .162, .896, .776)
			Parts._oval(supports, housing, arm, Vector3(.064, .045, .038), Basis.IDENTITY)
			Parts._cable(supports, housing, [arm, arm.lerp(at, .56) + Vector3(0, .006, .032),
				at - frame.basis.z * .021], .014)
			outline = Parts._smooth_outline(PackedVector2Array([
				Vector2(-.49, -.26), Vector2(-.22, -.47), Vector2(.37, -.43), Vector2(.49, -.16),
				Vector2(.43, .28), Vector2(.20, .47), Vector2(-.39, .39), Vector2(-.49, .12),
			]))
			for index: int in outline.size():
				outline[index] *= lens_size
			var outer := outline.duplicate()
			for index: int in outer.size():
				outer[index] *= Vector2(1.11, 1.25)
			Parts._beveled_outline(supports, housing, frame.translated_local(Vector3(0, 0, -.016)),
				outer, .027, .005)
		else:
			for index: int in 40:
				outline.append(Vector2.from_angle(TAU * index / 40.0) * lens_size * .5)
		for index: int in outline.size():
			for point: Vector2 in [Vector2.ZERO, outline[(index + 1) % outline.size()], outline[index]]:
				geometry.set_normal(frame.basis.z)
				geometry.set_uv(Vector2(point.x, -point.y) / lens_size + Vector2(.5, .5))
				geometry.set_uv2(Vector2((1.0 - side) * .5, 0))
				geometry.add_vertex(frame * Vector3(point.x, point.y, .002 if point == Vector2.ZERO else 0.0))
	if not supports.is_empty():
		Parts._mount_mesh(mount, "FairingMirrors", supports)
	var mirrors := MeshInstance3D.new()
	mirrors.name = "StreetMirrorGlass"
	mirrors.mesh = geometry.commit()
	mirrors.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mount.add_child(mirrors)

static func mount_controls(front: Node3D, grips: Array[Node3D], category: String, generated := false) -> void:
	var shell := Materials.hardware("Glass-filled switchgear", Color("#2a2f31"), .04, .65,
		Parts.SurfaceDetail.STIPPLE)
	var metal := Materials.hardware("Anodized lever perch", Color("#4b5355"), .65, .46,
		Parts.SurfaceDetail.BRUSHED)
	var steel := Materials.hardware("Machined pivot hardware", Color("#8d9491"), .77, .41,
		Parts.SurfaceDetail.BRUSHED)
	var gasket := Parts._finish("Control hose rubber", "#24282b", 0.0, .73)
	var stop := Parts._finish("Engine cutoff switch", "#a14335", 0.0, .58)
	var print_ink := Parts._finish("Switch legends", "#b0b2a5", 0.0, .73)
	var batches: Dictionary[Material, SurfaceTool] = {}
	var forward := -1.0 if generated else 1.0
	var road_bike := category not in ["dirt", "motard"]
	for grip: Node3D in grips:
		var side := signf(grip.position.x)
		var throttle := side * forward < 0.0
		var root := grip.position + Vector3(-side * .070, .004, 0.0)
		var face := Basis(Vector3.UP, 0.0 if generated else PI) * Basis(Vector3.RIGHT, -1.06)
		var control := Transform3D(face, root)
		Parts._rounded_shell(batches, shell, control, Vector3(.037, .045, .039), .0095, .005)
		Parts._rounded_shell(batches, gasket, control.translated_local(Vector3(0, 0, .0145)),
			Vector3(.036, .044, .003), .009, .001)
		Parts._rounded_shell(batches, shell, control.translated_local(Vector3(0, 0, .017)),
			Vector3(.033, .041, .005), .008, .0017)
		var switch_finish: Material = stop if throttle else metal
		var switch_frame := control.translated_local(Vector3(0, .007, .020))
		Parts._rounded_shell(batches, gasket, switch_frame, Vector3(.019, .017, .005), .004, .001)
		Parts._rounded_shell(batches, switch_finish, switch_frame.translated_local(Vector3(0, 0, .0025)),
			Vector3(.016, .014, .005), .003, .001)
		for rib: float in [-.0038, 0.0, .0038]:
			Parts._panel(batches, switch_finish, switch_frame.translated_local(Vector3(0, rib, .005)),
				Vector3(.011, .0015, .001), .00065)
		Parts._panel(batches, print_ink, control.translated_local(Vector3(0, -.007, .0196)),
			Vector3(.008, .001, .0007), .0007)
		Parts._rounded_shell(batches, metal, control.translated_local(Vector3(0, -.014, .019)),
			Vector3(.013, .006, .004), .002, .001)
		var pivot := root + Vector3(-side * .012, .001, forward * .035)
		Parts._boss(batches, metal, pivot, .011, .018, Vector3.UP, 20, .94)
		Parts._socket_bolt(batches, steel, gasket, pivot + Vector3.UP * .009, Vector3.UP, .0044, .002)
		if generated:
			var lever := Node3D.new()
			lever.name = "BrakeLever" if throttle else "ClutchLever"
			lever.position = pivot
			lever.set_meta("pull_direction", side * forward)
			front.add_child(lever)
			grip.set_meta("control_lever", lever)
			var geometry: Dictionary[Material, SurfaceTool] = {}
			var tip := grip.position - pivot + Vector3(side * .062, -.011, forward * .040)
			Parts._cable(geometry, steel, [Vector3.ZERO, Vector3(side * .032, 0, forward * .018),
				grip.position - pivot + Vector3(side * .018, -.013, forward * .048), tip], .005)
			Parts._oval(geometry, steel, tip,
				Vector3(.016, .012, .014), Basis.IDENTITY)
			Parts._mount_mesh(lever, "ForgedLever", geometry)
		var fitting := pivot + Vector3(-side * .018, -.007, forward * .008)
		Parts._boss(batches, steel, fitting, .0065, .009, Vector3.LEFT * side, 8, .94)
		Parts._cable(batches, gasket, [fitting, fitting + Vector3(-side * .036, -.010, forward * .039),
			Vector3(root.x * .61, root.y - .038, root.z + forward * .068),
			Vector3(root.x * .32, root.y - .091, root.z + forward * .048)], .0041)
		if throttle and road_bike:
			var reservoir := Transform3D(Basis(Vector3.RIGHT, -PI * .5),
				pivot + Vector3(-side * .020, .020, forward * .006))
			Parts._rounded_shell(batches, metal, reservoir, Vector3(.051, .038, .026), .008, .004)
			Parts._fluid_window(batches, reservoir.translated_local(Vector3(.006,.019,0)))
			Parts._rounded_shell(batches, gasket, reservoir.translated_local(Vector3(0, 0, .013)),
				Vector3(.050, .037, .003), .008, .001)
			Parts._rounded_shell(batches, shell, reservoir.translated_local(Vector3(0, 0, .016)),
				Vector3(.052, .039, .006), .008, .002)
			for x: float in [-.015, .015]:
				Parts._socket_bolt(batches, steel, gasket, reservoir * Vector3(x, 0, .019),
					Vector3.UP, .0030, .0014)
	Parts._mount_mesh(front, "RoadControls", batches)

static func mount_fuel_cap(body: Node3D, category: String) -> void:
	var center: Vector3
	var radius: float
	match category:
		"sport":
			center = Vector3(0, .996, .122)
			radius = .051
		"adv", "touring":
			center = Vector3(0, 1.057, .038)
			radius = .044
		"cruiser":
			center = Vector3(0, .889, .182)
			radius = .048
		"city":
			center = Vector3(0, 1.013, .114)
			radius = .041
		_:
			return
	build_fuel_cap(body, center, radius)

static func build_fuel_cap(body: Node3D, center: Vector3, radius: float) -> void:
	var rubber := Parts._finish("Fuel cap seal", "#252626", 0.0, .72)
	var flange := Materials.hardware("Fuel cap collar", Color("#555a57"), .70, .49, Parts.SurfaceDetail.TURNED)
	var cap := Materials.hardware("Fuel cap face", Color("#83847c"), .74, .40, Parts.SurfaceDetail.TURNED)
	for finish: ShaderMaterial in [flange, cap]:
		finish.set_shader_parameter("cap_center", center)
	var batches: Dictionary[Material, SurfaceTool] = {}
	Parts._boss(batches, rubber, center - Vector3.UP * .006, radius, .021, Vector3.UP, 48)
	Parts._boss(batches, flange, center + Vector3.UP * .006, radius * .97, .009, Vector3.UP, 48, .96)
	Parts._boss(batches, cap, center + Vector3.UP * .011, radius * .66, .006, Vector3.UP, 48, .97)
	Parts._rounded_shell(batches, rubber,
		Transform3D(Basis(Vector3.RIGHT, -PI * .5), center + Vector3(0, .0142, .004)),
		Vector3(.016, .008, .0025), .002, .0007)
	for index: int in 5:
		var angle := TAU * index / 5.0
		var screw := center + Vector3(cos(angle) * radius * .82, .011, sin(angle) * radius * .82)
		Parts._socket_bolt(batches, cap, rubber, screw, Vector3.UP, .0031, .001)
	Parts._mount_mesh(body, "FuelCapHardware", batches)

static func finish_adventure_shroud(body: Node3D) -> void:
	var shroud := body.get_node_or_null("body_6") as MeshInstance3D
	var finish := Materials.hardware("Molded windscreen carrier", Color("#343b3e"), .07, .64,
		Parts.SurfaceDetail.STIPPLE)
	var carrier := AABB(Vector3(-.093, .953, .321), Vector3(.186, .174, .374))
	Parts._refinish_region(shroud, [carrier], finish)
