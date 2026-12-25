class_name GameManager
extends Node
## Central Capture the Flag match orchestrator:
## Owns ArenaBuilder, PaintSplatterPool, ProjectilePool, 2 BasePedestals, 2 Flags,
## 4v4 Combatants (1 human + 3 Azure AI vs 4 Crimson AI), CameraRig, and HUDController.

signal score_changed(azure_score: int, crimson_score: int)
signal match_time_updated(seconds_remaining: float)
signal flag_state_changed(team: int, state: int, carrier_name: String)
signal combatant_tagged(victim_name: String, victim_team: int, attacker_name: String, attacker_team: int)
signal player_respawn_updated(is_respawning: bool, time_remaining: float)
signal banner_event(message: String, accent_variant: Variant)
signal match_ended(winner_team: int, azure_score: int, crimson_score: int)
signal progression_updated(snapshot: Dictionary)
signal team_size_changed(team_size: int)

const SCENE_ARENA := "res://scenes/arena/arena.tscn"
const SCENE_FLAG := "res://scenes/arena/flag.tscn"
const SCENE_PLAYER := "res://scenes/actors/player.tscn"
const SCENE_AI_BOT := "res://scenes/actors/ai_bot.tscn"
const SCENE_HUD := "res://scenes/ui/hud.tscn"
const SCRIPT_SPLATTER_POOL := "res://scripts/combat/paint_splatter_pool.gd"
const SCRIPT_PROJECTILE_POOL := "res://scripts/combat/projectile_pool.gd"

const ROLE_UPDATE_INTERVAL := 0.5

var arena_builder: ArenaBuilder
var camera_rig: CameraRig
var splatter_pool: Node3D
var projectile_pool: Node3D
var pickup_manager: PickupManager
var progression: ProgressionManager
var hud_controller: CanvasLayer

var bases: Dictionary = {} # team -> BasePedestal
var flags: Dictionary = {} # team -> FlagController
var azure_units: Array[Combatant] = []
var crimson_units: Array[Combatant] = []
var human_player: Combatant

var scores: Array[int] = [0, 0]
var current_team_size: int = GameConstants.DEFAULT_TEAM_SIZE
var match_state: int = GameConstants.MatchState.PLAYING
var match_time_remaining: float = GameConstants.MATCH_DURATION_SEC

var _bases_root: Node3D
var _flags_root: Node3D
var _actors_root: Node3D
var _respawn_queue: Dictionary = {} # Combatant -> float remaining sec
var _role_timer := 0.0
var _last_reported_second := -1
var _last_flag_sync_timer := 0.0
var _bootstrapped := false


func _ready() -> void:
	if not _bootstrapped:
		bootstrap_match()


