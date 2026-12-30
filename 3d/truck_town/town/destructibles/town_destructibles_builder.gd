class_name TownDestructiblesBuilder
extends RefCounted

const GROUND_RAY_TOP := 40.0
const GROUND_RAY_BOTTOM := -15.0


static func populate_town(town_scene: Node3D, manager: DestructionManager) -> Array[DestructibleLamp]:
	var destructible_lamps: Array[DestructibleLamp] = []

	var houses_wrapper := Node3D.new()
	houses_wrapper.name = "DestructibleHouses"
	manager.add_child(houses_wrapper)

	var lamps_wrapper := Node3D.new()
	lamps_wrapper.name = "DestructibleLamps"
	manager.add_child(lamps_wrapper)

	var trees_wrapper := Node3D.new()
	trees_wrapper.name = "DestructibleTrees"
	manager.add_child(trees_wrapper)

	var props_wrapper := Node3D.new()
	props_wrapper.name = "DestructibleProps"
	manager.add_child(props_wrapper)

	# 1. Wrap all Houses in TownModel/Houses
	var houses_root := town_scene.get_node_or_null("TownModel/Houses")
	if houses_root:
		for child: Node in houses_root.get_children():
			if child is StaticBody3D:
				var dh := DestructibleHouse.new()
				dh.name = "Destructible_%s" % child.name
				houses_wrapper.add_child(dh)
				dh.setup_house(child as StaticBody3D, manager)

	# 2. Wrap all Street Lamps in Lamps
	var lamps_root := town_scene.get_node_or_null("Lamps")
	if lamps_root:
		for child: Node in lamps_root.get_children():
			if child is Node3D:
				var dl := DestructibleLamp.new()
				dl.name = "Destructible_%s" % child.name
				lamps_wrapper.add_child(dl)
				dl.setup_lamp(child as Node3D, manager)
				destructible_lamps.append(dl)

	# 3. Wrap all Trees in TownModel/Trees
	var trees_root := town_scene.get_node_or_null("TownModel/Trees")
	if trees_root:
		for child: Node in trees_root.get_children():
			if child is Node3D:
				var dt := DestructibleTree.new()
				dt.name = "Destructible_%s" % child.name
				trees_wrapper.add_child(dt)
				dt.setup_tree(child as Node3D, manager)

	# 4. Spawn smashable town & racetrack props snapped to Terrain / RacetrackMain.
	_spawn_town_props(town_scene, props_wrapper, manager)

	manager.notify_initialized()
	return destructible_lamps


