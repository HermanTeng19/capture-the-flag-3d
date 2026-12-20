class_name ArenaBuilder
extends Node3D
## Procedurally constructs the sunlit paintball CTF stadium arena:
## Forward+ lighting/environment, mowed turf shader field, symmetrical inflatable
## bunker cover, perimeter fences, exterior bleachers/floodlights/foliage,
## AimRaycastPlane (Layer 10), and synchronously baked NavigationRegion3D.

const MODEL_DIR := "res://assets/models/"
const SHADER_TURF := "res://shaders/turf_field.gdshader"
const SHADER_CHAINLINK := "res://shaders/chainlink_fence.gdshader"

const BOUNDARY_WALL_HEIGHT := 4.5
const BOUNDARY_WALL_THICKNESS := 0.8
const APRON_WIDTH := 78.0
const APRON_DEPTH := 54.0
const FENCE_SEGMENT_LENGTH := 4.0

var nav_region: NavigationRegion3D
var aim_plane_body: StaticBody3D
var _bunker_footprints: Array[Dictionary] = []
var _cover_root: Node3D
var _exterior_root: Node3D
var _fence_root: Node3D
var _built := false


func _ready() -> void:
	if not _built:
		build_arena()


func build_arena() -> void:
	if _built:
		return
	_built = true
	_bunker_footprints.clear()

	_setup_lighting_and_environment()
	_setup_aim_raycast_plane()
	_setup_navigation_region()
	_build_ground_and_apron()
	_build_perimeter_walls_and_fences()
	_build_symmetrical_cover()
	_build_stadium_exterior()
	bake_navigation_sync()


func get_bunker_footprints() -> Array[Dictionary]:
	return _bunker_footprints.duplicate(true)


func get_navigation_region() -> NavigationRegion3D:
	return nav_region


func get_navigation_map() -> RID:
	if nav_region != null:
		return nav_region.get_navigation_map()
	return get_world_3d().navigation_map


func bake_navigation_sync() -> void:
	if nav_region == null:
		return
	var nav_mesh := NavigationMesh.new()
	nav_mesh.agent_radius = 0.5
	nav_mesh.agent_height = 1.8
	nav_mesh.agent_max_climb = 0.4
	nav_mesh.agent_max_slope = 45.0
	nav_mesh.cell_size = 0.25
	nav_mesh.cell_height = 0.2
	nav_mesh.region_min_size = 2.0
	nav_mesh.edge_max_length = 8.0
	nav_mesh.edge_max_error = 1.2
	nav_mesh.sample_partition_type = NavigationMesh.SAMPLE_PARTITION_WATERSHED
	nav_mesh.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nav_mesh.geometry_collision_mask = (
		GameConstants.LAYER_WORLD_GROUND
		| GameConstants.LAYER_COVER_HARD
		| GameConstants.LAYER_ARENA_BOUNDARY
	)
	nav_mesh.geometry_source_geometry_mode = NavigationMesh.SOURCE_GEOMETRY_ROOT_NODE_CHILDREN

	var source_geo := NavigationMeshSourceGeometryData3D.new()
	NavigationServer3D.parse_source_geometry_data(nav_mesh, source_geo, nav_region)
	NavigationServer3D.bake_from_source_geometry_data(nav_mesh, source_geo)
	var nav_map := nav_region.get_navigation_map()
	if nav_map.is_valid():
		NavigationServer3D.map_set_cell_size(nav_map, nav_mesh.cell_size)
		NavigationServer3D.map_set_cell_height(nav_map, nav_mesh.cell_height)
	nav_region.navigation_mesh = nav_mesh

	if nav_map.is_valid():
		NavigationServer3D.map_force_update(nav_map)


# ---------------------------------------------------------------------------
# Lighting, Sky & Forward+ Post-Processing
# ---------------------------------------------------------------------------

