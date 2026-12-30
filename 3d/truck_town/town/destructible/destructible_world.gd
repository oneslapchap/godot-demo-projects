extends Node3D

const DestructibleHouse := preload("res://town/destructible/destructible_house.gd")
const KnockableBody := preload("res://town/destructible/knockable_body.gd")
const BreakableProp := preload("res://town/destructible/breakable_prop.gd")

var debris_root: Node3D
var knockable_root: Node3D
var _impact_sound: AudioStream


func setup(town: Node3D) -> void:
	name = "DestructibleWorld"
	_impact_sound = load("res://vehicles/impact_1.wav")
	debris_root = Node3D.new()
	debris_root.name = "Debris"
	add_child(debris_root)
	knockable_root = Node3D.new()
	knockable_root.name = "Knockables"
	add_child(knockable_root)

	_setup_houses(town)
	_setup_trees(town)
	_setup_lamps(town)
	call_deferred(&"_spawn_props", town)


func _setup_houses(town: Node3D) -> void:
	var houses: Node = town.get_node("TownModel/Houses")
	for house: Node in houses.get_children():
		if house is StaticBody3D:
			var helper := Node.new()
			helper.name = "DestructibleHouse"
			helper.set_script(DestructibleHouse)
			house.add_child(helper)
			helper.setup(house, debris_root, _impact_sound)


func _setup_trees(town: Node3D) -> void:
	var trees: Node = town.get_node("TownModel/Trees")
	for tree: Node in trees.get_children():
		if tree is Node3D:
			_convert_knockable(tree as Node3D, tree.get_node_or_null("StaticBody3D"), 90.0, 4.0, 0.4)


func _setup_lamps(town: Node3D) -> void:
	var lamps: Node = town.get_node("Lamps")
	for lamp: Node in lamps.get_children():
		if lamp is Node3D:
			_convert_knockable(lamp as Node3D, lamp.get_node_or_null("StaticBody3D"), 35.0, 3.0, 0.55)


func _convert_knockable(root: Node3D, static_body: Node, mass: float, knock_speed: float, impulse_scale: float) -> void:
	if static_body == null or not (static_body is StaticBody3D):
		return

	var source := static_body as StaticBody3D
	var source_shape: CollisionShape3D = null
	for child: Node in source.get_children():
		if child is CollisionShape3D:
			source_shape = child
			break
	if source_shape == null or source_shape.shape == null:
		return

	var body := RigidBody3D.new()
	body.set_script(KnockableBody)
	body.name = "KnockableBody"
	body.mass = mass
	body.knock_speed = knock_speed
	body.impulse_scale = impulse_scale
	knockable_root.add_child(body)
	body.global_transform = Transform3D(Basis.IDENTITY, source.global_position)

	var baked := CollisionShape3D.new()
	baked.shape = _bake_shape(source_shape)
	body.add_child(baked)
	baked.global_transform = Transform3D(source_shape.global_transform.basis.orthonormalized(), source_shape.global_position)

	var movers: Array[Node] = []
	for child: Node in root.get_children():
		if child != source:
			movers.append(child)
	for mover: Node in movers:
		_reparent_keep_global(mover, body)

	source.queue_free()
	body.arm()


func _bake_shape(source_shape: CollisionShape3D) -> Shape3D:
	var shape: Shape3D = source_shape.shape.duplicate()
	var scale: Vector3 = source_shape.global_transform.basis.get_scale()
	if shape is CapsuleShape3D:
		var capsule := shape as CapsuleShape3D
		capsule.radius *= (scale.x + scale.z) * 0.5
		capsule.height *= scale.y
	elif shape is BoxShape3D:
		var box := shape as BoxShape3D
		box.size *= scale
	elif shape is SphereShape3D:
		var sphere := shape as SphereShape3D
		sphere.radius *= (scale.x + scale.y + scale.z) / 3.0
	elif shape is CylinderShape3D:
		var cylinder := shape as CylinderShape3D
		cylinder.radius *= (scale.x + scale.z) * 0.5
		cylinder.height *= scale.y
	return shape


func _reparent_keep_global(node: Node, new_parent: Node) -> void:
	if not (node is Node3D):
		return
	var node_3d := node as Node3D
	var gt := node_3d.global_transform
	node_3d.get_parent().remove_child(node_3d)
	new_parent.add_child(node_3d)
	node_3d.global_transform = gt


