extends SceneTree
## Run with Godot --headless --path <project> --script res://tools/bake_ride_tree.gd.
## Keep the baked trunk and branch LODs. Retain canopy coverage with leaf cards.

const SOURCE = preload("res://assets/environment/island_tree_01.glb")
const OUTPUT := "res://assets/environment/island_tree_ride.scn"
const TRIANGLE_BUDGETS := {
	"island_tree_01": 5000,
	"island_tree_01_branches": 16000,
}
const LEAF_STRIDES := [1, 3, 9]
const LEAF_SAMPLE_RATE := 4

func _initialize() -> void:
	var source := SOURCE.instantiate()
	var piece := source.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	var original := ImporterMesh.from_mesh(piece.mesh)
	var runtime_mesh := ArrayMesh.new()
	for surface: int in range(original.get_surface_count()):
		var material := original.get_surface_material(surface)
		var arrays := original.get_surface_arrays(surface)
		if material.resource_name.ends_with("_leaves"):
			_add_canopy(runtime_mesh, arrays, material)
			continue
		var budget: int = TRIANGLE_BUDGETS[material.resource_name]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var remap := PackedInt32Array()
		remap.resize(arrays[Mesh.ARRAY_VERTEX].size())
		remap.fill(-1)
		var used := PackedInt32Array()
		var lods := {}
		var base := PackedInt32Array()
		for level: int in range(original.get_surface_lod_count(surface)):
			var lower := original.get_surface_lod_indices(surface, level)
			if lower.size() > budget*3:
				continue
			var compact := _compact_indices(lower, remap, used)
			if base.is_empty():
				base = compact
			else:
				lods[original.get_surface_lod_size(surface, level)] = compact
		if base.is_empty():
			push_error("Missing runtime LOD for "+material.resource_name)
			source.free()
			quit(1)
			return
		arrays[Mesh.ARRAY_INDEX] = base
		for channel: int in range(Mesh.ARRAY_INDEX):
			if arrays[channel] == null:
				continue
			var data = arrays[channel]
			var compact = data.slice(0,0)
			var stride: int = data.size()/remap.size()
			compact.resize(used.size()*stride)
			for vertex: int in range(used.size()):
				for value: int in range(stride):
					compact[vertex*stride+value] = data[used[vertex]*stride+value]
			arrays[channel] = compact
		runtime_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], lods)
		runtime_mesh.surface_set_material(surface, material.duplicate())
		print(material.resource_name, ": ", indices.size()/3, " -> ", base.size()/3, " triangles")
	var runtime := Node3D.new()
	runtime.name = "IslandTree"
	var model := MeshInstance3D.new()
	model.name = "Tree"
	model.mesh = runtime_mesh
	model.transform = piece.transform
	runtime.add_child(model)
	model.owner = runtime
	var scene := PackedScene.new()
	var error := scene.pack(runtime)
	if error == OK:
		error = ResourceSaver.save(scene, OUTPUT, ResourceSaver.FLAG_COMPRESS)
	runtime.free()
	source.free()
	quit(0 if error == OK else 1)

