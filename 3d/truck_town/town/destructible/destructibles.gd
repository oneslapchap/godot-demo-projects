extends Node3D
## Spawns loose destructible props (brick walls, crate stacks and barrels) on the terrain,
## keeps count of how much has been destroyed, and can rebuild everything on demand.

## Emitted whenever the destruction score changes.
signal score_changed(score: int)

const BRICK_SIZE = Vector3(0.8, 0.4, 0.4)
const CRATE_SIZE = 0.9
const BARREL_RADIUS = 0.3
const BARREL_HEIGHT = 0.9

## Brick walls: start and end points on the XZ plane, and number of rows.
const WALLS: Array[Dictionary] = [
	# Right in front of the spawn point, across the main east-west road.
	{ from = Vector2(27.0, 12.0), to = Vector2(27.0, 17.0), rows = 4 },
	# Further down the main road, near the western houses.
	{ from = Vector2(-20.0, 12.5), to = Vector2(-20.0, 17.5), rows = 5 },
	# Across the eastern north-south road.
	{ from = Vector2(28.0, 33.0), to = Vector2(34.0, 33.0), rows = 4 },
]

## Crate pyramids: position on the XZ plane and rotation around the Y axis (in degrees).
const CRATE_STACKS: Array[Dictionary] = [
	{ position = Vector2(14.0, 19.5), angle = 0.0 },
	{ position = Vector2(31.0, 37.0), angle = 0.0 },
	{ position = Vector2(-28.0, 14.0), angle = 90.0 },
	{ position = Vector2(-16.0, -2.0), angle = 0.0 },
	{ position = Vector2(40.0, -22.0), angle = 0.0 },
]

## Barrel clusters: position on the XZ plane.
const BARREL_CLUSTERS: Array[Vector2] = [
	Vector2(23.0, 15.0),
	Vector2(14.0, 14.5),
	Vector2(31.0, 29.5),
	Vector2(-14.0, 6.0),
	Vector2(-44.0, -14.0),
]

## Optional label used to display the destruction score.
@export var score_label: Label

var score := 0:
	set(value):
		score = value
		if score_label:
			score_label.text = "Destruction: %d" % score
		score_changed.emit(score)

var _brick_mesh := BoxMesh.new()
var _brick_shape := BoxShape3D.new()
var _half_brick_mesh := BoxMesh.new()
var _half_brick_shape := BoxShape3D.new()
var _crate_mesh := BoxMesh.new()
var _crate_shape := BoxShape3D.new()
var _barrel_mesh := CylinderMesh.new()
var _barrel_shape := CylinderShape3D.new()
var _brick_materials: Array[StandardMaterial3D] = []
var _crate_material := StandardMaterial3D.new()
var _barrel_materials: Array[StandardMaterial3D] = []


func _ready() -> void:
	_brick_mesh.size = BRICK_SIZE
	_brick_shape.size = BRICK_SIZE
	var half_brick_size := BRICK_SIZE * Vector3(0.5, 1.0, 1.0)
	_half_brick_mesh.size = half_brick_size
	_half_brick_shape.size = half_brick_size
	_crate_mesh.size = Vector3.ONE * CRATE_SIZE
	_crate_shape.size = Vector3.ONE * CRATE_SIZE
	_barrel_mesh.top_radius = BARREL_RADIUS
	_barrel_mesh.bottom_radius = BARREL_RADIUS
	_barrel_mesh.height = BARREL_HEIGHT
	_barrel_mesh.radial_segments = 16
	_barrel_mesh.rings = 1
	_barrel_shape.radius = BARREL_RADIUS
	_barrel_shape.height = BARREL_HEIGHT

	# Use a few slightly different brick colors so walls don't look too uniform.
	for color: Color in [Color(0.6, 0.25, 0.17), Color(0.66, 0.31, 0.21), Color(0.53, 0.22, 0.16)]:
		var material := StandardMaterial3D.new()
		material.albedo_color = color
		material.roughness = 0.95
		_brick_materials.push_back(material)

	_crate_material.albedo_color = Color(0.62, 0.45, 0.25)
	_crate_material.roughness = 0.85

	for color: Color in [Color(0.75, 0.12, 0.08), Color(0.12, 0.3, 0.7), Color(0.85, 0.6, 0.1)]:
		var material := StandardMaterial3D.new()
		material.albedo_color = color
		material.metallic = 0.4
		material.roughness = 0.45
		_barrel_materials.push_back(material)

	score = 0

	# Wait for the terrain to be registered in the physics space before placing props on it.
	await get_tree().physics_frame
	_spawn_all()

	# Anchored props (lamps and trees) are placed in the town scene directly.
	for destructible: Destructible in get_tree().get_nodes_in_group(&"destructible"):
		if destructible.anchored and not destructible.destroyed.is_connected(_on_destructible_destroyed):
			destructible.destroyed.connect(_on_destructible_destroyed)


## Puts every prop back in its original state, and resets the score.
func reset() -> void:
	for child in get_children():
		child.queue_free()

	for destructible: Destructible in get_tree().get_nodes_in_group(&"destructible"):
		destructible.reset()

	score = 0

	# Wait for the freed props to leave the physics space so they aren't hit by ground raycasts.
	await get_tree().physics_frame
	_spawn_all()


