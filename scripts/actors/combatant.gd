class_name Combatant
extends CharacterBody3D
## Shared character actor for both the human player and AI bots.
## Handles movement/acceleration, dash + cooldown, 24-round paintball hopper + reload,
## spread + firing via ProjectilePool, damage + knockback + spawn protection,
## tag-out paint burst + flag drop + respawn lifecycle.

signal health_changed(hp: float, max_hp: float)
signal ammo_changed(ammo: int, max_ammo: int, is_reloading: bool)
signal dash_cooldown_changed(ready_ratio: float)
signal fired_shot(muzzle_pos: Vector3, aim_dir: Vector3)
signal tagged_out(attacker: Node3D)
signal star_shield_updated(active: bool, remaining_sec: float)
signal weapon_changed(weapon_id: String, weapon_cfg: Dictionary)

@export var team: int = GameConstants.Team.AZURE
@export var is_human: bool = false
@export var unit_name: String = "Player"

var hp: float = GameConstants.MAX_HP
var max_hp: float = GameConstants.MAX_HP
var weapon_id: String = "starter_carbine"
var weapon_cfg: Dictionary = {}
var ammo: int = GameConstants.MAX_AMMO
var max_ammo: int = GameConstants.MAX_AMMO
var is_reloading: bool = false
var is_alive: bool = true
var is_dashing: bool = false
var dash_cooldown_remaining: float = 0.0
var spawn_protection_remaining: float = 0.0
var star_shield_remaining: float = 0.0
var spawn_position: Vector3 = Vector3.ZERO
var carried_flag: Node3D = null
var last_attacker: Node3D = null
var last_hit_time: float = -10.0

var kills: int = 0
var deaths: int = 0
var captures: int = 0

var animator: CharacterAnimator
var projectile_pool: Node
var game_manager: Node

var _model_root: Node3D
var _fallback_muzzle: Marker3D
var _fallback_flag_mount: Marker3D
var _collision_shape: CollisionShape3D
var _shield_ring: MeshInstance3D
var _star_shield_mesh: MeshInstance3D
var _star_shield_mat: ShaderMaterial
var _team_ring: MeshInstance3D

var _move_input := Vector3.ZERO
var _aim_dir := Vector3.FORWARD
var _dash_dir := Vector3.FORWARD
var _dash_timer := 0.0
var _fire_cooldown := 0.0
var _reload_timer := 0.0
var _knockback_vel := Vector3.ZERO
var _rng := RandomNumberGenerator.new()
var _setup_done := false
var _last_dash_ratio := -1.0


func _ready() -> void:
	_rng.randomize()
	floor_max_angle = deg_to_rad(50.0)
	floor_snap_length = 0.25
	_ensure_collision_shape()
	_ensure_fallback_markers()
	_ensure_animator()
	if not _setup_done:
		_apply_team_physics()
		_load_character_model()


func setup_unit(
	p_team: int,
	p_is_human: bool,
	p_spawn_pos: Vector3,
	p_projectile_pool: Node,
	p_game_manager: Node = null,
	p_name: String = ""
) -> void:
	team = p_team
	is_human = p_is_human
	spawn_position = p_spawn_pos
	projectile_pool = p_projectile_pool
	game_manager = p_game_manager
	if not p_name.is_empty():
		unit_name = p_name
	_setup_done = true

	_ensure_collision_shape()
	_ensure_fallback_markers()
	_ensure_animator()
	_apply_team_physics()
	_load_character_model()
	_build_team_indicator_ring()

	_aim_dir = Vector3.RIGHT if team == GameConstants.Team.AZURE else Vector3.LEFT
	weapon_cfg = GameConstants.get_weapon_config(weapon_id)
	equip_weapon(weapon_id)
	reset_for_match(spawn_position)


