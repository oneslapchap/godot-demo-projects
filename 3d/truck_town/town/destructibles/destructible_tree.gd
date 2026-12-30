class_name DestructibleTree
extends DestructibleBase

var _tree_node: Node3D
var _visual_root: Node3D
var _collider: CollisionShape3D
var _stump_mesh: MeshInstance3D
var _tree_scale: float = 0.375
var _rng := RandomNumberGenerator.new()


func setup_tree(tree_node: Node3D, p_manager: DestructionManager) -> void:
	_rng.randomize()
	_tree_node = tree_node
	manager = p_manager

	display_name = "Tree"
	destroyed_verb = "toppled!"
	max_health = 18.0
	current_health = max_health
	min_impact_speed = 3.2
	damage_per_speed = 5.5
	vehicle_slowdown_factor = 0.14
	shake_intensity = 0.28
	impact_cooldown = 0.35

	_tree_scale = tree_node.scale.y

	for child: Node in tree_node.get_children():
		if child is StaticBody3D:
			_collider = child.get_node_or_null("CollisionShape3D") as CollisionShape3D
		elif child is Node3D and not _visual_root:
			_visual_root = child as Node3D

	# Place the sensor at unit scale aligned to the tree's world position & rotation.
	var ortho_basis := tree_node.global_transform.basis.orthonormalized()
	global_transform = Transform3D(ortho_basis, tree_node.global_position)

	var sensor_shape := CylinderShape3D.new()
	sensor_shape.radius = 0.95
	sensor_shape.height = 3.8
	setup_impact_area(sensor_shape, Vector3(0.0, 1.9, 0.0))

	_build_stump()
	p_manager.register_destructible(self)


func get_target_center() -> Vector3:
	return global_position + Vector3(0.0, 2.0, 0.0)


func _build_stump() -> void:
	_stump_mesh = MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.22 * (_tree_scale / 0.375)
	cyl.bottom_radius = 0.34 * (_tree_scale / 0.375)
	cyl.height = 0.58
	_stump_mesh.mesh = cyl
	_stump_mesh.material_override = manager.get_stump_material() if manager else null
	_stump_mesh.position = Vector3(0.0, 0.29, 0.0)
	_stump_mesh.visible = false
	add_child(_stump_mesh)


func _on_damaged(_amount: float, _impulse_dir: Vector3, _impact_speed: float, _impact_point: Vector3, _hitter: RigidBody3D) -> void:
	if manager:
		manager.spawn_leaf_burst(global_position + Vector3(0.0, 3.6 * (_tree_scale / 0.375), 0.0), 16)
		manager.play_destruction_sound(global_position, &"tree", -3.0)


func _on_destroyed(impulse_dir: Vector3, impact_speed: float, _impact_point: Vector3, _hitter: RigidBody3D) -> void:
	if _collider:
		_collider.set_deferred(&"disabled", true)
	if _visual_root:
		_visual_root.visible = false
	if _stump_mesh:
		_stump_mesh.visible = true

	if not manager:
		return

	var scale_ratio := _tree_scale / 0.375
	var center_height := 2.4 * scale_ratio

	# Spawn dynamic toppling/tumbling tree RigidBody3D.
	var dynamic_tree := RigidBody3D.new()
	dynamic_tree.mass = 4.5
	dynamic_tree.angular_damp = 0.5
	dynamic_tree.linear_damp = 0.2

	if _visual_root:
		var visual_copy := _visual_root.duplicate() as Node3D
		visual_copy.visible = true
		visual_copy.scale = Vector3.ONE * _tree_scale
		visual_copy.position = Vector3(0.0, -center_height, 0.0)
		dynamic_tree.add_child(visual_copy)

	# Trunk collider
	var trunk_col := CollisionShape3D.new()
	var trunk_shape := CapsuleShape3D.new()
	trunk_shape.radius = 0.26 * scale_ratio
	trunk_shape.height = 3.8 * scale_ratio
	trunk_col.shape = trunk_shape
	trunk_col.position = Vector3(0.0, -0.3 * scale_ratio, 0.0)
	dynamic_tree.add_child(trunk_col)

	# Canopy collider so the fallen tree rests naturally on its foliage.
	var canopy_col := CollisionShape3D.new()
	var canopy_shape := SphereShape3D.new()
	canopy_shape.radius = 1.15 * scale_ratio
	canopy_col.shape = canopy_shape
	canopy_col.position = Vector3(0.0, 1.45 * scale_ratio, 0.0)
	dynamic_tree.add_child(canopy_col)

	var flat_dir := Vector3(impulse_dir.x, 0.0, impulse_dir.z)
	if flat_dir.length_squared() < 0.01:
		flat_dir = Vector3.FORWARD
	flat_dir = flat_dir.normalized()

	var launch_speed := clampf(impact_speed, 4.5, 20.0)
	var linear_vel := flat_dir * (launch_speed * 0.8) + Vector3(0.0, _rng.randf_range(2.2, 4.6), 0.0)
	var spin_axis := Vector3.UP.cross(flat_dir).normalized()
	var angular_vel := spin_axis * _rng.randf_range(3.0, 6.0) + Vector3(0.0, _rng.randf_range(-2.0, 2.0), 0.0)

	var spawn_xform := Transform3D(global_transform.basis, global_position + Vector3(0.0, center_height + 0.35, 0.0))
	manager.register_custom_debris(dynamic_tree, spawn_xform, linear_vel, angular_vel, 30.0)

	# Wood splinters around the snapped trunk!
	var wood_mat := manager.get_wood_material(true)
	for i: int in 6:
		var splinter_size := Vector3(_rng.randf_range(0.12, 0.24), _rng.randf_range(0.35, 0.75), _rng.randf_range(0.12, 0.24))
		var offset := Vector3(_rng.randf_range(-0.4, 0.4), _rng.randf_range(0.4, 1.1), _rng.randf_range(-0.4, 0.4))
		var s_vel := flat_dir * _rng.randf_range(3.0, 8.0) + Vector3(_rng.randf_range(-3.0, 3.0), _rng.randf_range(2.5, 6.0), _rng.randf_range(-3.0, 3.0))
		var s_ang := Vector3(_rng.randf_range(-9.0, 9.0), _rng.randf_range(-9.0, 9.0), _rng.randf_range(-9.0, 9.0))
		manager.spawn_box_debris(global_position + offset, splinter_size, wood_mat, s_vel, s_ang, 0.6, 16.0)

	manager.spawn_leaf_burst(global_position + Vector3(0.0, 3.4 * scale_ratio, 0.0), 42)
	manager.spawn_dust_burst(global_position + Vector3(0.0, 0.6, 0.0), 1.1, 16)
	manager.play_destruction_sound(global_position, &"tree", 1.5)


func _on_reset() -> void:
	if _collider:
		_collider.set_deferred(&"disabled", false)
	if _visual_root:
		_visual_root.visible = true
	if _stump_mesh:
		_stump_mesh.visible = false