func bootstrap_match() -> void:
	if _bootstrapped:
		return
	_bootstrapped = true

	var parent_root := get_parent()

	# Arena
	arena_builder = parent_root.get_node_or_null("ArenaBuilder") as ArenaBuilder
	if arena_builder == null:
		if ResourceLoader.exists(SCENE_ARENA):
			var arena_packed := load(SCENE_ARENA) as PackedScene
			if arena_packed != null:
				arena_builder = arena_packed.instantiate() as ArenaBuilder
		if arena_builder == null:
			arena_builder = ArenaBuilder.new()
		arena_builder.name = "ArenaBuilder"
		parent_root.call_deferred("add_child", arena_builder)
		arena_builder.build_arena() if arena_builder.is_inside_tree() else null

	# Ensure arena is built synchronously right inside tree if added directly in main.tscn
	if arena_builder != null and not arena_builder._built:
		arena_builder.build_arena()

	# Containers
	_bases_root = _get_or_create_node3d(parent_root, "BasesRoot")
	_flags_root = _get_or_create_node3d(parent_root, "FlagsRoot")
	_actors_root = _get_or_create_node3d(parent_root, "ActorsRoot")

	# Combat pools
	splatter_pool = parent_root.get_node_or_null("PaintSplatterPool") as Node3D
	if splatter_pool == null:
		splatter_pool = _create_peer_node3d(SCRIPT_SPLATTER_POOL, "PaintSplatterPool")
		parent_root.add_child.call_deferred(splatter_pool)

	projectile_pool = parent_root.get_node_or_null("ProjectilePool") as Node3D
	if projectile_pool == null:
		projectile_pool = _create_peer_node3d(SCRIPT_PROJECTILE_POOL, "ProjectilePool")
		parent_root.add_child.call_deferred(projectile_pool)
	if projectile_pool.has_method("setup"):
		projectile_pool.setup(splatter_pool)

	# Camera rig
	camera_rig = parent_root.get_node_or_null("CameraRig") as CameraRig
	if camera_rig == null:
		camera_rig = CameraRig.new()
		camera_rig.name = "CameraRig"
		parent_root.add_child.call_deferred(camera_rig)

	# Bases & flags
	_spawn_bases_and_flags()

	# Player win-reward weapon progression
	progression = ProgressionManager.new()
	progression.load_progress()

	# Pickups (Health Bottles + randomized Super Stars)
	pickup_manager = parent_root.get_node_or_null("PickupManager") as PickupManager
	if pickup_manager == null:
		pickup_manager = PickupManager.new()
		pickup_manager.name = "PickupManager"
		parent_root.add_child.call_deferred(pickup_manager)
	pickup_manager.setup(self, projectile_pool)

	# 4v4 roster
	_spawn_roster()

	# Bind CameraRig to human player
	if human_player != null:
		human_player.equip_weapon(progression.equipped_weapon_id)
		camera_rig.set_target(human_player, true)
		var pc := human_player.get_node_or_null("PlayerController") as PlayerController
		if pc != null:
			pc.set_camera_rig(camera_rig)
			pc.set_game_manager(self)

	# Bind HUD
	hud_controller = parent_root.get_node_or_null("HUDController") as CanvasLayer
	if hud_controller == null and ResourceLoader.exists(SCENE_HUD):
		var hud_packed := load(SCENE_HUD) as PackedScene
		if hud_packed != null:
			hud_controller = hud_packed.instantiate() as CanvasLayer
			hud_controller.name = "HUDController"
			parent_root.add_child.call_deferred(hud_controller)

	var footprints: Array = arena_builder.get_bunker_footprints() if arena_builder != null else []
	if hud_controller != null and hud_controller.has_method("bind_game"):
		hud_controller.bind_game(self, human_player, footprints)

	# Initial UI state broadcast
	_update_ai_roles()
	score_changed.emit(scores[0], scores[1])
	match_time_updated.emit(match_time_remaining)
	_emit_flag_state(GameConstants.Team.AZURE)
	_emit_flag_state(GameConstants.Team.CRIMSON)
	player_respawn_updated.emit(false, 0.0)
	if progression != null:
		progression_updated.emit(progression.get_snapshot())
	team_size_changed.emit(current_team_size)


