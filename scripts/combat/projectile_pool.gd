class_name ProjectilePool
extends Node3D
## Object pool for PaintballProjectile instances and pooled paint burst / muzzle flash VFX.

const INITIAL_PROJECTILE_POOL := 64
const MAX_PROJECTILE_POOL := 160
const BURST_POOL_SIZE := 24
const MUZZLE_POOL_SIZE := 20

const PAINTBALL_SCENE_PATH := "res://scenes/combat/paintball.tscn"
const BURST_SCENE_PATH := "res://scenes/combat/paint_burst_vfx.tscn"
const MUZZLE_SCENE_PATH := "res://scenes/combat/muzzle_flash_vfx.tscn"

var _splatter_pool: PaintSplatterPool = null
var _paintball_scene: PackedScene = null
var _burst_scene: PackedScene = null
var _muzzle_scene: PackedScene = null

var _all_projectiles: Array[PaintballProjectile] = []
var _free_projectiles: Array[PaintballProjectile] = []
var _burst_pool: Array[Node3D] = []
var _muzzle_pool: Array[Node3D] = []
var _next_burst_idx: int = 0
var _next_muzzle_idx: int = 0

var _projectile_container: Node3D = null
var _vfx_container: Node3D = null


func _ready() -> void:
	_load_scenes()
	_ensure_containers()
	_prewarm_pools()


func setup(p_splatter_pool: PaintSplatterPool) -> void:
	_splatter_pool = p_splatter_pool
	_load_scenes()
	_ensure_containers()
	if _all_projectiles.is_empty():
		_prewarm_pools()
	for proj in _all_projectiles:
		if is_instance_valid(proj):
			proj.setup_refs(self, _splatter_pool)


func fire_paintball(muzzle_pos: Vector3, direction: Vector3, team: int, shooter: Node3D, opts: Dictionary = {}) -> void:
	if _all_projectiles.is_empty():
		_load_scenes()
		_ensure_containers()
		_prewarm_pools()

	var proj: PaintballProjectile = null
	if not _free_projectiles.is_empty():
		proj = _free_projectiles.pop_back()
	elif _all_projectiles.size() < MAX_PROJECTILE_POOL:
		proj = _create_projectile()
	else:
		# Recycle oldest active projectile under extreme saturation
		proj = _all_projectiles[0]
		proj.deactivate()

	if proj != null:
		proj.setup_refs(self, _splatter_pool)
		proj.launch(muzzle_pos, direction, team, shooter, opts)
	if bool(opts.get("muzzle_flash", true)):
		spawn_muzzle_flash(muzzle_pos, direction, team)


func spawn_paint_burst(world_pos: Vector3, normal: Vector3, team: int, is_tag_out: bool = false) -> void:
	if _burst_pool.is_empty():
		_load_scenes()
		_ensure_containers()
		_prewarm_vfx()
	if _burst_pool.is_empty():
		return

	var fx := _burst_pool[_next_burst_idx]
	_next_burst_idx = (_next_burst_idx + 1) % _burst_pool.size()

	var n := normal.normalized() if normal.length_squared() > 0.0001 else Vector3.UP
	var up_ref := Vector3.FORWARD if absf(n.dot(Vector3.FORWARD)) < 0.92 else Vector3.RIGHT
	var right := n.cross(up_ref).normalized()
	var back := right.cross(n).normalized()
	fx.global_transform = Transform3D(Basis(right, n, back), world_pos)
	fx.scale = Vector3.ONE * (1.85 if is_tag_out else 1.0)
	fx.visible = true

	var paint_col := GameConstants.get_team_paint_color(team, false)
	var bright_col := GameConstants.get_team_paint_color(team, true)

	var droplets := fx.get_node_or_null("Droplets") as CPUParticles3D
	if droplets != null:
		droplets.layers = GameConstants.VIS_LAYER_ACTORS_VFX
		droplets.color = bright_col if is_tag_out else paint_col
		droplets.amount = 26 if is_tag_out else 12
		droplets.initial_velocity_min = 4.2 if is_tag_out else 2.6
		droplets.initial_velocity_max = 9.5 if is_tag_out else 5.8
		droplets.restart()
		droplets.emitting = true

	var mist := fx.get_node_or_null("SplashCore") as MeshInstance3D
	if mist != null:
		mist.layers = GameConstants.VIS_LAYER_ACTORS_VFX
		var mat := mist.material_override as StandardMaterial3D
		if mat == null:
			mat = StandardMaterial3D.new()
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			mist.material_override = mat
		mat.albedo_color = Color(bright_col.r, bright_col.g, bright_col.b, 0.85)
		mist.scale = Vector3.ONE * (0.65 if is_tag_out else 0.35)
		var tw := mist.create_tween()
		tw.set_parallel(true)
		tw.tween_property(mist, "scale", Vector3.ONE * (2.1 if is_tag_out else 1.05), 0.14)
		tw.tween_property(mat, "albedo_color:a", 0.0, 0.18)