func _add_canopy(mesh: ArrayMesh, source: Array, material: StandardMaterial3D) -> void:
	var positions: PackedVector3Array = source[Mesh.ARRAY_VERTEX]
	var texcoords: PackedVector2Array = source[Mesh.ARRAY_TEX_UV]
	var source_normals: PackedVector3Array = source[Mesh.ARRAY_NORMAL]
	var triangles: PackedInt32Array = source[Mesh.ARRAY_INDEX]
	# Leaves are separate connected components in the source. Group them by
	# connectivity since Godot can reorder the vertices during import.
	var parent := PackedInt32Array()
	parent.resize(positions.size())
	for vertex: int in range(parent.size()):
		parent[vertex] = vertex
	for index: int in range(0, triangles.size(), 3):
		var a := _leaf_root(parent, triangles[index])
		var b := _leaf_root(parent, triangles[index+1])
		var c := _leaf_root(parent, triangles[index+2])
		parent[maxi(a,b)] = mini(a,b)
		parent[maxi(mini(a,b),c)] = mini(mini(a,b),c)
	var selected := PackedInt32Array()
	selected.resize(positions.size())
	selected.fill(-1)
	var bounds: Array[Vector4i] = []
	var leaf_count := 0
	for vertex: int in range(parent.size()):
		if parent[vertex] == vertex:
			if leaf_count % LEAF_SAMPLE_RATE == 0:
				selected[vertex] = bounds.size()
				bounds.append(Vector4i(vertex,vertex,vertex,vertex))
			leaf_count += 1
	for vertex: int in range(positions.size()):
		var member := selected[_leaf_root(parent, vertex)]
		if member < 0:
			continue
		var edge := bounds[member]
		var uv := texcoords[vertex]
		if uv.x < texcoords[edge.x].x:
			edge.x = vertex
		if uv.x > texcoords[edge.y].x:
			edge.y = vertex
		if uv.y < texcoords[edge.z].y:
			edge.z = vertex
		if uv.y > texcoords[edge.w].y:
			edge.w = vertex
		bounds[member] = edge

	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var base := PackedInt32Array()
	var lods := {}
	for level: int in range(LEAF_STRIDES.size()):
		var stride: int = LEAF_STRIDES[level]
		var indices := PackedInt32Array()
		# Scale the cards as their count falls so the tree keeps its canopy at a distance.
		var radius := .5 * sqrt(float(LEAF_SAMPLE_RATE * stride))
		for index: int in range(0, bounds.size(), stride):
			var edge := bounds[index]
			var across := positions[edge.y] - positions[edge.x]
			var along := positions[edge.w] - positions[edge.z]
			var normal := across.cross(along)
			if normal.length_squared() < 1e-12:
				continue
			normal = normal.normalized()
			var flip := normal.dot(source_normals[edge.z]) < 0.0
			var center := (positions[edge.z] + positions[edge.w]) * .5
			var u_min := texcoords[edge.x].x
			var u_max := texcoords[edge.y].x
			var v_min := texcoords[edge.z].y
			var v_max := texcoords[edge.w].y
			var first := vertices.size()
			vertices.append(center + (-across - along) * radius)
			vertices.append(center + (across - along) * radius)
			vertices.append(center + (-across + along) * radius)
			vertices.append(center + (across + along) * radius)
			uvs.append_array(PackedVector2Array([
				Vector2(u_min,v_min), Vector2(u_max,v_min),
				Vector2(u_min,v_max), Vector2(u_max,v_max),
			]))
			for corner: int in range(4):
				normals.append(-normal if flip else normal)
			for corner: int in ([0,1,2,1,3,2] if flip else [0,2,1,1,2,3]):
				indices.append(first + corner)
		if level == 0:
			base = indices
		else:
			lods[.025 * level] = indices
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = base
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], lods)
	var foliage: StandardMaterial3D = material.duplicate()
	foliage.normal_enabled = false
	foliage.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	foliage.alpha_scissor_threshold = .32
	mesh.surface_set_material(mesh.get_surface_count()-1, foliage)
	print(material.resource_name, ": ", triangles.size()/3, " -> ", base.size()/3, " triangles")

func _leaf_root(parent: PackedInt32Array, vertex: int) -> int:
	while parent[vertex] != vertex:
		parent[vertex] = parent[parent[vertex]]
		vertex = parent[vertex]
	return vertex

func _compact_indices(indices: PackedInt32Array, remap: PackedInt32Array,
		used: PackedInt32Array) -> PackedInt32Array:
	var output := PackedInt32Array()
	output.resize(indices.size())
	for i: int in range(indices.size()):
		var old := indices[i]
		if remap[old] < 0:
			remap[old] = used.size()
			used.append(old)
		output[i] = remap[old]
	return output