func _process(delta: float) -> void:
	if match_state != GameConstants.MatchState.PLAYING:
		return

	# Match clock countdown
	match_time_remaining = maxf(0.0, match_time_remaining - delta)
	var whole_sec := int(ceil(match_time_remaining))
	if whole_sec != _last_reported_second:
		_last_reported_second = whole_sec
		match_time_updated.emit(match_time_remaining)
	if match_time_remaining <= 0.0:
		_finish_match_by_timer()
		return

	# Respawn queue countdown
	if not _respawn_queue.is_empty():
		var finished_units: Array[Combatant] = []
		for unit in _respawn_queue.keys():
			if unit == null or not is_instance_valid(unit):
				finished_units.append(unit)
				continue
			var rem := float(_respawn_queue[unit]) - delta
			if rem <= 0.0:
				finished_units.append(unit)
			else:
				_respawn_queue[unit] = rem
				if unit == human_player:
					player_respawn_updated.emit(true, rem)
		for unit in finished_units:
			_respawn_queue.erase(unit)
			if unit != null and is_instance_valid(unit):
				unit.respawn_at(unit.spawn_position)
				if unit == human_player:
					player_respawn_updated.emit(false, 0.0)

	# Dynamic AI role assignment every 0.5s
	_role_timer -= delta
	if _role_timer <= 0.0:
		_role_timer = ROLE_UPDATE_INTERVAL
		_update_ai_roles()

	# Update rotating Health Bottles & scheduled Super Stars
	if pickup_manager != null:
		var elapsed := GameConstants.MATCH_DURATION_SEC - match_time_remaining
		pickup_manager.tick(delta, elapsed)

	# Periodically sync flag status when dropped
	_last_flag_sync_timer -= delta
	if _last_flag_sync_timer <= 0.0:
		_last_flag_sync_timer = 0.25
		for t in [GameConstants.Team.AZURE, GameConstants.Team.CRIMSON]:
			var f: FlagController = flags.get(t, null)
			if f != null and f.is_dropped():
				_emit_flag_state(t)


# ---------------------------------------------------------------------------
# Public Match & CTF API
# ---------------------------------------------------------------------------

func try_score_capture(unit: Node3D, base_team: int) -> bool:
	if match_state != GameConstants.MatchState.PLAYING:
		return false
	if unit == null or not is_instance_valid(unit):
		return false
	if not ("team" in unit) or int(unit.get("team")) != base_team:
		return false
	if "is_alive" in unit and not bool(unit.get("is_alive")):
		return false
	if not unit.has_method("get_carried_flag"):
		return false

	var carried: FlagController = unit.get_carried_flag() as FlagController
	var enemy_team := GameConstants.get_opposite_team(base_team)
	if carried == null or carried.get_team() != enemy_team:
		return false

	# Classic CTF rule: friendly flag must be at base to score
	var friendly_flag: FlagController = flags.get(base_team, null)
	if friendly_flag != null and not friendly_flag.is_at_base():
		return false

	# Score capture!
	scores[base_team] += 1
	if "captures" in unit:
		unit.set("captures", int(unit.get("captures")) + 1)

	carried.return_to_base("captured", true)
	_emit_flag_state(enemy_team)
	AudioManager.play_flag_capture(base_team)
	if camera_rig != null:
		camera_rig.add_trauma(0.68)

	var team_label := GameConstants.get_team_name(base_team)
	banner_event.emit("%s SCORED!" % team_label, base_team)
	score_changed.emit(scores[GameConstants.Team.AZURE], scores[GameConstants.Team.CRIMSON])

	if scores[base_team] >= GameConstants.SCORE_LIMIT:
		_end_match(base_team)
	return true


func get_team_size() -> int:
	return current_team_size


func set_team_size(new_size: int, restart_immediately: bool = true) -> bool:
	if not (new_size in GameConstants.TEAM_SIZE_OPTIONS):
		return false
	current_team_size = new_size
	if restart_immediately:
		restart_match()
	team_size_changed.emit(current_team_size)
	var mode_label := GameConstants.get_team_mode_label(current_team_size)
	var mode_col: Color = GameConstants.TEAM_MODE_COLORS.get(current_team_size, Color("#FFD41F"))
	banner_event.emit("MODE: %dV%d %s" % [current_team_size, current_team_size, mode_label], mode_col)
	return true


func start_match_with_mode(new_size: int) -> void:
	set_team_size(new_size, true)


