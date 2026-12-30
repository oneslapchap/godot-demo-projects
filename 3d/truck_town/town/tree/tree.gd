@tool
extends Destructible
## A tree that can be knocked down by vehicles.

## Center height and dimensions of the trunk collision capsule, at a scale of 1.0.
const TRUNK_CENTER_HEIGHT = 5.626
const TRUNK_RADIUS = 0.5
const TRUNK_HEIGHT = 7.268

## Uniform scale of the tree model. Physics bodies can't be scaled directly,
## so the scale is applied to the model and collision shape instead.
@export var model_scale := 0.375:
	set(value):
		model_scale = value
		if is_node_ready():
			_apply_model_scale()


func _ready() -> void:
	_apply_model_scale()
	super()


func _apply_model_scale() -> void:
	$Model.scale = Vector3.ONE * model_scale
	$CollisionShape3D.position = Vector3(0, TRUNK_CENTER_HEIGHT * model_scale, 0)
	var capsule := $CollisionShape3D.shape as CapsuleShape3D
	capsule.radius = TRUNK_RADIUS * model_scale
	capsule.height = TRUNK_HEIGHT * model_scale
