extends Node3D
## Authored streetscape along the port approach. All dimensions are in metres.

const Network := preload("res://scripts/regional_traffic_network.gd")
const STREET := preload("res://assets/coast/harbor_street.gdshader")
const VEGETATION := preload("res://assets/coast/harbor_vegetation.gdshader")
const PINE := preload("res://assets/coast/pine_crown.gdshader")
const GRAVEL := preload("res://assets/surfaces/brown_mud_rocks_01_color.jpg")
const STONE_FACE := preload("res://assets/environment/rock_face_02_rock_face_02_diff_2k.jpg")
const PLASTER_FACE := preload("res://assets/coast/city_apartment_modular_urban_apartments_facade_plaster_diff_1k.jpg")
const GRID := 64.0
const STONE := &"stone"
const RUBBLE := &"rubble"
const SIDING := &"siding"
const SLATE := &"slate"
const GLASS := &"glass"
const WOOD := &"wood"
const STEEL := &"steel"
const GABLE := &"gable"
const PLASTER := &"plaster"
const ROOF_TILE := &"roof_tile"

var weather_materials: Array[ShaderMaterial] = []
var _world: Node3D
var _window_finish: ShaderMaterial
var _mesh_box := BoxMesh.new()
var _mesh_gable: ArrayMesh
var _mesh_stone: ArrayMesh
var _mesh_tile: ArrayMesh
var _safe_lots: Array[Rect2] = []
var _groups := {}
var _trim := Color("#b5b3a2")
var _metal := Color("#363e3e")
var _limestone := Color("#928979")
var _rng := RandomNumberGenerator.new()

func setup(world: Node3D) -> void:
	_world = world
	_rng.seed = 78931
	_mesh_gable = _gable()
	_mesh_stone = _dressed_stone()
	_mesh_tile = _pan_tile()

func build_approach(path: Network.Path, half: float) -> void:
	# The footpath turns toward the café at the apron without crossing its entry.
	_walk(path, 34.0, 120.0, -1.0, half)
	_walk(path, 127.0, 232.0, -1.0, half)
	_walk(path, 119.5, 231.0, 1.0, half)
	_stone_wall(path, 27.0, 67.0, -1.0, half + 3.12, .62)
	_stone_wall(path, 74.0, 106.0, -1.0, half + 3.38, .56)
	_stone_wall(path, 120.0, 147.0, 1.0, half + 3.12, .72)
	_stone_wall(path, 157.0, 172.0, -1.0, half + 3.12, .56)
	_stone_wall(path, 199.0, 222.0, -1.0, half + 3.12, .69)

	# The shop uses a parapet, while the houses have pitched roofs and porches.
	_property(path, 139.0, -1.0, half + 11.6, 11.8, 7.3, Color("#a08c69"), false, "PORT WEATHER OFFICE")
	_property(path, 160.4, 1.0, half + 11.7, 13.0, 8.6, Color("#6c7b74"), true, "TIDE & TACKLE")
	_property(path, 188.0, -1.0, half + 12.1, 11.2, 8.2, Color("#ad9981"), false, "")
	_property(path, 207.3, 1.0, half + 13.9, 10.4, 8.8, Color("#86664e"), false, "")
	var poles: Array[Vector3] = []
	for along: float in [24.0, 57.8, 109.2, 152.7, 195.0, 230.2]:
		var base := _ground(path, along, -(half + 4.7))
		var top := base + Vector3.UP * 6.4
		var across := Network.planar(path.direction(along)).normalized().cross(Vector3.UP)
		_beam(WOOD, base - Vector3.UP * .10, top, .18, Color("#665547"))
		_beam(WOOD, top - across * .62 - Vector3.UP * .42, top + across * .62 - Vector3.UP * .42,
			.10, Color("#675344"))
		for hook: float in [-.48, .48]:
			var at := top + across * hook - Vector3.UP * .33
			_part(STEEL, Transform3D(Basis.IDENTITY, at), Vector3.ZERO, Vector3(.11, .17, .11),
				Color("#9b9f94"))
		poles.append(top)
		if poles.size() < 2:
			continue
		var start := poles[-2]
		for strand: float in [-.47, .47]:
			var first := start + across * strand - Vector3.UP * .28
			var last := top + across * strand - Vector3.UP * .28
			var a := first
			for index: int in range(1, 13):
				var t := float(index) / 12.0
				var b := first.lerp(last, t) - Vector3.UP * (sin(PI * t) * .85)
				_beam(STEEL, a, b, .022, Color("#404349"))
				a = b

func build_pilot_house(path: Network.Path, half: float) -> Transform3D:
	# Break the wall for a walk-in gateway. The café driveway begins farther uphill.
	_walk(path, 44.0, 75.2, 1.0, half)
	_stone_wall(path, 33.0, 52.0, 1.0, half + 2.97, .82, .38)
	_stone_wall(path, 52.0, 61.8, 1.0, half + 2.97, .97)
	_stone_wall(path, 64.5, 75.0, 1.0, half + 2.97, .86)
	var frame := _property(path, 68.2, 1.0, half + 8.48, 9.2, 5.2,
		Color("#bcae91"), false, "HARBOR PILOT HOUSE", true)
	for offset: float in [-1.43, 1.43]:
		var pillar := _facing_road(path, 63.15 + offset, 1.0, half + 3.02)
		_part(RUBBLE, pillar, Vector3(0, .51, 0), Vector3(.54, 1.23, .59), _limestone)
		_part(STONE, pillar, Vector3(0, 1.14, 0), Vector3(.69, .13, .74), _limestone.lightened(.12))
	return frame

func build_cape_edge(path: Network.Path, half: float) -> void:
	var shoulder := PackedVector3Array()
	for station in range(28,146,3):
		shoulder.append(_ground(path,station,-(half+1.90)))
	preload("res://scripts/formed_guardrail.gd").build(self,shoulder,-1.0,true)
	_walk(path, 70.0, 107.0, 1.0, half)
	_stone_wall(path, 58.0, 75.9, 1.0, half + 2.99, .77, .47)
	_stone_wall(path, 79.2, 106.1, 1.0, half + 2.99, .75)
	_property(path, 206.0, -1.0, half + 12.9, 8.0, 6.1, Color("#928c72"), false, "")
	var previous := Vector3.ZERO
	for along: float in [31.0, 52.0, 108.5, 138.0, 171.5]:
		var tangent := Network.planar(path.direction(along)).normalized()
		var across := tangent.cross(Vector3.UP)
		var at := _ground(path, along, half + 3.9)
		var top := at + Vector3.UP * 6.6
		_beam(WOOD, at, top, .22, Color("#695c47"))
		_beam(WOOD, top - across * .56 - Vector3.UP * .28,
			top + across * .56 - Vector3.UP * .28, .105, Color("#796a55"))
		if previous != Vector3.ZERO:
			for offset: float in [-.42, .42]:
				var from := previous + across * offset - Vector3.UP * .19
				var to := top + across * offset - Vector3.UP * .19
				var end := from
				for run: int in range(1, 13):
					var t := float(run) / 12.0
					var sag := from.lerp(to, t) - Vector3.UP * (sin(t * PI) * .81)
					_beam(STEEL, end, sag, .026, Color("#454644"))
					end = sag
		previous = top

