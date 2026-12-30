class_name DestructionManager
extends Node3D

signal destruction_changed(destroyed: int, total: int, last_label: String)
signal camera_shake_requested(intensity: float, duration: float)

const MAX_DEBRIS_BODIES := 140
const DEBRIS_LAYER := 2
const DEBRIS_MASK := 3 # Terrain/Vehicles (1) + Debris (2)
const DEFAULT_DEBRIS_LIFETIME := 28.0

const IMPACT_STREAMS: Array[AudioStream] = [
	preload("res://vehicles/impact_1.wav"),
	preload("res://vehicles/impact_2.wav"),
	preload("res://vehicles/impact_3.wav"),
	preload("res://vehicles/impact_4.wav"),
]
const SMOKE_TEXTURE: Texture2D = preload("res://vehicles/particle_smoke.png")

var destructibles: Array[DestructibleBase] = []
var destroyed_count: int = 0
var _world_generation: int = 0

var _debris_container: Node3D
var _vfx_container: Node3D
var _audio_container: Node3D
var _active_debris: Array[RigidBody3D] = []
var _rng := RandomNumberGenerator.new()

# Cached shared materials for VFX & common debris.
var _dust_material: StandardMaterial3D
var _fire_material: StandardMaterial3D
var _spark_material: StandardMaterial3D
var _leaf_material: StandardMaterial3D
var _wood_material: StandardMaterial3D
var _wood_dark_material: StandardMaterial3D
var _stump_material: StandardMaterial3D
var _rubble_material: StandardMaterial3D
var _metal_material: StandardMaterial3D
var _metal_dark_material: StandardMaterial3D


func _ready() -> void:
	_rng.randomize()

	_debris_container = Node3D.new()
	_debris_container.name = "DebrisContainer"
	add_child(_debris_container)

	_vfx_container = Node3D.new()
	_vfx_container.name = "VFXContainer"
	add_child(_vfx_container)

	_audio_container = Node3D.new()
	_audio_container.name = "AudioContainer"
	add_child(_audio_container)

	_init_shared_materials()


func _init_shared_materials() -> void:
	_dust_material = StandardMaterial3D.new()
	_dust_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_dust_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_dust_material.vertex_color_use_as_albedo = true
	_dust_material.albedo_color = Color(0.84, 0.78, 0.68, 0.72)
	_dust_material.albedo_texture = SMOKE_TEXTURE
	_dust_material.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	_dust_material.billboard_keep_scale = true
	_dust_material.proximity_fade_enabled = true
	_dust_material.proximity_fade_distance = 0.5

	_fire_material = StandardMaterial3D.new()
	_fire_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_fire_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_fire_material.vertex_color_use_as_albedo = true
	_fire_material.albedo_color = Color(1.0, 0.62, 0.18, 0.92)
	_fire_material.albedo_texture = SMOKE_TEXTURE
	_fire_material.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	_fire_material.billboard_keep_scale = true

	_spark_material = StandardMaterial3D.new()
	_spark_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_spark_material.vertex_color_use_as_albedo = true
	_spark_material.albedo_color = Color(1.0, 0.88, 0.35, 1.0)
	_spark_material.emission_enabled = true
	_spark_material.emission = Color(1.0, 0.72, 0.2)
	_spark_material.emission_energy_multiplier = 3.0

	_leaf_material = StandardMaterial3D.new()
	_leaf_material.albedo_color = Color(0.24, 0.56, 0.18, 1.0)
	_leaf_material.roughness = 0.9
	_leaf_material.cull_mode = BaseMaterial3D.CULL_DISABLED

	_wood_material = StandardMaterial3D.new()
	_wood_material.albedo_color = Color(0.62, 0.42, 0.22, 1.0)
	_wood_material.roughness = 0.88

	_wood_dark_material = StandardMaterial3D.new()
	_wood_dark_material.albedo_color = Color(0.42, 0.27, 0.14, 1.0)
	_wood_dark_material.roughness = 0.9

	_stump_material = StandardMaterial3D.new()
	_stump_material.albedo_color = Color(0.38, 0.25, 0.14, 1.0)
	_stump_material.roughness = 0.95

	_rubble_material = StandardMaterial3D.new()
	_rubble_material.albedo_color = Color(0.48, 0.44, 0.38, 1.0)
	_rubble_material.roughness = 0.95

	_metal_material = StandardMaterial3D.new()
	_metal_material.albedo_color = Color(0.28, 0.3, 0.34, 1.0)
	_metal_material.metallic = 0.7
	_metal_material.roughness = 0.45

	_metal_dark_material = StandardMaterial3D.new()
	_metal_dark_material.albedo_color = Color(0.16, 0.16, 0.18, 1.0)
	_metal_dark_material.metallic = 0.6
	_metal_dark_material.roughness = 0.55