func spawn_muzzle_flash(world_pos: Vector3, direction: Vector3, team: int) -> void:
	if _muzzle_pool.is_empty():
		_load_scenes()
		_ensure_containers()
		_prewarm_vfx()
	if _muzzle_pool.is_empty():
		return

	var fx := _muzzle_pool[_next_muzzle_idx]
	_next_muzzle_idx = (_next_muzzle_idx + 1) % _muzzle_pool.size()

	var dir := direction.normalized() if direction.length_squared() > 0.0001 else Vector3.FORWARD
	var up_ref := Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.96 else Vector3.RIGHT
	fx.global_position = world_pos
	fx.look_at(world_pos + dir, up_ref)
	fx.visible = true

	var bright_col := GameConstants.get_team_paint_color(team, true)

	var puff := fx.get_node_or_null("AirPuff") as CPUParticles3D
	if puff != null:
		puff.layers = GameConstants.VIS_LAYER_ACTORS_VFX
		puff.color = Color(bright_col.r, bright_col.g, bright_col.b, 0.88)
		puff.restart()
		puff.emitting = true

	var flash_mesh := fx.get_node_or_null("FlashCore") as MeshInstance3D
	if flash_mesh != null:
		flash_mesh.layers = GameConstants.VIS_LAYER_ACTORS_VFX
		var mat := flash_mesh.material_override as StandardMaterial3D
		if mat == null:
			mat = StandardMaterial3D.new()
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			flash_mesh.material_override = mat
		mat.albedo_color = Color(
			lerpf(bright_col.r, 1.0, 0.45),
			lerpf(bright_col.g, 1.0, 0.45),
			lerpf(bright_col.b, 1.0, 0.45),
			0.92
		)
		flash_mesh.scale = Vector3(0.75, 0.75, 1.15)
		var tw := flash_mesh.create_tween()
		tw.set_parallel(true)
		tw.tween_property(flash_mesh, "scale", Vector3(1.55, 1.55, 0.35), 0.075)
		tw.tween_property(mat, "albedo_color:a", 0.0, 0.085)


func clear_all_projectiles() -> void:
	_free_projectiles.clear()
	for proj in _all_projectiles:
		if is_instance_valid(proj):
			proj.deactivate()
			_free_projectiles.append(proj)
	for fx in _burst_pool:
		if is_instance_valid(fx):
			var droplets := fx.get_node_or_null("Droplets") as CPUParticles3D
			if droplets != null:
				droplets.emitting = false
			fx.visible = false
	for fx in _muzzle_pool:
		if is_instance_valid(fx):
			var puff := fx.get_node_or_null("AirPuff") as CPUParticles3D
			if puff != null:
				puff.emitting = false
			fx.visible = false


func get_active_projectile_count() -> int:
	return _all_projectiles.size() - _free_projectiles.size()


func _on_projectile_recycled(proj: PaintballProjectile) -> void:
	if is_instance_valid(proj) and not _free_projectiles.has(proj):
		_free_projectiles.append(proj)


func _load_scenes() -> void:
	if _paintball_scene == null and ResourceLoader.exists(PAINTBALL_SCENE_PATH):
		_paintball_scene = load(PAINTBALL_SCENE_PATH) as PackedScene
	if _burst_scene == null and ResourceLoader.exists(BURST_SCENE_PATH):
		_burst_scene = load(BURST_SCENE_PATH) as PackedScene
	if _muzzle_scene == null and ResourceLoader.exists(MUZZLE_SCENE_PATH):
		_muzzle_scene = load(MUZZLE_SCENE_PATH) as PackedScene


func _ensure_containers() -> void:
	if _projectile_container == null:
		_projectile_container = get_node_or_null("Projectiles") as Node3D
		if _projectile_container == null:
			_projectile_container = Node3D.new()
			_projectile_container.name = "Projectiles"
			add_child(_projectile_container)
	if _vfx_container == null:
		_vfx_container = get_node_or_null("VFX") as Node3D
		if _vfx_container == null:
			_vfx_container = Node3D.new()
			_vfx_container.name = "VFX"
			add_child(_vfx_container)


func _prewarm_pools() -> void:
	if _all_projectiles.is_empty():
		for i in INITIAL_PROJECTILE_POOL:
			var proj := _create_projectile()
			if proj != null:
				_free_projectiles.append(proj)
	_prewarm_vfx()


func _create_projectile() -> PaintballProjectile:
	var proj: PaintballProjectile = null
	if _paintball_scene != null:
		proj = _paintball_scene.instantiate() as PaintballProjectile
	if proj == null:
		proj = PaintballProjectile.new()
		var ball := MeshInstance3D.new()
		ball.name = "BallMesh"
		var sm := SphereMesh.new()
		sm.radius = 0.085
		sm.height = 0.17
		ball.mesh = sm
		proj.add_child(ball)

	proj.name = "Paintball_%03d" % _all_projectiles.size()
	_projectile_container.add_child(proj)
	proj.setup_refs(self, _splatter_pool)
	proj.deactivate()
	_all_projectiles.append(proj)
	return proj


func _prewarm_vfx() -> void:
	if _burst_pool.is_empty() and _burst_scene != null:
		for i in BURST_POOL_SIZE:
			var fx := _burst_scene.instantiate() as Node3D
			if fx != null:
				fx.name = "Burst_%02d" % i
				fx.visible = false
				_vfx_container.add_child(fx)
				_burst_pool.append(fx)
	if _muzzle_pool.is_empty() and _muzzle_scene != null:
		for i in MUZZLE_POOL_SIZE:
			var fx := _muzzle_scene.instantiate() as Node3D
			if fx != null:
				fx.name = "Muzzle_%02d" % i
				fx.visible = false
				_vfx_container.add_child(fx)
				_muzzle_pool.append(fx)
