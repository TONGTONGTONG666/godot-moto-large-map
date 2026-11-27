extends Node3D
## Scenery and street lighting on the existing approach to Beacon Harbor.

const Network = preload("res://scripts/regional_traffic_network.gd")
const RoadData = preload("res://scripts/american_routes.gd")
const TireDynamics = preload("res://scripts/ride_dynamics.gd")
const Frontage = preload("res://scripts/harbor_frontage.gd")
const LivingFX = preload("res://scripts/coastal_living_fx.gd")
const LampVolume = preload("res://assets/weather/lamp_volume_cone.gdshader")
const ROADS := ["us20_cape", "i86_beacon_harbor", "beacon_harbor_access", "beacon_harbor_ave_2_2"]
const CELL := 64.0
const LAMP_FADE_BEGIN := 120.0
const LAMP_FADE_LENGTH := 30.0
const LAMP_LENS_EMISSION := 2.3
const REFLECTOR_EMISSION := .34
const STATION := preload("res://assets/coast/breakwater_coffee.glb")
const MASONRY := preload("res://assets/coast/harbor_masonry.gdshader")
const WINDOWS := preload("res://assets/coast/harbor_windows.gdshader")
const GLAZING := preload("res://assets/coast/breakwater_glazing.gdshader")
const PAVING := preload("res://assets/weather/harbor_paving.gdshader")
const SHORE_BREAK := preload("res://assets/cape_showcase/shore_break.gdshader")
const CAPE_EXTERIOR := preload("res://assets/cape_showcase/architecture/cape_exterior.gdshader")
const CAPE_INN := preload("res://assets/cape_showcase/architecture/cape_inn_ride.tscn")
const CAPE_COTTAGE := preload("res://assets/cape_showcase/architecture/cape_hillside_cottage.glb")
const CAPE_INN_STATION := 81.0
const GRAVEL := preload("res://assets/surfaces/brown_mud_rocks_01_color.jpg")
const PLASTER := preload("res://assets/coast/city_apartment_modular_urban_apartments_facade_plaster_diff_1k.jpg")
const CAFE_DISTANCE := 98.0
const ASSETS := {
	"trees": preload("res://assets/environment/island_tree_ride.scn"),
	"rock": preload("res://assets/environment/coast_land_rocks_02.glb"),
	"reef": preload("res://assets/environment/coast_rocks_01.glb"),
	"crag": preload("res://assets/environment/rock_face_02.glb"),
	"shingle": preload("res://assets/environment/boulder_01.glb"),
	"grass": preload("res://assets/environment/grass_bermuda_01.glb"),
	"salal": preload("res://assets/environment/shrub_01.glb"),
}

var _world: Node3D
var _frontage: Frontage
var _road_bounds: Array[Dictionary] = []
var _placements: Dictionary = {}
var _lights: Dictionary[Light3D, float] = {}
var _cone_poses: Array[Transform3D] = []
var _cones: MultiMeshInstance3D
var _cone_finish := ShaderMaterial.new()
var _inn_glow: Dictionary[StandardMaterial3D, float] = {}
var _cape_finishes: Dictionary[StandardMaterial3D, ShaderMaterial] = {}
var _steel := StandardMaterial3D.new()
var _foundation := StandardMaterial3D.new()
var _lamp_lens := StandardMaterial3D.new()
var _reflector := StandardMaterial3D.new()
var _cafe_glazing: Array[ShaderMaterial] = []
var _exterior_glass: ShaderMaterial
var _cafe_clearance := Rect2()
var _parking_outline := PackedVector2Array()
var _parking_bounds := Rect2()
var weather_materials: Array[ShaderMaterial] = []

func build(world: Node3D, segments: Array[Dictionary]) -> void:
	_world = world
	_prepare_finishes()
	_frontage = Frontage.new()
	_frontage.name = "HarborStreetFrontage"
	add_child(_frontage)
	_frontage.setup(world)
	for segment: Dictionary in segments:
		if not ROADS.has(segment.id):
			continue
		var path := Network.Path.new(segment.points)
		var half := float(segment.width) * .5
		var rng := RandomNumberGenerator.new()
		rng.seed = 82147 + ROADS.find(segment.id) * 397
		# Index the neighboring road samples once so rock shelves and trees leave junction mouths open.
		var center := path.sample(path.length * .5)
		_road_bounds.clear()
		for neighbor: Dictionary in segments:
			var points: PackedVector3Array = neighbor.points
			var from := Vector2(points[0].x, points[0].z)
			var bounds := Rect2(from, Vector2.ZERO)
			for point: Vector3 in points:
				bounds = bounds.expand(Vector2(point.x, point.z))
			if not bounds.grow(path.length * .5 + 65.0).has_point(Vector2(center.x, center.z)):
				continue
			var edge := float(neighbor.width) * .5 + float(neighbor.sidewalk_width)
			_road_bounds.append({"bounds": bounds.grow(edge + 8.0), "points": points, "edge": edge})
		match String(segment.id):
			"us20_cape":
				_frontage.build_cape_edge(path, half)
				_cape_inn(path, half)
				_cape_cottages(path, half)
				_cape_headlands(path, half)
				_verge(path, half, rng, true)
				_cape_shore(path, half, rng)
				_cape_meadow(path, half)
				var living := LivingFX.new()
				add_child(living)
				weather_materials.append(living.build(path, _cape_surf(), world))
				_redbay_reefs()
				_street_lamp(path, 150.0, half + 3.05, 1.0, 5.2)
				_street_lamp(path, 206.0, half + 3.35, -1.0, 5.6)
				_street_lamp(path, 254.0, half + 3.20, 1.0, 5.2)
			"i86_beacon_harbor":
				_verge(path, half, rng)
				for station: int in range(45, 232, 23):
					for side: float in [-1.0, 1.0]:
						_marker(_roadside(path, station, side * (half + 1.6)), path.direction(station))
			"beacon_harbor_access":
				_build_cafe(path, half)
				_frontage.build_approach(path, half)
				_pilot_house(path, half)
				_verge(path, half, rng, false, true)
				_meadow_banks(path, half, rng)
				_wooded_ridges(rng)
				_approach_hillside(path, half)
				_rock_bank(path, half, rng, 1.0, 115, 163)
				for station: int in [50, 89, 128, 167, 204, 228]:
					var side := 1.0 if station in [50, 128, 204] else -1.0
					_street_lamp(path, station, half + 4.1, side, 6.6)
				_welcome_sign(path, 121.5, half + 6.0)
				_cafe_clearance = Rect2()
			"beacon_harbor_ave_2_2":
				_frontage.build_avenue(path, half)
				for station: int in [19, 61]:
					_street_lamp(path, station, half + 1.78, -1.0 if station == 19 else 1.0, 5.6)
	_frontage.flush()
	_build_cones()
	_flush_plants()
	weather_materials.append_array(_frontage.weather_materials)
	_placements.clear()
	_road_bounds.clear()
	set_night_level(0.0)

func set_night(enabled: bool) -> void:
	set_night_level(float(enabled))

func set_night_level(level: float) -> void:
	if is_instance_valid(_cones):
		_cones.visible = level > 0.0
		_cone_finish.set_shader_parameter(&"night_level", level)
	_lamp_lens.emission_energy_multiplier = LAMP_LENS_EMISSION * level
	_reflector.emission_energy_multiplier = REFLECTOR_EMISSION * level
	_frontage.set_night_level(level)
	for glass: ShaderMaterial in _cafe_glazing:
		var lit: float = glass.get_shader_parameter("bright_spot")
		glass.set_shader_parameter("lighting", (.46 if lit < 4.0 else .27) * level)
	if _exterior_glass != null:
		_exterior_glass.set_shader_parameter("night", level)
	for finish: StandardMaterial3D in _inn_glow:
		finish.emission_energy_multiplier = lerpf(.045, _inn_glow[finish], level)
	for lamp: Light3D in _lights:
		lamp.light_energy = _lights[lamp] * level
		lamp.visible = level > 0.0

