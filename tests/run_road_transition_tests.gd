extends SceneTree
const Response=preload("res://scripts/coast_collision.gd")
func _initialize(): call_deferred("run")
func run():
 var d=load("res://ride_demo.tscn").instantiate()
 root.add_child(d)
 await physics_frame
 d.set_physics_process(false)
 var pts: PackedVector3Array=d.world.curve.get_baked_points()
 var checked=0
 var failures: Array[String]=[]
 for i in range(10,pts.size()-10,100):
  var p: Vector3=pts[i]
  var tangent: Vector3=(pts[i+1]-pts[i-1]).normalized()
  var side:=Vector3(tangent.z,0,-tangent.x).normalized()
  var at: Vector3=p-side*8
  var q=PhysicsRayQueryParameters3D.create(at+Vector3.UP*50,at-Vector3.UP*30,1)
  var floorhit: Dictionary=d.get_world_3d().direct_space_state.intersect_ray(q)
  if floorhit.is_empty(): continue
  d.bike.global_position=Vector3(at.x,floorhit.position.y+.07,at.z)
  d.bike.rotation=Vector3(0,atan2(-side.x,-side.z),0)
  d.bike.velocity=Vector3.ZERO
  var resp=Response.new()
  var speed=20.0
  var hits=[]
  for k in range(100):
   await physics_frame
   speed=resp.move(d.bike,speed,0,1.0/60)
   if not resp.last_impact.is_empty():
    for j in range(d.bike.get_slide_collision_count()):
     var h=d.bike.get_slide_collision(j)
     var ob=h.get_collider()
     var n=h.get_normal()
     if absf(n.y)<.45 and ob!=null: hits.append("%s normal=%s pos=%s"%[str(ob.get_path()),str(n),str(d.bike.global_position)])
   if speed<.1 and k>10: break
  checked+=1
  var progress=(d.bike.global_position-at).dot(side)
  if progress<6: failures.append("point=%s progress=%.2f hits=%s"%[str(p),progress,str(hits.slice(0,2))])
 print("ROAD_TRANSITION_TEST ",JSON.stringify({"samples":checked,"failures":failures}))
 d.queue_free()
 quit(0 if failures.is_empty() and checked>=15 else 1)
