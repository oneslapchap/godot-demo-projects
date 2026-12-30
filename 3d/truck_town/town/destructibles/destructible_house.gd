class_name DestructibleHouse
extends DestructibleBase

var _house_body: StaticBody3D
var _collider: CollisionShape3D
var _mesh_instance: MeshInstance3D
var _aabb: AABB
var _original_mesh_transform: Transform3D
var _materials: Array[Material] = []
var _ruins_node: Node3D
var _shake_tween: Tween
var _rng := RandomNumberGenerator.new()


func setup_house(house_body: StaticBody3D, p_manager: DestructionManager) -> void:
	_rng.randomize()
	_house_body = house_body
	manager = p_manager

	display_name = "House"
	destroyed_verb = "demolished!"
	max_health = 95.0
	current_health = max_health
	min_impact_speed = 4.5
	damage_per_speed = 5.5
	vehicle_slowdown_factor = 0.28
	shake_intensity = 0.65
	impact_cooldown = 0.45

	for child: Node in house_body.get_children():
		if child is CollisionShape3D:
			_collider = child as CollisionShape3D
		elif child is MeshInstance3D:
			_mesh_instance = child as MeshInstance3D

	if not _mesh_instance or not _mesh_instance.mesh:
		return

	_original_mesh_transform = _mesh_instance.transform
	_aabb = _mesh_instance.mesh.get_aabb()

	_materials.clear()
	for s: int in _mesh_instance.mesh.get_surface_count():
		var mat := _mesh_instance.get_active_material(s)
		if mat:
			_materials.append(mat)

	global_transform = house_body.global_transform

	# Slightly expanded BoxShape3D so fast impacts trigger cleanly right at the outer walls.
	var sensor_shape := BoxShape3D.new()
	sensor_shape.size = _aabb.size + Vector3(1.1, 0.4, 1.1)
	setup_impact_area(sensor_shape, _aabb.get_center())

	_build_ruins_footprint()
	p_manager.register_destructible(self)


func get_target_center() -> Vector3:
	return to_global(_aabb.get_center())


func _build_ruins_footprint() -> void:
	_ruins_node = Node3D.new()
	_ruins_node.name = "RuinsFootprint"
	_ruins_node.visible = false
	add_child(_ruins_node)

	var rubble_mat: Material = manager.get_rubble_material() if manager else null
	var wall_mat: Material = _materials[0] if _materials.size() > 0 else rubble_mat
	var roof_mat: Material = _materials[2] if _materials.size() > 2 else rubble_mat

	# Low concrete rubble slab covering the house footprint.
	var slab := MeshInstance3D.new()
	var slab_mesh := BoxMesh.new()
	slab_mesh.size = Vector3(_aabb.size.x * 0.96, 0.32, _aabb.size.z * 0.96)
	slab.mesh = slab_mesh
	slab.material_override = rubble_mat
	slab.position = Vector3(_aabb.get_center().x, 0.12, _aabb.get_center().z)
	_ruins_node.add_child(slab)

	# A few scattered jagged broken corner stumps / beams on the foundation (visual only).
	var corners: Array[Vector3] = [
		Vector3(_aabb.position.x + 0.8, 0.45, _aabb.position.z + 0.8),
		Vector3(_aabb.end.x - 0.8, 0.38, _aabb.position.z + 0.9),
		Vector3(_aabb.position.x + 0.9, 0.42, _aabb.end.z - 0.8),
		Vector3(_aabb.end.x - 0.9, 0.5, _aabb.end.z - 0.9),
	]
	for i: int in corners.size():
		var stump := MeshInstance3D.new()
		var b := BoxMesh.new()
		b.size = Vector3(_rng.randf_range(0.9, 1.8), _rng.randf_range(0.4, 0.85), _rng.randf_range(0.7, 1.5))
		stump.mesh = b
		stump.material_override = wall_mat if i % 2 == 0 else roof_mat
		stump.position = corners[i]
		stump.rotation = Vector3(_rng.randf_range(-0.25, 0.25), _rng.randf_range(-0.5, 0.5), _rng.randf_range(-0.25, 0.25))
		_ruins_node.add_child(stump)


