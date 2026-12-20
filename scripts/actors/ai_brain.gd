class_name AIBrain
extends Node
## Tactical CTF AI bot controller driving a Combatant over the baked NavMesh.
## Supports dynamic role execution (ATTACKER, DEFENDER, SUPPORT), flank lane routing,
## LOS raycast firing checks, target velocity lead (0.65), lateral cover strafing,
## tactical dash under fire, friendly anti-clumping separation, and stuck recovery.

const REPATH_INTERVAL := 0.28
const STUCK_TIME_THRESHOLD := 1.15
const SEPARATION_RADIUS := 2.4
const SHOOT_RANGE := 26.0
const ENGAGE_STRAFE_SPEED := 0.72

var combatant: Combatant
var nav_agent: NavigationAgent3D
var game_manager: Node
var role: int = GameConstants.AIRole.ATTACKER
var flank_lane: float = 1.0 # -1 north (-Z), +1 south (+Z)
var ai_enabled := true

var _repath_timer := 0.0
var _strafe_timer := 0.0
var _strafe_sign := 1.0
var _stuck_timer := 0.0
var _last_pos := Vector3.ZERO
var _last_seen_hp := GameConstants.MAX_HP
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	combatant = get_parent() as Combatant
	flank_lane = -1.0 if _rng.randf() < 0.5 else 1.0
	_repath_timer = _rng.randf_range(0.05, 0.22)
	_strafe_timer = _rng.randf_range(0.6, 1.4)
	_strafe_sign = -1.0 if _rng.randf() < 0.5 else 1.0
	_ensure_nav_agent()
	if combatant != null:
		_last_pos = combatant.global_position
		_last_seen_hp = combatant.hp


func setup(p_game_manager: Node, p_role: int = GameConstants.AIRole.ATTACKER, p_flank_lane: float = 1.0) -> void:
	game_manager = p_game_manager
	role = p_role
	flank_lane = -1.0 if p_flank_lane < 0.0 else 1.0
	_ensure_nav_agent()


func set_role(new_role: int) -> void:
	role = new_role


func set_enabled(enabled: bool) -> void:
	ai_enabled = enabled
	if not enabled and combatant != null:
		combatant.set_move_input(Vector3.ZERO)


func _ensure_nav_agent() -> void:
	if combatant == null:
		return
	nav_agent = combatant.get_node_or_null("NavigationAgent3D") as NavigationAgent3D
	if nav_agent == null:
		nav_agent = NavigationAgent3D.new()
		nav_agent.name = "NavigationAgent3D"
		combatant.add_child.call_deferred(nav_agent)
	nav_agent.path_desired_distance = 0.85
	nav_agent.target_desired_distance = 1.0
	nav_agent.radius = 0.55
	nav_agent.height = 1.8
	nav_agent.avoidance_enabled = false


