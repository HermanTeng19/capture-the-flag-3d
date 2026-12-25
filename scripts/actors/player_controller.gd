class_name PlayerController
extends Node
## Human player input driver attached as a child of a Combatant.
## Supports seamless full-keyboard play (WASD move, Arrow twin-stick aim+fire,
## Q/E 360° turn, J/Enter/F fire, Tab/L smart auto-aim toggle, Shift/Space/K dash,
## R/U reload), Mouse + WASD aiming on Layer 10 AimRaycastPlane, AND Brawl Stars-style
## multi-touch virtual joystick controls for iPhone, Android, and iPad.

signal control_mode_changed(is_keyboard: bool, auto_aim_enabled: bool)
signal touch_mode_changed(is_touch: bool)

enum ControlMode { KEYBOARD, MOUSE, TOUCH }

const SHADER_ENERGY_RING := "res://shaders/energy_ring.gdshader"
const TEX_RETICLE := "res://assets/textures/reticle.png"

const ROTATE_SPEED_RAD := 3.6
const AUTO_AIM_RANGE := 26.0
const AUTO_AIM_LEAD_WEIGHT := 0.35
const AUTO_AIM_SMOOTH := 16.0
const ARROW_MANUAL_HOLD_SEC := 0.45
const ROTATE_MANUAL_HOLD_SEC := 0.65
const KEYBOARD_LOOKAHEAD_DIST := 1.65
const TOUCH_LOOKAHEAD_DIST := 1.5
const TOUCH_MOUSE_SUPPRESS_MSEC := 650

const KEYBOARD_ACTIONS_SWITCH: PackedStringArray = [
	"aim_up",
	"aim_down",
	"aim_left",
	"aim_right",
	"aim_rotate_left",
	"aim_rotate_right",
	"toggle_auto_aim",
]
const KEYBOARD_MOVE_ACTIONS: PackedStringArray = [
	"move_up",
	"move_down",
	"move_left",
	"move_right",
]

var combatant: Combatant
var camera_rig: Node3D
var input_enabled := true

var _game_manager: Node = null
var _control_mode: int = ControlMode.KEYBOARD
var _auto_aim_enabled: bool = true
var _manual_aim_hold: float = 0.0
var _move_dir: Vector3 = Vector3.ZERO

# Touch virtual control state
var _last_touch_msec: int = -10000
var _touch_move_vec: Vector2 = Vector2.ZERO
var _touch_aim_vec: Vector2 = Vector2.ZERO
var _touch_aim_firing: bool = false
var _touch_quick_firing: bool = false

var _ground_ring: MeshInstance3D
var _reticle_node: MeshInstance3D
var _aim_world_pos := Vector3(0.0, GameConstants.AIM_PLANE_Y, 0.0)


func _ready() -> void:
	if _should_start_in_touch_mode():
		_control_mode = ControlMode.TOUCH
		_auto_aim_enabled = true

	combatant = get_parent() as Combatant
	if combatant != null:
		_aim_world_pos = combatant.global_position + combatant.get_aim_direction() * 6.5
		_aim_world_pos.y = GameConstants.AIM_PLANE_Y
		_build_ground_ring()
		_build_world_reticle()
		combatant.fired_shot.connect(_on_player_fired)

	touch_mode_changed.emit(_control_mode == ControlMode.TOUCH)
	control_mode_changed.emit(_control_mode == ControlMode.KEYBOARD, _auto_aim_enabled)


func set_camera_rig(rig: Node3D) -> void:
	camera_rig = rig


func set_game_manager(gm: Node) -> void:
	_game_manager = gm


func set_input_enabled(enabled: bool) -> void:
	input_enabled = enabled
	if not enabled:
		_move_dir = Vector3.ZERO
		_touch_move_vec = Vector2.ZERO
		_touch_aim_vec = Vector2.ZERO
		_touch_aim_firing = false
		_touch_quick_firing = false
		if combatant != null:
			combatant.set_move_input(Vector3.ZERO)


func is_keyboard_mode() -> bool:
	return _control_mode == ControlMode.KEYBOARD


func is_touch_mode() -> bool:
	return _control_mode == ControlMode.TOUCH


func get_control_mode_name() -> String:
	match _control_mode:
		ControlMode.TOUCH:
			return "TOUCH"
		ControlMode.MOUSE:
			return "MOUSE"
		_:
			return "KEYBOARD"


func is_auto_aim_enabled() -> bool:
	return _auto_aim_enabled