func parking_contains(at: Vector2) -> bool:
	return _parking_bounds.has_point(at) and Geometry2D.is_point_in_polygon(at, _parking_outline)

func _prepare_finishes() -> void:
	_steel.albedo_color = Color("#3d4444")
	_steel.metallic = .57
	_steel.roughness = .47
	_foundation.albedo_color = Color("#77736a")
	_foundation.roughness = .88
	_lamp_lens.albedo_color = Color("#e8c89b")
	_lamp_lens.emission_enabled = true
	_lamp_lens.emission = Color("#ffcb83")
	_lamp_lens.emission_energy_multiplier = 0.0
	_lamp_lens.roughness = .33
	_reflector.albedo_color = Color("#e8ddc0")
	_reflector.emission_enabled = true
	_reflector.emission = Color("#c8aa74")
	_reflector.emission_energy_multiplier = 0.0

func _verge(path: Network.Path, half: float, rng: RandomNumberGenerator, coast := false,
		approach := false) -> void:
	for station: int in range(17, floori(path.length) - 19, 3):
		for side: float in [-1.0, 1.0]:
			var along := float(station) + rng.randf_range(-1.4, 1.4)
			var group := clampf(.47 + .31 * sin(along * .071 + side * 2.2)
				+ .22 * sin(along * .19 + side), 0.0, 1.0)
			var settled := approach and along > 122.0
			var shoulder := 4.35 if settled else 1.95
			for tuft: int in ceili(2.0 + group * 4.0):
				var band := half + shoulder + rng.randf_range(.0, 4.0 + group * 3.2)
				var front := _roadside(path, along + rng.randf_range(-1.5, 1.5), side * band)
				_plant("seed_grass" if tuft % 4 == 0 else "grass", front,
					rng.randf_range(.32, .89), rng.randf_range(.85, 1.35), rng)
			if rng.randf() < .24 + group * .55:
				for spray: int in (3 if group > .67 else 1):
					var middle := _roadside(path, along + spray * 1.63, side * (half + rng.randf_range(
						6.1 if settled else 3.3, 11.8)))
					_plant("bramble" if spray % 2 == 0 else "shrub", middle,
						rng.randf_range(.92, 2.3), rng.randf_range(.93, 1.38), rng)
			if rng.randf() < .22 + .20 * group:
				var stone := _roadside(path, along, side * (half + rng.randf_range(shoulder, shoulder + 5.1)))
				_plant("shingle", stone, rng.randf_range(.46, 1.31), .57, rng)
			if station % 2 == 0 and group > .50 and rng.randf() < .53:
				var open_coast := coast and (along < 76.0 or (side > 0.0 and along > 94.0))
				if open_coast:
					continue
				var back := _roadside(path, along, side * (half + rng.randf_range(13.0, 26.0)))
				_plant("trees", back, rng.randf_range(4.2, 8.2), rng.randf_range(.79, 1.18), rng)
				var behind := _roadside(path, along + 4.0, side * (half + rng.randf_range(24.0, 41.0)))
				_plant("trees" if coast and side > 0.0 else "pine", behind,
					rng.randf_range(3.9, 6.8), rng.randf_range(.92, 1.49), rng)

func _cape_shore(path: Network.Path, half: float, rng: RandomNumberGenerator) -> void:
	# Surfaced beds sit along the coast break rather than repeating alongside the road.
	for bed: Array in [[38.0, -1.0, 26.0, 7.3], [54.0, -1.0, 23.0, 9.1], [74.0, -1.0, 27.0, 12.6],
			[81.0, 1.0, 18.0, 8.5], [104.0, 1.0, 23.0, 9.2], [119.0, 1.0, 25.0, 10.6],
			[155.0, 1.0, 24.0, 12.5], [186.0, 1.0, 26.0, 11.4], [212.0, 1.0, 29.0, 12.1],
			[241.0, 1.0, 26.0, 14.4]]:
		var at := _roadside(path, bed[0], bed[1] * bed[2])
		at.y -= .51
		_plant("crag" if int(bed[0]) % 2 == 0 else "rock", at, bed[3], .74, rng)
		for gap: float in [-5.9, 5.9]:
			var base := _roadside(path, bed[0] + gap, bed[1] * (bed[2] - 1.2))
			_plant("rock", base, rng.randf_range(2.65, 6.35), .73, rng)
	for distance: int in range(53, 227, 8):
		var side := -1.0 if distance < 108 else 1.0
		var tidal := _roadside(path, distance, side * rng.randf_range(28.0, 47.0))
		if tidal.y < 4.1:
			tidal.y = maxf(-1.15, tidal.y - .65)
			_plant("reef", tidal, rng.randf_range(3.4, 8.0), .64, rng)
	_rock_bank(path, half, rng, 1.0, 26, 70)
	_rock_bank(path, half, rng, -1.0, 128, 186)
	_meadow_banks(path, half, rng, true)
	# Let the brambles give way to tall, wind-shaped trees on the sheltered lip.
	# The exposed promontory stays low enough to keep the coastline visible.
	for stand: Vector2 in [Vector2(32, 15), Vector2(51, 23), Vector2(66, 29),
			Vector2(157, -24), Vector2(181, -30), Vector2(235, -22), Vector2(251, -19)]:
		for tree: int in rng.randi_range(3, 5):
			var at := _roadside(path, stand.x + rng.randf_range(-8.0, 8.0),
				signf(stand.y) * (absf(stand.y) + rng.randf_range(-2.0, 11.0)))
			_plant("shore_pine" if tree % 3 == 2 else "trees", at,
				rng.randf_range(3.7, 7.4), rng.randf_range(.73, 1.17), rng)

func _cape_meadow(path: Network.Path, half: float) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 34162
	var poses: Array[Transform3D] = []
	for station in range(30, 141):
		for side: float in [-1.0, 1.0]:
			for row in 6:
				var along := station + rng.randf_range(-.5, .5)
				if side > 0.0 and absf(along - 77.55) < 3.6:
					continue
				var width := rng.randf_range(.66, 1.34)
				var offset := half + 4.2 + row * 1.26 + rng.randf_range(-.25, .75)
				var at := _roadside(path, along, side * offset)
				if at.y < .6 or _blocked_plant(Vector2(at.x, at.z), width * .65, true):
					continue
				var rise_x := float(_world.height_at(at.x + .35, at.z)) - at.y
				var rise_z := float(_world.height_at(at.x, at.z + .35)) - at.y
				var normal := Vector3(-rise_x, .35, -rise_z).normalized()
				if normal.y < .72:
					continue
				var basis := Basis(Quaternion(Vector3.UP, normal)) * Basis(Vector3.UP, rng.randf_range(0, TAU))
				basis = basis.scaled_local(Vector3(width, width * rng.randf_range(.71, 1.25), width))
				poses.append(Transform3D(basis, at - Vector3.UP * .015))
	if not poses.is_empty():
		add_child(LivingFX.make_batch("CapeMeadow", _frontage.meadow_mesh(), _frontage._vegetation_finish(.39),
			poses, 185.0, .12))