func restart_match() -> void:
	match_state = GameConstants.MatchState.PLAYING
	scores = [0, 0]
	match_time_remaining = GameConstants.MATCH_DURATION_SEC
	_last_reported_second = -1
	_respawn_queue.clear()
	_role_timer = 0.0

	if splatter_pool != null and splatter_pool.has_method("clear_all"):
		splatter_pool.clear_all()
	if projectile_pool != null and projectile_pool.has_method("clear_all_projectiles"):
		projectile_pool.clear_all_projectiles()
	if pickup_manager != null:
		pickup_manager.reset_match()

	# Return both flags BEFORE rebuilding/removing any combatants so no flag is parented to a freed node
	for t in [GameConstants.Team.AZURE, GameConstants.Team.CRIMSON]:
		var f: FlagController = flags.get(t, null)
		if f != null:
			f.return_to_base("restart", true)

	# Rebuild roster dynamically whenever team size changed (or any unit ref is missing/freed)
	var needs_rebuild := (
		azure_units.size() != current_team_size
		or crimson_units.size() != current_team_size
		or human_player == null
		or not is_instance_valid(human_player)
	)
	if not needs_rebuild:
		for u in azure_units:
			if u == null or not is_instance_valid(u):
				needs_rebuild = true
				break
	if not needs_rebuild:
		for u in crimson_units:
			if u == null or not is_instance_valid(u):
				needs_rebuild = true
				break

	if needs_rebuild:
		_clear_roster_nodes()
		_spawn_roster()
		if human_player != null:
			if progression != null:
				human_player.equip_weapon(progression.equipped_weapon_id)
			var pc := human_player.get_node_or_null("PlayerController") as PlayerController
			if pc != null:
				pc.set_camera_rig(camera_rig)
				pc.set_game_manager(self)
	else:
		# Respawn all combatants at original slots (preserving player's unlocked & equipped weapon)
		for unit in azure_units:
			if is_instance_valid(unit):
				if unit == human_player and progression != null:
					unit.equip_weapon(progression.equipped_weapon_id)
				unit.reset_for_match(unit.spawn_position)
				_set_unit_control_enabled(unit, true)
		for unit in crimson_units:
			if is_instance_valid(unit):
				unit.reset_for_match(unit.spawn_position)
				_set_unit_control_enabled(unit, true)

	if camera_rig != null and human_player != null:
		camera_rig.set_target(human_player, true)

	var footprints: Array = arena_builder.get_bunker_footprints() if arena_builder != null else []
	if hud_controller != null and hud_controller.has_method("bind_game"):
		hud_controller.bind_game(self, human_player, footprints)

	_update_ai_roles()
	score_changed.emit(scores[0], scores[1])
	match_time_updated.emit(match_time_remaining)
	_emit_flag_state(GameConstants.Team.AZURE)
	_emit_flag_state(GameConstants.Team.CRIMSON)
	player_respawn_updated.emit(false, 0.0)
	if progression != null:
		progression_updated.emit(progression.get_snapshot())
	team_size_changed.emit(current_team_size)


func get_minimap_snapshot() -> Dictionary:
	var combatant_list: Array = []
	var all_units: Array[Combatant] = []
	all_units.append_array(azure_units)
	all_units.append_array(crimson_units)

	for u in all_units:
		if u == null or not is_instance_valid(u):
			continue
		var aim := u.get_aim_direction()
		combatant_list.append({
			"pos": Vector2(u.global_position.x, u.global_position.z),
			"team": u.team,
			"is_human": u.is_human,
			"alive": u.is_alive,
			"has_flag": u.get_carried_flag() != null,
			"carrying_flag": u.get_carried_flag() != null,
			"aim_dir": Vector2(aim.x, aim.z),
		})

	var flag_list: Array = []
	for t in [GameConstants.Team.AZURE, GameConstants.Team.CRIMSON]:
		var f: FlagController = flags.get(t, null)
		if f == null or not is_instance_valid(f):
			continue
		var fp := f.get_flag_position()
		flag_list.append({
			"pos": Vector2(fp.x, fp.z),
			"team": t,
			"state": f.get_state(),
			"carried": f.is_carried(),
		})

	return {
		"combatants": combatant_list,
		"flags": flag_list,
		"pickups": pickup_manager.get_minimap_pickups() if pickup_manager != null else [],
	}


func get_human_player() -> Combatant:
	return human_player