func set_auto_aim_enabled(enabled: bool) -> void:
	if _auto_aim_enabled == enabled:
		return
	_auto_aim_enabled = enabled
	control_mode_changed.emit(_control_mode == ControlMode.KEYBOARD, _auto_aim_enabled)


func get_aim_world_pos() -> Vector3:
	return _aim_world_pos


# ---------------------------------------------------------------------------
# Public Multi-Touch API (for TouchControls & automated tests)
# ---------------------------------------------------------------------------

func set_touch_mode(enabled: bool) -> void:
	if enabled:
		_last_touch_msec = Time.get_ticks_msec()
		_set_control_mode(ControlMode.TOUCH)
	elif _control_mode == ControlMode.TOUCH:
		_touch_move_vec = Vector2.ZERO
		_touch_aim_vec = Vector2.ZERO
		_touch_aim_firing = false
		_touch_quick_firing = false
		_set_control_mode(ControlMode.KEYBOARD)


func set_touch_move_vector(vec_xz: Vector2) -> void:
	_last_touch_msec = Time.get_ticks_msec()
	_set_control_mode(ControlMode.TOUCH)
	_touch_move_vec = vec_xz.limit_length(1.0)


func set_touch_aim_vector(vec_xz: Vector2, is_firing: bool) -> void:
	_last_touch_msec = Time.get_ticks_msec()
	_set_control_mode(ControlMode.TOUCH)
	_touch_aim_vec = vec_xz.limit_length(1.0)
	_touch_aim_firing = is_firing


func set_touch_quick_fire(firing: bool) -> void:
	_last_touch_msec = Time.get_ticks_msec()
	_set_control_mode(ControlMode.TOUCH)
	_touch_quick_firing = firing


func trigger_touch_dash() -> void:
	_last_touch_msec = Time.get_ticks_msec()
	_set_control_mode(ControlMode.TOUCH)
	if combatant != null and input_enabled and combatant.is_alive:
		combatant.try_dash()


func trigger_touch_reload() -> void:
	_last_touch_msec = Time.get_ticks_msec()
	_set_control_mode(ControlMode.TOUCH)
	if combatant != null and input_enabled and combatant.is_alive:
		combatant.try_reload()


func toggle_touch_auto_aim() -> void:
	_last_touch_msec = Time.get_ticks_msec()
	_set_control_mode(ControlMode.TOUCH)
	_auto_aim_enabled = not _auto_aim_enabled
	AudioManager.play_ui_click()
	control_mode_changed.emit(false, _auto_aim_enabled)


func _exit_tree() -> void:
	if _reticle_node != null and is_instance_valid(_reticle_node):
		_reticle_node.queue_free()


func _unhandled_input(event: InputEvent) -> void:
	if not input_enabled or _game_manager == null or not _game_manager.has_method("try_select_player_weapon"):
		return
	if event is InputEventKey:
		var ke := event as InputEventKey
		if ke.pressed and not ke.echo:
			var idx := -1
			match ke.physical_keycode:
				KEY_1: idx = 0
				KEY_2: idx = 1
				KEY_3: idx = 2
				KEY_4: idx = 3
			if idx >= 0 and idx < GameConstants.WEAPON_ORDER.size():
				_game_manager.call("try_select_player_weapon", GameConstants.WEAPON_ORDER[idx])


func _input(event: InputEvent) -> void:
	if not input_enabled:
		return

	# Real touchscreen events always activate TOUCH mode and stamp suppression window
	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		_last_touch_msec = Time.get_ticks_msec()
		_set_control_mode(ControlMode.TOUCH)
		return

	# Ignore emulated mouse events synthesized from touch (fixes iOS Safari/Android Chrome conflict)
	if event is InputEventMouseMotion:
		if _is_suppressed_mouse_event(event):
			return
		if (event as InputEventMouseMotion).relative.length_squared() > 9.0:
			_set_control_mode(ControlMode.MOUSE)
	elif event is InputEventMouseButton:
		if _is_suppressed_mouse_event(event):
			return
		_set_control_mode(ControlMode.MOUSE)
	elif event is InputEventKey:
		var ke := event as InputEventKey
		if ke.pressed and not ke.echo:
			for action_name in KEYBOARD_ACTIONS_SWITCH:
				if ke.is_action_pressed(action_name):
					_set_control_mode(ControlMode.KEYBOARD)
					return
			if ke.is_action_pressed("fire"):
				_set_control_mode(ControlMode.KEYBOARD)
				return
			# Allow physical keyboard (e.g. iPad Magic Keyboard) to exit TOUCH mode cleanly
			if _control_mode == ControlMode.TOUCH:
				for move_action in KEYBOARD_MOVE_ACTIONS:
					if ke.is_action_pressed(move_action):
						_set_control_mode(ControlMode.KEYBOARD)
						return