func _setup_lighting_and_environment() -> void:
	var sun := get_node_or_null("SunLight") as DirectionalLight3D
	if sun == null:
		sun = DirectionalLight3D.new()
		sun.name = "SunLight"
		add_child(sun)
	sun.light_color = Color("#FFF3D9")
	sun.light_energy = 1.32
	sun.rotation_degrees = Vector3(-48.0, -35.0, 0.0)
	sun.shadow_enabled = true
	sun.shadow_blur = 1.15
	sun.shadow_bias = 0.03
	sun.shadow_normal_bias = 1.2
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_max_distance = 110.0

	var world_env := get_node_or_null("WorldEnvironment") as WorldEnvironment
	if world_env == null:
		world_env = WorldEnvironment.new()
		world_env.name = "WorldEnvironment"
		add_child(world_env)

	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color("#1F6FEB")
	sky_mat.sky_horizon_color = Color("#A8D8FF")
	sky_mat.ground_bottom_color = Color("#466D3F")
	sky_mat.ground_horizon_color = Color("#B5D6B8")
	sky_mat.sun_angle_max = 30.0
	sky_mat.sun_curve = 0.12

	var sky := Sky.new()
	sky.sky_material = sky_mat

	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_color = Color("#DCEBFF")
	env.ambient_light_energy = 0.42
	env.ambient_light_sky_contribution = 0.72
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY

	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.05

	env.glow_enabled = true
	env.glow_hdr_threshold = 1.22
	env.glow_bloom = 0.10
	env.glow_intensity = 0.65
	env.glow_strength = 0.92
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT

	env.ssao_enabled = true
	env.ssao_radius = 1.1
	env.ssao_intensity = 1.35
	env.ssao_power = 1.25

	env.adjustment_enabled = true
	env.adjustment_saturation = 1.12
	env.adjustment_contrast = 1.04
	env.adjustment_brightness = 1.0

	if GameConstants.is_mobile_platform():
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
		sun.directional_shadow_max_distance = 75.0
		env.ssao_enabled = false
		env.glow_bloom = 0.06
		var vp := get_viewport()
		if vp != null:
			vp.scaling_3d_scale = 0.85
			vp.msaa_3d = Viewport.MSAA_DISABLED if vp.get_visible_rect().size.x < 1050.0 else Viewport.MSAA_2X

	world_env.environment = env


# ---------------------------------------------------------------------------
# Aim Raycast Plane (Layer 10 at Y = 1.05m)
# ---------------------------------------------------------------------------

func _setup_aim_raycast_plane() -> void:
	aim_plane_body = StaticBody3D.new()
	aim_plane_body.name = "AimRaycastPlane"
	aim_plane_body.collision_layer = GameConstants.LAYER_AIM_RAYCAST_PLANE
	aim_plane_body.collision_mask = 0
	aim_plane_body.position = Vector3(0.0, GameConstants.AIM_PLANE_Y, 0.0)

	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(140.0, 0.1, 100.0)
	col.shape = box
	aim_plane_body.add_child(col)
	add_child(aim_plane_body)


# ---------------------------------------------------------------------------
# Navigation Region & Ground
# ---------------------------------------------------------------------------

func _setup_navigation_region() -> void:
	nav_region = get_node_or_null("NavigationRegion3D") as NavigationRegion3D
	if nav_region == null:
		nav_region = NavigationRegion3D.new()
		nav_region.name = "NavigationRegion3D"
		add_child(nav_region)

	_cover_root = Node3D.new()
	_cover_root.name = "CoverRoot"
	nav_region.add_child(_cover_root)

	_fence_root = Node3D.new()
	_fence_root.name = "FenceRoot"
	add_child(_fence_root)

	_exterior_root = Node3D.new()
	_exterior_root.name = "StadiumExterior"
	add_child(_exterior_root)