func _cape_inn(path: Network.Path, half: float) -> void:
	var inn := CAPE_INN.instantiate() as Node3D
	var along := CAPE_INN_STATION
	var tangent := Network.planar(path.direction(along)).normalized()
	var toward := -tangent.cross(Vector3.UP)
	var curb := _roadside(path, along, half + 7.8)
	var at := _roadside(path, along, half + 12.1)
	# The entrance sits level with the path. The basalt foundation buries the
	# downhill edge, and the terrain carries the model on the uphill side.
	at.y = curb.y + .055
	inn.position = at
	inn.rotation.y = atan2(toward.x, toward.z) + deg_to_rad(28.0)
	add_child(inn)
	if _world.world_life != null:
		_world.world_life.add_inn(inn.global_transform)
	_frontage.reserve_lot(Rect2(Vector2(at.x, at.z), Vector2.ZERO).grow(9.0))
	_finish_cape_architecture(inn)
	_inn_walk(path, half, inn.global_transform * Vector3(1.04, 0.0, 6.05))
	var garden := RandomNumberGenerator.new()
	garden.seed = 43718
	for canopy: Vector3 in [Vector3(-7.85, 0, -2.8), Vector3(-9.83, 0, .3), Vector3(-3.8, 0, -5.98)]:
		var at_tree := inn.transform * canopy
		at_tree.y = _world.height_at(at_tree.x, at_tree.z)
		_plant("trees", at_tree, garden.randf_range(6.5, 9.4), 1.14, garden, false)
	for side: float in [-1.0, 1.0]:
		for index: int in 9:
			var bed := inn.transform * Vector3(side * (3.6 + index * .26), 0.0,
				5.43 + garden.randf_range(.12, .94))
			bed.y = _world.height_at(bed.x, bed.z)
			_plant("hydrangea" if index % 3 != 2 else "salal", bed,
				garden.randf_range(.49, .95), .79, garden, false)
	for fixture: Node3D in inn.find_children("FX_Lantern_*", "Node3D", true, false):
		var lamp_at := to_local(fixture.global_position)
		var porch := String(fixture.name).contains("Porch")
		var low := lamp_at - Vector3.UP * .13
		var wall := OmniLight3D.new()
		wall.position = low + inn.basis.z * .10
		wall.light_color = Color("#ffc78b")
		wall.light_specular = .18
		wall.omni_range = 8.1 if porch else 4.2
		wall.omni_attenuation = 1.32
		_add_light(wall, 1.27 if porch else .72)
		if porch:
			var nearest := along + (lamp_at - path.sample(along)).dot(tangent)
			var spill := _light(low + inn.basis.z * .29, _roadside(path, nearest - 8.4, half - 1.45),
				2.72, 21.0, 48.0, .29)
			spill.light_color = Color("#ffb972")
	_street_lamp(path, 103.8, half + 3.8, 1.0, 5.3)

func _cape_cottages(path: Network.Path, half: float) -> void:
	for site: Vector3 in [Vector3(123.0, 13.5, 18.0), Vector3(169.0, 15.5, -11.0)]:
		var cottage := CAPE_COTTAGE.instantiate() as Node3D
		var tangent := Network.planar(path.direction(site.x)).normalized()
		var toward := -tangent.cross(Vector3.UP)
		cottage.position = _roadside(path, site.x, half + site.y)
		cottage.rotation.y = atan2(toward.x, toward.z) + deg_to_rad(site.z)
		add_child(cottage)
		_frontage.reserve_lot(Rect2(Vector2(cottage.position.x, cottage.position.z), Vector2.ZERO).grow(5.8))
		_frontage.cottage_footing(cottage.transform, 6.44, 4.88, -.10)
		var plaster := Color("#baaa90") if site.z > 0.0 else Color("#b3a18a")
		_finish_cape_architecture(cottage, _masonry(plaster, PLASTER, .71, .64, .76))
		var entry := cottage.transform * Vector3(-1.65, 2.10, 2.68)
		var stoop := OmniLight3D.new()
		stoop.position = entry
		stoop.light_color = Color("#ffd39d")
		stoop.omni_range = 4.7
		stoop.omni_attenuation = 1.35
		_add_light(stoop, .95)
		_cone_at(entry, Vector3.DOWN, 2.1)
		var collider := StaticBody3D.new()
		collider.name = "CottageWalls"
		collider.add_to_group("large_building")
		cottage.add_child(collider)
		for bounds: Array in [[Vector3(0, 2.31, 0), Vector3(6.44, 4.62, 4.88)],
				[Vector3(-1.92, .143, 2.79), Vector3(1.96, .286, .70)],
				[Vector3(-1.92, .07, 3.244), Vector3(1.98, .14, .356)]]:
			var shape := BoxShape3D.new()
			shape.size = bounds[1]
			var collision := CollisionShape3D.new()
			collision.position = bounds[0]
			collision.shape = shape
			collider.add_child(collision)

func _finish_cape_architecture(building: Node3D, plaster: ShaderMaterial = null) -> void:
	for mesh: MeshInstance3D in building.find_children("*", "MeshInstance3D", true, false):
		mesh.visibility_range_end = 450.0
		for surface: int in mesh.mesh.get_surface_count():
			var material := mesh.get_active_material(surface) as StandardMaterial3D
			if material == null:
				continue
			if plaster != null and material.resource_name == "Cape_Limewash":
				mesh.set_surface_override_material(surface, plaster)
			elif material.resource_name in ["Cape_Limewash", "Cape_Weathered_Atlas"]:
				# Imported linear vertex colors carry the clay, timber, painted
				# shutters, and masonry tints. The maps supply their surface grain.
				if not _cape_finishes.has(material):
					var exterior := ShaderMaterial.new()
					exterior.shader = CAPE_EXTERIOR
					exterior.set_shader_parameter("patina", material.albedo_texture)
					exterior.set_shader_parameter("relief", material.normal_texture)
					exterior.set_shader_parameter("normal_strength", material.normal_scale)
					exterior.set_shader_parameter("dry_roughness", material.roughness)
					_cape_finishes[material] = exterior
					weather_materials.append(exterior)
				mesh.set_surface_override_material(surface, _cape_finishes[material])
			elif material.emission_enabled:
				var glow := material.duplicate() as StandardMaterial3D
				var lantern := glow.resource_name.contains("Lantern")
				_inn_glow[glow] = maxf(2.2 if lantern else .64, glow.emission_energy_multiplier)
				mesh.set_surface_override_material(surface, glow)

