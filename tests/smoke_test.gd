extends SceneTree
## Headless integration smoke test for Capture the Flag (Godot 4.7).
## Usage:
##   /opt/homebrew/bin/godot --headless --path . --script tests/smoke_test.gd

var _failures: Array[String] = []
var _passes: int = 0
var _gc: Node = null


func _init() -> void:
	call_deferred("_run_all")


func _pass(msg: String) -> void:
	_passes += 1
	print("[PASS] %s" % msg)


func _fail(msg: String) -> void:
	_failures.append(msg)
	printerr("[FAIL] %s" % msg)


func _assert(cond: bool, msg: String) -> bool:
	if cond:
		_pass(msg)
	else:
		_fail(msg)
	return cond


func _step_frames(physics_steps: int = 4, process_steps: int = 2) -> void:
	for _i in range(physics_steps):
		await physics_frame
	for _i in range(process_steps):
		await process_frame


func _find_nodes_by_script_path(node: Node, needle: String, out: Array[Node]) -> void:
	var scr: Script = node.get_script()
	if scr != null and scr.resource_path.ends_with(needle):
		out.append(node)
	for child in node.get_children():
		_find_nodes_by_script_path(child, needle, out)


func _find_first_by_script(node: Node, needle: String) -> Node:
	var arr: Array[Node] = []
	_find_nodes_by_script_path(node, needle, arr)
	return arr[0] if not arr.is_empty() else null


func _find_all_of_class(node: Node, cls_name: String, out: Array[Node]) -> void:
	if node.is_class(cls_name):
		out.append(node)
	for child in node.get_children():
		_find_all_of_class(child, cls_name, out)


func _get_prop_or(obj: Object, prop_name: String, fallback: Variant) -> Variant:
	for info in obj.get_property_list():
		if str(info.get("name", "")) == prop_name:
			return obj.get(prop_name)
	return fallback


func _run_all() -> void:
	print("=== Capture the Flag Headless Smoke Test ===")
	_gc = root.get_node_or_null("GameConstants")
	if not _assert(_gc != null, "Autoload GameConstants present"):
		_finish()
		return

	var main_packed: PackedScene = load("res://scenes/main.tscn")
	if not _assert(main_packed != null, "Loaded res://scenes/main.tscn"):
		_finish()
		return

	var main: Node = main_packed.instantiate()
	root.add_child(main)
	await _step_frames(6, 4)

	# 1. Core nodes check
	var arena_builder := _find_first_by_script(main, "arena_builder.gd")
	var game_manager := _find_first_by_script(main, "game_manager.gd")
	var splatter_pool := _find_first_by_script(main, "paint_splatter_pool.gd")
	var projectile_pool := _find_first_by_script(main, "projectile_pool.gd")
	var hud_controller := _find_first_by_script(main, "hud_controller.gd")
	var camera_rig := _find_first_by_script(main, "camera_rig.gd")

	var flags: Array[Node] = []
	_find_nodes_by_script_path(main, "flag_controller.gd", flags)
	var bases: Array[Node] = []
	_find_nodes_by_script_path(main, "base_pedestal.gd", bases)
	var combatants: Array[Node] = []
	_find_nodes_by_script_path(main, "combatant.gd", combatants)

	_assert(arena_builder != null, "Core node ArenaBuilder present")
	_assert(game_manager != null, "Core node GameManager present")
	_assert(splatter_pool != null, "Core node PaintSplatterPool present")
	_assert(projectile_pool != null, "Core node ProjectilePool present")
	_assert(hud_controller != null, "Core node HUDController present")
	_assert(camera_rig != null, "Core node CameraRig present")
	_assert(flags.size() == 2, "Exactly 2 FlagController nodes present (got %d)" % flags.size())
	_assert(bases.size() == 2, "Exactly 2 BasePedestal nodes present (got %d)" % bases.size())

	if arena_builder == null or game_manager == null or splatter_pool == null or projectile_pool == null or flags.size() != 2 or bases.size() != 2:
		_finish()
		return

	# 2. NavigationMesh baked & cross-field path valid
	_test_navigation(arena_builder)

	# 3. Exact 4v4 roster
	var azure_bots: Array[Node3D] = []
	var crimson_bots: Array[Node3D] = []
	var human_player: Node3D = null
	var team_azure: int = int(_gc.get("Team").get("AZURE"))
	var team_crimson: int = int(_gc.get("Team").get("CRIMSON"))

	for c in combatants:
		var team: int = int(_get_prop_or(c, "team", -1))
		var is_human: bool = bool(_get_prop_or(c, "is_human", false))
		if team == team_azure:
			azure_bots.append(c as Node3D)
			if is_human:
				human_player = c as Node3D
		elif team == team_crimson:
			crimson_bots.append(c as Node3D)

	var total_humans := 0
	for c in combatants:
		if bool(_get_prop_or(c, "is_human", false)):
			total_humans += 1

	_assert(combatants.size() == 8, "Total roster is 8 combatants (got %d)" % combatants.size())
	_assert(azure_bots.size() == 4, "Azure team has 4 combatants (got %d)" % azure_bots.size())
	_assert(crimson_bots.size() == 4, "Crimson team has 4 combatants (got %d)" % crimson_bots.size())
	_assert(total_humans == 1 and human_player != null, "Exactly 1 human Azure player (got %d)" % total_humans)

	if azure_bots.is_empty() or crimson_bots.is_empty():
		_finish()
		return

	# 4. AI movement test BEFORE we warp anyone for CTF loop testing
	await _test_ai_movement(combatants)

	# 5. Projectile firing & PaintSplatterPool Decal alignment + ring buffer wrap
	await _test_projectiles_and_splatters(projectile_pool, splatter_pool, human_player if human_player != null else azure_bots[0])

	# 6. Full CTF loop
	await _test_ctf_loop(game_manager, flags, bases, azure_bots, crimson_bots, human_player)

	# 7. Full-keyboard controls & HUD mode badge
	await _test_keyboard_controls(game_manager, human_player, hud_controller)

	# 8. Difficulty balance & reward pickups (10s enemy respawn, Health Bottles, Super Star Shield)
	await _test_difficulty_and_rewards(game_manager, azure_bots, crimson_bots, human_player, hud_controller)

	# 9. Mobile touch controls, hybrid input safety & responsive HUD layout
	await _test_mobile_touch_and_hud(game_manager, human_player, hud_controller)

	# 10. 4-tier Weapon Progression & Win-Reward Selector
	await _test_weapon_progression(game_manager, flags, azure_bots, crimson_bots, human_player, projectile_pool, hud_controller)

	# 11. Selectable 2v2 / 3v3 / 4v4 / 5v5 Team Size Modes & ModeSelectOverlay
	await _test_team_size_modes(game_manager, flags, hud_controller)

	# 12. Mobile Bug Fixes: MobileActionBar, blocked-rect anti-steal, landscape modal fit, MobileStartCard
	await _test_mobile_fixes(game_manager, hud_controller)

	main.queue_free()
	await _step_frames(2, 1)
	_finish()


func _test_navigation(arena_builder: Node) -> void:
	var nav_regions: Array[Node] = []
	_find_all_of_class(arena_builder, "NavigationRegion3D", nav_regions)
	if not _assert(not nav_regions.is_empty(), "NavigationRegion3D present under ArenaBuilder"):
		return

	var nav_region := nav_regions[0] as NavigationRegion3D
	var nav_mesh := nav_region.navigation_mesh
	var poly_count := nav_mesh.get_polygon_count() if nav_mesh != null else 0
	_assert(nav_mesh != null and poly_count > 10, "NavigationMesh baked with valid polygons (count=%d)" % poly_count)

	var map_rid := nav_region.get_navigation_map()
	var start_pos := Vector3(-22.0, 0.0, 0.0)
	var end_pos := Vector3(22.0, 0.0, 0.0)
	var path: PackedVector3Array = NavigationServer3D.map_get_path(map_rid, start_pos, end_pos, true)
	var path_ok := path.size() >= 2 and path[0].distance_to(start_pos) < 3.5 and path[path.size() - 1].distance_to(end_pos) < 3.5
	_assert(path_ok, "Valid navigable cross-field path (-22,0,0)->(+22,0,0) (waypoints=%d)" % path.size())


func _test_ai_movement(combatants: Array[Node]) -> void:
	var start_positions: Dictionary = {}
	var ai_units: Array[Node3D] = []
	for c in combatants:
		if not bool(_get_prop_or(c, "is_human", false)):
			var u := c as Node3D
			ai_units.append(u)
			start_positions[u.get_instance_id()] = u.global_position

	await _step_frames(45, 5)

	var moved_count := 0
	var max_disp := 0.0
	for u in ai_units:
		var start_p: Vector3 = start_positions[u.get_instance_id()]
		var disp: float = Vector2(u.global_position.x - start_p.x, u.global_position.z - start_p.z).length()
		max_disp = maxf(max_disp, disp)
		if disp > 0.35:
			moved_count += 1

	_assert(moved_count >= 4, "AI bots move smoothly along NavMesh paths (%d/%d moved >0.35m, max=%.2fm)" % [moved_count, ai_units.size(), max_disp])