func equip_weapon(p_weapon_id: String) -> void:
	if GameConstants.WEAPONS.has(p_weapon_id):
		weapon_id = p_weapon_id
	else:
		weapon_id = "starter_carbine"
	weapon_cfg = GameConstants.get_weapon_config(weapon_id)
	max_ammo = int(weapon_cfg.get("max_ammo", GameConstants.MAX_AMMO))
	ammo = max_ammo
	is_reloading = false
	_reload_timer = 0.0
	if animator != null:
		animator.equip_weapon_model(str(weapon_cfg.get("model_path", "")))
	weapon_changed.emit(weapon_id, weapon_cfg)
	ammo_changed.emit(ammo, max_ammo, is_reloading)


func get_flag_mount_point() -> Node3D:
	if animator != null:
		var mp := animator.get_flag_mount_point()
		if mp != null:
			return mp
	return _fallback_flag_mount if _fallback_flag_mount != null else self


func get_muzzle_position() -> Vector3:
	if animator != null:
		return animator.get_muzzle_position()
	if _fallback_muzzle != null:
		return _fallback_muzzle.global_position
	return global_position + Vector3(0.0, GameConstants.AIM_PLANE_Y, 0.0) + _aim_dir * 0.7


func get_aim_direction() -> Vector3:
	return _aim_dir


func get_carried_flag() -> Node3D:
	return carried_flag if is_instance_valid(carried_flag) else null


func set_carried_flag(flag: Node3D) -> void:
	carried_flag = flag


func set_move_input(dir: Vector3) -> void:
	var flat := Vector3(dir.x, 0.0, dir.z)
	_move_input = flat.limit_length(1.0)


func set_aim_direction(dir: Vector3) -> void:
	var flat := Vector3(dir.x, 0.0, dir.z)
	if flat.length_squared() > 0.0001:
		_aim_dir = flat.normalized()


func get_dash_ready_ratio() -> float:
	if GameConstants.DASH_COOLDOWN <= 0.001:
		return 1.0
	return clampf(1.0 - (dash_cooldown_remaining / GameConstants.DASH_COOLDOWN), 0.0, 1.0)


func reset_for_match(pos: Vector3) -> void:
	spawn_position = pos
	kills = 0
	deaths = 0
	captures = 0
	carried_flag = null
	respawn_at(pos)


func respawn_at(pos: Vector3) -> void:
	global_position = Vector3(pos.x, 0.05, pos.z)
	velocity = Vector3.ZERO
	_knockback_vel = Vector3.ZERO
	_move_input = Vector3.ZERO
	is_alive = true
	hp = max_hp
	ammo = max_ammo
	is_reloading = false
	_reload_timer = 0.0
	_fire_cooldown = 0.0
	is_dashing = false
	_dash_timer = 0.0
	dash_cooldown_remaining = 0.0
	spawn_protection_remaining = GameConstants.SPAWN_PROTECTION_SEC
	star_shield_remaining = 0.0
	_set_star_shield_visual(false, false)
	last_attacker = null
	_aim_dir = Vector3.RIGHT if team == GameConstants.Team.AZURE else Vector3.LEFT

	visible = true
	if _collision_shape != null:
		_collision_shape.set_deferred("disabled", false)
	collision_layer = GameConstants.get_team_body_layer(team)
	collision_mask = GameConstants.MASK_CHARACTER_COLLISION
	if animator != null:
		animator.reset_visual_state()

	health_changed.emit(hp, max_hp)
	ammo_changed.emit(ammo, max_ammo, is_reloading)
	star_shield_updated.emit(false, 0.0)
	_last_dash_ratio = -1.0
	dash_cooldown_changed.emit(1.0)


func try_dash(dir: Vector3 = Vector3.ZERO) -> bool:
	if not is_alive or is_dashing or dash_cooldown_remaining > 0.0:
		return false
	var chosen := Vector3(dir.x, 0.0, dir.z)
	if chosen.length_squared() < 0.01:
		chosen = _move_input if _move_input.length_squared() > 0.01 else _aim_dir
	_dash_dir = chosen.normalized()
	is_dashing = true
	_dash_timer = GameConstants.DASH_DURATION
	dash_cooldown_remaining = GameConstants.DASH_COOLDOWN
	if animator != null:
		animator.trigger_dash_tilt(1.0)
	AudioManager.play_dash(global_position)
	dash_cooldown_changed.emit(0.0)
	_last_dash_ratio = 0.0
	return true