func _spawn_all() -> void:
	for wall in WALLS:
		_spawn_wall(wall.from, wall.to, wall.rows)
	for stack in CRATE_STACKS:
		_spawn_crate_stack(stack.position, deg_to_rad(stack.angle))
	for cluster in BARREL_CLUSTERS:
		_spawn_barrel_cluster(cluster)


func _spawn_wall(from: Vector2, to: Vector2, rows: int) -> void:
	var direction := (to - from).normalized()
	var basis := Basis(Vector3.UP, atan2(-direction.y, direction.x))
	var length := from.distance_to(to)
	var columns := floori(length / BRICK_SIZE.x)

	# Rest the whole wall on the highest point under it, so that no brick starts inside the ground.
	# (Bricks over lower ground will settle once the wall is disturbed.)
	var base_height := -INF
	for i in columns + 1:
		var point := from.lerp(to, float(i) / columns)
		base_height = maxf(base_height, _get_ground_height(point))

	for row in rows:
		var height := base_height + (row + 0.5) * BRICK_SIZE.y + 0.01
		if row % 2 == 0:
			for column in columns:
				_add_brick(from + direction * (column + 0.5) * BRICK_SIZE.x, height, basis, false)
		else:
			# Stagger every other row like a real brick wall, with half bricks at both ends.
			_add_brick(from + direction * BRICK_SIZE.x * 0.25, height, basis, true)
			for column in columns - 1:
				_add_brick(from + direction * (column + 1.0) * BRICK_SIZE.x, height, basis, false)
			_add_brick(from + direction * (columns - 0.25) * BRICK_SIZE.x, height, basis, true)


func _add_brick(point: Vector2, height: float, basis: Basis, half: bool) -> void:
	var brick := _create_prop(
			_half_brick_mesh if half else _brick_mesh,
			_half_brick_shape if half else _brick_shape,
			_brick_materials.pick_random(),
			0.015 if half else 0.03
	)
	brick.transform = Transform3D(basis, Vector3(point.x, height, point.y))
	_add_prop(brick)


func _spawn_crate_stack(center: Vector2, angle: float) -> void:
	var basis := Basis(Vector3.UP, angle)
	var spacing := CRATE_SIZE + 0.02
	var base_height := -INF
	for offset in [-spacing, 0.0, spacing]:
		base_height = maxf(base_height, _get_ground_height(center + Vector2(offset, 0).rotated(-angle)))

	# A pyramid of 3, then 2, then 1 crates.
	for row in 3:
		var count := 3 - row
		for i in count:
			var local := Vector3((i - (count - 1) * 0.5) * spacing, (row + 0.5) * CRATE_SIZE + 0.02, 0)
			var crate := _create_prop(_crate_mesh, _crate_shape, _crate_material, 0.08)
			crate.shatter_speed = 4.0
			crate.velocity_retained = 0.9
			crate.points = 10
			crate.transform = Transform3D(
					basis.rotated(Vector3.UP, randf_range(-0.05, 0.05)),
					Vector3(center.x, base_height, center.y) + basis * local
			)
			_add_prop(crate)


func _spawn_barrel_cluster(center: Vector2) -> void:
	var offsets: Array[Vector2] = [Vector2(0, 0), Vector2(0.65, 0.1), Vector2(0.3, 0.6), Vector2(-0.35, 0.55), Vector2(-0.6, -0.1)]
	for offset in offsets:
		var point := center + offset
		var barrel := _create_prop(_barrel_mesh, _barrel_shape, _barrel_materials.pick_random(), 0.06)
		barrel.points = 5
		barrel.transform = Transform3D(
				Basis(Vector3.UP, randf() * TAU),
				Vector3(point.x, _get_ground_height(point) + BARREL_HEIGHT * 0.5 + 0.02, point.y)
		)
		_add_prop(barrel)


func _create_prop(mesh: Mesh, shape: Shape3D, material: Material, prop_mass: float) -> Destructible:
	var prop := Destructible.new()
	prop.mass = prop_mass

	var mesh_instance := MeshInstance3D.new()
	mesh_instance.mesh = mesh
	mesh_instance.material_override = material
	prop.add_child(mesh_instance)

	var collision_shape := CollisionShape3D.new()
	collision_shape.shape = shape
	prop.add_child(collision_shape)

	return prop


func _add_prop(prop: Destructible) -> void:
	# Don't spawn props inside a vehicle when rebuilding the town.
	for car: Node3D in get_tree().get_nodes_in_group(&"car"):
		if car.global_position.distance_to(prop.position) < 3.0:
			prop.free()
			return

	add_child(prop)
	prop.destroyed.connect(_on_destructible_destroyed)


func _get_ground_height(point: Vector2) -> float:
	# Only hit the world (layer 1), not other destructible props.
	var query := PhysicsRayQueryParameters3D.create(Vector3(point.x, 100.0, point.y), Vector3(point.x, -100.0, point.y), 1)
	var result := get_world_3d().direct_space_state.intersect_ray(query)
	return result.position.y if result else 0.0


func _on_destructible_destroyed(destructible: Destructible) -> void:
	score += destructible.points