func _test_projectiles_and_splatters(projectile_pool: Node, splatter_pool: Node, shooter: Node3D) -> void:
	var team_azure: int = int(_gc.get("Team").get("AZURE"))
	var team_crimson: int = int(_gc.get("Team").get("CRIMSON"))
	var expected_depth: float = float(_gc.get("SPLATTER_PROJECTION_DEPTH"))
	var max_splatters: int = int(_gc.get("MAX_SPLATTERS"))

	var before_proj_children := projectile_pool.get_child_count()
	projectile_pool.call("fire_paintball", Vector3(0.0, 1.05, 0.0), Vector3.RIGHT, team_azure, shooter)
	var after_proj_children := projectile_pool.get_child_count()
	_assert(after_proj_children >= before_proj_children, "ProjectilePool.fire_paintball executes cleanly (children=%d)" % after_proj_children)

	# Verify an active projectile node actually appears (either newly added or visible pooled child)
	var active_proj_count := 0
	for child in projectile_pool.get_children():
		if child is Node3D and (child as Node3D).visible:
			active_proj_count += 1
	_assert(active_proj_count > 0, "Firing spawns active visible paintball projectile (active=%d)" % active_proj_count)

	await _step_frames(6, 2)

	# Reset splatters to test alignment cleanly
	if splatter_pool.has_method("clear_all"):
		splatter_pool.call("clear_all")
	var test_cases: Array[Dictionary] = [
		{"pos": Vector3(0.0, 0.0, 4.0), "normal": Vector3.UP, "team": team_azure},
		{"pos": Vector3(5.0, 1.0, 0.0), "normal": Vector3.LEFT, "team": team_crimson},
		{"pos": Vector3(-3.0, 1.0, 2.0), "normal": Vector3(0.6, 0.8, 0.0).normalized(), "team": team_azure},
	]

	var decals_checked := 0
	var all_cull_ok := true
	var all_depth_ok := true
	var all_normal_ok := true

	for tc in test_cases:
		splatter_pool.call("spawn_splatter", tc["pos"], tc["normal"], tc["team"], 1.0)
		await _step_frames(1, 1)
		var spawned := _find_closest_visible_decal(splatter_pool, tc["pos"])
		if spawned == null:
			all_cull_ok = false
			all_depth_ok = false
			all_normal_ok = false
			continue
		decals_checked += 1
		if spawned.cull_mask != 1:
			all_cull_ok = false
			printerr("  decal cull_mask=%d (expected 1)" % spawned.cull_mask)
		if absf(spawned.size.y - expected_depth) >= 0.05:
			all_depth_ok = false
			printerr("  decal size.y=%.4f (expected ~%.2f)" % [spawned.size.y, expected_depth])
		var up_dot: float = spawned.global_transform.basis.y.normalized().dot((tc["normal"] as Vector3).normalized())
		if up_dot < 0.99:
			all_normal_ok = false
			printerr("  decal +Y dot normal=%.4f (expected >0.99)" % up_dot)

	_assert(decals_checked == test_cases.size(), "All %d test splatters spawned visible Decal nodes" % test_cases.size())
	_assert(all_cull_ok, "Decal.cull_mask == 1 (ArenaSurfacesDecalTarget only)")
	_assert(all_depth_ok, "abs(Decal.size.y - %.2f) < 0.05" % expected_depth)
	_assert(all_normal_ok, "Decal local +Y aligned strictly with hit_normal")

	# Ring buffer wrap test past 400
	var overflow_total := max_splatters + 25
	for i in range(overflow_total):
		var px := -15.0 + float(i % 30)
		var pz := -10.0 + float((i / 30) % 20)
		splatter_pool.call("spawn_splatter", Vector3(px, 0.0, pz), Vector3.UP, i % 2, 1.0)
	await _step_frames(1, 1)

	var active_count: int = int(splatter_pool.call("get_active_count"))
	_assert(active_count == max_splatters, "PaintSplatterPool ring buffer wraps safely at %d (active=%d)" % [max_splatters, active_count])


func _find_closest_visible_decal(root_node: Node, target_pos: Vector3) -> Decal:
	var decals: Array[Node] = []
	_find_all_of_class(root_node, "Decal", decals)
	var best: Decal = null
	var best_dist := 1e9
	for n in decals:
		var d := n as Decal
		if not d.visible:
			continue
		var dist := d.global_position.distance_to(target_pos)
		if dist < best_dist:
			best_dist = dist
			best = d
	return best if best_dist < 1.0 else null


func _test_ctf_loop(
	game_manager: Node,
	flags: Array[Node],
	bases: Array[Node],
	azure_bots: Array[Node3D],
	crimson_bots: Array[Node3D],
	human_player: Node3D
) -> void:
	var team_azure: int = int(_gc.get("Team").get("AZURE"))
	var team_crimson: int = int(_gc.get("Team").get("CRIMSON"))
	var state_at_base: int = int(_gc.get("FlagState").get("AT_BASE"))
	var state_carried: int = int(_gc.get("FlagState").get("CARRIED"))
	var state_dropped: int = int(_gc.get("FlagState").get("DROPPED"))
	var match_playing: int = int(_gc.get("MatchState").get("PLAYING"))
	var match_over: int = int(_gc.get("MatchState").get("MATCH_OVER"))
	var clamp_x: float = float(_gc.get("FLAG_DROP_CLAMP_X"))
	var clamp_z: float = float(_gc.get("FLAG_DROP_CLAMP_Z"))

	var azure_flag: Node = null
	var crimson_flag: Node = null
	for f in flags:
		var ft: int = int(_get_prop_or(f, "team", -1))
		if ft == team_azure:
			azure_flag = f
		elif ft == team_crimson:
			crimson_flag = f

	var azure_base: Node = null
	var crimson_base: Node = null
	for b in bases:
		var bt: int = int(_get_prop_or(b, "team", -1))
		if bt == team_azure:
			azure_base = b
		elif bt == team_crimson:
			crimson_base = b

	if not _assert(azure_flag != null and crimson_flag != null and azure_base != null and crimson_base != null, "Both team flags and base pedestals identified"):
		return

	# Clean reset before deterministic CTF verification
	game_manager.call("restart_match")
	await _step_frames(6, 2)

	# Pause AI brains so bots don't interfere during deterministic state machine checks
	_set_ai_enabled(azure_bots, false)
	_set_ai_enabled(crimson_bots, false)

	var runner: Node3D = human_player if human_player != null else azure_bots[0]
	var defender: Node3D = crimson_bots[0]
	# Move other units out of base zones
	for i in range(azure_bots.size()):
		if azure_bots[i] != runner:
			azure_bots[i].global_position = Vector3(-10.0, 0.0, -10.0 + float(i) * 2.0)
	for i in range(crimson_bots.size()):
		if crimson_bots[i] != defender:
			crimson_bots[i].global_position = Vector3(10.0, 0.0, -10.0 + float(i) * 2.0)

	# Ensure both flags start AT_BASE
	_assert(int(_get_flag_state(crimson_flag)) == state_at_base, "Crimson flag starts AT_BASE")
	_assert(int(_get_flag_state(azure_flag)) == state_at_base, "Azure flag starts AT_BASE")

	# 1. Enemy pickup (Azure picks up Crimson flag)
	runner.global_position = Vector3(22.0, 0.35, 0.0)
	await _step_frames(6, 2)
	if int(_get_flag_state(crimson_flag)) != state_carried and crimson_flag.has_method("pickup"):
		crimson_flag.call("pickup", runner)
		await _step_frames(2, 1)

	_assert(int(_get_flag_state(crimson_flag)) == state_carried, "Enemy pickup transitions Crimson flag to CARRIED")

	# 2. Tag-out near outer corner -> verify flag DROPPED & clamped inside bounds
	runner.global_position = Vector3(27.8, 0.0, 15.8)
	# Clear spawn protection if present
	if "spawn_protection_remaining" in runner:
		runner.set("spawn_protection_remaining", 0.0)
	elif "spawn_protection_timer" in runner:
		runner.set("spawn_protection_timer", 0.0)
	elif "_spawn_protection_timer" in runner:
		runner.set("_spawn_protection_timer", 0.0)

	var max_hp: float = float(_gc.get("MAX_HP"))
	runner.call("take_damage", max_hp + 50.0, runner.global_position + Vector3.UP, Vector3.LEFT, defender)
	await _step_frames(4, 2)

	var drop_pos: Vector3 = (crimson_flag as Node3D).global_position
	var dropped_ok := int(_get_flag_state(crimson_flag)) == state_dropped
	var clamped_ok := absf(drop_pos.x) <= clamp_x + 0.05 and absf(drop_pos.z) <= clamp_z + 0.05
	_assert(dropped_ok, "Tag-out drops carried flag (state=%d)" % int(_get_flag_state(crimson_flag)))
	_assert(clamped_ok, "Dropped flag clamped within playable bounds (pos=%.2f, %.2f)" % [drop_pos.x, drop_pos.z])

	# 3. Friendly instant return (Crimson defender touches dropped Crimson flag after 0.25s drop grace)
	await _step_frames(18, 2)
	defender.global_position = Vector3(drop_pos.x, 0.0, drop_pos.z)
	await _step_frames(6, 2)
	_assert(int(_get_flag_state(crimson_flag)) == state_at_base, "Friendly contact returns dropped Crimson flag instantly to AT_BASE")

	# Pick a living Azure unit as scorer (runner is currently respawning)
	var scorer: Node3D = null
	for candidate in azure_bots:
		if bool(_get_prop_or(candidate, "is_alive", true)):
			scorer = candidate
			break
	if not _assert(scorer != null, "Found alive Azure combatant for capture loop"):
		return

	# 4. Three captures to verify score increment + win condition at 3 (pure physical trigger flow)
	for cap_idx in range(1, 4):
		# Ensure Azure home flag is AT_BASE
		if int(_get_flag_state(azure_flag)) != state_at_base and azure_flag.has_method("return_to_base"):
			azure_flag.call("return_to_base")
		# Pickup Crimson flag
		scorer.global_position = Vector3(22.0, 0.35, 0.0)
		await _step_frames(6, 2)
		# Score at Azure base
		scorer.global_position = Vector3(-22.0, 0.35, 0.0)
		await _step_frames(6, 2)
		_assert(_get_azure_score(game_manager) == cap_idx, "Capture %d increments Azure score to %d (got %d)" % [cap_idx, cap_idx, _get_azure_score(game_manager)])

	var end_state: int = int(_get_match_state(game_manager))
	_assert(end_state == match_over, "Win condition triggers MATCH_OVER at 3 captures (state=%d)" % end_state)

	# 5. restart_match() cleanly resets scores, flags, state, and roster
	game_manager.call("restart_match")
	await _step_frames(6, 2)
	_assert(_get_azure_score(game_manager) == 0 and _get_crimson_score(game_manager) == 0, "restart_match() resets scores to 0-0")
	_assert(int(_get_match_state(game_manager)) == match_playing, "restart_match() restores MatchState.PLAYING")
	_assert(int(_get_flag_state(azure_flag)) == state_at_base and int(_get_flag_state(crimson_flag)) == state_at_base, "restart_match() returns both flags AT_BASE")

	# Verify get_minimap_snapshot() contract
	if game_manager.has_method("get_minimap_snapshot"):
		var snap: Dictionary = game_manager.call("get_minimap_snapshot")
		var c_arr: Array = snap.get("combatants", [])
		var f_arr: Array = snap.get("flags", [])
		_assert(c_arr.size() == 8 and f_arr.size() == 2, "get_minimap_snapshot() returns 8 combatants & 2 flags (got %d, %d)" % [c_arr.size(), f_arr.size()])


