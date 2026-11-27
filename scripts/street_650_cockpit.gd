extends Node3D

enum SurfaceDetail { GRIP, STIPPLE, BRUSHED, TURNED, BEZEL, HANDLEBAR }

const HARDWARE_FINISH := preload("res://assets/models/street_650_cockpit_finish.gdshader")
const SPEEDOMETER_GLASS := preload("res://assets/cape_showcase/cockpit/speedometer_glass.gdshader")
const TANK_PAINT := "Lagoon pearl · clear-coated paint"
const TANK_WEAR_SIZE := 512
const WRIST := Vector3(0.0, .013, -.074)
const SPEEDOMETER_MAX_KPH := 220
const SPEEDOMETER_ZERO := deg_to_rad(225.0)
const SPEEDOMETER_SWEEP := deg_to_rad(270.0)
const GAUGE_INK := Color("#c4bcaa")
const DISPLAY_INK := Color("#b5c6a3")
const DISPLAY_LEGEND := Color("#899883")

static var _tank_wear_map: ImageTexture
static var _glove_meshes: Array[ArrayMesh]
static var _finger_meshes: Array[Array]

var gear_readout: Label3D
var _speed_needle: Node3D
var _rpm_readout: Label3D
var _neutral_lamp: StandardMaterial3D
var _redline_lamp: StandardMaterial3D
var _instrument_redline: float
var _grips: Array[Node3D]
var _contact_model: bool

static func finish_factory_front(steering: Node3D, contact_model: bool) -> void:
	var shift := Vector3(0, .065, .035) if contact_model else Vector3.ZERO
	var shell := _textured_finish("Satin anodized mirror backs", "#3e464a", .63, .38, SurfaceDetail.STIPPLE)
	var regions: Array[AABB] = [
		AABB(Vector3(-.508, .324, -.188) + shift, Vector3(.158, .092, .049)),
		AABB(Vector3(.350, .324, -.188) + shift, Vector3(.158, .092, .049)),
	]
	_refinish_region(steering.get_node_or_null("steer_14") as MeshInstance3D, regions, shell)

	# 前灯两侧的转向灯跟随转向总成，灯壳、密封边和琥珀罩各自保留高光。
	var alloy := _textured_finish("Turn indicator anodized housings", "#353c41", .60, .38, SurfaceDetail.STIPPLE)
	var seal := _finish("Turn indicator rubber seals", "#242527", 0.0, .64)
	var optic := finish_indicator_lens(_finish("Amber indicator lens", "#d48420", 0.0, .24))
	var mounts: Dictionary[Material, SurfaceTool] = {}
	for side: float in [-1.0, 1.0]:
		var position := Vector3(side * .178, -.003, .211)
		var yaw := Basis(Vector3.UP, side * .19)
		_boss(mounts, seal, position - Vector3(side * .059, 0, .005),
			.011, .094, Vector3(side, 0, .16).normalized(), 12, .70)
		_oval(mounts, alloy, position, Vector3(.078, .031, .042), yaw)
		_oval(mounts, seal, position + yaw.z * .012, Vector3(.076, .028, .028), yaw)
		_oval(mounts, optic, position + yaw.z * .019, Vector3(.071, .024, .024), yaw)
	_mount_mesh(steering, "StreetFrontIndicators", mounts)

static func finish_indicator_lens(source: StandardMaterial3D) -> StandardMaterial3D:
	var optic := source.duplicate() as StandardMaterial3D
	optic.metallic = .02
	optic.metallic_specular = .61
	optic.roughness = .25
	optic.clearcoat_enabled = true
	optic.clearcoat = .84
	optic.clearcoat_roughness = .13
	return optic

func build(dial: Node3D, grips: Array[Node3D], redline: float) -> void:
	_grips = grips
	_contact_model = grips[0].position.y > .22
	var cast_alloy := _textured_finish("Bead blasted aluminum", "#414441", .66, .56, SurfaceDetail.STIPPLE)
	var brushed := _textured_finish("Machined steel fasteners", "#969b96", .82, .36, SurfaceDetail.BRUSHED)
	var graphite := _textured_finish("Anodized aluminum", "#343736", .68, .43, SurfaceDetail.BRUSHED)
	var polymer := _textured_finish("Molded control housings", "#292a28", .0, .76, SurfaceDetail.STIPPLE)
	var rubber := _finish("Rubber seals and cable sheathing", "#1d2023", .0, .80)
	var hose := _finish("Satin brake hose", "#323539", .0, .53)
	var grip_rubber := _textured_finish("Crosshatched grip rubber", "#222628", .0, .85, SurfaceDetail.GRIP)
	grip_rubber.set_shader_parameter("grip_center", grips[0].position)
	var stop_switch := _textured_finish("Engine stop switch", "#943b31", .0, .66, SurfaceDetail.STIPPLE)
	var steering := get_parent_node_3d()
	var axis_marker := steering.get_node_or_null("SteeringAxis") as Node3D
	var axis := axis_marker.position.normalized() if axis_marker != null else Vector3.UP
	var bar_shift := Vector3(0, grips[0].position.y - .258, grips[0].position.z + .097)
	var triple_clamps := steering.get_node_or_null("steer_5") as MeshInstance3D
	var controls: Dictionary[Material, SurfaceTool] = {}
	if triple_clamps != null and _remove_original_yoke(triple_clamps, _contact_model):
		_upper_yoke(controls, Transform3D(Basis(Quaternion(Vector3.UP, axis)),
			Vector3(0, .143, -.014) + bar_shift), cast_alloy, graphite, brushed, rubber)
	_refinish_controls(steering, grip_rubber, brushed)
	for index: int in 2:
		var side := signf(grips[index].position.x)
		_bar_riser(controls, side, bar_shift, graphite, brushed, rubber)
		_switchgear(controls, Transform3D(_bar_basis(side), grips[index].position), side,
			graphite, brushed, polymer, rubber, grip_rubber, stop_switch)
		_linkages(controls, side, bar_shift, graphite, brushed, rubber, hose)
	_master_cylinder(controls, bar_shift, cast_alloy, polymer, brushed, rubber)
	_instrument_carrier(controls, bar_shift, graphite, rubber)
	_mount_mesh(self, "BarHardware", controls)
	var tank := steering.get_parent_node_3d().get_node_or_null("Body") as Node3D
	if tank != null:
		_tank_trims(tank, rubber, _contact_model)
	var gauge_rim := _textured_finish("Instrument surround", "#777a73", .86, .38, SurfaceDetail.BEZEL)
	gauge_rim.set_shader_parameter("cap_normal", Vector3.BACK)
	_build_instruments(dial, redline, _finish("Anodized bar clamps", "#323c42", .55, .37),
		gauge_rim, _finish("Instrument housing", "#252d32", .10, .57))

func _refinish_controls(steering: Node3D, rubber: Material, steel: Material) -> void:
	var grip_regions: Array[AABB] = []
	var alloy_regions: Array[AABB] = []
	for grip: Node3D in _grips:
		var side := signf(grip.position.x)
		grip_regions.append(AABB(grip.position - Vector3(.0555, .0186, .030), Vector3(.111, .0371, .060)))
		alloy_regions.append(AABB(Vector3(.273 * side, grip.position.y - .017, grip.position.z - .033),
			Vector3(.160 * side, .033, .110)).abs())
	_refinish_region(steering.get_node_or_null("steer_1") as MeshInstance3D, grip_regions, rubber)
	_refinish_region(steering.get_node_or_null("steer_5") as MeshInstance3D, alloy_regions, steel)
	var grip := _grips[0].position
	var bar := _textured_finish("Brushed steel handlebar", "#717572", .86, .32, SurfaceDetail.HANDLEBAR)
	var bar_center := AABB(Vector3(-.11, grip.y - .037, grip.z - .027), Vector3(.22, .053, .113))
	_refinish_region(steering.get_node_or_null("steer_14") as MeshInstance3D, [bar_center], bar, true)