static func _spawn_town_props(town_scene: Node3D, parent: Node3D, manager: DestructionManager) -> void:
	var space := town_scene.get_world_3d().direct_space_state
	if not space:
		return

	# --- Near Spawn Road (InstancePos is at (35.48, 8.72, 14.335), facing -X) ---
	# Roadside barrier + cones ahead of spawn
	_place_prop(space, parent, manager, DestructibleProp.PropType.BARRIER, Vector2(27.5, 11.4), deg_to_rad(12.0))
	_place_prop(space, parent, manager, DestructibleProp.PropType.CONE, Vector2(29.2, 11.7), 0.0)
	_place_prop(space, parent, manager, DestructibleProp.PropType.CONE, Vector2(25.8, 11.3), 0.0)
	_place_prop(space, parent, manager, DestructibleProp.PropType.CONE, Vector2(23.5, 16.5), 0.0)

	# Tempting crate pyramid + explosive barrel right off the starting road
	_place_crate_pyramid(space, parent, manager, Vector2(27.0, 16.8), deg_to_rad(8.0))
	_place_prop(space, parent, manager, DestructibleProp.PropType.BARREL, Vector2(25.2, 17.0), 0.0)

	# Yard fences near House04 & starting stretch
	_place_fence_line(space, parent, manager, Vector2(36.0, 18.6), Vector2(1.0, 0.0), 2)

	# --- House05 / Mid-South Road ---
	_place_fence_line(space, parent, manager, Vector2(9.5, 22.8), Vector2(1.0, 0.0), 3)
	_place_crate_pyramid(space, parent, manager, Vector2(15.5, 19.5), deg_to_rad(-20.0))
	_place_prop(space, parent, manager, DestructibleProp.PropType.BARREL, Vector2(17.2, 19.8), 0.0)

	# --- Upper Plaza (House02 & House03, y ~ 11.35) ---
	_place_prop(space, parent, manager, DestructibleProp.PropType.BARRIER, Vector2(29.5, -5.2), deg_to_rad(82.0))
	_place_prop(space, parent, manager, DestructibleProp.PropType.CONE, Vector2(29.2, -3.5), 0.0)
	_place_prop(space, parent, manager, DestructibleProp.PropType.CONE, Vector2(29.7, -6.9), 0.0)
	_place_crate_pyramid(space, parent, manager, Vector2(40.5, -6.2), deg_to_rad(15.0))
	_place_prop(space, parent, manager, DestructibleProp.PropType.BARREL, Vector2(38.6, -6.0), 0.0)
	_place_prop(space, parent, manager, DestructibleProp.PropType.BARREL, Vector2(42.4, -6.4), 0.0)
	_place_fence_line(space, parent, manager, Vector2(35.0, -4.0), Vector2(1.0, 0.0), 2)

	# --- House01 Area ---
	_place_prop(space, parent, manager, DestructibleProp.PropType.CRATE, Vector2(19.5, -5.0), deg_to_rad(25.0))
	_place_prop(space, parent, manager, DestructibleProp.PropType.CRATE, Vector2(20.6, -5.2), deg_to_rad(-10.0))
	_place_prop(space, parent, manager, DestructibleProp.PropType.BARREL, Vector2(20.0, -6.2), 0.0)

	# --- Lower Town Square (wide flat plaza y ~ 5.18, x = -10..-26, z = 5..22) ---
	_place_crate_pyramid(space, parent, manager, Vector2(-18.5, 13.5), deg_to_rad(0.0))
	_place_prop(space, parent, manager, DestructibleProp.PropType.BARREL, Vector2(-16.5, 13.5), 0.0)
	_place_prop(space, parent, manager, DestructibleProp.PropType.BARREL, Vector2(-20.5, 13.5), 0.0)
	_place_prop(space, parent, manager, DestructibleProp.PropType.BARRIER, Vector2(-11.8, 10.5), deg_to_rad(90.0))
	_place_prop(space, parent, manager, DestructibleProp.PropType.BARRIER, Vector2(-22.5, 16.5), deg_to_rad(25.0))
	_place_prop(space, parent, manager, DestructibleProp.PropType.CONE, Vector2(-11.8, 8.8), 0.0)
	_place_prop(space, parent, manager, DestructibleProp.PropType.CONE, Vector2(-11.8, 12.2), 0.0)
	_place_fence_line(space, parent, manager, Vector2(-14.5, 20.5), Vector2(1.0, 0.0), 3)
	_place_fence_line(space, parent, manager, Vector2(-17.0, 5.4), Vector2(1.0, 0.0), 2)

	# --- West Hilltop (House09 & House10, y ~ 8.14) ---
	_place_crate_pyramid(space, parent, manager, Vector2(-43.0, -6.5), deg_to_rad(90.0))
	_place_prop(space, parent, manager, DestructibleProp.PropType.BARREL, Vector2(-43.2, -4.6), 0.0)
	_place_prop(space, parent, manager, DestructibleProp.PropType.BARREL, Vector2(-43.2, -8.4), 0.0)
	_place_prop(space, parent, manager, DestructibleProp.PropType.BARRIER, Vector2(-41.5, -13.5), deg_to_rad(0.0))
	_place_prop(space, parent, manager, DestructibleProp.PropType.CONE, Vector2(-43.0, -13.5), 0.0)

	# --- Stunt Racetrack (centered around (-30, 0, -70)) ---
	# Smashable crate & barrel clusters along flat racetrack zones and jump areas!
	_place_crate_pyramid(space, parent, manager, Vector2(-22.0, -70.5), deg_to_rad(90.0))
	_place_prop(space, parent, manager, DestructibleProp.PropType.BARREL, Vector2(-22.0, -68.5), 0.0)
	_place_prop(space, parent, manager, DestructibleProp.PropType.BARREL, Vector2(-22.0, -72.5), 0.0)

	_place_prop(space, parent, manager, DestructibleProp.PropType.BARRIER, Vector2(-43.0, -71.0), deg_to_rad(90.0))
	_place_prop(space, parent, manager, DestructibleProp.PropType.CONE, Vector2(-43.0, -69.2), 0.0)
	_place_prop(space, parent, manager, DestructibleProp.PropType.CONE, Vector2(-43.0, -72.8), 0.0)
	_place_crate_pyramid(space, parent, manager, Vector2(-45.5, -71.0), deg_to_rad(90.0))
	_place_prop(space, parent, manager, DestructibleProp.PropType.BARREL, Vector2(-45.5, -69.0), 0.0)


