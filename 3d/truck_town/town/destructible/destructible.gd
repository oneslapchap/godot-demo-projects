@tool
class_name Destructible
extends RigidBody3D
## A physics prop that vehicles can knock over or smash to pieces.
##
## Anchored props (such as lamps and trees) behave like static bodies until a vehicle
## hits them hard enough, at which point they're knocked loose and simulated as rigid bodies.
## Loose props (such as bricks and crates) are simulated from the start, but begin asleep
## so that they stay in place until something touches them.
## Props with a shatter speed break apart into debris when hit hard enough.

## Emitted the first time the prop is knocked loose, pushed or shattered.
signal destroyed(destructible: Destructible)

## Physics layer used by all destructible props and their debris (layer 3).
const COLLISION_LAYER = 1 << 2
## Destructible props collide with the world and vehicles (layer 1) and other props (layer 3).
const COLLISION_MASK = 1 | COLLISION_LAYER

## How long debris pieces stay around before disappearing (in seconds).
const DEBRIS_LIFETIME = 6.0
## How far a loose prop must be moved from its initial position to count as destroyed (in meters).
const DISPLACEMENT_THRESHOLD = 0.4

## If `true`, the prop is fixed in place (like a static body) until a vehicle hits it hard enough.
@export var anchored := false
## Minimum impact speed (in m/s) required to knock an anchored prop loose.
@export var break_speed := 6.0
## Minimum impact speed (in m/s) required to shatter the prop into debris. Set to 0 to disable shattering.
## Shattering requires the prop to have a [BoxShape3D] collision shape and a [MeshInstance3D] child.
@export var shatter_speed := 0.0
## Number of debris pieces along each axis when shattering.
@export var shatter_pieces := Vector3i(2, 2, 2)
## Fraction of the vehicle's velocity it keeps after smashing through this prop.
## Lower values make the prop feel heavier.
@export_range(0.0, 1.0) var velocity_retained := 0.8
## Destruction points awarded when this prop is destroyed.
@export var points := 1

var is_destroyed := false

var _initial_transform: Transform3D


func _ready() -> void:
	if Engine.is_editor_hint():
		return

	_initial_transform = global_transform
	collision_layer = COLLISION_LAYER
	collision_mask = COLLISION_MASK
	add_to_group(&"destructible")

	if anchored:
		freeze_mode = FREEZE_MODE_STATIC
		freeze = true
	else:
		# Start asleep so stacked props stay perfectly still until disturbed.
		sleeping = true
		# Only watch for displacement while awake, as sleeping props can't move.
		sleeping_state_changed.connect(_on_sleeping_state_changed)
		set_physics_process(false)


func _physics_process(_delta: float) -> void:
	# Props may shift slightly as they settle, so only count them as destroyed
	# once they've been moved a significant distance.
	if global_position.distance_to(_initial_transform.origin) > DISPLACEMENT_THRESHOLD:
		_mark_destroyed()


## Called by vehicles when they collide with this prop.
## [param hitter_velocity] is the vehicle's velocity right before the collision.
func take_hit(hitter: RigidBody3D, hitter_velocity: Vector3) -> void:
	if is_queued_for_deletion() or not is_instance_valid(hitter):
		return

	var impact_speed := (hitter_velocity - linear_velocity).length()

	if freeze:
		if impact_speed < break_speed:
			return
		_knock_loose(hitter, hitter_velocity)
		_restore_hitter_velocity(hitter, hitter_velocity)
	elif shatter_speed > 0.0 and impact_speed >= shatter_speed:
		shatter(hitter_velocity)
		_restore_hitter_velocity(hitter, hitter_velocity)