func try_reload() -> bool:
	if not is_alive or is_reloading or ammo >= max_ammo:
		return false
	is_reloading = true
	_reload_timer = float(weapon_cfg.get("reload_duration", GameConstants.RELOAD_DURATION))
	AudioManager.play_reload(global_position)
	ammo_changed.emit(ammo, max_ammo, true)
	return true


func try_fire() -> bool:
	if not is_alive or is_reloading or _fire_cooldown > 0.0:
		return false
	if ammo <= 0:
		try_reload()
		return false

	if weapon_cfg.is_empty():
		weapon_cfg = GameConstants.get_weapon_config(weapon_id)

	ammo -= 1
	_fire_cooldown = float(weapon_cfg.get("fire_interval", GameConstants.FIRE_INTERVAL))

	var pellets := maxi(1, int(weapon_cfg.get("pellets", 1)))
	var damage := float(weapon_cfg.get("damage", GameConstants.PAINTBALL_DAMAGE))
	var proj_speed := float(weapon_cfg.get("projectile_speed", GameConstants.PAINTBALL_SPEED))
	var max_range := float(weapon_cfg.get("max_range", GameConstants.PAINTBALL_MAX_RANGE))
	var proj_scale := float(weapon_cfg.get("projectile_scale", 1.0))
	var splat_scale := float(weapon_cfg.get("splatter_scale", 1.0))
	var recoil_strength := float(weapon_cfg.get("recoil_strength", 1.0))
	var sfx_profile: StringName = weapon_cfg.get("sfx_profile", &"carbine")

	var base_spread := float(weapon_cfg.get("spread_deg", GameConstants.PLAYER_SPREAD_DEG))
	var spread_deg := base_spread if is_human else maxf(base_spread, GameConstants.AI_SPREAD_DEG)

	var muzzle_pos := get_muzzle_position()
	muzzle_pos.y = clampf(muzzle_pos.y, 0.85, 1.35)

	var center_dir := _aim_dir
	for p in pellets:
		var yaw_deg := 0.0
		if pellets > 1:
			var t := float(p) / float(pellets - 1) - 0.5
			yaw_deg = t * spread_deg + _rng.randf_range(-0.6, 0.6)
		else:
			yaw_deg = _rng.randf_range(-spread_deg, spread_deg)
		var shot_dir := _aim_dir.rotated(Vector3.UP, deg_to_rad(yaw_deg)).normalized()
		if p == 0:
			center_dir = shot_dir

		var opts := {
			"damage": damage,
			"speed": proj_speed,
			"max_range": max_range,
			"projectile_scale": proj_scale,
			"splatter_scale": splat_scale,
			"trail_scale": 2.4 if proj_speed >= 60.0 else 1.0,
			"muzzle_flash": (p == 0),
		}
		if projectile_pool != null and projectile_pool.has_method("fire_paintball"):
			projectile_pool.call("fire_paintball", muzzle_pos, shot_dir, team, self, opts)

	if animator != null:
		animator.trigger_recoil(recoil_strength)
	if AudioManager.has_method("play_weapon_shot"):
		AudioManager.call("play_weapon_shot", muzzle_pos, sfx_profile)
	else:
		AudioManager.play_paintball_shot(muzzle_pos)
	fired_shot.emit(muzzle_pos, center_dir)
	ammo_changed.emit(ammo, max_ammo, is_reloading)

	if ammo <= 0:
		try_reload()
	return true


func is_invincible() -> bool:
	return spawn_protection_remaining > 0.0 or star_shield_remaining > 0.0


