extends RigidBody3D

@export var break_speed := 6.0
@export var shard_count := 4
@export var shard_color := Color(0.55, 0.38, 0.2)

var broken := false
var _debris_root: Node3D


func setup(debris_root: Node3D) -> void:
	_debris_root = debris_root
	can_sleep = true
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
	if broken or body.is_in_group(&"debris"):
		return
	if body is RigidBody3D:
		var rigid := body as RigidBody3D
		if _impact_speed(rigid) >= break_speed:
			shatter(rigid.linear_velocity)


func _enlarge_shape(shape: Shape3D) -> Shape3D:
	var enlarged: Shape3D = shape.duplicate()
	if enlarged is BoxShape3D:
		var box := enlarged as BoxShape3D
		box.size *= 1.35
	elif enlarged is CylinderShape3D:
		var cylinder := enlarged as CylinderShape3D
		cylinder.radius *= 1.4
		cylinder.height *= 1.15
	return enlarged


func _impact_speed(rigid: RigidBody3D) -> float:
	var speed := rigid.linear_velocity.length()
	var previous: Variant = rigid.get(&"previous_speed")
	if previous != null:
		speed = maxf(speed, float(previous))
	return speed


func shatter(impact_velocity: Vector3) -> void:
	if broken:
		return
	broken = true

	var origin := global_position
	var parent_root := _debris_root if _debris_root else get_parent()
	var material := StandardMaterial3D.new()
	material.albedo_color = shard_color
	material.roughness = 0.85

	for _i: int in shard_count:
		var shard := RigidBody3D.new()
		shard.add_to_group(&"debris")
		shard.mass = maxf(mass / float(shard_count), 1.5)
		var size := Vector3(randf_range(0.25, 0.55), randf_range(0.2, 0.45), randf_range(0.25, 0.55))

		var mesh_instance := MeshInstance3D.new()
		var box_mesh := BoxMesh.new()
		box_mesh.size = size
		box_mesh.material = material
		mesh_instance.mesh = box_mesh
		shard.add_child(mesh_instance)

		var collision := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = size
		collision.shape = box
		shard.add_child(collision)

		parent_root.add_child(shard)
		shard.global_position = origin + Vector3(randf_range(-0.3, 0.3), randf_range(0.1, 0.5), randf_range(-0.3, 0.3))
		var burst: Vector3 = impact_velocity * 0.35 + Vector3(randf_range(-3.0, 3.0), randf_range(2.0, 5.0), randf_range(-3.0, 3.0))
		shard.apply_central_impulse(burst * shard.mass)

	queue_free()
