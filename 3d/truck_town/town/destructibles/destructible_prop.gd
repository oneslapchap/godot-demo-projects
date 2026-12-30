class_name DestructibleProp
extends DestructibleBase

enum PropType {
	CRATE,
	FENCE,
	BARRIER,
	CONE,
	BARREL,
}

@export var prop_type: PropType = PropType.CRATE

var _visual_root: Node3D
var _static_body: StaticBody3D
var _collider: CollisionShape3D
var _rng := RandomNumberGenerator.new()

# Cached prop materials shared across all instances for low draw/memory overhead.
static var _materials_ready: bool = false
static var _mat_crate_body: StandardMaterial3D
static var _mat_crate_trim: StandardMaterial3D
static var _mat_fence: StandardMaterial3D
static var _mat_orange: StandardMaterial3D
static var _mat_white: StandardMaterial3D
static var _mat_rubber: StandardMaterial3D
static var _mat_barrel_red: StandardMaterial3D
static var _mat_barrel_band: StandardMaterial3D
static var _mat_barrel_rim: StandardMaterial3D


static func _ensure_materials() -> void:
	if _materials_ready:
		return
	_materials_ready = true

	_mat_crate_body = StandardMaterial3D.new()
	_mat_crate_body.albedo_color = Color(0.68, 0.47, 0.25)
	_mat_crate_body.roughness = 0.88

	_mat_crate_trim = StandardMaterial3D.new()
	_mat_crate_trim.albedo_color = Color(0.45, 0.29, 0.14)
	_mat_crate_trim.roughness = 0.92

	_mat_fence = StandardMaterial3D.new()
	_mat_fence.albedo_color = Color(0.88, 0.85, 0.78)
	_mat_fence.roughness = 0.85

	_mat_orange = StandardMaterial3D.new()
	_mat_orange.albedo_color = Color(0.95, 0.36, 0.08)
	_mat_orange.roughness = 0.55

	_mat_white = StandardMaterial3D.new()
	_mat_white.albedo_color = Color(0.94, 0.94, 0.94)
	_mat_white.roughness = 0.6

	_mat_rubber = StandardMaterial3D.new()
	_mat_rubber.albedo_color = Color(0.14, 0.14, 0.16)
	_mat_rubber.roughness = 0.85

	_mat_barrel_red = StandardMaterial3D.new()
	_mat_barrel_red.albedo_color = Color(0.82, 0.12, 0.1)
	_mat_barrel_red.metallic = 0.35
	_mat_barrel_red.roughness = 0.45

	_mat_barrel_band = StandardMaterial3D.new()
	_mat_barrel_band.albedo_color = Color(0.95, 0.78, 0.12)
	_mat_barrel_band.roughness = 0.5

	_mat_barrel_rim = StandardMaterial3D.new()
	_mat_barrel_rim.albedo_color = Color(0.22, 0.22, 0.25)
	_mat_barrel_rim.metallic = 0.65
	_mat_barrel_rim.roughness = 0.4


func setup_prop(p_type: PropType, p_manager: DestructionManager) -> void:
	_ensure_materials()
	_rng.randomize()
	prop_type = p_type
	manager = p_manager

	_visual_root = Node3D.new()
	_visual_root.name = "Visual"
	add_child(_visual_root)

	_static_body = StaticBody3D.new()
	_static_body.name = "StaticBody3D"
	add_child(_static_body)

	_collider = CollisionShape3D.new()
	_static_body.add_child(_collider)

	match prop_type:
		PropType.CRATE:
			_build_crate()
		PropType.FENCE:
			_build_fence()
		PropType.BARRIER:
			_build_barrier()
		PropType.CONE:
			_build_cone()
		PropType.BARREL:
			_build_barrel()

	current_health = max_health
	p_manager.register_destructible(self)


func get_target_center() -> Vector3:
	match prop_type:
		PropType.CRATE:
			return to_global(Vector3(0.0, 0.45, 0.0))
		PropType.FENCE:
			return to_global(Vector3(0.0, 0.55, 0.0))
		PropType.BARRIER:
			return to_global(Vector3(0.0, 0.5, 0.0))
		PropType.CONE:
			return to_global(Vector3(0.0, 0.36, 0.0))
		PropType.BARREL:
			return to_global(Vector3(0.0, 0.58, 0.0))
	return global_position


