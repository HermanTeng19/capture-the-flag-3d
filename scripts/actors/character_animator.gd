class_name CharacterAnimator
extends Node
## Drives articulated procedural animation on the exported Blender character rig:
## LegsPivot/LegL/LegR run cycle & velocity facing, UpperBodyPivot aim tracking
## & strafe tilt, WeaponPivot recoil kickback, and hit-flash shader overlay decay.

const SHADER_HIT_FLASH := "res://shaders/hit_flash.gdshader"

var model_root: Node3D
var legs_pivot: Node3D
var leg_l: Node3D
var leg_r: Node3D
var upper_body_pivot: Node3D
var weapon_pivot: Node3D
var muzzle_point: Node3D
var flag_mount_point: Node3D
var _default_muzzle_point: Node3D
var _custom_weapon_root: Node3D

var _upper_base_pos := Vector3(0.0, 0.86, 0.0)
var _weapon_base_pos := Vector3(0.26, 0.19, -0.24)
var _run_phase := 0.0
var _recoil_amount := 0.0
var _flash_amount := 0.0
var _legs_yaw := 0.0
var _upper_yaw := 0.0
var _dash_tilt := 0.0
var _meshes: Array[MeshInstance3D] = []
var _flash_mat: ShaderMaterial
var _fallback_muzzle: Node3D
var _fallback_flag_mount: Node3D


func bind_model(root: Node3D) -> void:
	model_root = root
	_meshes.clear()
	if model_root == null:
		return

	_set_visual_layer_and_collect_meshes(model_root, GameConstants.VIS_LAYER_ACTORS_VFX)

	legs_pivot = _find_node_recursive(model_root, "LegsPivot") as Node3D
	leg_l = _find_node_recursive(model_root, "LegL") as Node3D
	leg_r = _find_node_recursive(model_root, "LegR") as Node3D
	upper_body_pivot = _find_node_recursive(model_root, "UpperBodyPivot") as Node3D
	weapon_pivot = _find_node_recursive(model_root, "WeaponPivot") as Node3D
	muzzle_point = _find_node_recursive(model_root, "MuzzlePoint") as Node3D
	_default_muzzle_point = muzzle_point
	_custom_weapon_root = null
	flag_mount_point = _find_node_recursive(model_root, "FlagMountPoint") as Node3D

	if upper_body_pivot != null:
		_upper_base_pos = upper_body_pivot.position
	if weapon_pivot != null:
		_weapon_base_pos = weapon_pivot.position

	_setup_hit_flash_material()


func set_fallback_anchors(muzzle: Node3D, flag_mount: Node3D) -> void:
	_fallback_muzzle = muzzle
	_fallback_flag_mount = flag_mount


func equip_weapon_model(model_path: String) -> void:
	if weapon_pivot == null or not is_instance_valid(weapon_pivot):
		return

	if _custom_weapon_root != null and is_instance_valid(_custom_weapon_root):
		_custom_weapon_root.queue_free()
		_custom_weapon_root = null

	# Prune any freed mesh references before appending new weapon meshes
	var valid_meshes: Array[MeshInstance3D] = []
	for m in _meshes:
		if is_instance_valid(m):
			valid_meshes.append(m)
	_meshes = valid_meshes

	var loaded_custom := false
	if not model_path.is_empty() and ResourceLoader.exists(model_path):
		var packed := load(model_path) as PackedScene
		if packed != null:
			var inst := packed.instantiate() as Node3D
			if inst != null:
				inst.name = "CustomWeaponRoot"
				_custom_weapon_root = inst
				weapon_pivot.add_child(inst)
				_set_visual_layer_and_collect_meshes(inst, GameConstants.VIS_LAYER_ACTORS_VFX)
				if _flash_mat != null:
					_apply_flash_overlay_recursive(inst)
				var new_muzzle := _find_node_recursive(inst, "MuzzlePoint") as Node3D
				muzzle_point = new_muzzle if new_muzzle != null else _default_muzzle_point
				loaded_custom = true

	# Toggle built-in marker/hopper visibility so custom GLB cleanly replaces it
	for default_name in ["PaintballMarker", "PaintballHopper"]:
		var n := weapon_pivot.get_node_or_null(default_name) as Node3D
		if n != null:
			n.visible = not loaded_custom

	if not loaded_custom:
		muzzle_point = _default_muzzle_point


func _apply_flash_overlay_recursive(node: Node) -> void:
	if node is MeshInstance3D and _flash_mat != null:
		(node as MeshInstance3D).material_overlay = _flash_mat
	for child in node.get_children():
		_apply_flash_overlay_recursive(child)


func get_muzzle_position() -> Vector3:
	if muzzle_point != null and is_instance_valid(muzzle_point):
		return muzzle_point.global_position
	if _fallback_muzzle != null and is_instance_valid(_fallback_muzzle):
		return _fallback_muzzle.global_position
	if model_root != null:
		return model_root.global_position + Vector3(0.0, GameConstants.AIM_PLANE_Y, 0.0)
	return Vector3(0.0, GameConstants.AIM_PLANE_Y, 0.0)


func get_flag_mount_point() -> Node3D:
	if flag_mount_point != null and is_instance_valid(flag_mount_point):
		return flag_mount_point
	if _fallback_flag_mount != null and is_instance_valid(_fallback_flag_mount):
		return _fallback_flag_mount
	return model_root


func trigger_recoil(strength: float = 1.0) -> void:
	_recoil_amount = minf(1.2, _recoil_amount + 0.85 * strength)


func trigger_hit_flash(intensity: float = 1.0) -> void:
	_flash_amount = clampf(intensity, 0.0, 1.0)
	_apply_flash_param(_flash_amount)