func register_destructible(item: DestructibleBase) -> void:
	if not destructibles.has(item):
		destructibles.append(item)
		item.manager = self


func notify_initialized() -> void:
	destruction_changed.emit(destroyed_count, destructibles.size(), "")


func notify_destroyed(item: DestructibleBase, label: String) -> void:
	if not destructibles.has(item):
		return
	destroyed_count += 1
	destruction_changed.emit(destroyed_count, destructibles.size(), label)


func request_camera_shake(intensity: float, duration: float = 0.28) -> void:
	if intensity > 0.0:
		camera_shake_requested.emit(intensity, duration)


func get_wood_material(dark: bool = false) -> StandardMaterial3D:
	return _wood_dark_material if dark else _wood_material


func get_stump_material() -> StandardMaterial3D:
	return _stump_material


func get_rubble_material() -> StandardMaterial3D:
	return _rubble_material


func get_metal_material(dark: bool = false) -> StandardMaterial3D:
	return _metal_dark_material if dark else _metal_material


func spawn_box_debris(
		world_pos: Vector3,
		size: Vector3,
		material: Material,
		linear_vel: Vector3,
		angular_vel: Vector3,
		mass: float = 1.5,
		lifetime: float = DEFAULT_DEBRIS_LIFETIME,
		basis_override: Basis = Basis.IDENTITY
) -> RigidBody3D:
	var body := RigidBody3D.new()
	body.mass = mass
	body.collision_layer = DEBRIS_LAYER
	body.collision_mask = DEBRIS_MASK
	body.angular_damp = 0.4
	body.linear_damp = 0.15

	var mesh_instance := MeshInstance3D.new()
	var box_mesh := BoxMesh.new()
	box_mesh.size = size
	mesh_instance.mesh = box_mesh
	if material:
		mesh_instance.material_override = material
	body.add_child(mesh_instance)

	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	col.shape = shape
	body.add_child(col)

	_register_debris_body(body, Transform3D(basis_override, world_pos), linear_vel, angular_vel, lifetime)
	return body


func register_custom_debris(
		body: RigidBody3D,
		world_transform: Transform3D,
		linear_vel: Vector3,
		angular_vel: Vector3,
		lifetime: float = DEFAULT_DEBRIS_LIFETIME
) -> void:
	body.collision_layer = DEBRIS_LAYER
	body.collision_mask = DEBRIS_MASK
	_register_debris_body(body, world_transform, linear_vel, angular_vel, lifetime)


func _register_debris_body(
		body: RigidBody3D,
		world_transform: Transform3D,
		linear_vel: Vector3,
		angular_vel: Vector3,
		lifetime: float
) -> void:
	_debris_container.add_child(body)
	body.global_transform = world_transform
	body.linear_velocity = linear_vel
	body.angular_velocity = angular_vel
	body.reset_physics_interpolation()

	_active_debris.append(body)
	_enforce_debris_cap()

	if lifetime > 0.0:
		var timer := get_tree().create_timer(lifetime)
		timer.timeout.connect(_fade_and_free_debris.bind(weakref(body)))