static func _refinish_region(part: MeshInstance3D, regions: Array[AABB], finish: Material,
		include_connected: bool = false) -> bool:
	if part == null or part.mesh == null or part.mesh.get_surface_count() == 0:
		return false
	var arrays := part.mesh.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var selection := PackedByteArray()
	selection.resize(indices.size())
	for index: int in range(0, indices.size(), 3):
		for region: AABB in regions:
			if region.has_point(points[indices[index]]) and region.has_point(points[indices[index + 1]]) \
					and region.has_point(points[indices[index + 2]]):
				selection[index] = 1
				break
	if include_connected:
		_include_connected_faces(points, indices, selection)
	var retained := PackedInt32Array()
	var selected := PackedInt32Array()
	for index: int in range(0, indices.size(), 3):
		if selection[index] != 0:
			selected.append(indices[index])
			selected.append(indices[index + 1])
			selected.append(indices[index + 2])
		else:
			retained.append(indices[index])
			retained.append(indices[index + 1])
			retained.append(indices[index + 2])
	if selected.is_empty() or retained.is_empty():
		return false
	arrays[Mesh.ARRAY_INDEX] = retained
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, part.get_active_material(0))
	for surface: int in range(1, part.mesh.get_surface_count()):
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, part.mesh.surface_get_arrays(surface))
		mesh.surface_set_material(surface, part.get_active_material(surface))
	if finish != null:
		arrays[Mesh.ARRAY_INDEX] = selected
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(mesh.get_surface_count() - 1, finish)
	part.mesh = mesh
	return true

static func _include_connected_faces(points: PackedVector3Array, indices: PackedInt32Array,
		selection: PackedByteArray) -> void:
	var weld_grid := Vector3.ONE * .00001
	var faces_at: Dictionary[Vector3, Array] = {}
	var pending := PackedInt32Array()
	for index: int in range(0, indices.size(), 3):
		if selection[index] != 0:
			pending.append(index)
		for corner: int in range(index, index + 3):
			var key := points[indices[corner]].snapped(weld_grid)
			var faces: Array = faces_at.get_or_add(key, [])
			faces.append(index)
	var next := 0
	while next < pending.size():
		var index := pending[next]
		next += 1
		for corner: int in range(index, index + 3):
			var key := points[indices[corner]].snapped(weld_grid)
			for face: int in faces_at.get(key, []):
				if selection[face] == 0:
					selection[face] = 1
					pending.append(face)
			faces_at.erase(key)

static func _remove_original_yoke(part: MeshInstance3D, contact_model: bool) -> bool:
	# The GLB batches the yoke, lower casting and lever ends into one mesh.
	# Trim the old upper piece from that batch, leaving the other parts intact.
	if part.mesh == null or part.mesh.get_surface_count() != 1:
		return false
	var arrays := part.mesh.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	if indices.is_empty():
		return false
	var retained := PackedInt32Array()
	var removed := 0
	var bottom := .098 if contact_model else .050
	var top := .186 if contact_model else .122
	for index: int in range(0, indices.size(), 3):
		var first := points[indices[index]].y
		var second := points[indices[index + 1]].y
		var third := points[indices[index + 2]].y
		if minf(first, minf(second, third)) > bottom and maxf(first, maxf(second, third)) < top:
			removed += 1
		else:
			retained.append(indices[index])
			retained.append(indices[index + 1])
			retained.append(indices[index + 2])
	if removed < 30 or removed > 500:
		return false
	arrays[Mesh.ARRAY_INDEX] = retained
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, part.get_active_material(0))
	part.mesh = mesh
	return true

static func _upper_yoke(batches: Dictionary[Material, SurfaceTool], rake: Transform3D,
		alloy: Material, anodized: Material, steel: Material, rubber: Material) -> void:
	var web := PackedVector2Array([
		Vector2(-.099, -.033), Vector2(-.075, -.038), Vector2(-.044, -.026), Vector2(0, -.021),
		Vector2(.044, -.026), Vector2(.075, -.038), Vector2(.099, -.033), Vector2(.105, -.016),
		Vector2(.092, .001), Vector2(.067, .009), Vector2(.043, .024), Vector2(.024, .042),
		Vector2(0, .048), Vector2(-.024, .042), Vector2(-.043, .024), Vector2(-.067, .009),
		Vector2(-.092, .001), Vector2(-.105, -.016),
	])
	var plane := rake * Transform3D(Basis(Vector3.RIGHT, -PI * .5), Vector3.ZERO)
	_beveled_outline(batches, alloy, plane, _smooth_outline(web), .031, .0055)
	for side: float in [-1.0, 1.0]:
		var fork := rake.translated_local(Vector3(side * .105, 0, .019))
		var split := 0.0 if side > 0.0 else PI
		_round_section(batches, alloy, fork, PackedVector2Array([
			Vector2(.0335, -.018), Vector2(.037, -.014), Vector2(.038, -.010),
			Vector2(.038, .0105), Vector2(.0365, .015), Vector2(.0335, .017),
			Vector2(.0275, .017), Vector2(.0265, .014), Vector2(.0265, -.015),
			Vector2(.028, -.018),
		]), 36, split + .041, TAU - .082)
		var crown := fork.translated_local(Vector3.UP * .052)
		_round_section(batches, anodized, crown, PackedVector2Array([
			Vector2(.025, -.009), Vector2(.0285, -.006), Vector2(.029, -.001),
			Vector2(.0275, .003), Vector2(.024, .004), Vector2(0, .004), Vector2(0, -.009),
		]), 32)
		_round_section(batches, steel, crown, PackedVector2Array([
			Vector2(.0215, .0025), Vector2(.022, .0045), Vector2(.021, .0065),
			Vector2(.0175, .0065), Vector2(.017, .0052), Vector2(.017, .0025),
		]), 32)
		_boss(batches, anodized, crown.origin + rake.basis.y * .0065, .0168, .004, rake.basis.y, 12, .91)
		_socket_bolt(batches, steel, rubber, crown.origin + rake.basis.y * .0084, rake.basis.y, .0045, .0017)
		_socket_bolt(batches, steel, rubber, fork * Vector3(side * .031, .003, -.012),
			rake.basis.z * -.98 + rake.basis.y * .199, .0044)
	var stem := rake.translated_local(Vector3(0, .015, -.022))
	_round_section(batches, anodized, stem, PackedVector2Array([
		Vector2(.022, -.004), Vector2(.024, -.001), Vector2(.023, .002),
		Vector2(.020, .005), Vector2(0, .005), Vector2(0, -.004),
	]), 32)
	_socket_bolt(batches, steel, rubber, stem.origin + stem.basis.y * .0045, stem.basis.y, .015, .007)

static func _bar_riser(batches: Dictionary[Material, SurfaceTool], side: float, shift: Vector3,
		anodized: Material, steel: Material, rubber: Material) -> void:
	var at := Vector3(side * .065, .238, -.029) + shift
	var along := Vector3(1, side * .073, -side * .12).normalized()
	var up := (Vector3.UP - along * along.y).normalized()
	var saddle := Transform3D(Basis(up, along, up.cross(along)), at)
	var section := PackedVector2Array([
		Vector2(.0175, -.016), Vector2(.0205, -.013), Vector2(.0215, -.010),
		Vector2(.0215, .010), Vector2(.0205, .013), Vector2(.0175, .016),
		Vector2(.0131, .016), Vector2(.0127, .013), Vector2(.0127, -.013), Vector2(.0131, -.016),
	])
	for start: float in [-PI * .5 + .035, PI * .5 + .035]:
		_round_section(batches, anodized, saddle, section, 18, start, PI - .070)
	var neck := Transform3D(Basis(Vector3.RIGHT, -.17), at + Vector3(0, -.065, .014))
	_round_section(batches, anodized, neck, PackedVector2Array([
		Vector2(.0205, -.020), Vector2(.022, -.016), Vector2(.021, -.009),
		Vector2(.015, .004), Vector2(.0145, .024), Vector2(.017, .041),
		Vector2(.0185, .048), Vector2(0, .048), Vector2(0, -.020),
	]), 24)
	var top_face := Basis(Vector3.RIGHT, -PI * .5)
	for offset: float in [-.020, .020]:
		var ear := at + Vector3(0, .008, offset)
		_rounded_shell(batches, anodized, Transform3D(top_face, ear), Vector3(.031, .019, .018), .008, .0035)
		_socket_bolt(batches, steel, rubber, ear + Vector3.UP * .009, Vector3.UP, .0057)

