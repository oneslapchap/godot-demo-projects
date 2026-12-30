extends RigidBody3D

@export var knock_speed := 3.5
@export var impulse_scale := 0.45

var knocked := false


func _ready() -> void:
	freeze = true
	freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
	can_sleep = true
	continuous_cd = true


func arm() -> void:
	if get_node_or_null("HitArea"):
		return
	_add_hit_area()


func _add_hit_area() -> void:
	var area := Area3D.new()
	area.name = "HitArea"
	area.monitoring = true
	area.monitorable = false
	for child: Node in get_children():
		if child is CollisionShape3D:
			var source := child as CollisionShape3D
			var copy := CollisionShape3D.new()
			copy.shape = _enlarge_shape(source.shape)
			copy.transform = source.transform
			area.add_child(copy)
	add_child(area)
	area.body_entered.connect(_on_body_entered)


func _on_body_entered(body: Node3D) -> void:
	if knocked or body.is_in_group(&"debris"):
		return
	if body is RigidBody3D:
		var rigid := body as RigidBody3D
		var speed := _impact_speed(rigid)
		if speed < knock_speed:
			return
		var impact_velocity := rigid.linear_velocity
		if impact_velocity.length() < speed * 0.5:
			var dir: Vector3 = global_position - rigid.global_position
			dir.y = 0.0
			if dir.length() < 0.05:
				dir = -rigid.global_transform.basis.z
			impact_velocity = dir.normalized() * speed
		knock_over(impact_velocity, rigid.global_position)


func _enlarge_shape(shape: Shape3D) -> Shape3D:
	var enlarged: Shape3D = shape.duplicate()
	if enlarged is CapsuleShape3D:
		var capsule := enlarged as CapsuleShape3D
		capsule.radius *= 2.0
		capsule.height *= 1.15
	elif enlarged is BoxShape3D:
		var box := enlarged as BoxShape3D
		box.size *= Vector3(1.35, 1.15, 1.8)
	elif enlarged is CylinderShape3D:
		var cylinder := enlarged as CylinderShape3D
		cylinder.radius *= 1.6
		cylinder.height *= 1.15
	elif enlarged is SphereShape3D:
		var sphere := enlarged as SphereShape3D
		sphere.radius *= 1.6
	return enlarged


func _impact_speed(rigid: RigidBody3D) -> float:
	var speed := rigid.linear_velocity.length()
	var previous: Variant = rigid.get(&"previous_speed")
	if previous != null:
		speed = maxf(speed, float(previous))
	return speed


func knock_over(impact_velocity: Vector3, impact_point: Vector3) -> void:
	if knocked:
		return
	knocked = true
	freeze = false

	var away: Vector3 = global_position - impact_point
	away.y = 0.0
	if away.length() < 0.05:
		away = impact_velocity
	away = away.normalized()

	var impulse: Vector3 = impact_velocity * mass * impulse_scale * 0.18 + away * mass * 0.7 + Vector3.UP * mass * 0.15
	apply_impulse(impulse, Vector3(0.0, 0.8, 0.0))
	apply_torque_impulse(away.cross(Vector3.UP) * mass * 0.35)
