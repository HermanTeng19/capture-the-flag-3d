class_name BasePedestal
extends Node3D
## Team base stone/steel pedestal with walkable sloped top (Layer 1),
## glowing pulsing energy ring (VIS_LAYER_ACTORS_VFX), and BaseZoneTrigger (Layer 9).

const SHADER_ENERGY_RING := "res://shaders/energy_ring.gdshader"

@export var team: int = GameConstants.Team.AZURE

var game_manager: Node
var trigger_area: Area3D
var ring_mesh: MeshInstance3D
var _initialized := false


func _ready() -> void:
	if not _initialized:
		setup(team, game_manager)


func setup(p_team: int, p_game_manager: Node = null) -> void:
	team = p_team
	if p_game_manager != null:
		game_manager = p_game_manager
	if _initialized:
		return
	_initialized = true

	_build_visual()
	_build_collision()
	_build_energy_ring()
	_build_trigger_zone()


func set_game_manager(p_game_manager: Node) -> void:
	game_manager = p_game_manager


func get_team() -> int:
	return team


func _build_visual() -> void:
	var suffix := "azure" if team == GameConstants.Team.AZURE else "crimson"
	var model_path := "res://assets/models/base_pedestal_%s.glb" % suffix
	if ResourceLoader.exists(model_path):
		var packed := load(model_path) as PackedScene
		if packed != null:
			var inst := packed.instantiate() as Node3D
			if inst != null:
				inst.name = "PedestalModel"
				_set_visual_layer_recursive(inst, GameConstants.VIS_LAYER_ARENA_SURFACES)
				add_child(inst)
				return

	# Clean procedural fallback
	var cyl := MeshInstance3D.new()
	cyl.name = "PedestalFallback"
	var cm := CylinderMesh.new()
	cm.top_radius = GameConstants.BASE_PEDESTAL_RADIUS * 0.92
	cm.bottom_radius = GameConstants.BASE_PEDESTAL_RADIUS
	cm.height = GameConstants.BASE_PEDESTAL_HEIGHT
	cm.radial_segments = 16
	cyl.mesh = cm
	cyl.position = Vector3(0.0, GameConstants.BASE_PEDESTAL_HEIGHT * 0.5, 0.0)
	cyl.layers = GameConstants.VIS_LAYER_ARENA_SURFACES
	var mat := StandardMaterial3D.new()
	mat.albedo_color = GameConstants.COLOR_CONCRETE.lerp(GameConstants.get_team_color(team), 0.25)
	mat.roughness = 0.52
	cyl.material_override = mat
	add_child(cyl)


func _build_collision() -> void:
	# Smooth beveled octagonal frustum so CharacterBody3D glides smoothly up onto the pedestal
	var body := StaticBody3D.new()
	body.name = "PedestalCollider"
	body.collision_layer = GameConstants.LAYER_WORLD_GROUND
	body.collision_mask = 0

	var pts := PackedVector3Array()
	var sides := 12
	var r_bottom := GameConstants.BASE_PEDESTAL_RADIUS + 0.55
	var r_top := GameConstants.BASE_PEDESTAL_RADIUS - 0.15
	var h := GameConstants.BASE_PEDESTAL_HEIGHT
	for i in sides:
		var ang := TAU * float(i) / float(sides)
		var ca := cos(ang)
		var sa := sin(ang)
		pts.append(Vector3(ca * r_bottom, 0.0, sa * r_bottom))
		pts.append(Vector3(ca * r_top, h, sa * r_top))

	var convex := ConvexPolygonShape3D.new()
	convex.points = pts
	var col := CollisionShape3D.new()
	col.shape = convex
	body.add_child(col)
	add_child(body)


func _build_energy_ring() -> void:
	ring_mesh = MeshInstance3D.new()
	ring_mesh.name = "BaseEnergyRing"
	var plane := PlaneMesh.new()
	var d := GameConstants.BASE_PEDESTAL_RADIUS * 2.25
	plane.size = Vector2(d, d)
	ring_mesh.mesh = plane
	ring_mesh.position = Vector3(0.0, 0.035, 0.0)
	ring_mesh.layers = GameConstants.VIS_LAYER_ACTORS_VFX
	ring_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var mat: Material
	if ResourceLoader.exists(SHADER_ENERGY_RING):
		var sh := load(SHADER_ENERGY_RING) as Shader
		if sh != null:
			var sm := ShaderMaterial.new()
			sm.shader = sh
			sm.set_shader_parameter("ring_color", GameConstants.get_team_accent_color(team))
			sm.set_shader_parameter("emission_strength", 1.55)
			sm.set_shader_parameter("pulse_speed", 2.6)
			sm.set_shader_parameter("show_chevron", false)
			mat = sm

	if mat == null:
		var fm := StandardMaterial3D.new()
		fm.albedo_color = GameConstants.get_team_accent_color(team)
		fm.emission_enabled = true
		fm.emission = GameConstants.get_team_accent_color(team)
		fm.emission_energy_multiplier = 2.0
		fm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat = fm

	ring_mesh.material_override = mat
	add_child(ring_mesh)


func _build_trigger_zone() -> void:
	trigger_area = Area3D.new()
	trigger_area.name = "BaseZoneTrigger"
	trigger_area.collision_layer = GameConstants.LAYER_BASE_ZONE_TRIGGER
	trigger_area.collision_mask = GameConstants.MASK_BOTH_TEAMS
	trigger_area.monitoring = true
	trigger_area.monitorable = true

	var col := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = GameConstants.BASE_PEDESTAL_RADIUS * 1.05
	cyl.height = 3.2
	col.shape = cyl
	col.position = Vector3(0.0, 1.6, 0.0)
	trigger_area.add_child(col)

	trigger_area.body_entered.connect(_on_body_entered)
	add_child(trigger_area)


func _on_body_entered(body: Node3D) -> void:
	_try_trigger_capture(body)


func _physics_process(_delta: float) -> void:
	if trigger_area == null or game_manager == null:
		return
	for body in trigger_area.get_overlapping_bodies():
		if body is Node3D:
			_try_trigger_capture(body as Node3D)


func _try_trigger_capture(body: Node3D) -> void:
	if game_manager == null or not game_manager.has_method("try_score_capture"):
		return
	if body == null or not body.has_method("get_carried_flag"):
		return
	if body.get_carried_flag() != null:
		game_manager.try_score_capture(body, team)


func _set_visual_layer_recursive(node: Node, layer_mask: int) -> void:
	if node is VisualInstance3D:
		(node as VisualInstance3D).layers = layer_mask
	for child in node.get_children():
		_set_visual_layer_recursive(child, layer_mask)