func _physics_process(delta: float) -> void:
	if not ai_enabled or combatant == null or not combatant.is_alive or game_manager == null:
		return

	_ensure_nav_agent()
	if nav_agent == null or not nav_agent.is_inside_tree():
		return
	_repath_timer -= delta
	_strafe_timer -= delta

	if _strafe_timer <= 0.0:
		_strafe_timer = _rng.randf_range(0.7, 1.55)
		_strafe_sign = -_strafe_sign

	# Tactical dash when recently hit
	if combatant.hp < _last_seen_hp:
		_last_seen_hp = combatant.hp
		if _rng.randf() < 0.45 and combatant.dash_cooldown_remaining <= 0.0:
			var evade_dir := Vector3(-combatant.get_aim_direction().z, 0.0, combatant.get_aim_direction().x) * _strafe_sign
			combatant.try_dash(evade_dir)
	else:
		_last_seen_hp = combatant.hp

	# Select navigation objective
	if _repath_timer <= 0.0:
		_repath_timer = REPATH_INTERVAL
		var target_pos := _choose_objective_position()
		nav_agent.target_position = GameConstants.clamp_to_playable_field(target_pos, 1.2, 1.2)

	# Compute movement vector along NavMesh path
	var move_dir := Vector3.ZERO
	if not nav_agent.is_navigation_finished():
		var next_pt := nav_agent.get_next_path_position()
		var to_next := next_pt - combatant.global_position
		to_next.y = 0.0
		if to_next.length_squared() > 0.04:
			move_dir = to_next.normalized()
	else:
		var to_target := nav_agent.target_position - combatant.global_position
		to_target.y = 0.0
		if to_target.length() > 1.2:
			move_dir = to_target.normalized()

	# Stuck recovery
	var moved_dist := combatant.global_position.distance_to(_last_pos)
	_last_pos = combatant.global_position
	if moved_dist < 0.045 and move_dir.length_squared() > 0.1:
		_stuck_timer += delta
		if _stuck_timer > STUCK_TIME_THRESHOLD:
			_stuck_timer = 0.0
			_strafe_sign = -_strafe_sign
			var sidestep := Vector3(-move_dir.z, 0.0, move_dir.x) * _strafe_sign
			combatant.try_dash(sidestep)
			move_dir = sidestep
			flank_lane = -flank_lane
	else:
		_stuck_timer = maxf(0.0, _stuck_timer - delta * 2.0)

	# Friendly anti-clumping separation
	var sep := _compute_separation_force()
	move_dir = (move_dir + sep * 0.75)

	# Combat targeting & LOS firing
	var target_enemy := _find_best_enemy_target()
	var has_los := false
	if target_enemy != null:
		var aim_pos := _predict_lead_position(target_enemy)
		var to_aim := aim_pos - combatant.global_position
		to_aim.y = 0.0
		var dist := combatant.global_position.distance_to(target_enemy.global_position)
		if to_aim.length_squared() > 0.04:
			combatant.set_aim_direction(to_aim.normalized())

		has_los = dist <= SHOOT_RANGE and _has_line_of_sight(target_enemy)
		if has_los:
			combatant.try_fire()
			# Lateral cover strafe while engaging (unless carrying flag straight home)
			if combatant.get_carried_flag() == null:
				var aim_flat := to_aim.normalized()
				var strafe := Vector3(-aim_flat.z, 0.0, aim_flat.x) * _strafe_sign
				move_dir = (move_dir * 0.65 + strafe * ENGAGE_STRAFE_SPEED)
	elif move_dir.length_squared() > 0.05:
		combatant.set_aim_direction(move_dir.normalized())

	# Manual reload safety if low and out of immediate fight
	if not has_los and combatant.ammo <= 6 and not combatant.is_reloading:
		combatant.try_reload()

	if move_dir.length_squared() > 0.01:
		combatant.set_move_input(move_dir.normalized())
	else:
		combatant.set_move_input(Vector3.ZERO)


func _choose_objective_position() -> Vector3:
	var my_team := combatant.team
	var enemy_team := GameConstants.get_opposite_team(my_team)
	var my_base := GameConstants.get_base_position(my_team)
	var enemy_base := GameConstants.get_base_position(enemy_team)

	var my_flag: Node3D = game_manager.get_flag(my_team) if game_manager.has_method("get_flag") else null
	var enemy_flag: Node3D = game_manager.get_flag(enemy_team) if game_manager.has_method("get_flag") else null

	# Highest priority: if carrying the enemy flag, sprint straight home!
	if combatant.get_carried_flag() != null:
		return my_base

	# If our flag is carried, defenders/support aggressively intercept the carrier
	if my_flag != null and my_flag.has_method("is_carried") and my_flag.is_carried():
		var thief: Node3D = my_flag.get_carrier()
		if thief != null and (role == GameConstants.AIRole.DEFENDER or role == GameConstants.AIRole.SUPPORT):
			return thief.global_position

	# If our flag is dropped, recover it immediately
	if my_flag != null and my_flag.has_method("is_dropped") and my_flag.is_dropped():
		if role != GameConstants.AIRole.ATTACKER or combatant.global_position.distance_to(my_flag.global_position) < 16.0:
			return my_flag.global_position

	match role:
		GameConstants.AIRole.ATTACKER:
			var target_flag_pos := enemy_flag.global_position if enemy_flag != null else enemy_base
			# Use outer flank lane until past midfield
			var my_side_sign := -1.0 if my_team == GameConstants.Team.AZURE else 1.0
			var forward_progress := combatant.global_position.x * (-my_side_sign)
			if forward_progress < 6.0:
				return Vector3(4.0 * (-my_side_sign), 0.0, flank_lane * 10.2)
			return target_flag_pos

		GameConstants.AIRole.DEFENDER:
			# Guard near base pedestal between pedestal and incoming threat
			var threat := _find_closest_enemy_to_point(my_base)
			if threat != null and threat.global_position.distance_to(my_base) < 17.0:
				return my_base.lerp(threat.global_position, 0.38)
			var forward_dir := 1.0 if my_team == GameConstants.Team.AZURE else -1.0
			return my_base + Vector3(forward_dir * 4.8, 0.0, sin(Time.get_ticks_msec() * 0.001 + flank_lane) * 5.2)

		GameConstants.AIRole.SUPPORT:
			# Escort friendly carrier if enemy flag is carried
			if enemy_flag != null and enemy_flag.has_method("is_carried") and enemy_flag.is_carried():
				var friendly_carrier: Node3D = enemy_flag.get_carrier()
				if friendly_carrier != null and friendly_carrier != combatant:
					return friendly_carrier.global_position + Vector3(0.0, 0.0, flank_lane * 2.8)
			# Retrieve dropped enemy flag if available
			if enemy_flag != null and enemy_flag.has_method("is_dropped") and enemy_flag.is_dropped():
				return enemy_flag.global_position
			# Midfield skirmish / lane pressure
			var mid_x := -3.5 if my_team == GameConstants.Team.AZURE else 3.5
			return Vector3(mid_x, 0.0, flank_lane * 7.5)

	return enemy_base