func _set_ai_enabled(bots: Array[Node3D], enabled: bool) -> void:
	for b in bots:
		for child in b.get_children():
			var scr: Script = child.get_script()
			if scr != null and scr.resource_path.ends_with("ai_brain.gd"):
				child.set_physics_process(enabled)
				child.set_process(enabled)
		b.velocity = Vector3.ZERO


func _get_flag_state(flag: Node) -> int:
	if "state" in flag:
		return int(flag.get("state"))
	if "flag_state" in flag:
		return int(flag.get("flag_state"))
	if flag.has_method("get_state"):
		return int(flag.call("get_state"))
	return -1


func _get_match_state(gm: Node) -> int:
	if "match_state" in gm:
		return int(gm.get("match_state"))
	if gm.has_method("get_match_state"):
		return int(gm.call("get_match_state"))
	return -1


func _get_azure_score(gm: Node) -> int:
	return _get_team_score(gm, int(_gc.get("Team").get("AZURE")))


func _get_crimson_score(gm: Node) -> int:
	return _get_team_score(gm, int(_gc.get("Team").get("CRIMSON")))


func _get_team_score(gm: Node, team: int) -> int:
	if gm.has_method("get_score"):
		return int(gm.call("get_score", team))
	if "scores" in gm:
		var s: Variant = gm.get("scores")
		if s is Array and s.size() > team:
			return int(s[team])
		if s is Dictionary:
			return int(s.get(team, 0))
	if team == 0 and "azure_score" in gm:
		return int(gm.get("azure_score"))
	if team == 1 and "crimson_score" in gm:
		return int(gm.get("crimson_score"))
	return -1


func _test_keyboard_controls(game_manager: Node, human_player: Node3D, hud_controller: Node) -> void:
	# 1. InputMap actions & key bindings
	var required_actions: Array[String] = [
		"aim_up",
		"aim_down",
		"aim_left",
		"aim_right",
		"aim_rotate_left",
		"aim_rotate_right",
		"toggle_auto_aim",
	]
	var missing_actions: Array[String] = []
	for act in required_actions:
		if not InputMap.has_action(act) or InputMap.action_get_events(act).is_empty():
			missing_actions.append(act)
	_assert(missing_actions.is_empty(), "InputMap contains all keyboard aim/auto-aim actions (missing=%s)" % str(missing_actions))

	var fire_has_mouse := false
	var fire_has_key := false
	if InputMap.has_action("fire"):
		for ev in InputMap.action_get_events("fire"):
			if ev is InputEventMouseButton:
				fire_has_mouse = true
			elif ev is InputEventKey:
				fire_has_key = true
	_assert(fire_has_mouse and fire_has_key, "InputMap 'fire' includes both LMB and keyboard key bindings")

	if not _assert(human_player != null, "Human player available for keyboard control tests"):
		return
	var pc := human_player.get_node_or_null("PlayerController")
	if not _assert(pc != null, "PlayerController node present on human player"):
		return

	# Clean reset so ammo is full (24/24) and match is PLAYING
	game_manager.call("restart_match")
	await _step_frames(6, 4)

	# Clear spawn protection and make sure human is alive
	if "spawn_protection_remaining" in human_player:
		human_player.set("spawn_protection_remaining", 0.0)

	# 2. Holding aim_right puts PlayerController into keyboard mode, aims +X, and auto-fires
	var ammo_before: int = int(_get_prop_or(human_player, "ammo", -1))
	Input.action_press("aim_right")
	await _step_frames(12, 12)
	var is_kb: bool = bool(pc.call("is_keyboard_mode")) if pc.has_method("is_keyboard_mode") else false
	var aim_after_right: Vector3 = human_player.call("get_aim_direction") if human_player.has_method("get_aim_direction") else Vector3.ZERO
	var ammo_after_right: int = int(_get_prop_or(human_player, "ammo", -1))
	Input.action_release("aim_right")
	await _step_frames(2, 2)

	_assert(is_kb, "Holding aim_right keeps PlayerController in KEYBOARD mode")
	_assert(aim_after_right.x > 0.9, "Holding aim_right aims toward +X (aim=%.2f, %.2f)" % [aim_after_right.x, aim_after_right.z])
	_assert(ammo_after_right < ammo_before, "Holding aim_right auto-fires without mouse (ammo %d -> %d)" % [ammo_before, ammo_after_right])

	# 3. Holding aim_rotate_left (Q) rotates aim direction cleanly
	var dir_before_q: Vector3 = human_player.call("get_aim_direction")
	Input.action_press("aim_rotate_left")
	await _step_frames(14, 14)
	var dir_after_q: Vector3 = human_player.call("get_aim_direction")
	Input.action_release("aim_rotate_left")
	await _step_frames(2, 2)
	var angle_delta_deg := rad_to_deg(dir_before_q.angle_to(dir_after_q))
	_assert(angle_delta_deg > 10.0, "Holding aim_rotate_left (Q) rotates aim smoothly (delta=%.1f deg)" % angle_delta_deg)

	# 4. Pressing 'fire' action in keyboard mode shoots without mouse, and toggle_auto_aim flips flag
	var ammo_before_fire: int = int(_get_prop_or(human_player, "ammo", -1))
	Input.action_press("fire")
	await _step_frames(10, 10)
	var ammo_after_fire: int = int(_get_prop_or(human_player, "ammo", -1))
	Input.action_release("fire")
	await _step_frames(2, 2)
	_assert(ammo_after_fire < ammo_before_fire, "Keyboard 'fire' action shoots without mouse (ammo %d -> %d)" % [ammo_before_fire, ammo_after_fire])

	var auto_before: bool = bool(pc.call("is_auto_aim_enabled")) if pc.has_method("is_auto_aim_enabled") else true
	Input.action_press("toggle_auto_aim")
	await _step_frames(2, 4)
	Input.action_release("toggle_auto_aim")
	await _step_frames(2, 2)
	var auto_after: bool = bool(pc.call("is_auto_aim_enabled")) if pc.has_method("is_auto_aim_enabled") else auto_before
	_assert(auto_after != auto_before, "toggle_auto_aim flips is_auto_aim_enabled() (%s -> %s)" % [str(auto_before), str(auto_after)])

	# 5. HUD control mode badge updates & KeybindPill shows keyboard hints
	var all_labels: Array[Node] = []
	_find_all_of_class(hud_controller, "Label", all_labels)
	var found_mode_badge := false
	var found_kb_hint := false
	var badge_text_seen := ""
	for n in all_labels:
		var lbl := n as Label
		var txt := lbl.text
		if "KB" in txt and ("MANUAL" in txt or "AUTO-AIM" in txt):
			found_mode_badge = true
			badge_text_seen = txt
		if "WASD" in txt and ("Auto-Aim" in txt or "Aim+Fire" in txt):
			found_kb_hint = true
	_assert(found_mode_badge and ("MANUAL" in badge_text_seen if not auto_after else "AUTO-AIM" in badge_text_seen), "HUD control mode badge reflects toggled state (seen='%s')" % badge_text_seen)
	_assert(found_kb_hint, "HUD KeybindPill displays updated full-keyboard control hints")


