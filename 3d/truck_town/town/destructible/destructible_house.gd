extends Node

const MeshFracture := preload("res://town/destructible/mesh_fracture.gd")
const DESTROY_SPEED := 7.0
const BIN_SIZE := 2.1

var destroyed := false
var house: StaticBody3D
var _mesh_instance: MeshInstance3D
var _collider: CollisionShape3D
var _debris_root: Node3D
var _impact_sound: AudioStream


func setup(p_house: StaticBody3D, debris_root: Node3D, impact_sound: AudioStream) -> void:
	house = p_house
	_debris_root = debris_root
	_impact_sound = impact_sound

	for child: Node in house.get_children():
		if child is MeshInstance3D:
			_mesh_instance = child
		elif child is CollisionShape3D:
			_collider = child

	if _mesh_instance == null:
		return

	var area := Area3D.new()
	area.name = "DestroyArea"
	area.monitoring = true
	area.monitorable = false
	var area_shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	var aabb: AABB = _mesh_instance.get_aabb()
	box.size = aabb.size + Vector3(0.4, 0.4, 0.4)
	area_shape.shape = box
	area_shape.position = aabb.get_center()
	area.add_child(area_shape)
	house.add_child(area)
	area.body_entered.connect(_on_body_entered)


func _on_body_entered(body: Node3D) -> void:
	if destroyed or body.is_in_group(&"debris"):
		return
	if body is RigidBody3D:
		var rigid := body as RigidBody3D
		var speed := rigid.linear_velocity.length()
		var previous: Variant = rigid.get(&"previous_speed")
		if previous != null:
			speed = maxf(speed, float(previous))
		if speed >= DESTROY_SPEED:
			destroy(rigid.linear_velocity, rigid.global_position)


func destroy(impact_velocity: Vector3, impact_point: Vector3) -> void:
	if destroyed or _mesh_instance == null:
		return
	destroyed = true

	if _collider:
		_collider.set_deferred(&"disabled", true)
	_mesh_instance.visible = false

	var chunks: Array[Dictionary] = MeshFracture.fracture(_mesh_instance, BIN_SIZE)
	if chunks.is_empty():
		_spawn_fallback_rubble(impact_velocity)
	else:
		for chunk: Dictionary in chunks:
			_spawn_chunk(chunk, impact_velocity, impact_point)

	_spawn_dust(impact_point)
	_play_impact()


func _spawn_chunk(chunk: Dictionary, impact_velocity: Vector3, impact_point: Vector3) -> void:
	var centroid: Vector3 = chunk["centroid"]
	if not centroid.is_finite():
		return

	var body := RigidBody3D.new()
	body.add_to_group(&"debris")
	body.mass = 14.0
	body.continuous_cd = false
	body.can_sleep = true
	body.linear_damp = 0.4
	body.angular_damp = 0.6

	var mesh_instance := MeshInstance3D.new()
	mesh_instance.mesh = chunk["mesh"]
	body.add_child(mesh_instance)

	var collision := CollisionShape3D.new()
	var box := BoxShape3D.new()
	var aabb := _points_aabb(chunk["points"])
	box.size = aabb.size.max(Vector3(0.18, 0.18, 0.18))
	collision.shape = box
	collision.position = aabb.get_center()
	body.add_child(collision)

	_debris_root.add_child(body)
	body.global_position = centroid

	var offset: Vector3 = centroid - impact_point
	var direction: Vector3 = impact_velocity.normalized()
	if offset.length() > 0.05:
		direction = (direction * 0.7 + offset.normalized() * 0.5 + Vector3.UP * 0.35).normalized()
	else:
		direction = (direction + Vector3.UP * 0.35).normalized()

	var impulse_strength: float = clampf(impact_velocity.length(), 6.0, 16.0) * body.mass * 0.11
	body.apply_central_impulse(direction * impulse_strength)
	body.apply_torque_impulse(Vector3(randf_range(-4.0, 4.0), randf_range(-4.0, 4.0), randf_range(-4.0, 4.0)))


func _points_aabb(points: PackedVector3Array) -> AABB:
	var aabb := AABB(points[0], Vector3.ZERO)
	for point: Vector3 in points:
		aabb = aabb.expand(point)
	return aabb


func _spawn_fallback_rubble(impact_velocity: Vector3) -> void:
	var aabb: AABB = _mesh_instance.global_transform * _mesh_instance.get_aabb()
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.8, 0.73, 0.34)
	for _i: int in 8:
		var body := RigidBody3D.new()
		body.add_to_group(&"debris")
		body.mass = 12.0
		var size := Vector3(randf_range(0.5, 1.2), randf_range(0.4, 0.9), randf_range(0.5, 1.2))
		var mesh_instance := MeshInstance3D.new()
		var box_mesh := BoxMesh.new()
		box_mesh.size = size
		box_mesh.material = material
		mesh_instance.mesh = box_mesh
		body.add_child(mesh_instance)
		var collision := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = size
		collision.shape = box
		body.add_child(collision)
		_debris_root.add_child(body)
		body.global_position = aabb.get_center() + Vector3(randf_range(-1.5, 1.5), randf_range(0.4, 2.0), randf_range(-1.5, 1.5))
		body.apply_central_impulse(impact_velocity.normalized() * 80.0 + Vector3.UP * 30.0)


func _spawn_dust(impact_point: Vector3) -> void:
	var particles := GPUParticles3D.new()
	particles.amount = 28
	particles.lifetime = 1.1
	particles.one_shot = true
	particles.explosiveness = 0.92
	particles.visibility_aabb = AABB(Vector3(-6, -2, -6), Vector3(12, 10, 12))

	var process := ParticleProcessMaterial.new()
	process.direction = Vector3(0, 1, 0)
	process.spread = 70.0
	process.initial_velocity_min = 2.0
	process.initial_velocity_max = 6.5
	process.gravity = Vector3(0, -2.5, 0)
	process.scale_min = 0.6
	process.scale_max = 1.6
	process.color = Color(0.72, 0.68, 0.58, 0.7)
	particles.process_material = process

	var draw := QuadMesh.new()
	draw.size = Vector2(0.7, 0.7)
	var draw_material := StandardMaterial3D.new()
	draw_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	draw_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	draw_material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	draw_material.albedo_color = Color(0.75, 0.7, 0.6, 0.55)
	draw_material.albedo_texture = preload("res://vehicles/particle_smoke.png")
	draw.material = draw_material
	particles.draw_pass_1 = draw

	_debris_root.add_child(particles)
	particles.global_position = impact_point + Vector3.UP * 0.8
	particles.emitting = true
	get_tree().create_timer(2.0).timeout.connect(particles.queue_free)


func _play_impact() -> void:
	if _impact_sound == null:
		return
	var player := AudioStreamPlayer3D.new()
	player.stream = _impact_sound
	player.unit_size = 12.0
	player.max_distance = 80.0
	_debris_root.add_child(player)
	player.global_position = house.global_position + Vector3.UP * 1.5
	player.play()
	player.finished.connect(player.queue_free)
