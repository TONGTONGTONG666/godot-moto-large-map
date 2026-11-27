extends RefCounted

const HARDWARE := preload("res://assets/models/street_650_cockpit_finish.gdshader")
const WHEEL := preload("res://assets/models/bike_wheel_finish.gdshader")
enum WheelFinish { ROAD, SPORT, BLOCK, ROTOR }

const BRUSHED := {
	"Brushed steel": Vector2(.74, .38),
	"Original polished steel": Vector2(.79, .33),
	"Original brushed aluminium": Vector2(.67, .43),
	"Aluminium frame spars": Vector2(.64, .46),
	"Brake disc steel": Vector2(.82, .36),
	"CNC brake and axle hardware": Vector2(.68, .42),
	"Turned stainless": Vector2(.80, .31),
	"Satin carrier": Vector2(.63, .46),
	"Machined stainless": Vector2(.80, .34),
	"Brushed titanium": Vector2(.74, .39),
}
const CAST := {
	"Cast aluminium": Vector2(.62, .50),
	"Bead blasted engine alloy": Vector2(.55, .51),
	"Hard-coated fork and brake castings": Vector2(.67, .39),
	"Hard anodized fork": Vector2(.67, .32),
	"Engine castings, black": Vector2(.32, .56),
	"Original black finished iron": Vector2(.43, .53),
	"Black oxide": Vector2(.45, .52),
}
const RUBBER := [
	"Original fine-grained tyre rubber", "Silica-compound tire tread", "Silica tire carcass",
	"Tire cuts and seals", "Tyre rubber", "Black rubber and plastic",
]
const UPHOLSTERY := [
	"Seat, black vinyl", "Original black grained saddle leather", "Cognac saddle", "Textured black vinyl",
]
const MOLDED_TRIM := [
	"Grain molded graphite", "Graphite polymer", "Textured rear tire guard", "Case corner armor", "Matte skid plate",
]
const INSTRUMENT_GLASS := [
	"Polarised instrument glass", "Polarized TFT glass", "Display glass (dark, glossy, off)",
]

static var _wheel_finishes: Dictionary[int, ShaderMaterial]
static var _surface_normal: NoiseTexture2D
static var _surface_roughness: NoiseTexture2D
static var _flake_metal: ImageTexture
static var _flake_normals: ImageTexture

static func paint(material: StandardMaterial3D, category: String, satin: bool, model_space := false) -> void:
	var finish := Vector3(.48, .27, .36)
	match category:
		"sport", "cruiser": finish = Vector3(.60, .23, .32)
		"dirt", "motard": finish = Vector3(.29, .34, .43)
		"adv", "touring": finish = Vector3(.40, .30, .38)
	material.clearcoat_enabled = true
	material.clearcoat = finish.x * .60 if satin else .76 + finish.x * .32
	material.clearcoat_roughness = finish.y + .11 if satin else .035 + finish.y * .16
	material.roughness = finish.z + .085 if satin else .17 + finish.z * .27
	material.metallic = minf(material.metallic, .12 if satin else .21)
	material.metallic_specular = .40
	if not satin and material.metallic_texture == null:
		_apply_pearl(material, model_space)
	elif model_space:
		_surface_grain(material, 15.0, .14)
		_roughness_variation(material)

static func _apply_pearl(material: StandardMaterial3D, model_space: bool) -> void:
	if _flake_metal == null:
		# 超细汽车级金属珠光微粒：保持清漆镜面纯净，仅在高光带透出细腻微闪，避免近景粗暗斑
		var metal_map := Image.create_empty(256, 256, false, Image.FORMAT_R8)
		var normals := Image.create_empty(256, 256, false, Image.FORMAT_RGB8)
		metal_map.fill(Color(.48, 0, 0))
		normals.fill(Color(.5, .5, 1.0))
		var scatter := RandomNumberGenerator.new()
		scatter.seed = 382719
		for flake in 7200:
			var pixel := Vector2i(scatter.randi_range(0, 255), scatter.randi_range(0, 255))
			var facet := Vector3(scatter.randf_range(-.11, .11), scatter.randf_range(-.11, .11), 1.0).normalized()
			metal_map.set_pixelv(pixel, Color(scatter.randf_range(.58, .82), 0, 0))
			normals.set_pixelv(pixel, Color(.5 + .5 * facet.x, .5 + .5 * facet.y, .5 + .5 * facet.z))
		metal_map.generate_mipmaps()
		normals.generate_mipmaps(true)
		_flake_metal = ImageTexture.create_from_image(metal_map)
		_flake_normals = ImageTexture.create_from_image(normals)
	if model_space:
		material.uv1_triplanar = true
		material.uv1_scale = Vector3.ONE * 18.0
		material.uv1_triplanar_sharpness = 4.0
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	material.metallic = .42
	material.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	material.metallic_texture = _flake_metal
	if material.normal_texture == null:
		material.normal_enabled = true
		material.normal_scale = .085
		material.normal_texture = _flake_normals

static func molded_trim(material: StandardMaterial3D, model_space: bool) -> void:
	material.clearcoat_enabled = false
	material.metallic = 0.0
	material.metallic_specular = .30
	material.roughness = .69
	if model_space:
		_surface_grain(material, 11.0, .40)
		_roughness_variation(material)

