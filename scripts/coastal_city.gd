extends RefCounted
## A compact, walkable-scale coastal town with continuous terrain collision.
const Dynamics = preload("res://scripts/ride_dynamics.gd")
const TownRoutes = preload("res://scripts/town_routes.gd")
const Planting = preload("res://assets/environment/roadside_planting.gd")
const APARTMENT = preload("res://assets/coast/city_apartment.glb")
const GLAZING = preload("res://assets/coast/town_glazing.gdshader")
const FRONTAGE_FINISH = preload("res://assets/coast/city_facade.gdshader")
const TOWN_WALLS := [Color("#b3a79b"), Color("#a5aca4"), Color("#beac98"), Color("#b1babc")]
const TOWN_SHOPS := [Color("#4c635d"), Color("#766050"), Color("#596e75"), Color("#74584d")]
const TOWN_ROOFS := [Color("#5b514b"), Color("#525957"), Color("#71675b"), Color("#4c5458")]
const LOOSE_PAVING := ["dirt", "quarry_dust", "cape_shingle", "east_gravel"]
const HARD_PAVING := ["asphalt", "sidewalk", "port_concrete", "valley_paving", "salt_quay_deck", "pilot_yard"]

static func build(world: Node3D) -> void:
 collision_patch(world)
 var road_x: float = world.Layout.road_point(asin(-140.0/555.0)).x
 var streets: Array = [
  [Vector2(250,-140),Vector2(road_x,-140)],
  [Vector2(250,-190),Vector2(392,-190)],
  [Vector2(250,-190),Vector2(250,-140)],
  [Vector2(322,-190),Vector2(322,-140)],
  [Vector2(392,-190),Vector2(392,-140)],
 ]
 var ids := ["town_main","town_north","town_west","town_center","town_east"]
 for index: int in range(streets.size()):
  var street: Array = streets[index]
  var from: Vector2=street[0]
  var to: Vector2=street[1]
  var points := PackedVector3Array()
  var sections: int = maxi(2,ceili(from.distance_to(to)/2.0))
  for i: int in range(sections+1):
   var p: Vector2=from.lerp(to,float(i)/sections)
   points.append(Vector3(p.x,world.height_at(p.x,p.y),p.y))
  var joins := []
  if index == 0:
   joins.append({"at":points[-1],"road":"island"})
  elif index >= 2:
   joins.append({"at":points[0],"road":"town_north"})
   joins.append({"at":points[-1],"road":"town_main"})
  world.routes.append({"id":ids[index],"points":points,"width":8.0,"dirt":false,"city":true,"joins":joins})
  road(world,points,10.2,"sidewalk",.045)
  road(world,points,8.0,"asphalt",.065)
  # Discontinuous centre lines read clearly without creating collision edges.
  for i: int in range(4,points.size()-3,8):
   road(world,PackedVector3Array([points[i],points[i+2]]),.11,"white",.085)
 _build_new_streets(world)
 var finishes := {}
 var shop_parts: Array = []
 for z: float in [-115.0,-164.0,-215.0]:
  for x: float in [275.0,300.0,345.0,370.0]:
   var h: float = world.height_at(x,z)
   var wrapper := Node3D.new()
   wrapper.name="TownBuilding"
   wrapper.position=Vector3(x,h,z)
   var height_scale: float = [1.0,0.82,1.10][(int(x/5.0)+int(absf(z)))%3]
   wrapper.scale.y=height_scale
   # Facades on the north side face south, toward the main town street.
   wrapper.rotation.y=PI if z == -115.0 else 0.0
   var style := posmod(roundi(x / 5.0) + roundi(z / 6.0), TOWN_WALLS.size())
   wrapper.set_meta("town_frontage_style", style)
   var facade := APARTMENT.instantiate()
   _town_finishes(world, facade, style, finishes)
   wrapper.add_child(facade)
   _shop_front(shop_parts, wrapper.transform, TOWN_SHOPS[style])
   _roof_services(shop_parts, wrapper.transform, TOWN_ROOFS[style], style)
   _facade_trim(shop_parts, wrapper.transform, TOWN_WALLS[style], TOWN_SHOPS[style], style)
   world.add_child(wrapper)
   var body := StaticBody3D.new()
   body.name="TownBuildingCollision"
   body.add_to_group("large_building")
   body.add_to_group("town_building")
   body.position=Vector3(x,h+4.5*height_scale,z)
   var col := CollisionShape3D.new()
   var box := BoxShape3D.new()
   box.size=Vector3(9.1,9.0*height_scale,9.7)
   col.shape=box
   body.add_child(col)
   world.add_child(body)
 _town_pocket_gardens(world, shop_parts)
 _flush_shop_fronts(world, shop_parts)
 # Lamps sit behind the sidewalk and light the curb and entrances.
 var lights := Node3D.new()
 lights.name = "TownStreetLights"
 world.add_child(lights)
 for z: float in [-134.0,-196.0]:
  for x: float in [265.0,310.0,340.0,380.0]:
   var at := Vector3(x,world.height_at(x,z),z)
   world.batch_box(Vector3(.12,4.2,.12),at+Vector3.UP*2.1,"dark")
   world.batch_box(Vector3(.7,.12,.27),at+Vector3.UP*4.15,"metal")
   var lamp := SpotLight3D.new()
   lamp.position = at + Vector3.UP * 4.062
   lamp.rotation = Basis.looking_at(Vector3(0, -4.1, -.97 if z == -134.0 else .97)).get_euler()
   lamp.light_color = Color("#efc59c")
   lamp.light_energy = 0.0
   lamp.light_specular = .55
   lamp.spot_range = 16.0
   lamp.spot_angle = 56.0
   lamp.distance_fade_enabled = true
   lamp.distance_fade_begin = 45.0
   lamp.distance_fade_length = 29.0
   lamp.hide()
   lights.add_child(lamp)
   world.town_lamps.append(lamp)
 # Marked crossings help the junctions read as streets instead of open asphalt.
 for cross_x: float in [250.0,322.0,392.0]:
  for cross_z: float in [-140.0,-190.0]:
   for stripe: int in range(6):
    var x: float=cross_x-5.5+stripe*.95
    var y: float=world.height_at(x,cross_z)+.105
    world.batch_box(Vector3(.55,.015,6.0),Vector3(x,y,cross_z),"white")
 # Low planters along the town street supply a little greenery without blocking traffic.
 for z: float in [-130.0,-200.0]:
  for x: float in [288.0,355.0]:
   var y: float=world.height_at(x,z)
   world.batch_box(Vector3(1.6,.55,1.1),Vector3(x,y+.275,z),"sand")
   world.batch_box(Vector3(1.45,.15,.95),Vector3(x,y+.59,z),"dark")
 var sign := Label3D.new()
 sign.text="海滨小镇  /  COAST TOWN"
 sign.font_size=52
 sign.pixel_size=.009
 sign.position=Vector3(405,world.height_at(405,-131)+2.7,-131)
 sign.rotation.y=PI*.5
 world.add_child(sign)

