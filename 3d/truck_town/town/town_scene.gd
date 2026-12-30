extends Node3D

enum Mood {
	SUNRISE,
	DAY,
	SUNSET,
	NIGHT,
}

@onready var controls_sheet: Control = %Controls
@onready var destruction_label: Label = %DestructionLabel
@onready var destruction_toast: Label = %DestructionToast
@onready var debris: Node3D = %Debris

var mood := Mood.DAY: set = set_mood
var _destructibles: Array[Node] = []
var _destroyed_count := 0
var _demolition_points := 0
var _toast_tween: Tween

var turn_on_lights: bool = false
var ambient_sound: Array = [
	preload("res://town/sound/mood_sunrise.ogg"),
	preload("res://town/sound/mood_day.ogg"),
	preload("res://town/sound/mood_sunset.ogg"),
	preload("res://town/sound/mood_night.ogg"),
]

# Only assigned when using the Compatibility rendering method.
# This is used to darken the sunlight to compensate for sRGB blending (without affecting sky rendering).
var compatibility_light: DirectionalLight3D


func setup(car: Node3D, back_callback: Callable, sdfgi: bool) -> void:
	# A car scene may have vehicles.
	var car_body: VehicleBody3D = car.get_child(0)

	car_body.turbometer = %Turbometer
	car_body.turbo_animator = %TurboAnimator
	%Speedometer.car_body = car_body
	%InstancePos.add_child(car)

	%Back.pressed.connect(back_callback)
	%WorldEnvironment.environment.sdfgi_enabled = sdfgi


func _ready() -> void:
	# Ensure headlights are toggled on automatically according to the initial mood.
	# The scene tree is not available at first, so we have to set the mood a second time
	# in deferred mode, which will call the setter again.
	set_deferred(&"mood", mood)
	controls_sheet.hide()
	_setup_destruction()

	if RenderingServer.get_current_rendering_method() == "gl_compatibility":
		# Use PCF13 shadow filtering to improve quality (Medium maps to PCF5 instead).
		RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_HIGH)

		# Darken the light's energy to compensate for sRGB blending (without affecting sky rendering).
		$DirectionalLight3D.sky_mode = DirectionalLight3D.SKY_MODE_SKY_ONLY
		compatibility_light = $DirectionalLight3D.duplicate()
		compatibility_light.light_energy = $DirectionalLight3D.light_energy * 0.2
		compatibility_light.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
		add_child(compatibility_light)

		for headlight: Light3D in get_tree().get_nodes_in_group(&"headlight"):
			# Enable Reverse Cull Face to fix shadow biasing in Compatibility.
			headlight.shadow_reverse_cull_face = true


func _input(input_event: InputEvent) -> void:
	if input_event.is_action_pressed(&"cycle_mood"):
		mood = wrapi(mood + 1, 0, Mood.size()) as Mood
		$AmbientSound.play()
	elif input_event.is_action_pressed(&"toggle_controls"):
		controls_sheet.visible = not controls_sheet.visible
	elif input_event.is_action_pressed(&"reset_destruction"):
		reset_destruction()


func set_mood(p_mood: Mood) -> void:
	mood = p_mood
	turn_on_lights = false

	match p_mood:
		Mood.SUNRISE:
			$DirectionalLight3D.rotation_degrees = Vector3(-20, -150, -137)
			$DirectionalLight3D.light_color = Color(0.414, 0.377, 0.25)
			$DirectionalLight3D.light_energy = 4.0
			$WorldEnvironment.environment.sky.sky_material = preload("res://town/sky_morning.tres")
			$WorldEnvironment.environment.fog_light_color = Color(0.686, 0.6, 0.467)
		Mood.DAY:
			$DirectionalLight3D.rotation_degrees = Vector3(-55, -120, -31)
			$DirectionalLight3D.light_color = Color.WHITE
			$DirectionalLight3D.light_energy = 1.45
			$WorldEnvironment.environment.sky.sky_material = preload("res://town/sky_day.tres")
			$WorldEnvironment.environment.fog_light_color = Color(0.725, 0.918, 1.0)
		Mood.SUNSET:
			$DirectionalLight3D.rotation_degrees = Vector3(-19, -31, 62)
			$DirectionalLight3D.light_color = Color(0.488, 0.3, 0.1)
			$DirectionalLight3D.light_energy = 4.0
			$WorldEnvironment.environment.sky.sky_material = preload("res://town/sky_sunset.tres")
			$WorldEnvironment.environment.fog_light_color = Color(0.776, 0.549, 0.502)
			turn_on_lights = true
		Mood.NIGHT:
			$DirectionalLight3D.rotation_degrees = Vector3(-49, 116, -46)
			$DirectionalLight3D.light_color = Color(0.232, 0.415, 0.413)
			$DirectionalLight3D.light_energy = 0.7
			$WorldEnvironment.environment.sky.sky_material = preload("res://town/sky_night.tres")
			$WorldEnvironment.environment.fog_light_color = Color(0.2, 0.149, 0.125)
			turn_on_lights = true

	$AmbientSound.stream = ambient_sound[p_mood]

	if compatibility_light:
		# Darken the light's energy to compensate for sRGB blending (without affecting sky rendering).
		compatibility_light.rotation_degrees = $DirectionalLight3D.rotation_degrees
		compatibility_light.light_color = $DirectionalLight3D.light_color
		compatibility_light.light_energy = $DirectionalLight3D.light_energy * 0.2

	if is_inside_tree():
		_update_lamp_lights()
		var car := get_tree().get_nodes_in_group(&"car")[0]
		if (
				# Switch headlights on for nighttime.
				turn_on_lights and not car.headlights_active
		) or (
				# Switch headlights off for daytime.
				not turn_on_lights and car.headlights_active
		):
			get_tree().call_group(&"car", &"toggle_headlights")


func _setup_destruction() -> void:
	for prop in get_tree().get_nodes_in_group(&"destructible"):
		if not is_ancestor_of(prop):
			continue
		_destructibles.append(prop)
		prop.connect(&"destroyed", _on_destructible_destroyed)
	_update_destruction_hud()


func _on_destructible_destroyed(points: int, object_name: String) -> void:
	_destroyed_count += 1
	_demolition_points += points
	_update_destruction_hud()
	_show_toast("%s destroyed! +%d" % [object_name, points])


func _update_destruction_hud() -> void:
	destruction_label.text = "Demolition: %d pts  |  %d / %d" % [
		_demolition_points, _destroyed_count, _destructibles.size()
	]


func _show_toast(message: String) -> void:
	destruction_toast.text = message
	destruction_toast.visible = true
	destruction_toast.modulate = Color.WHITE
	if _toast_tween != null and _toast_tween.is_valid():
		_toast_tween.kill()
	_toast_tween = create_tween()
	_toast_tween.tween_interval(1.4)
	_toast_tween.tween_property(destruction_toast, ^"modulate:a", 0.0, 0.5)
	_toast_tween.tween_callback(func() -> void: destruction_toast.visible = false)


func reset_destruction() -> void:
	for prop in _destructibles:
		if is_instance_valid(prop):
			prop.call(&"reset_prop")
	for child in debris.get_children():
		child.queue_free()
	_destroyed_count = 0
	_demolition_points = 0
	_update_destruction_hud()
	_show_toast("Town restored")
	_update_lamp_lights.call_deferred()


func _update_lamp_lights() -> void:
	for lamp in $Lamps.get_children():
		var light := lamp.get_node_or_null("Light") as Light3D
		if light == null:
			continue
		var lamp_destroyed: bool = lamp.get(&"is_destroyed") == true
		light.visible = turn_on_lights and not lamp_destroyed
