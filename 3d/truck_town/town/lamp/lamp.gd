@tool
extends Destructible
## A street lamp that can be knocked over. Its light flickers out once it falls.

@onready var light: OmniLight3D = $Light

## Whether the lamp should be lit (according to the current mood).
var light_on := false


func set_light_on(on: bool) -> void:
	light_on = on
	light.visible = light_on and not is_destroyed


func _on_destroyed() -> void:
	if not light.visible:
		return

	# Flicker the light a few times before it goes out for good.
	var tween := create_tween()
	for i in 4:
		tween.tween_callback(light.hide).set_delay(randf_range(0.03, 0.12))
		tween.tween_callback(light.show).set_delay(randf_range(0.03, 0.12))
	tween.tween_callback(light.hide)


func _on_reset() -> void:
	set_light_on(light_on)