func _inn_walk(path: Network.Path, half: float, top: Vector3) -> void:
	var start := _roadside(path, 77.55, half + 2.4)
	var length := start.distance_to(top)
	var across := Network.planar(top - start).normalized().cross(Vector3.UP) * 1.18
	var steps := maxi(2, ceili(length * 1.4))
	var garden := SurfaceTool.new()
	garden.begin(Mesh.PRIMITIVE_TRIANGLES)
	for row: int in steps:
		for uv: Vector2 in [Vector2(-1, row), Vector2(-1, row + 1), Vector2(1, row),
				Vector2(1, row), Vector2(-1, row + 1), Vector2(1, row + 1)]:
			var at := start.lerp(top, uv.y / steps) + across * uv.x
			at.y = _world.height_at(at.x, at.z) + .072
			garden.set_normal(Vector3.UP)
			garden.set_uv2(Vector2(absf(uv.x) * .51, uv.y / steps * length))
			garden.add_vertex(at - start)
	var finish := ShaderMaterial.new()
	finish.shader = PAVING
	finish.set_shader_parameter("surface_kind", 3)
	finish.set_shader_parameter("paint", Color("#8c8070"))
	finish.set_shader_parameter("gravel", GRAVEL)
	finish.set_shader_parameter("textured_walk", true)
	weather_materials.append(finish)
	var walkway := _mesh(garden.commit(), start, finish)
	walkway.name = "CapeInnEntryPath"
	walkway.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _cape_headlands(path: Network.Path, half: float) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 98167
	# Roofs follow two benches. Leave the gullies and the breaking cliff face open.
	_frontage.build_cape_hamlet([
		Vector2(4601, -117), Vector2(4612, -131), Vector2(4621, -137), Vector2(4629, -149),
		Vector2(4636, -143), Vector2(4642, -156), Vector2(4654, -151),
		Vector2(4644, -205), Vector2(4656, -219), Vector2(4665, -209), Vector2(4673, -222),
		Vector2(4685, -219), Vector2(4700, -229), Vector2(4714, -232),
	])
	for grove: Vector3 in [Vector3(4471, -102, 18), Vector3(4501, -90, 31), Vector3(4511, -62, 29),
			Vector3(4576, -104, 39), Vector3(4599, -129, 39), Vector3(4627, -187, 43),
			Vector3(4650, -232, 54), Vector3(4676, -258, 51), Vector3(4714, -207, 49),
			Vector3(4658, -199, 28), Vector3(4623, -141, 26), Vector3(4550, -153, 34),
			Vector3(4579, -174, 39), Vector3(4612, -221, 34), Vector3(4691, -187, 37),
			Vector3(4675, -300, 40), Vector3(4741, -343, 51), Vector3(4704, -388, 46),
			Vector3(4793, -374, 51)]:
		var step := 8 if grove.x < 4670.0 else 10
		for x: int in range(-ceili(grove.z), ceili(grove.z), step):
			for z: int in range(-ceili(grove.z), ceili(grove.z), step):
				var spread := Vector2(x + rng.randf_range(-2.6, 2.6), z + rng.randf_range(-2.6, 2.6))
				if spread.length() > grove.z * rng.randf_range(.72, 1.10):
					continue
				var flat := Vector2(grove.x, grove.y) + spread
				var at := Vector3(flat.x, _world.height_at(flat.x, flat.y), flat.y)
				if at.y < 8.0:
					continue
				# Broken rock shelves and garden terraces separate the canopies.
				var grade: float = absf(at.y - _world.height_at(at.x, at.z + 4.0))
				if grade > 4.2 and rng.randf() < .74:
					continue
				var broadleaf := rng.randf() < (.71 if at.x < 4670.0 else .38)
				var canopy := rng.randf_range(4.8, 9.6)
				if at.x > 4590.0 and at.z > -241.0 and at.z < -105.0:
					canopy *= 1.22
				_plant("trees" if broadleaf else "ridge_pine", at, canopy, rng.randf_range(.74, 1.10), rng)
	# Plant in the sheltered pockets behind the sea wall and uphill of the cottages.
	# The gaps leave a view of the water and preserve the approach to each pullout.
	for pocket: Vector3 in [Vector3(37, -1, 2.95), Vector3(49, -1, 2.65),
			Vector3(60, -1, 2.8), Vector3(67, 1, 4.0), Vector3(99, 1, 4.3),
			Vector3(113, 1, 3.3), Vector3(133, 1, 2.55), Vector3(149, 1, 3.6)]:
		for index: int in 5:
			var at := _roadside(path, pocket.x + index * 1.31 - 2.9,
				pocket.y * (half + pocket.z + rng.randf_range(.14, .86)))
			_plant("seed_grass" if index % 3 else "bramble", at,
				rng.randf_range(.52, .95), rng.randf_range(.73, 1.03), rng)
	# Exposed bedding above the sea wall and loose stone at the foot of the cut.
	for along: int in range(51, 171, 6):
		var brow := _roadside(path, along, -(half + rng.randf_range(10.6, 20.0)))
		if brow.y > 1.9 and brow.y < path.sample(along).y - 1.8:
			_plant("crag", brow - Vector3.UP * .73, rng.randf_range(4.6, 7.8), .51, rng)
		for offset: float in [9.6, 12.7, 18.0]:
			var cut := _roadside(path, along + rng.randf_range(-2.0, 2.0), half + offset)
			_plant("shingle" if offset < 11 else "rock", cut, rng.randf_range(2.0, 4.5), .75, rng)
	# Wave-cut ledges at the opposite bluff catch the low morning light.
	for x: int in range(4498, 4684, 8):
		var shore := Vector3.ZERO
		for z: int in range(-497, -104, 3):
			var y: float = _world.height_at(x, z)
			if y > .95:
				shore = Vector3(x, y, z)
				break
		if shore == Vector3.ZERO:
			continue
		var swell := .5 + .5 * sin(x * .11)
		if x % 16 == 2:
			_plant("reef", Vector3(shore.x-2.8,.10,shore.z-1.55),6.8+swell*2.0,.47,rng)
		_plant("reef", Vector3(shore.x, -.23, shore.z - lerpf(3.2, 10.0, swell)),
			rng.randf_range(3.1, 8.2), .59, rng)
		if swell > .38:
			_plant("reef", Vector3(shore.x + 1.7, -.78, shore.z - 14.0),
				rng.randf_range(2.5, 6.1), .46, rng)
		for shelf: float in [2.6, 7.9, 13.1]:
			var toe := shore + Vector3(rng.randf_range(-2.0, 2.0), 0.0, shelf)
			toe.y = _world.height_at(toe.x, toe.z) - .67
			var span := rng.randf_range(4.8, 10.4) if x >= 4550 else rng.randf_range(2.9, 5.1)
			_plant("crag" if shelf < 8.0 else "rock", toe, span, .66, rng)
	# Separate taller silhouettes near the camera from the mass of the far forest.
	for specimen: Vector3 in [Vector3(50, 13, 7.6), Vector3(64, 14, 8.9), Vector3(79, 20, 10.8),
			Vector3(106, 17, 9.8), Vector3(117, 14, 7.3), Vector3(129, 19, 8.4),
			Vector3(152, 24, 10.2), Vector3(164, 23, 9.7)]:
		var foot := _roadside(path, specimen.x, half + specimen.y)
		_plant("trees", foot, specimen.z, .91, rng)
	for shelf: Vector3 in [Vector3(106, 12, 11), Vector3(120, 13, 10),
			Vector3(134, 16, 12), Vector3(151, 16, 10)]:
		var cut := _roadside(path, shelf.x, half + shelf.y)
		_plant("crag", cut - Vector3.UP * .8, shelf.z, .83, rng)
		for n: int in 3:
			var pocket := _roadside(path, shelf.x + n * 2.2 - 2.2, half + shelf.y - 3.8)
			_plant("bramble" if n % 2 == 0 else "shingle", pocket, rng.randf_range(1.1, 2.5), .79, rng)

func _redbay_reefs() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 48092
	for x in range(3490,3730,9):
		var shore: float = preload("res://scripts/east_routes.gd").south_shore(x)
		var previous: float = _world.height_at(x,shore-45.0)
		for offset in range(-42,49,3):
			var height: float = _world.height_at(x,shore+offset)
			if previous > 0.0 and height <= 0.0:
				var waterline := shore+offset-3.0+3.0*previous/(previous-height)
				_plant("reef",Vector3(x,-.19,waterline+1.4),rng.randf_range(3.2,7.3),.51,rng)
				if rng.randf() < .64:
					_plant("reef",Vector3(x+2.1,-.72,waterline+5.0),rng.randf_range(3.4,5.1),.42,rng)
				break
			previous = height

func _cape_surf() -> PackedVector2Array:
	var shore := PackedVector2Array()
	var ribbon := SurfaceTool.new()
	ribbon.begin(Mesh.PRIMITIVE_TRIANGLES)
	var previous := Vector2.ZERO
	var shelf_rng := RandomNumberGenerator.new()
	shelf_rng.seed = 10192
	const START_X := 4394
	for x: int in range(START_X, 4670, 2):
		var edge := Vector2.ZERO
		var upper: float = _world.height_at(x, -98.0)
		for z: int in range(-100, -352, -2):
			var lower: float = _world.height_at(x, z)
			if upper > 0.0 and lower <= 0.0:
				edge = Vector2(x, lerpf(z, z + 2.0, inverse_lerp(lower, upper, 0.0)))
				break
			upper = lower
		if edge != Vector2.ZERO and previous != Vector2.ZERO and absf(edge.y - previous.y) < 5.5:
			shore.append(edge)
			var outward := Vector2(edge.y - previous.y, previous.x - edge.x).normalized()
			if (x-START_X) % 18 == 4 and x < 4550:
				var toe := edge+outward*(2.8+1.3*sin(x*.19))
				_plant("reef",Vector3(toe.x,.04,toe.y),shelf_rng.randf_range(6.5,9.2),2.65,shelf_rng)
				toe += outward*4.5+Vector2(outward.y,-outward.x)*2.3
				_plant("reef",Vector3(toe.x,-.10,toe.y),shelf_rng.randf_range(3.4,5.0),1.95,shelf_rng)
			var a := previous - outward * .55
			var b := edge - outward * .55
			var c := previous + outward * 6.3
			var d := edge + outward * 6.3
			var corners := [a, b, c, d]
			for vertex: int in [0, 1, 2, 1, 3, 2]:
				var at: Vector2 = corners[vertex]
				ribbon.set_normal(Vector3.UP)
				ribbon.set_uv(Vector2(at.x - START_X, float(vertex >= 2)))
				ribbon.add_vertex(Vector3(at.x - START_X, .055, at.y + 160.0))
		previous = edge
	var surf := MeshInstance3D.new()
	surf.name = "CapeBayBreakers"
	surf.mesh = ribbon.commit()
	surf.position = Vector3(START_X, 0, -160)
	surf.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	surf.visibility_range_end = 690.0
	surf.material_override = ShaderMaterial.new()
	surf.material_override.shader = SHORE_BREAK
	surf.material_override.set_shader_parameter("run_length", 276.0)
	# The ocean is also a transparent pass because it samples the depth buffer.
	surf.material_override.render_priority = 1
	add_child(surf)
	return shore

