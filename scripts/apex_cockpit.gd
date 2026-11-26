extends RefCounted

const Cockpit = preload("res://scripts/street_650_cockpit.gd")
const BikeMaterials = preload("res://scripts/bike_materials.gd")

static func mount(steering: Node3D, dial: Node3D, grips: Array[Node3D]) -> void:
	var clamps := steering.get_node_or_null("steer_6") as MeshInstance3D
	var fork := steering.get_node_or_null("steer_13") as MeshInstance3D
	if clamps == null or fork == null or grips[0] == null or grips[1] == null:
		return
	_tone_surface(clamps, Color("#757f86"), .61, .50)
	_tone_surface(fork, Color("#82745d"), .68, .43)
	var graphite := BikeMaterials.hardware("Blackened clip-on hardware", Color("#303536"), .60, .50,
		Cockpit.SurfaceDetail.BRUSHED)
	var polymer := BikeMaterials.hardware("Molded switch housings and hoses", Color("#222729"), .0, .73,
		Cockpit.SurfaceDetail.STIPPLE)
	var batches: Dictionary[Material, SurfaceTool] = {}
	var cap_axis := Vector3(0, .91708, -.39869).normalized()
	var machined := BikeMaterials.hardware("Machined fork adjusters", Color("#a6a49c"), .81, .32,
		Cockpit.SurfaceDetail.BRUSHED)
	var stem := Vector3(0, .202, -.007)
	Cockpit._boss(batches, machined, stem, .026, .006, cap_axis)
	Cockpit._boss(batches, graphite, stem + cap_axis * .007, .021, .010, cap_axis, 6)
	Cockpit._socket_bolt(batches, machined, polymer, stem + cap_axis * .013, cap_axis, .013)
	var switch_face := Basis(Vector3.RIGHT, -PI * .47)
	for grip: Node3D in grips:
		var side := signf(grip.position.x)
		var cap := Vector3(side * .105, .22147, -.00223) + cap_axis * .001
		Cockpit._boss(batches, machined, cap, .0225, .006, cap_axis, 12)
		Cockpit._boss(batches, graphite, cap + cap_axis * .005, .016, .008, cap_axis, 6)
		Cockpit._socket_bolt(batches, machined, polymer, cap + cap_axis * .009, cap_axis, .0105)
		var perch := grip.position - Vector3(side * .057, -.004, -.008)
		if grip == grips[1]:
			var cup := Transform3D(switch_face,perch+Vector3(-side*.028,.036,.018))
			Cockpit._rounded_shell(batches,graphite,cup,Vector3(.043,.036,.033),.009,.004)
			Cockpit._rounded_shell(batches,polymer,cup.translated_local(Vector3(0,0,.017)),
				Vector3(.046,.039,.005),.008,.002)
			Cockpit._fluid_window(batches,cup.translated_local(Vector3(.004,.018,0)))
		Cockpit._boss(batches, graphite, perch, .025, .026, Vector3.RIGHT, 16)
		var control := perch + Vector3(0, .018, .004)
		Cockpit._rounded_shell(batches, polymer, Transform3D(switch_face, control),
			Vector3(.034, .049, .023), .008, .004)
		Cockpit._stamp(batches, graphite, control + Vector3(0, .014, -.007),
			Vector3(.016, .006, .014), Basis.IDENTITY)
		var start := control + Vector3(0, -.006, .024)
		var bend := start + Vector3(side * .004, .010, .052)
		Cockpit._boss(batches, graphite, start, .0068, .012, (bend - start).normalized(), 10)
		Cockpit._cable(batches, polymer, [start, bend, Vector3(side * .115, .137, .121),
			Vector3(side * .062, .081, .116), Vector3(side * .054, .042, .094)], .0047)
	Cockpit._mount_mesh(steering, "ClipOnHardware", batches)
	if dial != null:
		var carrier: Dictionary[Material, SurfaceTool] = {}
		for side: float in [-1.0, 1.0]:
			var mount_at := dial.position + Vector3(side * .045, -.051, .002)
			Cockpit._stamp(carrier, polymer, mount_at, Vector3(.018, .072, .022),
				Basis(Vector3.RIGHT, .23))
		Cockpit._mount_mesh(dial.get_parent_node_3d(), "InstrumentCarrier", carrier)

static func _tone_surface(piece: MeshInstance3D, tint: Color, metal: float, roughness: float) -> void:
	var source := piece.get_active_material(0) as StandardMaterial3D
	if source == null:
		return
	var finish := BikeMaterials.hardware(source.resource_name, source.albedo_color.lerp(tint, .72),
		metal, roughness, Cockpit.SurfaceDetail.BRUSHED)
	piece.set_surface_override_material(0, finish)