static func _town_finishes(world: Node3D, facade: Node, style: int, cache: Dictionary) -> void:
 for model: MeshInstance3D in facade.find_children("*", "MeshInstance3D", true, false):
  for index: int in model.mesh.get_surface_count():
   var source := model.get_active_material(index) as StandardMaterial3D
   if source == null:
    continue
   var name := source.resource_name
   if name not in ["modular_urban_apartments_facade_plaster", "modular_urban_apartments_facade_glass",
     "side and rear walls", "roof cap", "roof parapet", "entry canopy", "shop glazing", "shop door"]:
    continue
   var key := Vector2i(style, index)
   if not cache.has(key):
    if name in ["modular_urban_apartments_facade_glass", "shop glazing"]:
     var glazing := ShaderMaterial.new()
     glazing.shader = GLAZING
     glazing.set_shader_parameter("storefront", name == "shop glazing")
     if source.albedo_texture != null:
      glazing.set_shader_parameter("glazing_texture", source.albedo_texture)
     cache[key] = glazing
     world.town_glazing.append(glazing)
     model.set_surface_override_material(index, glazing)
     continue
    var finish := source.duplicate() as StandardMaterial3D
    match name:
     "entry canopy", "shop door":
      finish.albedo_color = TOWN_SHOPS[style]
      finish.roughness = .76
     "roof cap", "roof parapet":
      finish.albedo_color = TOWN_ROOFS[style].lightened(.13 if name == "roof parapet" else 0.0)
      finish.roughness = .82
     "side and rear walls":
      finish.albedo_color = TOWN_WALLS[style]
      finish.roughness = .85
     _:
      finish.albedo_color = finish.albedo_color.lerp(TOWN_WALLS[style], .48)
      finish.roughness = .85
    cache[key] = finish
   model.set_surface_override_material(index, cache[key])