func get_flag(team: int) -> Node3D:
	return flags.get(team, null)


func get_base(team: int) -> Node3D:
	return bases.get(team, null)


func get_combatants(team_filter: int = -1) -> Array[Combatant]:
	if team_filter == GameConstants.Team.AZURE:
		return azure_units
	if team_filter == GameConstants.Team.CRIMSON:
		return crimson_units
	var both: Array[Combatant] = []
	both.append_array(azure_units)
	both.append_array(crimson_units)
	return both


func get_score(team: int) -> int:
	if team >= 0 and team < scores.size():
		return scores[team]
	return 0


func get_match_state() -> int:
	return match_state


func get_time_remaining() -> float:
	return match_time_remaining


func get_respawn_remaining(unit: Combatant) -> float:
	if unit == null or not _respawn_queue.has(unit):
		return 0.0
	return float(_respawn_queue[unit])


func get_pickup_manager() -> PickupManager:
	return pickup_manager


func get_progression_manager() -> ProgressionManager:
	return progression


func get_progression_snapshot() -> Dictionary:
	if progression != null:
		return progression.get_snapshot()
	return {
		"total_wins": 0,
		"unlocked": ["starter_carbine"],
		"equipped": "starter_carbine",
		"newly_unlocked": [],
	}


func try_select_player_weapon(p_weapon_id: String) -> bool:
	if progression == null:
		return false
	var wcfg := GameConstants.get_weapon_config(p_weapon_id)
	if not progression.is_weapon_unlocked(p_weapon_id):
		if AudioManager.has_method("play_weapon_locked"):
			AudioManager.call("play_weapon_locked")
		var req := int(wcfg.get("unlock_wins", 1))
		var wname := str(wcfg.get("name", p_weapon_id)).to_upper()
		banner_event.emit("LOCKED — WIN %d MATCH(ES) FOR %s" % [req, wname], Color("#94A3B8"))
		return false
	if not progression.equip_weapon(p_weapon_id):
		return false
	if human_player != null and is_instance_valid(human_player):
		human_player.equip_weapon(p_weapon_id)
	AudioManager.play_ui_click()
	var eq_name := str(wcfg.get("name", p_weapon_id)).to_upper()
	var eq_summary := str(wcfg.get("stat_summary", ""))
	var eq_accent: Color = wcfg.get("accent_color", Color("#22D3EE"))
	banner_event.emit("EQUIPPED: %s — %s" % [eq_name, eq_summary], eq_accent)
	progression_updated.emit(progression.get_snapshot())
	return true


# ---------------------------------------------------------------------------
# Internal Setup
# ---------------------------------------------------------------------------

func _spawn_bases_and_flags() -> void:
	for team in [GameConstants.Team.AZURE, GameConstants.Team.CRIMSON]:
		var base_pos := GameConstants.get_base_position(team)
		var suffix := "Azure" if team == GameConstants.Team.AZURE else "Crimson"

		var pedestal := BasePedestal.new()
		pedestal.name = "BasePedestal_%s" % suffix
		pedestal.position = base_pos
		_bases_root.add_child(pedestal)
		pedestal.setup(team, self)
		bases[team] = pedestal

		var flag: FlagController = null
		if ResourceLoader.exists(SCENE_FLAG):
			var flag_packed := load(SCENE_FLAG) as PackedScene
			if flag_packed != null:
				flag = flag_packed.instantiate() as FlagController
		if flag == null:
			flag = FlagController.new()
		flag.name = "Flag_%s" % suffix
		flag.team = team
		flag.position = Vector3(base_pos.x, GameConstants.BASE_PEDESTAL_HEIGHT, base_pos.z)
		_flags_root.add_child(flag)
		flag.setup(team, base_pos)
		flag.state_changed.connect(_on_flag_state_changed)
		flags[team] = flag


