extends SceneTree
func _initialize() -> void:
	for a: String in ["boulder_01","island_tree_01","wild_rooibos_bush"]:
		var src = load("res://assets/environment/%s.glb" % a).instantiate()
		for m: MeshInstance3D in src.find_children("*","MeshInstance3D",true,false):
			for i: int in range(m.mesh.get_surface_count()):
				var mat: StandardMaterial3D = m.get_active_material(i)
				print(a," ",mat.resource_name," transparency ",mat.transparency," fade ",mat.distance_fade_mode," color ",mat.albedo_color," texture ",mat.albedo_texture.resource_path," normal ",mat.normal_scale)
				print("vertex ",m.mesh.surface_get_array_len(i)," index ",m.mesh.surface_get_array_index_len(i)," arrayflags ",m.mesh.surface_get_format(i))
		src.free()
	quit()