static func _shop_front(parts: Array, frame: Transform3D, color: Color) -> void:
 var trim := Color("#c1b6a0")
 var iron := Color("#524e44")
 _shop_part(parts, frame, Vector3(0, 3.00, 6.04), Vector3(9.34, .27, .19), color)
 _shop_part(parts, frame, Vector3(0, 2.89, 6.16), Vector3(9.37, .074, .075), trim.darkened(.18))
 _shop_part(parts, frame, Vector3(0, .105, 5.70), Vector3(5.14, .23, 1.40), Color("#8f8573"))
 for x: float in [-4.07, 4.07]:
  _shop_part(parts, frame, Vector3(x, 1.49, 5.99), Vector3(.13, 2.91, .14), iron)
  _shop_part(parts, frame, Vector3(x, .145, 5.99), Vector3(.28, .32, .29), trim.darkened(.28))
 for x: float in [-2.20, -.72, .72, 2.20]:
  _shop_part(parts, frame, Vector3(x, 1.43, 5.104), Vector3(.09, 2.30, .105), iron)
 _shop_part(parts, frame, Vector3(0, 2.42, 5.16), Vector3(4.53, .14, .13), trim)
 for x: float in [-3.34, 3.32]:
  _shop_part(parts, frame, Vector3(x, .25, 6.20), Vector3(1.27, .51, .66), color.darkened(.27))
  _shop_part(parts, frame, Vector3(x, .52, 6.20), Vector3(1.31, .095, .72), trim.darkened(.31))

static func _shop_part(parts: Array, frame: Transform3D, at: Vector3, size: Vector3, color: Color,
  luminous := false) -> void:
 parts.append([frame * Transform3D(Basis.from_scale(size), at), Color(color, float(luminous))])

static func _facade_trim(parts: Array, frame: Transform3D, wall: Color, shop: Color, style: int) -> void:
 var stone := wall.lerp(Color("#ddcdb0"), .52)
 for side: float in [-1.0, 1.0]:
  _shop_part(parts, frame, Vector3(side * 4.65, 9.48, 0), Vector3(.22, .53, 10.07), wall)
  _shop_part(parts, frame, Vector3(side * 4.65, 9.78, 0), Vector3(.38, .14, 9.61), stone)
  _shop_part(parts, frame, Vector3(0, 9.93 if side < 0 else 9.78, side * 4.90),
   Vector3(9.67, .14, .42), stone)
 for y: float in [3.12, 6.06]:
  _shop_part(parts, frame, Vector3(0, y, 5.05), Vector3(9.43, .15, .32), stone)
  _shop_part(parts, frame, Vector3(0, y + .10, 5.13), Vector3(9.53, .065, .33), stone.lightened(.12))
 for floor_y: float in [3.75, 6.75]:
  for x: float in [-3.0, 0.0, 3.0]:
   _shop_part(parts, frame, Vector3(x, floor_y, 5.10), Vector3(2.07, .095, .40), stone)
 _shop_part(parts, frame, Vector3(0, 9.48, 4.90), Vector3(9.48, .53, .22), wall)
 var blade := Vector3(-3.91 if style % 2 == 0 else 3.91, 4.09, 5.68)
 for y: float in [-.67, .67]:
  _shop_part(parts, frame, blade + Vector3(0, y, -.23), Vector3(.108, .11, 1.04), shop.darkened(.36))
 _shop_part(parts, frame, blade, Vector3(.157, 1.70, .95), shop.darkened(.27))
 _shop_part(parts, frame, blade, Vector3(.187, 1.50, .78),
  Color("#efb778") if style % 2 == 0 else Color("#88cabe"), true)

