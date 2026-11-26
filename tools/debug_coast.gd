extends SceneTree
func _initialize() -> void: call_deferred("run")
func run() -> void:
	var demo = load("res://ride_demo.tscn").instantiate()
	root.add_child(demo)
	for i in range(4): await process_frame
	for asset: String in ["boulder_01","wild_rooibos_bush","grass_bermuda_01","island_tree_01"]:
		var src = load("res://assets/environment/%s.glb"%asset).instantiate()
		print("ASSET ",asset," root ",src.get_class()," tr ",src.transform)
		for mesh: MeshInstance3D in src.find_children("*","MeshInstance3D",true,false): print(mesh.name," ",mesh.get_aabb()," ",mesh.transform)
		src.free()
	for m: MultiMeshInstance3D in demo.world.find_children("*","MultiMeshInstance3D",true,false):
		if m.multimesh.instance_count<1000:
			print("MM ",m.multimesh.instance_count," AABB ",m.get_aabb()," mesh ",m.multimesh.mesh.get_aabb()," first ",m.multimesh.get_instance_transform(0))
	var pos := Vector3(-270.0461,10.42443,-88.64511)
	var q := PhysicsRayQueryParameters3D.create(pos+Vector3.UP*50,pos-Vector3.UP*2,1)
	var hit: Dictionary = demo.get_world_3d().direct_space_state.intersect_ray(q)
	print("BADRAY ",hit)
	if not hit.is_empty(): print("BADNODE ",hit.collider.get_path())
	demo.queue_free()
	for i in range(4):await process_frame
	quit()
