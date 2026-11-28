extends SceneTree

const Demo = preload("res://ride_demo.tscn")
const OLD_ORIGIN := Vector2(896, -1152)
const OLD_TILES := Vector2i(56, 18)
const OLD_CITY_COUNT := 5
const OLD_ATLAS_COUNT := 77
const OLD_STAMP_COUNT := 42
const OLD_PASSENGER_COUNT := 10
const CITY_IDS := ["snowcrest_pass", "emerald_bay", "redrock_canyon"]
const EXPRESSWAY := ["i61_ironwood_viaduct", "i61_canyon_west", "i61_canyon_east"]
const LEGACY_DIGESTS := {
	"ground": "f575b9cb0cd3c1cd88f5e839304784c42af164949df1b61c18b7814756efeb7a",
	"island": "f1c0144f2f0951383271549dbd5e5681c7ac3f9a040601a5ac53856a2f64f6e3",
	"routes": "c3fcbd211c66fa716b92255997fc69c5dd75d3fefd9d2324d1457379377b9b76",
	"places": "1a7d55e55f64bb46013ed7fd6cdb11b4c5b3b531855bf2213b030b83bb582e37",
	"cities": "e21692fb35e88e58e0eda9a4d8a3e10add3d0c3ba7d9e57b3a890510d2fa102e",
}

var demo: Node3D
var failures := PackedStringArray()
var metrics := {}

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	demo = Demo.instantiate()
	root.add_child(demo)
	demo.set_physics_process(false)
	await physics_frame
	metrics.legacy = _legacy_data()
	for key: String in LEGACY_DIGESTS:
		_check(metrics.legacy.get(key) == LEGACY_DIGESTS[key], "旧版数据逐点一致 · " + key)
	_check(metrics.legacy.atlas_count == OLD_ATLAS_COUNT, "全部 77 个原地图地点保留")
	_check(metrics.legacy.stamps == OLD_STAMP_COUNT, "全部 42 个路书章保留")
	_check(metrics.legacy.passenger_stops == OLD_PASSENGER_COUNT, "全部 10 个载客站保留")
	_check_world()
	_check_roads()
	await _check_atlas()
	metrics.failures = failures
	print("PACK_O ", JSON.stringify(metrics))
	demo.queue_free()
	await process_frame
	quit(0 if failures.is_empty() else 1)

func _check_world() -> void:
	var world: Node3D = demo.world
	var mainland: Node3D = world.mainland
	var original_area: float = OLD_TILES.x * OLD_TILES.y * mainland.TILE ** 2 / 1e6
	var area: float = mainland.TILES.x * mainland.TILES.y * mainland.TILE ** 2 / 1e6
	metrics.grid = {"old_km2": original_area, "km2": area, "ratio": area / original_area,
		"west_to_east_m": mainland.GRID_ORIGIN.x + mainland.TILES.x * mainland.TILE + 740.0}
	_check(area >= 37.0 and area / original_area >= 2.25, "大陆网格面积达到扩容目标")
	_check(mainland._build_tile(0, 0) == null, "深海空瓦片直接跳过")
	_check(world.regional.cities.size() == 8, "完整注册八座城市")
	metrics.city_centers = {}
	for city: Dictionary in world.regional.cities.slice(OLD_CITY_COUNT):
		var at: Vector3 = city.center
		var flat := Vector2(at.x, at.z)
		_check(city.id in CITY_IDS and world.region_name(at) == city.title, "小地图识别 " + city.title)
		_check(world.regional.bounds.has_point(flat) and not world.outside_world(at), "城市在世界边界内 · " + city.title)
		_check(absf(world.height_at(at.x, at.z) - at.y) < .05, "城市平台与设计海拔一致 · " + city.title)
		metrics.city_centers[city.id] = [at.x, at.y, at.z]
	_check(metrics.city_centers.size() == CITY_IDS.size(), "三个边疆城市 ID 互不重复")