func _is_suppressed_mouse_event(event: InputEvent) -> bool:
	if event.device == InputEvent.DEVICE_ID_EMULATION:
		return true
	if (Time.get_ticks_msec() - _last_touch_msec) < TOUCH_MOUSE_SUPPRESS_MSEC:
		return true
	return false


func _should_start_in_touch_mode() -> bool:
	if GameConstants.is_touch_preview_requested():
		return true
	if GameConstants.is_mobile_platform():
		return true
	if DisplayServer.is_touchscreen_available():
		return true
	if OS.has_feature("web") and Engine.has_singleton("JavaScriptBridge"):
		var res: Variant = JavaScriptBridge.eval("window.location.search.indexOf('touch=1') !== -1")
		if res is bool and res:
			return true
	return false


func _process(delta: float) -> void:
	if combatant == null:
		return

	var alive := combatant.is_alive
	if _ground_ring != null:
		_ground_ring.visible = alive
	if _reticle_node != null:
		_reticle_node.visible = alive and input_enabled

	if not alive or not input_enabled:
		_move_dir = Vector3.ZERO
		combatant.set_move_input(Vector3.ZERO)
		return

	# Detect synthetic Input.action_press(...) calls on keyboard aim/rotate/toggle actions
	if _control_mode != ControlMode.KEYBOARD and _any_keyboard_aim_action_active():
		_set_control_mode(ControlMode.KEYBOARD)

	if _control_mode == ControlMode.TOUCH:
		_update_movement_touch()
		_update_aim_touch(delta)
		_update_ground_ring_and_reticle(delta)
		return

	_update_movement_input()

	if _control_mode == ControlMode.KEYBOARD:
		_update_aim_keyboard(delta)
	else:
		_update_aim_from_mouse()

	_update_ground_ring_and_reticle(delta)

	if Input.is_action_just_pressed("dash"):
		combatant.try_dash()
	if Input.is_action_just_pressed("reload"):
		combatant.try_reload()
	if Input.is_action_pressed("fire"):
		combatant.try_fire()


func _set_control_mode(mode: int) -> void:
	if _control_mode == mode:
		return
	var was_touch := (_control_mode == ControlMode.TOUCH)
	_control_mode = mode
	var is_touch := (_control_mode == ControlMode.TOUCH)
	if was_touch and not is_touch:
		_touch_move_vec = Vector2.ZERO
		_touch_aim_vec = Vector2.ZERO
		_touch_aim_firing = false
		_touch_quick_firing = false
	if was_touch != is_touch:
		touch_mode_changed.emit(is_touch)
	control_mode_changed.emit(_control_mode == ControlMode.KEYBOARD, _auto_aim_enabled)


func _any_keyboard_aim_action_active() -> bool:
	for action_name in KEYBOARD_ACTIONS_SWITCH:
		if Input.is_action_pressed(action_name) or Input.is_action_just_pressed(action_name):
			return true
	return false


func _update_movement_input() -> void:
	var input_vec := Vector2.ZERO
	input_vec.x = Input.get_axis("move_left", "move_right")
	input_vec.y = Input.get_axis("move_up", "move_down")
	var move_dir := Vector3(input_vec.x, 0.0, input_vec.y)
	if move_dir.length_squared() > 1.0:
		move_dir = move_dir.normalized()
	_move_dir = move_dir
	combatant.set_move_input(move_dir)


func _update_movement_touch() -> void:
	var move_dir := Vector3(_touch_move_vec.x, 0.0, _touch_move_vec.y)
	if move_dir.length_squared() > 1.0:
		move_dir = move_dir.normalized()
	_move_dir = move_dir
	combatant.set_move_input(move_dir)