func _add_box_part(size: Vector3, pos: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var m := BoxMesh.new()
	m.size = size
	mi.mesh = m
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	_visual_root.add_child(mi)
	return mi


func _add_cyl_part(top_r: float, bottom_r: float, h: float, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var m := CylinderMesh.new()
	m.top_radius = top_r
	m.bottom_radius = bottom_r
	m.height = h
	m.radial_segments = 12
	mi.mesh = m
	mi.material_override = mat
	mi.position = pos
	_visual_root.add_child(mi)
	return mi


func _build_crate() -> void:
	display_name = "Crate"
	destroyed_verb = "smashed!"
	max_health = 6.0
	min_impact_speed = 1.6
	damage_per_speed = 6.0
	vehicle_slowdown_factor = 0.02
	shake_intensity = 0.09

	# Core box + outer wooden frame planks.
	_add_box_part(Vector3(0.84, 0.84, 0.84), Vector3(0.0, 0.45, 0.0), _mat_crate_body)
	_add_box_part(Vector3(0.92, 0.14, 0.92), Vector3(0.0, 0.09, 0.0), _mat_crate_trim)
	_add_box_part(Vector3(0.92, 0.14, 0.92), Vector3(0.0, 0.81, 0.0), _mat_crate_trim)
	_add_box_part(Vector3(0.92, 0.86, 0.12), Vector3(0.0, 0.45, 0.4), _mat_crate_trim)
	_add_box_part(Vector3(0.92, 0.86, 0.12), Vector3(0.0, 0.45, -0.4), _mat_crate_trim)

	var col_shape := BoxShape3D.new()
	col_shape.size = Vector3(0.9, 0.9, 0.9)
	_collider.shape = col_shape
	_collider.position = Vector3(0.0, 0.45, 0.0)

	var sensor := BoxShape3D.new()
	sensor.size = Vector3(1.25, 1.15, 1.25)
	setup_impact_area(sensor, Vector3(0.0, 0.5, 0.0))


func _build_fence() -> void:
	display_name = "Fence"
	destroyed_verb = "shattered!"
	max_health = 6.0
	min_impact_speed = 1.5
	damage_per_speed = 6.0
	vehicle_slowdown_factor = 0.025
	shake_intensity = 0.1

	# 3 vertical posts + 2 long horizontal rails.
	for x_pos: float in [-1.35, 0.0, 1.35]:
		_add_box_part(Vector3(0.14, 1.05, 0.14), Vector3(x_pos, 0.525, 0.0), _mat_fence)
	_add_box_part(Vector3(2.96, 0.14, 0.08), Vector3(0.0, 0.36, 0.04), _mat_fence)
	_add_box_part(Vector3(2.96, 0.14, 0.08), Vector3(0.0, 0.78, 0.04), _mat_fence)

	var col_shape := BoxShape3D.new()
	col_shape.size = Vector3(3.0, 1.05, 0.22)
	_collider.shape = col_shape
	_collider.position = Vector3(0.0, 0.525, 0.0)

	var sensor := BoxShape3D.new()
	sensor.size = Vector3(3.2, 1.25, 0.85)
	setup_impact_area(sensor, Vector3(0.0, 0.58, 0.0))


func _build_barrier() -> void:
	display_name = "Road Barrier"
	destroyed_verb = "busted!"
	max_health = 6.0
	min_impact_speed = 1.5
	damage_per_speed = 6.0
	vehicle_slowdown_factor = 0.03
	shake_intensity = 0.1

	# Sawhorse legs
	for x_pos: float in [-0.82, 0.82]:
		_add_box_part(Vector3(0.1, 0.92, 0.1), Vector3(x_pos, 0.44, 0.14), _mat_crate_trim, Vector3(-0.24, 0.0, 0.0))
		_add_box_part(Vector3(0.1, 0.92, 0.1), Vector3(x_pos, 0.44, -0.14), _mat_crate_trim, Vector3(0.24, 0.0, 0.0))
	# Orange & white striped hazard boards
	_add_box_part(Vector3(2.2, 0.24, 0.1), Vector3(0.0, 0.74, 0.0), _mat_orange)
	_add_box_part(Vector3(0.55, 0.25, 0.11), Vector3(-0.55, 0.74, 0.0), _mat_white)
	_add_box_part(Vector3(0.55, 0.25, 0.11), Vector3(0.55, 0.74, 0.0), _mat_white)
	_add_box_part(Vector3(2.05, 0.14, 0.08), Vector3(0.0, 0.38, 0.0), _mat_white)

	var col_shape := BoxShape3D.new()
	col_shape.size = Vector3(2.2, 0.92, 0.48)
	_collider.shape = col_shape
	_collider.position = Vector3(0.0, 0.46, 0.0)

	var sensor := BoxShape3D.new()
	sensor.size = Vector3(2.45, 1.15, 0.95)
	setup_impact_area(sensor, Vector3(0.0, 0.52, 0.0))


func _build_cone() -> void:
	display_name = "Traffic Cone"
	destroyed_verb = "launched!"
	max_health = 3.0
	min_impact_speed = 1.0
	damage_per_speed = 8.0
	vehicle_slowdown_factor = 0.0
	shake_intensity = 0.03

	_add_box_part(Vector3(0.46, 0.07, 0.46), Vector3(0.0, 0.035, 0.0), _mat_rubber)
	_add_cyl_part(0.06, 0.2, 0.68, Vector3(0.0, 0.38, 0.0), _mat_orange)
	_add_cyl_part(0.115, 0.155, 0.16, Vector3(0.0, 0.42, 0.0), _mat_white)

	var col_shape := CylinderShape3D.new()
	col_shape.radius = 0.22
	col_shape.height = 0.72
	_collider.shape = col_shape
	_collider.position = Vector3(0.0, 0.36, 0.0)

	var sensor := CylinderShape3D.new()
	sensor.radius = 0.5
	sensor.height = 1.0
	setup_impact_area(sensor, Vector3(0.0, 0.45, 0.0))


func _build_barrel() -> void:
	display_name = "Fuel Barrel"
	destroyed_verb = "exploded!"
	max_health = 5.0
	min_impact_speed = 1.8
	damage_per_speed = 6.0
	vehicle_slowdown_factor = 0.04
	shake_intensity = 0.45

	_add_cyl_part(0.38, 0.38, 1.12, Vector3(0.0, 0.56, 0.0), _mat_barrel_red)
	_add_cyl_part(0.395, 0.395, 0.22, Vector3(0.0, 0.56, 0.0), _mat_barrel_band)
	_add_cyl_part(0.41, 0.41, 0.07, Vector3(0.0, 1.09, 0.0), _mat_barrel_rim)
	_add_cyl_part(0.41, 0.41, 0.07, Vector3(0.0, 0.04, 0.0), _mat_barrel_rim)

	var col_shape := CylinderShape3D.new()
	col_shape.radius = 0.4
	col_shape.height = 1.14
	_collider.shape = col_shape
	_collider.position = Vector3(0.0, 0.57, 0.0)

	var sensor := CylinderShape3D.new()
	sensor.radius = 0.68
	sensor.height = 1.35
	setup_impact_area(sensor, Vector3(0.0, 0.62, 0.0))


func _on_destroyed(impulse_dir: Vector3, impact_speed: float, _impact_point: Vector3, _hitter: RigidBody3D) -> void:
	if _collider:
		_collider.set_deferred(&"disabled", true)
	if _visual_root:
		_visual_root.visible = false

	if not manager:
		return

	var flat_dir := Vector3(impulse_dir.x, 0.0, impulse_dir.z)
	if flat_dir.length_squared() < 0.01:
		flat_dir = Vector3.FORWARD
	flat_dir = flat_dir.normalized()
	var launch := clampf(impact_speed, 4.0, 22.0)
	var center := get_target_center()

	match prop_type:
		PropType.CRATE:
			_shatter_crate(center, flat_dir, launch)
			_collapse_stacked_crates_above(flat_dir, launch)
		PropType.FENCE:
			_shatter_fence(center, flat_dir, launch)
		PropType.BARRIER:
			_shatter_barrier(center, flat_dir, launch)
		PropType.CONE:
			_launch_cone(flat_dir, launch)
		PropType.BARREL:
			_explode_barrel(center, flat_dir, launch)


func _shatter_crate(center: Vector3, flat_dir: Vector3, launch: float) -> void:
	for i: int in 7:
		var mat := _mat_crate_body if i % 2 == 0 else _mat_crate_trim
		var size := Vector3(_rng.randf_range(0.14, 0.24), _rng.randf_range(0.1, 0.2), _rng.randf_range(0.55, 0.88))
		var offset := Vector3(_rng.randf_range(-0.35, 0.35), _rng.randf_range(-0.25, 0.35), _rng.randf_range(-0.35, 0.35))
		var vel := flat_dir * _rng.randf_range(0.6, 1.15) * launch + Vector3(_rng.randf_range(-3.0, 3.0), _rng.randf_range(2.2, 5.5), _rng.randf_range(-3.0, 3.0))
		var ang := Vector3(_rng.randf_range(-10.0, 10.0), _rng.randf_range(-10.0, 10.0), _rng.randf_range(-10.0, 10.0))
		var rot := Basis.from_euler(Vector3(_rng.randf_range(0.0, TAU), _rng.randf_range(0.0, TAU), _rng.randf_range(0.0, TAU)))
		manager.spawn_box_debris(center + offset, size, mat, vel, ang, 0.8, 22.0, rot)

	manager.spawn_dust_burst(center, 0.7, 12)
	manager.play_destruction_sound(center, &"wood", -1.5)


func _collapse_stacked_crates_above(flat_dir: Vector3, launch: float) -> void:
	# Prevent any stacked crate directly on top of a smashed crate from hovering in mid-air.
	if not manager:
		return
	var my_pos := global_position
	for other: DestructibleBase in manager.destructibles:
		if other == self or other.is_destroyed or not (other is DestructibleProp):
			continue
		var other_prop := other as DestructibleProp
		if other_prop.prop_type != PropType.CRATE:
			continue
		var diff := other_prop.global_position - my_pos
		var horiz_dist := Vector2(diff.x, diff.z).length()
		if horiz_dist < 0.75 and diff.y > 0.3 and diff.y < 1.35:
			other_prop.apply_damage(other_prop.max_health + 1.0, flat_dir, maxf(launch * 0.8, 5.0), other_prop.get_target_center(), null)


func _shatter_fence(center: Vector3, flat_dir: Vector3, launch: float) -> void:
	var local_offsets: Array[Vector3] = [
		Vector3(-1.2, 0.45, 0.0),
		Vector3(0.0, 0.45, 0.0),
		Vector3(1.2, 0.45, 0.0),
		Vector3(-0.65, 0.72, 0.04),
		Vector3(0.65, 0.72, 0.04),
		Vector3(0.0, 0.35, 0.04),
	]
	for i: int in local_offsets.size():
		var is_rail := i >= 3
		var size := Vector3(1.35, 0.13, 0.08) if is_rail else Vector3(0.14, 0.95, 0.14)
		var spawn_pos := to_global(local_offsets[i])
		var vel := flat_dir * _rng.randf_range(0.65, 1.2) * launch + Vector3(_rng.randf_range(-2.6, 2.6), _rng.randf_range(2.2, 5.2), _rng.randf_range(-2.6, 2.6))
		var ang := Vector3(_rng.randf_range(-9.0, 9.0), _rng.randf_range(-9.0, 9.0), _rng.randf_range(-9.0, 9.0))
		manager.spawn_box_debris(spawn_pos, size, _mat_fence, vel, ang, 0.85, 22.0, global_transform.basis)

	manager.spawn_dust_burst(center, 0.9, 10)
	manager.play_destruction_sound(center, &"wood", -2.0)


func _shatter_barrier(center: Vector3, flat_dir: Vector3, launch: float) -> void:
	var parts: Array[Dictionary] = [
		{"size": Vector3(1.1, 0.24, 0.1), "pos": Vector3(-0.52, 0.74, 0.0), "mat": _mat_orange},
		{"size": Vector3(1.1, 0.24, 0.1), "pos": Vector3(0.52, 0.74, 0.0), "mat": _mat_white},
		{"size": Vector3(1.4, 0.14, 0.08), "pos": Vector3(0.0, 0.38, 0.0), "mat": _mat_white},
		{"size": Vector3(0.1, 0.88, 0.1), "pos": Vector3(-0.8, 0.44, 0.0), "mat": _mat_crate_trim},
		{"size": Vector3(0.1, 0.88, 0.1), "pos": Vector3(0.8, 0.44, 0.0), "mat": _mat_crate_trim},
	]
	for p: Dictionary in parts:
		var spawn_pos := to_global(p["pos"] as Vector3)
		var vel := flat_dir * _rng.randf_range(0.7, 1.25) * launch + Vector3(_rng.randf_range(-2.8, 2.8), _rng.randf_range(2.4, 5.6), _rng.randf_range(-2.8, 2.8))
		var ang := Vector3(_rng.randf_range(-10.0, 10.0), _rng.randf_range(-10.0, 10.0), _rng.randf_range(-10.0, 10.0))
		manager.spawn_box_debris(spawn_pos, p["size"] as Vector3, p["mat"] as Material, vel, ang, 0.9, 22.0, global_transform.basis)

	manager.spawn_dust_burst(center, 0.8, 10)
	manager.play_destruction_sound(center, &"wood", -1.5)


func _launch_cone(flat_dir: Vector3, launch: float) -> void:
	var dynamic_cone := RigidBody3D.new()
	dynamic_cone.mass = 0.45
	dynamic_cone.angular_damp = 0.3
	dynamic_cone.linear_damp = 0.1

	var visual_copy := _visual_root.duplicate() as Node3D
	visual_copy.visible = true
	visual_copy.position = Vector3(0.0, -0.35, 0.0)
	dynamic_cone.add_child(visual_copy)

	var col := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = 0.2
	shape.height = 0.7
	col.shape = shape
	dynamic_cone.add_child(col)

	var vel := flat_dir * (launch * 1.35) + Vector3(_rng.randf_range(-2.0, 2.0), _rng.randf_range(3.0, 6.2), _rng.randf_range(-2.0, 2.0))
	var ang := Vector3(_rng.randf_range(-14.0, 14.0), _rng.randf_range(-10.0, 10.0), _rng.randf_range(-14.0, 14.0))
	var spawn_xform := Transform3D(global_transform.basis, global_position + Vector3(0.0, 0.38, 0.0))
	manager.register_custom_debris(dynamic_cone, spawn_xform, vel, ang, 24.0)
	manager.play_destruction_sound(global_position, &"cone", -6.0)


func _explode_barrel(center: Vector3, flat_dir: Vector3, launch: float) -> void:
	# Spawn flying scorched red/dark metal drum shards.
	for i: int in 8:
		var mat := _mat_barrel_red if i % 3 != 0 else _mat_barrel_rim
		var size := Vector3(_rng.randf_range(0.22, 0.42), _rng.randf_range(0.18, 0.38), _rng.randf_range(0.12, 0.22))
		var offset := Vector3(_rng.randf_range(-0.3, 0.3), _rng.randf_range(-0.3, 0.3), _rng.randf_range(-0.3, 0.3))
		var burst_dir := Vector3(_rng.randf_range(-1.0, 1.0), _rng.randf_range(0.6, 1.8), _rng.randf_range(-1.0, 1.0)).normalized()
		var vel := burst_dir * _rng.randf_range(7.0, 14.0) + flat_dir * (launch * 0.35)
		var ang := Vector3(_rng.randf_range(-14.0, 14.0), _rng.randf_range(-14.0, 14.0), _rng.randf_range(-14.0, 14.0))
		manager.spawn_box_debris(center + offset, size, mat, vel, ang, 1.1, 22.0)

	manager.trigger_explosion(center, 9.5, 16.0, 80.0, self)


func _on_reset() -> void:
	if _collider:
		_collider.set_deferred(&"disabled", false)
	if _visual_root:
		_visual_root.visible = true