func build_cape_hamlet(plots: Array[Vector2]) -> void:
	for index: int in plots.size():
		var at := plots[index]
		var height: float = _world.height_at(at.x, at.y)
		if height < 7.0:
			continue
		var position := Vector3(at.x, height, at.y)
		var frame := Transform3D(Basis(Vector3.UP, _rng.randf_range(-2.15, -.76)), position)
		var width := _rng.randf_range(5.0, 7.6)
		var depth := _rng.randf_range(3.4, 4.7)
		var eave := _rng.randf_range(3.2, 5.1)
		var pitch := _rng.randf_range(.48, .57)
		var ridge := tan(pitch) * depth * .5
		var base := Color("#968571").lerp(Color("#c4b399"), _rng.randf_range(0.05, .84))
		var haze := smoothstep(114.0, 231.0, -at.y)
		base = base.lerp(Color("#99a8af"), .12 + haze * .22)
		var roof := Color("#635146").lerp(Color("#a5684e"), _rng.randf())
		cottage_footing(frame, width, depth, .48)
		_part(PLASTER, frame, Vector3(0, eave * .5, 0), Vector3(width, eave, depth), base)
		_part(GABLE, frame, Vector3(0, eave, 0), Vector3(width, ridge, depth), base.darkened(.07))
		for face: float in [-1.0, 1.0]:
			var plane := frame.translated_local(Vector3(0, eave + ridge * .50, face * depth * .25))
			plane.basis *= Basis(Vector3.RIGHT, face * pitch)
			_part(SLATE, plane, Vector3.ZERO, Vector3(width + .56, .15, depth * .5 / cos(pitch) + .38), roof)
			_part(WOOD, frame, Vector3(0, eave - .13, face * (depth * .5 + .10)),
				Vector3(width + .48, .20, .24), Color("#524a40"))
		_part(STONE, frame, Vector3(-width * .26, eave + ridge - .1, 0), Vector3(.57, 1.54, .63),
			base.darkened(.34))
		for aperture: float in [-.26, .26]:
			var window := Vector3(width * aperture, eave - 1.13, depth * .5)
			_part(WOOD, frame, window, Vector3(1.08, 1.23, .11), Color("#685b4c"))
			for edge: float in [-1.0, 1.0]:
				_part(WOOD, frame, window + Vector3(edge * .64, 0, .075),
					Vector3(.21, 1.12, .12), Color("#53645f"))
			var pane := Color("#777665")
			pane.a = .5 if index % 3 == 0 and aperture < 0.0 else 1.0
			_part(GLASS, frame, window + Vector3(0, 0, .065),
				Vector3(.90, 1.05, .04), pane)
			_part(STEEL, frame, window + Vector3(0, 0, .099),
				Vector3(.036, .92, .036), Color("#534b42"))
		for wall: float in [-1.0, 1.0]:
			var pane := Color("#686a61")
			pane.a = .5 if index % 3 == 1 and wall > 0.0 else 1.0
			_part(GLASS, frame, Vector3(width * .506 * wall, eave - 1.18, -.3),
				Vector3(.048, .96, .80), pane)
			_part(STONE, frame, Vector3(width * .507 * wall, eave - 1.66, -.3),
				Vector3(.13, .092, .78), base.darkened(.21))
		var body := StaticBody3D.new()
		body.name = "CapeCottage"
		body.position = position
		body.add_to_group("large_building")
		add_child(body)
		_collider(body, frame, Vector3(0, (eave - 2.2) * .5, 0), Vector3(width, eave + 2.2, depth))
		_safe_lots.append(Rect2(at, Vector2.ZERO).grow(width * .62))

func cottage_footing(frame: Transform3D, width: float, depth: float, top: float) -> void:
	# 沿墙脚分段采样，水平压顶下的石块随坡埋入土中。
	for face: int in 4:
		var wall := frame * Transform3D(Basis(Vector3.UP, face * PI * .5), Vector3.ZERO)
		var span := width + .58 if face % 2 == 0 else depth
		var offset := (depth if face % 2 == 0 else width) * .5 + .14
		var count := ceili(span / 1.6)
		var length := span / count
		for index: int in count:
			var center := Vector3((index + .5) * length - span * .5, 0, offset)
			var bottom := top - .22
			for sample: float in [-.5, 0.0, .5]:
				var toe := wall * (center + Vector3(sample * length, 0, .16))
				bottom = minf(bottom, _world.height_at(toe.x, toe.z) - frame.origin.y - .22)
			var tint := Color("#786e5f").lerp(Color("#978a74"), ((index + face * 2) % 5) * .18)
			_part(STONE, wall, center + Vector3.UP * ((top + bottom) * .5),
				Vector3(length - .014, top - bottom, .34), tint)
		_part(STONE, wall, Vector3(0, top + .045, offset), Vector3(span, .09, .38),
			Color("#9b8e78"))