func _enforce_debris_cap() -> void:
	# Prune freed entries first.
	var i := 0
	while i < _active_debris.size():
		if not is_instance_valid(_active_debris[i]):
			_active_debris.remove_at(i)
		else:
			i += 1

	while _active_debris.size() > MAX_DEBRIS_BODIES:
		var oldest: RigidBody3D = _active_debris.pop_front()
		if is_instance_valid(oldest):
			oldest.queue_free()


func _fade_and_free_debris(body_ref: WeakRef) -> void:
	var body := body_ref.get_ref() as RigidBody3D
	if not is_instance_valid(body) or not body.is_inside_tree():
		return
	var tween := body.create_tween()
	tween.tween_property(body, ^"scale", Vector3.ONE * 0.05, 0.5).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.finished.connect(body.queue_free)


func spawn_dust_burst(world_pos: Vector3, radius: float = 1.5, amount: int = 24, tint: Color = Color(0.84, 0.78, 0.68, 0.75)) -> void:
	var particles := CPUParticles3D.new()
	particles.one_shot = true
	particles.explosiveness = 0.85
	particles.amount = amount
	particles.lifetime = _rng.randf_range(1.1, 1.8)
	particles.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	particles.emission_sphere_radius = radius
	particles.direction = Vector3.UP
	particles.spread = 85.0
	particles.gravity = Vector3(0.0, 0.4, 0.0)
	particles.initial_velocity_min = 1.2
	particles.initial_velocity_max = 3.8 + radius * 0.8
	particles.damping_min = 1.8
	particles.damping_max = 2.8
	particles.angle_max = 360.0
	particles.scale_amount_min = 0.8 + radius * 0.45
	particles.scale_amount_max = 1.8 + radius * 0.75

	var quad := QuadMesh.new()
	quad.size = Vector2(1.4, 1.4)
	quad.material = _dust_material
	particles.mesh = quad

	var grad := Gradient.new()
	grad.set_color(0, tint)
	grad.set_color(1, Color(tint.r, tint.g, tint.b, 0.0))
	particles.color_ramp = grad

	_spawn_one_shot_particles(particles, world_pos)


func spawn_spark_burst(world_pos: Vector3, amount: int = 22) -> void:
	var particles := CPUParticles3D.new()
	particles.one_shot = true
	particles.explosiveness = 0.95
	particles.amount = amount
	particles.lifetime = 0.65
	particles.direction = Vector3.UP
	particles.spread = 110.0
	particles.gravity = Vector3(0.0, -14.0, 0.0)
	particles.initial_velocity_min = 3.5
	particles.initial_velocity_max = 9.0
	particles.scale_amount_min = 0.5
	particles.scale_amount_max = 1.2

	var box := BoxMesh.new()
	box.size = Vector3(0.08, 0.08, 0.22)
	box.material = _spark_material
	particles.mesh = box

	var grad := Gradient.new()
	grad.set_color(0, Color(1.0, 0.95, 0.5, 1.0))
	grad.set_color(1, Color(1.0, 0.35, 0.05, 0.0))
	particles.color_ramp = grad

	_spawn_one_shot_particles(particles, world_pos)


func spawn_leaf_burst(world_pos: Vector3, amount: int = 36) -> void:
	var particles := CPUParticles3D.new()
	particles.one_shot = true
	particles.explosiveness = 0.85
	particles.amount = amount
	particles.lifetime = 2.0
	particles.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	particles.emission_sphere_radius = 1.4
	particles.direction = Vector3.UP
	particles.spread = 120.0
	particles.gravity = Vector3(0.0, -4.5, 0.0)
	particles.initial_velocity_min = 2.0
	particles.initial_velocity_max = 6.5
	particles.angular_velocity_min = -180.0
	particles.angular_velocity_max = 180.0
	particles.damping_min = 0.8
	particles.damping_max = 1.6

	var quad := QuadMesh.new()
	quad.size = Vector2(0.32, 0.22)
	quad.material = _leaf_material
	particles.mesh = quad

	var grad := Gradient.new()
	grad.set_color(0, Color(0.32, 0.68, 0.22, 1.0))
	grad.set_color(1, Color(0.2, 0.45, 0.14, 0.0))
	particles.color_ramp = grad

	_spawn_one_shot_particles(particles, world_pos)