func _check_roads() -> void:
	var world: Node3D = demo.world
	var space: PhysicsDirectSpaceState3D = world.get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.new()
	query.exclude = [demo.bike.get_rid()]
	query.collision_mask = demo.bike.collision_mask
	var length := 0.0
	var intercity_length := 0.0
	var span := 0.0
	var ocean_crossing := 0.0
	var probes := 0
	var unsafe := 0
	var max_grade := 0.0
	var grade_point := Vector3.ZERO
	var min_height := INF
	var max_floor_gap := 0.0
	var first_unsafe := []
	var route_grades := {}
	for segment: Dictionary in world.regional.segments:
		if not segment.get("frontier", false):
			continue
		var points: PackedVector3Array = segment.points
		var segment_length := _length(points)
		var segment_grade := 0.0
		length += segment_length
		if not segment.city:
			intercity_length += segment_length
		if segment.id in EXPRESSWAY:
			span += points[-1].x - points[0].x
			_check(is_equal_approx(points[0].z, points[-1].z), "极速直道保持同一轴线 · " + segment.id)
		for index: int in points.size():
			var at := points[index]
			var previous := points[maxi(0, index - 1)]
			var next := points[mini(points.size() - 1, index + 1)]
			var side := (next - previous).slide(Vector3.UP).normalized().cross(Vector3.UP)
			min_height = minf(min_height, at.y)
			if index > 0:
				var delta := at - previous
				var grade := absf(delta.y) / maxf(.001, delta.slide(Vector3.UP).length())
				segment_grade = maxf(segment_grade, grade)
				if grade > max_grade:
					max_grade = grade
					grade_point = at
				if segment.id == "i86_emerald_bridge" and world.mainland.height_at(at.x, at.z) < 0.0:
					ocean_crossing += delta.length()
			var lane_offset: float = minf(float(segment.width) * .33, float(segment.lane_width) * .5
				+ float(segment.median_width) * .5)
			var offsets: Array = [-lane_offset, lane_offset] if float(segment.get("median_width", 0.0)) > 0.0 \
				else [-lane_offset, 0.0, lane_offset]
			for offset: float in offsets:
				var sample := at + side * offset
				sample.y = world.height_at(sample.x, sample.z)
				var hit := _ray(space, query, sample)
				var gap := INF
				var body := ""
				if not hit.is_empty():
					gap = absf(hit.position.y - sample.y)
					body = str(hit.collider.name)
					max_floor_gap = maxf(max_floor_gap, gap)
				probes += 1
				if gap > .18 or sample.y <= 0.0 or world.outside_world(sample) \
						or not (hit.collider.is_in_group("mainland_ground") or hit.collider.is_in_group("frontier_bridge")) \
						or hit.normal.y < .67:
					unsafe += 1
					if first_unsafe.size() < 12:
						first_unsafe.append([segment.id, str(sample), gap, body, str(hit.get("normal"))])
		if not segment.city:
			route_grades[segment.id] = segment_grade * 100.0
	_check(intercity_length >= 18000.0, "新增城际公路达到 18 公里")
	_check(span >= 3000.0, "铁木镇至峡谷东段保留 3 公里以上直道")
	_check(ocean_crossing >= 1000.0, "翡翠湾大桥海面跨越超过一公里")
	_check(max_grade < .24, "全部新路纵坡低于 24%%，最大 %.2f%% · %s" % [max_grade * 100.0, grade_point])
	_check(unsafe == 0, "公路中心与双向行车带无悬空或碰撞阻挡 · %s" % str(first_unsafe))
	metrics.roads = {"new_total_m": length, "new_intercity_m": intercity_length,
		"world_total_m": metrics.legacy.world_roads_m + length, "straight_m": span, "sea_crossing_m": ocean_crossing,
		"probes": probes, "unsafe": unsafe, "first_unsafe": first_unsafe,
		"max_grade_pct": max_grade * 100.0, "max_grade_point": str(grade_point), "min_height_m": min_height,
		"max_floor_gap_m": max_floor_gap, "route_grades_pct": route_grades}