func _clear_roster_nodes() -> void:
	# Ensure flags are detached from any unit before clearing actors
	for t in [GameConstants.Team.AZURE, GameConstants.Team.CRIMSON]:
		var f: FlagController = flags.get(t, null)
		if f != null and is_instance_valid(f):
			if f.get_parent() != _flags_root and _flags_root != null and is_instance_valid(_flags_root):
				f.reparent(_flags_root, false)
			f.return_to_base("restart", true)

	azure_units.clear()
	crimson_units.clear()
	_respawn_queue.clear()
	human_player = null

	if _actors_root != null and is_instance_valid(_actors_root):
		for child in _actors_root.get_children():
			_actors_root.remove_child(child)
			child.queue_free()


func _spawn_roster() -> void:
	azure_units.clear()
	crimson_units.clear()

	var azure_spawns := GameConstants.get_spawn_positions(GameConstants.Team.AZURE, current_team_size)
	var crimson_spawns := GameConstants.get_spawn_positions(GameConstants.Team.CRIMSON, current_team_size)
	var human_slot := 2 if current_team_size == 5 else (1 if current_team_size >= 3 else 0)

	# Azure team: 1 human player + (current_team_size - 1) AI bots
	for i in current_team_size:
		var is_hum := (i == human_slot)
		var unit := _instantiate_combatant(is_hum)
		var u_name := "Player" if is_hum else "AzureBot_%d" % i
		unit.name = u_name
		_actors_root.add_child(unit)
		unit.setup_unit(GameConstants.Team.AZURE, is_hum, azure_spawns[i], projectile_pool, self, u_name)
		unit.tagged_out.connect(_on_combatant_tagged_out.bind(unit))
		unit.health_changed.connect(_on_unit_health_changed.bind(unit))
		if is_hum:
			human_player = unit
		else:
			var brain := unit.get_node_or_null("AIBrain") as AIBrain
			if brain != null:
				brain.setup(self, GameConstants.AIRole.ATTACKER, -1.0 if i % 2 == 0 else 1.0)
		azure_units.append(unit)

	# Crimson team: current_team_size AI bots
	for i in current_team_size:
		var unit := _instantiate_combatant(false)
		var u_name := "CrimsonBot_%d" % i
		unit.name = u_name
		_actors_root.add_child(unit)
		unit.setup_unit(GameConstants.Team.CRIMSON, false, crimson_spawns[i], projectile_pool, self, u_name)
		unit.tagged_out.connect(_on_combatant_tagged_out.bind(unit))
		var brain := unit.get_node_or_null("AIBrain") as AIBrain
		if brain != null:
			brain.setup(self, GameConstants.AIRole.ATTACKER, -1.0 if i % 2 == 0 else 1.0)
		crimson_units.append(unit)


func _instantiate_combatant(is_hum: bool) -> Combatant:
	var path := SCENE_PLAYER if is_hum else SCENE_AI_BOT
	if ResourceLoader.exists(path):
		var packed := load(path) as PackedScene
		if packed != null:
			var inst := packed.instantiate() as Combatant
			if inst != null:
				return inst
	var c := Combatant.new()
	c.is_human = is_hum
	if is_hum:
		var pc := PlayerController.new()
		pc.name = "PlayerController"
		c.add_child(pc)
	else:
		var ab := AIBrain.new()
		ab.name = "AIBrain"
		c.add_child(ab)
	return c


# ---------------------------------------------------------------------------
# Event Handlers & Dynamic AI Roles
# ---------------------------------------------------------------------------

func _on_flag_state_changed(flag_team: int, new_state: int, carrier: Node3D, _return_timer: float) -> void:
	var carrier_name: String = str(carrier.unit_name) if (carrier != null and "unit_name" in carrier) else ""
	flag_state_changed.emit(flag_team, new_state, carrier_name)

	if match_state != GameConstants.MatchState.PLAYING:
		return

	var flag_name := GameConstants.get_team_name(flag_team)
	var enemy_team := GameConstants.get_opposite_team(flag_team)
	match new_state:
		GameConstants.FlagState.CARRIED:
			AudioManager.play_flag_pickup(enemy_team)
			banner_event.emit("%s FLAG TAKEN!" % flag_name, enemy_team)
		GameConstants.FlagState.DROPPED:
			banner_event.emit("%s FLAG DROPPED!" % flag_name, flag_team)
		GameConstants.FlagState.AT_BASE:
			AudioManager.play_flag_return(flag_team)
			banner_event.emit("%s FLAG RETURNED!" % flag_name, flag_team)