static func _town_pocket_gardens(world: Node3D, parts: Array) -> void:
 for index: int in 4:
  var x: float = [267.4, 307.5, 340.0, 382.1][index]
  var z := -151.5 if index % 2 == 1 else -128.0
  var y: float = world.height_at(x, z)
  var yaw := PI if z < -140.0 else 0.0
  var frame := Transform3D(Basis(Vector3.UP, yaw), Vector3(x, y, z))
  var stone := Color("#8f8975").lerp(TOWN_WALLS[index], .39)
  var timber := Color("#695343").lerp(TOWN_SHOPS[index], .22)
  _shop_part(parts, frame, Vector3(0, .023, 0), Vector3(6.70, .091, 3.3), stone)
  _shop_part(parts, frame, Vector3(0, .057, .014), Vector3(6.27, .050, 2.91), stone.lightened(.14))
  _shop_part(parts, frame, Vector3(0, .028, -3.24), Vector3(2.15, .073, 3.6), stone.lightened(.10))
  for side: float in [-1.0, 1.0]:
   var edge := Vector3(2.48 * side, .18, .59)
   _shop_part(parts, frame, edge, Vector3(1.26, .29, 1.41), stone.darkened(.24))
   _shop_part(parts, frame, edge + Vector3.UP * .16, Vector3(1.32, .085, 1.48), stone.darkened(.07))
   _shop_part(parts, frame, Vector3(side * .77, .26, .48), Vector3(.097, .41, .43), timber.darkened(.48))
  for plank: int in 3:
   _shop_part(parts, frame, Vector3(0, .472, .27 + .16 * plank), Vector3(2.2, .084, .141), timber)
  for height: float in [.68, .86]:
   _shop_part(parts, frame, Vector3(0, height, .75), Vector3(2.16, .121, .073), timber)
  for side: float in [-1.0, 1.0]:
   _shop_part(parts, frame, Vector3(side * .78, .699, .785), Vector3(.074, .47, .074), timber.darkened(.48))

static func _roof_services(parts: Array, frame: Transform3D, roof: Color, style: int) -> void:
 var at := Vector3(-1.52 if style % 2 == 0 else 1.43, 9.46, -.56 + .32 * float(style))
 var housing := roof.lerp(Color("#a2a39a"), .46)
 _shop_part(parts, frame, at, Vector3(1.65, .47, 1.24), housing)
 _shop_part(parts, frame, at + Vector3.UP * .24, Vector3(1.72, .063, 1.30), housing.lightened(.13))
 for louvre: int in 4:
  _shop_part(parts, frame, at + Vector3(0, -.13 + louvre * .073, .627),
   Vector3(1.34, .039, .024), roof.darkened(.36))
 _shop_part(parts, frame, at + Vector3(1.10, -.09, -.26), Vector3(.83, .29, .51), housing.darkened(.19))
 _shop_part(parts, frame, at + Vector3(1.41, .085, -.26), Vector3(.33, .10, .59), housing.lightened(.10))
 if style != 1:
  var vent := Vector3(2.97 if style % 2 == 0 else -2.64, 9.62, -2.83)
  _shop_part(parts, frame, vent, Vector3(.41, .89, .45), roof)
  _shop_part(parts, frame, vent + Vector3.UP * .43, Vector3(.59, .081, .62), housing)

