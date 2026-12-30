class_name DestructibleLamp
extends DestructibleBase

var _lamp_node: Node3D
var _lamp_mesh: Node3D
var _lamp_light: OmniLight3D
var _collider: CollisionShape3D
var _stump_mesh: MeshInstance3D
var _light_should_be_on: bool = false
var _rng := RandomNumberGenerator.new()


func setup_lamp(lamp_node: Node3D, p_manager: DestructionManager) -> void:
	_rng.randomize()
	_lamp_node = lamp_node
	manager = p_manager

	display_name = "Street Lamp"
	destroyed_verb = "snapped!"
	max_health = 8.0
	current_health = max_health
	min_impact_speed = 2.0
	damage_per_speed = 6.0
	vehicle_slowdown_factor = 0.05
	shake_intensity = 0.14
	impact_cooldown = 0.3

	_lamp_mesh = lamp_node.get_node_or_null("Mesh") as Node3D
	_lamp_light = lamp_node.get_node_or_null("Light") as OmniLight3D
	var static_body := lamp_node.get_node_or_null("StaticBody3D") as StaticBody3D
	if static_body:
		_collider = static_body.get_node_or_null("CollisionShape3D") as CollisionShape3D

	if _lamp_light:
		_light_should_be_on = _lamp_light.visible

	global_transform = lamp_node.global_transform

	var sensor_shape := CylinderShape3D.new()
	sensor_shape.radius = 0.65
	sensor_shape.height = 3.2
	setup_impact_area(sensor_shape, Vector3(0.0, 1.6, 0.0))

	_build_stump()
	p_manager.register_destructible(self)


func set_light_enabled(enabled: bool) -> void:
	_light_should_be_on = enabled
	if _lamp_light:
		_lamp_light.visible = enabled and not is_destroyed


func get_target_center() -> Vector3:
	return global_position + Vector3(0.0, 1.5, 0.0)


func _build_stump() -> void:
	_stump_mesh = MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.09
	cyl.bottom_radius = 0.14
	cyl.height = 0.36
	_stump_mesh.mesh = cyl
	_stump_mesh.material_override = manager.get_metal_material(true) if manager else null
	_stump_mesh.position = Vector3(0.0, 0.18, 0.0)
	_stump_mesh.visible = false
	add_child(_stump_mesh)


func _on_destroyed(impulse_dir: Vector3, impact_speed: float, _impact_point: Vector3, _hitter: RigidBody3D) -> void:
	if _collider:
		_collider.set_deferred(&"disabled", true)
	if _lamp_mesh:
		_lamp_mesh.visible = false
	if _lamp_light:
		_lamp_light.visible = false
	if _stump_mesh:
		_stump_mesh.visible = true

	if not manager:
		return

	# Spawn dynamic flying lamp pole using the real lamp mesh.
	var dynamic_lamp := RigidBody3D.new()
	dynamic_lamp.mass = 2.2
	dynamic_lamp.angular_damp = 0.3
	dynamic_lamp.linear_damp = 0.12

	if _lamp_mesh:
		var mesh_copy := _lamp_mesh.duplicate() as Node3D
		mesh_copy.visible = true
		mesh_copy.position = Vector3(0.0, -1.65, 0.0)
		dynamic_lamp.add_child(mesh_copy)

	var col := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.14
	cap.height = 3.1
	col.shape = cap
	dynamic_lamp.add_child(col)

	# If the lamp was lit, attach a flickering dying light for dramatic night/sunset crashes!
	if _light_should_be_on and _lamp_light:
		var dying_light := OmniLight3D.new()
		dying_light.light_color = _lamp_light.light_color
		dying_light.light_energy = _lamp_light.light_energy
		dying_light.omni_range = 10.0
		dying_light.position = Vector3(0.0, 1.45, 0.0)
		dynamic_lamp.add_child(dying_light)
		var flicker := dynamic_lamp.create_tween()
		flicker.tween_property(dying_light, ^"light_energy", 0.1, 0.07)
		flicker.tween_property(dying_light, ^"light_energy", 3.0, 0.06)
		flicker.tween_property(dying_light, ^"light_energy", 0.0, 0.1)
		flicker.tween_property(dying_light, ^"light_energy", 2.4, 0.08)
		flicker.tween_property(dying_light, ^"light_energy", 0.0, 0.25)
		flicker.finished.connect(dying_light.queue_free)

	var flat_dir := Vector3(impulse_dir.x, 0.0, impulse_dir.z)
	if flat_dir.length_squared() < 0.01:
		flat_dir = Vector3.FORWARD
	flat_dir = flat_dir.normalized()

	var launch_speed := clampf(impact_speed, 4.0, 22.0)
	var linear_vel := flat_dir * (launch_speed * 1.15) + Vector3(0.0, _rng.randf_range(3.2, 6.2), 0.0)
	var spin_axis := Vector3.UP.cross(flat_dir).normalized()
	var angular_vel := spin_axis * _rng.randf_range(5.5, 11.0) + Vector3(0.0, _rng.randf_range(-4.0, 4.0), 0.0)

	var spawn_xform := Transform3D(global_transform.basis, global_position + Vector3(0.0, 1.7, 0.0))
	manager.register_custom_debris(dynamic_lamp, spawn_xform, linear_vel, angular_vel, 26.0)

	# Sparks at snapped base and lamp bulb!
	manager.spawn_spark_burst(global_position + Vector3(0.0, 0.35, 0.0), 18)
	manager.spawn_spark_burst(global_position + Vector3(0.0, 3.0, 0.0), 14)
	manager.play_destruction_sound(global_position, &"lamp", 0.5)


func _on_reset() -> void:
	if _collider:
		_collider.set_deferred(&"disabled", false)
	if _lamp_mesh:
		_lamp_mesh.visible = true
	if _lamp_light:
		_lamp_light.visible = _light_should_be_on
	if _stump_mesh:
		_stump_mesh.visible = false
