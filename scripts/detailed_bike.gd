extends "res://scripts/bike_visual.gd"
## Production meshes, batched by material and animation group.
const CatalogVisual = preload("res://scripts/bike_catalog_visual.gd")
const BikeMaterials = preload("res://scripts/bike_materials.gd")
const Street650Cockpit = preload("res://scripts/street_650_cockpit.gd")
const ApexCockpit = preload("res://scripts/apex_cockpit.gd")
const FleetCockpit = preload("res://scripts/fleet_cockpit.gd")
const STREET_LAGOON := "res://assets/models/street_650_lagoon.glb"
const STREET_CONTACT := "res://assets/models/street_contact.glb"
const SPORT_CONTACT := "res://assets/models/sport_contact.glb"
const REAL_BIKE_FALLBACKS := {
	"bmw_s1000rr": "sport",
	"yamaha_mt07": "street",
	"honda_crf1100l": "adv",
}
const TIRE_SECTIONS := {
	"street": [Vector2(.060, .300), Vector2(.090, .315)],
	"sport": [Vector2(.060, .300), Vector2(.100, .326)],
	"adv": [Vector2(.045, .3555), Vector2(.075, .3395)],
	"dirt": [Vector2(.040, .3535), Vector2(.060, .3455)],
	"city": [Vector2(.060, .300), Vector2(.090, .315)],
	"touring": [Vector2(.045, .3555), Vector2(.075, .3395)],
	"motard": [Vector2(.060, .300), Vector2(.090, .315)],
	"cruiser": [Vector2(.060, .300), Vector2(.090, .315)],
}
const PAINT_FINISHES := [
	"Catalog body paint", "Clearcoated body paint", "Satin pearl · wheel guards",
	"Lagoon pearl · clear-coated paint", "Fairing paint, red", "Original teal enamel paint",
	"Original blue outdoor paint", "Tank and tail paint, metallic blue", "Deep teal enamel",
	"Moonlight blue enamel", "Ultraviolet graphics", "Black cherry enamel",
]
const FIXED_PAINT_FINISHES := [
	"Fairing paint, gloss black", "Fairing paint, white", "Original red outdoor paint",
	"Original warm white outdoor paint", "Deep racing blue",
]
const TAIL_LENS_FINISHES := [
	"Tail", "Tail light · ruby", "Red tail lamp lens", "Original red optical lens", "Red light guide",
]
const HEADLAMP_FINISHES := [
	"LED", "Cool white LED", "APEX · projector", "TRAIL · trail lamp",
	"Pearl running lamp", "Warm main beam", "Auxiliary running lamps", "Original clear optical lens",
]
const TAIL_RUNNING_ENERGY := .48
const BRAKE_ENERGY := 3.2
const LIVERY_SHADER := preload("res://assets/models/bike_custom_livery.gdshader")
const LIVERY_PATTERNS := {"twin_stripe": 1, "carbon": 2, "neon_edge": 3}
const RIM_STYLES := {
	"gold": [Color("#876126"), Color("#dcaf5e"), Color("#54424c")],
	"crimson": [Color("#9e2338"), Color("#ed6375"), Color("#4c5968")],
	"cyan": [Color("#168798"), Color("#55dfed"), Color("#6c4d35")],
	"stealth": [Color("#24282f"), Color("#bc2939"), Color("#84343c")],
}
enum RimPart { RIM, EDGE, CONTRAST, RIM_WITH_EDGE }
var imported: Node3D
var front_tire: Vector2
var rear_tire: Vector2
var has_street_dial: bool = false
var street_cockpit: Street650Cockpit
var fleet_cockpit: FleetCockpit
var _contact_trim := false
var _instrument_dial: Node3D
var _front_at_rest: Vector3
var _rear_at_rest: Vector3
var rear_axle: Vector3
var _front_hardware: Node3D
var _rear_hardware: Node3D
var _rear_swingarm: Node3D
var _swingarm_at_rest: Basis
var _rear_shock: Node3D
var _rear_shock_target: Node3D
var _shock_basis_at_rest: Basis
var _shock_offset_at_rest: Vector3
var _front_spin := 0.0
var _rear_spin := 0.0
var _steer_at_rest: Basis
var _steering_axis := Vector3.UP
var _grips: Array[Node3D]
var _paint_slots: Array[Array]
var _rim_slots: Array[Array]
var _paint_color := ""
var _livery_pattern := 0
var _rim_style := ""
var _tail_lenses: Array[StandardMaterial3D]
var _headlamps: Dictionary[StandardMaterial3D, float]
var _light_levels := Vector2.ZERO
const DRY_SCREEN := preload("res://assets/models/bike_windscreen.gdshader")
const WET_SCREEN := preload("res://assets/models/bike_windscreen_wet.gdshader")
var _screens: Array[ShaderMaterial] = []
var _water_travel := 0.0