func _test_difficulty_and_rewards(
	game_manager: Node,
	azure_bots: Array[Node3D],
	crimson_bots: Array[Node3D],
	human_player: Node3D,
	hud_controller: Node
) -> void:
	game_manager.call("restart_match")
	await _step_frames(6, 2)
	_set_ai_enabled(azure_bots, false)
	_set_ai_enabled(crimson_bots, false)

	var max_hp: float = float(_gc.get("MAX_HP"))
	var pickup_mgr: Node = game_manager.call("get_pickup_manager") if game_manager.has_method("get_pickup_manager") else null
	if not _assert(pickup_mgr != null, "PickupManager present via GameManager.get_pickup_manager()"):
		return

	# 1. Asymmetric respawn timers: Crimson = 10.0s, Azure = 3.0s
	var cr_victim: Node3D = crimson_bots[0]
	var az_victim: Node3D = azure_bots[azure_bots.size() - 1]
	if az_victim == human_player and azure_bots.size() > 1:
		az_victim = azure_bots[0]
	cr_victim.set("spawn_protection_remaining", 0.0)
	az_victim.set("spawn_protection_remaining", 0.0)
	cr_victim.call("take_damage", max_hp + 50.0, cr_victim.global_position, Vector3.UP, human_player)
	az_victim.call("take_damage", max_hp + 50.0, az_victim.global_position, Vector3.UP, cr_victim)
	await _step_frames(2, 1)
	var cr_respawn: float = float(game_manager.call("get_respawn_remaining", cr_victim))
	var az_respawn: float = float(game_manager.call("get_respawn_remaining", az_victim))
	_assert(cr_respawn > 9.5 and cr_respawn <= 10.1, "Crimson enemy tag-out respawn CD is 10.0s (got %.2fs)" % cr_respawn)
	_assert(az_respawn > 2.5 and az_respawn <= 3.1, "Azure team tag-out respawn CD stays 3.0s (got %.2fs)" % az_respawn)

	# 2. Health Bottle: full HP rejected, injured HP heals 40->90, expiry relocates to different position
	game_manager.call("restart_match")
	await _step_frames(6, 2)
	_set_ai_enabled(azure_bots, false)
	_set_ai_enabled(crimson_bots, false)
	human_player.set("spawn_protection_remaining", 0.0)
	for u in azure_bots:
		if u != human_player:
			u.global_position = Vector3(-24.0, 0.0, 12.0)

	var bottle_test: Node3D = pickup_mgr.call("force_spawn_health_bottle", Vector3(0.0, 0.0, 5.0))
	await _step_frames(2, 1)
	var full_hp_res: bool = bool(bottle_test.call("try_collect_by", human_player))
	_assert(not full_hp_res and absf(float(human_player.get("hp")) - max_hp) < 0.01, "Health Bottle does NOT consume at full 100 HP")

	human_player.set("hp", 40.0)
	var hurt_res: bool = bool(bottle_test.call("try_collect_by", human_player))
	var hp_after_heal: float = float(human_player.get("hp"))
	_assert(hurt_res and absf(hp_after_heal - 90.0) < 0.01, "Health Bottle heals injured player 40 -> 90 HP (got %.1f)" % hp_after_heal)

	# Verify expiry removes old bottle and spawns replacement at a different random position
	var active_bottles: Array = pickup_mgr.call("get_active_health_bottles")
	var reloc_ok := false
	if not active_bottles.is_empty():
		var slot_bottle: Node3D = active_bottles[0]
		var old_pos: Vector3 = slot_bottle.global_position
		slot_bottle.set("lifetime_remaining", 0.05)
		await _step_frames(8, 2)
		var new_bottles: Array = pickup_mgr.call("get_active_health_bottles")
		if not new_bottles.is_empty() and is_instance_valid(new_bottles[0]):
			var new_pos: Vector3 = (new_bottles[0] as Node3D).global_position
			reloc_ok = new_pos.distance_to(old_pos) > 1.0 and new_bottles[0] != slot_bottle
			_assert(reloc_ok, "Expired Health Bottle relocated to different position (dist=%.2fm)" % new_pos.distance_to(old_pos))
		else:
			_assert(false, "Expired Health Bottle spawned a replacement")
	else:
		_assert(false, "Active Health Bottle slot available for expiry relocation test")

	# 3. Super Star schedule (2 randomized timestamps, max 2 per match)
	var sched: Array = pickup_mgr.call("get_star_schedule")
	var match_dur: float = float(_gc.get("MATCH_DURATION_SEC"))
	var sched_ok := sched.size() == 2 and float(sched[0]) > 0.0 and float(sched[1]) > float(sched[0]) and float(sched[1]) < match_dur
	_assert(sched_ok, "Super Star schedule has exactly 2 sorted timestamps in match (sched=%s)" % str(sched))

	# Simulate full match clock progression through pickup_mgr.tick() and verify strictly 2 stars spawn
	pickup_mgr.call("reset_match")
	for _step in range(25):
		pickup_mgr.call("tick", 10.0)
		var curr_star: Node3D = pickup_mgr.call("get_active_super_star")
		if curr_star != null and is_instance_valid(curr_star):
			curr_star.call("try_collect_by", human_player)
	var spawned_count: int = int(pickup_mgr.call("get_stars_spawned_count"))
	_assert(spawned_count == 2, "Advancing full match clock spawns strictly 2 Super Stars (got %d)" % spawned_count)

	# 4. Super Star pickup -> 7.0s invincibility, zero damage taken, HUD banner visible, then expires cleanly
	pickup_mgr.call("reset_match")
	await _step_frames(4, 2)
	human_player.set("hp", 90.0)
	human_player.set("spawn_protection_remaining", 0.0)
	var star_node: Node3D = pickup_mgr.call("force_spawn_super_star", Vector3(2.0, 0.0, 0.0))
	await _step_frames(2, 1)
	var star_has_star_mesh := star_node.find_child("*SuperStar*", true, false) != null
	_assert(star_has_star_mesh and int(star_node.get("pickup_type")) == 1, "Super Star pickup actually instantiates SuperStar 3D model (not HealthBottle)")

	# Verify minimap snapshot reports active pickups cleanly
	var snap: Dictionary = game_manager.call("get_minimap_snapshot")
	var pickups_snap: Array = snap.get("pickups", [])
	var saw_health_snap := false
	var saw_star_snap := false
	for p in pickups_snap:
		if str(p.get("type", "")) == "health":
			saw_health_snap = true
		elif str(p.get("type", "")) == "star":
			saw_star_snap = true
	_assert(saw_health_snap and saw_star_snap, "get_minimap_snapshot()['pickups'] reports health & star pickups (count=%d)" % pickups_snap.size())

	var star_picked: bool = bool(star_node.call("try_collect_by", human_player))
	await _step_frames(2, 2)
	var is_inv: bool = bool(human_player.call("is_invincible"))
	var shield_rem: float = float(human_player.get("star_shield_remaining"))
	human_player.call("take_damage", 150.0, human_player.global_position, Vector3.UP, cr_victim)
	var hp_during_shield: float = float(human_player.get("hp"))
	var star_banner := hud_controller.get_node_or_null("Root/BottomLeft/StarShieldBanner") as Control
	var banner_visible := star_banner != null and star_banner.visible

	_assert(star_picked and is_inv and shield_rem > 6.5, "Super Star grants 7.0s invincibility (rem=%.2fs)" % shield_rem)
	_assert(absf(hp_during_shield - 90.0) < 0.01, "Star Shield blocks 150 damage completely (hp=%.1f)" % hp_during_shield)
	_assert(banner_visible, "HUD StarShieldBanner visible during active Super Star Shield")

	# Fast-forward remaining shield duration to expiration and verify damage resumes cleanly
	human_player.set("star_shield_remaining", 0.02)
	await _step_frames(6, 2)
	var inv_after: bool = bool(human_player.call("is_invincible"))
	human_player.call("take_damage", 25.0, human_player.global_position, Vector3.UP, cr_victim)
	var hp_after_expiry: float = float(human_player.get("hp"))
	_assert(not inv_after and hp_after_expiry < 90.0, "After Star Shield expires, invincibility ends and damage resumes (hp %.1f -> %.1f)" % [hp_during_shield, hp_after_expiry])
	_assert(star_banner == null or not star_banner.visible, "HUD StarShieldBanner hides after Star Shield expires")