static func _switchgear(batches: Dictionary[Material, SurfaceTool], bar: Transform3D, side: float,
		anodized: Material, steel: Material, polymer: Material, rubber: Material,
		grip_rubber: Material, stop_switch: Material) -> void:
	var along := bar.basis.x
	var face := bar.basis * Basis(Vector3.RIGHT, deg_to_rad(-105.0))
	var housing := bar * Vector3(-side * .075, .001, .000)
	_rounded_shell(batches, polymer, Transform3D(face, housing),
		Vector3(.040, .044, .039), .010, .005)
	_rounded_shell(batches, rubber, Transform3D(face, housing + face.z * .0135),
		Vector3(.037, .042, .006), .009, .002)
	var lid := housing + face.z * .017
	_rounded_shell(batches, polymer, Transform3D(face, lid), Vector3(.035, .041, .008), .008, .0025)
	var rocker := lid - face.x * side * .004 - face.y * .007 + face.z * .004
	var rocker_finish := stop_switch if side < 0.0 else anodized
	_rounded_shell(batches, rubber, Transform3D(face, rocker), Vector3(.021, .021, .003), .004, .001)
	_rounded_shell(batches, rocker_finish, Transform3D(face * Basis(Vector3.RIGHT, .16), rocker + face.z * .002),
		Vector3(.017, .017, .005), .0036, .0015)
	for ridge: float in [-.004, 0.0, .004]:
		_panel(batches, rocker_finish, Transform3D(face, rocker + face.y * ridge + face.z * (.0044 + ridge * .16)),
			Vector3(.013, .0019, .0013), .0008)
	var button := lid - face.x * side * .004 + face.y * .012 + face.z * .004
	_rounded_shell(batches, rubber, Transform3D(face, button),
		Vector3(.017, .011, .005), .0045, .0015)
	_rounded_shell(batches, anodized, Transform3D(face, button + face.z * .0028),
		Vector3(.013 if side < 0.0 else .017, .007, .004), .003, .001)
	_boss(batches, grip_rubber, bar * Vector3(-side * .053, 0, 0), .0197, .006, along, 28, .96)
	_boss(batches, grip_rubber, bar * Vector3(side * .051, 0, 0), .0185, .008, along, 28, .95)

	var heel := bar * Vector3(-side * .064, .019, .002)
	var stalk := Vector3(side * .27, .95, -.15).normalized()
	_boss(batches, anodized, heel + stalk * .005, .010, .009, stalk, 8, .88)
	_round_section(batches, rubber, Transform3D(Basis(Quaternion(Vector3.UP, stalk)), heel),
		PackedVector2Array([
			Vector2(.0085, .005), Vector2(.0095, .008), Vector2(.0082, .0115),
			Vector2(.0058, .014), Vector2(0, .014), Vector2(0, .005),
		]), 20)
	var pivot := bar * Vector3(-side * .074, .008, .050)
	var perch := bar * Vector3(-side * .074, -.001, .030)
	var perch_basis := bar.basis * Basis(Vector3.RIGHT, -PI * .5)
	_rounded_shell(batches, anodized, Transform3D(perch_basis, perch), Vector3(.021, .060, .015), .009, .0035)
	_boss(batches, anodized, pivot - Vector3.UP * .009, .009, .016, Vector3.UP, 24, .95)
	_socket_bolt(batches, steel, rubber, pivot - Vector3.UP * .001, Vector3.UP, .0046, .0028)

static func _master_cylinder(batches: Dictionary[Material, SurfaceTool], shift: Vector3,
		alloy: Material, polymer: Material, steel: Material, rubber: Material) -> void:
	var face := Basis(Vector3.RIGHT, deg_to_rad(-84.0))
	var reservoir := Vector3(-.2175, .279, -.042) + shift
	var body := Transform3D(face, reservoir)
	_rounded_shell(batches, alloy, body, Vector3(.054, .039, .033), .009, .0045)
	_rounded_shell(batches, rubber, body.translated_local(Vector3(0, 0, .017)), Vector3(.053, .038, .003), .008, .001)
	_rounded_shell(batches, polymer, body.translated_local(Vector3(0, 0, .020)),
		Vector3(.056, .041, .007), .009, .0025)
	for side: float in [-1.0, 1.0]:
		_socket_bolt(batches, steel, rubber, body * Vector3(side * .0185, -.002, .0233), face.z, .0038, .0024)
	var perch := Vector3(-.247, .253, -.042) + shift
	_rounded_shell(batches, alloy, Transform3D(face, perch), Vector3(.044, .026, .017), .009, .003)
	var window := body * Vector3(.010, .018, -.007)
	_boss(batches, rubber, window, .0061, .003, face.y, 24)
	_fluid_window(batches, Transform3D(face, window))

static func _fluid_window(batches: Dictionary[Material, SurfaceTool], frame: Transform3D) -> void:
	var fluid := _finish("Amber brake fluid", "#947442", .04, .27)
	var cover := _finish("Reservoir sight glass", "#b5c4bc", .05, .12)
	cover.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	cover.albedo_color.a = .26
	var axis := frame.basis.y
	_boss(batches, fluid, frame.origin + axis*.0017, .0048, .001, axis, 24)
	_cable(batches, _finish("Fluid meniscus", "#d0b47b", .13, .31),
		[frame*Vector3(-.004,.0024,.001),frame*Vector3(.004,.0024,.001)], .00043)
	_boss(batches, cover, frame.origin + axis*.003, .0051, .0014, axis, 24)

static func _instrument_carrier(batches: Dictionary[Material, SurfaceTool], shift: Vector3,
		anodized: Material, rubber: Material) -> void:
	for side: float in [-1.0, 1.0]:
		var at := Vector3(side * .054, .232, .026) + shift
		var pitch := Basis(Vector3.RIGHT, -.27)
		_rounded_shell(batches, anodized, Transform3D(pitch, at), Vector3(.015, .056, .014), .006, .003)
		_boss(batches, rubber, at + pitch.y * .028, .0105, .009, pitch.y, 24)

static func _linkages(batches: Dictionary[Material, SurfaceTool], side: float, shift: Vector3,
		anodized: Material, steel: Material, rubber: Material, hose: Material) -> void:
	var exit := Vector3(side * .259, .239, -.070) + shift
	var bend := Vector3(side * .208, .223, -.061) + shift
	var boot_axis := exit.direction_to(bend)
	_boot(batches, rubber, exit, boot_axis, .005)
	_cable(batches, rubber, [exit, bend, Vector3(side * .148, .214, -.039) + shift,
		Vector3(side * .109, .211, -.009) + shift, Vector3(side * .091, .193, .026) + shift,
		Vector3(side * .088, .160, .051) + shift], .00375)

	var fitting := (Vector3(.264, .251, -.033) if side > 0.0 else Vector3(-.194, .268, -.028)) + shift
	var slack := Vector3(side * (.202 if side > 0.0 else .161), .242, .005) + shift
	var collar := fitting.direction_to(slack)
	_boss(batches, anodized, fitting + collar * .002, .007, .007, collar, 8, .90)
	_boss(batches, steel, fitting + collar * .007, .0055, .006, collar, 6, .95)
	_boot(batches, rubber, fitting + collar * .012, collar, .0051)
	_cable(batches, hose, [fitting + collar * .009, slack, Vector3(side * .121, .224, .032) + shift,
		Vector3(side * .099, .195, .054) + shift, Vector3(side * .098, .122, .083) + shift,
		Vector3(side * .105, .051, .101) + shift], .0041 if side < 0.0 else .0034)
	var guide := Vector3(side * .105, .176, .017) + shift
	var guide_basis := Basis(Vector3.RIGHT, -.35)
	_round_section(batches, anodized, Transform3D(guide_basis, guide), PackedVector2Array([
		Vector2(.028, -.004), Vector2(.030, -.0025), Vector2(.030, .0025), Vector2(.028, .004),
		Vector2(.026, .004), Vector2(.026, -.004),
	]), 24)
	var anchor := guide + Vector3(-side * .012, -.003, .031)
	_rounded_shell(batches, anodized, Transform3D(guide_basis, anchor), Vector3(.016, .015, .022), .0045, .0025)
	_rounded_shell(batches, rubber, Transform3D(guide_basis, anchor + Vector3(0, -.002, .009)),
		Vector3(.014, .014, .014), .0045, .0025)