func _build_ground_and_apron() -> void:
	# Playable 56m x 32m turf inside NavigationRegion3D
	var turf_body := StaticBody3D.new()
	turf_body.name = "TurfGround"
	turf_body.collision_layer = GameConstants.LAYER_WORLD_GROUND
	turf_body.collision_mask = 0
	nav_region.add_child(turf_body)

	var turf_col := CollisionShape3D.new()
	var turf_box := BoxShape3D.new()
	turf_box.size = Vector3(GameConstants.FIELD_WIDTH, 0.4, GameConstants.FIELD_DEPTH)
	turf_col.shape = turf_box
	turf_col.position = Vector3(0.0, -0.2, 0.0)
	turf_body.add_child(turf_col)

	var turf_mesh_inst := MeshInstance3D.new()
	turf_mesh_inst.name = "TurfMesh"
	var turf_plane := PlaneMesh.new()
	turf_plane.size = Vector2(GameConstants.FIELD_WIDTH, GameConstants.FIELD_DEPTH)
	turf_plane.subdivide_width = 8
	turf_plane.subdivide_depth = 4
	turf_mesh_inst.mesh = turf_plane
	turf_mesh_inst.layers = GameConstants.VIS_LAYER_ARENA_SURFACES
	turf_mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	turf_mesh_inst.material_override = _make_turf_material()
	turf_body.add_child(turf_mesh_inst)

	# Concrete apron surrounding the field (78m x 54m)
	var apron_mesh_inst := MeshInstance3D.new()
	apron_mesh_inst.name = "ConcreteApron"
	var apron_box_mesh := BoxMesh.new()
	apron_box_mesh.size = Vector3(APRON_WIDTH, 0.36, APRON_DEPTH)
	apron_mesh_inst.mesh = apron_box_mesh
	apron_mesh_inst.position = Vector3(0.0, -0.22, 0.0)
	apron_mesh_inst.layers = GameConstants.VIS_LAYER_ARENA_SURFACES
	apron_mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var apron_mat := StandardMaterial3D.new()
	apron_mat.albedo_color = Color("#9CA1A6")
	apron_mat.roughness = 0.92
	apron_mat.metallic = 0.0
	apron_mesh_inst.material_override = apron_mat
	add_child(apron_mesh_inst)

	# Subtle expanded green parklawn beyond the concrete apron so camera never sees void
	var lawn := MeshInstance3D.new()
	lawn.name = "OuterParkLawn"
	var lawn_plane := PlaneMesh.new()
	lawn_plane.size = Vector2(180.0, 140.0)
	lawn.mesh = lawn_plane
	lawn.position = Vector3(0.0, -0.35, 0.0)
	lawn.layers = GameConstants.VIS_LAYER_STADIUM_EXTERIOR
	lawn.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var lawn_mat := StandardMaterial3D.new()
	lawn_mat.albedo_color = Color("#4B8B46")
	lawn_mat.roughness = 0.95
	lawn.material_override = lawn_mat
	_exterior_root.add_child(lawn)


func _make_turf_material() -> Material:
	if ResourceLoader.exists(SHADER_TURF):
		var sh := load(SHADER_TURF) as Shader
		if sh != null:
			var sm := ShaderMaterial.new()
			sm.shader = sh
			sm.set_shader_parameter("field_size", Vector2(GameConstants.FIELD_WIDTH, GameConstants.FIELD_DEPTH))
			sm.set_shader_parameter("stripe_count", 14.0)
			sm.set_shader_parameter("grass_light", GameConstants.COLOR_GRASS_LIGHT)
			sm.set_shader_parameter("grass_dark", GameConstants.COLOR_GRASS_DARK)
			sm.set_shader_parameter("line_color", GameConstants.COLOR_LINE_WHITE)
			sm.set_shader_parameter("base_x", GameConstants.BASE_X)
			return sm
	var fallback := StandardMaterial3D.new()
	fallback.albedo_color = GameConstants.COLOR_GRASS_LIGHT
	fallback.roughness = 0.88
	return fallback


# ---------------------------------------------------------------------------
# Perimeter Walls (Layer 3) & Fences
# ---------------------------------------------------------------------------