func spawn_explosion_vfx(world_pos: Vector3) -> void:
	# Bright fireball burst
	var fire := CPUParticles3D.new()
	fire.one_shot = true
	fire.explosiveness = 0.95
	fire.amount = 26
	fire.lifetime = 0.65
	fire.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	fire.emission_sphere_radius = 0.8
	fire.direction = Vector3.UP
	fire.spread = 140.0
	fire.gravity = Vector3(0.0, 2.5, 0.0)
	fire.initial_velocity_min = 2.5
	fire.initial_velocity_max = 7.5
	fire.damping_min = 3.0
	fire.damping_max = 5.0
	fire.scale_amount_min = 1.2
	fire.scale_amount_max = 2.6

	var quad := QuadMesh.new()
	quad.size = Vector2(1.4, 1.4)
	quad.material = _fire_material
	fire.mesh = quad

	var fire_grad := Gradient.new()
	fire_grad.set_color(0, Color(1.0, 0.9, 0.35, 0.95))
	fire_grad.set_color(1, Color(0.95, 0.2, 0.05, 0.0))
	fire.color_ramp = fire_grad
	_spawn_one_shot_particles(fire, world_pos)

	# Dark billowing smoke & sparks
	spawn_dust_burst(world_pos + Vector3(0.0, 0.6, 0.0), 1.4, 22, Color(0.24, 0.22, 0.2, 0.8))
	spawn_spark_burst(world_pos + Vector3(0.0, 0.4, 0.0), 28)

	# Brief explosion flash light
	var flash := OmniLight3D.new()
	flash.light_color = Color(1.0, 0.62, 0.2)
	flash.light_energy = 7.0
	flash.omni_range = 16.0
	_vfx_container.add_child(flash)
	flash.global_position = world_pos + Vector3(0.0, 0.8, 0.0)
	var tween := flash.create_tween()
	tween.tween_property(flash, ^"light_energy", 0.0, 0.35).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	tween.finished.connect(flash.queue_free)


func _spawn_one_shot_particles(particles: CPUParticles3D, world_pos: Vector3) -> void:
	_vfx_container.add_child(particles)
	particles.global_position = world_pos
	particles.emitting = true
	var cleanup := get_tree().create_timer(particles.lifetime + 0.35)
	cleanup.timeout.connect(particles.queue_free)


func play_destruction_sound(world_pos: Vector3, preset: StringName = &"medium", volume_db: float = -2.0) -> void:
	var pitch_min := 0.85
	var pitch_max := 1.15
	var double_layer := false

	match preset:
		&"house":
			pitch_min = 0.42
			pitch_max = 0.58
			double_layer = true
		&"explosion":
			pitch_min = 0.36
			pitch_max = 0.5
			double_layer = true
		&"tree":
			pitch_min = 0.68
			pitch_max = 0.88
		&"lamp":
			pitch_min = 1.35
			pitch_max = 1.7
		&"wood":
			pitch_min = 0.92
			pitch_max = 1.25
		&"cone":
			pitch_min = 1.5
			pitch_max = 1.9

	_play_single_sound(world_pos, _rng.randf_range(pitch_min, pitch_max), volume_db)
	if double_layer:
		var gen := _world_generation
		var delay_timer := get_tree().create_timer(0.08)
		delay_timer.timeout.connect(func() -> void:
			if is_inside_tree() and gen == _world_generation:
				_play_single_sound(world_pos, _rng.randf_range(pitch_min * 0.8, pitch_max * 0.9), volume_db + 2.0)
		)


