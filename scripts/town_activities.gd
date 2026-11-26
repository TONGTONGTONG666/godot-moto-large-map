extends Node3D

const Routes = preload("res://scripts/town_routes.gd")
const Tour = preload("res://scripts/coast_tour.gd")
const MARK := Color("#e4b77a")
const TASK := Color("#81e4e1")
const BAY_RADIUS := 4.5
const PARK_SPEED := 1.8

var sites: Array[Dictionary] = []
var target := -1
var elapsed := 0.0
var best := INF
var route := PackedVector3Array()
var _refresh := 0.0
var _navigator: Tour
var _font := SystemFont.new()
var _materials: Dictionary = {}

func setup(world: Node3D, tour: Tour) -> void:
	_navigator = tour
	_font.font_names = PackedStringArray(["Microsoft YaHei UI", "Microsoft YaHei"])
	world.mats["town_bay"] = _material(MARK)
	for spec: Dictionary in Routes.SITES:
		var access := PackedVector3Array(spec.access)
		for i: int in access.size():
			var at := access[i]
			at.y = world.height_at(at.x, at.z)
			access[i] = at
		var shop_at: Vector2 = spec.shop
		var shop := Vector3(shop_at.x, world.height_at(shop_at.x, shop_at.y), shop_at.y)
		_build_site(world, spec, access, shop)
		var road_index := 0
		for i: int in world.routes.size():
			if world.routes[i].id == spec.road:
				road_index = i
				break
		sites.append({"title": spec.title, "access": access, "at": access[-1], "road": road_index})
	_gateway(world, Vector2(322, -95), "海滨练习场", 10.8, 0.0, Color("#387f86"))
	_gateway(world, Vector2(180, -28), "松坡林地", 8.8, -1.04, Color("#62735a"))
	for at: Vector2 in [Vector2(224,-64), Vector2(69,32), Vector2(57,-54), Vector2(104,-75),
			Vector2(127,-79), Vector2(140,-108), Vector2(154,-122), Vector2(84,-19)]:
		var tree: Node3D = world.TREE.instantiate()
		tree.position = Vector3(at.x, world.height_at(at.x,at.y), at.y)
		tree.scale = Vector3.ONE * lerpf(.63, .98, fposmod(at.x*.37, 1.0))
		tree.rotation.y = at.x*.31
		add_child(tree)

func nearest(at: Vector3, radius: float = BAY_RADIUS) -> int:
	for i: int in sites.size():
		if at.distance_squared_to(sites[i].at) <= radius*radius:
			return i
	return -1

func action_text(index: int) -> String:
	if index == 0:
		return "取件" if target < 0 else "查看送件进度"
	if index == target:
		return "交接零件" if index == 1 else "送达补给"
	return "打开车库" if index == 1 else "停靠观景"

func interact(index: int, at: Vector3, speed: float, grounded: bool,
		swap_bike: Callable, show_view: Callable) -> String:
	if not grounded or speed >= PARK_SPEED:
		return "驶入金色停车位，停稳后再按 A"
	if index == 0:
		if target < 0:
			target = 1
			elapsed = 0.0
			_update_route(at)
			return "已取两件货 · 先到西街机车铺交接零件"
		return "送件进行中 · 下一站 "+String(sites[target].title)
	if index == target:
		if index == 1:
			target = 2
			_update_route(at)
			return "零件已签收 · 沿松坡碎石路去驿站"
		var finish := elapsed
		best = minf(best, finish)
		cancel()
		return "街区送件完成 · %.1f 秒　｜　最佳 %.1f 秒" % [finish, best]
	if index == 1:
		swap_bike.call()
		return "西街机车铺 · 已打开车库"
	show_view.call()
	return "松坡驿站 · 可沿碎石环线回练习场"

func step(delta: float, at: Vector3) -> void:
	if target < 0:
		return
	elapsed += delta
	_refresh -= delta
	if _refresh <= 0.0:
		_update_route(at)

func _update_route(at: Vector3) -> void:
	var stop := sites[target]
	route = _navigator.path_to(at, stop.road, stop.access)
	_refresh = .55

func cancel() -> void:
	target = -1
	elapsed = 0.0
	route.clear()