func build_avenue(path: Network.Path, half: float) -> void:
	var cafe := _facing_road(path,31.0,1.0,half+6.55)
	var shelter := _facing_road(path,32.5,-1.0,half+6.1)
	const Furniture := preload("res://scripts/sidewalk_furniture.gd")
	for apron: Transform3D in [cafe,shelter]:
		_part(STONE,apron,Vector3(0,.017,.72),Vector3(4.28,.09,3.48),Color("#a49c89"))
	Furniture.cafe(_sidewalk_piece.bind(cafe))
	Furniture.bin(_sidewalk_piece.bind(_facing_road(path,35.0,1.0,half+5.65)))
	Furniture.hydrant(_sidewalk_piece.bind(_facing_road(path,38.0,-1.0,half+3.7)))
	for post: float in [-1.68,1.68]:
		_part(STEEL,shelter,Vector3(post,1.25,-.52),Vector3(.10,2.5,.12),_metal)
	_part(STEEL,shelter,Vector3(0,2.48,0),Vector3(3.89,.13,1.72),Color("#586967"))
	_part(WOOD,shelter,Vector3(0,.51,-.21),Vector3(3.28,.12,.48),Color("#8e7056"))
	_part(STEEL,shelter,Vector3(-1.63,1.44,.12),Vector3(.13,1.61,.94),_metal)
	_part(GLASS,shelter,Vector3(-1.55,1.45,.12),Vector3(.033,1.42,.78),Color(.79,.77,.60,.5))
	var previous := Vector3.ZERO
	for meter: float in [18.,43.,68.]:
		var foot := _ground(path,meter,-(half+7.3))
		var top := foot+Vector3.UP*7.23
		_beam(WOOD,foot,top,.15,Color("#76614c"))
		if previous != Vector3.ZERO:
			var last := previous
			for step in range(1,9):
				var t := step/8.0
				var end := previous.lerp(top,t)-Vector3.UP*(.81*4.0*t*(1.0-t))
				_beam(STEEL,last,end,.026,Color("#3a4041"))
				last = end
		previous = top
	for along: float in [20.0, 43.5, 69.0]:
		for side: float in [-1.0, 1.0]:
			var frame := _facing_road(path, along + side * 2.1, side, half + 4.9)
			_part(STONE, frame, Vector3(0, .08, 0), Vector3(2.25, .18, 1.42), _limestone)
			_part(STONE, frame, Vector3(0, .18, 0), Vector3(2.04, .02, 1.23), Color("#4e5440"))
			_bench(frame.translated_local(Vector3(0, .11, -.1)))
	for side: float in [-1.0, 1.0]:
		_stone_wall(path, 17.0, 27.5, side, half + 4.65, .56)
		_stone_wall(path, 36.0, 43.0, side, half + 4.65, .56)
		_stone_wall(path, 55.0, 70.0, side, half + 4.65, .55)

func _sidewalk_piece(kind: String, at: Vector3, size: Vector3, tint: Color, frame: Transform3D) -> void:
	_part(STEEL if kind == "box" else StringName(kind),frame,at,size,tint)

func clearance_at(at: Vector2, radius: float) -> bool:
	for lot: Rect2 in _safe_lots:
		if lot.grow(radius).has_point(at):
			return true
	return false

func reserve_lot(area: Rect2) -> void:
	_safe_lots.append(area)

func flush() -> void:
	var finishes := {}
	var kinds: Array[StringName] = [STONE, SIDING, SLATE, GLASS, WOOD, RUBBLE, PLASTER]
	for finish: StringName in kinds:
		var material := ShaderMaterial.new()
		material.shader = STREET
		var texture: Texture2D = STONE_FACE if finish == RUBBLE else (PLASTER_FACE if finish == PLASTER else GRAVEL)
		material.set_shader_parameter("masonry", texture)
		material.set_shader_parameter("finish", kinds.find(finish))
		finishes[finish] = material
		weather_materials.append(material)
	_window_finish = finishes[GLASS]
	var metal := StandardMaterial3D.new()
	metal.vertex_color_use_as_albedo = true
	metal.metallic = .45
	metal.roughness = .60
	finishes[STEEL] = metal
	var drum := CylinderMesh.new()
	drum.radial_segments = 12
	drum.rings = 0
	drum.height = 1.0
	var canopy := drum.duplicate() as CylinderMesh
	canopy.top_radius = 0.0
	finishes[&"cone"] = metal
	finishes[&"round"] = metal
	for key: Vector2i in _groups:
		var group: Dictionary = _groups[key]
		var center := Vector3((key.x + .5) * GRID, 0.0, (key.y + .5) * GRID)
		for batch: StringName in group:
			var is_gable := batch == GABLE
			var elements: Array = group[batch]
			var meshes := MultiMesh.new()
			meshes.transform_format = MultiMesh.TRANSFORM_3D
			meshes.use_colors = true
			match batch:
				&"cone": meshes.mesh = canopy
				&"round": meshes.mesh = drum
				GABLE: meshes.mesh = _mesh_gable
				RUBBLE: meshes.mesh = _mesh_stone
				ROOF_TILE: meshes.mesh = _mesh_tile
				_: meshes.mesh = _mesh_box
			meshes.instance_count = elements.size()
			for index: int in meshes.instance_count:
				var transform: Transform3D = elements[index][0]
				transform.origin -= center
				meshes.set_instance_transform(index, transform)
				var tint: Color = elements[index][1]
				meshes.set_instance_color(index, tint.srgb_to_linear() if batch != STEEL else tint)
			var batch_node := MultiMeshInstance3D.new()
			batch_node.name = "Port_" + String(batch)
			batch_node.position = center
			batch_node.multimesh = meshes
			var finish_key: StringName = SLATE if batch == ROOF_TILE else (SIDING if is_gable else batch)
			batch_node.material_override = finishes[finish_key]
			batch_node.visibility_range_end = 450.0
			batch_node.visibility_range_end_margin = 34.0
			if batch == GLASS or batch == STEEL:
				batch_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(batch_node)
	_groups.clear()

func set_night(enabled: bool) -> void:
	set_night_level(float(enabled))

func set_night_level(level: float) -> void:
	if _window_finish != null:
		_window_finish.set_shader_parameter("evening", level)

func _walk(path: Network.Path, from: float, to: float, side: float, half: float) -> void:
	var start := path.sample(from)
	var strips := SurfaceTool.new()
	strips.begin(Mesh.PRIMITIVE_TRIANGLES)
	var length := to - from
	var steps := ceili(length / 1.9)
	for index: int in steps:
		var a := from + length * float(index) / steps
		var b := from + length * float(index + 1) / steps
		var fade_a := smoothstep(0.0, 3.3, minf(a - from, to - a))
		var fade_b := smoothstep(0.0, 3.3, minf(b - from, to - b))
		var edge := (half + 1.26) * side
		var corners := [_ground(path, a, edge), _ground(path, a, edge + side * 1.55 * fade_a),
			_ground(path, b, edge), _ground(path, b, edge + side * 1.55 * fade_b)]
		var order := [0, 2, 1, 1, 2, 3] if side > 0.0 else [0, 1, 2, 1, 3, 2]
		for vertex: int in order:
			var point: Vector3 = corners[vertex]
			strips.set_normal(Vector3.UP)
			strips.set_uv2(Vector2(float(vertex % 2), a if vertex < 2 else b))
			strips.add_vertex(point - start + Vector3.UP * .065)
	var surface := MeshInstance3D.new()
	surface.name = "PortFootway"
	surface.mesh = strips.commit()
	surface.position = start
	surface.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := ShaderMaterial.new()
	material.shader = preload("res://assets/weather/harbor_paving.gdshader")
	material.set_shader_parameter("surface_kind", 3)
	material.set_shader_parameter("paint", Color("#918578"))
	material.set_shader_parameter("gravel", GRAVEL)
	material.set_shader_parameter("textured_walk", true)
	weather_materials.append(material)
	surface.material_override = material
	add_child(surface)

