extends SceneTree
func _initialize() -> void: call_deferred("run")
func run() -> void:
	root.size = Vector2i(1000,700)
	var scene := Node3D.new()
	root.add_child(scene)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(.3,.35,.4)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color.WHITE
	env.environment.ambient_light_energy = .6
	scene.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40,-20,0)
	scene.add_child(sun)
	var camera := Camera3D.new()
	camera.position = Vector3(0,2,7)
	scene.add_child(camera)
	camera.look_at(Vector3(0,.5,0),Vector3.UP)
	camera.current = true
	var src: Node3D = load("res://assets/environment/boulder_01.glb").instantiate()
	src.position.x = -1.6
	scene.add_child(src)
	for mesh: MeshInstance3D in src.find_children("*","MeshInstance3D",true,false):
		var plain := StandardMaterial3D.new()
		plain.albedo_color = Color(.7,.7,.7)
		plain.roughness = 1
		mesh.material_override = plain
		print("primitive ",mesh.mesh.surface_get_primitive_type(0))
		var multi := MultiMesh.new()
		multi.transform_format = MultiMesh.TRANSFORM_3D
		multi.mesh = mesh.mesh
		multi.instance_count = 1
		multi.set_instance_transform(0,Transform3D(Basis.IDENTITY,Vector3(1.6,0,0)))
		var inst := MultiMeshInstance3D.new()
		inst.multimesh = multi
		scene.add_child(inst)
	for i in range(60): await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://.runtime/nature-debug.png")
	scene.queue_free()
	for i in range(4):await process_frame
	quit()