static func _flush_shop_fronts(world: Node3D, parts: Array) -> void:
 var origin := Vector3(322, 0, -163)
 var material := ShaderMaterial.new()
 material.shader = FRONTAGE_FINISH
 material.set_shader_parameter("surface_kind", 8)
 world.town_glazing.append(material)
 var batch := MultiMesh.new()
 batch.transform_format = MultiMesh.TRANSFORM_3D
 batch.use_colors = true
 batch.mesh = BoxMesh.new()
 batch.instance_count = parts.size()
 for index: int in parts.size():
  var pose: Transform3D = parts[index][0]
  pose.origin -= origin
  batch.set_instance_transform(index, pose)
  var tint: Color = parts[index][1]
  batch.set_instance_color(index, tint.srgb_to_linear())
 var frontage := MultiMeshInstance3D.new()
 frontage.name = "TownShopFronts"
 frontage.position = origin
 frontage.multimesh = batch
 frontage.material_override = material
 frontage.visibility_range_end = 238.0
 frontage.visibility_range_end_margin = 26.0
 world.add_child(frontage)

static func landscape(world: Node3D, planting: Planting) -> void:
 for z: float in [-129.0, -152.0, -178.0, -201.0]:
  for x: float in [261.5, 289.0, 311.0, 335.0, 358.0, 382.0]:
   var at := Vector2(x, z)
   if not planting.is_clear(at, 2.55):
    continue
   var ground := Vector3(x, world.height_at(x, z), z)
   var yaw := x * .078 + z * .21
   if posmod(roundi(x + z), 3) != 1:
    planting.add("broadleaf", ground - Vector3.UP * .07, 4.05, 5.1 + fposmod(x, 2.35), yaw, Color("#e1e5ca"))
   for side: float in [-1.0, 1.0]:
    var low := Vector2(x + side * 1.36, z + .66)
    if planting.is_clear(low, .9):
     var earth := Vector3(low.x, world.height_at(low.x, low.y) - .06, low.y)
     planting.add("scrub", earth, 1.36, .71, yaw + side, Color("#c4c7a5"))
 for index: int in 7:
  var x := 239.0 + index * 22.1
  var z := -13.0 + 4.0 * sin(index * 1.56)
  var at := Vector2(x, z)
  if planting.is_clear(at, 3.1):
   var y: float = world.height_at(x, z)
   planting.add("broadleaf", Vector3(x, y - .12, z), 4.5 + index % 3, 5.2 + index % 4,
    index * 1.51, Color("#ccd5b0"))
  var verge := at + Vector2(6.3, -3.6)
  if planting.is_clear(verge, 1.8):
   var y: float = world.height_at(verge.x, verge.y)
   planting.add("scrub", Vector3(verge.x, y - .12, verge.y), 2.8, 1.11,
    index * .85, Color("#bfc7a1"))
 for at: Vector2 in [Vector2(388, -92), Vector2(398, -69), Vector2(395, -47), Vector2(396, -26)]:
  if planting.is_clear(at, 3.3):
   var y: float = world.height_at(at.x, at.y)
   planting.add("pine", Vector3(at.x, y - .12, at.y), 4.0, 7.6 + fposmod(at.x, 2.2),
    at.y * .21, Color("#c8d4b0"))

