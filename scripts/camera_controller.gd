extends Camera2D
## Pan with WASD / arrow keys or middle-mouse drag. Zoom with the mouse wheel.

const PAN_SPEED := 700.0
const ZOOM_STEP := 1.12
const ZOOM_MIN := 0.35
const ZOOM_MAX := 2.5

var bounds := Rect2()   # world-space area the camera center may move in
var _panning := false


func _process(delta: float) -> void:
	var dir := Vector2.ZERO
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		dir.x -= 1
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		dir.x += 1
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		dir.y -= 1
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		dir.y += 1
	if dir != Vector2.ZERO:
		position += dir.normalized() * PAN_SPEED * delta / zoom.x
		_clamp()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_MIDDLE:
			_panning = event.pressed
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_zoom_at(event.position, ZOOM_STEP)
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_zoom_at(event.position, 1.0 / ZOOM_STEP)
	elif event is InputEventMouseMotion and _panning:
		position -= event.relative / zoom.x
		_clamp()


## Zoom while keeping the point under the mouse in place.
func _zoom_at(screen_pos: Vector2, factor: float) -> void:
	var half := get_viewport_rect().size * 0.5
	var world_before := position + (screen_pos - half) / zoom.x
	var z := clampf(zoom.x * factor, ZOOM_MIN, ZOOM_MAX)
	zoom = Vector2(z, z)
	position = world_before - (screen_pos - half) / z
	_clamp()


func _clamp() -> void:
	if bounds.size == Vector2.ZERO:
		return
	position = position.clamp(bounds.position, bounds.end)