func _ready() -> void:
	var category := String(REAL_BIKE_FALLBACKS.get(profile.kind, profile.kind))
	var generated := profile.has("visual")
	var street_sample: bool = not generated and profile.get("id", profile.kind) == "street"
	var model_path := ""
	if generated:
		var stock: Dictionary = profile
		if profile.has("custom_paint"):
			stock = profile.duplicate()
			stock.color = profile.get("factory_color", profile.color)
		imported = CatalogVisual.new().build(stock)
	else:
		var document := GLTFDocument.new()
		var state := GLTFState.new()
		model_path = _model_path(category)
		var error := document.append_from_file(model_path, state)
		assert(error == OK, "Cannot load motorcycle GLB: " + model_path)
		imported = document.generate_scene(state)
		imported.rotation.y = PI
		if model_path == STREET_LAGOON or model_path == STREET_CONTACT:
			_finish_street_metals()
	add_child(imported)
	_contact_trim = model_path == "res://assets/models/%s_contact.glb" % category and not street_sample
	front=imported.find_child("Steering",true,false)
	front_wheel=imported.find_child("FrontWheel",true,false)
	rear_wheel=imported.find_child("RearWheel",true,false)
	_steer_at_rest = front.basis
	var axis_marker := front.get_node_or_null("SteeringAxis") as Node3D
	if axis_marker != null:
		_steering_axis = axis_marker.position.normalized()
	_grips = [front.get_node_or_null("GripLeft") as Node3D, front.get_node_or_null("GripRight") as Node3D]
	_front_at_rest = front_wheel.position
	_rear_at_rest = rear_wheel.position
	rear_axle = to_local(rear_wheel.global_position)
	var sections: Array = TIRE_SECTIONS[category]
	front_tire = _tire_section(front_wheel, sections[0])
	rear_tire = _tire_section(rear_wheel, sections[1])
	_front_hardware = _hardware(front_wheel, "FrontHardware")
	_rear_hardware = _hardware(rear_wheel, "RearHardware")
	var rear_pivot := rear_wheel.get_parent_node_3d()
	_rear_swingarm = rear_pivot.get_node_or_null("RearSwingarm") as Node3D
	if _rear_swingarm != null:
		_swingarm_at_rest = _rear_swingarm.basis
		_rear_shock = rear_pivot.get_node_or_null("RearShock") as Node3D
		_rear_shock_target = _rear_swingarm.get_node_or_null("RearShockTarget") as Node3D
		if _rear_shock != null and _rear_shock_target != null:
			_shock_basis_at_rest = _rear_shock.basis
			_shock_offset_at_rest = _shock_offset()
	# Live dashboard is placed on the imported instrument cluster.
	display_label=Label3D.new()
	display_label.font_size=48
	display_label.pixel_size=.00065
	display_label.outline_size=0
	display_label.modulate=Color("#d5eee8")
	display_label.position=Vector3(0,1.13,-.44)
	match category:
		"city": display_label.position = Vector3(0,1.045,-.48)
		"cruiser": display_label.position = Vector3(0,.946,-.50)
		"motard": display_label.position = Vector3(0,1.108,-.48)
		"touring": display_label.position = Vector3(0,1.21,-.48)
	display_label.rotation.x=deg_to_rad(-65)
	add_child(display_label)
	var dial: Node3D = imported.find_child("StreetDial", true, false)
	if dial == null:
		dial = imported.find_child("RideDial", true, false)
	_instrument_dial = dial
	if dial != null:
		has_street_dial = true
		display_label.reparent(dial, false)
		display_label.position = Vector3.ZERO
		# The asset is turned 180° around Y when mounted in the game.
		display_label.basis = Basis(Vector3.UP, 0.0 if generated else PI) * Basis(Vector3.RIGHT, deg_to_rad(-76.0))
		display_label.font_size = 40
		display_label.pixel_size = .00042
	elif category != "sport":
		display_label.reparent(front, true)
	if not street_sample:
		display_label.modulate = Color("#c9dbbd") if category in ["cruiser", "dirt", "motard"] else Color("#d5eee8")
	var body := imported.find_child("Body", true, false) as Node3D
	_mount_foot_controls(category, generated)
	if body != null:
		if _contact_trim and category in ["sport", "city"]:
			FleetCockpit.replace_rear_lamp(body, category)
		if _contact_trim and category in ["adv", "touring"]:
			FleetCockpit.finish_adventure_shroud(body)
	_prepare_finishes(category if not generated and not street_sample else "")
	if model_path in [STREET_LAGOON, STREET_CONTACT]:
		Street650Cockpit.finish_factory_front(front, model_path == STREET_CONTACT)
	if model_path == SPORT_CONTACT:
		ApexCockpit.mount(front, dial, _grips)
	set_paint(str(profile.get("custom_paint", "")))
	apply_custom_style(profile)