func heal(amount: float) -> bool:
	if not is_alive or amount <= 0.0 or hp >= max_hp - 0.01:
		return false
	hp = minf(max_hp, hp + amount)
	health_changed.emit(hp, max_hp)
	return true


func activate_star_shield(duration: float = GameConstants.SUPER_STAR_DURATION_SEC) -> void:
	if not is_alive or duration <= 0.0:
		return
	star_shield_remaining = duration
	_ensure_star_shield_mesh()
	_set_star_shield_visual(true, star_shield_remaining <= 2.0)
	star_shield_updated.emit(true, star_shield_remaining)


func take_damage(
	amount: float,
	hit_pos: Vector3 = Vector3.ZERO,
	hit_normal: Vector3 = Vector3.UP,
	attacker: Node3D = null
) -> void:
	if not is_alive:
		return
	if is_invincible():
		return

	hp = maxf(0.0, hp - amount)
	last_attacker = attacker
	last_hit_time = Time.get_ticks_msec() * 0.001

	# Knockback away from hit normal / attacker
	var kb_dir := -Vector3(hit_normal.x, 0.0, hit_normal.z)
	if kb_dir.length_squared() < 0.01 and attacker != null and is_instance_valid(attacker):
		kb_dir = global_position - attacker.global_position
		kb_dir.y = 0.0
	if kb_dir.length_squared() > 0.001:
		_knockback_vel += kb_dir.normalized() * 4.5

	if animator != null:
		animator.trigger_hit_flash(1.0)
	health_changed.emit(hp, max_hp)

	if hp <= 0.0:
		_handle_tag_out(hit_pos if hit_pos != Vector3.ZERO else global_position + Vector3(0.0, 1.0, 0.0), attacker)


func _handle_tag_out(burst_pos: Vector3, attacker: Node3D) -> void:
	is_alive = false
	deaths += 1
	velocity = Vector3.ZERO
	_knockback_vel = Vector3.ZERO
	is_dashing = false
	if star_shield_remaining > 0.0:
		star_shield_remaining = 0.0
		_set_star_shield_visual(false, false)
		star_shield_updated.emit(false, 0.0)

	# Drop carried flag right where unit was tagged out
	if carried_flag != null and is_instance_valid(carried_flag):
		var flag_ref := carried_flag
		carried_flag = null
		if flag_ref.has_method("drop"):
			flag_ref.drop(global_position)

	# Paint burst VFX & sound
	var attacker_team := GameConstants.get_opposite_team(team)
	if attacker != null and is_instance_valid(attacker) and "team" in attacker:
		attacker_team = int(attacker.get("team"))
	if projectile_pool != null and projectile_pool.has_method("spawn_paint_burst"):
		projectile_pool.spawn_paint_burst(burst_pos, Vector3.UP, attacker_team, true)
	AudioManager.play_tag_out(is_human, global_position)

	visible = false
	if _collision_shape != null:
		_collision_shape.set_deferred("disabled", true)
	collision_layer = 0
	collision_mask = 0

	tagged_out.emit(attacker)