func _stone_wall(path: Network.Path, from: float, to: float, side: float, offset: float,
		height: float, start_height: float = -1.0) -> void:
	var body := StaticBody3D.new()
	body.name = "StoneRetainingWall"
	body.position = _ground(path, from, side * offset)
	body.add_to_group("large_building")
	add_child(body)
	var sections := ceili((to - from) / 2.8)
	for i: int in sections:
		var a := _ground(path, lerpf(from, to, float(i) / sections), side * offset)
		var b := _ground(path, lerpf(from, to, float(i + 1) / sections), side * offset)
		var forward := Network.planar(b - a)
		var span := forward.length()
		var yaw := atan2(-forward.z, forward.x)
		var frame := Transform3D(Basis(Vector3.UP, yaw), a.lerp(b, .5))
		var rise := lerpf(start_height, height, float(i + 1) / sections) if start_height >= 0.0 else height
		_part(STONE, frame, Vector3(0, rise * .40 - .07, 0), Vector3(span + .05, rise + .11, .42),
			_limestone.darkened(.30))
		_collider(body, frame, Vector3(0, rise * .42, 0), Vector3(span + .04, rise + .15, .56))
		var courses := 4 if rise > .76 else 3
		for row: int in courses:
			var blocks := wrapi(i + row, 0, 3) + 3
			var seam := -span * .5
			for col: int in blocks:
				var next := span * (float(col + 1) / blocks - .5)
				if col + 1 < blocks:
					next += _rng.randf_range(-.18, .18)
				var level := rise * (float(row) + .44) / courses + _rng.randf_range(-.028, .028)
				var tint := _limestone.lerp(Color("#bca88c"), _rng.randf()).darkened(_rng.randf_range(0.0, .30))
				var block := Transform3D(frame.basis * Basis(Vector3.FORWARD, _rng.randf_range(-.05, .05)),
					frame * Vector3((seam + next) * .5, level, _rng.randf_range(-.028, .028)))
				_part(RUBBLE, block, Vector3.ZERO, Vector3(next - seam + .007,
					rise / courses + _rng.randf_range(-.011, .024), _rng.randf_range(.49, .61)), tint)
				seam = next
		for slab: int in 4:
			_part(RUBBLE, frame, Vector3(span * ((slab + .5) / 4.0 - .5), rise, _rng.randf_range(-.026, .026)),
				Vector3(span * .25 + .018, .12, _rng.randf_range(.60, .68)), _limestone.lightened(.10))