func _mount_foot_controls(category: String, generated: bool) -> void:
	var hardware: Dictionary[Material, SurfaceTool] = {}
	var alloy := Street650Cockpit._finish("Foot control forgings", "#929899", .78, .37)
	var casting := Street650Cockpit._finish("Black oxide", "#35393b", .48, .47)
	var elastomer := Street650Cockpit._finish("Pedal rubber", "#25272a", .03, .71)
	var peg: Vector3 = preload("res://scripts/ride_rider.gd").PEGS[category]
	for side: float in [-1.0,1.0]:
		var pivot := Vector3(side*(peg.x-.046),peg.y+.013,peg.z-.024)
		var toe := pivot + Vector3(side*.033,-.003,-.118)
		Street650Cockpit._cable(hardware,alloy,[pivot,pivot+Vector3(side*.012,-.019,-.043),toe],.0078)
		Street650Cockpit._boss(hardware,alloy,pivot,.016,.025,Vector3.RIGHT,20)
		Street650Cockpit._socket_bolt(hardware,casting,elastomer,pivot+Vector3.RIGHT*side*.014,
			Vector3.RIGHT*side,.008,.004)
		Street650Cockpit._boss(hardware,elastomer,toe+Vector3.RIGHT*side*.014,.010,.037,Vector3.RIGHT,16)
		Street650Cockpit._cable(hardware,casting,[pivot,pivot+Vector3(side*.006,.036,.009),
			pivot+Vector3(-side*.018,.073,-.076)],.004)
	var rear := rear_axle
	var guard := Vector3(-rear_tire.x-.030,rear.y+.117,rear.z-.18)
	Street650Cockpit._rounded_shell(hardware,casting,Transform3D(Basis(Vector3.RIGHT,.088),guard),
		Vector3(.042,.033,.36),.012,.004)
	var box_y := clampf(peg.y+.30,.61,.78)
	var airbox := Transform3D(Basis(Vector3.RIGHT,-.16),Vector3(0,box_y,.059))
	Street650Cockpit._rounded_shell(hardware,elastomer,airbox,Vector3(.251,.112,.171),.032,.014)
	for row in 3:
		Street650Cockpit._rounded_shell(hardware,casting,airbox.translated_local(Vector3(0,row*.021-.026,0)),
			Vector3(.263,.009,.179),.026,.003)
	if not generated and category in ["street","sport"]:
		var head_y := .53 if category=="street" else .43
		var hot := ShaderMaterial.new()
		hot.shader = preload("res://assets/models/header_steel.gdshader")
		hot.set_shader_parameter("port_height",head_y)
		var count := 2 if category=="street" else 4
		for index in count:
			var axis_x := (index-(count-1)*.5)*(.107 if count==2 else .056)
			Street650Cockpit._cable(hardware,hot,[Vector3(axis_x,head_y,-.215),
				Vector3(axis_x,head_y-.047,-.277),Vector3(axis_x*.94,head_y-.12,-.30),
				Vector3(axis_x*.76,head_y-.185,-.239),Vector3(axis_x*.44+.034,head_y-.207,-.008)],.017)
		for row in 5:
			Street650Cockpit._rounded_shell(hardware,casting,Transform3D(Basis(Vector3.RIGHT,-.19),
				Vector3(0,head_y-.024+row*.013,-.144)),Vector3(.265,.008,.137),.017,.003)
	Street650Cockpit._mount_mesh(self,"FootControlsAndIntake",hardware)

