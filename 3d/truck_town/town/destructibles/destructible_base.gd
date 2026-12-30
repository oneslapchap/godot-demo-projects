class_name DestructibleBase
extends Node3D

@export var display_name: String = "Object"
@export var destroyed_verb: String = "smashed!"
@export var max_health: float = 30.0
@export var min_impact_speed: float = 2.5
@export var damage_per_speed: float = 4.5
@export var vehicle_slowdown_factor: float = 0.05
@export var shake_intensity: float = 0.16
@export var impact_cooldown: float = 0.35

var current_health: float = 30.0
var is_destroyed: bool = false
var manager: DestructionManager

var _body_cooldowns: Dictionary = {}
var _impact_area: Area3D
var _reset_grace_until: float = 0.0


func _ready() -> void:
	current_health = max_health


func setup_impact_area(shape: Shape3D, local_offset: Vector3 = Vector3.ZERO) -> Area3D:
	if is_instance_valid(_impact_area):
		_impact_area.queue_free()

	_impact_area = Area3D.new()
	_impact_area.name = "ImpactSensor"
	# Layer 0 so vehicle wheel raycasts never hit this sensor; detect layer 1 (vehicles) & 2 (heavy debris).
	_impact_area.collision_layer = 0
	_impact_area.collision_mask = 3
	_impact_area.monitorable = false
	_impact_area.monitoring = true

	var col := CollisionShape3D.new()
	col.shape = shape
	col.position = local_offset
	_impact_area.add_child(col)
	add_child(_impact_area)

	_impact_area.body_entered.connect(_on_impact_body_entered)
	return _impact_area


func set_impact_monitoring(enabled: bool) -> void:
	if is_instance_valid(_impact_area):
		_impact_area.set_deferred(&"monitoring", enabled)


func get_target_center() -> Vector3:
	return global_position


func _on_impact_body_entered(body: Node3D) -> void:
	if is_destroyed:
		return
	var now := Time.get_ticks_msec() * 0.001
	if now < _reset_grace_until:
		return
	if not (body is RigidBody3D):
		return

	var rb := body as RigidBody3D
	if rb.freeze:
		return

	# Check cooldown per body to avoid multi-hit spam on a single collision.
	var body_id := rb.get_instance_id()
	if _body_cooldowns.has(body_id) and now - float(_body_cooldowns[body_id]) < impact_cooldown:
		return

	var velocity := rb.linear_velocity
	var speed := velocity.length()
	if speed < min_impact_speed:
		return

	# Make sure the hitter is moving toward (or side-swiping into) this destructible, not pulling away.
	var to_target := get_target_center() - rb.global_position
	var to_target_flat := Vector3(to_target.x, 0.0, to_target.z)
	var vel_flat := Vector3(velocity.x, 0.0, velocity.z)
	var impact_dir := velocity.normalized()

	var effective_speed := speed
	if to_target_flat.length_squared() > 0.01 and vel_flat.length_squared() > 0.01:
		var closing := vel_flat.dot(to_target_flat.normalized())
		if closing < -0.5:
			return
		# Blend closing velocity and raw speed so drifting/trailer tail-whips still smash cleanly.
		effective_speed = maxf(closing, speed * 0.65)
		if effective_speed < min_impact_speed:
			return

	# Ignore tiny lightweight debris fragments unless they are heavy and moving fast.
	var is_vehicle := rb is VehicleBody3D
	if not is_vehicle and rb.mass < 3.0 and effective_speed < min_impact_speed * 2.2:
		return

	_body_cooldowns[body_id] = now

	var mass_factor := clampf(rb.mass / 40.0, 0.45, 2.2) if is_vehicle else clampf(rb.mass / 12.0, 0.25, 1.5)
	var turbo_bonus := 1.0
	if is_vehicle and rb.get(&"turbo_active") == true:
		turbo_bonus = 1.65

	var damage := effective_speed * damage_per_speed * mass_factor * turbo_bonus
	var impact_point := rb.global_position.lerp(get_target_center(), 0.5)
	apply_damage(damage, impact_dir, effective_speed, impact_point, rb)


func apply_damage(amount: float, impulse_dir: Vector3, impact_speed: float, impact_point: Vector3, hitter: RigidBody3D = null) -> void:
	if is_destroyed or amount <= 0.0:
		return

	current_health -= amount
	if current_health <= 0.0:
		is_destroyed = true
		set_impact_monitoring(false)
		if hitter and hitter is VehicleBody3D and vehicle_slowdown_factor > 0.0:
			# Apply realistic impact slowdown while still letting the vehicle plow through.
			var slowdown := clampf(1.0 - vehicle_slowdown_factor, 0.35, 0.98)
			hitter.linear_velocity *= slowdown
		_on_destroyed(impulse_dir, impact_speed, impact_point, hitter)
		if manager:
			manager.request_camera_shake(shake_intensity, 0.26)
			manager.notify_destroyed(self, "%s %s" % [display_name, destroyed_verb])
	else:
		_on_damaged(amount, impulse_dir, impact_speed, impact_point, hitter)
		if manager:
			manager.request_camera_shake(shake_intensity * 0.55, 0.18)


func reset_destructible() -> void:
	is_destroyed = false
	current_health = max_health
	_body_cooldowns.clear()
	_reset_grace_until = Time.get_ticks_msec() * 0.001 + 0.35
	set_impact_monitoring(true)
	_on_reset()


func _on_damaged(_amount: float, _impulse_dir: Vector3, _impact_speed: float, _impact_point: Vector3, _hitter: RigidBody3D) -> void:
	pass


func _on_destroyed(_impulse_dir: Vector3, _impact_speed: float, _impact_point: Vector3, _hitter: RigidBody3D) -> void:
	pass


func _on_reset() -> void:
	pass