func _find_best_enemy_target() -> Node3D:
	if not game_manager.has_method("get_combatants"):
		return null
	var enemy_team := GameConstants.get_opposite_team(combatant.team)
	var enemies: Array = game_manager.get_combatants(enemy_team)
	var best: Node3D = null
	var best_score := 99999.0
	for e in enemies:
		if e == null or not is_instance_valid(e) or not (e is Node3D):
			continue
		if "is_alive" in e and not bool(e.get("is_alive")):
			continue
		var dist := combatant.global_position.distance_to(e.global_position)
		if dist > SHOOT_RANGE + 4.0:
			continue
		var score := dist
		if e.has_method("get_carried_flag") and e.get_carried_flag() != null:
			score *= 0.48 # High priority on enemy flag carrier
		if _has_line_of_sight(e):
			score *= 0.72
		if score < best_score:
			best_score = score
			best = e
	return best


func _find_closest_enemy_to_point(pt: Vector3) -> Node3D:
	if not game_manager.has_method("get_combatants"):
		return null
	var enemy_team := GameConstants.get_opposite_team(combatant.team)
	var enemies: Array = game_manager.get_combatants(enemy_team)
	var best: Node3D = null
	var best_dist := 99999.0
	for e in enemies:
		if e == null or not is_instance_valid(e) or ("is_alive" in e and not bool(e.get("is_alive"))):
			continue
		var d := pt.distance_to(e.global_position)
		if d < best_dist:
			best_dist = d
			best = e
	return best


func _predict_lead_position(target: Node3D) -> Vector3:
	var target_pos := target.global_position
	var dist := combatant.global_position.distance_to(target_pos)
	var t_flight := dist / GameConstants.PAINTBALL_SPEED
	var target_vel := Vector3.ZERO
	if target is CharacterBody3D:
		target_vel = (target as CharacterBody3D).velocity
	return target_pos + Vector3(target_vel.x, 0.0, target_vel.z) * t_flight * GameConstants.AI_LEAD_WEIGHT


func _has_line_of_sight(target: Node3D) -> bool:
	var space_state := combatant.get_world_3d().direct_space_state
	if space_state == null:
		return false
	var from := combatant.global_position + Vector3(0.0, GameConstants.AIM_PLANE_Y, 0.0)
	var to := target.global_position + Vector3(0.0, GameConstants.AIM_PLANE_Y, 0.0)
	var query := PhysicsRayQueryParameters3D.create(from, to, GameConstants.MASK_LOS_BLOCKERS)
	var result := space_state.intersect_ray(query)
	return result.is_empty()


func _compute_separation_force() -> Vector3:
	if not game_manager.has_method("get_combatants"):
		return Vector3.ZERO
	var allies: Array = game_manager.get_combatants(combatant.team)
	var push := Vector3.ZERO
	for ally in allies:
		if ally == combatant or ally == null or not is_instance_valid(ally):
			continue
		if "is_alive" in ally and not bool(ally.get("is_alive")):
			continue
		var ally_node := ally as Node3D
		if ally_node == null:
			continue
		var diff: Vector3 = combatant.global_position - ally_node.global_position
		diff.y = 0.0
		var d: float = diff.length()
		if d > 0.05 and d < SEPARATION_RADIUS:
			push += (diff / d) * ((SEPARATION_RADIUS - d) / SEPARATION_RADIUS)
	return push.limit_length(1.0)
