extends RefCounted

const RoadShader = preload("res://assets/weather/road_surface.gdshader")
const GroundFinish = preload("res://assets/weather/ground_finish.gdshaderinc")
const AsphaltColor = preload("res://assets/surfaces/asphalt_02_color.jpg")
const AsphaltNormal = preload("res://assets/surfaces/asphalt_02_normal.jpg")
const AsphaltRoughness = preload("res://assets/surfaces/asphalt_02_roughness.jpg")
const GravelColor = preload("res://assets/surfaces/brown_mud_rocks_01_color.jpg")
const GravelNormal = preload("res://assets/surfaces/brown_mud_rocks_01_normal.jpg")
const GravelRoughness = preload("res://assets/surfaces/brown_mud_rocks_01_roughness.jpg")
const StoneColor = preload("res://assets/surfaces/aerial_rocks_02_color.jpg")
const StoneNormal = preload("res://assets/surfaces/aerial_rocks_02_normal.jpg")
const ScrubColor = preload("res://assets/coast/ground0_albedo.png")
const ScrubNormal = preload("res://assets/coast/ground0_normal.png")
const GroundRockNormal = preload("res://assets/coast/ground1_normal.png")
const STATE := &"weather_surface_state"
const RAINFALL := &"weather_rainfall"
const ROAD_LAYOUT := &"ride_road_layout"
const HALF_WIDTH_META := &"ride_road_half_width_m"
const MAINLAND_GROUND := "res://assets/coast/mainland_ground.gdshader"
const HARBOR_PAVING := "res://assets/weather/harbor_paving.gdshader"
const CAPE_PAVING := "res://assets/cape_showcase/road/cape_paving.gdshader"
const REGIONAL_MESH := "res://scripts/american_road_mesh.gd"
const CONCRETE_KEYS := ["port_concrete", "valley_paving", "salt_quay_deck", "pilot_yard"]
const GRAVEL_KEYS := ["dirt", "quarry_dust", "cape_shingle", "east_gravel"]

enum Finish { ASPHALT, GRAVEL, CONCRETE, VERGE, PAINT }

var _world: Node3D
var _terrain: Terrain3DMaterial
var _original_terrain_shader: Shader
var _terrain_had_override := false
var _terrain_is_wrapped := false
var _state := Vector2.ZERO
var _rainfall := 0.0
var _bound_materials: Array[ShaderMaterial] = []
var _manual_materials: Array[ShaderMaterial] = []
var _ripple_materials: Array[ShaderMaterial] = []
var _replacements := {}
var _mesh_swaps: Array[Dictionary] = []

func bind(world: Node3D) -> void:
	_world = world
	if DisplayServer.get_name() != "headless":
		_bind_world_materials()

func register_surface_material(material: Material) -> void:
	if material is ShaderMaterial and not _manual_materials.has(material):
		if not _bound_materials.has(material):
			_bind_ground_textures(material)
		_bound_materials.erase(material)
		_manual_materials.append(material)
		material.set_shader_parameter(STATE, _state)
		_track_ripples(material)

func apply(state: Vector2, rainfall := 0.0) -> void:
	if rainfall != _rainfall:
		_rainfall = rainfall
		for material: ShaderMaterial in _ripple_materials:
			material.set_shader_parameter(RAINFALL, rainfall)
	if state == _state:
		return
	_state = state
	for material in _bound_materials:
		material.set_shader_parameter(STATE, state)
	for material in _manual_materials:
		material.set_shader_parameter(STATE, state)
	if _terrain != null:
		_terrain.set_shader_param(STATE, state)

func restore() -> void:
	apply(Vector2.ZERO)
	_restore_world_materials()
	_manual_materials.clear()
	_ripple_materials.clear()