func _approach_hillside(path: Network.Path, half: float) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 311516
	# Set the ledges into the existing hillside. Leave both the sign and the
	# café's driveway open, including their sightlines from the approaching lane.
	for bed: Vector3 in [Vector3(37, 17, 7), Vector3(45, 20, 10), Vector3(53, 22, 9),
			Vector3(73, 28, 12), Vector3(84, 34, 14), Vector3(97, 38, 13),
			Vector3(113, 37, 15), Vector3(131, 32, 13), Vector3(148, 38, 9)]:
		var ledge := _roadside(path, bed.x, half + bed.y)
		_plant("crag", ledge + Vector3.DOWN * .33, bed.z, .65, rng)
		for pocket: int in 8:
			var close := _roadside(path, bed.x + rng.randf_range(-6.8, 6.8),
				half + bed.y + rng.randf_range(-5.3, 8.3))
			_plant("bramble" if pocket % 3 != 0 else "shingle", close,
				rng.randf_range(1.6, 3.9), rng.randf_range(.65, 1.04), rng)
	for station: int in range(29, 161, 4):
		var cover := smoothstep(-.38, .74, sin(station * .073) + .41 * cos(station * .29))
		for row: int in 6:
			if rng.randf() > .35 + cover * .5:
				continue
			var at := _roadside(path, station + rng.randf_range(-2.2, 2.2),
				half + 12.2 + row * 7.8 + rng.randf_range(-3.6, 3.6))
			var broadleaf := row < 2 or rng.randf() < .31
			_plant("trees" if broadleaf else "shore_pine", at, rng.randf_range(3.7, 7.9),
				rng.randf_range(.68, 1.07), rng)
		# Low forage and boulders show through between the tree groups.
		for clump: int in ceili(2.0 + cover * 5.0):
			var near := _roadside(path, station + rng.randf_range(-2.7, 2.7),
				half + rng.randf_range(5.0, 14.2))
			_plant("bramble" if clump % 3 == 0 else "tussock", near,
				rng.randf_range(.82, 2.25), rng.randf_range(.71, 1.12), rng)

func _pilot_house(path: Network.Path, half: float) -> void:
	var porch := _frontage.build_pilot_house(path, half)
	var rng := RandomNumberGenerator.new()
	rng.seed = 83471
	# A mine-cut rock bank and a few canopies frame the road before the porch.
	# These stay behind the wall and end before the coffee pull-off.
	for edge: Vector3 in [Vector3(35, 7.2, 5.1), Vector3(41, 7.6, 6.9),
			Vector3(47, 6.5, 4.8), Vector3(52, 6.9, 4.1)]:
		var ledge := _roadside(path, edge.x, half + edge.y)
		_plant("crag", ledge, edge.z, .93, rng)
		var crown := _roadside(path, edge.x + 1.7, half + edge.y + 2.1)
		_plant("trees", crown, edge.z + 1.0, 1.16, rng)
	for tree: Vector3 in [Vector3(48.5, -6.7, 6.1), Vector3(57.9, -10.4, 8.6),
			Vector3(75.4, -12.5, 6.8), Vector3(78.7, 15.1, 7.2)]:
		var at := _roadside(path, tree.x, (half + absf(tree.y)) * signf(tree.y))
		_plant("trees", at, tree.z, 1.27, rng)
	for station: int in range(34, 58, 2):
		for row: int in 2:
			var at := _roadside(path, station + rng.randf_range(-.75, .75),
				half + 3.9 + row * 1.4 + rng.randf_range(.1, .9))
			var kind := "bramble" if row == 1 or station % 4 == 0 else "tussock"
			_plant(kind, at, rng.randf_range(.84, 1.88), .87, rng)
	for bed: float in [-3.94, 3.94]:
		for x: float in [-.23, .17]:
			_plant("hydrangea", porch * Vector3(bed + x, .46, 4.0), .66, .76, rng, false)

	var yaw := atan2(porch.basis.z.x, porch.basis.z.z)
	for along: float in [-3.82, -1.25, 2.97]:
		var lens := porch * Vector3(along, 2.43, 2.80)
		_box(lens, Vector3(.14, .25, .15), _lamp_lens, yaw)
		_box(lens + Vector3.UP * .14, Vector3(.21, .067, .20), _steel, yaw)
		_box(lens - Vector3.UP * .145, Vector3(.19, .045, .18), _steel, yaw)
		# Spill across the pavement from a real source so the water film picks
		# highlights up as the camera moves past the building.
		var aim := path.sample(68.0 + along) + porch.basis.z * -1.5
		_light(lens + porch.basis.z * .12, aim, 4.1, 19.0, 56.0)
	for along: float in [61.7, 74.0]:
		var pier := _roadside(path, along, half + 3.01)
		var lens := pier + Vector3.UP * (1.29 if along < 63.0 else 1.11)
		_box(lens, Vector3(.18, .20, .18), _lamp_lens)
		_box(lens + Vector3.UP * .133, Vector3(.24, .07, .24), _steel)
		_light(lens, _roadside(path, along - 2.1, half - .65), 2.2, 11.1, 52.0)

func _meadow_banks(path: Network.Path, half: float, rng: RandomNumberGenerator, coast := false) -> void:
	var drifts: Array = [[20.0, 73.0, 1.0], [42.0, 71.0, -1.0], [122.0, 149.0, 1.0],
		[147.0, 182.0, -1.0], [191.0, 207.0, 1.0]] if not coast else [
		[18.0, 60.0, 1.0], [48.0, 89.0, -1.0], [76.0, 124.0, 1.0],
		[150.0, 210.0, -1.0], [204.0, 245.0, 1.0]]
	for drift: Array in drifts:
		for station: int in range(int(drift[0]), int(drift[1]), 2):
			var locality := .5 + .5 * cos(station * .35 + drift[2])
			for clump: int in (4 if locality > .30 else 2):
				var along := float(station) + rng.randf_range(-.95, .95)
				var near := half + (3.6 if coast or drift[2] > 0.0 else 4.15)
				var setback := near + rng.randf_range(.34, 6.8 + locality * 2.1)
				var at := _roadside(path, along, drift[2] * setback)
				_plant("seed_grass" if clump == 0 else "tussock", at, rng.randf_range(.51, 1.30),
					rng.randf_range(.76, 1.08), rng)
			if locality > .58 and station % 4 == 0:
				var at := _roadside(path, station, drift[2] * (half + rng.randf_range(7.1, 11.0)))
				_plant("bramble", at, rng.randf_range(1.8, 3.4), rng.randf_range(1.0, 1.41), rng)