func _property(path: Network.Path, station: float, side: float, setback: float, width: float,
		depth: float, color: Color, shop: bool, title: String, pilot := false) -> Transform3D:
	var frame := _facing_road(path, station, side, setback)
	if pilot:
		frame.basis *= Basis(Vector3.UP, deg_to_rad(27.0))
	var body := StaticBody3D.new()
	var body_at := frame.origin
	body.position = body_at
	body.name = "PortBuilding"
	body.add_to_group("large_building")
	add_child(body)
	var foundation := .48 if pilot else .29
	var storeys := 1 if shop or (not pilot and not title.is_empty()) else 2
	var height := 3.17 + float(storeys - 1) * 2.45
	var face := depth * .5
	var lot := Rect2(Vector2(body_at.x, body_at.z), Vector2.ZERO).grow(maxf(width, depth) * .59)
	_safe_lots.append(lot)
	_collider(body, frame, Vector3(0, height * .5 + foundation * .5, 0),
		Vector3(width, height + foundation, depth))
	_part(STONE, frame, Vector3(0, foundation * .5 - .14, 0),
		Vector3(width + .12, foundation + .48, depth + .15), color.darkened(.36))
	var material := PLASTER if pilot else (STONE if shop else SIDING)
	var inset := .19 if pilot else 0.0
	_part(material, frame, Vector3(0, height * .5 + foundation, -inset * .32),
		Vector3(width - inset * 2.0, height, depth - inset * 1.36), color)
	var roof := Color("#505655") if shop else Color("#5b5148").lerp(Color("#37484a"), minf(1.0, station / 200.0))
	if pilot:
		roof = Color("#81614e")
	if shop:
		_part(SLATE, frame, Vector3(0, height + .35, 0), Vector3(width + .29, .20, depth + .29), roof)
		_part(STONE, frame, Vector3(0, height + .58, face), Vector3(width + .10, .47, .31), color.darkened(.14))
		_part(STONE, frame, Vector3(0, height + .83, face), Vector3(width + .24, .11, .37), _trim)
		_part(STONE, frame, Vector3(-width * .43, height + .51, -.8), Vector3(1.40, .49, 2.30), roof)
	else:
		var rise := 1.54 if storeys == 1 else 2.24
		_part(GABLE, frame, Vector3(0, height + foundation, 0), Vector3(width, rise, depth), color.darkened(.07))
		var pitch := atan2(rise, face)
		for slope: float in [-1.0, 1.0]:
			var plane := frame.translated_local(Vector3(0, height + foundation + rise * .49, slope * face * .51))
			plane.basis *= Basis(Vector3.RIGHT, slope * pitch)
			var run := Vector2(face, rise).length() + .53
			_part(SLATE, plane, Vector3.ZERO, Vector3(width + .92, .14, run), roof.darkened(.16) if pilot else roof)
			_part(WOOD, frame, Vector3(0, height + foundation - .10, slope * (face + .24)),
				Vector3(width + .94, .18, .16), _trim.darkened(.25))
			if pilot:
				_tile_roof(plane, width + .90, run, slope, roof)
				_part(STEEL, frame, Vector3(0, height + foundation - .12, slope * (face + .345)),
					Vector3(width + .95, .091, .090), Color("#49534d"))
				for rafter: int in 13:
					_part(WOOD, frame, Vector3(width * (float(rafter) / 12.0 - .5),
						height + foundation - .18, slope * (face + .14)), Vector3(.083, .12, .38),
						Color("#766854"))
		if pilot:
			var ridge := frame.translated_local(Vector3(0, height + foundation + rise + .23, 0))
			ridge.basis *= Basis(Vector3.UP, PI * .5)
			for cap: int in 22:
				_part(ROOF_TILE, ridge, Vector3(0, 0, (cap + .5 - 11.0) * (width + .91) / 22.0),
					Vector3(.27, .14, (width + .92) / 22.0), roof.darkened(.08))
		_part(STONE, frame, Vector3(-width * .28, height + rise + .30, -.82), Vector3(.62, 1.84, .64),
			Color("#7d6b5d"))
		_part(STONE, frame, Vector3(-width * .28, height + rise + 1.25, -.82), Vector3(.77, .15, .77),
			Color("#89847a"))
	var awning_color := Color("#486961") if pilot else (_trim.darkened(.24) if not shop else Color("#6e4c3e"))
	var porch := 1.43 if storeys == 1 else 1.12
	var porch_frame := frame.translated_local(Vector3(0, 2.76, face + porch * .48))
	porch_frame.basis *= Basis(Vector3.RIGHT, .145)
	_part(SLATE, porch_frame, Vector3.ZERO, Vector3(width - .52, .13, porch + .38), awning_color)
	if pilot:
		var span := width - .54
		for stripe: int in 19:
			if stripe % 2 == 0:
				_part(WOOD, porch_frame, Vector3((stripe + .5) * span / 19.0 - span * .5, .068, 0),
					Vector3(span / 19.0, .009, porch + .37), Color("#ada88f"))
		_part(WOOD, frame, Vector3(0, 2.62, face + porch + .23), Vector3(span, .14, .081), awning_color)
	_part(STONE, frame, Vector3(0, .11, face + porch * .54), Vector3(width + .32, .27, porch + .27), _limestone)
	for post: float in [-.44, -.19, .19, .44]:
		_part(WOOD, frame, Vector3(width * post, 1.45, face + porch * .95), Vector3(.14, 2.48, .15),
			color.darkened(.36).lerp(_trim, .22))
	for edge: float in [-1.0, 1.0]:
		var edge_at := Vector3(edge * (width * .5 + .017), height * .5 + foundation, face + .083)
		_part(WOOD, frame, edge_at, Vector3(.145, height, .19), _trim)
	var facade_openings: Array[Rect2] = []
	for floor_index: int in storeys:
		var rows := [-.33, -.14, .14, .33] if floor_index == 1 else [-.32, .32]
		if pilot and floor_index == 1:
			rows = [-.32, 0.0, .32]
		var y := 1.64 + 2.52 * floor_index
		var size := Vector2(2.35 if shop else 1.47, 1.49 if floor_index == 0 else 1.31)
		for pane: float in rows:
			_window(frame, Vector3(width * pane, y, face - inset), size.x, size.y, color)
			if pilot:
				var opening := size + Vector2(.18, .16)
				facade_openings.append(Rect2(Vector2(width * pane, y) - opening * .5, opening))
			if pilot and floor_index == 1:
				for jamb: float in [-1.0, 1.0]:
					var shutter := Vector3(width * pane + jamb * .985, y, face + .067)
					_part(WOOD, frame, shutter, Vector3(.32, 1.42, .071), Color("#546b60"))
					for slat: int in 10:
						_part(WOOD, frame, shutter + Vector3(0, .565 - slat * .126, .041),
							Vector3(.26, .034, .019), Color("#63756a"))
	_window(frame, Vector3(0, 1.27, face - inset), .98, 2.09, color.darkened(.36))
	if pilot:
		facade_openings.append(Rect2(-.58, .13, 1.16, 2.28))
		_pierced_wall(frame, face, width, foundation, height, color, facade_openings)
	for flank: float in [-1.0, 1.0]:
		var end := frame.translated_local(Vector3(flank * width * .5, 0, 0))
		end.basis *= Basis(Vector3.UP, flank * PI * .5)
		for position: float in [-.29, .25]:
			_window(end, Vector3(position * depth, 1.79, -inset), 1.23, 1.29, color)
			if storeys == 2:
				_window(end, Vector3(position * depth, 4.23, -inset), 1.22, 1.48, color)
		if pilot:
			var bays: Array[Rect2] = []
			for x: float in [-.29, .25]:
				bays.append(Rect2(x * depth - .70, 1.065, 1.40, 1.45))
				bays.append(Rect2(x * depth - .70, 3.405, 1.40, 1.65))
			_pierced_wall(end, 0, depth, foundation, height, color, bays)
			var drain := Vector3(-face + .18, 0, .12)
			_beam(STEEL, end * (drain + Vector3.UP * .23), end * (drain + Vector3.UP * (height + foundation)),
				.061, Color("#4c5851"))
	if not title.is_empty():
		var label := Label3D.new()
		label.text = title
		label.font_size = 44
		label.pixel_size = .0092
		label.outline_size = 0
		label.shaded = true
		label.modulate = Color("#e4d6ad")
		var at := Vector3(0, 3.22, face + .11)
		_part(WOOD, frame, at, Vector3(5.27, .49 if pilot else .63, .21), Color("#354442"))
		label.transform = frame.translated_local(at + Vector3.FORWARD * -.111)
		add_child(label)
	var bench := frame.translated_local(Vector3(width * .33, .17, face + .52))
	_bench(bench)
	for end_sign: float in [-1.0, 1.0]:
		var planter := frame.translated_local(Vector3(width * end_sign * .44, .0, face + porch + .26))
		_part(STONE, planter, Vector3(0, .22, 0), Vector3(.88, .43, .73), _limestone.darkened(.13))
		_part(STONE, planter, Vector3(0, .44, 0), Vector3(.92, .06, .78), _limestone)
		_part(STONE, planter, Vector3(0, .475, 0), Vector3(.77, .017, .62), Color("#474737"))
	if pilot:
		for tread: int in 3:
			var offset := Vector3(-.15, .07 + tread * .10, face + porch + .59 - tread * .27)
			var size := Vector3(2.34, .16, .36)
			_part(RUBBLE, frame, offset, size, _limestone)
			_collider(body, frame, offset, size)
	return frame

func _pierced_wall(frame: Transform3D, face: float, width: float, base: float, height: float,
		tint: Color, openings: Array[Rect2]) -> void:
	# Split the wall into bands around the openings. Glazing sits behind the
	# plaster face so the jambs and sills cast real shadows as the bike passes.
	var levels: Array[float] = [.11, base + height]
	for opening: Rect2 in openings:
		levels.append(opening.position.y)
		levels.append(opening.end.y)
	levels.sort()
	for row: int in range(1, levels.size()):
		var low := levels[row - 1]
		var high := levels[row]
		if high - low < .001:
			continue
		var middle := (low + high) * .5
		var spans: Array[Vector2] = []
		for opening: Rect2 in openings:
			if opening.position.y < middle and opening.end.y > middle:
				spans.append(Vector2(opening.position.x, opening.end.x))
		spans.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x < b.x)
		var left := -width * .5
		spans.append(Vector2(width * .5, width * .5))
		for span: Vector2 in spans:
			_part(PLASTER, frame, Vector3((left + span.x) * .5, middle, face - .095),
				Vector3(span.x - left, high - low, .19), tint)
			left = span.y