func _bind_world_materials() -> void:
	var ground_mats: Dictionary = _world.get("mats") if "mats" in _world else {}
	var ground_finishes := {}
	for key: String in GRAVEL_KEYS:
		if ground_mats.has(key):
			ground_finishes[ground_mats[key]] = Finish.GRAVEL
	for key: String in CONCRETE_KEYS:
		if ground_mats.has(key):
			ground_finishes[ground_mats[key]] = Finish.CONCRETE
	if ground_mats.has("asphalt"):
		ground_finishes[ground_mats.asphalt] = Finish.ASPHALT
	for key: String in ["practice_border", "practice_start"]:
		if ground_mats.has(key):
			ground_finishes[ground_mats[key]] = Finish.PAINT
	var terrain_nodes := _world.find_children("*", "Terrain3D", true, false)
	if not terrain_nodes.is_empty():
		_bind_terrain(terrain_nodes[0].material)
	for mesh: MeshInstance3D in _world.find_children("*", "MeshInstance3D", true, false):
		var parent_script: Script = mesh.get_parent().get_script()
		var regional := parent_script != null and parent_script.resource_path == REGIONAL_MESH
		var legacy_atlas := mesh.name == &"road_mesh"
		var tire_surface := mesh.has_node("TireSurface")
		if mesh.material_override != null:
			var replacement := _replacement(mesh.material_override, ground_finishes, tire_surface, regional)
			if replacement != null and replacement != mesh.material_override:
				_swap(mesh, -1, replacement, _road_layout(mesh, 0, regional, legacy_atlas))
				if mesh.has_meta("practice_circle_center"):
					mesh.set_instance_shader_parameter(&"practice_circle_center", mesh.get_meta("practice_circle_center"))
		elif mesh.mesh != null:
			for index in mesh.mesh.get_surface_count():
				var material := mesh.get_active_material(index)
				var replacement := _replacement(material, ground_finishes, tire_surface or legacy_atlas, regional)
				if replacement != null and replacement != material:
					_swap(mesh, index, replacement, _road_layout(mesh, index, regional, legacy_atlas))

func _replacement(material: Material, ground_finishes: Dictionary, rideable: bool, regional: bool) -> ShaderMaterial:
	if material == null:
		return null
	if _replacements.has(material):
		return _replacements[material]
	var replacement: ShaderMaterial
	if material is ShaderMaterial and material.shader != null:
		var code: String = material.shader.code
		if code.contains(String(STATE)) or code.contains("surface.gdshaderinc") or code.contains("ground_finish.gdshaderinc"):
			replacement = material
			_bind_ground_textures(material)
	elif material is StandardMaterial3D and material.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED:
		var finish: int = ground_finishes.get(material, -1)
		if finish < 0:
			finish = _identify_finish(material, rideable, regional)
		if finish < 0:
			return null
		replacement = _wrap_road(material, finish)
	_replacements[material] = replacement
	if replacement != null and not _manual_materials.has(replacement):
		_bound_materials.append(replacement)
		_track_ripples(replacement)
	return replacement

func _track_ripples(material: ShaderMaterial) -> void:
	if material.shader == null or _ripple_materials.has(material):
		return
	if material.shader == RoadShader or material.shader.resource_path in [HARBOR_PAVING, CAPE_PAVING]:
		_ripple_materials.append(material)
		material.set_shader_parameter(RAINFALL, _rainfall)

func _identify_finish(source: StandardMaterial3D, rideable: bool, regional: bool) -> int:
	if source.resource_path == "res://assets/coast/asphalt.tres":
		return Finish.ASPHALT
	if regional:
		# Regional road chunks share palette materials. Markings have no TireSurface.
		match source.albedo_color:
			Color("#6c6f6c"):
				return Finish.ASPHALT
			Color("#586c47"):
				return Finish.VERGE
			Color("#e2decb"), Color("#eabf49"):
				return Finish.PAINT
	return Finish.CONCRETE if rideable else -1