func _build_perimeter_walls_and_fences() -> void:
	var hx := GameConstants.FIELD_HALF_X
	var hz := GameConstants.FIELD_HALF_Z
	var wt := BOUNDARY_WALL_THICKNESS
	var wh := BOUNDARY_WALL_HEIGHT

	# Collision walls added under nav_region so NavMesh respects field borders
	_add_boundary_wall("WallNorth", Vector3(0.0, wh * 0.5, -hz - wt * 0.5), Vector3(GameConstants.FIELD_WIDTH + wt * 2.0, wh, wt))
	_add_boundary_wall("WallSouth", Vector3(0.0, wh * 0.5, hz + wt * 0.5), Vector3(GameConstants.FIELD_WIDTH + wt * 2.0, wh, wt))
	_add_boundary_wall("WallWest", Vector3(-hx - wt * 0.5, wh * 0.5, 0.0), Vector3(wt, wh, GameConstants.FIELD_DEPTH + wt * 2.0))
	_add_boundary_wall("WallEast", Vector3(hx + wt * 0.5, wh * 0.5, 0.0), Vector3(wt, wh, GameConstants.FIELD_DEPTH + wt * 2.0))

	var chainlink_mat := _make_chainlink_material()

	# North sideline (-Z): full-height fence segments (14 x 4m = 56m)
	var x_count := int(round(GameConstants.FIELD_WIDTH / FENCE_SEGMENT_LENGTH))
	for i in x_count:
		var x := -hx + FENCE_SEGMENT_LENGTH * (float(i) + 0.5)
		var team_suffix := _fence_suffix_for_x(x)
		_spawn_fence_segment(
			"fence_segment_%s.glb" % team_suffix,
			Vector3(x, 0.0, -hz - 0.12),
			0.0,
			team_suffix,
			false,
			chainlink_mat
		)

	# South near sideline (+Z): low unobstructed kickboard + bumper rail
	for i in x_count:
		var x := -hx + FENCE_SEGMENT_LENGTH * (float(i) + 0.5)
		var team_suffix := _fence_suffix_for_x(x)
		_spawn_fence_segment(
			"fence_low_segment_%s.glb" % team_suffix,
			Vector3(x, 0.0, hz + 0.12),
			PI,
			team_suffix,
			true,
			null
		)

	# West (-X Azure) and East (+X Crimson) endlines (8 x 4m = 32m)
	var z_count := int(round(GameConstants.FIELD_DEPTH / FENCE_SEGMENT_LENGTH))
	for i in z_count:
		var z := -hz + FENCE_SEGMENT_LENGTH * (float(i) + 0.5)
		_spawn_fence_segment(
			"fence_segment_azure.glb",
			Vector3(-hx - 0.12, 0.0, z),
			PI * 0.5,
			"azure",
			false,
			chainlink_mat
		)
		_spawn_fence_segment(
			"fence_segment_crimson.glb",
			Vector3(hx + 0.12, 0.0, z),
			-PI * 0.5,
			"crimson",
			false,
			chainlink_mat
		)


func _fence_suffix_for_x(x: float) -> String:
	if x < -4.0:
		return "azure"
	if x > 4.0:
		return "crimson"
	return "neutral"


func _add_boundary_wall(wall_name: String, center: Vector3, size: Vector3) -> void:
	var body := StaticBody3D.new()
	body.name = wall_name
	body.collision_layer = GameConstants.LAYER_ARENA_BOUNDARY
	body.collision_mask = 0
	body.position = center

	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	col.shape = box
	body.add_child(col)
	nav_region.add_child(body)


func _make_chainlink_material() -> Material:
	if ResourceLoader.exists(SHADER_CHAINLINK):
		var sh := load(SHADER_CHAINLINK) as Shader
		if sh != null:
			var sm := ShaderMaterial.new()
			sm.shader = sh
			return sm
	var fallback := StandardMaterial3D.new()
	fallback.albedo_color = Color(0.75, 0.8, 0.85, 0.35)
	fallback.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fallback.cull_mode = BaseMaterial3D.CULL_DISABLED
	return fallback