func _update_aim_touch(delta: float) -> void:
	if _manual_aim_hold > 0.0:
		_manual_aim_hold = maxf(0.0, _manual_aim_hold - delta)

	var aim_dir := combatant.get_aim_direction()

	# Priority 1: Manual right-stick aim (+ continuous auto-fire while held)
	if _touch_aim_vec.length_squared() > 0.04:
		aim_dir = Vector3(_touch_aim_vec.x, 0.0, _touch_aim_vec.y).normalized()
		combatant.set_aim_direction(aim_dir)
		_manual_aim_hold = ARROW_MANUAL_HOLD_SEC
		_aim_world_pos = combatant.global_position + aim_dir * 7.5
		_aim_world_pos.y = GameConstants.AIM_PLANE_Y
		if _touch_aim_firing:
			combatant.try_fire()
		_apply_lookahead(aim_dir, TOUCH_LOOKAHEAD_DIST)
		return

	# Priority 2: Smart Auto-Aim (used on quick-fire tap or passive idle lock)
	if _auto_aim_enabled and (_touch_quick_firing or _manual_aim_hold <= 0.0):
		var locked := _apply_smart_auto_aim(delta, _touch_quick_firing)
		if locked:
			aim_dir = combatant.get_aim_direction()
			if _touch_quick_firing:
				combatant.try_fire()
			_apply_lookahead(aim_dir, TOUCH_LOOKAHEAD_DIST)
			return

	# Fallback alignment to analog movement direction
	if _move_dir.length_squared() > 0.04 and _manual_aim_hold <= 0.0:
		var move_norm := _move_dir.normalized()
		var curr_yaw := atan2(-aim_dir.x, -aim_dir.z)
		var target_yaw := atan2(-move_norm.x, -move_norm.z)
		var blended_yaw := lerp_angle(curr_yaw, target_yaw, 1.0 - exp(-12.0 * delta))
		aim_dir = Vector3(-sin(blended_yaw), 0.0, -cos(blended_yaw)).normalized()
		combatant.set_aim_direction(aim_dir)

	_aim_world_pos = combatant.global_position + aim_dir * 6.5
	_aim_world_pos.y = GameConstants.AIM_PLANE_Y

	if _touch_quick_firing:
		combatant.try_fire()
	_apply_lookahead(aim_dir, TOUCH_LOOKAHEAD_DIST)


func _update_aim_keyboard(delta: float) -> void:
	if Input.is_action_just_pressed("toggle_auto_aim"):
		_auto_aim_enabled = not _auto_aim_enabled
		AudioManager.play_ui_click()
		control_mode_changed.emit(true, _auto_aim_enabled)

	if _manual_aim_hold > 0.0:
		_manual_aim_hold = maxf(0.0, _manual_aim_hold - delta)

	var aim_dir := combatant.get_aim_direction()

	# Priority 1: Twin-stick Arrow Keys (8-way aim + auto-fire while held)
	var arrow_vec := Vector2(
		Input.get_axis("aim_left", "aim_right"),
		Input.get_axis("aim_up", "aim_down")
	)
	if arrow_vec.length_squared() > 0.04:
		aim_dir = Vector3(arrow_vec.x, 0.0, arrow_vec.y).normalized()
		combatant.set_aim_direction(aim_dir)
		_manual_aim_hold = ARROW_MANUAL_HOLD_SEC
		_aim_world_pos = combatant.global_position + aim_dir * 7.5
		_aim_world_pos.y = GameConstants.AIM_PLANE_Y
		combatant.try_fire()
		_apply_lookahead(aim_dir, KEYBOARD_LOOKAHEAD_DIST)
		return

	# Priority 2: Fine 360-degree turn (Q CCW/left, E CW/right)
	var rot_input := Input.get_axis("aim_rotate_right", "aim_rotate_left")
	if absf(rot_input) > 0.01:
		aim_dir = aim_dir.rotated(Vector3.UP, rot_input * ROTATE_SPEED_RAD * delta).normalized()
		combatant.set_aim_direction(aim_dir)
		_manual_aim_hold = ROTATE_MANUAL_HOLD_SEC
		_aim_world_pos = combatant.global_position + aim_dir * 7.5
		_aim_world_pos.y = GameConstants.AIM_PLANE_Y
		_apply_lookahead(aim_dir, KEYBOARD_LOOKAHEAD_DIST)
		return

	# Priority 3: Smart Auto-Aim toward nearest visible enemy (with mild velocity lead)
	if _auto_aim_enabled and _manual_aim_hold <= 0.0:
		if _apply_smart_auto_aim(delta, false):
			_apply_lookahead(combatant.get_aim_direction(), KEYBOARD_LOOKAHEAD_DIST)
			return

	# Fallback when no enemy locked: align with WASD movement direction
	if _move_dir.length_squared() > 0.04 and _manual_aim_hold <= 0.0:
		var move_norm := _move_dir.normalized()
		var curr_yaw := atan2(-aim_dir.x, -aim_dir.z)
		var target_yaw := atan2(-move_norm.x, -move_norm.z)
		var blended_yaw := lerp_angle(curr_yaw, target_yaw, 1.0 - exp(-12.0 * delta))
		aim_dir = Vector3(-sin(blended_yaw), 0.0, -cos(blended_yaw)).normalized()
		combatant.set_aim_direction(aim_dir)
		_aim_world_pos = combatant.global_position + aim_dir * 6.5
		_aim_world_pos.y = GameConstants.AIM_PLANE_Y
	else:
		_aim_world_pos = combatant.global_position + aim_dir * 6.5
		_aim_world_pos.y = GameConstants.AIM_PLANE_Y

	_apply_lookahead(aim_dir, KEYBOARD_LOOKAHEAD_DIST)