func _finish_street_metals() -> void:
	var finishes := {
		"Blank number plate": [Color("#34393b"), .04, .72],
		"Cast aluminium": [Color("#838b8e"), .63, .57],
		"Brushed brake rotor": [Color("#63696a"), .81, .49],
		"Brushed steel": [Color("#989d9e"), .73, .48],
		"Satin machined stainless": [Color("#969995"), .70, .44],
	}
	var converted := {}
	for piece: MeshInstance3D in imported.find_children("*", "MeshInstance3D", true, false):
		for surface: int in piece.mesh.get_surface_count():
			var source := piece.get_active_material(surface) as StandardMaterial3D
			if source == null:
				continue
			if source.resource_name == "Amber indicator lens":
				piece.set_surface_override_material(surface, Street650Cockpit.finish_indicator_lens(source))
				continue
			if not finishes.has(source.resource_name):
				continue
			var finish_name := source.resource_name
			if finish_name == "Cast aluminium" and piece.name in [&"front_5", &"rear_5"]:
				finish_name = "Brushed brake rotor"
			if not converted.has(finish_name):
				var spec: Array = finishes[finish_name]
				var finish := source.duplicate() as StandardMaterial3D
				finish.albedo_color = spec[0]
				finish.metallic = spec[1]
				finish.roughness = spec[2]
				converted[finish_name] = finish
			piece.set_surface_override_material(surface, converted[finish_name])

func install_ride_cockpit() -> void:
	if street_cockpit != null or fleet_cockpit != null or _instrument_dial == null:
		return
	if profile.get("id", profile.kind) != "street":
		_install_fleet_cockpit()
		return
	if _grips[0] == null or _grips[1] == null:
		return
	street_cockpit = Street650Cockpit.new()
	street_cockpit.name = "Street650Cockpit"
	front.add_child(street_cockpit)
	street_cockpit.build(_instrument_dial, _grips, profile.redline)
	_add_street_tank_wear()
	display_label.hide()
	display_label.queue_free()
	display_label = street_cockpit.gear_readout

func _install_fleet_cockpit() -> void:
	var instrument_mount := _instrument_dial.get_parent_node_3d()
	var factory_glass := instrument_mount.get_node_or_null("TFT instrument glass") as MeshInstance3D
	if factory_glass != null:
		factory_glass.hide()
	for part_name: String in ["Instrument glass", "Instrument surround"]:
		var part := instrument_mount.get_node_or_null(part_name) as MeshInstance3D
		if part != null:
			part.hide()
	if _contact_trim and profile.kind in ["dirt", "motard"]:
		FleetCockpit.raise_trail_instrument(front, _instrument_dial)
	fleet_cockpit = FleetCockpit.new()
	fleet_cockpit.name = "FleetCockpit"
	_instrument_dial.add_child(fleet_cockpit)
	fleet_cockpit.build(display_label, profile, factory_glass != null)
	display_label.hide()
	display_label.queue_free()
	display_label = fleet_cockpit.gear_readout
	if _contact_trim:
		var body := imported.find_child("Body", true, false) as Node3D
		FleetCockpit.mount_mirrors(front, body, profile.kind)
		FleetCockpit.mount_fuel_cap(body, profile.kind)
		if profile.kind != "sport" and is_instance_valid(_grips[0]) and is_instance_valid(_grips[1]):
			FleetCockpit.mount_controls(front, _grips, profile.kind)