func _on_damaged(_amount: float, impulse_dir: Vector3, impact_speed: float, impact_point: Vector3, _hitter: RigidBody3D) -> void:
	if not _mesh_instance:
		return

	var damage_ratio := clampf(1.0 - (current_health / max_health), 0.0, 1.0)

	# Shudder the building and leave a subtle tilt/sink so damage is immediately readable.
	if is_instance_valid(_shake_tween):
		_shake_tween.kill()

	var lean_axis := Vector3(-impulse_dir.z, 0.0, impulse_dir.x)
	if lean_axis.length_squared() < 0.001:
		lean_axis = Vector3.RIGHT
	lean_axis = lean_axis.normalized()

	var damaged_basis := _original_mesh_transform.basis.rotated(lean_axis, 0.045 * damage_ratio)
	var damaged_origin := _original_mesh_transform.origin + Vector3(0.0, -0.18 * damage_ratio, 0.0)
	var damaged_xform := Transform3D(damaged_basis, damaged_origin)

	_shake_tween = create_tween()
	for step: int in 4:
		var jitter := Vector3(_rng.randf_range(-0.18, 0.18), _rng.randf_range(-0.08, 0.08), _rng.randf_range(-0.18, 0.18))
		_shake_tween.tween_property(_mesh_instance, ^"position", damaged_origin + jitter, 0.045)
	_shake_tween.tween_property(_mesh_instance, ^"transform", damaged_xform, 0.08)

	# Spawn a burst of rubble chunks right around the impact point.
	if manager:
		var wall_mat: Material = _materials[0] if _materials.size() > 0 else manager.get_rubble_material()
		var dark_mat: Material = _materials[1] if _materials.size() > 1 else manager.get_rubble_material()
		var chunk_count := 8
		for i: int in chunk_count:
			var offset := Vector3(_rng.randf_range(-1.4, 1.4), _rng.randf_range(0.3, 2.2), _rng.randf_range(-1.4, 1.4))
			var chunk_size := Vector3(_rng.randf_range(0.35, 0.85), _rng.randf_range(0.3, 0.7), _rng.randf_range(0.25, 0.6))
			var vel := (impulse_dir * -0.3 + Vector3(_rng.randf_range(-1.0, 1.0), _rng.randf_range(0.6, 1.6), _rng.randf_range(-1.0, 1.0))).normalized() * _rng.randf_range(3.5, 6.0 + impact_speed * 0.4)
			var ang := Vector3(_rng.randf_range(-6.0, 6.0), _rng.randf_range(-6.0, 6.0), _rng.randf_range(-6.0, 6.0))
			var mat := wall_mat if i % 3 != 0 else dark_mat
			manager.spawn_box_debris(impact_point + offset, chunk_size, mat, vel, ang, 2.0, 18.0)

		manager.spawn_dust_burst(impact_point + Vector3(0.0, 1.0, 0.0), 1.8, 20)
		manager.play_destruction_sound(impact_point, &"tree", 0.0)


