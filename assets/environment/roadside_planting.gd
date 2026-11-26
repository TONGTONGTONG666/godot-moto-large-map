extends RefCounted
## Shared, ground-normalized vegetation and rock models for roadside and street planting.

const Frontage = preload("res://scripts/harbor_frontage.gd")
const CELL := 112.0
const ROAD_CELL := 32.0
const MAX_FOOTPRINT := 14.0
const SOURCES := {
	"broadleaf": preload("res://assets/environment/island_tree_ride.scn"),
	"scrub": preload("res://assets/environment/wild_rooibos_bush.glb"),
	"grass": preload("res://assets/environment/grass_bermuda_01.glb"),
	"stone": preload("res://assets/environment/boulder_01.glb"),
	"ledge": preload("res://assets/environment/rock_face_02.glb"),
}
const CUTOUTS := {
	"scrub": preload("res://assets/coast/wild_rooibos_bush_rgba.png"),
	"grass": preload("res://assets/coast/grass_bermuda_01_rgba.png"),
}
const RANGES := {
	"broadleaf": 375.0, "pine": 435.0, "shore_pine": 350.0, "scrub": 156.0,
	"grass": 120.0, "dry_grass": 144.0, "stone": 220.0, "ledge": 355.0, "forest_pine": 840.0,
	"forest_fir": 840.0,
}

class ModelPart:
	var mesh: Mesh
	var pose: Transform3D
	var material: Material

var _models: Dictionary = {}
var _batches: Dictionary = {}
var _road_cells: Dictionary[Vector2i, PackedVector2Array] = {}
var _reserves: Array[Rect2] = []

func reserve_strip(points: PackedVector3Array, half_width: float) -> void:
	var pad := Vector2.ONE * (half_width + MAX_FOOTPRINT)
	for index: int in range(1, points.size()):
		var from := Vector2(points[index - 1].x, points[index - 1].z)
		var to := Vector2(points[index].x, points[index].z)
		var first := Vector2i(((from.min(to) - pad) / ROAD_CELL).floor())
		var last := Vector2i(((from.max(to) + pad) / ROAD_CELL).floor())
		for x: int in range(first.x, last.x + 1):
			for z: int in range(first.y, last.y + 1):
				var cell := Vector2i(x, z)
				if not _road_cells.has(cell):
					_road_cells[cell] = PackedVector2Array()
				var edges: PackedVector2Array = _road_cells[cell]
				edges.append(from)
				edges.append(to)
				edges.append(Vector2(half_width, 0.0))

func reserve_area(area: Rect2) -> void:
	_reserves.append(area)

func is_clear(at: Vector2, radius: float) -> bool:
	for area: Rect2 in _reserves:
		if area.grow(radius).has_point(at):
			return false
	var cell := Vector2i((at / ROAD_CELL).floor())
	if _road_cells.has(cell):
		var edges: PackedVector2Array = _road_cells[cell]
		for index: int in range(0, edges.size(), 3):
			var limit := edges[index + 2].x + radius
			if at.distance_squared_to(Geometry2D.get_closest_point_to_segment(at, edges[index], edges[index + 1])) < limit * limit:
				return false
	return true

func add(kind: String, at: Vector3, width: float, height: float, yaw: float, tint: Color) -> void:
	var cell := Vector2i(floori(at.x / CELL), floori(at.z / CELL))
	if not _batches.has(kind):
		_batches[kind] = {}
	var cells: Dictionary = _batches[kind]
	if not cells.has(cell):
		cells[cell] = []
	var pose := Transform3D(Basis(Vector3.UP, yaw).scaled_local(Vector3(width, height, width)), at)
	cells[cell].append([pose, tint])

func flush(parent: Node3D) -> void:
	for kind: String in _batches:
		for cell: Vector2i in _batches[kind]:
			var rows: Array = _batches[kind][cell]
			var first: Transform3D = rows[0][0]
			var center := Vector3((cell.x + .5) * CELL, first.origin.y, (cell.y + .5) * CELL)
			build_batch(parent, kind, rows, center, RANGES[kind],
				kind in ["broadleaf", "pine", "shore_pine", "ledge"])
	_batches.clear()
	_road_cells.clear()
	_reserves.clear()