func _rock_bank(path: Network.Path, half: float, rng: RandomNumberGenerator, side: float,
		first: int, last: int) -> void:
	for distance: int in range(first, last, 5):
		var scale_profile := sin(PI * inverse_lerp(first - 4.0, last + 4.0, distance))
		var offset := half + rng.randf_range(5.6, 8.9) + (1.0 - scale_profile) * 5.0
		var slope := _roadside(path, distance + rng.randf_range(-1.1, 1.1), offset * side)
		slope.y -= .30 * scale_profile
		_plant("shingle", slope, rng.randf_range(1.9, 4.7) * scale_profile, rng.randf_range(.59, .93), rng)
		var thicket := _roadside(path, distance + 2.5, (offset + 2.8) * side)
		_plant("shrub", thicket, rng.randf_range(1.3, 2.6), .65, rng)

func _wooded_ridges(rng: RandomNumberGenerator) -> void:
	for ridge: Array in RoadData.BEACON_RIDGES:
		var center: Vector2 = ridge[0]
		var span: Vector2 = ridge[1]
		for row: int in range(-10, 11):
			for column: int in range(-10, 11):
				var offset := Vector2(column, row) * 8.8 + Vector2(rng.randf_range(-3.2, 3.2),
					rng.randf_range(-3.2, 3.2))
				var grove := .56 + .33 * sin(row * .47 + column * .32) + .15 * sin(column * .92 - row * .83)
				if (offset / span).length_squared() > .93 or rng.randf() > grove:
					continue
				var flat := center + offset.rotated(float(ridge[3]))
				var at := Vector3(flat.x, _world.height_at(flat.x, flat.y), flat.y)
				if at.y < 26.2:
					continue
				if grove < .36 and (row + column * 3) % 5 == 0:
					at.y -= .32
					_plant("crag", at, rng.randf_range(4.9, 8.4), .65, rng)
				else:
					var pine := rng.randf() < .73
					_plant("ridge_pine" if pine else "trees", at, rng.randf_range(3.7, 7.0) if pine else
						rng.randf_range(6.1, 10.0), rng.randf_range(.72, 1.23), rng)

func _roadside(path: Network.Path, station: float, offset: float) -> Vector3:
	var forward := Network.planar(path.direction(station)).normalized()
	var at := path.sample(station) + forward.cross(Vector3.UP) * offset
	at.y = _world.height_at(at.x, at.z)
	return at

func _plant(kind: String, at: Vector3, width: float, height_scale: float, rng: RandomNumberGenerator,
		check_lots := true) -> void:
	if at.y < (-1.2 if kind == "reef" else -.35) or width < .15:
		return
	var radius := 1.25 if kind in ["trees", "pine", "shore_pine", "ridge_pine"] else .52 * width
	if _blocked_plant(Vector2(at.x, at.z), radius, check_lots):
		return
	if not _placements.has(kind):
		_placements[kind] = {}
	var cell := Vector2i(floori(at.x / CELL), floori(at.z / CELL))
	var buckets: Dictionary = _placements[kind]
	if not buckets.has(cell):
		buckets[cell] = []
	var size := Vector3(width, width * height_scale, width)
	var basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled_local(size)
	var weathered := Color("#969d83") if kind in ["trees", "pine", "shore_pine", "ridge_pine"] else Color("#a69f7f")
	var tint := Color.WHITE.lerp(weathered, rng.randf_range(.04, .46))
	at.y -= width * .18 if kind == "crag" else minf(.13, .037 * width)
	buckets[cell].append([Transform3D(basis, at), tint])

func _blocked_plant(flat: Vector2, radius: float, check_lots: bool) -> bool:
	if _cafe_clearance.has_area() and _cafe_clearance.grow(radius).has_point(flat):
		return true
	if check_lots and _frontage.clearance_at(flat, radius):
		return true
	for road: Dictionary in _road_bounds:
		if not road.bounds.has_point(flat):
			continue
		var points: PackedVector3Array = road.points
		var margin := float(road.edge) + .48 + radius
		for index: int in range(1, points.size()):
			var start := Vector2(points[index - 1].x, points[index - 1].z)
			var end := Vector2(points[index].x, points[index].z)
			if flat.distance_squared_to(Geometry2D.get_closest_point_to_segment(flat, start, end)) < margin * margin:
				return true
	return false

func _flush_plants() -> void:
	for kind: String in _placements:
		var model: Node3D
		if kind in ["pine", "shore_pine", "ridge_pine"]:
			model = _frontage.make_pine(kind == "shore_pine", kind == "ridge_pine")
		elif kind in ["tussock", "seed_grass"]:
			model = _frontage.make_tussock(kind == "seed_grass")
		elif kind in ["bramble", "shrub", "hydrangea"]:
			model = _frontage.make_bramble(kind != "bramble", kind == "hydrangea")
		else:
			var scene: PackedScene = ASSETS[kind]
			model = scene.instantiate() as Node3D
		var pieces := model.find_children("*", "MeshInstance3D", true, false)
		if pieces.is_empty():
			model.free()
			continue
		# Rock and plant scans contain alternative meshes next to one another.
		# Use one variant per species and keep the tree trunk and canopy together.
		if kind == "grass":
			pieces = [model.find_child("grass_bermuda_01_medium_c", true, false)]
		elif kind not in ["trees", "pine"]:
			pieces = [pieces[0]]
		var transforms: Array[Transform3D] = []
		var bounds := AABB()
		for piece: MeshInstance3D in pieces:
			var transform := piece.transform
			var parent := piece.get_parent() as Node3D
			while parent != model:
				transform = parent.transform * transform
				parent = parent.get_parent() as Node3D
			var piece_bounds := transform * piece.get_aabb()
			bounds = piece_bounds if transforms.is_empty() else bounds.merge(piece_bounds)
			transforms.append(transform)
		var center := bounds.get_center()
		center.y = bounds.position.y
		var unit := 1.0 / maxf(bounds.size.x, bounds.size.z)
		for index: int in pieces.size():
			var piece: MeshInstance3D = pieces[index]
			var finish := piece.material_override
			if kind == "reef":
				var source := piece.get_active_material(0) as StandardMaterial3D
				if source != null:
					var tidal := ShaderMaterial.new()
					tidal.shader = preload("res://assets/coast/tidal_rock.gdshader")
					tidal.set_shader_parameter("stone",source.albedo_texture)
					tidal.set_shader_parameter("relief",source.normal_texture)
					finish = tidal
			var offset := transforms[index]
			offset.origin -= center
			offset = offset.scaled(Vector3.ONE * unit)
			for cell: Vector2i in _placements[kind]:
				var batch: Array = _placements[kind][cell]
				var batch_at := Vector3((cell.x + .5) * CELL, 0.0, (cell.y + .5) * CELL)
				var meshes := MultiMesh.new()
				meshes.transform_format = MultiMesh.TRANSFORM_3D
				meshes.use_colors = true
				meshes.mesh = piece.mesh
				meshes.instance_count = batch.size()
				for instance: int in batch.size():
					var pose: Transform3D = batch[instance][0] * offset
					pose.origin -= batch_at
					meshes.set_instance_transform(instance, pose)
					meshes.set_instance_color(instance, batch[instance][1])
				var group := MultiMeshInstance3D.new()
				group.name = "Harbor_" + kind
				group.multimesh = meshes
				group.material_override = finish
				if kind == "reef":
					group.lod_bias = .32
				group.position = batch_at
				group.visibility_range_end = float({"grass": 125, "shrub": 185, "bramble": 178, "hydrangea": 130,
					"tussock": 166, "seed_grass": 159, "shingle": 160, "salal": 142, "rock": 380, "reef": 370,
					"crag": 390, "trees": 440, "pine": 590, "shore_pine": 380, "ridge_pine": 590}[kind])
				group.visibility_range_end_margin = 35.0
				if kind in ["grass", "tussock", "seed_grass", "shingle", "shrub", "hydrangea", "reef"]:
					group.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					if kind != "reef":
						group.layers = preload("res://scripts/ride_mirrors.gd").VERGE_DETAIL_LAYER
				add_child(group)
		model.free()