func _on_destroyed(impulse_dir: Vector3, impact_speed: float, impact_point: Vector3, _hitter: RigidBody3D) -> void:
	if is_instance_valid(_shake_tween):
		_shake_tween.kill()

	if _collider:
		_collider.set_deferred(&"disabled", true)
	if _mesh_instance:
		_mesh_instance.visible = false
	if _ruins_node:
		_ruins_node.visible = true

	if not manager:
		return

	var wall_mat: Material = _materials[0] if _materials.size() > 0 else manager.get_rubble_material()
	var dark_mat: Material = _materials[1] if _materials.size() > 1 else manager.get_rubble_material()
	var roof_mat: Material = _materials[2] if _materials.size() > 2 else manager.get_rubble_material()
	var chimney_mat: Material = _materials[4] if _materials.size() > 4 else manager.get_rubble_material()

	var center_world := get_target_center()
	var blast_speed := clampf(impact_speed, 6.0, 22.0)

	# Spawn 32 structural debris chunks across the building's actual volume.
	var total_chunks := 32
	for i: int in total_chunks:
		var rx := _rng.randf_range(_aabb.position.x + 0.4, _aabb.end.x - 0.4)
		var ry := _rng.randf_range(_aabb.position.y + 0.5, _aabb.end.y - 0.3)
		var rz := _rng.randf_range(_aabb.position.z + 0.4, _aabb.end.z - 0.4)
		var spawn_pos := to_global(Vector3(rx, ry, rz))

		var height_norm := (ry - _aabb.position.y) / maxf(_aabb.size.y, 0.1)
		var mat: Material
		var size: Vector3
		var mass: float

		if height_norm > 0.72:
			# Roof slabs & chimney bricks
			if i % 5 == 0:
				mat = chimney_mat
				size = Vector3(_rng.randf_range(0.45, 0.8), _rng.randf_range(0.45, 0.85), _rng.randf_range(0.45, 0.8))
				mass = 2.6
			else:
				mat = roof_mat
				size = Vector3(_rng.randf_range(1.1, 2.2), _rng.randf_range(0.22, 0.42), _rng.randf_range(1.0, 2.0))
				mass = 3.2
		elif i % 4 == 0:
			# Window / door dark frames
			mat = dark_mat
			size = Vector3(_rng.randf_range(0.6, 1.3), _rng.randf_range(0.5, 1.0), _rng.randf_range(0.25, 0.5))
			mass = 2.0
		else:
			# Beige wall panels & concrete blocks
			mat = wall_mat
			size = Vector3(_rng.randf_range(0.85, 1.9), _rng.randf_range(0.7, 1.6), _rng.randf_range(0.35, 0.75))
			mass = 3.6

		var outward := (spawn_pos - center_world)
		outward.y = 0.0
		if outward.length_squared() < 0.01:
			outward = Vector3(_rng.randf_range(-1.0, 1.0), 0.0, _rng.randf_range(-1.0, 1.0))
		outward = outward.normalized()

		var vel := (
			outward * _rng.randf_range(3.0, 7.5)
			+ impulse_dir * _rng.randf_range(0.35, 0.85) * blast_speed
			+ Vector3(0.0, _rng.randf_range(2.5, 8.0), 0.0)
		)
		var ang := Vector3(
			_rng.randf_range(-5.5, 5.5),
			_rng.randf_range(-5.5, 5.5),
			_rng.randf_range(-5.5, 5.5)
		)
		var rot := Basis.from_euler(Vector3(_rng.randf_range(-0.3, 0.3), _rng.randf_range(0.0, TAU), _rng.randf_range(-0.3, 0.3)))
		manager.spawn_box_debris(spawn_pos, size, mat, vel, ang, mass, 30.0, rot)

	# Massive billowing dust clouds & layered demolition rumble.
	manager.spawn_dust_burst(center_world, maxf(_aabb.size.x, _aabb.size.z) * 0.42, 42, Color(0.82, 0.76, 0.66, 0.82))
	manager.spawn_dust_burst(impact_point + Vector3(0.0, 1.2, 0.0), 2.2, 26, Color(0.72, 0.66, 0.58, 0.78))
	manager.play_destruction_sound(center_world, &"house", 3.5)


func _on_reset() -> void:
	if is_instance_valid(_shake_tween):
		_shake_tween.kill()
	if _collider:
		_collider.set_deferred(&"disabled", false)
	if _mesh_instance:
		_mesh_instance.transform = _original_mesh_transform
		_mesh_instance.visible = true
	if _ruins_node:
		_ruins_node.visible = false