func _test_mobile_touch_and_hud(game_manager: Node, human_player: Node3D, hud_controller: Node) -> void:
	game_manager.call("restart_match")
	await _step_frames(6, 2)
	var pc := human_player.get_node_or_null("PlayerController")
	if not _assert(pc != null, "PlayerController available for mobile touch tests"):
		return

	var keybind_pill := hud_controller.get_node_or_null("Root/BottomLeft/KeybindPill") as Control
	var touch_controls := hud_controller.get_node_or_null("Root/TouchControls") as Control
	var bottom_left := hud_controller.get_node_or_null("Root/BottomLeft") as Control
	var rotate_overlay := hud_controller.get_node_or_null("Root/RotateOverlay") as Control
	if not _assert(touch_controls != null and bottom_left != null and rotate_overlay != null, "HUD contains TouchControls, BottomLeft, and RotateOverlay nodes"):
		return

	# 1. Enter touch mode via synthetic InputEventScreenTouch
	var touch_ev := InputEventScreenTouch.new()
	touch_ev.index = 0
	touch_ev.pressed = true
	touch_ev.position = Vector2(180.0, 260.0)
	pc.call("_input", touch_ev)
	await _step_frames(3, 3)

	var in_touch: bool = bool(pc.call("is_touch_mode"))
	var pill_hidden := keybind_pill == null or not keybind_pill.visible
	var touch_shown := touch_controls.visible
	var moved_to_top_left := bottom_left.global_position.y < 150.0
	_assert(in_touch, "InputEventScreenTouch enters TOUCH mode")
	_assert(pill_hidden and touch_shown, "TOUCH mode hides KeybindPill and shows TouchControls (pill_vis=%s, touch_vis=%s)" % [str(not pill_hidden), str(touch_shown)])
	_assert(moved_to_top_left, "TOUCH mode moves BottomLeft status card to Top-Left (y=%.1f)" % bottom_left.global_position.y)

	# 2. Virtual movement, manual aim+fire, quick-fire, dash, reload, auto-aim toggle
	var pos_before: Vector3 = human_player.global_position
	pc.call("set_touch_move_vector", Vector2(0.0, -1.0))
	await _step_frames(10, 2)
	pc.call("set_touch_move_vector", Vector2.ZERO)
	var moved_z: float = pos_before.z - human_player.global_position.z
	_assert(moved_z > 0.3, "set_touch_move_vector moves player smoothly (delta_z=%.2fm)" % moved_z)

	var ammo_before_aim: int = int(_get_prop_or(human_player, "ammo", -1))
	pc.call("set_touch_aim_vector", Vector2(1.0, 0.0), true)
	await _step_frames(10, 2)
	var aim_vec: Vector3 = human_player.call("get_aim_direction")
	var ammo_after_aim: int = int(_get_prop_or(human_player, "ammo", -1))
	pc.call("set_touch_aim_vector", Vector2.ZERO, false)
	_assert(aim_vec.x > 0.9 and ammo_after_aim < ammo_before_aim, "set_touch_aim_vector aims +X and auto-fires (aim=%.2f, ammo %d->%d)" % [aim_vec.x, ammo_before_aim, ammo_after_aim])

	# Wait fire interval then test quick-fire
	await _step_frames(10, 1)
	var ammo_before_qf: int = int(_get_prop_or(human_player, "ammo", -1))
	pc.call("set_touch_quick_fire", true)
	await _step_frames(10, 2)
	var ammo_after_qf: int = int(_get_prop_or(human_player, "ammo", -1))
	pc.call("set_touch_quick_fire", false)
	_assert(ammo_after_qf < ammo_before_qf, "set_touch_quick_fire fires with Smart Auto-Aim (ammo %d->%d)" % [ammo_before_qf, ammo_after_qf])

	# Dash & reload & auto-aim toggle
	pc.call("trigger_touch_dash")
	await _step_frames(2, 1)
	var dash_cd: float = float(_get_prop_or(human_player, "dash_cooldown_remaining", 0.0))
	_assert(dash_cd > 0.5, "trigger_touch_dash triggers dash cooldown (cd=%.2fs)" % dash_cd)

	pc.call("trigger_touch_reload")
	await _step_frames(2, 1)
	var reloading: bool = bool(_get_prop_or(human_player, "is_reloading", false))
	_assert(reloading, "trigger_touch_reload starts reloading")

	var auto_before: bool = bool(pc.call("is_auto_aim_enabled"))
	pc.call("toggle_touch_auto_aim")
	var auto_after: bool = bool(pc.call("is_auto_aim_enabled"))
	_assert(auto_after != auto_before, "toggle_touch_auto_aim flips auto-aim (%s -> %s)" % [str(auto_before), str(auto_after)])

	# 3. Emulated mouse events must NOT exit TOUCH mode; real mouse switches cleanly back
	var emu_motion := InputEventMouseMotion.new()
	emu_motion.device = InputEvent.DEVICE_ID_EMULATION
	emu_motion.relative = Vector2(24.0, 18.0)
	emu_motion.position = Vector2(500.0, 300.0)
	pc.call("_input", emu_motion)
	await _step_frames(2, 1)
	_assert(bool(pc.call("is_touch_mode")), "Emulated mouse event (DEVICE_ID_EMULATION) does NOT exit TOUCH mode")

	# Real physical keyboard key (matching physical_keycode bindings) exits TOUCH mode back to KEYBOARD
	var real_key := InputEventKey.new()
	real_key.pressed = true
	real_key.echo = false
	real_key.keycode = KEY_Q
	real_key.physical_keycode = KEY_Q
	pc.call("_input", real_key)
	await _step_frames(2, 2)
	_assert(not bool(pc.call("is_touch_mode")) and str(pc.call("get_control_mode_name")) == "KEYBOARD", "Real keyboard key exits TOUCH mode back to KEYBOARD cleanly (mode=%s)" % str(pc.call("get_control_mode_name")))

	# 4. Portrait viewport aspect ratio shows RotateOverlay in touch mode
	pc.call("set_touch_mode", true)
	var orig_size: Vector2i = root.size
	root.size = Vector2i(390, 844)
	if hud_controller.has_method("_apply_responsive_layout"):
		hud_controller.call("_apply_responsive_layout")
	await _step_frames(2, 3)
	var rot_vis_portrait := rotate_overlay.visible
	root.size = Vector2i(844, 390)
	if hud_controller.has_method("_apply_responsive_layout"):
		hud_controller.call("_apply_responsive_layout")
	await _step_frames(2, 2)
	var rot_vis_landscape := rotate_overlay.visible
	root.size = orig_size
	_assert(rot_vis_portrait, "Portrait viewport ratio shows RotateOverlay in TOUCH mode")
	_assert(not rot_vis_landscape, "Landscape viewport hides RotateOverlay again")