func _build_cafe(path: Network.Path, half: float) -> void:
	var station := CAFE_DISTANCE
	var forward := Network.planar(path.direction(station)).normalized()
	var side := forward.cross(Vector3.UP)
	var at := _roadside(path, station, half + 12.9)
	var front := (-side * .92 - forward * .38).normalized()
	var rotation := Basis(Vector3.UP, atan2(-front.z, front.x))
	var model := STATION.instantiate() as Node3D
	model.name = "BreakwaterCoffee"
	model.transform = Transform3D(rotation, at + Vector3.UP * .06)
	add_child(model)
	if _world.world_life != null:
		_world.world_life.add_coffee(model.global_transform)
	for piece: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		var material := piece.get_active_material(0) as StandardMaterial3D
		if material == null:
			continue
		var finish := material.resource_name
		if finish in ["Recessed cafe glass", "Upper cafe glass"]:
			var glass := ShaderMaterial.new()
			glass.shader = WINDOWS
			glass.set_shader_parameter("glass_color", material.albedo_color)
			glass.set_shader_parameter("floor_height", model.global_position.y)
			glass.set_shader_parameter("bright_spot", 2.20 if finish == "Recessed cafe glass" else 4.93)
			piece.material_override = glass
			piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_cafe_glazing.append(glass)
		elif finish == "Breakwater low-iron glazing":
			_exterior_glass = ShaderMaterial.new()
			_exterior_glass.shader = GLAZING
			piece.material_override = _exterior_glass
			piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		elif finish == "Salt-stained lime plaster":
			piece.material_override = _masonry(material.albedo_color, PLASTER, .48, .81, .0)
		elif finish in ["Rough stone and mortar", "Pale stone faces", "Deep stone faces", "Cast concrete"]:
			piece.material_override = _masonry(material.albedo_color, GRAVEL, .87, .9, .90)
		elif finish.begins_with("Baked roof tile "):
			piece.material_override = _masonry(material.albedo_color, PLASTER, 1.13, .48, 1.0)
		piece.visibility_range_end = 440.0
		piece.visibility_range_end_margin = 24.0
	# The walls stop the bike. The pull-off, shoulder and road all use the same ground collision.
	var collision := StaticBody3D.new()
	collision.name = "CoffeeExterior"
	collision.add_to_group("large_building")
	collision.position = Vector3(0.0, 1.84, 0.0)
	var collider := CollisionShape3D.new()
	var shell := BoxShape3D.new()
	shell.size = Vector3(8.11, 3.78, 14.15)
	collider.shape = shell
	collision.add_child(collider)
	model.add_child(collision)
	var slate := StandardMaterial3D.new()
	slate.albedo_color = Color("#354744")
	slate.roughness = .83
	var yaw := atan2(front.x, front.z)
	var face := model.to_global(Vector3(5.978, 2.64, 0.0))
	var sign := _box(face, Vector3(4.47, .35, .022), slate, yaw)
	_label(sign, "BREAKWATER COFFEE", 0.0, .0106)
	for menu_side: float in [-1.0, 1.0]:
		var menu := Label3D.new()
		menu.text = "ESPRESSO\n·   ·   ·\n6 AM – 8 PM"
		menu.font_size = 32
		menu.pixel_size = .00235
		menu.outline_size = 0
		menu.modulate = Color("#d6cfb8")
		menu.shaded = true
		menu.position = Vector3(5.987, .86, menu_side * 2.52)
		menu.basis = Basis(Vector3.UP, PI * .5) * Basis(Vector3.RIGHT, -.17)
		model.add_child(menu)
	for offset: float in [-6.63, -3.39, 3.39, 6.63]:
		var mount := model.to_global(Vector3(5.82, 2.56, offset))
		var lens := mount + front * .16
		_box(mount, Vector3(.20, .36, .13), _steel, yaw)
		_box(lens, Vector3(.14, .23, .15), _lamp_lens, yaw)
		for height: float in [-.13, .13]:
			_box(lens + Vector3.UP * height, Vector3(.19, .038, .18), _steel, yaw)
		_light(lens + front * .13, lens + front * 3.15 - Vector3.UP * 2.4, 3.5, 14.8, 54.0)
	for offset: float in [-5.90, -5.34, -4.80, 4.83, 5.37, 5.90]:
		var rng := RandomNumberGenerator.new()
		rng.seed = int((offset + 6.0) * 421.0)
		_plant("shrub", model.to_global(Vector3(5.84, 1.02, offset)), .62, .65, rng)
	_parking_apron(path, station, half, at)

func _masonry(tint: Color, texture: Texture2D, scale: float, grain: float, snow: float) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = MASONRY
	material.set_shader_parameter("plaster", tint)
	material.set_shader_parameter("stone", texture)
	material.set_shader_parameter("texture_scale", scale)
	material.set_shader_parameter("grain_strength", grain)
	material.set_shader_parameter("snow_exposure", snow)
	weather_materials.append(material)
	return material

func _parking_apron(path: Network.Path, station: float, half: float, center: Vector3) -> void:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var begin := half + .79
	var paved := 40
	var rows := 8
	var grid := PackedVector3Array()
	var inside := PackedVector2Array()
	var outside := PackedVector2Array()
	for step: int in range(paved + 1):
		var along := station + step - paved * .5
		var chord := .27 + (1.0 - smoothstep(8.0, 21.0, absf(along - station))) * 9.98
		for row: int in range(rows + 1):
			var across := float(row) / rows
			var point := _roadside(path, along, begin + chord * across)
			point.y += lerpf(.066, .012, smoothstep(.50, 1.0, across))
			grid.append(point - center)
			if row == 0:
				inside.append(Vector2(point.x, point.z))
			elif row == rows:
				outside.append(Vector2(point.x, point.z))
	outside.reverse()
	_parking_outline = inside + outside
	_parking_bounds = Rect2(inside[0], Vector2.ZERO)
	for point: Vector2 in _parking_outline:
		_parking_bounds = _parking_bounds.expand(point)
	for step: int in paved:
		for row: int in rows:
			var a := step * (rows + 1) + row
			var c := a + rows + 1
			for vertex: int in [a, c, a + 1, a + 1, c, c + 1]:
				surface.set_uv2(Vector2(float(vertex % (rows + 1)) / rows, 1.0))
				surface.add_vertex(grid[vertex])
	surface.generate_normals()
	var paving := _mesh(surface.commit(), center, _apron_material())
	paving.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	TireDynamics.add_tire_surface(paving, false)
	var paint := ShaderMaterial.new()
	paint.shader = PAVING
	paint.set_shader_parameter("surface_kind", 2)
	paint.set_shader_parameter("paint", Color("#d2c3a5"))
	weather_materials.append(paint)
	var lines := SurfaceTool.new()
	lines.begin(Mesh.PRIMITIVE_TRIANGLES)
	for bay_end: float in [station - 5.5, station - 2.35, station + .8, station + 3.95]:
		_apron_stripe(lines, path, center, Vector2(bay_end, half + 5.25), Vector2(bay_end + .09, half + 8.43))
	_apron_stripe(lines, path, center, Vector2(station - 5.52, half + 8.43), Vector2(station + 4.05, half + 8.53))
	var marking := _mesh(lines.commit(), center, paint)
	marking.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_cafe_clearance = Rect2(Vector2(center.x - 13.0, center.z - 23.0), Vector2(26.0, 46.0))

	for end: float in [station - 15.0, station + 15.0]:
		var at := _roadside(path, end, half + 4.15)
		var tangent := Network.planar(path.direction(end)).normalized()
		var yaw := atan2(-tangent.x, -tangent.z)
		var lamp_head := at + Vector3.UP * .81
		_box(at + Vector3.UP * .40, Vector3(.13, .80, .13), _steel)
		_box(lamp_head, Vector3(.11, .10, .11), _lamp_lens, yaw)
		_box(lamp_head + Vector3.UP * .066, Vector3(.155, .035, .155), _steel)
		_light(lamp_head + Vector3.UP * .10, _roadside(path, end, half + .8), .80, 6.0, 57.0)

	var sign_at := _roadside(path, station - 21.0, half + 2.7)
	var approach := Network.planar(path.direction(station - 21.0)).normalized()
	_box(sign_at + Vector3.UP * .85, Vector3(.052, 1.71, .052), _steel)
	var sign := _box(sign_at + Vector3.UP * 1.64, Vector3(.47, .49, .045), _steel,
		atan2(-approach.x, -approach.z) - .12)
	_label(sign, "P", .065, .012)
	_label(sign, "COFFEE", -.139, .0025)