func _build_site(world: Node3D, spec: Dictionary, access: PackedVector3Array, shop: Vector3) -> void:
	var center := access[-1]
	var gravel: bool = spec.road == Routes.PARK
	var approach := access.duplicate()
	approach.append(center + (center-access[-2]).slide(Vector3.UP).normalized()*2.75)
	world.City.road(world, approach, 5.5, "dirt" if gravel else "asphalt", .088, 4)
	var bay := Rect2(Vector2(center.x-1.9, center.z-2.75), Vector2(3.8, 5.5))
	for x: float in [bay.position.x, bay.end.x]:
		world.City.road(world, PackedVector3Array([Vector3(x,0,bay.position.y),
			Vector3(x,0,bay.end.y)]), .12, "town_bay", .126)
	for z: float in [bay.position.y, bay.end.y]:
		world.City.road(world, PackedVector3Array([Vector3(bay.position.x,0,z),
			Vector3(bay.end.x,0,z)]), .12, "town_bay", .126)
	var paint := Color(spec.color)
	var timber := Color("#4c4943")
	var plaster := Color("#c3baaa")
	var sill := Color("#708184")
	var width := 7.3 if not gravel else 5.8
	var facing := 1.0 if center.z > shop.z else -1.0
	var yaw := 0.0 if facing > 0.0 else PI
	_box(shop+Vector3(0,.08,0), Vector3(width+.55,.24,5.8), sill)
	_box(shop+Vector3(0,1.28,-1.95*facing), Vector3(width,2.56,.48), plaster)
	for side: float in [-1.0, 1.0]:
		_box(shop+Vector3(side*width*.47,1.22,-.39*facing), Vector3(.38,2.44,3.0), plaster)
		_box(shop+Vector3(side*width*.44,1.17,2.33*facing), Vector3(.16,2.34,.19), timber)
		_box(shop+Vector3(side*width*.26,.61,-.14*facing), Vector3(width*.39,1.22,.63), paint)
		_box(shop+Vector3(side*width*.25,1.87,-1.68*facing), Vector3(width*.32,.66,.10), sill)
	_box(shop+Vector3(0,2.63,0), Vector3(width+.7,.24,5.28), paint)
	_box(shop+Vector3(0,2.91,.86*facing), Vector3(width*.77,.54,.23), timber)
	_sign(shop+Vector3(0,2.92,1.01*facing), spec.title, .008, Color("#f4ebd8"), yaw, 95.0)
	_sign(center+Vector3.UP*1.2, "停靠", .0055, MARK, 0.0, 29.0, true)
	var body := StaticBody3D.new()
	body.name = "TownServiceBuilding"
	body.add_to_group("large_building")
	body.position = shop + Vector3(0,1.05,-1.25*facing)
	var shape := BoxShape3D.new()
	shape.size = Vector3(width,2.1,2.1)
	var collider := CollisionShape3D.new()
	collider.shape = shape
	body.add_child(collider)
	add_child(body)

func _gateway(world: Node3D, at: Vector2, title: String, width: float, yaw: float, paint: Color) -> void:
	var center := Vector3(at.x, world.height_at(at.x,at.y), at.y)
	var right := Vector3.RIGHT.rotated(Vector3.UP,yaw)
	for side: float in [-1.0, 1.0]:
		var foot := center + right * side * width*.5
		foot.y = world.height_at(foot.x, foot.z)
		_box(foot+Vector3.UP*.19, Vector3(.54,.38,.56), Color("#8e9690"), yaw)
		_box(foot+Vector3.UP*1.98, Vector3(.22,3.9,.24), Color("#39484d"), yaw)
	_box(center+Vector3.UP*3.73, Vector3(width+.36,.66,.21), paint, yaw)
	for side: float in [-1.0, 1.0]:
		var face_yaw := yaw if side > 0 else yaw+PI
		_sign(center+Vector3.UP*3.73+Vector3.BACK.rotated(Vector3.UP,yaw)*side*.12,
			title, .011, Color("#f6eece"), face_yaw, 132.0)

func _box(at: Vector3, size: Vector3, tint: Color, yaw: float = 0.0) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	var body := MeshInstance3D.new()
	body.mesh = mesh
	body.position = at
	body.rotation.y = yaw
	body.material_override = _material(tint)
	body.visibility_range_end = 210.0
	add_child(body)

func _material(tint: Color) -> StandardMaterial3D:
	if not _materials.has(tint):
		var material := StandardMaterial3D.new()
		material.albedo_color = tint
		material.roughness = .77
		_materials[tint] = material
	return _materials[tint]

func _sign(at: Vector3, text: String, scale_px: float, tint: Color, yaw: float,
		distance: float, billboard: bool = false) -> void:
	var sign := Label3D.new()
	sign.text = text
	sign.font = _font
	sign.font_size = 48
	sign.pixel_size = scale_px
	sign.modulate = tint
	sign.outline_size = 5
	sign.position = at
	sign.rotation.y = yaw
	sign.visibility_range_end = distance
	if billboard:
		sign.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	add_child(sign)
