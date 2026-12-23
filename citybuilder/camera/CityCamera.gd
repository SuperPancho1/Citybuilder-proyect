extends Camera2D

@export var pan_speed: float = 700.0
@export var zoom_step: float = 1.2
@export var min_zoom: float = 0.125
@export var max_zoom: float = 4.0

func _process(delta: float) -> void:
	var direction := Vector2.ZERO
	if Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP):
		direction.y -= 1.0
	if Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN):
		direction.y += 1.0
	if Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT):
		direction.x -= 1.0
	if Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT):
		direction.x += 1.0

	# Keep the speed consistent on screen at any zoom level.
	if direction != Vector2.ZERO:
		position += direction.normalized() * pan_speed * delta / zoom.x
		force_update_scroll()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			zoom_at_cursor(zoom.x * zoom_step)
			get_viewport().set_input_as_handled()
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			zoom_at_cursor(zoom.x / zoom_step)
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and Input.is_mouse_button_pressed(MOUSE_BUTTON_MIDDLE):
		position -= event.relative / zoom.x
		force_update_scroll()
		get_viewport().set_input_as_handled()

func zoom_at_cursor(target_zoom: float) -> void:
	var next_zoom := clampf(target_zoom, min_zoom, max_zoom)
	if is_equal_approx(next_zoom, zoom.x):
		return

	# Preserve the world point below the cursor while changing zoom.
	var world_before := get_global_mouse_position()
	zoom = Vector2.ONE * next_zoom
	force_update_scroll()
	position += world_before - get_global_mouse_position()
	force_update_scroll()
