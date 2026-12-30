extends Node3D

# Keep layer 1 for normal collisions. Only the vehicle probes query this extra bit.
const BREAKABLE := 1 << 2
const LAMP_SPEED := 4.0
const TREE_SPEED := 6.0
const HOUSE_SPEED := 10.0

var buildings: Node3D
var thresholds: Dictionary[StaticBody3D, float] = {}
var probes: Array[ShapeCast3D] = []
var vehicles: Array[VehicleBody3D] = []
var impact_sound: AudioStreamPlayer3D


func setup(car: Node3D, lamps: Node3D, trees: Node3D, houses: Node3D) -> void:
	buildings = houses
	for lamp in lamps.get_children():
		thresholds[lamp.get_node("StaticBody3D") as StaticBody3D] = LAMP_SPEED
	for tree in trees.get_children():
		thresholds[tree.get_node("StaticBody3D") as StaticBody3D] = TREE_SPEED
	for house: StaticBody3D in houses.get_children():
		thresholds[house] = HOUSE_SPEED
	for body in thresholds:
		body.collision_layer |= BREAKABLE

	impact_sound = car.get_node("Body/ImpactSound")
	for body in car.find_children("*", "VehicleBody3D", true, false):
		vehicles.append(body)
		for collider in body.get_children():
			if collider is CollisionShape3D:
				var probe := ShapeCast3D.new()
				probe.shape = collider.shape
				probe.collision_mask = BREAKABLE
				probe.enabled = false
				collider.add_child(probe)
				probes.append(probe)


func _physics_process(delta: float) -> void:
	# Sweep before the solver stops the truck against an immovable wall.
	for probe in probes:
		var vehicle: VehicleBody3D = probe.get_parent().get_parent()
		var velocity := vehicle.linear_velocity
		if velocity.length_squared() < LAMP_SPEED * LAMP_SPEED:
			continue
		probe.target_position = probe.global_basis.inverse() * velocity * delta
		probe.force_shapecast_update()
		for i in probe.get_collision_count():
			var body := probe.get_collider(i) as StaticBody3D
			if not thresholds.has(body):
				continue
			var speed := -velocity.dot(probe.get_collision_normal(i))
			if speed < thresholds[body]:
				continue

			thresholds.erase(body)
			body.collision_layer = 0
			body.collision_mask = 0
			var point := probe.get_collision_point(i)
			if body.get_parent() == buildings:
				_fracture(body, point, velocity)
				vehicle.linear_velocity *= 0.75
			else:
				_topple(body, velocity)
			impact_sound.play()


func _topple(body: StaticBody3D, velocity: Vector3) -> void:
	var prop: Node3D = body.get_parent()
	var light := prop.get_node_or_null("Light")
	if light:
		light.queue_free()

	# Move the original model out of the lamp/tree group and pivot around its center.
	var collider: CollisionShape3D = body.get_node("CollisionShape3D")
	var capsule: CapsuleShape3D = collider.shape.duplicate()
	var scale_factor := collider.global_basis.get_scale().y
	capsule.height *= scale_factor
	capsule.radius *= scale_factor
	var debris := _piece(collider.global_position, capsule)
	prop.reparent(debris)
	_cleanup(debris, prop)
	body.queue_free()
	debris.linear_velocity = velocity.limit_length(15.0) * 0.4 + Vector3.UP
	debris.angular_velocity = Vector3.UP.cross(velocity.normalized()) * 4.0


func _fracture(house: StaticBody3D, point: Vector3, velocity: Vector3) -> void:
	var model: MeshInstance3D = house.find_children("*", "MeshInstance3D", false, false)[0]
	var mesh := model.mesh
	# Group neighboring triangles across material boundaries so details stay on the walls.
	var chunks: Dictionary[Vector3, SurfaceTool] = {}
	for surface in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var material: StandardMaterial3D = model.get_active_material(surface)
		for i in range(0, indices.size(), 3):
			var a := vertices[indices[i]]
			var b := vertices[indices[i + 1]]
			var c := vertices[indices[i + 2]]
			var cell := ((a + b + c) / 3.0 / 2.5).floor()
			if not chunks.has(cell):
				var tool := SurfaceTool.new()
				tool.begin(Mesh.PRIMITIVE_TRIANGLES)
				chunks[cell] = tool
			var chunk: SurfaceTool = chunks[cell]
			chunk.set_color(material.albedo_color)
			chunk.set_normal(Plane(a, c, b).normal)
			chunk.add_vertex(a)
			chunk.add_vertex(b)
			chunk.add_vertex(c)

	var finish := StandardMaterial3D.new()
	finish.vertex_color_use_as_albedo = true
	finish.vertex_color_is_srgb = true
	finish.cull_mode = BaseMaterial3D.CULL_DISABLED
	for chunk: SurfaceTool in chunks.values():
		var fragment := MeshInstance3D.new()
		fragment.mesh = chunk.commit()
		fragment.material_override = finish
		var bounds := fragment.get_aabb()
		var box := BoxShape3D.new()
		box.size = bounds.size.max(Vector3.ONE * 0.12)
		var center := model.to_global(bounds.get_center())
		var debris := _piece(center, box)
		debris.global_basis = model.global_basis
		debris.add_child(fragment)
		_cleanup(debris, fragment)
		fragment.position = -bounds.get_center()
		var push := velocity.limit_length(20.0) * 0.5 + Vector3.UP * 3.0
		debris.linear_velocity = push / (1.0 + point.distance_to(center) * 0.4)
		debris.angular_velocity = Vector3(randf_range(-3, 3), randf_range(-2, 2), randf_range(-3, 3))
	_dust(point)
	house.queue_free()


func _dust(point: Vector3) -> void:
	var material := StandardMaterial3D.new()
	material.albedo_texture = preload("res://vehicles/particle_smoke.png")
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	material.billboard_keep_scale = true
	material.vertex_color_use_as_albedo = true
	var quad := QuadMesh.new()
	quad.material = material

	var dust := CPUParticles3D.new()
	dust.mesh = quad
	dust.one_shot = true
	dust.amount = 32
	dust.explosiveness = 0.9
	dust.direction = Vector3.UP
	dust.spread = 85.0
	dust.initial_velocity_min = 2.0
	dust.initial_velocity_max = 6.0
	dust.gravity = Vector3.DOWN * 2.0
	dust.scale_amount_min = 1.0
	dust.scale_amount_max = 2.5
	dust.color_ramp = Gradient.new()
	dust.color_ramp.colors = PackedColorArray([Color(0.7, 0.56, 0.4, 0.65), Color(0.9, 0.8, 0.7, 0)])
	dust.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(dust)
	dust.global_position = point
	dust.finished.connect(dust.queue_free)
	dust.restart()


func _piece(center: Vector3, shape: Shape3D) -> RigidBody3D:
	var debris := RigidBody3D.new()
	# Pieces bounce off the terrain without piling up under the wheels.
	debris.collision_layer = 0
	var collider := CollisionShape3D.new()
	collider.shape = shape
	debris.add_child(collider)
	add_child(debris)
	debris.global_position = center
	for vehicle in vehicles:
		debris.add_collision_exception_with(vehicle)
	return debris


func _cleanup(debris: RigidBody3D, visual: Node3D) -> void:
	var tween := debris.create_tween()
	tween.tween_interval(randf_range(6.0, 8.0))
	tween.tween_property(visual, "scale", visual.scale * 0.01, 0.5)
	tween.tween_callback(debris.queue_free)