func _road_layout(mesh: MeshInstance3D, index: int, regional: bool, legacy_atlas: bool) -> Vector2:
	var half_width := float(mesh.get_meta(HALF_WIDTH_META, 0.0))
	if half_width > 0.0:
		return Vector2(3.0, half_width)
	if legacy_atlas:
		return Vector2(1.0, 0.0)
	if regional or not mesh.mesh is ArrayMesh:
		return Vector2.ZERO
	if index < 0 or index >= mesh.mesh.get_surface_count():
		return Vector2.ZERO
	if (mesh.mesh.surface_get_format(index) & Mesh.ARRAY_FORMAT_TEX_UV) == 0:
		return Vector2.ZERO
	# CoastalCity ribbons use 0..width/4 in UV.x and distance/4 in UV.y.
	var uv: PackedVector2Array = mesh.mesh.surface_get_arrays(index)[Mesh.ARRAY_TEX_UV]
	var min_u := INF
	var max_u := -INF
	var max_v := -INF
	for point: Vector2 in uv:
		min_u = minf(min_u, point.x)
		max_u = maxf(max_u, point.x)
		max_v = maxf(max_v, point.y)
	if absf(min_u) < 0.001 and max_u >= 0.5 and max_u <= 8.0 and max_v > 1.0:
		return Vector2(2.0, max_u)
	return Vector2.ZERO

func _swap(mesh: MeshInstance3D, index: int, material: ShaderMaterial, layout: Vector2) -> void:
	var swap := {"mesh": weakref(mesh), "index": index, "new": material}
	if layout != Vector2.ZERO:
		swap["layout"] = mesh.get_instance_shader_parameter(ROAD_LAYOUT)
	if index < 0:
		swap["old"] = mesh.material_override
		mesh.material_override = material
	else:
		swap["old"] = mesh.get_surface_override_material(index)
		mesh.set_surface_override_material(index, material)
	if layout != Vector2.ZERO:
		mesh.set_instance_shader_parameter(ROAD_LAYOUT, layout)
	_mesh_swaps.append(swap)

func _wrap_road(source: StandardMaterial3D, finish: int) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = RoadShader
	var color := source.albedo_texture
	var normal := source.normal_texture if source.normal_enabled else null
	var roughness := source.roughness_texture
	var tint := source.albedo_color
	var uv_scale := source.uv1_scale if source.uv1_world_triplanar else Vector3.ONE * 0.49
	if finish == Finish.ASPHALT and color == null:
		color = AsphaltColor
		normal = AsphaltNormal
		roughness = AsphaltRoughness
		tint = tint.lerp(Color(0.66, 0.66, 0.64), 0.7)
		uv_scale = Vector3.ONE * 0.27
	elif finish == Finish.PAINT:
		color = AsphaltColor
		uv_scale = Vector3.ONE * 0.34
	elif finish == Finish.VERGE:
		color = ScrubColor
		normal = ScrubNormal
		tint = Color(0.91, 0.95, 0.80)
		uv_scale = Vector3.ONE * 0.19
	elif finish == Finish.CONCRETE:
		if color == null:
			color = StoneColor
		if normal == null:
			normal = StoneNormal
	material.set_shader_parameter("surface_kind", finish)
	material.set_shader_parameter("base_color", tint)
	material.set_shader_parameter("base_map", color)
	material.set_shader_parameter("normal_map", normal)
	material.set_shader_parameter("roughness_map", roughness)
	material.set_shader_parameter("verge_map", ScrubColor)
	material.set_shader_parameter("gravel_map", GravelColor)
	material.set_shader_parameter("base_roughness", source.roughness)
	var relief := clampf(source.normal_scale * 1.30, 0.32, 0.66) if source.normal_enabled else 0.29
	material.set_shader_parameter("normal_strength", relief if normal != null else 0.0)
	material.set_shader_parameter("base_specular", minf(source.metallic_specular, 0.43))
	material.set_shader_parameter("use_asphalt_scan", color == AsphaltColor)
	material.set_shader_parameter("use_source_color", source.albedo_texture != null)
	material.set_shader_parameter("uv_scale", uv_scale)
	material.set_shader_parameter("uv_offset", source.uv1_offset)
	var channels := [Vector4(1, 0, 0, 0), Vector4(0, 1, 0, 0), Vector4(0, 0, 1, 0),
		Vector4(0, 0, 0, 1), Vector4(0.333, 0.333, 0.334, 0)]
	if roughness != null and roughness == source.roughness_texture:
		material.set_shader_parameter("roughness_channel", channels[source.roughness_texture_channel])
	return material