func _spawn_fence_segment(
	filename: String,
	pos: Vector3,
	yaw_rad: float,
	suffix: String,
	low_fence: bool,
	chainlink_mat: Material
) -> void:
	var node := _instantiate_model(filename)
	if node != null:
		node.position = pos
		node.rotation.y = yaw_rad
		_set_visual_layer_recursive(node, GameConstants.VIS_LAYER_ARENA_SURFACES)
		if chainlink_mat != null:
			_apply_chainlink_shader_recursive(node, chainlink_mat)
		_fence_root.add_child(node)
		return

	# Clean procedural fallback if .glb isn't imported yet
	var fb := Node3D.new()
	fb.position = pos
	fb.rotation.y = yaw_rad
	var rail_color := GameConstants.COLOR_NEUTRAL_YELLOW
	if suffix == "azure":
		rail_color = GameConstants.COLOR_AZURE_PRIMARY
	elif suffix == "crimson":
		rail_color = GameConstants.COLOR_CRIMSON_PRIMARY

	var kick := MeshInstance3D.new()
	var kick_mesh := BoxMesh.new()
	kick_mesh.size = Vector3(FENCE_SEGMENT_LENGTH, 0.85, 0.22)
	kick.mesh = kick_mesh
	kick.position = Vector3(0.0, 0.425, 0.0)
	kick.layers = GameConstants.VIS_LAYER_ARENA_SURFACES
	var wood_mat := StandardMaterial3D.new()
	wood_mat.albedo_color = GameConstants.COLOR_WOOD_RAIL
	wood_mat.roughness = 0.78
	kick.material_override = wood_mat
	fb.add_child(kick)

	var rail := MeshInstance3D.new()
	var rail_mesh := BoxMesh.new()
	rail_mesh.size = Vector3(FENCE_SEGMENT_LENGTH, 0.14, 0.26)
	rail.mesh = rail_mesh
	rail.position = Vector3(0.0, 0.88, 0.0)
	rail.layers = GameConstants.VIS_LAYER_ARENA_SURFACES
	var rail_mat := StandardMaterial3D.new()
	rail_mat.albedo_color = rail_color
	rail_mat.roughness = 0.42
	rail.material_override = rail_mat
	fb.add_child(rail)

	if not low_fence and chainlink_mat != null:
		var panel := MeshInstance3D.new()
		panel.name = "ChainlinkPanel"
		var quad := QuadMesh.new()
		quad.size = Vector2(FENCE_SEGMENT_LENGTH, 2.25)
		panel.mesh = quad
		panel.position = Vector3(0.0, 2.02, 0.0)
		panel.layers = GameConstants.VIS_LAYER_ARENA_SURFACES
		panel.material_override = chainlink_mat
		fb.add_child(panel)

	_fence_root.add_child(fb)


func _apply_chainlink_shader_recursive(root: Node, mat: Material) -> void:
	if root is MeshInstance3D and root.name.contains("ChainlinkPanel"):
		(root as MeshInstance3D).material_override = mat
	for child in root.get_children():
		_apply_chainlink_shader_recursive(child, mat)


# ---------------------------------------------------------------------------
# Symmetrical Tactical Cover Layout (Exact X-mirror symmetry, >= 2.8m lanes)
# ---------------------------------------------------------------------------