static func _boot(batches: Dictionary[Material, SurfaceTool], rubber: Material, at: Vector3,
		axis: Vector3, radius: float) -> void:
	_round_section(batches, rubber, Transform3D(Basis(Quaternion(Vector3.UP, axis)), at),
		PackedVector2Array([
			Vector2(0, -.004), Vector2(radius * 1.24, -.004), Vector2(radius * 1.24, 0),
			Vector2(radius * .98, .002), Vector2(radius * 1.1, .0045), Vector2(radius * .84, .007),
			Vector2(radius * .93, .0095), Vector2(radius * .76, .0125), Vector2(0, .0125),
		]), 16)

static func _tank_trims(parent: Node3D, rubber: Material, contact_model: bool) -> void:
	var trims: Dictionary[Material, SurfaceTool] = {}
	var center := Vector3(0, 1.064, .226) if contact_model else Vector3(0, 1.067, .257)
	var frame := Transform3D(Basis(Vector3.RIGHT, deg_to_rad(15.0) if contact_model else -.035), center)
	var normal := frame.basis.y
	var alloy := _textured_finish("Anodized fuel cap surround", "#494b45", .70, .49, SurfaceDetail.TURNED)
	var turned := _textured_finish("Lathe turned fuel cap", "#a4a197", .80, .41, SurfaceDetail.TURNED)
	var flange := _textured_finish("Machined fuel cap flange", "#828680", .83, .39, SurfaceDetail.TURNED)
	for finish: ShaderMaterial in [alloy, turned, flange]:
		finish.set_shader_parameter("cap_center", center)
		finish.set_shader_parameter("cap_normal", normal)
	# The donor has a separate two-piece filler at this mount. Its garage
	# version stays intact until the riding cockpit installs the new cap.
	for piece: MeshInstance3D in parent.find_children("*", "MeshInstance3D", false, false):
		if str(piece.name) in ["Body · Graphite anodised aluminium", "Body · Satin machined stainless"] \
				and piece.position.distance_squared_to(Vector3(0, 1.06, .12)) < .0001:
			piece.hide()
	var legacy_trim := AABB(Vector3(-.059, .985, .129), Vector3(.118, .088, .134))
	_refinish_region(parent.get_node_or_null("body_5") as MeshInstance3D, [legacy_trim], null)
	_boss(trims, rubber, frame * Vector3(0, -.008, 0), .054, .020, normal, 48)
	_boss(trims, alloy, frame * Vector3(0, .001, 0), .053, .009, normal, 48, .95)
	_boss(trims, flange, frame * Vector3(0, .0062, 0), .0504, .004, normal, 48, .96)
	_boss(trims, rubber, frame * Vector3(0, .0087, 0), .0365, .002, normal, 48)
	_boss(trims, turned, frame * Vector3(0, .012, 0), .0341, .006, normal, 48, .93)
	var face := frame.basis * Basis(Vector3.RIGHT, -PI * .5)
	_panel(trims, alloy, Transform3D(face, frame * Vector3(0, .0150, .005)),
		Vector3(.025, .012, .0018), .0045)
	_panel(trims, rubber, Transform3D(face, frame * Vector3(.001, .01595, .005)),
		Vector3(.017, .0044, .0011), .0017)
	_panel(trims, flange, Transform3D(face, frame * Vector3(0, .0153, -.021)),
		Vector3(.017, .004, .0016), .0015)
	for index: int in 5:
		var angle := TAU * index / 5.0 + PI * .5
		var at := frame * Vector3(cos(angle) * .0427, .0086, sin(angle) * .0427)
		_boss(trims, alloy, at, .0035, .0015, normal, 12)
		_boss(trims, flange, at + normal * .0008, .0026, .0009, normal, 12)
		_boss(trims, rubber, at + normal * .0013, .00135, .0003, normal, 6)
	for side: float in [-1.0, 1.0]:
		var mount := Vector3(side * .105, 1.031, .252)
		_boss(trims, rubber, mount, .021, .009)
		_fastener(trims, flange, rubber, mount + Vector3.UP * .004, .008)
	_mount_mesh(parent, "TankFastenersAndFuelCap", trims)

func add_tank_wear(part: MeshInstance3D, factory: StandardMaterial3D,
		custom: StandardMaterial3D) -> bool:
	if part.mesh.get_surface_count() != 1 or factory.albedo_texture != null or factory.clearcoat_texture != null:
		return false
	var arrays := part.mesh.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var projected_uv := PackedVector2Array()
	for point: Vector3 in points:
		var tank_uv := Vector2(point.x / .38 + .5, (point.z + .10) / .56)
		projected_uv.append(tank_uv if point.z > -.10 else Vector2.ZERO)
	arrays[Mesh.ARRAY_TEX_UV] = projected_uv
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	if _tank_wear_map == null:
		_tank_wear_map = ImageTexture.create_from_image(_make_tank_wear_image())
	for paint: StandardMaterial3D in [factory, custom]:
		paint.clearcoat_enabled = true
		paint.clearcoat_roughness *= 3.0
		paint.clearcoat_texture = _tank_wear_map
		paint.metallic_specular = .40
	mesh.surface_set_material(0, factory)
	part.mesh = mesh
	return true

static func _make_tank_wear_image() -> Image:
	var image := Image.create_empty(TANK_WEAR_SIZE, TANK_WEAR_SIZE, false, Image.FORMAT_RG8)
	var neutral := 1.0 / 3.0
	image.fill(Color(1.0, neutral, 0.0))
	var rng := RandomNumberGenerator.new()
	rng.seed = 650
	for cluster: Vector2 in [Vector2(.31, .51), Vector2(.65, .50), Vector2(.27, .60),
			Vector2(.72, .61), Vector2(.42, .67), Vector2(.61, .68), Vector2(.53, .75)]:
		var slope := rng.randf_range(-1.35, 1.35)
		for stroke: int in rng.randi_range(4, 7):
			var start := cluster * TANK_WEAR_SIZE + Vector2(rng.randf_range(-13, 13), rng.randf_range(-9, 9))
			var direction := Vector2.from_angle(slope + rng.randf_range(-.33, .33))
			var length := rng.randf_range(7.0, 29.0)
			var width := rng.randf_range(.62, 1.45)
			var strength := rng.randf_range(.25, .93)
			var end := start + direction * length
			var low := Vector2i(start.min(end).floor()) - Vector2i(3, 3)
			var high := Vector2i(start.max(end).ceil()) + Vector2i(3, 3)
			for row: int in range(low.y, high.y + 1):
				for column: int in range(low.x, high.x + 1):
					var offset := Vector2(column, row) - start
					var along := offset.dot(direction)
					var across := absf(direction.cross(offset) - .65 * sin(along * .19))
					var taper := smoothstep(-1.0, length * .24, along) * (1.0 - smoothstep(length * .60, length, along))
					var amount := strength * taper * (1.0 - smoothstep(.18, width, across))
					var rough := maxf(image.get_pixel(column, row).g, lerpf(neutral, .95, amount))
					image.set_pixel(column, row, Color(1.0 - (rough - neutral) * .35, rough, 0.0))
	# Broad, faint polishing from clothing on the exposed sides of the tank.
	for row: int in range(64, 440):
		for column: int in range(38, 474):
			var uv := Vector2(column, row) / TANK_WEAR_SIZE
			var outer := absf(uv.x - .5)
			var polish := exp(-pow((outer - .29) / .10, 2) - pow((uv.y - .59) / .24, 2))
			if polish < .04:
				continue
			var texel := image.get_pixel(column, row)
			if texel.g < neutral + .02:
				var cloth := sin(uv.y * 35.0)
				texel.g = lerpf(texel.g, .273, polish * (.60 + .40 * cloth * cloth))
				image.set_pixel(column, row, texel)
	image.generate_mipmaps()
	return image