func _test_weapon_progression(
	game_manager: Node,
	flags: Array[Node],
	azure_bots: Array[Node3D],
	crimson_bots: Array[Node3D],
	human_player: Node3D,
	projectile_pool: Node,
	hud_controller: Node
) -> void:
	var prog: Variant = game_manager.call("get_progression_manager") if game_manager.has_method("get_progression_manager") else null
	if not _assert(prog != null, "ProgressionManager available via GameManager.get_progression_manager()"):
		return

	# Disable saving to disk so smoke test never mutates user save
	prog.set("save_enabled", false)
	prog.call("reset_progress")
	game_manager.call("restart_match")
	await _step_frames(6, 2)
	_set_ai_enabled(azure_bots, false)
	_set_ai_enabled(crimson_bots, false)
	var pc := human_player.get_node_or_null("PlayerController")
	if pc != null:
		pc.call("set_touch_mode", false)

	# 0. Production default has unlocks_enforced == true
	var prod_snap: Dictionary = game_manager.call("get_progression_snapshot")
	_assert(bool(prod_snap.get("unlocks_enforced", false)), "Production default has unlocks_enforced == true")

	# 0b. Stage 1 Free Test Mode check (unlocks_enforced = false): all 4 guns unlocked immediately at 0 wins
	prog.set("unlocks_enforced", false)
	var s1_snap: Dictionary = game_manager.call("get_progression_snapshot")
	_assert(not bool(s1_snap.get("unlocks_enforced", true)), "Free Test Mode sets unlocks_enforced == false")
	_assert((s1_snap.get("unlocked", []) as Array).size() == 4, "Free Test Mode unlocks all 4 weapons immediately at 0 wins")
	var s1_smg_ok: bool = bool(game_manager.call("try_select_player_weapon", "rapid_smg"))
	var smg_cfg: Dictionary = human_player.get("weapon_cfg")
	_assert(s1_smg_ok and int(human_player.get("max_ammo")) == 36 and is_equal_approx(float(smg_cfg.get("move_speed_mult", 1.0)), 1.06), "Stage 1 SMG selectable immediately (max_ammo=36, move_speed_mult=1.06)")
	var s1_sg_ok: bool = bool(game_manager.call("try_select_player_weapon", "scatter_shotgun"))
	projectile_pool.call("clear_all_projectiles")
	await _step_frames(2, 1)
	human_player.set("_fire_cooldown", 0.0)
	human_player.call("try_fire")
	await _step_frames(1, 1)
	var s1_pellets := 0
	var s1_proj_nodes: Array[Node] = []
	_find_nodes_by_script_path(projectile_pool, "paintball_projectile.gd", s1_proj_nodes)
	for ch in s1_proj_nodes:
		if ch is Node3D and (ch as Node3D).visible:
			s1_pellets += 1
	_assert(s1_sg_ok and int(human_player.get("max_ammo")) == 10 and s1_pellets == 5, "Stage 1 Shotgun selectable immediately (max_ammo=10, 5 pellets fired, got %d)" % s1_pellets)
	var s1_rail_ok: bool = bool(game_manager.call("try_select_player_weapon", "rail_sniper"))
	var rail_cfg: Dictionary = human_player.get("weapon_cfg")
	_assert(s1_rail_ok and is_equal_approx(float(rail_cfg.get("projectile_speed", 0.0)), 72.0) and is_equal_approx(float(rail_cfg.get("damage", 0.0)), 55.0), "Stage 1 Railgun tuned to 72 m/s & 55 DMG")

	# Now switch to Stage 2 gating (unlocks_enforced = true) to keep win-reward progression verified
	prog.set("unlocks_enforced", true)
	prog.call("reset_progress")
	game_manager.call("restart_match")
	await _step_frames(6, 2)
	_set_ai_enabled(azure_bots, false)
	_set_ai_enabled(crimson_bots, false)

	var team_azure: int = int(_gc.get("Team").get("AZURE"))
	var team_crimson: int = int(_gc.get("Team").get("CRIMSON"))
	var azure_flag: Node = null
	var crimson_flag: Node = null
	for f in flags:
		var ft: int = int(_get_prop_or(f, "team", -1))
		if ft == team_azure:
			azure_flag = f
		elif ft == team_crimson:
			crimson_flag = f

	# 1. Stage 2 start state: 0 wins, T1 unlocked, T2 locked
	var snap0: Dictionary = game_manager.call("get_progression_snapshot")
	var unlocked0: Array = snap0.get("unlocked", [])
	_assert(int(snap0.get("total_wins", -1)) == 0, "Stage 2 progression starts with total_wins == 0")
	_assert("starter_carbine" in unlocked0 and not ("rapid_smg" in unlocked0), "Stage 2 only starter_carbine unlocked at 0 wins")
	_assert(not bool(game_manager.call("try_select_player_weapon", "rapid_smg")), "Stage 2 try_select_player_weapon('rapid_smg') returns false while locked")

	# Helper loop for winning a match (3 Azure captures)
	for win_num in range(1, 4):
		if win_num > 1:
			game_manager.call("restart_match")
			await _step_frames(4, 2)
			_set_ai_enabled(azure_bots, false)
			_set_ai_enabled(crimson_bots, false)
		for _cap in range(3):
			if azure_flag != null and azure_flag.has_method("return_to_base"):
				azure_flag.call("return_to_base")
			if crimson_flag != null and crimson_flag.has_method("return_to_base"):
				crimson_flag.call("return_to_base")
			human_player.global_position = Vector3(22.0, 0.35, 0.0)
			await _step_frames(5, 1)
			human_player.global_position = Vector3(-22.0, 0.35, 0.0)
			await _step_frames(5, 1)

		var snap: Dictionary = game_manager.call("get_progression_snapshot")
		var newly: Array = snap.get("newly_unlocked", [])
		_assert(int(snap.get("total_wins", -1)) == win_num, "After Win %d, total_wins == %d (got %d)" % [win_num, win_num, int(snap.get("total_wins", -1))])

		if win_num == 1:
			_assert("rapid_smg" in newly, "Win 1 newly unlocks rapid_smg (newly=%s)" % str(newly))
			var sel_smg: bool = bool(game_manager.call("try_select_player_weapon", "rapid_smg"))
			await _step_frames(2, 2)
			_assert(sel_smg and int(human_player.get("max_ammo")) == 36, "Equipping rapid_smg succeeds and sets max_ammo == 36 (got %d)" % int(human_player.get("max_ammo")))
			var end_overlay := hud_controller.get_node_or_null("Root/MatchEndOverlay") as Control
			var card_count: int = int(hud_controller.call("get_weapon_card_count")) if hud_controller.has_method("get_weapon_card_count") else 0
			_assert(end_overlay != null and end_overlay.visible and card_count >= 4, "MatchEndOverlay visible with >=4 weapon reward cards (count=%d)" % card_count)
		elif win_num == 2:
			_assert("scatter_shotgun" in newly, "Win 2 newly unlocks scatter_shotgun (newly=%s)" % str(newly))
			var sel_sg: bool = bool(game_manager.call("try_select_player_weapon", "scatter_shotgun"))
			projectile_pool.call("clear_all_projectiles")
			await _step_frames(2, 1)
			human_player.set("_fire_cooldown", 0.0)
			human_player.call("try_fire")
			await _step_frames(1, 1)
			var active_pellets := 0
			var proj_nodes: Array[Node] = []
			_find_nodes_by_script_path(projectile_pool, "paintball_projectile.gd", proj_nodes)
			for ch in proj_nodes:
				if ch is Node3D and (ch as Node3D).visible:
					active_pellets += 1
			_assert(sel_sg and active_pellets == 5, "Scatter Shotgun fires 5 active pellets in a single shot (got %d)" % active_pellets)
		elif win_num == 3:
			_assert("rail_sniper" in newly, "Win 3 newly unlocks rail_sniper (newly=%s)" % str(newly))
			var sel_rail: bool = bool(game_manager.call("try_select_player_weapon", "rail_sniper"))
			_assert(sel_rail and str(human_player.get("weapon_id")) == "rail_sniper", "Equipping rail_sniper succeeds")

	# 2. Railgun 2-shot KO check (55 dmg x 2 = 110 >= 100 HP)
	game_manager.call("restart_match")
	await _step_frames(4, 2)
	_set_ai_enabled(azure_bots, false)
	_set_ai_enabled(crimson_bots, false)
	_assert(str(human_player.get("weapon_id")) == "rail_sniper", "restart_match() preserves equipped rail_sniper")
	var snap_after: Dictionary = game_manager.call("get_progression_snapshot")
	_assert((snap_after.get("unlocked", []) as Array).size() == 4, "restart_match() preserves all 4 unlocked weapons")

	var target: Node3D = crimson_bots[0]
	if pc != null:
		pc.set_process(false)
	human_player.global_position = Vector3(-4.0, 0.0, 4.0)
	target.global_position = Vector3(4.0, 0.0, 4.0)
	target.velocity = Vector3.ZERO
	target.set("_knockback_vel", Vector3.ZERO)
	target.set("spawn_protection_remaining", 0.0)
	target.set("hp", 100.0)
	human_player.set("spawn_protection_remaining", 0.0)
	projectile_pool.call("clear_all_projectiles")
	await _step_frames(2, 1)
	human_player.set("_fire_cooldown", 0.0)
	human_player.call("set_aim_direction", Vector3.RIGHT)
	human_player.call("try_fire")
	await _step_frames(20, 1)
	var hp_after_1: float = float(target.get("hp"))
	target.global_position = Vector3(4.0, 0.0, 4.0)
	target.velocity = Vector3.ZERO
	target.set("_knockback_vel", Vector3.ZERO)
	human_player.call("set_aim_direction", Vector3.RIGHT)
	human_player.set("_fire_cooldown", 0.0)
	human_player.call("try_fire")
	await _step_frames(20, 1)
	var hp_after_2: float = float(target.get("hp"))
	var alive_after_2: bool = bool(target.get("is_alive"))
	if pc != null:
		pc.set_process(true)
	_assert(hp_after_1 <= 46.0 and hp_after_1 >= 44.0 and not alive_after_2, "Railgun hits deal ~55 dmg and tag out full-HP enemy in 2 shots (hp1=%.1f, hp2=%.1f, alive2=%s)" % [hp_after_1, hp_after_2, str(alive_after_2)])

	# 3. Clean up Arsenal modal check
	if hud_controller.has_method("open_arsenal") and hud_controller.has_method("close_arsenal"):
		hud_controller.call("open_arsenal")
		var opened := bool(hud_controller.call("is_arsenal_open"))
		hud_controller.call("close_arsenal")
		var closed := not bool(hud_controller.call("is_arsenal_open"))
		_assert(opened and closed, "HUD Arsenal modal opens and closes cleanly")


