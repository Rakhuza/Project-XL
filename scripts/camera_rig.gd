extends Node3D
## Câmera isométrica que segue o líder. Q/E giram, roda do mouse dá zoom.
## Continua funcionando com o jogo pausado.

var follow_target = null
var yaw := 45.0
var pitch := 55.0
var distance := 24.0
var min_distance := 8.0
var max_distance := 45.0
var rotate_speed := 90.0
var camera: Camera3D


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	camera = Camera3D.new()
	camera.fov = 40.0
	add_child(camera)
	camera.current = true
	_apply()


func _process(delta: float) -> void:
	if Input.is_key_pressed(KEY_Q):
		yaw += rotate_speed * delta
	if Input.is_key_pressed(KEY_E):
		yaw -= rotate_speed * delta
	if follow_target != null and is_instance_valid(follow_target):
		global_position = global_position.lerp(follow_target.global_position, clampf(delta * 6.0, 0.0, 1.0))
	_apply()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			distance = maxf(min_distance, distance - 2.0)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			distance = minf(max_distance, distance + 2.0)


func snap_to_target() -> void:
	if follow_target != null and is_instance_valid(follow_target):
		global_position = follow_target.global_position
		_apply()


func _apply() -> void:
	rotation_degrees = Vector3(0.0, yaw, 0.0)
	var p := deg_to_rad(pitch)
	camera.position = Vector3(0.0, sin(p) * distance, cos(p) * distance)
	camera.look_at(global_position, Vector3.UP)
