class_name PaintSplatterPool
extends Node3D
## Ring-buffered pool of persistent paint splatters.
## Uses native Decal nodes on Forward+/Mobile (cull_mask=1, depth=0.35m)
## and automatically falls back to textured PlaneMesh quads on Web / gl_compatibility.

var _use_compat_quads: bool = false
var _max_splatters: int = GameConstants.MAX_SPLATTERS
var _decals: Array[Decal] = []
var _quads: Array[MeshInstance3D] = []
var _quad_mats: Array[StandardMaterial3D] = []
var _shared_quad_mesh: PlaneMesh = null
var _splat_textures: Array[Texture2D] = []
var _write_index: int = 0
var _active_count: int = 0
var _rng := RandomNumberGenerator.new()

# Lightweight pop-in animation tracking (avoids spawning hundreds of Tweens)
var _animating: Array[Dictionary] = []


func _ready() -> void:
	_rng.randomize()
	_detect_backend()
	_load_splat_textures()
	_allocate_pool()


func is_using_compat_quads() -> bool:
	return _use_compat_quads


func _detect_backend() -> void:
	_use_compat_quads = (
		OS.has_feature("web")
		or RenderingServer.get_current_rendering_method() == "gl_compatibility"
	)
	_max_splatters = (
		GameConstants.MAX_SPLATTERS_MOBILE
		if GameConstants.is_mobile_platform()
		else GameConstants.MAX_SPLATTERS
	)


func _process(delta: float) -> void:
	if _animating.is_empty():
		return
	var i := _animating.size() - 1
	while i >= 0:
		var entry: Dictionary = _animating[i]
		var node: Node3D = entry["node"]
		if not is_instance_valid(node) or not node.visible:
			_animating.remove_at(i)
			i -= 1
			continue
		var elapsed: float = entry["elapsed"] + delta
		var dur: float = entry["duration"]
		var target_diam: float = entry["target_diam"]
		var is_quad: bool = entry["is_quad"]
		if elapsed >= dur:
			if is_quad:
				node.scale = Vector3(target_diam, 1.0, target_diam)
			else:
				(node as Decal).size = Vector3(target_diam, GameConstants.SPLATTER_PROJECTION_DEPTH, target_diam)
			_animating.remove_at(i)
		else:
			entry["elapsed"] = elapsed
			var t := elapsed / dur
			# Punchy pop-in with slight elastic overshoot (1.08x)
			var factor := 0.35 + 0.73 * sin(t * PI * 0.62)
			if t > 0.7:
				factor = lerpf(1.08, 1.0, (t - 0.7) / 0.3)
			var d := target_diam * clampf(factor, 0.3, 1.12)
			if is_quad:
				node.scale = Vector3(d, 1.0, d)
			else:
				(node as Decal).size = Vector3(d, GameConstants.SPLATTER_PROJECTION_DEPTH, d)
			_animating[i] = entry
		i -= 1


func spawn_splatter(hit_pos: Vector3, hit_normal: Vector3, team: int, size_scale: float = 1.0) -> void:
	if (_use_compat_quads and _quads.is_empty()) or (not _use_compat_quads and _decals.is_empty()):
		_detect_backend()
		_load_splat_textures()
		_allocate_pool()

	var idx := _write_index
	_write_index = (_write_index + 1) % _max_splatters
	if _active_count < _max_splatters:
		_active_count += 1

	var normal := hit_normal.normalized() if hit_normal.length_squared() > 0.0001 else Vector3.UP
	var spin := _rng.randf_range(0.0, TAU)

	var base_diam := _rng.randf_range(GameConstants.SPLATTER_MIN_DIAMETER, GameConstants.SPLATTER_MAX_DIAMETER)
	var target_diam := maxf(0.25, base_diam * size_scale)

	# Choose bright/wet paint variation for lively arcade readability
	var bright := _rng.randf() > 0.58
	var paint_color := GameConstants.get_team_paint_color(team, bright)
	var jitter := _rng.randf_range(-0.04, 0.05)
	paint_color = Color(
		clampf(paint_color.r + jitter, 0.0, 1.0),
		clampf(paint_color.g + jitter, 0.0, 1.0),
		clampf(paint_color.b + jitter, 0.0, 1.0),
		0.96
	)

	var splat_tex: Texture2D = null
	if not _splat_textures.is_empty():
		splat_tex = _splat_textures[_rng.randi_range(0, _splat_textures.size() - 1)]

	var basis := GameConstants.build_decal_basis_from_normal(normal, spin)
	var anim_node: Node3D = null

	if _use_compat_quads:
		var quad := _quads[idx]
		var mat := _quad_mats[idx]
		mat.albedo_texture = splat_tex
		mat.albedo_color = paint_color
		quad.layers = GameConstants.VIS_LAYER_ARENA_SURFACES
		quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		quad.sorting_offset = float(idx % 16) * 0.002
		var offset := 0.018 + float(idx % 16) * 0.0012
		quad.global_transform = Transform3D(basis, hit_pos + normal * offset)
		var start_d := target_diam * 0.42
		quad.scale = Vector3(start_d, 1.0, start_d)
		quad.visible = true
		anim_node = quad
	else:
		var decal := _decals[idx]
		if splat_tex != null:
			decal.texture_albedo = splat_tex
		decal.modulate = paint_color
		decal.cull_mask = GameConstants.VIS_LAYER_ARENA_SURFACES
		decal.scale = Vector3.ONE
		# Keep size.y strictly at SPLATTER_PROJECTION_DEPTH (0.35m) from frame 0
		decal.size = Vector3(target_diam * 0.42, GameConstants.SPLATTER_PROJECTION_DEPTH, target_diam * 0.42)
		decal.global_transform = Transform3D(basis, hit_pos + normal * GameConstants.SPLATTER_SURFACE_OFFSET)
		decal.visible = true
		anim_node = decal

	# Remove any stale animation entry referencing the same recycled node
	for j in range(_animating.size() - 1, -1, -1):
		if _animating[j]["node"] == anim_node:
			_animating.remove_at(j)
			break

	_animating.append({
		"node": anim_node,
		"elapsed": 0.0,
		"duration": 0.095,
		"target_diam": target_diam,
		"is_quad": _use_compat_quads,
	})


