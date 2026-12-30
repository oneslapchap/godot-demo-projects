extends Node3D
## Turns a static prop (a house, tree, lamp, ...) into a destructible object.
## Attach this script to the prop root; its meshes and collision shapes are
## discovered automatically, and an Area3D sensor is added for vehicle impacts.

signal damaged(remaining_health: float)
signal destroyed(points: int, object_name: String)

const MeshFracturer = preload("res://town/mesh_fracturer.gd")
const DUST_TEXTURE: Texture2D = preload("res://vehicles/particle_smoke.png")
const BREAK_SOUNDS: Array[AudioStream] = [
	preload("res://vehicles/impact_2.wav"),
	preload("res://vehicles/impact_3.wav"),
	preload("res://vehicles/impact_4.wav"),
]

@export var display_name := "Object"
@export var max_health := 100.0
@export var points := 50
@export var debris_grid := Vector3i(2, 2, 2)
@export var debris_mass := 6.0
@export var min_impact_speed := 3.0
@export var damage_per_speed := 14.0
@export var sensor_margin := 0.35
@export var debris_lifetime := 24.0
@export var hit_cooldown := 0.35

var health := 0.0
var is_destroyed := false

var _sensor: Area3D
var _collision_shapes: Array[CollisionShape3D] = []
var _meshes: Array[MeshInstance3D] = []
var _lights: Array[Light3D] = []
var _hidden_visibility: Dictionary = {}
var _impact_times: Dictionary = {}
var _has_local_bounds := false

static var _dust_material: StandardMaterial3D
static var _debris_physics_material: PhysicsMaterial


func _ready() -> void:
	add_to_group(&"destructible")
	health = max_health
	_cache_parts()
	_create_sensor()


func _cache_parts() -> void:
	for node in find_children("*", "CollisionShape3D", true, false):
		_collision_shapes.append(node as CollisionShape3D)
	for node in find_children("*", "MeshInstance3D", true, false):
		_meshes.append(node as MeshInstance3D)
	for node in find_children("*", "Light3D", true, false):
		_lights.append(node as Light3D)


func _create_sensor() -> void:
	if _meshes.is_empty():
		return
	var local_aabb := _calculate_local_aabb()
	if not _has_local_bounds:
		return
	local_aabb = local_aabb.grow(sensor_margin)

	_sensor = Area3D.new()
	_sensor.name = "ImpactSensor"
	_sensor.collision_layer = 0
	_sensor.collision_mask = 1
	_sensor.monitorable = false
	_sensor.monitoring = true
	_sensor.position = local_aabb.get_center()

	var sensor_shape := CollisionShape3D.new()
	sensor_shape.name = "SensorShape"
	var box_shape := BoxShape3D.new()
	box_shape.size = Vector3(
			maxf(local_aabb.size.x, 1.0),
			maxf(local_aabb.size.y, 1.0),
			maxf(local_aabb.size.z, 1.0)
	)
	sensor_shape.shape = box_shape
	_sensor.add_child(sensor_shape)
	_sensor.body_entered.connect(_on_body_entered)
	add_child(_sensor)


func _calculate_local_aabb() -> AABB:
	_has_local_bounds = false
	var result := AABB()
	var prop_inverse := global_transform.affine_inverse()

	for mesh_instance in _meshes:
		if mesh_instance == null or mesh_instance.mesh == null:
			continue
		var relative_transform := prop_inverse * mesh_instance.global_transform
		var mesh_aabb := mesh_instance.mesh.get_aabb()
		for corner in 8:
			var point := relative_transform * mesh_aabb.get_endpoint(corner)
			if not _has_local_bounds:
				result = AABB(point, Vector3.ZERO)
				_has_local_bounds = true
			else:
				result = result.expand(point)
	return result