func _apply_smart_auto_aim(delta: float, snap_instant: bool) -> bool:
	var target := _find_closest_visible_enemy()
	if target == null:
		return false
	var aim_dir := combatant.get_aim_direction()
	var dist := combatant.global_position.distance_to(target.global_position)
	var lead_time := (dist / GameConstants.PAINTBALL_SPEED) * AUTO_AIM_LEAD_WEIGHT
	var lead_pos := target.global_position
	if target is CharacterBody3D:
		var tv := (target as CharacterBody3D).velocity
		lead_pos += Vector3(tv.x, 0.0, tv.z) * lead_time
	var to_enemy := lead_pos - combatant.global_position
	to_enemy.y = 0.0
	if to_enemy.length_squared() <= 0.04:
		return false
	var desired := to_enemy.normalized()
	if snap_instant:
		aim_dir = desired
	else:
		var curr_yaw := atan2(-aim_dir.x, -aim_dir.z)
		var target_yaw := atan2(-desired.x, -desired.z)
		var blended_yaw := lerp_angle(curr_yaw, target_yaw, 1.0 - exp(-AUTO_AIM_SMOOTH * delta))
		aim_dir = Vector3(-sin(blended_yaw), 0.0, -cos(blended_yaw)).normalized()
	combatant.set_aim_direction(aim_dir)
	_aim_world_pos = Vector3(lead_pos.x, GameConstants.AIM_PLANE_Y, lead_pos.z)
	return true


func _apply_lookahead(aim_dir: Vector3, distance: float) -> void:
	if camera_rig != null and camera_rig.has_method("set_aim_lookahead"):
		camera_rig.set_aim_lookahead(Vector2(aim_dir.x, aim_dir.z) * distance)


func _find_closest_visible_enemy() -> Node3D:
	if _game_manager == null or combatant == null:
		return null
	var enemy_team := GameConstants.get_opposite_team(combatant.team)
	var enemies: Array = []
	if _game_manager.has_method("get_combatants"):
		enemies = _game_manager.call("get_combatants", enemy_team)
	elif enemy_team == GameConstants.Team.CRIMSON and "crimson_units" in _game_manager:
		enemies = _game_manager.get("crimson_units")
	elif enemy_team == GameConstants.Team.AZURE and "azure_units" in _game_manager:
		enemies = _game_manager.get("azure_units")

	var space_state := combatant.get_world_3d().direct_space_state
	var origin := combatant.global_position + Vector3(0.0, GameConstants.AIM_PLANE_Y, 0.0)
	var best: Node3D = null
	var best_dist := AUTO_AIM_RANGE

	for e in enemies:
		if e == null or not is_instance_valid(e) or not (e is Node3D):
			continue
		if "is_alive" in e and not bool(e.get("is_alive")):
			continue
		var enemy_node := e as Node3D
		var dist := combatant.global_position.distance_to(enemy_node.global_position)
		if dist > best_dist:
			continue
		if space_state != null:
			var target_pt := enemy_node.global_position + Vector3(0.0, GameConstants.AIM_PLANE_Y, 0.0)
			var query := PhysicsRayQueryParameters3D.create(origin, target_pt, GameConstants.MASK_LOS_BLOCKERS)
			var hit := space_state.intersect_ray(query)
			if not hit.is_empty():
				continue
		best_dist = dist
		best = enemy_node

	return best


