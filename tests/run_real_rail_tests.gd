extends SceneTree
const Response = preload("res://scripts/coast_collision.gd")
var failures: Array[String] = []
var checks := 0
func _initialize() -> void: call_deferred("run")
func check(ok: bool, message: String) -> void:
 checks += 1
 if not ok:
  failures.append(message)
  push_error(message)
func run() -> void:
 var d = load("res://ride_demo.tscn").instantiate()
 root.add_child(d)
 await physics_frame
 d.set_physics_process(false)
 var pts: PackedVector3Array = d.world.curve.get_baked_points()
 var ray_count := 0
 var false_rails := 0
 var visible_rails := 0
 var first_rail := -1
 for i in range(10,pts.size()-10,20):
  var p: Vector3 = pts[i]
  var t: Vector3 = (pts[i+1]-pts[i-1]).normalized()
  var side := Vector3(t.z,0,-t.x).normalized()
  for direction in [-1,1]:
   var a: Vector3 = p + side * 2.0 * direction + Vector3.UP * .7
   var b: Vector3 = p + side * 6.3 * direction + Vector3.UP * .7
   var q := PhysicsRayQueryParameters3D.create(a,b,1)
   var hit: Dictionary = d.get_world_3d().direct_space_state.intersect_ray(q)
   ray_count += 1
   if not hit.is_empty() and hit.collider.is_in_group("guardrail"):
    if direction == -1: false_rails += 1
    else:
     visible_rails += 1
     if first_rail < 0 and absf(p.z) < 90 and not (p.x>0 and p.z>-62 and p.z<-26): first_rail=i
 check(false_rails == 0, "No guardrail collider on unguarded side (%d found)" % false_rails)
 check(visible_rails > 50, "Visible guardrail is present along sampled route (%d)" % visible_rails)
 check(first_rail >= 0,"Actual guardrail impact location found")
 var cape_samples := 0
 var cape_span: CollisionShape3D
 for section: Node3D in d.world.find_children("FormedGuardrail*", "Node3D", true, false):
  if section.global_position.x < 4300: continue
  var body := section.get_node_or_null("SlidingBarrier")
  if body == null: continue
  for span: CollisionShape3D in body.get_children():
   var center := span.global_position + Vector3.UP*.215
   var lateral := span.global_basis.x
   var query := PhysicsRayQueryParameters3D.create(center+lateral*.75,center-lateral*.75,1)
   var hit: Dictionary = d.get_world_3d().direct_space_state.intersect_ray(query)
   check(hit.get("collider") == body and body.is_in_group("guardrail"), "Cape W-beam overlaps its sliding collider")
   cape_samples += 1
   if cape_samples == 12:
    cape_span = span
 check(cape_samples >= 30, "Cape W-beam collision sampled along the sea shoulder")
 if first_rail >= 0:
  var p: Vector3 = pts[first_rail]
  var t: Vector3 = (pts[first_rail+1]-pts[first_rail-1]).normalized()
  var side := Vector3(t.z,0,-t.x).normalized()
  var bike: CharacterBody3D = d.bike
  bike.global_position = p+side*3.5+Vector3.UP*.12
  bike.rotation.y = atan2(-side.x,-side.z)
  bike.velocity=Vector3.ZERO
  var response=Response.new()
  var speed := 25.0
  for k in range(60):
   await physics_frame
   speed=response.move(bike,speed,0,1.0/60.0)
  var impact_pos: Vector3=bike.global_position
  for k in range(120):
   await physics_frame
   speed=response.move(bike,speed+8.0/60.0,1.0,1.0/60.0)
  check(bike.global_position.distance_to(impact_pos)>1.0,"Real-map head-on rail impact permits steering away while throttle is held; moved %.2f m"%bike.global_position.distance_to(impact_pos))
  var entrance := (t + side * .33).normalized()
  bike.global_position = p + side * 1.2 + Vector3.UP * .12
  bike.rotation.y = atan2(-entrance.x, -entrance.z)
  bike.velocity = Vector3.ZERO
  response.reset()
  speed = 96.0
  var rail_slide := false
  for k: int in 64:
   await physics_frame
   speed = response.move(bike, speed, 0.0, 1.0/60.0)
   if response.last_impact.begins_with("护栏擦碰"):
    rail_slide = speed > 60.0
    break
  check(rail_slide, "A 96 km/h glancing impact retains tangential speed along the actual rail")
 var cape_contact := {}
 if cape_span != null:
  cape_contact = await _drive_cape_rail(d,cape_span)
 print("ACTUAL_MAP_RAIL_TEST ",JSON.stringify({"checks":checks,"ray_samples":ray_count,"visible_rail_hits":visible_rails,"false_rail_hits":false_rails,"cape_spans":cape_samples,"cape_contact":cape_contact,"failures":failures}))
 d.queue_free()
 await process_frame
 quit(0 if failures.is_empty() else 1)

func _drive_cape_rail(demo: Node3D, span: CollisionShape3D) -> Dictionary:
 var bike: CharacterBody3D = demo.bike
 var inward := span.global_basis.x.slide(Vector3.UP).normalized()
 var tangent := -span.global_basis.z.slide(Vector3.UP).normalized()
 var start := span.global_position + inward*2.1
 start.y = demo.world.height_at(start.x,start.z)+.13
 var response := Response.new()
 var retained := 0.0
 var recovered := 0.0
 for glancing: bool in [true,false]:
  var heading := (tangent-inward*.36).normalized() if glancing else -inward
  bike.global_position = start
  bike.rotation.y = atan2(-heading.x,-heading.z)
  bike.velocity = Vector3.ZERO
  response.reset()
  var speed := 96.0 if glancing else 24.0
  for tick in 60:
   await physics_frame
   speed = response.move(bike,speed,0,1.0/60.0)
   if not response.last_impact.is_empty():
    break
  if glancing:
   retained = speed
   check(response.last_impact.begins_with("护栏擦碰") and speed > 60.0,"Cape glancing impact preserves tangential speed")
  else:
   check(response.last_impact.begins_with("撞上护栏") and speed < 2.0,"Cape head-on impact stops at the formed beam")
   var impact := bike.global_position
   for tick in 120:
    await physics_frame
    speed = response.move(bike,speed+8.0/60.0,1.0,1.0/60.0)
   recovered = bike.global_position.distance_to(impact)
   check(recovered > 1.0, "Cape head-on impact permits steering away")
 return {"glancing_kph":retained,"recovery_m":recovered}