func _apron_material() -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = PAVING
	material.set_shader_parameter("surface_kind", 4)
	material.set_shader_parameter("asphalt", preload("res://assets/surfaces/asphalt_02_color.jpg"))
	material.set_shader_parameter("gravel", GRAVEL)
	material.set_shader_parameter("scrub", preload("res://assets/coast/ground0_albedo.png"))
	weather_materials.append(material)
	return material

func _apron_stripe(lines: SurfaceTool, path: Network.Path, center: Vector3, first: Vector2, last: Vector2) -> void:
	var steps := Vector2i(maxi(1, ceili(last.x - first.x)), maxi(1, ceili(last.y - first.y)))
	for along: int in steps.x:
		for out: int in steps.y:
			var a := first + (last - first) * Vector2(float(along) / steps.x, float(out) / steps.y)
			var b := first + (last - first) * Vector2(float(along + 1) / steps.x, float(out + 1) / steps.y)
			for point: Vector2 in [a, Vector2(b.x, a.y), Vector2(a.x, b.y), Vector2(a.x, b.y), Vector2(b.x, a.y), b]:
				lines.set_normal(Vector3.UP)
				lines.add_vertex(_roadside(path, point.x, point.y) + Vector3.UP * .078 - center)

func _street_lamp(path: Network.Path, station: float, setback: float, side: float, tall: float) -> void:
	var base := _roadside(path, station, setback * side)
	var forward := Network.planar(path.direction(station)).normalized()
	var across := -forward.cross(Vector3.UP) * side
	var top := base + Vector3.UP * tall
	var head := top + across * 1.89
	_box(base + Vector3.UP * .14, Vector3(.44, .28, .45), _foundation)
	_member(base + Vector3.UP * .10, top, .078, _steel)
	_member(top - Vector3.UP * .24, top + across * .62, .043, _steel)
	_member(top + across * .62, head, .043, _steel)
	var yaw := atan2(-forward.x, -forward.z)
	_box(head + Vector3.UP * .046, Vector3(.59, .15, .29), _steel, yaw)
	_box(head - Vector3.UP * .052, Vector3(.43, .053, .20), _lamp_lens, yaw)
	_light(head - Vector3.UP * .09, path.sample(station) + forward * 2.6,
		9.0 if tall > 6.0 else 6.0, 27.0, 51.0)

func _light(at: Vector3, aim: Vector3, energy: float, reach: float, angle: float, specular := .90) -> SpotLight3D:
	var lamp := SpotLight3D.new()
	lamp.position = at
	lamp.light_color = Color("#ffd39d")
	lamp.light_specular = specular
	lamp.spot_range = reach
	lamp.spot_angle = angle
	lamp.spot_angle_attenuation = 1.52
	lamp.spot_attenuation = .80
	lamp.shadow_enabled = false
	_add_light(lamp, energy)
	lamp.look_at(aim, Vector3.UP)
	var height := clampf(at.y - float(_world.height_at(at.x, at.z)), .55, 7.0)
	var throw_xz := Vector3(aim.x - at.x, 0.0, aim.z - at.z).limit_length(height * .48)
	_cone_at(at, throw_xz + Vector3.DOWN * height, height)
	return lamp

func _cone_at(apex: Vector3, axis: Vector3, height: float) -> void:
	var direction := axis.normalized()
	var length := height / maxf(.1, -direction.y)
	var radius := height * .48
	var basis := Basis(Quaternion(Vector3.DOWN, direction)).scaled_local(Vector3(radius, length, radius))
	_cone_poses.append(Transform3D(basis, apex + direction * length * .5))

func _build_cones() -> void:
	if _cone_poses.is_empty():
		return
	var mesh := CylinderMesh.new()
	mesh.height = 1.0
	mesh.top_radius = .025
	mesh.bottom_radius = 1.0
	mesh.radial_segments = 16
	mesh.rings = 0
	mesh.cap_top = false
	mesh.cap_bottom = false
	_cone_finish.shader = LampVolume
	weather_materials.append(_cone_finish)
	_cones = LivingFX.make_batch("HarborLampCones", mesh, _cone_finish, _cone_poses, 0.0)
	add_child(_cones)
	_cone_poses.clear()

func _add_light(lamp: Light3D, energy: float) -> void:
	lamp.distance_fade_enabled = true
	lamp.distance_fade_begin = LAMP_FADE_BEGIN
	lamp.distance_fade_length = LAMP_FADE_LENGTH
	lamp.light_energy = 0.0
	lamp.hide()
	_lights[lamp] = energy
	add_child(lamp)

func _marker(at: Vector3, direction: Vector3) -> void:
	var yaw := atan2(-direction.x, -direction.z)
	_box(at + Vector3.UP * .42, Vector3(.09, .84, .10), _steel, yaw)
	_box(at + Vector3.UP * .76, Vector3(.10, .17, .11), _reflector, yaw)

func _welcome_sign(path: Network.Path, station: float, setback: float) -> void:
	var at := _roadside(path, station, setback)
	var direction := Network.planar(path.direction(station)).normalized()
	var right := direction.cross(Vector3.UP)
	var yaw := atan2(-direction.x, -direction.z) + deg_to_rad(12.0)
	var blue := StandardMaterial3D.new()
	blue.albedo_color = Color("#254951")
	blue.roughness = .78
	_box(at + Vector3.UP * .29, Vector3(4.85, .58, 1.22), _foundation, yaw)
	_box(at + Vector3.UP * .56, Vector3(4.98, .16, 1.31), _steel, yaw)
	for side: float in [-1.0, 1.0]:
		_box(at + right * (side * 1.93) + Vector3.UP * .98, Vector3(.16, 1.02, .18), _steel, yaw)
	var panel := _box(at + Vector3.UP * 1.42, Vector3(4.19, .99, .16), blue, yaw)
	_label(panel, "BEACON HARBOR", .13, .014)
	_label(panel, "PORT DISTRICT", -.26, .007)

func _label(panel: MeshInstance3D, message: String, height: float, size: float) -> void:
	var label := Label3D.new()
	label.position = Vector3(0, height, panel.mesh.get_aabb().size.z * .5 + .009)
	label.text = message
	label.font_size = 32
	label.pixel_size = size
	label.outline_size = 0
	label.modulate = Color("#eee3c9")
	label.shaded = true
	panel.add_child(label)

func _member(from: Vector3, to: Vector3, radius: float, material: Material) -> void:
	var span := to - from
	var mesh := CylinderMesh.new()
	mesh.radial_segments = 9
	mesh.rings = 0
	mesh.height = span.length()
	mesh.top_radius = radius * .72
	mesh.bottom_radius = radius
	var instance := _mesh(mesh, from.lerp(to, .5), material)
	instance.basis = Basis(Quaternion(Vector3.UP, span.normalized()))

func _box(at: Vector3, size: Vector3, material: Material, yaw := 0.0) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var instance := _mesh(mesh, at, material)
	instance.rotation.y = yaw
	return instance

func _mesh(mesh: Mesh, at: Vector3, material: Material) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.position = at
	instance.material_override = material
	add_child(instance)
	return instance