static func _surface_grain(material: StandardMaterial3D, scale: float, strength: float) -> void:
	if _surface_normal == null:
		var grain := FastNoiseLite.new()
		grain.frequency = .19
		_surface_normal = NoiseTexture2D.new()
		_surface_normal.width = 128
		_surface_normal.height = 128
		_surface_normal.noise = grain
		_surface_normal.seamless = true
		_surface_normal.as_normal_map = true
		_surface_normal.bump_strength = .18
	material.uv1_triplanar = true
	material.uv1_scale = Vector3.ONE * scale
	material.uv1_triplanar_sharpness = 3.5
	material.normal_enabled = true
	material.normal_scale = strength
	material.normal_texture = _surface_normal

static func _roughness_variation(material: StandardMaterial3D) -> void:
	if _surface_roughness == null:
		var grain := FastNoiseLite.new()
		grain.seed = 6562
		grain.frequency = .087
		grain.fractal_octaves = 3
		var response := Gradient.new()
		response.offsets = PackedFloat32Array([0.0, .46, .75, 1.0])
		response.colors = PackedColorArray([
			Color(.68, .68, .68), Color(.89, .89, .89), Color(.96, .96, .96), Color.WHITE,
		])
		_surface_roughness = NoiseTexture2D.new()
		_surface_roughness.width = 128
		_surface_roughness.height = 128
		_surface_roughness.seamless = true
		_surface_roughness.noise = grain
		_surface_roughness.color_ramp = response
	material.roughness *= 1.12
	material.roughness_texture = _surface_roughness
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC

static func hardware(finish_name: String, tint: Color, metal: float, roughness: float,
		finish_kind: int) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.resource_name = finish_name
	material.shader = HARDWARE
	material.set_shader_parameter("finish_kind", finish_kind)
	material.set_shader_parameter("tint", tint)
	material.set_shader_parameter("metal", metal)
	material.set_shader_parameter("base_roughness", roughness)
	return material

static func wheel(finish: WheelFinish) -> ShaderMaterial:
	if not _wheel_finishes.has(finish):
		var material := ShaderMaterial.new()
		material.resource_name = ["Road radial rubber", "Sport radial rubber", "Block tread rubber", "Machined rotor"][finish]
		material.shader = WHEEL
		material.set_shader_parameter("finish", finish)
		_wheel_finishes[finish] = material
	return _wheel_finishes[finish]

static func glass(material: StandardMaterial3D, category: String) -> void:
	match category:
		"cruiser": material.albedo_color = Color("#232a26")
		"adv", "touring": material.albedo_color = Color("#152e35")
		_: material.albedo_color = Color("#1d282e")
	material.metallic = .06
	material.roughness = .33
	material.clearcoat_enabled = true
	material.clearcoat = .42
	material.clearcoat_roughness = .23

static func imported(source: StandardMaterial3D, category: String, coat_panel: bool) -> Material:
	var finish_name := source.resource_name
	if coat_panel:
		var material := source.duplicate() as StandardMaterial3D
		var untextured := source.albedo_texture == null and source.normal_texture == null \
			and source.roughness_texture == null
		paint(material, category, "wheel guards" in finish_name, untextured)
		if finish_name == "Fairing paint, white":
			material.albedo_color *= Color("#d4d4ce")
			material.metallic = .08
			material.roughness = .37
			material.clearcoat = .39
			material.clearcoat_roughness = .27
		return material
	if finish_name in MOLDED_TRIM:
		var material := source.duplicate() as StandardMaterial3D
		molded_trim(material, source.albedo_texture == null and source.normal_texture == null)
		return material
	if BRUSHED.has(finish_name) or CAST.has(finish_name):
		var brushed := BRUSHED.has(finish_name)
		var response: Vector2 = BRUSHED[finish_name] if brushed else CAST[finish_name]
		var color := source.albedo_color
		if finish_name in ["Cast aluminium", "Original brushed aluminium"]:
			color = color.lerp(Color("#767d7b"), .43)
		if source.albedo_texture == null and source.normal_texture == null:
			return hardware(finish_name, color, response.x, response.y, 2 if brushed else 1)
		var material := source.duplicate() as StandardMaterial3D
		material.albedo_color = color
		material.metallic = response.x
		material.roughness = response.y
		material.metallic_specular = .43
		return material
	if finish_name in UPHOLSTERY and source.albedo_texture == null:
		return hardware(finish_name, source.albedo_color, 0.0, .73, 1)
	if finish_name in RUBBER or finish_name in UPHOLSTERY:
		var material := source.duplicate() as StandardMaterial3D
		material.roughness = .84 if finish_name in RUBBER else .73
		material.metallic_specular = .32
		return material
	if finish_name in INSTRUMENT_GLASS:
		var material := source.duplicate() as StandardMaterial3D
		glass(material, category)
		return material
	if finish_name in ["Windscreen, smoked (alpha-blended)", "Original clear glazing", "Smoke wind deflector"]:
		var material := ShaderMaterial.new()
		material.resource_name = finish_name
		material.shader = preload("res://assets/models/bike_windscreen.gdshader")
		material.set_shader_parameter("tint_alpha", .09 if finish_name == "Original clear glazing" else .17)
		return material
	return source