func _check_atlas() -> void:
	var atlas: Control = demo.atlas
	demo.open_atlas()
	await process_frame
	var chart: Control = atlas.chart
	_check(atlas.places.size() >= 90, "地图收录至少 90 个可快速旅行地点")
	_check(chart.size.x >= chart.area.size.x * chart.zoom and chart.size.y >= chart.area.size.y * chart.zoom,
		"首次打开地图能总览整个世界")
	var contours := 0
	for point: Vector2 in chart._contour_major:
		if point.x > 8064.0:
			contours += 1
	_check(contours > 100, "边疆生成主要等高线")
	var sites := 0
	var landings := 0
	var max_arrival_gap := 0.0
	var space: PhysicsDirectSpaceState3D = demo.world.get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.new()
	query.exclude = [demo.bike.get_rid()]
	query.collision_mask = demo.bike.collision_mask
	for place: Dictionary in atlas.places:
		if not place.get("frontier", false):
			continue
		var at: Vector3 = place.at
		_check(chart.area.has_point(Vector2(at.x, at.z)), "制图范围包含 " + place.title)
		_check(not demo.navigation._path(demo.SPAWN, place).is_empty(), "从西岛可导航至 " + place.title)
		if place.has("city_id"):
			sites += 1
			_check(place.city_id in CITY_IDS, "地标归属正确 · " + place.title)
			await physics_frame
			for position: Vector3 in place.access:
				var ground_hit := _ray(space, query, position)
				_check(not ground_hit.is_empty() and ground_hit.collider.is_in_group("mainland_ground")
					and absf(ground_hit.position.y - position.y) < .05 and position.y > 0.0,
					"泊位进场全程贴地且净空 · " + place.title)
		demo.open_atlas()
		demo._fast_travel_to(place)
		_check(not atlas.visible and demo.bike.position.distance_to(at + Vector3.UP * .17) < .01,
			"快速旅行抵达指定泊位 · " + place.title)
		demo.set_physics_process(true)
		for frame: int in 25:
			await physics_frame
		demo.set_physics_process(false)
		var settled: Vector3 = demo.bike.position
		var gap := settled.y - at.y
		var landed: bool = demo.bike.is_on_floor() and gap >= -.05 and gap < .55 \
			and settled.distance_to(at) < 1.0 and not demo.world.outside_world(settled)
		_check(landed, "快速旅行真实物理落地 · %s（%.3f m）" % [place.title, gap])
		_check(demo.hud.regional_map and not demo.hud._regional_paths.is_empty(), "区域小地图含路网 · " + place.title)
		if place.has("city_id"):
			_check(demo.hud.region_text == demo.world.region_name(at), "区域小地图显示地名 · " + place.title)
		landings += int(landed)
		max_arrival_gap = maxf(max_arrival_gap, gap)
	_check(sites == 9, "三个边疆城市各收录三个独立地标")
	metrics.atlas = {"places": atlas.places.size(), "frontier_landmarks": sites, "frontier_landings": landings,
		"frontier_major_contour_vertices": contours, "max_landing_clearance_m": max_arrival_gap}

static func _ray(space: PhysicsDirectSpaceState3D, query: PhysicsRayQueryParameters3D, at: Vector3) -> Dictionary:
	query.from = at + Vector3.UP * 2.4
	query.to = at - Vector3.UP * .25
	return space.intersect_ray(query)

func _check(ok: bool, description: String) -> void:
	if not ok:
		failures.append(description)
		push_error(description)

func _legacy_data() -> Dictionary:
	var world: Node3D = demo.world
	var mainland: Node3D = world.mainland
	var ground := PackedFloat32Array()
	var start := Vector2i((OLD_ORIGIN - mainland.GRID_ORIGIN) / 4.0)
	for row: int in range(OLD_TILES.y * 32 + 1):
		var offset: int = (start.y + row) * mainland._height_columns + start.x
		for column: int in range(OLD_TILES.x * 32 + 1):
			ground.append(mainland._heights[offset + column])
	var island := PackedFloat32Array()
	for z: int in range(-740, 741, 8):
		for x: int in range(-740, 897, 8):
			island.append(world.height_at(x, z))
	var routes := []
	var distance := 0.0
	for route: Dictionary in world.routes:
		if route.get("frontier", false):
			continue
		var points: PackedVector3Array = route.points
		routes.append([route.id, route.width, route.dirt, points, route.get("joins", [])])
		distance += _length(points)
		if route.get("closed", false):
			distance += points[-1].distance_to(points[0])
	var places := []
	for place: Dictionary in demo.atlas.places:
		if place.get("frontier", false):
			continue
		places.append([place.get("id", ""), place.title, place.at, place.get("yaw", 0.0),
			place.get("access", PackedVector3Array()), place.get("road", -1)])
	var cities := []
	for city: Dictionary in world.regional.cities.slice(0, OLD_CITY_COUNT):
		cities.append([city.id, city.title, city.style, city.center, city.bounds])
	return {"ground": _digest(ground.to_byte_array()), "island": _digest(island.to_byte_array()),
		"routes": _digest(var_to_bytes(routes)), "places": _digest(var_to_bytes(places)),
		"cities": _digest(var_to_bytes(cities)), "atlas_count": places.size(),
		"stamps": demo.coast_tour.stops.size(), "passenger_stops": demo.passenger_jobs.terminals.size(),
		"world_roads_m": snappedf(distance, .01), "route_count": routes.size()}

static func _length(points: PackedVector3Array) -> float:
	var distance := 0.0
	for index: int in range(1, points.size()):
		distance += points[index - 1].distance_to(points[index])
	return distance

static func _digest(bytes: PackedByteArray) -> String:
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	hash.update(bytes)
	return hash.finish().hex_encode()