func _add_street_tank_wear() -> void:
	for slot: Array in _paint_slots:
		var part: MeshInstance3D = slot[0]
		var stock: StandardMaterial3D = slot[2]
		if int(slot[1]) != 0 or part.get_parent().name != &"Body" \
				or stock.resource_name != Street650Cockpit.TANK_PAINT:
			continue
		var factory: StandardMaterial3D = stock.duplicate()
		var custom: StandardMaterial3D = slot[3].duplicate()
		if street_cockpit.add_tank_wear(part, factory, custom):
			slot[2] = factory
			slot[3] = custom
			if _livery_pattern == 0:
				part.set_surface_override_material(0, null if _paint_color.is_empty() else custom)
			else:
				_refresh_body_paint()
		break

func _prepare_finishes(imported_category: String) -> void:
	var finishes: Dictionary[StandardMaterial3D, Material] = {}
	for piece: MeshInstance3D in imported.find_children("*", "MeshInstance3D", true, false):
		if piece.mesh == null:
			continue
		if not imported_category.is_empty() and piece.name == &"Instrument surround":
			piece.set_surface_override_material(0, BikeMaterials.hardware("Matte instrument bezel",
				Color("#272d2f"), .06, .68, Street650Cockpit.SurfaceDetail.STIPPLE))
			continue
		if piece.material_override != null:
			_prepare_surface(piece, -1, piece.material_override, imported_category, finishes)
		else:
			for surface: int in piece.mesh.get_surface_count():
				_prepare_surface(piece, surface, piece.get_active_material(surface),
					imported_category, finishes)
		for surface in piece.mesh.get_surface_count():
			var material := piece.get_active_material(surface) as ShaderMaterial
			if material != null and material.shader == DRY_SCREEN and not _screens.has(material):
				_screens.append(material)

func update_windscreen(rain: float, wet: float, speed: float, delta: float) -> void:
	if _screens.is_empty():
		return
	var moisture := maxf(rain,wet*.74)
	var airflow := smoothstep(2.0,27.0,absf(speed))
	_water_travel += delta*lerpf(-.008,.13,airflow)*rain
	for material in _screens:
		var target := WET_SCREEN if moisture > .015 else DRY_SCREEN
		if material.shader != target:
			material.shader = target
		if target == WET_SCREEN:
			material.set_shader_parameter("rain_moisture_airflow_travel",Vector4(rain,moisture,airflow,_water_travel))

func _prepare_surface(piece: MeshInstance3D, surface: int, material: Material, imported_category: String,
		finishes: Dictionary[StandardMaterial3D, Material]) -> void:
	if material == null:
		return
	var rim_part := _rim_part(piece, material.resource_name)
	var source := material as StandardMaterial3D
	if source == null:
		_record_rim_slot(piece, surface, rim_part)
		return
	var paintable := source.resource_name in PAINT_FINISHES
	if not finishes.has(source):
		var finish: Material = source
		if source.resource_name in TAIL_LENS_FINISHES:
			var lens := source.duplicate() as StandardMaterial3D
			lens.albedo_color = source.albedo_color.lerp(Color("#59101b"), .68)
			lens.metallic = 0.0
			lens.metallic_specular = .31
			lens.roughness = .29
			lens.emission_enabled = true
			lens.emission = Color("#f91019")
			lens.emission_energy_multiplier = _tail_energy()
			finish = lens
			_tail_lenses.append(lens)
		elif source.resource_name in HEADLAMP_FINISHES:
			var lens := source.duplicate() as StandardMaterial3D
			var base := source.emission_energy_multiplier if source.emission_enabled else .10
			lens.emission_enabled = true
			if not source.emission_enabled:
				lens.emission = Color("#c9e5f4")
			lens.emission_energy_multiplier = base + .65 * _light_levels.x
			finish = lens
			_headlamps[lens] = base
		elif source.resource_name == Street650Cockpit.TANK_PAINT:
			var enamel := source.duplicate() as StandardMaterial3D
			BikeMaterials.paint(enamel, "street", false)
			enamel.resource_name = source.resource_name
			finish = enamel
		elif not imported_category.is_empty():
			finish = BikeMaterials.imported(source, imported_category,
				paintable or source.resource_name in FIXED_PAINT_FINISHES)
		finishes[source] = finish
	var stock := finishes[source]
	if stock != source:
		_set_finish(piece, surface, stock)
	if paintable:
		_paint_slots.append([piece, surface, stock, stock.duplicate(), null])
	_record_rim_slot(piece, surface, rim_part)