func _play_single_sound(world_pos: Vector3, pitch: float, volume_db: float) -> void:
	var player := AudioStreamPlayer3D.new()
	player.stream = IMPACT_STREAMS[_rng.randi() % IMPACT_STREAMS.size()]
	player.pitch_scale = pitch
	player.volume_db = volume_db
	player.unit_size = 14.0
	player.max_distance = 120.0
	player.bus = &"Vehicle"
	_audio_container.add_child(player)
	player.global_position = world_pos
	player.finished.connect(player.queue_free)
	player.play()


func trigger_explosion(origin: Vector3, radius: float = 9.0, impulse_strength: float = 18.0, damage: float = 85.0, source: DestructibleBase = null) -> void:
	spawn_explosion_vfx(origin)
	play_destruction_sound(origin, &"explosion", 3.0)
	request_camera_shake(0.55, 0.4)

	# Launch nearby dynamic bodies (vehicles and debris).
	var world := get_world_3d()
	if world and world.direct_space_state:
		var query := PhysicsShapeQueryParameters3D.new()
		var sphere := SphereShape3D.new()
		sphere.radius = radius
		query.shape = sphere
		query.transform = Transform3D(Basis.IDENTITY, origin)
		query.collision_mask = DEBRIS_MASK
		var results := world.direct_space_state.intersect_shape(query, 48)
		var pushed_ids: Dictionary = {}
		for hit: Dictionary in results:
			var collider: Object = hit.get("collider")
			if collider is RigidBody3D:
				var rb := collider as RigidBody3D
				var id := rb.get_instance_id()
				if pushed_ids.has(id) or rb.freeze:
					continue
				pushed_ids[id] = true
				var offset := rb.global_position - origin
				var dist := maxf(offset.length(), 0.5)
				var falloff := clampf(1.0 - dist / radius, 0.15, 1.0)
				var dir := (offset.normalized() + Vector3(0.0, 0.55, 0.0)).normalized()
				var mass_scale := clampf(rb.mass, 1.0, 45.0)
				rb.apply_central_impulse(dir * impulse_strength * falloff * minf(mass_scale, 18.0))

	# Damage/chain-react nearby destructibles with a slight stagger for chain-reaction flair.
	var gen := _world_generation
	for item: DestructibleBase in destructibles:
		if not is_instance_valid(item) or item == source or item.is_destroyed:
			continue
		var target_pos := item.get_target_center()
		var offset := target_pos - origin
		var dist := offset.length()
		if dist <= radius:
			var falloff := clampf(1.0 - dist / radius, 0.25, 1.0)
			var blast_dir := offset.normalized() if dist > 0.01 else Vector3.UP
			var blast_damage := damage * falloff
			var blast_speed := 14.0 * falloff
			var delay := clampf(dist * 0.025, 0.02, 0.22)
			var t := get_tree().create_timer(delay)
			t.timeout.connect(_apply_delayed_blast.bind(gen, weakref(item), blast_damage, blast_dir, blast_speed, target_pos))


func _apply_delayed_blast(gen: int, item_ref: WeakRef, blast_damage: float, blast_dir: Vector3, blast_speed: float, target_pos: Vector3) -> void:
	if gen != _world_generation:
		return
	var item := item_ref.get_ref() as DestructibleBase
	if is_instance_valid(item) and not item.is_destroyed:
		item.apply_damage(blast_damage, blast_dir, blast_speed, target_pos, null)


func rebuild_world() -> void:
	_world_generation += 1

	for child: Node in _debris_container.get_children():
		_debris_container.remove_child(child)
		child.queue_free()
	_active_debris.clear()

	for child: Node in _vfx_container.get_children():
		_vfx_container.remove_child(child)
		child.queue_free()

	destroyed_count = 0
	for item: DestructibleBase in destructibles:
		if is_instance_valid(item):
			item.reset_destructible()

	destruction_changed.emit(destroyed_count, destructibles.size(), "Town rebuilt!")
