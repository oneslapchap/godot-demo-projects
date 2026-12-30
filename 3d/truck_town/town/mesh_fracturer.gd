extends RefCounted
## Splits a set of meshes into chunks built from the original triangles.
## Chunks are laid out on an axis-aligned grid in the prop's local space.


static func fracture(prop: Node3D, mesh_instances: Array[MeshInstance3D], grid: Vector3i) -> Array[Dictionary]:
	var triangles: Array[Dictionary] = []
	var bounds := AABB()
	var has_bounds := false
	var prop_inverse := prop.global_transform.affine_inverse()

	for mesh_instance in mesh_instances:
		if mesh_instance == null or mesh_instance.mesh == null:
			continue
		var relative_transform := prop_inverse * mesh_instance.global_transform
		var relative_basis := relative_transform.basis
		var relative_origin := relative_transform.origin
		var mesh := mesh_instance.mesh

		for surface in mesh.get_surface_count():
			var arrays := mesh.surface_get_arrays(surface)
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			if vertices.is_empty():
				continue
			var normals = arrays[Mesh.ARRAY_NORMAL]
			var uvs = arrays[Mesh.ARRAY_TEX_UV]
			var colors = arrays[Mesh.ARRAY_COLOR]
			var indices = arrays[Mesh.ARRAY_INDEX]
			var has_normals: bool = normals != null and normals.size() == vertices.size()
			var has_uvs: bool = uvs != null and uvs.size() == vertices.size()
			var has_colors: bool = colors != null and colors.size() == vertices.size()
			var material := mesh.surface_get_material(surface)
			var vertex_count := vertices.size()
			var index_count: int = indices.size() if indices != null else 0
			var triangle_count: int = (index_count if index_count > 0 else vertex_count) / 3

			for triangle in triangle_count:
				var i0 := triangle * 3
				var i1 := i0 + 1
				var i2 := i0 + 2
				if index_count > 0:
					i0 = int(indices[triangle * 3])
					i1 = int(indices[triangle * 3 + 1])
					i2 = int(indices[triangle * 3 + 2])
				if i0 >= vertex_count or i1 >= vertex_count or i2 >= vertex_count:
					continue

				var p0 := relative_basis * vertices[i0] + relative_origin
				var p1 := relative_basis * vertices[i1] + relative_origin
				var p2 := relative_basis * vertices[i2] + relative_origin
				var face_normal := (p1 - p0).cross(p2 - p0)
				if face_normal.length_squared() < 0.0000001:
					continue
				face_normal = face_normal.normalized()

				var n0 := face_normal
				var n1 := face_normal
				var n2 := face_normal
				if has_normals:
					n0 = _safe_normal(relative_basis * normals[i0], face_normal)
					n1 = _safe_normal(relative_basis * normals[i1], face_normal)
					n2 = _safe_normal(relative_basis * normals[i2], face_normal)

				var uv0 := Vector2.ZERO
				var uv1 := Vector2.ZERO
				var uv2 := Vector2.ZERO
				if has_uvs:
					uv0 = uvs[i0]
					uv1 = uvs[i1]
					uv2 = uvs[i2]

				var c0 := Color.WHITE
				var c1 := Color.WHITE
				var c2 := Color.WHITE
				if has_colors:
					c0 = colors[i0]
					c1 = colors[i1]
					c2 = colors[i2]

				triangles.append({
					"p0": p0, "p1": p1, "p2": p2,
					"n0": n0, "n1": n1, "n2": n2,
					"uv0": uv0, "uv1": uv1, "uv2": uv2,
					"c0": c0, "c1": c1, "c2": c2,
					"material": material,
				})

				for point in [p0, p1, p2]:
					if not has_bounds:
						bounds = AABB(point, Vector3.ZERO)
						has_bounds = true
					else:
						bounds = bounds.expand(point)

	if triangles.is_empty():
		return []

	var counts := Vector3i(maxi(grid.x, 1), maxi(grid.y, 1), maxi(grid.z, 1))
	var cell_size := bounds.size / Vector3(counts)
	var max_edge := maxf(cell_size.x, maxf(cell_size.y, cell_size.z)) * 0.8
	var source_triangles := triangles
	triangles = []
	for triangle in source_triangles:
		_subdivide_triangle(triangle, max_edge, 4, triangles)

	var cells: Dictionary = {}
	var cell_bounds: Dictionary = {}

	for triangle in triangles:
		var centroid: Vector3 = (triangle["p0"] + triangle["p1"] + triangle["p2"]) / 3.0
		var cell := Vector3i(
				_cell_index(centroid.x, bounds.position.x, bounds.size.x, counts.x),
				_cell_index(centroid.y, bounds.position.y, bounds.size.y, counts.y),
				_cell_index(centroid.z, bounds.position.z, bounds.size.z, counts.z)
		)

		var is_new_cell := not cells.has(cell)
		if is_new_cell:
			cells[cell] = {}
		var materials: Dictionary = cells[cell]
		var material = triangle["material"]
		if not materials.has(material):
			materials[material] = {
				"positions": PackedVector3Array(),
				"normals": PackedVector3Array(),
				"uvs": PackedVector2Array(),
				"colors": PackedColorArray(),
				"has_normals": false,
				"has_uvs": false,
				"has_colors": false,
			}
		var bucket: Dictionary = materials[material]

		# Every emitted vertex is a triangle corner, so the original winding and
		# surface materials are preserved without needing index buffers.
		_append_vertex(bucket, triangle["p0"], triangle["n0"], triangle["uv0"], triangle["c0"])
		_append_vertex(bucket, triangle["p1"], triangle["n1"], triangle["uv1"], triangle["c1"])
		_append_vertex(bucket, triangle["p2"], triangle["n2"], triangle["uv2"], triangle["c2"])

		var chunk_bounds: AABB
		if is_new_cell:
			chunk_bounds = AABB(triangle["p0"], Vector3.ZERO)
		else:
			chunk_bounds = cell_bounds[cell]
		chunk_bounds = chunk_bounds.expand(triangle["p1"]).expand(triangle["p2"])
		cell_bounds[cell] = chunk_bounds

	var fragments: Array[Dictionary] = []
	for cell in cells:
		var chunk_aabb: AABB = cell_bounds[cell]
		var center := chunk_aabb.get_center()
		var fragment_mesh := ArrayMesh.new()
		var hull_points := PackedVector3Array()
		var materials: Dictionary = cells[cell]

		for material in materials:
			var bucket: Dictionary = materials[material]
			var source_positions: PackedVector3Array = bucket["positions"]
			var source_normals: PackedVector3Array = bucket["normals"]
			var source_uvs: PackedVector2Array = bucket["uvs"]
			var source_colors: PackedColorArray = bucket["colors"]

			var positions := PackedVector3Array()
			var normals := PackedVector3Array()
			positions.resize(source_positions.size())
			normals.resize(source_positions.size())

			for vertex in source_positions.size():
				var local_position := source_positions[vertex] - center
				var local_normal := source_normals[vertex]
				positions[vertex] = local_position
				normals[vertex] = local_normal
				# Give flat fragments a little thickness so their convex hull is
				# a valid, stable collision shape.
				hull_points.append(local_position + local_normal * 0.06)
				hull_points.append(local_position - local_normal * 0.06)

			var arrays: Array = []
			arrays.resize(Mesh.ARRAY_MAX)
			arrays[Mesh.ARRAY_VERTEX] = positions
			arrays[Mesh.ARRAY_NORMAL] = normals
			if bool(bucket["has_uvs"]):
				arrays[Mesh.ARRAY_TEX_UV] = source_uvs
			if bool(bucket["has_colors"]):
				arrays[Mesh.ARRAY_COLOR] = source_colors

			fragment_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			fragment_mesh.surface_set_material(fragment_mesh.get_surface_count() - 1, material)

		if fragment_mesh.get_surface_count() == 0:
			continue

		var chunk_size := chunk_aabb.size
		var weight := maxf(chunk_size.x * chunk_size.y * chunk_size.z, 0.05)
		var shape: Shape3D
		if hull_points.size() >= 8:
			var convex_shape := ConvexPolygonShape3D.new()
			convex_shape.points = hull_points
			shape = convex_shape
		else:
			var box_shape := BoxShape3D.new()
			box_shape.size = Vector3(maxf(chunk_size.x, 0.15), maxf(chunk_size.y, 0.15), maxf(chunk_size.z, 0.15))
			shape = box_shape

		fragments.append({
			"mesh": fragment_mesh,
			"shape": shape,
			"center": center,
			"weight": weight,
		})

	return fragments