func clear_all() -> void:
	_animating.clear()
	_write_index = 0
	_active_count = 0
	for decal in _decals:
		if is_instance_valid(decal):
			decal.visible = false
	for quad in _quads:
		if is_instance_valid(quad):
			quad.visible = false


func get_active_count() -> int:
	return _active_count


func _allocate_pool() -> void:
	var default_tex: Texture2D = _splat_textures[0] if not _splat_textures.is_empty() else null
	if _use_compat_quads:
		if not _quads.is_empty():
			return
		_shared_quad_mesh = PlaneMesh.new()
		_shared_quad_mesh.size = Vector2(1.0, 1.0)
		_shared_quad_mesh.subdivide_width = 0
		_shared_quad_mesh.subdivide_depth = 0
		for i in _max_splatters:
			var mat := StandardMaterial3D.new()
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.cull_mode = BaseMaterial3D.CULL_DISABLED
			mat.roughness = 0.22
			mat.metallic = 0.0
			mat.albedo_texture = default_tex
			mat.albedo_color = Color(1.0, 1.0, 1.0, 0.96)
			var quad := MeshInstance3D.new()
			quad.name = "SplatQuad_%03d" % i
			quad.mesh = _shared_quad_mesh
			quad.material_override = mat
			quad.layers = GameConstants.VIS_LAYER_ARENA_SURFACES
			quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			quad.visible = false
			add_child(quad)
			_quads.append(quad)
			_quad_mats.append(mat)
		return

	if not _decals.is_empty():
		return
	for i in _max_splatters:
		var decal := Decal.new()
		decal.name = "Splat_%03d" % i
		decal.cull_mask = GameConstants.VIS_LAYER_ARENA_SURFACES
		decal.size = Vector3(1.0, GameConstants.SPLATTER_PROJECTION_DEPTH, 1.0)
		decal.albedo_mix = 0.96
		decal.normal_fade = 0.45
		decal.upper_fade = 0.14
		decal.lower_fade = 0.18
		decal.distance_fade_enabled = false
		decal.texture_albedo = default_tex
		decal.visible = false
		add_child(decal)
		_decals.append(decal)


func _load_splat_textures() -> void:
	_splat_textures.clear()
	for i in range(1, GameConstants.SPLATTER_VARIANT_COUNT + 1):
		var path := "res://assets/textures/splat_%02d.png" % i
		if ResourceLoader.exists(path):
			var loaded := load(path)
			if loaded is Texture2D:
				_splat_textures.append(loaded)
	if _splat_textures.is_empty():
		# Crisp procedural RGBA paint splat fallback if PNGs are not imported yet
		for i in GameConstants.SPLATTER_VARIANT_COUNT:
			_splat_textures.append(_generate_procedural_splat(128, 1000 + i * 73))


func _generate_procedural_splat(resolution: int, seed_val: int) -> ImageTexture:
	var local_rng := RandomNumberGenerator.new()
	local_rng.seed = seed_val
	var img := Image.create(resolution, resolution, false, Image.FORMAT_RGBA8)
	img.fill(Color(1.0, 1.0, 1.0, 0.0))

	var center := Vector2(resolution * 0.5, resolution * 0.5)
	var base_r := resolution * 0.24

	# Build organic radial blob lobes + scattered droplets
	var lobes: Array[Dictionary] = []
	var lobe_count := local_rng.randi_range(6, 10)
	for l in lobe_count:
		var ang := (TAU * float(l) / float(lobe_count)) + local_rng.randf_range(-0.28, 0.28)
		var dist := local_rng.randf_range(0.08, 0.24) * resolution
		lobes.append({
			"pos": center + Vector2(cos(ang), sin(ang)) * dist,
			"r": local_rng.randf_range(0.07, 0.145) * resolution,
		})

	var drops: Array[Dictionary] = []
	var drop_count := local_rng.randi_range(8, 14)
	for d in drop_count:
		var ang := local_rng.randf_range(0.0, TAU)
		var dist := local_rng.randf_range(0.28, 0.44) * resolution
		drops.append({
			"pos": center + Vector2(cos(ang), sin(ang)) * dist,
			"r": local_rng.randf_range(0.018, 0.052) * resolution,
		})

	for y in resolution:
		for x in resolution:
			var p := Vector2(x + 0.5, y + 0.5)
			var alpha := 0.0
			var d_center := p.distance_to(center)
			if d_center < base_r:
				alpha = maxf(alpha, clampf((base_r - d_center) * 0.45, 0.0, 1.0))
			for lobe in lobes:
				var dl: float = p.distance_to(lobe["pos"])
				var rl: float = lobe["r"]
				if dl < rl:
					alpha = maxf(alpha, clampf((rl - dl) * 0.55, 0.0, 1.0))
			for drop in drops:
				var dd: float = p.distance_to(drop["pos"])
				var rd: float = drop["r"]
				if dd < rd:
					alpha = maxf(alpha, clampf((rd - dd) * 0.65, 0.0, 1.0))
			if alpha > 0.02:
				# Slight glossy bright highlight near center for wet paint appearance
				var sheen := clampf(1.0 - d_center / (resolution * 0.45), 0.85, 1.0)
				img.set_pixel(x, y, Color(sheen, sheen, sheen, alpha))

	return ImageTexture.create_from_image(img)