func _physics_process(delta: float) -> void:
	if not is_alive:
		return

	if _fire_cooldown > 0.0:
		_fire_cooldown = maxf(0.0, _fire_cooldown - delta)

	if spawn_protection_remaining > 0.0:
		spawn_protection_remaining = maxf(0.0, spawn_protection_remaining - delta)
		if _shield_ring != null:
			_shield_ring.visible = true
	elif _shield_ring != null and _shield_ring.visible:
		_shield_ring.visible = false

	if star_shield_remaining > 0.0:
		star_shield_remaining = maxf(0.0, star_shield_remaining - delta)
		if star_shield_remaining <= 0.0:
			_set_star_shield_visual(false, false)
			star_shield_updated.emit(false, 0.0)
		else:
			_set_star_shield_visual(true, star_shield_remaining <= 2.0)
			star_shield_updated.emit(true, star_shield_remaining)

	if dash_cooldown_remaining > 0.0:
		dash_cooldown_remaining = maxf(0.0, dash_cooldown_remaining - delta)
	var ratio := get_dash_ready_ratio()
	if absf(ratio - _last_dash_ratio) > 0.008:
		_last_dash_ratio = ratio
		dash_cooldown_changed.emit(ratio)

	if is_reloading:
		_reload_timer -= delta
		if _reload_timer <= 0.0:
			is_reloading = false
			ammo = max_ammo
			ammo_changed.emit(ammo, max_ammo, false)

	var horiz_vel := Vector3(velocity.x, 0.0, velocity.z)
	if is_dashing:
		_dash_timer -= delta
		horiz_vel = _dash_dir * GameConstants.DASH_SPEED
		if _dash_timer <= 0.0:
			is_dashing = false
	else:
		var star_mult := GameConstants.SUPER_STAR_SPEED_MULT if star_shield_remaining > 0.0 else 1.0
		var weapon_mult := float(weapon_cfg.get("move_speed_mult", 1.0))
		var speed_mult := star_mult * weapon_mult
		var target_vel := _move_input * GameConstants.MOVE_SPEED * speed_mult
		horiz_vel = horiz_vel.move_toward(target_vel, GameConstants.MOVE_ACCEL * speed_mult * delta)

	# Decay knockback cleanly
	horiz_vel += _knockback_vel
	_knockback_vel = _knockback_vel.move_toward(Vector3.ZERO, 28.0 * delta)

	velocity.x = horiz_vel.x
	velocity.z = horiz_vel.z
	if is_on_floor():
		velocity.y = 0.0
	else:
		velocity.y -= 24.0 * delta

	move_and_slide()

	# Keep Y grounded nicely on turf or pedestal
	if global_position.y < -0.5:
		global_position.y = 0.05
		velocity.y = 0.0

	if animator != null:
		animator.update_animation(delta, velocity, _aim_dir, is_dashing)


# ---------------------------------------------------------------------------
# Internal Setup Helpers
# ---------------------------------------------------------------------------

func _ensure_collision_shape() -> void:
	_collision_shape = get_node_or_null("CollisionShape3D") as CollisionShape3D
	if _collision_shape == null:
		_collision_shape = CollisionShape3D.new()
		_collision_shape.name = "CollisionShape3D"
		add_child(_collision_shape)
	if _collision_shape.shape == null:
		var cap := CapsuleShape3D.new()
		cap.radius = 0.44
		cap.height = 1.8
		_collision_shape.shape = cap
	_collision_shape.position = Vector3(0.0, 0.9, 0.0)


func _ensure_fallback_markers() -> void:
	_fallback_muzzle = get_node_or_null("FallbackMuzzle") as Marker3D
	if _fallback_muzzle == null:
		_fallback_muzzle = Marker3D.new()
		_fallback_muzzle.name = "FallbackMuzzle"
		_fallback_muzzle.position = Vector3(0.24, GameConstants.AIM_PLANE_Y, -0.78)
		add_child(_fallback_muzzle)

	_fallback_flag_mount = get_node_or_null("FallbackFlagMount") as Marker3D
	if _fallback_flag_mount == null:
		_fallback_flag_mount = Marker3D.new()
		_fallback_flag_mount.name = "FallbackFlagMount"
		_fallback_flag_mount.position = Vector3(0.0, 1.32, 0.34)
		add_child(_fallback_flag_mount)


func _ensure_animator() -> void:
	animator = get_node_or_null("CharacterAnimator") as CharacterAnimator
	if animator == null:
		animator = CharacterAnimator.new()
		animator.name = "CharacterAnimator"
		add_child(animator)
	animator.set_fallback_anchors(_fallback_muzzle, _fallback_flag_mount)


func _apply_team_physics() -> void:
	collision_layer = GameConstants.get_team_body_layer(team)
	collision_mask = GameConstants.MASK_CHARACTER_COLLISION