func _on_combatant_tagged_out(attacker: Node3D, victim: Combatant) -> void:
	var attacker_name := "PAINT"
	var attacker_team := GameConstants.get_opposite_team(victim.team)
	if attacker != null and is_instance_valid(attacker):
		if "kills" in attacker:
			attacker.set("kills", int(attacker.get("kills")) + 1)
		if "unit_name" in attacker:
			attacker_name = str(attacker.get("unit_name"))
		if "team" in attacker:
			attacker_team = int(attacker.get("team"))

	combatant_tagged.emit(victim.unit_name, victim.team, attacker_name, attacker_team)

	var respawn_sec := (
		GameConstants.ENEMY_RESPAWN_TIME_SEC
		if victim.team == GameConstants.Team.CRIMSON
		else GameConstants.RESPAWN_TIME_SEC
	)
	if victim == human_player:
		_respawn_queue[victim] = respawn_sec
		player_respawn_updated.emit(true, respawn_sec)
		if camera_rig != null:
			camera_rig.add_trauma(0.55)
	else:
		_respawn_queue[victim] = respawn_sec
		if attacker == human_player and camera_rig != null:
			camera_rig.add_trauma(0.28)


func _on_unit_health_changed(new_hp: float, _max_hp: float, unit: Combatant) -> void:
	if unit == human_player and new_hp < _max_hp and camera_rig != null:
		camera_rig.add_trauma(0.16)


func _emit_flag_state(team: int) -> void:
	var f: FlagController = flags.get(team, null)
	if f == null:
		return
	var carrier := f.get_carrier()
	var c_name: String = str(carrier.unit_name) if (carrier != null and "unit_name" in carrier) else ""
	flag_state_changed.emit(team, f.get_state(), c_name)


func _update_ai_roles() -> void:
	_assign_team_roles(azure_units, GameConstants.Team.AZURE)
	_assign_team_roles(crimson_units, GameConstants.Team.CRIMSON)


func _assign_team_roles(units: Array[Combatant], team: int) -> void:
	var bots: Array[Combatant] = []
	for u in units:
		if u != null and is_instance_valid(u) and not u.is_human and u.is_alive:
			bots.append(u)
	if bots.is_empty():
		return

	var my_base := GameConstants.get_base_position(team)
	var enemy_team := GameConstants.get_opposite_team(team)
	var enemy_flag: FlagController = flags.get(enemy_team, null)
	var my_flag: FlagController = flags.get(team, null)

	# Choose closest alive bot to own base as DEFENDER
	bots.sort_custom(func(a: Combatant, b: Combatant) -> bool:
		return a.global_position.distance_squared_to(my_base) < b.global_position.distance_squared_to(my_base)
	)

	var enemy_carried := (enemy_flag != null and enemy_flag.is_carried())
	var my_flag_dropped := (my_flag != null and my_flag.is_dropped())

	# Balanced role distribution scaling cleanly from 2v2 through 5v5
	if bots.size() == 1:
		# Azure 2v2 ally: flexible Defender/Support
		var brain := bots[0].get_node_or_null("AIBrain") as AIBrain
		if brain != null:
			if bots[0].get_carried_flag() != null:
				brain.set_role(GameConstants.AIRole.ATTACKER)
			elif enemy_carried or my_flag_dropped:
				brain.set_role(GameConstants.AIRole.SUPPORT)
			else:
				brain.set_role(GameConstants.AIRole.DEFENDER)
		return

	var defender_assigned := false
	for idx in bots.size():
		var bot := bots[idx]
		var brain := bot.get_node_or_null("AIBrain") as AIBrain
		if brain == null:
			continue
		if not defender_assigned and bot.get_carried_flag() == null:
			brain.set_role(GameConstants.AIRole.DEFENDER)
			defender_assigned = true
		elif (enemy_carried and enemy_flag.get_carrier() != bot) or my_flag_dropped:
			brain.set_role(GameConstants.AIRole.SUPPORT)
		elif current_team_size >= 5:
			# 5v5: 1 Defender + 2 Attackers + 2 Support/Escort
			if idx == 1 or idx == 2:
				brain.set_role(GameConstants.AIRole.ATTACKER)
			else:
				brain.set_role(GameConstants.AIRole.SUPPORT)
		elif bots.size() == 2:
			# 2v2 Crimson (2 bots): 1 Defender + 1 Attacker; 3v3 Azure (2 bots): 1 Defender + 1 Support/Attacker
			brain.set_role(
				GameConstants.AIRole.SUPPORT
				if (team == GameConstants.Team.AZURE and current_team_size == 3)
				else GameConstants.AIRole.ATTACKER
			)
		elif idx == 1:
			brain.set_role(GameConstants.AIRole.ATTACKER)
		else:
			brain.set_role(GameConstants.AIRole.SUPPORT if (idx % 2 == 0) else GameConstants.AIRole.ATTACKER)