func _build_symmetrical_cover() -> void:
	var yellow := GameConstants.COLOR_NEUTRAL_YELLOW
	var azure := GameConstants.COLOR_AZURE_PRIMARY
	var crimson := GameConstants.COLOR_CRIMSON_PRIMARY
	var tire_color := Color("#393E46")
	var crate_color := Color("#A47148")

	# Center X = 0
	_spawn_cylinder_cover("CenterTower", "bunker_center_tower.glb", Vector3(0.0, 0.0, 0.0), 1.7, 2.3, yellow)
	for s in [-1.0, 1.0]:
		_spawn_cylinder_cover("CenterCan_%s" % ("S" if s > 0.0 else "N"), "bunker_can_yellow.glb", Vector3(0.0, 0.0, 9.5 * s), 0.95, 2.1, yellow)
		_spawn_box_cover("CenterSnake_%s" % ("S" if s > 0.0 else "N"), "bunker_snake_yellow.glb", Vector3(0.0, 0.0, 13.6 * s), Vector3(4.0, 1.25, 1.35), 0.0, yellow)

	# Mirrored halves: side = -1 (Azure), +1 (Crimson)
	for side in [-1.0, 1.0]:
		var team_tag := "azure" if side < 0.0 else "crimson"
		var team_col := azure if side < 0.0 else crimson
		var yaw_toward_center := -PI * 0.5 if side < 0.0 else PI * 0.5

		# Inner flanks
		for zs in [-1.0, 1.0]:
			_spawn_box_cover(
				"Wedge_%s_%s" % [team_tag, "S" if zs > 0.0 else "N"],
				"bunker_wedge_%s.glb" % team_tag,
				Vector3(7.8 * side, 0.0, 5.2 * zs),
				Vector3(2.8, 1.9, 1.6),
				yaw_toward_center,
				team_col
			)
			_spawn_cylinder_cover(
				"TireInner_%s_%s" % [team_tag, "S" if zs > 0.0 else "N"],
				"prop_tire_stack.glb",
				Vector3(6.5 * side, 0.0, 11.5 * zs),
				0.68,
				1.35,
				tire_color
			)

		# Mid-base defense
		_spawn_box_cover(
			"SnakeDef_%s" % team_tag,
			"bunker_snake_%s.glb" % team_tag,
			Vector3(14.2 * side, 0.0, 0.0),
			Vector3(4.0, 1.25, 1.35),
			PI * 0.5,
			team_col
		)
		for zs in [-1.0, 1.0]:
			_spawn_cylinder_cover(
				"CanDef_%s_%s" % [team_tag, "S" if zs > 0.0 else "N"],
				"bunker_can_%s.glb" % team_tag,
				Vector3(15.0 * side, 0.0, 8.5 * zs),
				0.95,
				2.1,
				team_col
			)
			_spawn_box_cover(
				"CrateStack_%s_%s" % [team_tag, "S" if zs > 0.0 else "N"],
				"prop_crate_stack.glb",
				Vector3(12.8 * side, 0.0, 12.8 * zs),
				Vector3(1.85, 1.45, 1.55),
				0.0 if side < 0.0 else PI,
				crate_color
			)
			# Base corners
			_spawn_cylinder_cover(
				"TireCorner_%s_%s" % [team_tag, "S" if zs > 0.0 else "N"],
				"prop_tire_stack.glb",
				Vector3(19.5 * side, 0.0, 11.0 * zs),
				0.68,
				1.35,
				tire_color
			)
			_spawn_box_cover(
				"CrateCorner_%s_%s" % [team_tag, "S" if zs > 0.0 else "N"],
				"prop_crate_single.glb",
				Vector3(17.5 * side, 0.0, 13.4 * zs),
				Vector3(1.15, 1.05, 1.15),
				0.0,
				crate_color
			)


