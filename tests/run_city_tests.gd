extends SceneTree
const Response=preload("res://scripts/coast_collision.gd")
var failures: Array[String]=[]
func _initialize(): call_deferred("run")
func check(ok: bool,message: String):
 if not ok: failures.append(message); push_error(message)
func run():
 var d=load("res://ride_demo.tscn").instantiate(); root.add_child(d)
 for n in range(4): await physics_frame
 d.set_physics_process(false)
 d.visit_city()
 check(d.bike.position.distance_to(Vector3(380,d.world.height_at(380,-140)+.12,-140))<.1,"City shortcut places the bike on the town street")
 var city_count=get_nodes_in_group("town_building").size()
 check(city_count==12,"Twelve town buildings have solid collisions, got %d"%city_count)
 # Ride from the coastal highway centre into the entrance road.
 var road_x: float=d.world.Layout.road_point(asin(-140.0/555.0)).x
 var entrance=Vector3(road_x,d.world.height_at(road_x,-140)+.07,-140)
 d.bike.global_position=entrance
 d.bike.rotation=Vector3(0,PI*.5,0)
 d.bike.velocity=Vector3.ZERO
 var entry_response=Response.new()
 var entry_speed=20.0
 for frame in range(170):
  await physics_frame
  entry_speed=entry_response.move(d.bike,entry_speed,0,1.0/60)
 check(entrance.x-d.bike.global_position.x>10.0,"Highway-to-town junction remains rideable, progress %.2f impact %s"%[entrance.x-d.bike.global_position.x,entry_response.last_impact])
 # Both directions cross from the repaired ground chunk to native terrain.
 for direction in [1,-1]:
  var start_x=250.0 if direction==1 else 262.0
  var p=Vector3(start_x,d.world.height_at(start_x,-165)+.07,-165)
  d.bike.global_position=p
  d.bike.rotation=Vector3(0,-PI*.5*direction,0)
  d.bike.velocity=Vector3.ZERO
  var response=Response.new()
  var speed=20.0
  for frame in range(110):
   await physics_frame
   speed=response.move(d.bike,speed,0,1.0/60)
  var travelled=(d.bike.global_position.x-start_x)*direction
  check(travelled>7.0,"City terrain seam remains rideable direction=%d progress=%.2f impact=%s"%[direction,travelled,response.last_impact])
 # A solid house stops the motorcycle before its centre.
 d.bike.global_position=Vector3(260,d.world.height_at(260,-164)+.07,-164)
 d.bike.rotation=Vector3(0,-PI*.5,0)
 d.bike.velocity=Vector3.ZERO
 var response=Response.new()
 var speed=35.0
 var hit_building=false
 for frame in range(160):
  await physics_frame
  speed=response.move(d.bike,speed,0,1.0/60)
  if response.last_impact.contains("建筑"): hit_building=true
 check(hit_building and d.bike.global_position.x<273.0,"Town building stops a head-on motorcycle")
 print("CITY_TEST ",JSON.stringify({"failures":failures,"buildings":city_count}))
 d.queue_free(); quit(0 if failures.is_empty() else 1)
