class_name PaintballProjectile
extends Node3D
## High-speed arcade paintball with swept-segment raycast (zero tunneling)
## and glossy glowing team-colored sphere + tapered motion trail.

var active: bool = false
var team: int = GameConstants.Team.AZURE

var _shooter: Node3D = null
var _shooter_rid: RID = RID()
var _velocity: Vector3 = Vector3.ZERO
var _distance_traveled: float = 0.0
var _pool: Node = null
var _splatter_pool: PaintSplatterPool = null

var _sphere_mesh: MeshInstance3D = null
var _trail_mesh: MeshInstance3D = null
var _sphere_mat: StandardMaterial3D = null
var _trail_mat: StandardMaterial3D = null


func _ready() -> void:
	_ensure_visuals()
	set_physics_process(false)
	visible = false


func setup_refs(pool: Node, splatter_pool: PaintSplatterPool) -> void:
	_pool = pool
	_splatter_pool = splatter_pool
	_ensure_visuals()


func launch(muzzle_pos: Vector3, direction: Vector3, p_team: int, shooter: Node3D) -> void:
	_ensure_visuals()
	team = p_team
	_shooter = shooter
	_shooter_rid = RID()
	if is_instance_valid(shooter) and shooter is CollisionObject3D:
		_shooter_rid = (shooter as CollisionObject3D).get_rid()

	var dir := direction.normalized() if direction.length_squared() > 0.0001 else Vector3.FORWARD
	_velocity = dir * GameConstants.PAINTBALL_SPEED
	_distance_traveled = 0.0
	active = true

	global_position = muzzle_pos
	_orient_along(dir)
	_apply_team_visuals(team)

	visible = true
	set_physics_process(true)


func deactivate() -> void:
	active = false
	_shooter = null
	_shooter_rid = RID()
	visible = false
	set_physics_process(false)


func _physics_process(delta: float) -> void:
	if not active:
		return

	var prev_pos := global_position
	var step := _velocity * delta
	var step_len := step.length()
	var next_pos := prev_pos + step

	var space := get_world_3d().direct_space_state
	if space != null:
		var query := PhysicsRayQueryParameters3D.create(
			prev_pos,
			next_pos,
			GameConstants.get_team_projectile_mask(team)
		)
		query.collide_with_areas = false
		query.collide_with_bodies = true
		if _shooter_rid.is_valid():
			query.exclude = [_shooter_rid]

		var hit := space.intersect_ray(query)
		if not hit.is_empty():
			_handle_hit(hit)
			return

	global_position = next_pos
	_distance_traveled += step_len
	if _distance_traveled >= GameConstants.PAINTBALL_MAX_RANGE:
		_recycle()


func _handle_hit(hit: Dictionary) -> void:
	var hit_pos: Vector3 = hit.get("position", global_position)
	var hit_normal: Vector3 = hit.get("normal", Vector3.UP)
	var collider: Object = hit.get("collider", null)
	var valid_shooter: Node3D = _shooter if is_instance_valid(_shooter) else null

	if collider != null and collider.has_method("take_damage"):
		collider.take_damage(GameConstants.PAINTBALL_DAMAGE, hit_pos, hit_normal, valid_shooter)
		if _pool != null and _pool.has_method("spawn_paint_burst"):
			_pool.spawn_paint_burst(hit_pos, hit_normal, team, false)
		AudioManager.play_splat_impact(hit_pos)
		if valid_shooter != null and valid_shooter.get("is_human") == true:
			AudioManager.play_hit_confirm()
	else:
		if _splatter_pool != null and is_instance_valid(_splatter_pool):
			_splatter_pool.spawn_splatter(hit_pos, hit_normal, team)
		if _pool != null and _pool.has_method("spawn_paint_burst"):
			_pool.spawn_paint_burst(hit_pos, hit_normal, team, false)
		AudioManager.play_splat_impact(hit_pos)

	_recycle()


func _recycle() -> void:
	deactivate()
	if _pool != null and _pool.has_method("_on_projectile_recycled"):
		_pool._on_projectile_recycled(self)


func _orient_along(dir: Vector3) -> void:
	var up_ref := Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.96 else Vector3.RIGHT
	look_at(global_position + dir, up_ref)


func _ensure_visuals() -> void:
	if _sphere_mesh == null:
		_sphere_mesh = get_node_or_null("BallMesh") as MeshInstance3D
	if _trail_mesh == null:
		_trail_mesh = get_node_or_null("TrailMesh") as MeshInstance3D

	if _sphere_mesh != null:
		_sphere_mesh.layers = GameConstants.VIS_LAYER_ACTORS_VFX
		if _sphere_mat == null:
			_sphere_mat = StandardMaterial3D.new()
			_sphere_mat.roughness = 0.14
			_sphere_mat.metallic = 0.05
			_sphere_mat.emission_enabled = true
			_sphere_mat.emission_energy_multiplier = 2.1
			_sphere_mesh.material_override = _sphere_mat

	if _trail_mesh != null:
		_trail_mesh.layers = GameConstants.VIS_LAYER_ACTORS_VFX
		if _trail_mat == null:
			_trail_mat = StandardMaterial3D.new()
			_trail_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			_trail_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			_trail_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
			_trail_mesh.material_override = _trail_mat


func _apply_team_visuals(p_team: int) -> void:
	var base_col := GameConstants.get_team_paint_color(p_team, false)
	var bright_col := GameConstants.get_team_paint_color(p_team, true)
	if _sphere_mat != null:
		_sphere_mat.albedo_color = bright_col
		_sphere_mat.emission = base_col
	if _trail_mat != null:
		_trail_mat.albedo_color = Color(bright_col.r, bright_col.g, bright_col.b, 0.52)