func _build_instruments(dial: Node3D, redline: float, graphite: Material, rim: Material,
		polymer: Material) -> void:
	_hide_factory_instruments(dial)
	var face := Node3D.new()
	face.name = "InstrumentCluster"
	dial.add_child(face)
	face.position.y = .017
	face.basis = Basis(Vector3.UP, PI) * Basis(Vector3.RIGHT, deg_to_rad(-58.0))
	var mount: Dictionary[Material, SurfaceTool] = {}
	_panel(mount, graphite, Transform3D(Basis.IDENTITY, Vector3(.004, -.016, -.032)),
		Vector3(.154, .046, .013), .013)
	_mount_mesh(face, "InstrumentMount", mount)
	var speedometer := Node3D.new()
	speedometer.name = "RoundSpeedometer"
	speedometer.position.x = -.025
	face.add_child(speedometer)
	_build_speedometer(speedometer, graphite, rim, polymer)
	var auxiliary := Node3D.new()
	auxiliary.name = "GearAndRPM"
	auxiliary.position = Vector3(.068, -.015, -.006)
	face.add_child(auxiliary)
	_build_auxiliary_display(auxiliary, graphite, polymer)
	_instrument_redline = redline
	update_instruments(0.0, 1400.0, "1")

static func _hide_factory_instruments(dial: Node3D) -> void:
	var steering := dial.get_parent_node_3d()
	var bezel := steering.get_node_or_null("Instrument bezel") as Node3D
	if bezel != null:
		bezel.hide()
	var optics := steering.get_node_or_null("Steering · Smoked projector optic") as MeshInstance3D
	if optics != null:
		var screen := optics.transform.affine_inverse() * dial.position
		_refinish_region(optics, [AABB(screen - Vector3(.058, .020, .032), Vector3(.116, .027, .064))], null)

func _build_speedometer(dial: Node3D, graphite: Material, rim: Material, polymer: Material) -> void:
	var assembly: Dictionary[Material, SurfaceTool] = {}
	var axial := Transform3D(Basis(Vector3.RIGHT, PI * .5), Vector3.ZERO)
	_round_section(assembly, polymer, axial, PackedVector2Array([
		Vector2(0, -.039), Vector2(.052, -.039), Vector2(.064, -.034), Vector2(.069, -.026),
		Vector2(.070, .003), Vector2(.068, .005), Vector2(0, .005),
	]), 80)
	_round_section(assembly, rim, axial, PackedVector2Array([
		Vector2(.065, -.005), Vector2(.070, -.005), Vector2(.073, -.001), Vector2(.074, .0135),
		Vector2(.073, .018), Vector2(.069, .021), Vector2(.064, .0215), Vector2(.0625, .0195),
		Vector2(.065, .014),
	]), 80)
	_round_section(assembly, graphite, axial, PackedVector2Array([
		Vector2(.0615, .005), Vector2(.068, .005), Vector2(.068, .014),
		Vector2(.064, .0192), Vector2(.0618, .0175),
	]), 80)
	var enamel := _finish("Matte black dial enamel", "#171a1b", .02, .84)
	_boss(assembly, enamel, Vector3(0, 0, .009), .0625, .0026, Vector3.BACK, 80)
	var backlight := _instrument_finish("Instrument backlight", "#211f1a", "#806747", .20)
	_round_section(assembly, backlight, axial, PackedVector2Array([
		Vector2(.0610, .0104), Vector2(.0624, .0104), Vector2(.0624, .0113), Vector2(.0610, .0113),
	]), 80)
	var lumed_ink := _instrument_finish("Luminous ivory indices", "#ded5bd", "#d5ba86", .19)
	for speed: int in range(0, SPEEDOMETER_MAX_KPH + 1, 5):
		var angle := _speedometer_angle(speed)
		var major := speed % 20 == 0
		var half := speed % 10 == 0
		var length := .0058 if major else (.0043 if half else .0028)
		var mark := Vector2.from_angle(angle) * (.060 - length * .5)
		_stamp(assembly, lumed_ink, Vector3(mark.x, mark.y, .0107),
			Vector3(length, .0016 if major else .00085, .00055), Basis(Vector3.BACK, angle))
		if major:
			var location := Vector2.from_angle(angle) * .0445
			var number := _instrument_label(dial, str(speed), Vector3(location.x, location.y, .0109), .0103, GAUGE_INK)
			number.scale = Vector3(.89, .91, 1.0)
	_instrument_label(dial, "km/h", Vector3(0, -.031, .0109), .0095, GAUGE_INK)
	_socket_bolt(assembly, graphite, polymer, Vector3(-.018, -.043, .0103), Vector3.BACK, .0021, .0010)
	_socket_bolt(assembly, graphite, polymer, Vector3(.018, -.043, .0103), Vector3.BACK, .0021, .0010)
	_boss(assembly, graphite, Vector3(0, 0, .0145), .0081, .0080, Vector3.BACK, 32, .89)
	_boss(assembly, rim, Vector3(0, 0, .0187), .0031, .0011, Vector3.BACK, 24)
	_mount_mesh(dial, "SpeedometerHousing", assembly)

	_speed_needle = Node3D.new()
	_speed_needle.name = "SpeedNeedle"
	_speed_needle.position.z = .015
	_speed_needle.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_ON
	_speed_needle.rotation.z = _speedometer_angle(0.0)
	dial.add_child(_speed_needle)
	var pointer: Dictionary[Material, SurfaceTool] = {}
	var paint := _instrument_finish("Vermilion needle enamel", "#e45736", "#d94325", .23)
	_beveled_outline(pointer, paint, Transform3D.IDENTITY, PackedVector2Array([
		Vector2(-.016, -.0026), Vector2(-.010, -.0037), Vector2(.010, -.0031),
		Vector2(.034, -.0017), Vector2(.056, -.0006), Vector2(.0575, 0),
		Vector2(.056, .0006), Vector2(.034, .0017), Vector2(.010, .0031),
		Vector2(-.010, .0037), Vector2(-.016, .0026),
	]), .0021, .00038)
	_mount_mesh(_speed_needle, "Pointer", pointer, false)

	var transparent := ShaderMaterial.new()
	transparent.shader = SPEEDOMETER_GLASS
	transparent.render_priority = 1
	var lens: Dictionary[Material, SurfaceTool] = {}
	_round_section(lens, transparent, axial, PackedVector2Array([
		Vector2(0, .0189), Vector2(.0628, .0189), Vector2(.0628, .0203),
		Vector2(.056, .0211), Vector2(.043, .0222), Vector2(.025, .0232), Vector2(0, .0238),
	]), 80)
	_mount_mesh(dial, "DishedGlass", lens, false)

func _build_auxiliary_display(display: Node3D, graphite: Material, polymer: Material) -> void:
	var panel: Dictionary[Material, SurfaceTool] = {}
	_panel(panel, polymer, Transform3D(Basis.IDENTITY, Vector3(0, 0, -.009)),
		Vector3(.061, .080, .035), .012)
	_panel(panel, graphite, Transform3D(Basis.IDENTITY, Vector3(.001, .007, .009)),
		Vector3(.054, .063, .005), .007)
	var lcd := _instrument_finish("Smoked olive LCD", "#304035", "#3d503c", .23)
	lcd.clearcoat_enabled = true
	lcd.clearcoat = .25
	lcd.clearcoat_roughness = .27
	_panel(panel, lcd, Transform3D(Basis.IDENTITY, Vector3(.001, .007, .0113)),
		Vector3(.046, .058, .003), .005)
	_stamp(panel, graphite, Vector3(.001, .0035, .013), Vector3(.037, .0007, .0004), Basis.IDENTITY)
	gear_readout = _instrument_label(display, "", Vector3(.001, .018, .0136), .0195, DISPLAY_INK)
	gear_readout.name = "GearReadout"
	_rpm_readout = _instrument_label(display, "", Vector3(.001, -.0065, .0136), .0115, DISPLAY_INK)
	_rpm_readout.name = "RPMReadout"
	_instrument_label(display, "GEAR", Vector3(.001, .032, .0136), .0056, DISPLAY_LEGEND)
	_instrument_label(display, "RPM", Vector3(.001, -.019, .0136), .0058, DISPLAY_LEGEND)
	_neutral_lamp = _instrument_finish("Neutral telltale", "#3d594b", "#88bd8f", 0.0)
	_redline_lamp = _instrument_finish("Redline telltale", "#635245", "#ef9961", 0.0)
	for index: int in 2:
		var point := Vector3(-.010 + index * .020, -.030, .009)
		_boss(panel, graphite, point, .0050, .0030, Vector3.BACK, 28)
		_boss(panel, _neutral_lamp if index == 0 else _redline_lamp,
			point + Vector3.BACK * .0018, .0035, .0015, Vector3.BACK, 24, .90)
	_mount_mesh(display, "AuxiliaryHousing", panel)

