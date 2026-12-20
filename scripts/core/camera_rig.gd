class_name CameraRig
extends Node3D
## Smooth top-down competitive camera rig:
## 53 deg pitch, 40 deg FOV, tracks the human player with subtle mouse look-ahead,
## soft arena bounds clamping, and trauma-based screen shake.

const CAMERA_DISTANCE := 28.5
const FOLLOW_SMOOTH := 7.5
const LOOKAHEAD_SMOOTH := 8.0
const SHAKE_DECAY := 2.4
const SHAKE_MAX_OFFSET := 0.85
const SHAKE_MAX_ROLL_DEG := 1.4
const CLAMP_MARGIN_X := 11.5
const CLAMP_MARGIN_Z := 7.5

var camera: Camera3D
var _target: Node3D
var _lookahead_target := Vector2.ZERO
var _lookahead_current := Vector2.ZERO
var _trauma := 0.0
var _shake_time := 0.0
var _rig_pos := Vector3.ZERO
var _current_distance := CAMERA_DISTANCE
var _base_offset := Vector3.ZERO


func _ready() -> void:
	_setup_camera()
	_rig_pos = global_position


func _setup_camera() -> void:
	camera = get_node_or_null("Camera3D") as Camera3D
	if camera == null:
		camera = Camera3D.new()
		camera.name = "Camera3D"
		add_child(camera)

	camera.fov = GameConstants.CAMERA_FOV_DEG
	camera.near = 0.5
	camera.far = 220.0
	camera.current = true

	var pitch_rad := deg_to_rad(GameConstants.CAMERA_PITCH_DEG)
	var height := -sin(pitch_rad) * CAMERA_DISTANCE
	var back_z := cos(pitch_rad) * CAMERA_DISTANCE
	_base_offset = Vector3(0.0, height, back_z)
	camera.position = _base_offset
	camera.rotation_degrees = Vector3(GameConstants.CAMERA_PITCH_DEG, 0.0, 0.0)


func set_target(target_node: Node3D, snap: bool = false) -> void:
	_target = target_node
	if _target != null and snap:
		_rig_pos = _compute_clamped_focus(_target.global_position, Vector2.ZERO)
		global_position = _rig_pos


func set_aim_lookahead(offset_xz: Vector2) -> void:
	_lookahead_target = offset_xz.limit_length(GameConstants.CAMERA_LOOKAHEAD_MAX)


func add_trauma(amount: float) -> void:
	_trauma = clampf(_trauma + amount, 0.0, 1.0)


func get_camera() -> Camera3D:
	return camera


func _process(delta: float) -> void:
	if camera == null:
		return

	_lookahead_current = _lookahead_current.lerp(_lookahead_target, 1.0 - exp(-LOOKAHEAD_SMOOTH * delta))

	var focus_pos := Vector3.ZERO
	if _target != null and is_instance_valid(_target):
		focus_pos = _target.global_position

	var desired := _compute_clamped_focus(focus_pos, _lookahead_current)
	_rig_pos = _rig_pos.lerp(desired, 1.0 - exp(-FOLLOW_SMOOTH * delta))
	global_position = _rig_pos

	# Adapt camera distance gently to viewport aspect ratio (4:3 iPad <-> 16:9 <-> 20:9 phone)
	var vp := get_viewport()
	if vp != null:
		var vp_size := vp.get_visible_rect().size
		var aspect := vp_size.x / maxf(1.0, vp_size.y)
		var target_dist := CAMERA_DISTANCE
		if aspect <= 1.45:
			target_dist = 31.8
		elif aspect < 1.777:
			target_dist = lerpf(31.8, CAMERA_DISTANCE, (aspect - 1.45) / (1.777 - 1.45))
		elif aspect <= 2.0:
			target_dist = lerpf(CAMERA_DISTANCE, 26.5, (aspect - 1.777) / (2.0 - 1.777))
		else:
			target_dist = 26.5
		_current_distance = lerpf(_current_distance, target_dist, 1.0 - exp(-6.0 * delta))
		var pitch_rad := deg_to_rad(GameConstants.CAMERA_PITCH_DEG)
		_base_offset = Vector3(0.0, -sin(pitch_rad) * _current_distance, cos(pitch_rad) * _current_distance)

	# Trauma-based smooth screen shake
	_trauma = maxf(0.0, _trauma - SHAKE_DECAY * delta)
	_shake_time += delta * 34.0
	var shake := _trauma * _trauma
	var ox := sin(_shake_time * 1.13) * cos(_shake_time * 0.47) * SHAKE_MAX_OFFSET * shake
	var oy := sin(_shake_time * 1.71 + 1.2) * SHAKE_MAX_OFFSET * 0.65 * shake
	var oz := cos(_shake_time * 1.37 + 0.5) * SHAKE_MAX_OFFSET * 0.45 * shake
	var roll := sin(_shake_time * 1.93) * SHAKE_MAX_ROLL_DEG * shake

	camera.position = _base_offset + Vector3(ox, oy, oz)
	camera.rotation_degrees = Vector3(GameConstants.CAMERA_PITCH_DEG, 0.0, roll)


func _compute_clamped_focus(world_pos: Vector3, lookahead: Vector2) -> Vector3:
	var x := clampf(world_pos.x + lookahead.x, -CLAMP_MARGIN_X, CLAMP_MARGIN_X)
	var z := clampf(world_pos.z + lookahead.y, -CLAMP_MARGIN_Z, CLAMP_MARGIN_Z)
	return Vector3(x, 0.0, z)