func _test_team_size_modes(game_manager: Node, flags: Array[Node], hud_controller: Node) -> void:
	var half_x: float = float(_gc.get("FIELD_HALF_X"))
	var half_z: float = float(_gc.get("FIELD_HALF_Z"))
	var state_at_base: int = int(_gc.get("FlagState").get("AT_BASE"))

	# 1. Default 4v4
	_assert(int(game_manager.call("get_team_size")) == 4, "Default team size is 4 (4v4)")
	var def_units: Array = game_manager.call("get_combatants", -1)
	_assert(def_units.size() == 8, "Default 4v4 has 8 combatants (got %d)" % def_units.size())

	# 2. Switch to 2v2 (check flags safely AT_BASE even if carried right before switch!)
	var az_before: Array = game_manager.call("get_combatants", 0)
	if not az_before.is_empty() and flags.size() == 2:
		var cr_flag: Node = flags[1] if int(_get_prop_or(flags[1], "team", -1)) == 1 else flags[0]
		if cr_flag.has_method("pickup"):
			cr_flag.call("pickup", az_before[0])
			await _step_frames(2, 1)

	var ok2: bool = bool(game_manager.call("set_team_size", 2, true))
	await _step_frames(4, 2)
	var units2_az: Array = game_manager.call("get_combatants", 0)
	var units2_cr: Array = game_manager.call("get_combatants", 1)
	var snap2: Dictionary = game_manager.call("get_minimap_snapshot")
	var flags_ok_2 := true
	for f in flags:
		if int(_get_flag_state(f)) != state_at_base:
			flags_ok_2 = false
	var humans2 := 0
	for u in units2_az:
		if is_instance_valid(u) and bool(_get_prop_or(u, "is_human", false)):
			humans2 += 1
	_assert(ok2 and units2_az.size() == 2 and units2_cr.size() == 2 and humans2 == 1, "2v2 spawns 2 Azure (1 human) & 2 Crimson")
	_assert((snap2.get("combatants", []) as Array).size() == 4, "2v2 minimap snapshot has 4 combatants")
	_assert(flags_ok_2, "2v2 switch cleanly returns flags AT_BASE with zero dangling carriers")
	var mode_pill := hud_controller.find_child("ModePillButton", true, false) as Button
	_assert(mode_pill != null and "2v2" in mode_pill.text.to_lower(), "HUD mode pill updates to '2v2' (text='%s')" % (mode_pill.text if mode_pill != null else "null"))

	# 3. Switch to 3v3
	var ok3: bool = bool(game_manager.call("set_team_size", 3, true))
	await _step_frames(4, 2)
	var snap3: Dictionary = game_manager.call("get_minimap_snapshot")
	_assert(ok3 and (snap3.get("combatants", []) as Array).size() == 6, "3v3 spawns 6 combatants in minimap snapshot")
	_assert(mode_pill != null and "3v3" in mode_pill.text.to_lower(), "HUD mode pill updates to '3v3' (text='%s')" % (mode_pill.text if mode_pill != null else "null"))

	# 4. Switch to 5v5 -> 10 combatants, non-overlapping spawns inside bounds, AI bots move cleanly
	var ok5: bool = bool(game_manager.call("set_team_size", 5, true))
	await _step_frames(4, 2)
	var units5: Array = game_manager.call("get_combatants", -1)
	var units5_az: Array = game_manager.call("get_combatants", 0)
	var units5_cr: Array = game_manager.call("get_combatants", 1)
	var snap5: Dictionary = game_manager.call("get_minimap_snapshot")
	var humans5 := 0
	var spawns_in_bounds := true
	var min_spawn_dist := 999.0
	var start_pos5: Dictionary = {}
	for i in units5.size():
		var u := units5[i] as Node3D
		if not is_instance_valid(u):
			spawns_in_bounds = false
			continue
		if bool(_get_prop_or(u, "is_human", false)):
			humans5 += 1
		var p := u.global_position
		start_pos5[u.get_instance_id()] = p
		if absf(p.x) >= half_x - 1.0 or absf(p.z) >= half_z - 1.0:
			spawns_in_bounds = false
		for j in range(i + 1, units5.size()):
			var u2 := units5[j] as Node3D
			if is_instance_valid(u2):
				var d := Vector2(p.x - u2.global_position.x, p.z - u2.global_position.z).length()
				min_spawn_dist = minf(min_spawn_dist, d)
	await _step_frames(35, 2)
	var moved5 := 0
	for u in units5:
		if is_instance_valid(u) and not bool(_get_prop_or(u, "is_human", false)):
			var sp: Vector3 = start_pos5[u.get_instance_id()]
			if Vector2((u as Node3D).global_position.x - sp.x, (u as Node3D).global_position.z - sp.z).length() > 0.35:
				moved5 += 1
	_assert(ok5 and units5_az.size() == 5 and units5_cr.size() == 5 and humans5 == 1, "5v5 spawns 5 Azure (1 human) & 5 Crimson")
	_assert((snap5.get("combatants", []) as Array).size() == 10, "5v5 minimap snapshot has 10 combatants")
	_assert(spawns_in_bounds and min_spawn_dist >= 2.0, "5v5 spawns non-overlapping inside bounds (min_dist=%.2fm)" % min_spawn_dist)
	_assert(moved5 >= 6, "5v5 AI bots move smoothly along NavMesh (%d/9 moved >0.35m)" % moved5)
	_assert(mode_pill != null and "5v5" in mode_pill.text.to_lower(), "HUD mode pill updates to '5v5' (text='%s')" % (mode_pill.text if mode_pill != null else "null"))

	# 5. Invalid sizes rejected & switch back to 4v4
	var bad1: bool = bool(game_manager.call("set_team_size", 1, true))
	var bad6: bool = bool(game_manager.call("set_team_size", 6, true))
	_assert(not bad1 and not bad6 and int(game_manager.call("get_team_size")) == 5, "Invalid team sizes (1, 6) return false without mutating state")

	var ok4: bool = bool(game_manager.call("set_team_size", 4, true))
	await _step_frames(3, 2)
	var units4: Array = game_manager.call("get_combatants", -1)
	_assert(ok4 and units4.size() == 8, "Switching back to 4v4 restores 8 combatants")

	# 6. ModeSelectOverlay open/close & card count
	if hud_controller.has_method("open_mode_select") and hud_controller.has_method("close_mode_select"):
		hud_controller.call("open_mode_select")
		var opened := bool(hud_controller.call("is_mode_select_open"))
		var card_cnt: int = int(hud_controller.call("get_mode_card_count"))
		hud_controller.call("close_mode_select")
		var closed := not bool(hud_controller.call("is_mode_select_open"))
		_assert(opened and closed and card_cnt == 4, "ModeSelectOverlay opens/closes cleanly with 4 mode cards (count=%d)" % card_cnt)