static func _speedometer_angle(speed_kph: float) -> float:
	return SPEEDOMETER_ZERO - SPEEDOMETER_SWEEP * clampf(speed_kph / SPEEDOMETER_MAX_KPH, 0.0, 1.0)

static func _instrument_finish(finish_name: String, tint: String, glow: String,
		energy: float) -> StandardMaterial3D:
	var finish := _finish(finish_name, tint, .0, .58)
	finish.emission_enabled = true
	finish.emission = Color(glow)
	finish.emission_energy_multiplier = energy
	return finish

func update_instruments(speed_mps: float, rpm: float, gear: String) -> void:
	_speed_needle.rotation.z = _speedometer_angle(absf(speed_mps) * 3.6)
	if gear_readout.text != gear:
		gear_readout.text = gear
		gear_readout.modulate = Color("#a5cba2") if gear == "N" else (
			Color("#d9ae82") if gear == "R" else DISPLAY_INK)
		_neutral_lamp.emission_energy_multiplier = .27 if gear == "N" else 0.0
	var rpm_text := str(roundi(maxf(rpm, 0.0) / 10.0) * 10)
	if _rpm_readout.text != rpm_text:
		_rpm_readout.text = rpm_text
	var warning := .36 if rpm >= _instrument_redline else 0.0
	if not is_equal_approx(_redline_lamp.emission_energy_multiplier, warning):
		_redline_lamp.emission_energy_multiplier = warning

## Shared rider mesh. Each bike mounts these independently at its own grips.
static func glove_mesh(index: int) -> ArrayMesh:
	if _glove_meshes.is_empty():
		_build_glove_meshes()
	return _glove_meshes[index]

static func control_finger_mesh(hand: int, finger: int) -> ArrayMesh:
	if _glove_meshes.is_empty():
		_build_glove_meshes()
	return _finger_meshes[hand][finger]

static func control_finger_pivot(hand: int, finger: int) -> Vector3:
	var side := 1.0 if hand == 0 else -1.0
	return Vector3(side * (-.032 + finger * .021), .036, -.008)

static func _build_glove_meshes() -> void:
	var leather := _finish("Graphite glove leather", "#292723", .0, .64)
	var palms := _finish("Reinforced palm leather", "#23221f", .0, .74)
	var armor := _finish("Padded knuckle leather", "#33302a", .0, .57)
	var stitching := _finish("Charcoal glove thread", "#4b463e", .0, .88)
	var binding := _finish("Glove cuff binding", "#201f1e", .0, .84)
	var grain := FastNoiseLite.new()
	grain.frequency = .36
	grain.fractal_octaves = 2
	var grain_map := NoiseTexture2D.new()
	grain_map.width = 256
	grain_map.height = 256
	grain_map.noise = grain
	grain_map.seamless = true
	grain_map.as_normal_map = true
	grain_map.bump_strength = .44
	for finish: StandardMaterial3D in [leather, palms, armor]:
		finish.normal_enabled = true
		finish.normal_texture = grain_map
		finish.normal_scale = .57
	for index: int in 2:
		var side := 1.0 if index == 0 else -1.0
		var hand: Dictionary[Material, SurfaceTool] = {}
		var movable: Array[ArrayMesh] = []
		_sweep(hand, leather, PackedVector3Array([
			Vector3(0, .014, -.092), Vector3(0, .014, -.082), Vector3(0, .015, -.073),
			Vector3(0, .016, -.064), Vector3(-side * .001, .020, -.054),
			Vector3(-side * .003, .024, -.044), Vector3(-side * .003, .026, -.033),
			Vector3(-side * .002, .029, -.021), Vector3(0, .032, -.010),
			Vector3(side * .001, .035, .001), Vector3(side * .002, .033, .011),
			Vector3(side * .002, .028, .019),
		]), PackedFloat32Array([.018, .026, .030, .034, .037, .040, .043, .045, .043, .040, .036, .018]),
			PackedFloat32Array([.014, .020, .023, .025, .023, .021, .021, .020, .017, .013, .011, .005]),
			Vector3.RIGHT, 32)
		# The rib-knit sleeve tucks inside this band through wrist flex and steering lock.
		_sweep(hand, binding, PackedVector3Array([
			Vector3(0, .013, -.095), Vector3(0, .013, -.092), Vector3(0, .014, -.087),
			Vector3(0, .015, -.077), Vector3(0, .016, -.067), Vector3(0, .018, -.058),
		]), PackedFloat32Array([.0355, .038, .0385, .037, .036, .0355]),
			PackedFloat32Array([.028, .030, .0305, .029, .0275, .026]),
			Vector3.RIGHT, 28)
		_sweep(hand, leather, PackedVector3Array([
			Vector3(side * .017, .035, -.064), Vector3(side * .017, .038, -.060),
			Vector3(side * .016, .040, -.055), Vector3(side * .015, .039, -.051),
		]), PackedFloat32Array([.003, .010, .012, .006]), PackedFloat32Array([.001, .003, .003, .001]),
			Vector3.RIGHT, 12)
		_sweep(hand, armor, PackedVector3Array([
			Vector3(-side * .040, .036, -.016), Vector3(-side * .029, .043, -.014),
			Vector3(-side * .019, .047, -.014), Vector3(-side * .007, .0465, -.015),
			Vector3(side * .008, .048, -.016), Vector3(side * .022, .0455, -.018),
			Vector3(side * .031, .041, -.020), Vector3(side * .040, .035, -.022),
		]), PackedFloat32Array([.002, .009, .010, .008, .010, .009, .007, .001]),
			PackedFloat32Array([.0007, .0037, .0043, .0032, .0042, .0038, .0027, .0007]),
			Vector3.BACK, 14)
		for finger: int in 4:
			var knuckle := control_finger_pivot(index, finger)
			var pivot := knuckle if finger < 2 else Vector3.ZERO
			var batch: Dictionary[Material, SurfaceTool] = {}
			if finger >= 2:
				batch = hand
			var width := .0105 - finger * .00062
			var arc := 2.69 - finger * .060
			var points := PackedVector3Array()
			var widths := PackedFloat32Array()
			var depths := PackedFloat32Array()
			for joint: int in 12:
				var travel := joint / 11.0
				var angle := lerpf(-.33, arc, travel)
				var radius := lerpf(.0358, .0274, travel) + .0024 * sin(travel * PI)
				var across := knuckle.x * (1.0 - travel * .13) - side * travel * .002
				points.append(Vector3(across, cos(angle) * radius, sin(angle) * radius) - pivot)
				var taper := maxf(.06, smoothstep(0.0, .18, travel) * (1.0 - smoothstep(.79, 1.0, travel)))
				var crease := .94 + .06 * cos(TAU * travel * 3.0)
				widths.append(width * taper * crease)
				depths.append(width * .91 * taper * crease)
			_sweep(batch, palms, points, widths, depths, Vector3.RIGHT, 12)
			if finger < 2:
				movable.append(_bake(batch))
		_sweep(hand, leather, PackedVector3Array([
			Vector3(-side * .023, .021, -.048), Vector3(-side * .035, .010, -.043),
			Vector3(-side * .044, -.004, -.034), Vector3(-side * .046, -.016, -.024),
			Vector3(-side * .041, -.024, -.017), Vector3(-side * .033, -.027, -.012),
			Vector3(-side * .027, -.025, -.011),
		]), PackedFloat32Array([.005, .013, .0125, .011, .0095, .0073, .0006]),
			PackedFloat32Array([.005, .011, .011, .009, .008, .006, .0006]), Vector3.RIGHT, 14)
		for stitch: int in 15:
			var angle := lerpf(.25, PI - .25, stitch / 14.0)
			var cross := cos(angle)
			var along := sin(angle)
			var panel_y := .029 - .006 * along + .020 * sqrt(1.0 - pow(cross * .89, 2.0))
			_stamp(hand, stitching, Vector3(cross * .038 - side * .002, panel_y, -.024 - .021 * along),
				Vector3(.0023, .0008, .0008), Basis(Vector3.UP, -.53 * cross))
		_glove_meshes.append(_bake(hand))
		_finger_meshes.append(movable)