func _tile_roof(plane: Transform3D, width: float, run: float, side: float, color: Color) -> void:
	const ROWS := 12
	const COLUMNS := 33
	var pitch := Vector2(width / COLUMNS, run / ROWS)
	for row: int in ROWS:
		for column: int in COLUMNS:
			var x := (column + .5) * pitch.x - width * .5
			var along := ((row + .5) * pitch.y - run * .5) * side
			var tile_color := color.lerp(Color("#594b46"), _rng.randf_range(0.0, .37))
			var height := .074 + _rng.randf_range(-.004, .007)
			_part(ROOF_TILE, plane, Vector3(x, height, along),
				Vector3(pitch.x + .004, .061, pitch.y * 1.075), tile_color)

func _window(frame: Transform3D, at: Vector3, width: float, height: float, siding: Color) -> void:
	var trim := _trim.lerp(siding, .31)
	_part(WOOD, frame, at + Vector3(0, 0, .043), Vector3(width + .14, height + .15, .10), trim)
	_part(GLASS, frame, at + Vector3(0, 0, .102), Vector3(width - .018, height - .029, .029),
		Color("#596968").lerp(Color("#476376"), _rng.randf()))
	_part(WOOD, frame, at + Vector3(0, height * -.49, .14), Vector3(width + .28, .095, .22), trim)
	_part(WOOD, frame, at + Vector3(0, height * .16, .125), Vector3(width, .037, .034), trim)
	_part(WOOD, frame, at + Vector3(0, 0, .125), Vector3(.044, height, .034), trim)

func _bench(frame: Transform3D) -> void:
	for edge: float in [-.63, .63]:
		_part(STEEL, frame, Vector3(edge, .22, -.05), Vector3(.09, .44, .47), _metal)
		_part(STEEL, frame, Vector3(edge, .51, -.249), Vector3(.065, .49, .07), _metal)
	for index: int in 4:
		_part(WOOD, frame, Vector3(0, .441, -.198 + index * .123), Vector3(1.70, .060, .098), Color("#81634c"))
	for level: float in [.56, .69]:
		_part(WOOD, frame, Vector3(0, level, -.224), Vector3(1.70, .085, .067), Color("#88694f"))

func _facing_road(path: Network.Path, station: float, side: float, setback: float) -> Transform3D:
	var tangent := Network.planar(path.direction(station)).normalized()
	var toward := tangent.cross(Vector3.UP) * -side
	var yaw := atan2(toward.x, toward.z)
	return Transform3D(Basis(Vector3.UP, yaw), _ground(path, station, side * setback))

func _ground(path: Network.Path, station: float, offset: float) -> Vector3:
	var tangent := Network.planar(path.direction(station)).normalized()
	var at := path.sample(station) + tangent.cross(Vector3.UP) * offset
	at.y = _world.height_at(at.x, at.z)
	return at

func _part(kind: StringName, frame: Transform3D, at: Vector3, size: Vector3, color: Color) -> void:
	var transform := Transform3D(frame.basis.scaled_local(size), frame * at)
	var cell := Vector2i(floori(transform.origin.x / GRID), floori(transform.origin.z / GRID))
	if not _groups.has(cell):
		_groups[cell] = {}
	if not _groups[cell].has(kind):
		_groups[cell][kind] = []
	_groups[cell][kind].append([transform, color])

func _beam(kind: StringName, from: Vector3, to: Vector3, thickness: float, tint: Color) -> void:
	var line := to - from
	var frame := Transform3D(Basis(Quaternion(Vector3.UP, line.normalized())), (from + to) * .5)
	_part(kind, frame, Vector3.ZERO, Vector3(thickness, line.length() + thickness, thickness), tint)

func _collider(parent: StaticBody3D, frame: Transform3D, offset: Vector3, size: Vector3) -> void:
	var collision := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	collision.shape = box
	collision.transform = Transform3D(frame.basis, frame * offset - parent.position)
	parent.add_child(collision)

func _gable() -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for face: float in [-1.0, 1.0]:
		var a := Vector3(face * .5, 0, -.5)
		var b := Vector3(face * .5, 0, .5)
		var c := Vector3(face * .5, 1.0, 0)
		for point: Vector3 in ([a, b, c] if face > 0.0 else [b, a, c]):
			surface.set_normal(Vector3.RIGHT * face)
			surface.add_vertex(point)
	return surface.commit()

func _dressed_stone() -> ArrayMesh:
	# A shallow bevel catches light between irregular courses without drawing
	# separate geometry for every chipped corner.
	var outline := PackedVector2Array([Vector2(-.50, -.25), Vector2(-.34, -.50), Vector2(.29, -.46),
		Vector2(.50, -.23), Vector2(.47, .28), Vector2(.28, .50), Vector2(-.31, .46), Vector2(-.50, .22)])
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.set_smooth_group(-1)
	for index: int in outline.size():
		var a := outline[index]
		var b := outline[(index + 1) % outline.size()]
		for band: int in 3:
			var low: float = [-.5, -.29, .29][band]
			var high: float = [-.29, .29, .5][band]
			var inset_low := .82 if band == 0 else 1.0
			var inset_high := .85 if band == 2 else 1.0
			var first := Vector3(a.x * inset_low, a.y * inset_low, low)
			var second := Vector3(b.x * inset_low, b.y * inset_low, low)
			var third := Vector3(a.x * inset_high, a.y * inset_high, high)
			var fourth := Vector3(b.x * inset_high, b.y * inset_high, high)
			for point: Vector3 in [first, third, second, second, third, fourth]:
				surface.add_vertex(point)
		for point: Vector3 in [Vector3(0, 0, -.5), Vector3(a.x * .82, a.y * .82, -.5),
				Vector3(b.x * .82, b.y * .82, -.5), Vector3(0, 0, .5),
				Vector3(b.x * .85, b.y * .85, .5), Vector3(a.x * .85, a.y * .85, .5)]:
			surface.add_vertex(point)
	surface.generate_normals()
	return surface.commit()

func _pan_tile() -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i: int in 6:
		var a := float(i) / 6.0
		var b := float(i + 1) / 6.0
		var near_a := Vector3(a - .5, .67 * sin(a * TAU), -.50)
		var near_b := Vector3(b - .5, .67 * sin(b * TAU), -.50)
		var far_a := near_a + Vector3(0, -.22, 1.0)
		var far_b := near_b + Vector3(0, -.22, 1.0)
		for point: Vector3 in [near_a, near_b, far_a, near_b, far_b, far_a]:
			surface.add_vertex(point)
	surface.index()
	surface.generate_normals()
	return surface.commit()