func trigger_dash_tilt(amount: float = 1.0) -> void:
	_dash_tilt = clampf(amount, 0.0, 1.0)


func reset_visual_state() -> void:
	_recoil_amount = 0.0
	_flash_amount = 0.0
	_dash_tilt = 0.0
	_apply_flash_param(0.0)


func update_animation(delta: float, velocity: Vector3, aim_dir: Vector3, is_dashing: bool) -> void:
	if model_root == null:
		return

	var horiz_vel := Vector3(velocity.x, 0.0, velocity.z)
	var speed := horiz_vel.length()
	var speed_ratio := clampf(speed / GameConstants.MOVE_SPEED, 0.0, 1.6)

	var flat_aim := Vector3(aim_dir.x, 0.0, aim_dir.z)
	if flat_aim.length_squared() < 0.0001:
		flat_aim = Vector3.FORWARD
	else:
		flat_aim = flat_aim.normalized()

	var target_upper_yaw := atan2(-flat_aim.x, -flat_aim.z)
	_upper_yaw = lerp_angle(_upper_yaw, target_upper_yaw, 1.0 - exp(-20.0 * delta))

	var target_legs_yaw := _upper_yaw
	if speed > 0.45:
		var move_dir := horiz_vel / speed
		target_legs_yaw = atan2(-move_dir.x, -move_dir.z)
	_legs_yaw = lerp_angle(_legs_yaw, target_legs_yaw, 1.0 - exp(-14.0 * delta))

	# Leg swing cycle
	if speed > 0.2:
		_run_phase += delta * (9.5 + speed_ratio * 4.5)
	else:
		_run_phase = lerp_angle(_run_phase, 0.0, 1.0 - exp(-10.0 * delta))

	var swing_amp := clampf(speed_ratio, 0.0, 1.15) * (0.72 if not is_dashing else 0.92)
	var leg_swing := sin(_run_phase) * swing_amp

	if legs_pivot != null:
		legs_pivot.rotation.y = _legs_yaw
	if leg_l != null:
		leg_l.rotation.x = leg_swing
	if leg_r != null:
		leg_r.rotation.x = -leg_swing

	# Upper body aim tracking, bob, strafe & dash lean
	if upper_body_pivot != null:
		upper_body_pivot.rotation.y = _upper_yaw
		var bob := absf(sin(_run_phase)) * 0.045 * clampf(speed_ratio, 0.0, 1.0)
		upper_body_pivot.position.y = _upper_base_pos.y + bob

		var right_axis := Vector3(flat_aim.z, 0.0, -flat_aim.x) # cross(UP, flat_aim) -> wait: flat_aim.cross(UP) = (-z, 0, x)
		right_axis = Vector3(-flat_aim.z, 0.0, flat_aim.x)
		var strafe_speed := horiz_vel.dot(right_axis) / GameConstants.MOVE_SPEED
		var forward_speed := horiz_vel.dot(flat_aim) / GameConstants.MOVE_SPEED
		var target_roll := clampf(-strafe_speed * 0.14, -0.22, 0.22)
		var target_pitch := clampf(-forward_speed * 0.09 - _dash_tilt * 0.24, -0.35, 0.18)
		upper_body_pivot.rotation.z = lerpf(upper_body_pivot.rotation.z, target_roll, 1.0 - exp(-12.0 * delta))
		upper_body_pivot.rotation.x = lerpf(upper_body_pivot.rotation.x, target_pitch, 1.0 - exp(-12.0 * delta))

	_dash_tilt = maxf(0.0, _dash_tilt - delta * 4.5)

	# Weapon recoil kickback (+Z is backward in Godot character space)
	_recoil_amount = maxf(0.0, _recoil_amount - delta * 9.0)
	if weapon_pivot != null:
		weapon_pivot.position = _weapon_base_pos + Vector3(0.0, 0.02 * _recoil_amount, 0.12 * _recoil_amount)
		weapon_pivot.rotation.x = lerpf(weapon_pivot.rotation.x, 0.11 * _recoil_amount, 1.0 - exp(-28.0 * delta))

	# Hit flash decay
	if _flash_amount > 0.0:
		_flash_amount = maxf(0.0, _flash_amount - delta * 5.8)
		_apply_flash_param(_flash_amount)


func _setup_hit_flash_material() -> void:
	if not ResourceLoader.exists(SHADER_HIT_FLASH):
		return
	var sh := load(SHADER_HIT_FLASH) as Shader
	if sh == null:
		return
	_flash_mat = ShaderMaterial.new()
	_flash_mat.shader = sh
	_flash_mat.set_shader_parameter("flash_amount", 0.0)
	_flash_mat.set_shader_parameter("flash_color", Color(1.0, 1.0, 1.0, 1.0))
	for m in _meshes:
		m.material_overlay = _flash_mat


func _apply_flash_param(val: float) -> void:
	if _flash_mat != null:
		_flash_mat.set_shader_parameter("flash_amount", val)


func _set_visual_layer_and_collect_meshes(node: Node, layer_mask: int) -> void:
	if node is VisualInstance3D:
		(node as VisualInstance3D).layers = layer_mask
	if node is MeshInstance3D:
		_meshes.append(node as MeshInstance3D)
	for child in node.get_children():
		_set_visual_layer_and_collect_meshes(child, layer_mask)


func _find_node_recursive(node: Node, target_name: String) -> Node:
	if node.name == target_name:
		return node
	for child in node.get_children():
		var found := _find_node_recursive(child, target_name)
		if found != null:
			return found
	return null