func _record_rim_slot(piece: MeshInstance3D, surface: int, rim_part: int) -> void:
	if rim_part >= 0:
		var original := piece.material_override if surface < 0 else piece.get_surface_override_material(surface)
		_rim_slots.append([piece, surface, original, rim_part])

func _set_finish(piece: MeshInstance3D, surface: int, finish: Material) -> void:
	if surface < 0:
		piece.material_override = finish
	else:
		piece.set_surface_override_material(surface, finish)

func set_paint(paint: String) -> void:
	_paint_color = paint
	_refresh_body_paint()

func apply_custom_style(spec: Dictionary) -> void:
	var pattern: int = LIVERY_PATTERNS.get(str(spec.get("custom_livery", "")), 0)
	if _livery_pattern != pattern:
		_livery_pattern = pattern
		_refresh_body_paint()
	var rim := str(spec.get("custom_rim_paint", ""))
	if not RIM_STYLES.has(rim):
		rim = ""
	if _rim_style == rim:
		return
	_rim_style = rim
	var finishes: Array[Material] = []
	if not rim.is_empty():
		var colors: Array = RIM_STYLES[rim]
		var satin := rim == "stealth"
		finishes.assign([
			BikeMaterials.hardware("轮毂", colors[0], .38 if satin else .64, .62 if satin else .35, 2),
			BikeMaterials.hardware("轮缘", colors[1], .52, .33, 2),
			BikeMaterials.hardware("制动与车架撞色", colors[2], .37, .48, 1),
		])
	for slot: Array in _rim_slots:
		var finish: Material = slot[2]
		if not finishes.is_empty():
			finish = _rim_with_edge(slot[0], RIM_STYLES[rim], rim == "stealth") \
				if slot[3] == RimPart.RIM_WITH_EDGE else finishes[slot[3]]
		_set_finish(slot[0], slot[1], finish)

func _rim_part(piece: MeshInstance3D, finish: String) -> int:
	var is_wheel := front_wheel.is_ancestor_of(piece) or rear_wheel.is_ancestor_of(piece)
	var label := finish.to_lower()
	var part_name := str(piece.name).to_lower()
	if is_wheel:
		if label == "anodized rim":
			return RimPart.RIM_WITH_EDGE
		if label.contains("rim accent") or label in ["champagne anodised aluminium", "inlaid livery"] \
				or part_name in ["accent", "rim_spoked_edge"]:
			return RimPart.EDGE
		if label.begins_with("wheel paint") or label == "graphite anodised aluminium" \
				or part_name in ["frame", "castwheelspokes"]:
			return RimPart.RIM
		if label == "original brushed aluminium" and piece.get_aabb().size.length() > .40:
			return RimPart.RIM
	elif part_name.begins_with("brakecaliper") and label == "cast engine alloy" \
			or label == "hard-coated fork and brake castings" or label.contains("frame") \
			or label == "bead blasted engine alloy" and piece.get_parent() in [_front_hardware, _rear_hardware]:
		return RimPart.CONTRAST
	return -1