func make_pine(coastal := false, distant := false, fir := false) -> Node3D:
	var tree := Node3D.new()
	var model := MeshInstance3D.new()
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 40739 if fir else (39286 if coastal else 21476)
	var lean := .41 if coastal else .10
	var height := 1.48 if coastal else 1.87
	if fir:
		lean = .07
		height = 2.02
	var bark := Color("#544e42")
	var trunk_levels := 4 if distant else 8
	for tier: int in trunk_levels:
		for side: int in 7:
			var normal := Vector3.RIGHT.rotated(Vector3.UP, TAU * (side + .5) / 7.0)
			var points: Array[Vector3] = []
			for pair: Vector2 in [Vector2(side, tier), Vector2(side + 1, tier),
					Vector2(side, tier + 1), Vector2(side + 1, tier + 1)]:
				var y := pair.y / float(trunk_levels)
				var radius := lerpf(.038, .006, y)
				points.append(Vector3.RIGHT.rotated(Vector3.UP, TAU * pair.x / 7.0) * radius
					+ Vector3(y * y * lean, y * height, 0))
			for vertex: int in [0, 2, 1, 1, 2, 3]:
				surface.set_color(bark.darkened(.16 * float(side % 3)))
				surface.set_normal(normal)
				surface.set_uv(Vector2(-1.0, 0.0))
				surface.add_vertex(points[vertex])
	var woods: Array[Color] = [Color("#526344"), Color("#425b42"), Color("#65784d"), Color("#3f5140")]
	if fir:
		woods = [Color("#4b6250"), Color("#3b5550"), Color("#617a5c"), Color("#384c43")]
	var branch_levels := 11 if fir else (10 if distant else (13 if coastal else 17))
	var crown_base := .31 if distant else (.57 if coastal else .39)
	for whorl: int in branch_levels:
		var progress := float(whorl) / branch_levels
		var branch_height := lerpf(crown_base, height - .073, progress) + rng.randf_range(-.037, .041)
		var crown_width := .79 if coastal else .54
		var taper := pow(1.0 - progress, .88 if fir else (.53 if distant else (.46 if coastal else .64)))
		var spread := crown_width * taper * rng.randf_range(.77, 1.18)
		var branches := 5 if whorl in [2, 4, 5, 9] else 4
		for twig: int in branches:
			var bearing := (float(twig) / branches) * TAU + whorl * 2.40 + rng.randf_range(-.23, .23)
			var outward := Vector3.FORWARD.rotated(Vector3.UP, bearing)
			var fraction := branch_height / height
			var first := Vector3(lean * fraction * fraction,
				branch_height + rng.randf_range(-.067, .063), 0)
			var shade := woods[(twig + whorl) % woods.size()].lerp(woods[2], progress * .47)
			var reach := spread * rng.randf_range(.75, 1.20) * (1.0 + outward.x * (.40 if coastal else .14))
			var spray_width := spread * rng.randf_range(.20, .30)
			_spray(surface, first, outward, reach, spray_width * (1.37 if distant else 1.0), shade, rng,
				4 if distant else 6)
			if distant:
				if twig != whorl % branches and whorl < branch_levels - 2:
					var side := 1.0 if twig % 2 == 0 else -1.0
					var flanking := outward.rotated(Vector3.UP, side * rng.randf_range(.54, .85))
					_spray(surface, first + outward * reach * .31, flanking, reach * .66,
						spray_width * 1.13, shade.darkened(.11), rng, 3)
				continue
			for wing: float in [-1.0, 1.0]:
				var side_vector := outward.rotated(Vector3.UP, wing * rng.randf_range(.45, .84))
				var origin := first + outward * reach * rng.randf_range(.29, .49) + Vector3.UP * .025 * wing
				_spray(surface, origin, side_vector, reach * rng.randf_range(.48, .69), spread * .15,
					shade.lightened(.04), rng)
	model.mesh = surface.commit()
	var finish := ShaderMaterial.new()
	finish.shader = PINE
	weather_materials.append(finish)
	model.material_override = finish
	tree.add_child(model)
	return tree

func _spray(surface: SurfaceTool, start: Vector3, facing: Vector3, length: float,
		width: float, color: Color, rng: RandomNumberGenerator, samples := 6) -> void:
	var right := facing.cross(Vector3.UP)
	var core := start + facing * length * .41 + Vector3.UP * width * .36
	var outline: Array[Vector3] = [start]
	for side: float in [-1.0, 1.0]:
		for i: int in samples:
			var t := (float(i) + 1.0) / (samples + 1.0)
			if side > 0.0:
				t = 1.0 - t
			var outer := sin(t * PI) * (1.0 if i % 2 == 0 else .66) * rng.randf_range(.77, 1.23)
			var bend := sin(t * PI) * length * -.14 + t * length * .20
			outline.append(start + facing * t * length + right * (width * outer * side)
				+ Vector3.UP * (bend + width * side * (t - .25) * .35))
		if side < 0.0:
			outline.append(start + facing * length + Vector3.UP * width * .68)
	for i: int in outline.size():
		var first := outline[i]
		var second := outline[(i + 1) % outline.size()]
		var normal := (second - core).cross(first - core).normalized()
		if normal.y < 0.0:
			normal = -normal
		for point: Vector3 in [core, first, second]:
			surface.set_color(color.lightened(rng.randf_range(.01, .08)) if point == core else color.darkened(.10))
			surface.set_normal(normal)
			var relative := point - start
			surface.set_uv(Vector2(.5 + relative.dot(right) / width * .36, relative.dot(facing) / length))
			surface.add_vertex(point)