func _update_aim_from_mouse() -> void:
	var vp := get_viewport()
	if vp == null:
		return
	var cam := vp.get_camera_3d()
	if cam == null:
		return

	var mouse_pos := vp.get_mouse_position()
	var ray_origin := cam.project_ray_origin(mouse_pos)
	var ray_dir := cam.project_ray_normal(mouse_pos)

	var hit_point: Variant = null
	var space_state := combatant.get_world_3d().direct_space_state
	if space_state != null:
		var query := PhysicsRayQueryParameters3D.create(
			ray_origin,
			ray_origin + ray_dir * 200.0,
			GameConstants.LAYER_AIM_RAYCAST_PLANE
		)
		var res := space_state.intersect_ray(query)
		if not res.is_empty():
			hit_point = res.position

	if hit_point == null:
		# Mathematical horizontal plane fallback at Y = AIM_PLANE_Y
		var aim_plane := Plane(Vector3.UP, GameConstants.AIM_PLANE_Y)
		var intersect: Variant = aim_plane.intersects_ray(ray_origin, ray_dir)
		if intersect != null:
			hit_point = intersect

	if hit_point is Vector3:
		_aim_world_pos = hit_point as Vector3
		var to_aim := _aim_world_pos - combatant.global_position
		to_aim.y = 0.0
		if to_aim.length_squared() > 0.04:
			combatant.set_aim_direction(to_aim.normalized())
		if camera_rig != null and camera_rig.has_method("set_aim_lookahead"):
			var offset := Vector2(to_aim.x, to_aim.z) * 0.22
			camera_rig.set_aim_lookahead(offset)


func _update_ground_ring_and_reticle(_delta: float) -> void:
	var aim_dir := combatant.get_aim_direction()
	if _ground_ring != null:
		var yaw := atan2(-aim_dir.x, -aim_dir.z)
		_ground_ring.rotation.y = yaw
		_ground_ring.position = Vector3(0.0, 0.04, 0.0)

	if _reticle_node != null and is_instance_valid(_reticle_node) and _reticle_node.is_inside_tree():
		_reticle_node.global_position = Vector3(_aim_world_pos.x, 0.14, _aim_world_pos.z)


func _build_ground_ring() -> void:
	_ground_ring = MeshInstance3D.new()
	_ground_ring.name = "PlayerCyanRing"
	var plane := PlaneMesh.new()
	plane.size = Vector2(2.35, 2.35)
	_ground_ring.mesh = plane
	_ground_ring.position = Vector3(0.0, 0.04, 0.0)
	_ground_ring.layers = GameConstants.VIS_LAYER_ACTORS_VFX
	_ground_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	if ResourceLoader.exists(SHADER_ENERGY_RING):
		var sh := load(SHADER_ENERGY_RING) as Shader
		if sh != null:
			var sm := ShaderMaterial.new()
			sm.shader = sh
			sm.set_shader_parameter("ring_color", GameConstants.COLOR_AZURE_ACCENT)
			sm.set_shader_parameter("emission_strength", 2.5)
			sm.set_shader_parameter("pulse_speed", 3.2)
			sm.set_shader_parameter("show_chevron", true)
			_ground_ring.material_override = sm
			combatant.add_child.call_deferred(_ground_ring)
			return

	var fb := StandardMaterial3D.new()
	fb.albedo_color = GameConstants.COLOR_AZURE_ACCENT
	fb.emission_enabled = true
	fb.emission = GameConstants.COLOR_AZURE_ACCENT
	fb.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ground_ring.material_override = fb
	combatant.add_child.call_deferred(_ground_ring)


func _build_world_reticle() -> void:
	_reticle_node = MeshInstance3D.new()
	_reticle_node.name = "AimReticle"
	var plane := PlaneMesh.new()
	plane.size = Vector2(1.45, 1.45)
	_reticle_node.mesh = plane
	_reticle_node.layers = GameConstants.VIS_LAYER_ACTORS_VFX
	_reticle_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = GameConstants.COLOR_AZURE_ACCENT
	mat.no_depth_test = true
	mat.render_priority = 10
	if ResourceLoader.exists(TEX_RETICLE):
		var tex := load(TEX_RETICLE) as Texture2D
		if tex != null:
			mat.albedo_texture = tex
	_reticle_node.material_override = mat

	# Add to scene root / parent so it doesn't rotate/translate with player
	combatant.get_parent().call_deferred("add_child", _reticle_node)


func _on_player_fired(_muzzle_pos: Vector3, _aim_dir: Vector3) -> void:
	if camera_rig != null and camera_rig.has_method("add_trauma"):
		var shake := 0.085
		if combatant != null and not combatant.weapon_cfg.is_empty():
			shake = float(combatant.weapon_cfg.get("camera_shake", 0.085))
		camera_rig.add_trauma(shake)
