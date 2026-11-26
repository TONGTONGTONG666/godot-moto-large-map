extends SceneTree
const Response = preload("res://scripts/coast_collision.gd")
const Prop = preload("res://scripts/roadside_obstacle.gd")
var checks: int = 0
var failures: Array[String] = []
var scene: Node3D
var bike: CharacterBody3D
var response = Response.new()
func _initialize() -> void: call_deferred("run")
func check(ok: bool,message: String) -> void:
	checks += 1
	if not ok:
		failures.append(message)
		push_error(message)
func block(at: Vector3,size: Vector3,group: String) -> StaticBody3D:
	var b := StaticBody3D.new()
	var c := CollisionShape3D.new()
	var s := BoxShape3D.new()
	s.size = size
	c.shape = s
	b.add_child(c)
	b.position = at
	if not group.is_empty(): b.add_to_group(group)
	scene.add_child(b)
	return b
func place(at: Vector3,yaw: float) -> void:
	bike.position = at
	bike.rotation = Vector3(0,yaw,0)
	bike.velocity = Vector3.ZERO
	response.reset()
func simulate(speed: float,frames: int,steer: float=0,accel: float=0) -> float:
	for i: int in range(frames):
		await physics_frame
		speed = response.move(bike,speed+accel/60.0,steer,1.0/60.0)
	return speed
func run() -> void:
	scene = Node3D.new()
	root.add_child(scene)
	block(Vector3(0,79.5,0),Vector3(60,1,120),"")
	block(Vector3(4,81,0),Vector3(.15,2,100),"guardrail")
	block(Vector3(-9,83,0),Vector3(3,6,16),"large_building")
	bike = CharacterBody3D.new()
	bike.collision_layer = 2
	bike.collision_mask = 1
	bike.floor_snap_length = .65
	var c := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(.55,1.2,1.75)
	c.shape = shape
	c.position.y = .6
	bike.add_child(c)
	scene.add_child(bike)
	place(Vector3(2,80.02,20),-.4)
	var speed: float = await simulate(60,120)
	check(bike.position.x < 3.8,"Glancing rail impact does not penetrate the rail")
	check(bike.position.z < 0 and speed > 35,"Glancing rail impact preserves useful tangential travel")
	check(absf(bike.rotation.y)<.03,"Rail slide aligns the heading instead of pushing into the wall every frame")
	place(Vector3(2,80.02,20),-PI/2)
	speed = await simulate(30,40)
	check(speed<.5,"Head-on rail impact stops rather than converting into full-speed sideways motion")
	var stuck: Vector3 = bike.position
	speed = await simulate(speed,180,1,8)
	check(bike.position.distance_to(stuck)>3,"Steering and gentle throttle escape a stopped rail contact without reset")
	place(Vector3(-3,80.02,0),PI/2)
	speed = await simulate(160,100)
	check(bike.position.x>-7.6,"Fast head-on large-building impact cannot tunnel through")
	check(speed<.5,"Large building removes forward speed")
	var prop = Prop.new()
	prop.position = Vector3(0,80,0)
	prop.break_speed_kph = 22
	var pc := CollisionShape3D.new()
	var ps := BoxShape3D.new()
	ps.size = Vector3(1,1.2,.5)
	pc.shape = ps
	pc.position.y = .6
	prop.add_child(pc)
	scene.add_child(prop)
	place(Vector3(0,80.02,3),0)
	speed = await simulate(10,100)
	check(not prop.knocked and bike.position.z>1,"Slow impact stops at a small obstacle")
	place(Vector3(0,80.02,3),0)
	speed = await simulate(120,20)
	check(prop.knocked and not prop.freeze,"Fast swept impact releases the prop into rigid-body motion")
	check(bike.position.z < -3 and speed>80,"Fast bike passes the knocked prop without snagging or tunneling")
	check(prop.collision_layer==4,"Debris retains world collision while no longer blocking the bike")
	bike.remove_collision_exception_with(prop)
	prop.restore()
	await physics_frame
	check(not prop.knocked and prop.freeze and prop.collision_layer==1,"Reset restores obstacle state and collision")
	place(Vector3(0,80.02,15),0)
	await simulate(0,60,1)
	check(absf(bike.rotation.y)<.001,"Recovery steering never rotates an untouched stationary bike")
	scene.queue_free()
	await process_frame
	var result: Dictionary = {"checks":checks,"failures":failures,"status":"passed" if failures.is_empty() else "failed"}
	var f := FileAccess.open("res://.runtime/collision-test-results.json",FileAccess.WRITE)
	f.store_string(JSON.stringify(result,"\t"))
	f.close()
	print("COLLISION_TEST_RESULTS ",JSON.stringify(result))
	quit(0 if failures.is_empty() else 1)