func _bind_ground_textures(material: ShaderMaterial) -> void:
	if material.shader == null:
		return
	match material.shader.resource_path:
		MAINLAND_GROUND:
			material.set_shader_parameter("scrub_normal_map", ScrubNormal)
			material.set_shader_parameter("stone_normal_map", GroundRockNormal)
		HARBOR_PAVING:
			material.set_shader_parameter("gravel_normal_map", GravelNormal)
			material.set_shader_parameter("gravel_roughness_map", GravelRoughness)
			material.set_shader_parameter("scrub_normal_map", ScrubNormal)

func _bind_terrain(material: Terrain3DMaterial) -> void:
	var code := RenderingServer.shader_get_code(material.get_shader_rid())
	if code.contains(String(STATE)):
		_terrain = material
		return
	const OUTPUT := "NORMAL_MAP_DEPTH = mat.normal_map_depth;"
	if not code.contains(OUTPUT) or not code.contains("varying vec3 v_vertex;") or not code.contains("vec3 w_normal ="):
		push_warning("Terrain3D shader needs the ride weather surface hook.")
		return
	_terrain = material
	_terrain_had_override = material.is_shader_override_enabled()
	_original_terrain_shader = material.get_shader_override()
	var shader := Shader.new()
	const HOOK := """
	float ground_footprint = ride_ground_footprint(v_vertex.xz);
	float deposit = ride_ground_noise(v_vertex.xz * 0.36, ground_footprint * 0.36);
	float grain = ride_ground_noise(v_vertex.xz * 4.8, ground_footprint * 4.8);
	float scrub = smoothstep(0.67, 0.94, normalize(w_normal).y);
	ALBEDO *= mix(vec3(0.93, 0.93, 0.98), vec3(1.17, 1.09, 0.99), deposit);
	ROUGHNESS = clamp(mix(ROUGHNESS, mix(0.78, 0.91, scrub), 0.36) + (grain - 0.5) * 0.08, 0.68, 0.99);
	vec3 ground_weather = ride_ground_weather(v_vertex.xz, normalize(w_normal).y, ground_footprint,
		deposit, grain, 0.91, 0.0, 0.0, ALBEDO, ROUGHNESS);
	NORMAL_MAP_DEPTH *= (0.92 + deposit * 0.22) * ride_weather_relief(ground_weather);
	SPECULAR *= 0.64 + (1.0 - scrub) * 0.17 + ground_weather.y * 0.12;
	"""
	var extended := code.replace(OUTPUT, OUTPUT + HOOK)
	shader.code = extended.replace("void fragment()", GroundFinish.code + "\nvoid fragment()")
	material.set_shader_override(shader)
	material.set_shader_override_enabled(true)
	_terrain_is_wrapped = true

func _restore_world_materials() -> void:
	for swap in _mesh_swaps:
		var mesh := (swap.mesh as WeakRef).get_ref() as MeshInstance3D
		if mesh == null:
			continue
		var index: int = swap.index
		if index < 0 and mesh.material_override == swap.new:
			if swap.has("layout"):
				mesh.set_instance_shader_parameter(ROAD_LAYOUT, swap.layout)
			mesh.material_override = swap.old
		elif index >= 0 and mesh.mesh != null and index < mesh.mesh.get_surface_count() \
				and mesh.get_surface_override_material(index) == swap.new:
			if swap.has("layout"):
				mesh.set_instance_shader_parameter(ROAD_LAYOUT, swap.layout)
			mesh.set_surface_override_material(index, swap.old)
	if _terrain_is_wrapped:
		_terrain.set_shader_override_enabled(_terrain_had_override)
		_terrain.set_shader_override(_original_terrain_shader)
	_terrain = null
	_original_terrain_shader = null
	_terrain_is_wrapped = false
	_mesh_swaps.clear()
	_bound_materials.clear()
	_replacements.clear()