static func _raycast_ground(space: PhysicsDirectSpaceState3D, xz: Vector2) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(
		Vector3(xz.x, GROUND_RAY_TOP, xz.y),
		Vector3(xz.x, GROUND_RAY_BOTTOM, xz.y)
	)
	query.collision_mask = 1
	var hit := space.intersect_ray(query)
	if hit.is_empty():
		return {}
	var collider: Object = hit.get("collider")
	if not (collider is StaticBody3D):
		return {}
	var col_name := (collider as Node).name
	# Only snap onto Terrain or RacetrackMain (never on top of houses, lamps, trees, or ramps).
	if col_name != "Terrain" and col_name != "RacetrackMain":
		return {}
	var normal: Vector3 = hit.get("normal", Vector3.UP)
	if normal.y < 0.86:
		return {}
	return hit


static func _place_prop(
		space: PhysicsDirectSpaceState3D,
		parent: Node3D,
		manager: DestructionManager,
		prop_type: DestructibleProp.PropType,
		xz: Vector2,
		yaw: float,
		y_offset: float = 0.0
) -> DestructibleProp:
	var hit := _raycast_ground(space, xz)
	if hit.is_empty():
		return null
	var pos: Vector3 = hit["position"]
	pos.y += y_offset

	var prop := DestructibleProp.new()
	prop.name = "%s_%d" % [DestructibleProp.PropType.keys()[prop_type], parent.get_child_count()]
	parent.add_child(prop)
	prop.global_position = pos
	prop.rotation = Vector3(0.0, yaw, 0.0)
	prop.setup_prop(prop_type, manager)
	prop.reset_physics_interpolation()
	return prop


static func _place_crate_pyramid(
		space: PhysicsDirectSpaceState3D,
		parent: Node3D,
		manager: DestructionManager,
		center_xz: Vector2,
		yaw: float
) -> void:
	# Check that the center sits on valid flat ground first.
	var base_hit := _raycast_ground(space, center_xz)
	if base_hit.is_empty():
		return
	var base_y: float = (base_hit["position"] as Vector3).y
	var right := Vector2(cos(yaw), -sin(yaw))
	var spacing := 0.96

	# Bottom row: 3 crates
	for idx: int in [-1, 0, 1]:
		var xz := center_xz + right * (float(idx) * spacing)
		_place_crate_at_exact_y(parent, manager, Vector3(xz.x, base_y, xz.y), yaw)

	# Middle row: 2 crates
	for offset_f: float in [-0.5, 0.5]:
		var xz := center_xz + right * (offset_f * spacing)
		_place_crate_at_exact_y(parent, manager, Vector3(xz.x, base_y + 0.91, xz.y), yaw + 0.04)

	# Top crate: 1 crate
	_place_crate_at_exact_y(parent, manager, Vector3(center_xz.x, base_y + 1.82, center_xz.y), yaw - 0.05)


static func _place_crate_at_exact_y(parent: Node3D, manager: DestructionManager, world_pos: Vector3, yaw: float) -> void:
	var prop := DestructibleProp.new()
	prop.name = "CRATE_%d" % parent.get_child_count()
	parent.add_child(prop)
	prop.global_position = world_pos
	prop.rotation = Vector3(0.0, yaw, 0.0)
	prop.setup_prop(DestructibleProp.PropType.CRATE, manager)
	prop.reset_physics_interpolation()


static func _place_fence_line(
		space: PhysicsDirectSpaceState3D,
		parent: Node3D,
		manager: DestructionManager,
		start_xz: Vector2,
		dir_xz: Vector2,
		count: int
) -> void:
	var dir := dir_xz.normalized()
	var yaw := atan2(-dir.y, dir.x)
	var step := 3.05
	for i: int in count:
		var pos := start_xz + dir * (float(i) * step)
		_place_prop(space, parent, manager, DestructibleProp.PropType.FENCE, pos, yaw)