static func _build_new_streets(world: Node3D) -> void:
 for route: Dictionary in world.town_routes.roads:
  var points: PackedVector3Array = route.points
  for i: int in points.size():
   var at := points[i]
   at.y = world.height_at(at.x, at.z)
   points[i] = at
  route.points = points
  world.routes.append(route)
  if route.id == TownRoutes.PAD_LANE:
   continue
  var rendered := points
  if route.id == TownRoutes.ENTRY:
   var end := 0
   while points[end].z < TownRoutes.PAD.position.y+.9:
    end += 1
   rendered = points.slice(0, end+1)
  if route.id == TownRoutes.PARK:
   var start := 0
   while points[start].x > TownRoutes.PAD.position.x-.2:
    start += 1
   rendered = points.slice(start-1)
  var shoulder := "dirt" if route.dirt else "sidewalk"
  road(world, rendered, route.width+2.1, shoulder, .032, 4)
  road(world, rendered, route.width, "dirt" if route.dirt else "asphalt", .068, 4)
  if not route.dirt:
   for i: int in range(4, rendered.size()-3, 7):
    road(world, rendered.slice(i,i+3), .12, "white", .091)

static func road(world: Node3D,points: PackedVector3Array,width: float,material: String,lift: float, strips: int = 1) -> MeshInstance3D:
 var surface := SurfaceTool.new()
 surface.begin(Mesh.PRIMITIVE_TRIANGLES)
 var length := 0.0
 var mainland: Node3D = world.mainland if "mainland" in world else null
 var is_paving := width >= 2.5 and (material in HARD_PAVING or material in LOOSE_PAVING)
 var can_drape := is_paving and mainland != null
 var draped := false
 for i: int in range(points.size()-1):
  var a: Vector3=points[i]
  var b: Vector3=points[i+1]
  var tangent_a := (b-points[maxi(0,i-1)]).normalized()
  var tangent_b := (points[mini(points.size()-1,i+2)]-a).normalized()
  var side_a := Vector3(tangent_a.z,0,-tangent_a.x).normalized()*width*.5
  var side_b := Vector3(tangent_b.z,0,-tangent_b.x).normalized()*width*.5
  var step: float=a.distance_to(b)
  var ground_aligned: bool = can_drape and mainland.contains_ground(a.x, a.z) \
   and mainland.contains_ground(b.x, b.z) and not mainland.on_deck(a.x,a.z) and not mainland.on_deck(b.x,b.z)
  draped = draped or ground_aligned
  for strip: int in range(strips):
   var left := float(strip)/strips
   var right := float(strip+1)/strips
   var vertices: Array[Vector3] = [a+side_a*(2*left-1),a+side_a*(2*right-1),b+side_b*(2*left-1),b+side_b*(2*right-1)]
   if not ground_aligned:
    for j: int in [0,1,2,1,3,2]:
     var p := vertices[j]
     p.y = world.height_at(p.x, p.z) + lift
     surface.set_uv(Vector2((right if j%2 else left)*width/4.0,(length+(step if j>=2 else 0.0))/4.0))
     surface.add_vertex(p)
    continue
   var quad := PackedVector4Array()
   for j: int in [0,1,3,2]:
    var p := vertices[j]
    quad.append(Vector4(p.x,p.z,(right if j%2 else left)*width/4.0,(length+(step if j>=2 else 0.0))/4.0))
   _drape_road_quad(surface, world, quad, lift, mainland.GRID_ORIGIN, mainland.STEP)
  length+=step
 surface.generate_normals()
 if draped:
  surface.index()
 var instance := MeshInstance3D.new()
 instance.name="TownStreet"
 instance.mesh=surface.commit()
 if material=="sidewalk":
  var pavement := StandardMaterial3D.new()
  pavement.albedo_color=Color("#6d706c")
  pavement.roughness=.95
  instance.material_override=pavement
 else:
  instance.material_override=world.mats[material]
 world.add_child(instance)
 if draped:
  instance.set_meta("draped_to_mainland", true)
 if is_paving:
  Dynamics.add_tire_surface(instance, material in LOOSE_PAVING)
 return instance

