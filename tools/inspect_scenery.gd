extends SceneTree
func _initialize() -> void:
	for asset: String in ["coast_rocks_01","shrub_01"]:
		var source = load("res://assets/environment/%s.glb" % asset).instantiate()
		print("ROOT ",asset," ",source.transform)
		for piece: MeshInstance3D in source.find_children("*","MeshInstance3D",true,false):
			print(piece.name," aabb ",piece.get_aabb()," tr ",piece.transform," override ",piece.material_override)
			print("parent ",piece.get_parent().name," ",piece.get_parent().transform)
		source.free()
	quit()