func make_tussock(seed_heads: bool) -> Node3D:
	var cluster := Node3D.new()
	var tuft := MeshInstance3D.new()
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 76233 if seed_heads else 649
	for leaf: int in 32:
		var bearing := rng.randf_range(0.0, TAU)
		var facing := Vector3.FORWARD.rotated(Vector3.UP, bearing)
		var lateral := facing.cross(Vector3.UP)
		var stem := facing * rng.randf_range(.01, .22)
		var tall := rng.randf_range(.24, .78)
		var drape := rng.randf_range(.12, .46)
		var color := Color("#586741").lerp(Color("#a49d63" if seed_heads else "#85935f"), rng.randf())
		var width := rng.randf_range(.013, .035)
		var right := stem + lateral * width * .5
		var left := stem - lateral * width * .5
		for section: int in 3:
			var t := float(section + 1) / 3.0
			var bend := stem + Vector3.UP * tall * (t - .20 * t * t) + facing * drape * t * t
			var next_right := bend + lateral * width * (1.0 - t) * .51
			var next_left := bend - lateral * width * (1.0 - t) * .51
			surface.set_normal((facing * .67 + Vector3.UP).normalized())
			surface.set_color(color.lightened(t * .17))
			for vertex: Vector3 in [right, left, next_right, left, next_left, next_right]:
				surface.add_vertex(vertex)
			right = next_right
			left = next_left
		if seed_heads and leaf % 3 == 0:
			var base := stem * .8
			var tip := stem + Vector3.UP * (tall + .22) + facing * .095
			surface.set_color(Color("#a39b6d").darkened(rng.randf_range(.02, .21)))
			surface.set_normal(Vector3.UP)
			for vertex: Vector3 in [base - lateral * .008, base + lateral * .008, tip,
					tip - Vector3.UP * .115, tip + lateral * .016, tip + Vector3.UP * .063,
					tip - Vector3.UP * .115, tip + Vector3.UP * .063, tip - lateral * .016]:
				surface.add_vertex(vertex)
	tuft.mesh = surface.commit()
	tuft.material_override = _vegetation_finish(.30)
	cluster.add_child(tuft)
	return cluster

func meadow_mesh() -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 35281
	for blade: int in 16:
		var facing := Vector3.FORWARD.rotated(Vector3.UP, rng.randf() * TAU)
		var root := facing * rng.randf_range(.02, .31)
		var width := facing.cross(Vector3.UP) * rng.randf_range(.015, .029)
		var tip := root + facing * rng.randf_range(.09, .30) + Vector3.UP * rng.randf_range(.17, .54)
		var mid := root.lerp(tip, .52) + Vector3.UP * .032
		var green := Color("#647149").lerp(Color("#aca76d"), rng.randf())
		surface.set_normal((Vector3.UP + facing * .75).normalized())
		surface.set_uv(Vector2.ZERO)
		for point: Vector3 in [root - width, root + width, mid + width * .6,
				root - width, mid + width * .6, mid - width * .6, mid - width * .6, mid + width * .6, tip]:
			surface.set_color(green.darkened(.29 * (1.0 - point.y / tip.y)))
			surface.add_vertex(point)
	surface.set_uv(Vector2(2.0, 0.0))
	surface.set_normal(Vector3.UP)
	var blossom := Vector3(.06, .51, .04)
	surface.set_color(Color("#788453"))
	for point: Vector3 in [Vector3.LEFT * .012, Vector3.RIGHT * .012, blossom]:
		surface.add_vertex(point)
	for petal: int in 5:
		var outward := Vector3.RIGHT.rotated(Vector3.UP, TAU * petal / 5.0)
		var rim := blossom + outward * .035 + Vector3.UP * .012
		var spread := outward.cross(Vector3.UP) * .014
		surface.set_color(Color("#dec67c"))
		surface.add_vertex(blossom)
		surface.set_color(Color("#f5edcf"))
		surface.add_vertex(rim - spread)
		surface.add_vertex(rim + spread)
	return surface.commit()

func _vegetation_finish(height_of_snow: float) -> ShaderMaterial:
	var finish := ShaderMaterial.new()
	finish.shader = VEGETATION
	finish.set_shader_parameter("snow_height", height_of_snow)
	weather_materials.append(finish)
	return finish

func make_bramble(brush := false, flowers := false) -> Node3D:
	var plant := Node3D.new()
	var canopy := MeshInstance3D.new()
	var mesh := SurfaceTool.new()
	mesh.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 22156 if brush else 5926
	var shoot_count := 26 if brush else 21
	for shoot: int in shoot_count:
		var outward := Vector3.FORWARD.rotated(Vector3.UP, shoot * 2.4)
		var origin := outward * rng.randf_range(.02, .14)
		var tip := outward * rng.randf_range(.29, .55) + Vector3.UP * rng.randf_range(.31, .60)
		var stem := Basis(Quaternion(Vector3.UP, tip.normalized()))
		mesh.set_color(Color("#655b39"))
		mesh.set_normal(Vector3.UP)
		for width: Vector3 in [stem.x, stem.z]:
			for vertex: Vector3 in [-width * .011, tip, width * .011]:
				mesh.add_vertex(origin + vertex)
		var lower_tier := 1 if brush else 2
		for row: int in range(lower_tier, 9):
			var progress := float(row) / 9.0
			var joint := origin + tip * progress + Vector3.UP * sin(progress * PI) * .105
			for turn: float in [-1.0, 1.0]:
				var facing := outward.rotated(Vector3.UP, turn * rng.randf_range(.49, 1.39) + row * .43)
				var side := facing.cross(Vector3.UP)
				var length := rng.randf_range(.105, .19) * (1.08 - progress * .46)
				var color := Color("#446042").lerp(Color("#778256" if brush else "#8c915f"),
					rng.randf() * (.60 + progress * .30))
				var mid := joint + facing * length * .56
				var leaf_tip := joint + facing * length + Vector3.UP * length * .15
				var ridge := mid + Vector3.UP * .014
				mesh.set_normal((Vector3.UP + facing * .36).normalized())
				for point: Vector3 in [joint, mid - side * (length * .28), ridge, ridge, mid - side * (length * .28),
						leaf_tip, joint, ridge, mid + side * (length * .28), ridge, leaf_tip, mid + side * (length * .28)]:
					mesh.set_color(color.lightened(.07) if point == ridge else color)
					mesh.add_vertex(point)
		if flowers and shoot % 2 == 0:
			var tint := Color("#75729f").lerp(Color("#b1a2be"), rng.randf())
			for petal: int in 13:
				var tilt := rng.randf_range(.08, PI * .5)
				var bearing := petal * 2.4
				var direction := Vector3(cos(bearing) * sin(tilt), cos(tilt), sin(bearing) * sin(tilt))
				var center := tip + direction * .085
				var right := direction.cross(Vector3.RIGHT).normalized()
				var back := right.cross(direction).normalized()
				for side: int in 5:
					var a := TAU * side / 5.0
					var b := TAU * (side + 1) / 5.0
					mesh.set_normal(direction)
					mesh.set_color(tint.lightened(.16))
					mesh.add_vertex(center)
					mesh.set_color(tint)
					mesh.add_vertex(center + (right * cos(a) + back * sin(a)) * .039)
					mesh.add_vertex(center + (right * cos(b) + back * sin(b)) * .039)
	canopy.mesh = mesh.commit()
	canopy.material_override = _vegetation_finish(.40)
	plant.add_child(canopy)
	return plant