func _spawn_props(town: Node3D) -> void:
	await get_tree().physics_frame
	await get_tree().physics_frame

	var crate_spots: Array[Vector3] = [
		Vector3(37.6, 20.0, 11.1),
		Vector3(38.5, 20.0, 11.1),
		Vector3(38.05, 20.0, 12.0),
		Vector3(38.05, 21.0, 11.55),
		Vector3(22.0, 20.0, 14.0),
		Vector3(-8.0, 20.0, 12.5),
		Vector3(-30.0, 20.0, 6.0),
		Vector3(8.0, 20.0, -4.0),
	]
	for i: int in crate_spots.size():
		_spawn_crate(town, crate_spots[i], i == 3)

	var barrel_spots: Array[Vector3] = [
		Vector3(33.5, 20.0, 18.5),
		Vector3(32.6, 20.0, 18.8),
		Vector3(-18.5, 20.0, 10.0),
		Vector3(28.0, 20.0, 4.0),
		Vector3(-40.0, 20.0, -6.0),
	]
	for spot: Vector3 in barrel_spots:
		_spawn_barrel(town, spot)

	var cone_spots: Array[Vector3] = [
		Vector3(30.0, 20.0, 14.3),
		Vector3(30.0, 20.0, 16.0),
		Vector3(24.0, 20.0, 14.0),
		Vector3(12.0, 20.0, 6.5),
		Vector3(0.0, 20.0, 14.0),
	]
	for spot: Vector3 in cone_spots:
		_spawn_cone(town, spot)

	_spawn_fence(town, Vector3(25.0, 20.0, 18.8), 0.0)
	_spawn_fence(town, Vector3(-6.5, 20.0, 16.5), PI * 0.5)


func _ground_position(town: Node3D, xz: Vector3) -> Vector3:
	var space := town.get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(Vector3(xz.x, 40.0, xz.z), Vector3(xz.x, -8.0, xz.z))
	query.collide_with_areas = false
	var exclude: Array[RID] = []
	for _i: int in 12:
		query.exclude = exclude
		var hit: Dictionary = space.intersect_ray(query)
		if hit.is_empty():
			break
		var collider: Object = hit.collider
		if collider is StaticBody3D and (collider as StaticBody3D).name == "Terrain":
			return hit.position
		exclude.append(hit.rid)
	return Vector3(xz.x, 8.0, xz.z)


func _spawn_crate(town: Node3D, xz: Vector3, stacked: bool) -> void:
	var ground := _ground_position(town, xz)
	var size := Vector3(0.85, 0.85, 0.85)
	var body := RigidBody3D.new()
	body.set_script(BreakableProp)
	body.mass = 8.0
	body.break_speed = 5.5
	body.shard_count = 5
	body.shard_color = Color(0.62, 0.42, 0.22)
	_add_box_visual(body, size, body.shard_color)
	debris_root.add_child(body)
	var y_offset := 0.43 + (0.88 if stacked else 0.0)
	body.global_position = ground + Vector3.UP * y_offset
	body.setup(debris_root)


func _spawn_barrel(town: Node3D, xz: Vector3) -> void:
	var ground := _ground_position(town, xz)
	var body := RigidBody3D.new()
	body.set_script(BreakableProp)
	body.mass = 10.0
	body.break_speed = 6.0
	body.shard_count = 4
	body.shard_color = Color(0.18, 0.32, 0.55)

	var mesh_instance := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.38
	mesh.bottom_radius = 0.38
	mesh.height = 0.95
	var material := StandardMaterial3D.new()
	material.albedo_color = body.shard_color
	material.roughness = 0.55
	mesh.material = material
	mesh_instance.mesh = mesh
	body.add_child(mesh_instance)

	var collision := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = 0.38
	shape.height = 0.95
	collision.shape = shape
	body.add_child(collision)

	debris_root.add_child(body)
	body.global_position = ground + Vector3.UP * 0.48
	body.setup(debris_root)


func _spawn_cone(town: Node3D, xz: Vector3) -> void:
	var ground := _ground_position(town, xz)
	var body := RigidBody3D.new()
	body.mass = 2.0
	body.can_sleep = true

	var mesh_instance := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.04
	mesh.bottom_radius = 0.22
	mesh.height = 0.7
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.95, 0.4, 0.08)
	mesh.material = material
	mesh_instance.mesh = mesh
	body.add_child(mesh_instance)

	var collision := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = 0.2
	shape.height = 0.7
	collision.shape = shape
	body.add_child(collision)

	debris_root.add_child(body)
	body.global_position = ground + Vector3.UP * 0.36


func _spawn_fence(town: Node3D, xz: Vector3, yaw: float) -> void:
	var ground := _ground_position(town, xz)
	for i: int in 4:
		var body := RigidBody3D.new()
		body.set_script(KnockableBody)
		body.mass = 12.0
		body.knock_speed = 2.5
		body.impulse_scale = 0.6
		var size := Vector3(1.4, 1.1, 0.12)
		_add_box_visual(body, size, Color(0.5, 0.34, 0.18))
		knockable_root.add_child(body)
		var offset := Vector3(cos(yaw), 0.0, sin(yaw)) * (float(i) * 1.45)
		body.global_transform = Transform3D(Basis(Vector3.UP, yaw), ground + offset + Vector3.UP * 0.55)
		body.arm()


func _add_box_visual(body: RigidBody3D, size: Vector3, color: Color) -> void:
	var mesh_instance := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.8
	mesh.material = material
	mesh_instance.mesh = mesh
	body.add_child(mesh_instance)

	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collision.shape = shape
	body.add_child(collision)