func _spawn_cylinder_cover(
	cover_name: String,
	filename: String,
	pos: Vector3,
	radius: float,
	height: float,
	minimap_color: Color
) -> void:
	var body := StaticBody3D.new()
	body.name = cover_name
	body.position = pos
	body.collision_layer = GameConstants.LAYER_COVER_HARD
	body.collision_mask = 0

	var col := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = radius
	cyl.height = height
	col.shape = cyl
	col.position = Vector3(0.0, height * 0.5, 0.0)
	body.add_child(col)

	var visual := _instantiate_model(filename)
	if visual != null:
		_set_visual_layer_recursive(visual, GameConstants.VIS_LAYER_ARENA_SURFACES)
		body.add_child(visual)
	else:
		var mesh_inst := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = radius * 0.94
		cm.bottom_radius = radius
		cm.height = height
		mesh_inst.mesh = cm
		mesh_inst.position = Vector3(0.0, height * 0.5, 0.0)
		mesh_inst.layers = GameConstants.VIS_LAYER_ARENA_SURFACES
		var mat := StandardMaterial3D.new()
		mat.albedo_color = minimap_color
		mat.roughness = 0.42
		mesh_inst.material_override = mat
		body.add_child(mesh_inst)

	_cover_root.add_child(body)
	_bunker_footprints.append({
		"pos": Vector2(pos.x, pos.z),
		"size": Vector2(radius * 2.0, radius * 2.0),
		"shape": "circle",
		"color": minimap_color,
		"rot": 0.0,
	})


func _spawn_box_cover(
	cover_name: String,
	filename: String,
	pos: Vector3,
	size: Vector3,
	yaw_rad: float,
	minimap_color: Color
) -> void:
	var body := StaticBody3D.new()
	body.name = cover_name
	body.position = pos
	body.rotation.y = yaw_rad
	body.collision_layer = GameConstants.LAYER_COVER_HARD
	body.collision_mask = 0

	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	col.shape = box
	col.position = Vector3(0.0, size.y * 0.5, 0.0)
	body.add_child(col)

	var visual := _instantiate_model(filename)
	if visual != null:
		_set_visual_layer_recursive(visual, GameConstants.VIS_LAYER_ARENA_SURFACES)
		body.add_child(visual)
	else:
		var mesh_inst := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = size
		mesh_inst.mesh = bm
		mesh_inst.position = Vector3(0.0, size.y * 0.5, 0.0)
		mesh_inst.layers = GameConstants.VIS_LAYER_ARENA_SURFACES
		var mat := StandardMaterial3D.new()
		mat.albedo_color = minimap_color
		mat.roughness = 0.45
		mesh_inst.material_override = mat
		body.add_child(mesh_inst)

	_cover_root.add_child(body)
	_bunker_footprints.append({
		"pos": Vector2(pos.x, pos.z),
		"size": Vector2(size.x, size.z),
		"shape": "rect",
		"color": minimap_color,
		"rot": yaw_rad,
	})


# ---------------------------------------------------------------------------
# Stadium Exterior Surroundings (Layer 3 visual, no Decal target)
# ---------------------------------------------------------------------------