func _load_character_model() -> void:
	if _model_root != null and is_instance_valid(_model_root):
		_model_root.queue_free()
		_model_root = null

	var suffix := "azure" if team == GameConstants.Team.AZURE else "crimson"
	var model_path := "res://assets/models/player_%s.glb" % suffix
	if ResourceLoader.exists(model_path):
		var packed := load(model_path) as PackedScene
		if packed != null:
			_model_root = packed.instantiate() as Node3D
	if _model_root == null:
		_model_root = _build_fallback_character_model()

	_model_root.name = "CharacterModel"
	add_child(_model_root)
	animator.bind_model(_model_root)


func _build_fallback_character_model() -> Node3D:
	var root := Node3D.new()
	var team_mat := StandardMaterial3D.new()
	team_mat.albedo_color = GameConstants.get_team_color(team)
	team_mat.roughness = 0.4

	var legs_pivot := Node3D.new()
	legs_pivot.name = "LegsPivot"
	legs_pivot.position = Vector3(0.0, 0.82, 0.0)
	root.add_child(legs_pivot)

	for pair in [["LegL", -0.17], ["LegR", 0.17]]:
		var leg := MeshInstance3D.new()
		leg.name = pair[0]
		var lm := CapsuleMesh.new()
		lm.radius = 0.12
		lm.height = 0.78
		leg.mesh = lm
		leg.position = Vector3(pair[1], -0.4, 0.0)
		leg.layers = GameConstants.VIS_LAYER_ACTORS_VFX
		var pmat := StandardMaterial3D.new()
		pmat.albedo_color = GameConstants.COLOR_CHARCOAL
		leg.material_override = pmat
		legs_pivot.add_child(leg)

	var upper := Node3D.new()
	upper.name = "UpperBodyPivot"
	upper.position = Vector3(0.0, 0.86, 0.0)
	root.add_child(upper)

	var torso := MeshInstance3D.new()
	torso.name = "Torso"
	var tm := BoxMesh.new()
	tm.size = Vector3(0.56, 0.56, 0.34)
	torso.mesh = tm
	torso.position = Vector3(0.0, 0.28, 0.0)
	torso.layers = GameConstants.VIS_LAYER_ACTORS_VFX
	torso.material_override = team_mat
	upper.add_child(torso)

	var head := MeshInstance3D.new()
	head.name = "HeadHelmet"
	var hm := SphereMesh.new()
	hm.radius = 0.24
	head.mesh = hm
	head.position = Vector3(0.0, 0.72, 0.0)
	head.layers = GameConstants.VIS_LAYER_ACTORS_VFX
	head.material_override = team_mat
	upper.add_child(head)

	var fm := Node3D.new()
	fm.name = "FlagMountPoint"
	fm.position = Vector3(0.0, 0.45, 0.34)
	upper.add_child(fm)

	var wp := Node3D.new()
	wp.name = "WeaponPivot"
	wp.position = Vector3(0.26, 0.19, -0.24)
	upper.add_child(wp)

	var gun := MeshInstance3D.new()
	gun.name = "PaintballMarker"
	var gm := BoxMesh.new()
	gm.size = Vector3(0.11, 0.16, 0.62)
	gun.mesh = gm
	gun.position = Vector3(0.0, 0.0, -0.26)
	gun.layers = GameConstants.VIS_LAYER_ACTORS_VFX
	var gmat := StandardMaterial3D.new()
	gmat.albedo_color = GameConstants.COLOR_CHARCOAL
	gun.material_override = gmat
	wp.add_child(gun)

	var muz := Node3D.new()
	muz.name = "MuzzlePoint"
	muz.position = Vector3(0.0, 0.02, -0.62)
	wp.add_child(muz)

	return root