static func _subdivide_triangle(
		triangle: Dictionary, max_edge: float, remaining_depth: int, output: Array[Dictionary]
) -> void:
	var p0: Vector3 = triangle["p0"]
	var p1: Vector3 = triangle["p1"]
	var p2: Vector3 = triangle["p2"]
	var lengths := [
		p0.distance_squared_to(p1),
		p1.distance_squared_to(p2),
		p2.distance_squared_to(p0),
	]
	var longest := 0
	if lengths[1] > lengths[longest]:
		longest = 1
	if lengths[2] > lengths[longest]:
		longest = 2
	if remaining_depth <= 0 or lengths[longest] <= max_edge * max_edge:
		output.append(triangle)
		return

	var first: Dictionary
	var second: Dictionary
	if longest == 0:
		var midpoint := _midpoint_vertex(triangle, 0, 1)
		first = _triangle_with_vertex(triangle, 1, midpoint)
		second = _triangle_with_vertex(triangle, 0, midpoint)
		second = _triangle_rotate(second)
	elif longest == 1:
		var midpoint := _midpoint_vertex(triangle, 1, 2)
		first = _triangle_with_vertex(triangle, 2, midpoint)
		second = _triangle_with_vertex(triangle, 1, midpoint)
		second = _triangle_rotate(second)
	else:
		var midpoint := _midpoint_vertex(triangle, 2, 0)
		first = _triangle_with_vertex(triangle, 0, midpoint)
		second = _triangle_with_vertex(triangle, 2, midpoint)
		second = _triangle_rotate(second)

	_subdivide_triangle(first, max_edge, remaining_depth - 1, output)
	_subdivide_triangle(second, max_edge, remaining_depth - 1, output)