func _build_stadium_exterior() -> void:
	# 3 Bleachers along North sideline (-Z), rotated PI to face the field (+Z)
	for bx in [-17.5, 0.0, 17.5]:
		_spawn_exterior_prop("stadium_bleacher.glb", Vector3(bx, 0.0, -21.5), PI, Vector3.ONE, Color("#CBD5E1"), Vector3(14.0, 5.4, 5.8))

	# 4 corner floodlight towers facing inward
	var corners := [
		Vector3(-31.5, 0.0, -19.0),
		Vector3(31.5, 0.0, -19.0),
		Vector3(-31.5, 0.0, 19.0),
		Vector3(31.5, 0.0, 19.0),
	]
	for corner in corners:
		var to_center := Vector3(-corner.x, 0.0, -corner.z).normalized()
		var yaw := atan2(-to_center.x, -to_center.z)
		_spawn_exterior_prop("stadium_floodlight.glb", corner, yaw, Vector3.ONE, Color("#64748B"), Vector3(1.1, 12.5, 1.1))

	# Perimeter hedges along north, west, east walkways
	for hx in [-28.0, -24.0, -8.5, 8.5, 24.0, 28.0]:
		_spawn_exterior_prop("env_hedge_row.glb", Vector3(hx, 0.0, -25.2), 0.0, Vector3.ONE, Color("#2E7D32"), Vector3(4.0, 1.3, 1.2))
	for hz in [-10.0, -4.0, 4.0, 10.0]:
		_spawn_exterior_prop("env_hedge_row.glb", Vector3(-34.2, 0.0, hz), PI * 0.5, Vector3.ONE, Color("#2E7D32"), Vector3(4.0, 1.3, 1.2))
		_spawn_exterior_prop("env_hedge_row.glb", Vector3(34.2, 0.0, hz), PI * 0.5, Vector3.ONE, Color("#2E7D32"), Vector3(4.0, 1.3, 1.2))

	# Trees framing north, west, east exterior (leave south +Z open for clear camera view)
	var broadleaf_positions := [
		Vector3(-33.5, 0.0, -24.0),
		Vector3(-26.5, 0.0, -28.0),
		Vector3(-9.5, 0.0, -28.5),
		Vector3(9.5, 0.0, -28.5),
		Vector3(26.5, 0.0, -28.0),
		Vector3(33.5, 0.0, -24.0),
		Vector3(-37.5, 0.0, -11.0),
		Vector3(-38.0, 0.0, 8.0),
		Vector3(37.5, 0.0, -11.0),
		Vector3(38.0, 0.0, 8.0),
	]
	for idx in broadleaf_positions.size():
		var sc := 0.92 + float(idx % 3) * 0.12
		_spawn_exterior_prop("env_tree_broadleaf.glb", broadleaf_positions[idx], float(idx) * 1.1, Vector3.ONE * sc, Color("#388E3C"), Vector3(2.8, 6.2, 2.8))

	var pine_positions := [
		Vector3(-31.0, 0.0, -27.5),
		Vector3(-19.0, 0.0, -29.0),
		Vector3(0.0, 0.0, -29.5),
		Vector3(19.0, 0.0, -29.0),
		Vector3(31.0, 0.0, -27.5),
		Vector3(-38.5, 0.0, -2.0),
		Vector3(38.5, 0.0, -2.0),
		Vector3(-37.0, 0.0, 15.5),
		Vector3(37.0, 0.0, 15.5),
	]
	for idx in pine_positions.size():
		var sc := 0.88 + float(idx % 4) * 0.1
		_spawn_exterior_prop("env_tree_pine.glb", pine_positions[idx], float(idx) * 0.9, Vector3.ONE * sc, Color("#1E6B3A"), Vector3(2.4, 7.0, 2.4))


func _spawn_exterior_prop(
	filename: String,
	pos: Vector3,
	yaw_rad: float,
	scale_vec: Vector3,
	fallback_color: Color,
	fallback_size: Vector3
) -> void:
	var visual := _instantiate_model(filename)
	if visual != null:
		visual.position = pos
		visual.rotation.y = yaw_rad
		visual.scale = scale_vec
		_set_visual_layer_recursive(visual, GameConstants.VIS_LAYER_STADIUM_EXTERIOR)
		_exterior_root.add_child(visual)
		return

	var mesh_inst := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = fallback_size
	mesh_inst.mesh = bm
	mesh_inst.position = pos + Vector3(0.0, fallback_size.y * 0.5 * scale_vec.y, 0.0)
	mesh_inst.rotation.y = yaw_rad
	mesh_inst.scale = scale_vec
	mesh_inst.layers = GameConstants.VIS_LAYER_STADIUM_EXTERIOR
	var mat := StandardMaterial3D.new()
	mat.albedo_color = fallback_color
	mat.roughness = 0.85
	mesh_inst.material_override = mat
	_exterior_root.add_child(mesh_inst)


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

func _instantiate_model(filename: String) -> Node3D:
	var path := MODEL_DIR + filename
	if not ResourceLoader.exists(path):
		return null
	var packed := load(path) as PackedScene
	if packed == null:
		return null
	return packed.instantiate() as Node3D


func _set_visual_layer_recursive(node: Node, layer_mask: int) -> void:
	if node is VisualInstance3D:
		(node as VisualInstance3D).layers = layer_mask
	for child in node.get_children():
		_set_visual_layer_recursive(child, layer_mask)