func _build_team_indicator_ring() -> void:
	# Soft subtle ring under AI teammates/enemies for instant top-down team readability
	if not is_human and _team_ring == null:
		_team_ring = MeshInstance3D.new()
		_team_ring.name = "TeamRing"
		var plane := PlaneMesh.new()
		plane.size = Vector2(1.55, 1.55)
		_team_ring.mesh = plane
		_team_ring.position = Vector3(0.0, 0.03, 0.0)
		_team_ring.layers = GameConstants.VIS_LAYER_ACTORS_VFX
		_team_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var shader_path := "res://shaders/energy_ring.gdshader"
		if ResourceLoader.exists(shader_path):
			var sh := load(shader_path) as Shader
			if sh != null:
				var sm := ShaderMaterial.new()
				sm.shader = sh
				sm.set_shader_parameter("ring_color", GameConstants.get_team_color(team))
				sm.set_shader_parameter("emission_strength", 1.15)
				sm.set_shader_parameter("pulse_speed", 1.2)
				sm.set_shader_parameter("show_chevron", false)
				_team_ring.material_override = sm
		add_child(_team_ring)

	# Spawn protection shimmer ring (delicate thin halo so it doesn't overpower the player chevron ring)
	if _shield_ring == null:
		_shield_ring = MeshInstance3D.new()
		_shield_ring.name = "SpawnShieldRing"
		var torus := TorusMesh.new()
		torus.inner_radius = 0.56
		torus.outer_radius = 0.62
		torus.rings = 32
		torus.ring_segments = 12
		_shield_ring.mesh = torus
		_shield_ring.position = Vector3(0.0, 0.08, 0.0)
		_shield_ring.layers = GameConstants.VIS_LAYER_ACTORS_VFX
		_shield_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_shield_ring.visible = false
		var shield_mat := StandardMaterial3D.new()
		shield_mat.albedo_color = Color(0.86, 0.97, 1.0, 0.42)
		shield_mat.emission_enabled = true
		shield_mat.emission = Color(0.75, 0.94, 1.0)
		shield_mat.emission_energy_multiplier = 0.65
		shield_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		shield_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_shield_ring.material_override = shield_mat
		add_child(_shield_ring)
	_ensure_star_shield_mesh()


func _ensure_star_shield_mesh() -> void:
	if _star_shield_mesh != null:
		return
	_star_shield_mesh = MeshInstance3D.new()
	_star_shield_mesh.name = "StarShieldBubble"
	var sphere := SphereMesh.new()
	sphere.radius = 1.05
	sphere.height = 2.10
	sphere.radial_segments = 24
	sphere.rings = 16
	_star_shield_mesh.mesh = sphere
	_star_shield_mesh.position = Vector3(0.0, 0.96, 0.0)
	_star_shield_mesh.layers = GameConstants.VIS_LAYER_ACTORS_VFX
	_star_shield_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_star_shield_mesh.visible = false

	var star_shader_path := "res://shaders/star_shield.gdshader"
	if ResourceLoader.exists(star_shader_path):
		var sh := load(star_shader_path) as Shader
		if sh != null:
			_star_shield_mat = ShaderMaterial.new()
			_star_shield_mat.shader = sh
			_star_shield_mat.set_shader_parameter("shield_intensity", 1.0)
			_star_shield_mat.set_shader_parameter("cycle_speed", 3.2)
			_star_shield_mat.set_shader_parameter("blink_fast", false)
			_star_shield_mesh.material_override = _star_shield_mat
			add_child(_star_shield_mesh)
			return

	var fallback_mat := StandardMaterial3D.new()
	fallback_mat.albedo_color = Color(1.0, 0.86, 0.18, 0.34)
	fallback_mat.emission_enabled = true
	fallback_mat.emission = Color("#FFD41F")
	fallback_mat.emission_energy_multiplier = 1.5
	fallback_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fallback_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fallback_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_star_shield_mesh.material_override = fallback_mat
	add_child(_star_shield_mesh)


func _set_star_shield_visual(active: bool, blink_fast: bool) -> void:
	if _star_shield_mesh != null:
		_star_shield_mesh.visible = active
	if _star_shield_mat != null:
		_star_shield_mat.set_shader_parameter("blink_fast", blink_fast)