func _on_body_entered(body: Node3D) -> void:
	if is_destroyed or body == null or not (body is VehicleBody3D):
		return
	var now := Time.get_ticks_msec()
	var body_id := body.get_instance_id()
	if now - int(_impact_times.get(body_id, -1000000)) < int(hit_cooldown * 1000.0):
		return
	_impact_times[body_id] = now

	var vehicle := body as VehicleBody3D
	var speed := vehicle.linear_velocity.length()
	if speed < min_impact_speed:
		return

	var mass_factor := clampf(sqrt(vehicle.mass / 40.0), 0.6, 1.6)
	var boost_factor := 1.35 if vehicle.get(&"turbo_active") == true else 1.0
	var damage := (speed - min_impact_speed) * damage_per_speed * mass_factor * boost_factor
	health = maxf(health - damage, 0.0)

	var impact_point := vehicle.global_position + vehicle.linear_velocity.normalized() * 1.6
	if health > 0.0:
		damaged.emit(health)
		_spawn_dust(impact_point, 0.65, 12)
		return

	is_destroyed = true
	_shatter.call_deferred(vehicle.linear_velocity, impact_point)


func _shatter(impact_velocity: Vector3, impact_point: Vector3) -> void:
	if not is_inside_tree():
		return

	# Remember the current visibility so lights return to the right state after
	# the prop is restored (for example after cycling the time of day).
	_hidden_visibility.clear()
	for mesh_instance in _meshes:
		if is_instance_valid(mesh_instance):
			_hidden_visibility[mesh_instance] = mesh_instance.visible
	for light in _lights:
		if is_instance_valid(light):
			_hidden_visibility[light] = light.visible

	var local_aabb := _calculate_local_aabb()
	var center_global := global_transform * local_aabb.get_center()
	var base_global := global_transform * Vector3(
			local_aabb.get_center().x,
			local_aabb.position.y + local_aabb.size.y * 0.2,
			local_aabb.get_center().z
	)
	var fragments := MeshFracturer.fracture(self, _meshes, debris_grid)

	for shape in _collision_shapes:
		if is_instance_valid(shape):
			shape.set_deferred("disabled", true)
	if _sensor != null:
		_sensor.set_deferred("monitoring", false)
	for mesh_instance in _meshes:
		if is_instance_valid(mesh_instance):
			mesh_instance.visible = false
	for light in _lights:
		if is_instance_valid(light):
			light.visible = false

	var effects_root := _get_effects_root()
	var burst_root := Node3D.new()
	burst_root.name = "Debris"
	effects_root.add_child(burst_root)

	var total_weight := 0.0
	for fragment in fragments:
		total_weight += float(fragment["weight"])
	var prop_basis := global_transform.basis.orthonormalized()

	for fragment_index in fragments.size():
		var fragment: Dictionary = fragments[fragment_index]
		var body := RigidBody3D.new()
		body.name = "Fragment%d" % fragment_index
		body.mass = clampf(debris_mass * float(fragment["weight"]) / maxf(total_weight, 0.001), 0.25, 8.0)
		body.collision_layer = 1
		body.collision_mask = 1
		body.physics_material_override = _get_debris_physics_material()
		body.linear_damp = 0.15
		body.angular_damp = 0.35

		var fragment_mesh := MeshInstance3D.new()
		fragment_mesh.mesh = fragment["mesh"]
		body.add_child(fragment_mesh)
		var collision := CollisionShape3D.new()
		collision.shape = fragment["shape"]
		body.add_child(collision)

		burst_root.add_child(body)
		var fragment_center: Vector3 = fragment["center"]
		body.global_transform = Transform3D(prop_basis, global_transform * fragment_center)

		var scatter := body.global_position - impact_point
		scatter.y = maxf(scatter.y, 0.8) + 0.8
		scatter = scatter.normalized()
		body.linear_velocity = (
				impact_velocity * 0.5
				+ scatter * randf_range(2.0, 4.5)
				+ Vector3.UP * randf_range(0.6, 2.2)
		)
		body.angular_velocity = Vector3(
				randf_range(-4.0, 4.0),
				randf_range(-4.0, 4.0),
				randf_range(-4.0, 4.0)
		)

	if debris_lifetime > 0.0:
		var cleanup_timer := Timer.new()
		cleanup_timer.one_shot = true
		cleanup_timer.wait_time = debris_lifetime
		cleanup_timer.autostart = true
		cleanup_timer.timeout.connect(burst_root.queue_free)
		burst_root.add_child(cleanup_timer)

	_spawn_dust(impact_point, 1.5, 42)
	_spawn_dust(center_global, 2.2, 64)
	_spawn_dust(base_global, 2.0, 48)
	_play_break_sound(center_global)
	destroyed.emit(points, display_name)