static func _bar_basis(side: float) -> Basis:
	return Basis(Vector3.UP, side * .23)

static func _finish(name_on_part: String, tint: String, metallic: float, roughness: float) -> StandardMaterial3D:
	var finish := StandardMaterial3D.new()
	finish.resource_name = name_on_part
	finish.albedo_color = Color(tint)
	finish.metallic = metallic
	finish.roughness = roughness
	return finish

static func _textured_finish(name_on_part: String, tint: String, metallic: float, roughness: float,
		detail: SurfaceDetail) -> ShaderMaterial:
	var finish := ShaderMaterial.new()
	finish.resource_name = name_on_part
	finish.shader = HARDWARE_FINISH
	finish.set_shader_parameter("tint", Color(tint))
	finish.set_shader_parameter("metal", metallic)
	finish.set_shader_parameter("base_roughness", roughness)
	finish.set_shader_parameter("finish_kind", detail)
	return finish

static func _instrument_label(parent: Node3D, text: String, at: Vector3, size: float, ink: Color) -> Label3D:
	var label := Label3D.new()
	label.text = text
	label.font_size = 72
	label.pixel_size = size / 72.0
	label.outline_size = 0
	label.modulate = ink
	label.position = at
	label.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	label.alpha_cut = Label3D.ALPHA_CUT_DISCARD
	label.alpha_scissor_threshold = .42
	parent.add_child(label)
	return label

static func _batch(batches: Dictionary[Material, SurfaceTool], finish: Material) -> SurfaceTool:
	if not batches.has(finish):
		var surface := SurfaceTool.new()
		surface.begin(Mesh.PRIMITIVE_TRIANGLES)
		surface.set_material(finish)
		batches[finish] = surface
	return batches[finish]

static func _mount_mesh(parent: Node3D, part_name: String, batches: Dictionary[Material, SurfaceTool],
		shadows: bool = true) -> void:
	var part := MeshInstance3D.new()
	part.name = part_name
	part.mesh = _bake(batches)
	if not shadows:
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(part)

static func _bake(batches: Dictionary[Material, SurfaceTool]) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	for finish: Material in batches:
		var surface := batches[finish]
		if finish is BaseMaterial3D and finish.normal_enabled:
			surface.generate_tangents()
		surface.index()
		surface.commit(mesh)
	return mesh

static func _form(surface: SurfaceTool, primitive: PrimitiveMesh, frame: Transform3D) -> void:
	var arrays := primitive.surface_get_arrays(0)
	var positions: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var normal_frame := frame.basis.inverse().transposed()
	for index: int in indices:
		_vertex(surface, frame * positions[index], (normal_frame * normals[index]).normalized(), uvs[index])

static func _stamp(batches: Dictionary[Material, SurfaceTool], finish: Material, at: Vector3,
		size: Vector3, orientation: Basis) -> void:
	var form := BoxMesh.new()
	form.size = size
	_form(_batch(batches, finish), form, Transform3D(orientation, at))

static func _oval(batches: Dictionary[Material, SurfaceTool], finish: Material, at: Vector3,
		size: Vector3, orientation: Basis) -> void:
	var form := SphereMesh.new()
	form.radial_segments = 16
	form.rings = 8
	form.radius = .5
	form.height = 1.0
	_form(_batch(batches, finish), form, Transform3D(orientation.scaled_local(size), at))

static func _boss(batches: Dictionary[Material, SurfaceTool], finish: Material, at: Vector3,
		radius: float, length: float, axis: Vector3 = Vector3.UP, sides: int = 20, taper: float = 1.0) -> void:
	var form := CylinderMesh.new()
	form.top_radius = radius * taper
	form.bottom_radius = radius
	form.height = length
	form.radial_segments = sides
	form.rings = 0
	var basis := Basis(Quaternion(Vector3.UP, axis))
	_form(_batch(batches, finish), form, Transform3D(basis, at))

static func _fastener(batches: Dictionary[Material, SurfaceTool], metal: Material, socket: Material,
		at: Vector3, radius: float) -> void:
	_boss(batches, metal, at, radius, .0038)
	_boss(batches, socket, at + Vector3.UP * .002, radius * .46, .0004, Vector3.UP, 6)

static func _socket_bolt(batches: Dictionary[Material, SurfaceTool], steel: Material, recess: Material,
		at: Vector3, axis: Vector3, radius: float, height: float = .0033) -> void:
	var normal := axis.normalized()
	var frame := Transform3D(Basis(Quaternion(Vector3.UP, normal)), at)
	_round_section(batches, steel, frame, PackedVector2Array([
		Vector2(0, -.0007), Vector2(radius * .95, -.0007), Vector2(radius, 0),
		Vector2(radius, height * .63), Vector2(radius * .90, height),
		Vector2(radius * .50, height), Vector2(radius * .47, height * .83),
		Vector2(radius * .47, height * .26), Vector2(0, height * .26),
	]), 24, 0.0, TAU, 5)
	_boss(batches, recess, at + normal * height * .29, radius * .47, height * .08, normal, 6)

static func _round_section(batches: Dictionary[Material, SurfaceTool], finish: Material, frame: Transform3D,
		section: PackedVector2Array, sides: int, start: float = 0.0, sweep: float = TAU,
		hex_socket: int = -1) -> void:
	var surface := _batch(batches, finish)
	var rings: Array[PackedVector3Array] = []
	for ring: int in section.size():
		var points := PackedVector3Array()
		for step_index: int in range(sides + 1):
			var angle := start + sweep * step_index / sides
			var radius := section[ring].x
			if hex_socket >= 0 and ring >= hex_socket:
				var sector := fposmod(angle, TAU / 6.0) - PI / 6.0
				radius *= cos(PI / 6.0) / cos(sector)
			points.append(Vector3(cos(angle) * radius, section[ring].y, sin(angle) * radius))
		rings.append(points)
	for ring: int in section.size():
		var next_ring := (ring + 1) % section.size()
		var step := section[next_ring] - section[ring]
		var face_normal := Vector2(step.y, -step.x).normalized()
		if is_zero_approx(section[ring].x + section[next_ring].x):
			continue
		for segment: int in sides:
			var first := start + sweep * segment / sides
			var second := start + sweep * (segment + 1) / sides
			var left := frame.basis * Vector3(cos(first) * face_normal.x, face_normal.y, sin(first) * face_normal.x)
			var right := frame.basis * Vector3(cos(second) * face_normal.x, face_normal.y, sin(second) * face_normal.x)
			var low := rings[ring]
			var high := rings[next_ring]
			if section[ring].x > 0.0:
				_vertex(surface, frame * low[segment], left, Vector2.ZERO)
				_vertex(surface, frame * low[segment + 1], right, Vector2.ZERO)
				_vertex(surface, frame * high[segment + 1], right, Vector2.ZERO)
			if section[next_ring].x > 0.0:
				_vertex(surface, frame * low[segment], left, Vector2.ZERO)
				_vertex(surface, frame * high[segment + 1], right, Vector2.ZERO)
				_vertex(surface, frame * high[segment], left, Vector2.ZERO)
	if sweep < TAU - .001:
		var ends := Geometry2D.triangulate_polygon(section)
		for index: int in range(0, ends.size(), 3):
			var first := ends[index]
			var second := ends[index + 1]
			var third := ends[index + 2]
			_face(surface, frame, rings[first][0], rings[second][0], rings[third][0])
			_face(surface, frame, rings[first][sides], rings[third][sides], rings[second][sides])