## Breaks the prop into several smaller debris pieces that fade out after a while.
func shatter(hitter_velocity: Vector3) -> void:
	var mesh_instance := _find_child_of_type(self, MeshInstance3D) as MeshInstance3D
	var collision_shape := _find_child_of_type(self, CollisionShape3D) as CollisionShape3D
	if not mesh_instance or not collision_shape or collision_shape.shape is not BoxShape3D:
		push_warning("Destructible \"%s\" can't shatter: it needs a MeshInstance3D and a BoxShape3D." % name)
		return

	var size: Vector3 = (collision_shape.shape as BoxShape3D).size
	var piece_size := size / Vector3(shatter_pieces)
	var piece_mesh := BoxMesh.new()
	piece_mesh.size = piece_size * 0.95
	var piece_shape := BoxShape3D.new()
	piece_shape.size = piece_size * 0.95
	var material := mesh_instance.get_active_material(0)
	var piece_mass := mass / float(shatter_pieces.x * shatter_pieces.y * shatter_pieces.z)
	var shape_transform := global_transform * collision_shape.transform

	for x in shatter_pieces.x:
		for y in shatter_pieces.y:
			for z in shatter_pieces.z:
				var local_offset := (Vector3(x, y, z) + Vector3(0.5, 0.5, 0.5)) * piece_size - size * 0.5
				var piece := RigidBody3D.new()
				piece.collision_layer = COLLISION_LAYER
				piece.collision_mask = COLLISION_MASK
				piece.mass = piece_mass
				piece.transform = shape_transform.translated_local(local_offset)

				var piece_mesh_instance := MeshInstance3D.new()
				piece_mesh_instance.mesh = piece_mesh
				piece_mesh_instance.material_override = material
				piece.add_child(piece_mesh_instance)

				var piece_collision := CollisionShape3D.new()
				piece_collision.shape = piece_shape
				piece.add_child(piece_collision)

				get_parent().add_child(piece)

				# Blast pieces outwards from the prop's center, carried along by the vehicle's momentum.
				var outwards := shape_transform.basis * local_offset.normalized()
				piece.linear_velocity = linear_velocity + hitter_velocity * randf_range(0.4, 0.8) \
						+ outwards * randf_range(1.0, 3.0) + Vector3.UP * randf_range(1.0, 3.0)
				piece.angular_velocity = Vector3(randf_range(-8, 8), randf_range(-8, 8), randf_range(-8, 8))

				var tween := piece.create_tween()
				tween.tween_interval(DEBRIS_LIFETIME * randf_range(0.8, 1.2))
				tween.tween_property(piece_mesh_instance, ^"scale", Vector3.ZERO, 0.5)
				tween.tween_callback(piece.queue_free)

	_mark_destroyed()
	queue_free()


## Puts an anchored prop back in its original location. Loose props are respawned instead.
func reset() -> void:
	if not anchored:
		return

	is_destroyed = false
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	global_transform = _initial_transform
	freeze = true
	reset_physics_interpolation()
	_on_reset()


## Override in derived scripts to react to the prop being knocked loose, pushed or shattered.
func _on_destroyed() -> void:
	pass


## Override in derived scripts to react to the prop being put back in place.
func _on_reset() -> void:
	pass


func _knock_loose(hitter: RigidBody3D, hitter_velocity: Vector3) -> void:
	freeze = false
	# Apply the impulse at the height the vehicle hit the prop, so that it topples over
	# instead of sliding away.
	var hit_offset := hitter.global_position - global_position
	hit_offset.y = clampf(hit_offset.y + 0.5, 0.5, 2.0)
	apply_impulse((hitter_velocity * 1.2 + Vector3.UP) * mass, hit_offset)
	_mark_destroyed()


func _restore_hitter_velocity(hitter: RigidBody3D, hitter_velocity: Vector3) -> void:
	# The physics engine treated the prop as an obstacle and stopped the vehicle.
	# Give it back most of its speed, so it feels like it smashed right through.
	var target_velocity := hitter_velocity * velocity_retained
	if hitter.linear_velocity.length() < target_velocity.length():
		hitter.linear_velocity = target_velocity


func _mark_destroyed() -> void:
	if is_destroyed:
		return
	is_destroyed = true
	set_physics_process(false)
	_on_destroyed()
	destroyed.emit(self)


func _on_sleeping_state_changed() -> void:
	set_physics_process(not sleeping and not is_destroyed)


static func _find_child_of_type(node: Node, type: Variant) -> Node:
	for child in node.get_children():
		if is_instance_of(child, type):
			return child
	return null
