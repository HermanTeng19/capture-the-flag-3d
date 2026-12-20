class_name PickupManager
extends Node3D
## Manages timed rotating Health Bottles (2 slots, 12s life, relocate on expiry/pickup)
## and strictly 2 randomized Super Star spawns per match.

signal star_spawned(world_pos: Vector3)

const MIN_PICKUP_SEPARATION := 6.0

# 18 verified open arena spawn points clear of all bunkers, props, pedestals, and fences
const SPAWN_POINTS: Array[Vector3] = [
	Vector3(-20.0, 0.0, -6.5),
	Vector3(-20.0, 0.0, 6.5),
	Vector3(-17.8, 0.0, 0.0),
	Vector3(-11.2, 0.0, -4.5),
	Vector3(-11.2, 0.0, 4.5),
	Vector3(-10.2, 0.0, -10.5),
	Vector3(-10.2, 0.0, 10.5),
	Vector3(-4.2, 0.0, -3.2),
	Vector3(-4.2, 0.0, 3.2),
	Vector3(0.0, 0.0, -5.2),
	Vector3(0.0, 0.0, 5.2),
	Vector3(4.2, 0.0, -3.2),
	Vector3(4.2, 0.0, 3.2),
	Vector3(10.2, 0.0, -10.5),
	Vector3(10.2, 0.0, 10.5),
	Vector3(11.2, 0.0, -4.5),
	Vector3(11.2, 0.0, 4.5),
	Vector3(17.8, 0.0, 0.0),
]

var projectile_pool: Node = null
var game_manager: Node = null

var _rng := RandomNumberGenerator.new()
var _health_bottles: Array[PickupItem] = []
var _health_respawn_timers: Array[float] = []
var _last_health_indices: Array[int] = []

var _active_super_star: PickupItem = null
var _star_schedule: Array[float] = []
var _stars_spawned_count: int = 0
var _elapsed_match_time: float = 0.0
var _initialized: bool = false


func setup(p_game_manager: Node, p_projectile_pool: Node) -> void:
	game_manager = p_game_manager
	projectile_pool = p_projectile_pool
	_rng.randomize()
	_initialized = true
	reset_match()


func reset_match() -> void:
	_clear_all_pickups()
	_elapsed_match_time = 0.0
	_stars_spawned_count = 0

	# Schedule strictly 2 randomized Super Star timestamps per match
	var t1 := _rng.randf_range(25.0, 75.0)
	var t2 := _rng.randf_range(maxf(t1 + 45.0, 115.0), 185.0)
	_star_schedule = [t1, t2]

	# Initialize 2 staggered Health Bottle slots
	_health_bottles.clear()
	_health_respawn_timers.clear()
	_last_health_indices.clear()
	for slot in GameConstants.HEALTH_BOTTLE_COUNT:
		_health_bottles.append(null)
		_health_respawn_timers.append(0.0)
		_last_health_indices.append(-1)

	for slot in GameConstants.HEALTH_BOTTLE_COUNT:
		var bottle := _spawn_health_bottle_in_slot(slot, -1)
		if bottle != null and slot == 1:
			# Stagger slot 1 slightly so both bottles don't expire simultaneously
			bottle.lifetime_remaining = GameConstants.HEALTH_BOTTLE_LIFETIME_SEC * 0.55


func tick(delta: float, match_elapsed_sec: float = -1.0) -> void:
	if not _initialized:
		return

	if match_elapsed_sec >= 0.0:
		_elapsed_match_time = match_elapsed_sec
	else:
		_elapsed_match_time += delta

	# Respawn collected health bottles after delay
	for slot in _health_respawn_timers.size():
		if _health_bottles[slot] == null and _health_respawn_timers[slot] > 0.0:
			_health_respawn_timers[slot] -= delta
			if _health_respawn_timers[slot] <= 0.0:
				_health_respawn_timers[slot] = 0.0
				_spawn_health_bottle_in_slot(slot, _last_health_indices[slot])

	# Trigger scheduled Super Star spawns (strictly at most SUPER_STAR_MAX_PER_MATCH)
	if _stars_spawned_count < GameConstants.SUPER_STAR_MAX_PER_MATCH and _stars_spawned_count < _star_schedule.size():
		if _active_super_star == null and _elapsed_match_time >= _star_schedule[_stars_spawned_count]:
			_stars_spawned_count += 1
			force_spawn_super_star()