func _rim_with_edge(piece: MeshInstance3D, colors: Array, satin: bool) -> ShaderMaterial:
	var wheel := front_wheel if front_wheel.is_ancestor_of(piece) else rear_wheel
	var local := wheel.global_transform.affine_inverse() * piece.global_transform
	var size: Vector3 = (local * piece.get_aabb()).size
	var finish := ShaderMaterial.new()
	finish.shader = LIVERY_SHADER
	finish.set_shader_parameter("part_to_bike", Projection(local))
	finish.set_shader_parameter("pattern", 4)
	finish.set_shader_parameter("rim_radius", maxf(size.y, size.z) * .5)
	finish.set_shader_parameter("paint", colors[0])
	finish.set_shader_parameter("rim_edge", colors[1])
	finish.set_shader_parameter("paint_metallic", .38 if satin else .64)
	finish.set_shader_parameter("paint_roughness", .62 if satin else .35)
	return finish

func _refresh_body_paint() -> void:
	for slot: Array in _paint_slots:
		var finish: StandardMaterial3D = slot[2]
		if not _paint_color.is_empty():
			finish = slot[3]
			finish.albedo_color = Color(_paint_color)
			finish.albedo_texture = null
		if _livery_pattern == 0:
			_set_finish(slot[0], slot[1], finish)
			continue
		var piece: MeshInstance3D = slot[0]
		var livery: ShaderMaterial = slot[4]
		if livery == null:
			livery = ShaderMaterial.new()
			livery.shader = LIVERY_SHADER
			livery.set_shader_parameter("part_to_bike", Projection(global_transform.affine_inverse() * piece.global_transform))
			slot[4] = livery
		livery.set_shader_parameter("pattern", _livery_pattern)
		livery.set_shader_parameter("paint", finish.albedo_color)
		livery.set_shader_parameter("use_factory_texture", finish.albedo_texture != null)
		livery.set_shader_parameter("factory_texture", finish.albedo_texture)
		livery.set_shader_parameter("paint_metallic", finish.metallic)
		livery.set_shader_parameter("paint_roughness", finish.roughness)
		_set_finish(piece, slot[1], livery)

func set_lights(night_level: float, brake_level: float) -> void:
	var levels := Vector2(clampf(night_level, 0.0, 1.0), clampf(brake_level, 0.0, 1.0))
	if levels == _light_levels:
		return
	var night_changed := levels.x != _light_levels.x
	_light_levels = levels
	var energy := _tail_energy()
	for lens: StandardMaterial3D in _tail_lenses:
		lens.emission_energy_multiplier = energy
	if night_changed:
		for lens: StandardMaterial3D in _headlamps:
			lens.emission_energy_multiplier = _headlamps[lens] + .65 * levels.x

func _tail_energy() -> float:
	return _light_levels.x * TAIL_RUNNING_ENERGY + _light_levels.y * BRAKE_ENERGY

func _model_path(category: String) -> String:
	var kind := String(profile.kind)
	var preferred := String(profile.get("model", profile.get("id", kind)))
	var asset_id := String(profile.get("asset_id", ""))
	for model_id: String in [preferred, asset_id, category]:
		if not model_id.is_empty():
			var contact_path := "res://assets/models/%s_contact.glb" % model_id
			if FileAccess.file_exists(contact_path):
				return contact_path
	return STREET_LAGOON if category == "street" else "res://assets/models/%s_ride.glb" % category

func grip_anchor(index: int) -> Node3D:
	return _grips[index]

func set_steering_angle(angle: float) -> void:
	front.basis = _steer_at_rest * Basis(_steering_axis, angle)

func _tire_section(wheel: Node3D, fallback: Vector2) -> Vector2:
	var marker := wheel.get_node_or_null("FrontTireSection" if wheel == front_wheel else "RearTireSection") as Node3D
	return Vector2(marker.position.x, marker.position.y) if marker != null else fallback

func _hardware(wheel: Node3D, name_on_asset: String) -> Node3D:
	var pivot := wheel.get_parent_node_3d()
	var assembly := pivot.get_node_or_null(name_on_asset) as Node3D
	if assembly == null:
		assembly = Node3D.new()
		assembly.name = name_on_asset
		pivot.add_child(assembly)
		assembly.position = wheel.position
		if wheel == front_wheel:
			for part: Node in pivot.get_children():
				if String(part.name).begins_with("fender_"):
					part.reparent(assembly)
	return assembly