func _test_mobile_fixes(game_manager: Node, hud_controller: Node) -> void:
	var human: Node3D = game_manager.call("get_human_player")
	if not _assert(human != null, "Human player present for mobile fix checks"):
		return
	var pc := human.get_node_or_null("PlayerController")
	var touch_controls := hud_controller.get_node_or_null("Root/TouchControls") as Control
	var mob_mode_btn := hud_controller.find_child("MobileModeButton", true, false) as Button
	var mob_ars_btn := hud_controller.find_child("MobileArsenalButton", true, false) as Button
	var mode_card := hud_controller.find_child("ModeCard", true, false) as Control
	var status_card := hud_controller.find_child("StatusCard", true, false) as Control
	var minimap_frame := hud_controller.find_child("MinimapFrame", true, false) as Control
	var start_overlay := hud_controller.get_node_or_null("Root/MobileStartOverlay") as Control
	if not _assert(pc != null and touch_controls != null and mob_mode_btn != null and mob_ars_btn != null and mode_card != null and status_card != null and minimap_frame != null and start_overlay != null, "Mobile fix UI nodes present (ActionBar buttons, ModeCard, StatusCard, MinimapFrame, MobileStartOverlay)"):
		return

	var orig_size: Vector2i = root.size
	var orig_mode: int = root.content_scale_mode
	var orig_factor: float = root.content_scale_factor
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	pc.call("set_touch_mode", true)

	# 1. iPhone Landscape (844x390) under production CANVAS_ITEMS
	root.size = Vector2i(844, 390)
	if hud_controller.has_method("_apply_responsive_layout"):
		hud_controller.call("_apply_responsive_layout")
	await _step_frames(2, 3)
	var ip_vp := hud_controller.get_viewport().get_visible_rect().size
	_assert(root.content_scale_factor > 1.8 and ip_vp.x < 1000.0, "iPhone 844x390 CANVAS_ITEMS scales cleanly into phone HUD (factor=%.3f, vp=%s)" % [root.content_scale_factor, str(ip_vp)])
	var m_ip_rect := mob_mode_btn.get_global_rect()
	var a_ip_rect := mob_ars_btn.get_global_rect()
	_assert(mob_mode_btn.visible and mob_ars_btn.visible and m_ip_rect.size.x >= 100.0 and m_ip_rect.size.y >= 36.0 and a_ip_rect.size.x >= 100.0 and a_ip_rect.size.y >= 36.0, "MobileActionBar visible & >=100x36 at 844x390 (mode=%s, ars=%s)" % [str(m_ip_rect.size), str(a_ip_rect.size)])

	var tap_ip := InputEventScreenTouch.new()
	tap_ip.index = 9
	tap_ip.pressed = true
	tap_ip.position = m_ip_rect.get_center()
	touch_controls.call("_input", tap_ip)
	await _step_frames(2, 1)
	_assert(int(touch_controls.get("_move_touch_idx")) != 9 and int(touch_controls.get("_aim_touch_idx")) != 9, "TouchControls ignores ScreenTouch inside MobileModeButton at 844x390")

	hud_controller.call("open_mode_select")
	await _step_frames(2, 4)
	var ip_mode_rect := mode_card.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, mode_card.size)
	var ip_fits := ip_mode_rect.position.x >= -1.0 and ip_mode_rect.position.y >= -1.0 and ip_mode_rect.end.x <= ip_vp.x + 1.0 and ip_mode_rect.end.y <= ip_vp.y + 1.0
	var ip_cards: int = int(hud_controller.call("get_mode_card_count"))
	_assert(ip_fits and ip_cards == 4, "ModeSelectOverlay fits strictly inside iPhone CANVAS_ITEMS viewport %s (rect=%s, cards=%d)" % [str(ip_vp), str(ip_mode_rect), ip_cards])
	hud_controller.call("close_mode_select")

	# 2. iPad Landscape (1180x820) under production CANVAS_ITEMS
	root.size = Vector2i(1180, 820)
	if hud_controller.has_method("_apply_responsive_layout"):
		hud_controller.call("_apply_responsive_layout")
	await _step_frames(2, 3)
	var pad_vp := hud_controller.get_viewport().get_visible_rect().size
	_assert(root.content_scale_factor > 1.25 and pad_vp.x >= 1000.0, "iPad 1180x820 CANVAS_ITEMS uses tablet HUD (factor=%.3f, vp=%s)" % [root.content_scale_factor, str(pad_vp)])
	var m_pad_rect := mob_mode_btn.get_global_rect()
	var a_pad_rect := mob_ars_btn.get_global_rect()
	_assert(mob_mode_btn.visible and mob_ars_btn.visible and m_pad_rect.size.x >= 120.0 and m_pad_rect.size.y >= 38.0 and a_pad_rect.size.x >= 120.0 and a_pad_rect.size.y >= 38.0, "MobileActionBar visible & >=120x38 at 1180x820 (mode=%s, ars=%s)" % [str(m_pad_rect.size), str(a_pad_rect.size)])

	var tap_pad := InputEventScreenTouch.new()
	tap_pad.index = 10
	tap_pad.pressed = true
	tap_pad.position = m_pad_rect.get_center()
	touch_controls.call("_input", tap_pad)
	await _step_frames(2, 1)
	_assert(int(touch_controls.get("_move_touch_idx")) != 10 and int(touch_controls.get("_aim_touch_idx")) != 10, "TouchControls ignores ScreenTouch inside MobileModeButton at 1180x820")

	hud_controller.call("open_mode_select")
	await _step_frames(2, 4)
	var pad_mode_rect := mode_card.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, mode_card.size)
	var pad_fits := pad_mode_rect.position.x >= -1.0 and pad_mode_rect.position.y >= -1.0 and pad_mode_rect.end.x <= pad_vp.x + 1.0 and pad_mode_rect.end.y <= pad_vp.y + 1.0
	_assert(pad_fits, "ModeSelectOverlay fits strictly inside iPad CANVAS_ITEMS viewport %s (rect=%s)" % [str(pad_vp), str(pad_mode_rect)])
	hud_controller.call("close_mode_select")

	# 3. iPhone Portrait (390x844) under production CANVAS_ITEMS (no overlaps)
	root.size = Vector2i(390, 844)
	if hud_controller.has_method("_apply_responsive_layout"):
		hud_controller.call("_apply_responsive_layout")
	await _step_frames(2, 3)
	var p_vp := hud_controller.get_viewport().get_visible_rect().size
	_assert(root.content_scale_factor > 3.0, "iPhone portrait 390x844 CANVAS_ITEMS factor > 3.0 (factor=%.3f, vp=%s)" % [root.content_scale_factor, str(p_vp)])
	var p_bar := hud_controller.get_node_or_null("Root/MobileActionBar") as Control
	var p_bar_rect := p_bar.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, p_bar.size) if p_bar != null else Rect2()
	var p_status_rect := status_card.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, status_card.size)
	var p_map_rect := minimap_frame.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, minimap_frame.size)
	var no_overlap := (
		not p_status_rect.intersects(p_map_rect)
		and not p_status_rect.intersects(p_bar_rect)
		and not p_map_rect.intersects(p_bar_rect)
	)
	_assert(no_overlap, "Portrait HUD panels do not overlap (bar=%s status=%s map=%s)" % [str(p_bar_rect), str(p_status_rect), str(p_map_rect)])

	# 4. MobileStartOverlay buttons & TAP TO PLAY fresh match reset
	root.size = Vector2i(844, 390)
	if hud_controller.has_method("_apply_responsive_layout"):
		hud_controller.call("_apply_responsive_layout")
	await _step_frames(2, 2)
	hud_controller.call("show_mobile_start_for_preview", true)
	await _step_frames(2, 2)
	var start_btns: Array[Node] = []
	_find_all_of_class(start_overlay, "Button", start_btns)
	var seen_2 := false
	var seen_3 := false
	var seen_4 := false
	var seen_5 := false
	var seen_play := false
	for b in start_btns:
		var t := (b as Button).text.to_upper()
		if "2V2" in t: seen_2 = true
		if "3V3" in t: seen_3 = true
		if "4V4" in t: seen_4 = true
		if "5V5" in t: seen_5 = true
		if "TAP TO PLAY" in t: seen_play = true
	_assert(seen_2 and seen_3 and seen_4 and seen_5 and seen_play, "MobileStartOverlay has 2v2/3v3/4v4/5v5 buttons and TAP TO PLAY (2=%s 3=%s 4=%s 5=%s play=%s)" % [str(seen_2), str(seen_3), str(seen_4), str(seen_5), str(seen_play)])
	hud_controller.call("_on_mobile_start_pressed")
	await _step_frames(2, 2)
	var time_rem: float = float(game_manager.call("get_time_remaining"))
	_assert((not start_overlay.visible) and time_rem >= 238.0, "TAP TO PLAY hides start overlay and restarts match clock (visible=%s, time=%.2f)" % [str(start_overlay.visible), time_rem])

	root.content_scale_mode = orig_mode
	root.content_scale_factor = orig_factor
	root.size = orig_size


func _finish() -> void:
	print("=== Summary: %d passed, %d failed ===" % [_passes, _failures.size()])
	if not _failures.is_empty():
		for f in _failures:
			printerr("  FAILURE: %s" % f)
		quit(1)
	else:
		quit(0)