# ---------------------------------------------------------------------------
# Public Getters & Test Hooks
# ---------------------------------------------------------------------------

func get_minimap_pickups() -> Array:
	var out: Array = []
	for bottle in _health_bottles:
		if bottle != null and is_instance_valid(bottle) and not bottle.is_consumed():
			var bp := bottle.global_position if bottle.is_inside_tree() else bottle.position
			out.append({
				"pos": Vector2(bp.x, bp.z),
				"type": "health",
				"expiring": bottle.is_expiring(),
			})
	if _active_super_star != null and is_instance_valid(_active_super_star) and not _active_super_star.is_consumed():
		var sp := _active_super_star.global_position if _active_super_star.is_inside_tree() else _active_super_star.position
		out.append({
			"pos": Vector2(sp.x, sp.z),
			"type": "star",
			"expiring": false,
		})
	return out


func get_star_schedule() -> Array[float]:
	return _star_schedule.duplicate()


func get_stars_spawned_count() -> int:
	return _stars_spawned_count


func get_active_health_bottles() -> Array:
	var active: Array = []
	for b in _health_bottles:
		if b != null and is_instance_valid(b) and not b.is_consumed():
			active.append(b)
	return active


func get_active_super_star() -> Node3D:
	if _active_super_star != null and is_instance_valid(_active_super_star) and not _active_super_star.is_consumed():
		return _active_super_star
	return null


func force_spawn_health_bottle(pos: Vector3 = Vector3.INF) -> PickupItem:
	var slot := 0
	for i in _health_bottles.size():
		if _health_bottles[i] == null or not is_instance_valid(_health_bottles[i]):
			slot = i
			break
	if _health_bottles.is_empty():
		_health_bottles.append(null)
		_health_respawn_timers.append(0.0)
		_last_health_indices.append(-1)
		slot = 0
	if _health_bottles[slot] != null and is_instance_valid(_health_bottles[slot]):
		_health_bottles[slot].queue_free()
		_health_bottles[slot] = null
	if pos != Vector3.INF:
		return _create_pickup_at(PickupItem.PickupType.HEALTH_BOTTLE, slot, -1, pos)
	return _spawn_health_bottle_in_slot(slot, _last_health_indices[slot])


func force_spawn_super_star(pos: Vector3 = Vector3.INF) -> PickupItem:
	if _active_super_star != null and is_instance_valid(_active_super_star):
		_active_super_star.queue_free()
		_active_super_star = null

	var spawn_idx := -1
	var target_pos := pos
	if target_pos == Vector3.INF:
		spawn_idx = _pick_spawn_index(-1, true)
		target_pos = SPAWN_POINTS[spawn_idx]

	_active_super_star = _create_pickup_at(PickupItem.PickupType.SUPER_STAR, -1, spawn_idx, target_pos)
	if AudioManager.has_method("play_star_spawn"):
		AudioManager.call("play_star_spawn")
	if game_manager != null and game_manager.has_signal("banner_event"):
		game_manager.emit_signal("banner_event", "★ SUPER STAR APPEARED! ★", Color("#FFD41F"))
	star_spawned.emit(target_pos)
	return _active_super_star


# ---------------------------------------------------------------------------
# Internal Helpers
# ---------------------------------------------------------------------------