func _get_effects_root() -> Node3D:
	var root := get_tree().get_first_node_in_group(&"destruction_debris") as Node3D
	if root != null:
		return root
	var current_scene := get_tree().current_scene as Node3D
	if current_scene != null:
		return current_scene
	return get_parent() as Node3D


func _spawn_dust(at_position: Vector3, effect_scale: float, amount: int) -> void:
	var effects_root := _get_effects_root()
	var dust := CPUParticles3D.new()
	dust.name = "Dust"
	dust.emitting = false
	dust.one_shot = true
	dust.amount = amount
	dust.lifetime = 1.4 + effect_scale * 0.5
	dust.explosiveness = 0.9
	dust.randomness = 0.55
	dust.local_coords = false
	dust.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	dust.emission_sphere_radius = 0.25 + effect_scale * 0.35
	dust.direction = Vector3.UP
	dust.spread = 85.0
	dust.initial_velocity_min = 1.0 + effect_scale
	dust.initial_velocity_max = 2.0 + effect_scale * 2.4
	dust.gravity = Vector3(0.0, -2.2, 0.0)
	dust.damping_min = 1.0
	dust.damping_max = 2.0
	dust.scale_amount_min = 0.45 + effect_scale * 0.35
	dust.scale_amount_max = 0.9 + effect_scale * 0.75
	dust.color = Color(0.82, 0.76, 0.66, 0.8)

	var color_ramp := Gradient.new()
	color_ramp.offsets = PackedFloat32Array([0.0, 0.25, 1.0])
	color_ramp.colors = PackedColorArray([
		Color(1.0, 1.0, 1.0, 0.85),
		Color(1.0, 1.0, 1.0, 0.55),
		Color(1.0, 1.0, 1.0, 0.0),
	])
	dust.color_ramp = color_ramp
	dust.mesh = _get_dust_quad_mesh()

	effects_root.add_child(dust)
	dust.global_position = at_position
	dust.emitting = true

	var cleanup_timer := Timer.new()
	cleanup_timer.one_shot = true
	cleanup_timer.wait_time = dust.lifetime + 1.0
	cleanup_timer.autostart = true
	cleanup_timer.timeout.connect(dust.queue_free)
	dust.add_child(cleanup_timer)


func _play_break_sound(at_position: Vector3) -> void:
	var effects_root := _get_effects_root()
	var player := AudioStreamPlayer3D.new()
	player.name = "BreakSound"
	player.stream = BREAK_SOUNDS[randi() % BREAK_SOUNDS.size()]
	player.volume_db = 5.0
	player.pitch_scale = randf_range(0.55, 0.75)
	player.unit_size = 10.0
	player.max_distance = 120.0
	effects_root.add_child(player)
	player.global_position = at_position
	player.finished.connect(player.queue_free)
	player.play()


func reset_prop() -> void:
	is_destroyed = false
	health = max_health
	_impact_times.clear()
	for node in _hidden_visibility:
		if is_instance_valid(node):
			node.set(&"visible", _hidden_visibility[node])
	_hidden_visibility.clear()
	for shape in _collision_shapes:
		if is_instance_valid(shape):
			shape.set_deferred("disabled", false)
	if _sensor != null:
		_sensor.set_deferred("monitoring", true)


static func _get_dust_quad_mesh() -> QuadMesh:
	if _dust_material == null:
		_dust_material = StandardMaterial3D.new()
		_dust_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_dust_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_dust_material.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		_dust_material.billboard_keep_scale = true
		_dust_material.vertex_color_use_as_albedo = true
		_dust_material.albedo_texture = DUST_TEXTURE
		_dust_material.albedo_color = Color.WHITE
		_dust_material.disable_receive_shadows = true
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	quad.material = _dust_material
	return quad


static func _get_debris_physics_material() -> PhysicsMaterial:
	if _debris_physics_material == null:
		_debris_physics_material = PhysicsMaterial.new()
		_debris_physics_material.friction = 0.85
		_debris_physics_material.bounce = 0.12
	return _debris_physics_material
