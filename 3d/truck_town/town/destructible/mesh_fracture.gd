extends RefCounted

## Splits a mesh into spatially binned chunks that keep the original materials.


static func fracture(mesh_instance: MeshInstance3D, bin_size: float) -> Array[Dictionary]:
	var chunks: Array[Dictionary] = []
	if mesh_instance == null or mesh_instance.mesh == null:
		return chunks

	var mesh: Mesh = mesh_instance.mesh
	var xf: Transform3D = mesh_instance.global_transform
	var bins: Dictionary = {}
	var max_edge: float = maxf(bin_size * 0.85, 0.8)

	for surface_idx: int in mesh.get_surface_count():
		var arrays: Array = mesh.surface_get_arrays(surface_idx)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		if vertices.is_empty():
			continue

		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var material: Material = mesh_instance.get_active_material(surface_idx)
		var tri_count: int = (indices.size() / 3) if not indices.is_empty() else (vertices.size() / 3)

		for tri: int in tri_count:
			var i0: int
			var i1: int
			var i2: int
			if indices.is_empty():
				i0 = tri * 3
				i1 = i0 + 1
				i2 = i0 + 2
			else:
				i0 = indices[tri * 3]
				i1 = indices[tri * 3 + 1]
				i2 = indices[tri * 3 + 2]

			var v0: Vector3 = xf * vertices[i0]
			var v1: Vector3 = xf * vertices[i1]
			var v2: Vector3 = xf * vertices[i2]
			var n0: Vector3 = (xf.basis * (normals[i0] if i0 < normals.size() else Vector3.UP)).normalized()
			var n1: Vector3 = (xf.basis * (normals[i1] if i1 < normals.size() else Vector3.UP)).normalized()
			var n2: Vector3 = (xf.basis * (normals[i2] if i2 < normals.size() else Vector3.UP)).normalized()
			_bin_triangle(bins, surface_idx, material, bin_size, max_edge, v0, v1, v2, n0, n1, n2, 0)

	for key: String in bins:
		var bin: Dictionary = bins[key]
		var world_vertices: PackedVector3Array = bin["vertices"]
		if world_vertices.size() < 3:
			continue

		var centroid := Vector3.ZERO
		for vertex: Vector3 in world_vertices:
			centroid += vertex
		centroid /= float(world_vertices.size())

		var local_vertices := PackedVector3Array()
		local_vertices.resize(world_vertices.size())
		for i: int in world_vertices.size():
			local_vertices[i] = world_vertices[i] - centroid

		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = local_vertices
		arrays[Mesh.ARRAY_NORMAL] = bin["normals"]
		arrays[Mesh.ARRAY_INDEX] = bin["indices"]

		var chunk_mesh := ArrayMesh.new()
		chunk_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		if bin["material"]:
			chunk_mesh.surface_set_material(0, bin["material"])

		chunks.append({
			"mesh": chunk_mesh,
			"centroid": centroid,
			"points": local_vertices,
		})

	return chunks


static func _bin_triangle(
		bins: Dictionary,
		surface_idx: int,
		material: Material,
		bin_size: float,
		max_edge: float,
		v0: Vector3,
		v1: Vector3,
		v2: Vector3,
		n0: Vector3,
		n1: Vector3,
		n2: Vector3,
		depth: int
	) -> void:
	var longest: float = maxf(v0.distance_to(v1), maxf(v1.distance_to(v2), v2.distance_to(v0)))
	if longest > max_edge and depth < 2:
		var m01: Vector3 = (v0 + v1) * 0.5
		var m12: Vector3 = (v1 + v2) * 0.5
		var m20: Vector3 = (v2 + v0) * 0.5
		var n01: Vector3 = (n0 + n1).normalized()
		var n12: Vector3 = (n1 + n2).normalized()
		var n20: Vector3 = (n2 + n0).normalized()
		_bin_triangle(bins, surface_idx, material, bin_size, max_edge, v0, m01, m20, n0, n01, n20, depth + 1)
		_bin_triangle(bins, surface_idx, material, bin_size, max_edge, m01, v1, m12, n01, n1, n12, depth + 1)
		_bin_triangle(bins, surface_idx, material, bin_size, max_edge, m20, m12, v2, n20, n12, n2, depth + 1)
		_bin_triangle(bins, surface_idx, material, bin_size, max_edge, m01, m12, m20, n01, n12, n20, depth + 1)
		return

	var centroid: Vector3 = (v0 + v1 + v2) / 3.0
	var key := "%d:%d:%d:%d" % [
		surface_idx,
		floori(centroid.x / bin_size),
		floori(centroid.y / bin_size),
		floori(centroid.z / bin_size),
	]
	if not bins.has(key):
		bins[key] = {
			"material": material,
			"vertices": PackedVector3Array(),
			"normals": PackedVector3Array(),
			"indices": PackedInt32Array(),
		}

	var bin: Dictionary = bins[key]
	var base: int = (bin["vertices"] as PackedVector3Array).size()
	var bin_vertices: PackedVector3Array = bin["vertices"]
	var bin_normals: PackedVector3Array = bin["normals"]
	var bin_indices: PackedInt32Array = bin["indices"]
	bin_vertices.append(v0)
	bin_vertices.append(v1)
	bin_vertices.append(v2)
	bin["vertices"] = bin_vertices
	bin_normals.append(n0)
	bin_normals.append(n1)
	bin_normals.append(n2)
	bin["normals"] = bin_normals
	bin_indices.append(base)
	bin_indices.append(base + 1)
	bin_indices.append(base + 2)
	bin["indices"] = bin_indices