static func _midpoint_vertex(triangle: Dictionary, first: int, second: int) -> Dictionary:
	var n0: Vector3 = triangle["n%d" % first]
	var n1: Vector3 = triangle["n%d" % second]
	var blended_normal := n0 + n1
	if blended_normal.length_squared() < 0.0001:
		blended_normal = n0
	return {
		"p": ((triangle["p%d" % first] as Vector3) + (triangle["p%d" % second] as Vector3)) * 0.5,
		"n": blended_normal.normalized(),
		"uv": ((triangle["uv%d" % first] as Vector2) + (triangle["uv%d" % second] as Vector2)) * 0.5,
		"c": (triangle["c%d" % first] as Color).lerp(triangle["c%d" % second] as Color, 0.5),
	}


static func _triangle_with_vertex(triangle: Dictionary, replace_index: int, vertex: Dictionary) -> Dictionary:
	var result := triangle.duplicate()
	result["p%d" % replace_index] = vertex["p"]
	result["n%d" % replace_index] = vertex["n"]
	result["uv%d" % replace_index] = vertex["uv"]
	result["c%d" % replace_index] = vertex["c"]
	return result


static func _triangle_rotate(triangle: Dictionary) -> Dictionary:
	return {
		"p0": triangle["p1"], "p1": triangle["p2"], "p2": triangle["p0"],
		"n0": triangle["n1"], "n1": triangle["n2"], "n2": triangle["n0"],
		"uv0": triangle["uv1"], "uv1": triangle["uv2"], "uv2": triangle["uv0"],
		"c0": triangle["c1"], "c1": triangle["c2"], "c2": triangle["c0"],
		"material": triangle["material"],
	}


static func _safe_normal(normal: Vector3, fallback: Vector3) -> Vector3:
	if normal.length_squared() < 0.0001:
		return fallback
	return normal.normalized()


static func _cell_index(value: float, minimum: float, size: float, count: int) -> int:
	if count <= 1 or is_zero_approx(size):
		return 0
	return clampi(int(floor((value - minimum) / size * count)), 0, count - 1)


static func _append_vertex(
		bucket: Dictionary, position: Vector3, normal: Vector3, uv: Vector2, color: Color
) -> void:
	var positions: PackedVector3Array = bucket["positions"]
	positions.append(position)
	bucket["positions"] = positions
	var normals: PackedVector3Array = bucket["normals"]
	normals.append(normal)
	bucket["normals"] = normals
	var uvs: PackedVector2Array = bucket["uvs"]
	uvs.append(uv)
	bucket["uvs"] = uvs
	var colors: PackedColorArray = bucket["colors"]
	colors.append(color)
	bucket["colors"] = colors