func hub_at_rest(is_front: bool) -> Vector3:
	var wheel := front_wheel if is_front else rear_wheel
	return wheel.get_parent_node_3d().to_global(_front_at_rest if is_front else _rear_at_rest)

func axle_direction(is_front: bool) -> Vector3:
	var wheel := front_wheel if is_front else rear_wheel
	return wheel.get_parent_node_3d().global_basis.x.normalized()

func travel_axis(is_front: bool) -> Vector3:
	return (front.global_basis * _steering_axis).normalized() if is_front else global_basis.y.normalized()

func set_suspension(front_travel: float, rear_travel: float) -> void:
	var compliance: float = profile.suspension
	_move_axle(front_wheel, _front_hardware, _front_at_rest, travel_axis(true),
		clampf(front_travel, -.075 - .040 * compliance, .075 + .060 * compliance))
	var rear_offset := clampf(rear_travel, -.072 - .045 * compliance, .080 + .060 * compliance)
	if _rear_swingarm == null:
		_move_axle(rear_wheel, _rear_hardware, _rear_at_rest, travel_axis(false), rear_offset)
	else:
		_move_swingarm(rear_offset)

func _move_swingarm(travel: float) -> void:
	var arm := _rear_at_rest - _rear_swingarm.position
	var length := Vector2(arm.y, arm.z).length()
	var height := clampf(arm.y + travel, -length, length)
	var longitudinal := signf(arm.z) * sqrt(maxf(0.0, length * length - height * height))
	var pitch := atan2(longitudinal, height) - atan2(arm.z, arm.y)
	_rear_swingarm.basis = Basis(Vector3.RIGHT, pitch) * _swingarm_at_rest
	rear_wheel.position = _rear_swingarm.position + Vector3(arm.x, height, longitudinal)
	_rear_hardware.position = rear_wheel.position
	if _rear_shock != null and _rear_shock_target != null:
		_update_rear_shock()

func _shock_offset() -> Vector3:
	return _rear_swingarm.transform * _rear_shock_target.position - _rear_shock.position

func _update_rear_shock() -> void:
	var offset := _shock_offset()
	var rest := _shock_offset_at_rest
	var pitch := atan2(offset.z, offset.y) - atan2(rest.z, rest.y)
	var stretch := offset.length() / rest.length()
	_rear_shock.basis = Basis(Vector3.RIGHT, pitch) * _shock_basis_at_rest.scaled_local(Vector3(1, stretch, 1))

func _move_axle(wheel: Node3D, hardware: Node3D, rest: Vector3, axis: Vector3, travel: float) -> void:
	var parent := wheel.get_parent_node_3d()
	wheel.position = rest + parent.global_basis.inverse() * (axis * travel)
	hardware.position = wheel.position

func animate(speed_mps: float, angle: float, rpm: float, gear: int, delta: float) -> void:
	set_steering_angle(angle)
	roll_wheels(speed_mps * delta / front_tire.y, speed_mps * delta / rear_tire.y)
	update_dashboard(speed_mps, rpm, gear)

func roll_wheels(front_angle: float, rear_angle: float) -> void:
	_front_spin = fposmod(_front_spin + front_angle, TAU)
	_rear_spin = fposmod(_rear_spin + rear_angle, TAU)
	front_wheel.basis = Basis(Vector3.RIGHT, _front_spin)
	rear_wheel.basis = Basis(Vector3.RIGHT, _rear_spin)

func update_dashboard(speed_mps: float, rpm: float, gear: int) -> void:
	var gear_text := "R" if gear == -1 else ("N" if gear == 0 else str(gear))
	if street_cockpit != null:
		street_cockpit.update_instruments(speed_mps, rpm, gear_text)
	elif fleet_cockpit != null:
		fleet_cockpit.update_readout(absf(speed_mps) * 3.6, rpm, gear_text)
	elif has_street_dial:
		display_label.text = "%02d km/h\n%s   %04d" % [roundi(absf(speed_mps)*3.6), gear_text, roundi(rpm)]
	else:
		display_label.text = "%s   %04d" % [gear_text, roundi(rpm)]