func _finish_match_by_timer() -> void:
	var winner := -1
	if scores[GameConstants.Team.AZURE] > scores[GameConstants.Team.CRIMSON]:
		winner = GameConstants.Team.AZURE
	elif scores[GameConstants.Team.CRIMSON] > scores[GameConstants.Team.AZURE]:
		winner = GameConstants.Team.CRIMSON
	_end_match(winner)


func _end_match(winner_team: int) -> void:
	match_state = GameConstants.MatchState.MATCH_OVER
	for u in azure_units:
		_set_unit_control_enabled(u, false)
	for u in crimson_units:
		_set_unit_control_enabled(u, false)

	if progression != null:
		progression.last_newly_unlocked.clear()
		if progression.unlocks_enforced and winner_team == GameConstants.Team.AZURE:
			var newly := progression.record_victory()
			if not newly.is_empty():
				if AudioManager.has_method("play_weapon_unlock"):
					AudioManager.call("play_weapon_unlock")
				for wid in newly:
					var wname := str(GameConstants.get_weapon_config(wid).get("name", wid)).to_upper()
					banner_event.emit("★ UNLOCKED: %s! ★" % wname, Color("#FACC15"))
		progression_updated.emit(progression.get_snapshot())

	var human_won := (winner_team == GameConstants.Team.AZURE)
	AudioManager.play_match_end(human_won)
	match_ended.emit(winner_team, scores[GameConstants.Team.AZURE], scores[GameConstants.Team.CRIMSON])


func _set_unit_control_enabled(unit: Combatant, enabled: bool) -> void:
	if unit == null or not is_instance_valid(unit):
		return
	var pc := unit.get_node_or_null("PlayerController") as PlayerController
	if pc != null:
		pc.set_input_enabled(enabled)
	var brain := unit.get_node_or_null("AIBrain") as AIBrain
	if brain != null:
		brain.set_enabled(enabled)


func _get_or_create_node3d(parent: Node, node_name: String) -> Node3D:
	var existing := parent.get_node_or_null(node_name) as Node3D
	if existing != null:
		return existing
	var n := Node3D.new()
	n.name = node_name
	parent.add_child.call_deferred(n)
	return n


func _create_peer_node3d(script_path: String, node_name: String) -> Node3D:
	var node := Node3D.new()
	node.name = node_name
	if ResourceLoader.exists(script_path):
		var sc := load(script_path) as Script
		if sc != null:
			node.set_script(sc)
	return node
