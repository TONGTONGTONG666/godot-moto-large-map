extends SceneTree
func _initialize() -> void: call_deferred("capture")
func capture() -> void:
	var demo = load("res://ride_demo.tscn").instantiate()
	root.add_child(demo)
	for i in range(15): await process_frame
	demo.set_physics_process(false)
	demo.hud.visible = false
	demo.camera.position = Vector3(demo.world.Layout.mapped_x(322,25),24,25)
	demo.camera.look_at(Vector3(demo.world.Layout.mapped_x(302,-46),12,-46),Vector3.UP)
	demo.camera.fov = 65
	for i in range(50): await process_frame
	await RenderingServer.frame_post_draw
	get_root().get_texture().get_image().save_png("res://.runtime/coast-scenic.png")
	print("SCENIC_CAPTURE_DONE")
	demo.queue_free()
	for i in range(4): await process_frame
	quit()