# Clip to the same grid and diagonal as MainlandGround. A single ribbon
# triangle spanning two terrain faces can otherwise dip into a crest.
static func _drape_road_quad(surface: SurfaceTool, world: Node3D, quad: PackedVector4Array,
  lift: float, origin: Vector2, step: float) -> void:
 var lower := Vector2(quad[0].x, quad[0].y)
 var upper := lower
 for vertex: Vector4 in quad:
  var flat := Vector2(vertex.x, vertex.y)
  lower = lower.min(flat)
  upper = upper.max(flat)
 var first := Vector2i(((lower - origin) / step).floor())
 var last := Vector2i(((upper - origin) / step).floor())
 for x: int in range(first.x, last.x + 1):
  for z: int in range(first.y, last.y + 1):
   var cell := origin + Vector2(x, z) * step
   var polygon := quad
   if lower.x < cell.x:
    polygon = _clip_road_polygon(polygon, Vector2.LEFT, -cell.x)
   if upper.x > cell.x + step:
    polygon = _clip_road_polygon(polygon, Vector2.RIGHT, cell.x + step)
   if lower.y < cell.y:
    polygon = _clip_road_polygon(polygon, Vector2.UP, -cell.y)
   if upper.y > cell.y + step:
    polygon = _clip_road_polygon(polygon, Vector2.DOWN, cell.y + step)
   var diagonal := cell.x + cell.y + step
   _emit_road_polygon(surface, world, _clip_road_polygon(polygon, Vector2.ONE, diagonal), lift)
   _emit_road_polygon(surface, world, _clip_road_polygon(polygon, -Vector2.ONE, -diagonal), lift)

static func _clip_road_polygon(polygon: PackedVector4Array, normal: Vector2, edge: float) -> PackedVector4Array:
 var clipped := PackedVector4Array()
 if polygon.size() < 3:
  return clipped
 var previous := polygon[-1]
 var before := Vector2(previous.x, previous.y).dot(normal) - edge
 for point: Vector4 in polygon:
  var offset := Vector2(point.x, point.y).dot(normal) - edge
  if (before <= 0.0) != (offset <= 0.0):
   clipped.append(previous.lerp(point, before / (before - offset)))
  if offset <= 0.0:
   clipped.append(point)
  previous = point
  before = offset
 return clipped

static func _emit_road_polygon(surface: SurfaceTool, world: Node3D, polygon: PackedVector4Array, lift: float) -> void:
 if polygon.size() < 3:
  return
 var base := polygon[0]
 var base_flat := Vector2(base.x, base.y)
 for index: int in range(1, polygon.size() - 1):
  var a := polygon[index]
  var b := polygon[index + 1]
  if absf((Vector2(a.x, a.y) - base_flat).cross(Vector2(b.x, b.y) - base_flat)) < .00001:
   continue
  for point: Vector4 in [base, a, b]:
   surface.set_uv(Vector2(point.z, point.w))
   surface.add_vertex(Vector3(point.x, world.height_at(point.x, point.y) + lift, point.y))

# Terrain3D can omit one 64-metre collision chunk in this region. This lower,
# terrain-shaped patch fills it and blends under the neighbouring ground.
static func collision_patch(world: Node3D) -> void:
 var surface := SurfaceTool.new()
 surface.begin(Mesh.PRIMITIVE_TRIANGLES)
 for x: int in range(170,258,2):
  for z: int in range(-256,-126,2):
   var points: Array[Vector3]=[]
   for p: Vector2 in [Vector2(x,z),Vector2(x,z+2),Vector2(x+2,z),Vector2(x+2,z+2)]:
    points.append(Vector3(p.x,world.height_at(p.x,p.y)-.035,p.y))
   for i: int in [0,1,2,2,1,3]: surface.add_vertex(points[i])
 surface.generate_normals()
 var shape := ConcavePolygonShape3D.new()
 shape.set_faces(surface.commit().get_faces())
 shape.backface_collision=true
 var body := StaticBody3D.new()
 body.name="TownTerrainCollisionPatch"
 var child := CollisionShape3D.new()
 child.shape=shape
 body.add_child(child)
 world.add_child(body)
