extends SceneTree

const Events = preload("res://scripts/ride_events.gd")

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var demo = load("res://ride_demo.tscn").instantiate()
	root.add_child(demo)
	demo.set_physics_process(false)
	await physics_frame
	demo.ride_event.selection = Events.TOUR
	demo._place_bike(Vector3(362,demo.world.height_at(362,-142)+.16,-142),1.88)
	var traffic: Node3D = demo.world.town_traffic
	for frame: int in range(60):
		await physics_frame
		traffic.step(1.0/60.0, demo.bike.position, true)
	demo.activate_event()
	demo._update_hud()
	await capture("tour-town.png")
	var tour = demo.coast_tour
	var south: Dictionary = tour.stops[3]
	var access: PackedVector3Array = south.access
	var direction := (access[1]-access[0]).normalized()
	demo._place_bike(access[0]+Vector3.UP*.14, atan2(-direction.x,-direction.z))
	demo.toggle_camera()
	demo.world.set_dusk(true)
	tour.target = 3
	tour._update_route(demo.bike.position)
	demo._update_hud()
	await capture("tour-lighthouse.png")
	quit()

func capture(filename: String) -> void:
	for frame: int in range(18):
		await process_frame
	await RenderingServer.frame_post_draw
	var path := "res://.runtime/"+filename
	var error := root.get_texture().get_image().save_png(path)
	if error != OK:
		push_error("Screenshot %s: %s" % [filename,error_string(error)])