func weather_materials() -> Array[ShaderMaterial]:
	var materials: Array[ShaderMaterial] = []
	for parts: Array in _models.values():
		for part: ModelPart in parts:
			if part.material is ShaderMaterial and not materials.has(part.material):
				materials.append(part.material)
	return materials

func build_batch(parent: Node3D, kind: String, rows: Array, center: Vector3,
		distance: float, shadows: bool) -> void:
	for part: ModelPart in _model(kind):
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.use_colors = true
		batch.mesh = part.mesh
		batch.instance_count = rows.size()
		var bounds := AABB()
		for index: int in rows.size():
			var pose: Transform3D = rows[index][0] * part.pose
			pose.origin -= center
			batch.set_instance_transform(index, pose)
			batch.set_instance_color(index, rows[index][1])
			var item := pose * part.mesh.get_aabb()
			bounds = item if index == 0 else bounds.merge(item)
		batch.custom_aabb = bounds.grow(.05)
		var group := MultiMeshInstance3D.new()
		group.name = kind.capitalize()
		group.position = center
		group.multimesh = batch
		group.material_override = part.material
		group.visibility_range_end = distance
		group.visibility_range_end_margin = 24.0
		if not shadows:
			group.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(group)

func _model(kind: String) -> Array[ModelPart]:
	if _models.has(kind):
		return _models[kind]
	var source: Node3D
	if kind in SOURCES:
		source = SOURCES[kind].instantiate()
	else:
		var maker := Frontage.new()
		source = (maker.make_tussock(true) if kind == "dry_grass"
			else maker.make_pine(kind == "shore_pine", kind.begins_with("forest_"), kind == "forest_fir"))
		maker.free()
	var pieces := source.find_children("*", "MeshInstance3D", true, false)
	# The scanned packs include several separate assets laid out side by side.
	if kind == "grass":
		pieces = [source.find_child("grass_bermuda_01_medium_c", true, false)]
	elif kind in ["scrub", "stone", "ledge"]:
		pieces = pieces.slice(0, 1)
	var parts: Array[ModelPart] = []
	var bounds := AABB()
	for piece: MeshInstance3D in pieces:
		var part := ModelPart.new()
		part.pose = piece.transform
		var ancestor := piece.get_parent() as Node3D
		while ancestor != source:
			part.pose = ancestor.transform * part.pose
			ancestor = ancestor.get_parent() as Node3D
		part.mesh = piece.mesh
		part.material = piece.material_override
		if part.material == null:
			part.mesh = piece.mesh.duplicate() as Mesh
			for index: int in part.mesh.get_surface_count():
				var original := piece.get_active_material(index) as StandardMaterial3D
				if original == null:
					continue
				var material := original.duplicate() as StandardMaterial3D
				material.vertex_color_use_as_albedo = true
				material.vertex_color_is_srgb = true
				material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
				material.normal_scale *= .58
				if kind in CUTOUTS:
					material.albedo_texture = CUTOUTS[kind]
					material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
					material.alpha_scissor_threshold = .44
					material.cull_mode = BaseMaterial3D.CULL_DISABLED
				part.mesh.surface_set_material(index, material)
		var aabb := part.pose * part.mesh.get_aabb()
		bounds = aabb if parts.is_empty() else bounds.merge(aabb)
		parts.append(part)
	var base := bounds.get_center()
	base.y = bounds.position.y
	var span := maxf(.01, maxf(bounds.size.x, bounds.size.z))
	var normalize := Vector3(1.0 / span, 1.0 / maxf(.01, bounds.size.y), 1.0 / span)
	for part: ModelPart in parts:
		part.pose.origin -= base
		part.pose = part.pose.scaled(normalize)
	source.free()
	_models[kind] = parts
	return parts