static func _smooth_outline(corners: PackedVector2Array) -> PackedVector2Array:
	var outline := PackedVector2Array()
	var count := corners.size()
	for index: int in count:
		var previous := corners[(index + count - 1) % count]
		var current := corners[index]
		var next := corners[(index + 1) % count]
		var following := corners[(index + 2) % count]
		for segment: int in 4:
			outline.append(current.cubic_interpolate(next, previous, following, segment / 4.0))
	return outline

static func _rounded_shell(batches: Dictionary[Material, SurfaceTool], finish: Material, frame: Transform3D,
		size: Vector3, radius: float, bevel: float) -> void:
	var outline := PackedVector2Array()
	var half := Vector2(size.x, size.y) * .5
	for corner: int in 4:
		var angle := corner * PI * .5
		var center := (half - Vector2.ONE * radius) * Vector2.from_angle(angle + PI * .25).sign()
		for step_index: int in 6:
			outline.append(center + Vector2.from_angle(angle + step_index * PI / 10.0) * radius)
	_beveled_outline(batches, finish, frame, outline, size.z, bevel)

static func _beveled_outline(batches: Dictionary[Material, SurfaceTool], finish: Material,
		frame: Transform3D, outline: PackedVector2Array, depth: float, bevel: float) -> void:
	var surface := _batch(batches, finish)
	var half := depth * .5
	var profile := PackedVector2Array([
		Vector2(bevel, -half), Vector2(bevel * .27, -half + bevel * .27),
		Vector2(0, -half + bevel), Vector2(0, half - bevel),
		Vector2(bevel * .27, half - bevel * .27), Vector2(bevel, half),
	])
	var finish_mask := PackedVector2Array([
		Vector2.ZERO, Vector2(0, .34), Vector2(0, .85),
		Vector2(.20, .10), Vector2(.90, 0), Vector2.ZERO,
	])
	var outward := PackedVector2Array()
	var inset := PackedVector2Array()
	var count := outline.size()
	for index: int in count:
		var incoming := outline[index] - outline[(index + count - 1) % count]
		var outgoing := outline[(index + 1) % count] - outline[index]
		var tangent := (incoming.normalized() + outgoing.normalized()).normalized()
		var normal := Vector2(tangent.y, -tangent.x)
		outward.append(normal)
		inset.append(outline[index] - normal * bevel)
	for layer: int in profile.size() - 1:
		var step := (profile[layer + 1] - profile[layer]).normalized()
		for index: int in count:
			var next := (index + 1) % count
			for corner: Vector2i in [Vector2i(index, layer), Vector2i(index, layer + 1), Vector2i(next, layer + 1),
					Vector2i(index, layer), Vector2i(next, layer + 1), Vector2i(next, layer)]:
				var edge := outward[corner.x]
				var rim := profile[corner.y]
				var point := outline[corner.x] - edge * rim.x
				var normal := frame.basis * Vector3(edge.x * step.y, edge.y * step.y, step.x)
				_vertex(surface, frame * Vector3(point.x, point.y, rim.y), normal, point, finish_mask[corner.y])
	var caps := Geometry2D.triangulate_polygon(inset)
	for index: int in range(0, caps.size(), 3):
		var first := inset[caps[index]]
		var second := inset[caps[index + 1]]
		var third := inset[caps[index + 2]]
		_face(surface, frame, Vector3(first.x, first.y, half), Vector3(third.x, third.y, half),
			Vector3(second.x, second.y, half))
		_face(surface, frame, Vector3(first.x, first.y, -half), Vector3(second.x, second.y, -half),
			Vector3(third.x, third.y, -half))

static func _panel(batches: Dictionary[Material, SurfaceTool], finish: Material, frame: Transform3D,
		size: Vector3, radius: float) -> void:
	var surface := _batch(batches, finish)
	var half := Vector2(size.x, size.y) * .5
	var depth := size.z * .5
	var bevel := minf(size.z * .35, .0025)
	var rim := PackedVector2Array()
	var rim_normals := PackedVector2Array()
	for corner: int in 4:
		var angle := float(corner) * PI * .5
		var pivot := (half - Vector2.ONE * radius) * Vector2.from_angle(angle + PI * .25).sign()
		for step_index: int in 5:
			var outward := Vector2.from_angle(angle + step_index * PI * .125)
			rim.append(pivot + outward * radius)
			rim_normals.append(outward)
	for index: int in rim.size():
		var next := (index + 1) % rim.size()
		var edge := rim[index]
		var edge_next := rim[next]
		var inner := edge - rim_normals[index] * bevel
		var inner_next := edge_next - rim_normals[next] * bevel
		var front := Vector3(inner.x, inner.y, depth)
		var front_next := Vector3(inner_next.x, inner_next.y, depth)
		var shoulder := Vector3(edge.x, edge.y, depth - bevel)
		var shoulder_next := Vector3(edge_next.x, edge_next.y, depth - bevel)
		var back := Vector3(edge.x, edge.y, -depth)
		var back_next := Vector3(edge_next.x, edge_next.y, -depth)
		_face(surface, frame, Vector3(0, 0, depth), front_next, front)
		_face(surface, frame, front, front_next, shoulder_next)
		_face(surface, frame, front, shoulder_next, shoulder)
		_face(surface, frame, shoulder, shoulder_next, back_next)
		_face(surface, frame, shoulder, back_next, back)
		_face(surface, frame, Vector3(0, 0, -depth), back, back_next)

static func _face(surface: SurfaceTool, frame: Transform3D, first: Vector3, second: Vector3,
		third: Vector3) -> void:
	var normal := frame.basis * (third - first).cross(second - first).normalized()
	for point: Vector3 in [first, second, third]:
		_vertex(surface, frame * point, normal, Vector2(point.x, point.y))

static func _cable(batches: Dictionary[Material, SurfaceTool], finish: Material,
		path: Array[Vector3], radius: float) -> void:
	var curve := Curve3D.new()
	curve.bake_interval = .009
	for index: int in path.size():
		var tangent := (path[mini(index + 1, path.size() - 1)] - path[maxi(0, index - 1)]) * .19
		curve.add_point(path[index], -tangent, tangent)
	var points := curve.get_baked_points()
	var widths := PackedFloat32Array()
	widths.resize(points.size())
	widths.fill(radius)
	_sweep(batches, finish, points, widths, widths, Vector3.UP)

static func _sweep(batches: Dictionary[Material, SurfaceTool], finish: Material, path: PackedVector3Array,
		widths: PackedFloat32Array, heights: PackedFloat32Array, across: Vector3, sides: int = 10) -> void:
	var surface := _batch(batches, finish)
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var travel := PackedFloat32Array([0.0])
	for index: int in path.size():
		if index > 0:
			travel.append(travel[index - 1] + path[index - 1].distance_to(path[index]))
		var tangent := (path[mini(index + 1, path.size() - 1)] - path[maxi(0, index - 1)]).normalized()
		var orthogonal := tangent.cross(across).normalized()
		if orthogonal.is_zero_approx():
			orthogonal = tangent.cross(Vector3.RIGHT).normalized()
		var lateral := orthogonal.cross(tangent)
		for ring: int in range(sides + 1):
			var angle := TAU * ring / sides
			var width_axis := lateral * cos(angle)
			var height_axis := orthogonal * sin(angle)
			vertices.append(path[index] + width_axis * widths[index] + height_axis * heights[index])
			normals.append((width_axis + height_axis).normalized())
	for segment: int in path.size() - 1:
		var length := travel[-1]
		for ring: int in sides:
			var inner := segment * (sides + 1) + ring
			var outer := inner + sides + 1
			for vertex: int in [inner, outer, inner + 1, inner + 1, outer, outer + 1]:
				var height := travel[segment if vertex < outer else segment + 1] / length
				_vertex(surface, vertices[vertex], normals[vertex],
					Vector2(float(vertex % (sides + 1)) / sides, height))

static func _vertex(surface: SurfaceTool, point: Vector3, normal: Vector3, uv: Vector2,
		finish_mask: Vector2 = Vector2.ZERO) -> void:
	surface.set_normal(normal)
	surface.set_uv(uv)
	surface.set_color(Color(1.0 - finish_mask.x, 1.0 - finish_mask.y, 1.0))
	surface.add_vertex(point)