func _spawn_health_bottle_in_slot(slot: int, exclude_idx: int) -> PickupItem:
	var spawn_idx := _pick_spawn_index(exclude_idx, false)
	var pos := SPAWN_POINTS[spawn_idx]
	_last_health_indices[slot] = spawn_idx
	var item := _create_pickup_at(PickupItem.PickupType.HEALTH_BOTTLE, slot, spawn_idx, pos)
	_health_bottles[slot] = item
	return item


func _create_pickup_at(p_type: int, slot: int, spawn_idx: int, world_pos: Vector3) -> PickupItem:
	var item := PickupItem.new()
	item.name = ("HealthBottle_%d" % slot) if p_type == PickupItem.PickupType.HEALTH_BOTTLE else "SuperStar"
	item.pickup_type = p_type
	item.spawn_slot = slot
	item.spawn_index = spawn_idx
	item.projectile_pool = projectile_pool
	item.position = Vector3(world_pos.x, 0.0, world_pos.z)
	add_child(item)
	item.setup(p_type, slot, spawn_idx, projectile_pool)
	item.collected.connect(_on_pickup_collected)
	item.expired.connect(_on_pickup_expired)
	return item


func _on_pickup_collected(pickup: PickupItem, _collector: Node3D) -> void:
	if pickup.pickup_type == PickupItem.PickupType.HEALTH_BOTTLE:
		var slot := pickup.spawn_slot
		if slot >= 0 and slot < _health_bottles.size():
			if _health_bottles[slot] == pickup:
				_health_bottles[slot] = null
				_health_respawn_timers[slot] = GameConstants.HEALTH_BOTTLE_RESPAWN_DELAY_SEC
	else:
		if _active_super_star == pickup:
			_active_super_star = null
	pickup.queue_free()


func _on_pickup_expired(pickup: PickupItem) -> void:
	if pickup.pickup_type == PickupItem.PickupType.HEALTH_BOTTLE:
		var slot := pickup.spawn_slot
		var old_idx := pickup.spawn_index
		if slot >= 0 and slot < _health_bottles.size() and _health_bottles[slot] == pickup:
			_health_bottles[slot] = null
			_last_health_indices[slot] = old_idx
			pickup.queue_free()
			# Immediately relocate a replacement bottle to a DIFFERENT random location
			_spawn_health_bottle_in_slot(slot, old_idx)
			return
	pickup.queue_free()


func _pick_spawn_index(exclude_idx: int, midfield_preferred: bool) -> int:
	var candidates: Array[int] = []
	var fallback_candidates: Array[int] = []

	for i in SPAWN_POINTS.size():
		if i == exclude_idx:
			continue
		var pt := SPAWN_POINTS[i]
		if midfield_preferred and absf(pt.x) > 13.0:
			continue
		fallback_candidates.append(i)
		if _is_point_separated(pt, MIN_PICKUP_SEPARATION):
			candidates.append(i)

	if not candidates.is_empty():
		return candidates[_rng.randi_range(0, candidates.size() - 1)]
	if not fallback_candidates.is_empty():
		return fallback_candidates[_rng.randi_range(0, fallback_candidates.size() - 1)]
	return (exclude_idx + 1) % SPAWN_POINTS.size()


func _is_point_separated(pt: Vector3, min_dist: float) -> bool:
	for b in _health_bottles:
		if b != null and is_instance_valid(b) and not b.is_consumed():
			var bp := b.global_position if b.is_inside_tree() else b.position
			if bp.distance_to(pt) < min_dist:
				return false
	if _active_super_star != null and is_instance_valid(_active_super_star) and not _active_super_star.is_consumed():
		var sp := _active_super_star.global_position if _active_super_star.is_inside_tree() else _active_super_star.position
		if sp.distance_to(pt) < min_dist:
			return false
	return true


func _clear_all_pickups() -> void:
	for b in _health_bottles:
		if b != null and is_instance_valid(b):
			b.queue_free()
	_health_bottles.clear()
	_health_respawn_timers.clear()
	if _active_super_star != null and is_instance_valid(_active_super_star):
		_active_super_star.queue_free()
	_active_super_star = null
