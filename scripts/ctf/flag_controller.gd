class_name FlagController
extends Node3D
## Complete Capture the Flag state machine:
## AT_BASE -> CARRIED (attached to carrier.get_flag_mount_point() at 0.72 scale)
## -> DROPPED (clamped inside field bounds, 18s auto-return, friendly instant return, enemy pickup).

signal state_changed(flag_team: int, new_state: int, carrier: Node3D, return_timer: float)

const SHADER_FLAG_WAVE := "res://shaders/flag_wave.gdshader"
const SHADER_ENERGY_RING := "res://shaders/energy_ring.gdshader"
const CARRIED_SCALE := 0.72
const FLAG_CLOTH_OFFSET := Vector3(0.05, 3.08, 0.0)

@export var team: int = GameConstants.Team.AZURE

var state: int = GameConstants.FlagState.AT_BASE
var carrier: Node3D = null
var base_position: Vector3 = Vector3.ZERO
var return_timer: float = 0.0
var trigger_area: Area3D
var drop_ring: MeshInstance3D

var _home_parent: Node
var _visual_root: Node3D
var _initialized := false
var _pickup_grace_timer := 0.0


func _ready() -> void:
	if not _initialized:
		setup(team, global_position)


func setup(p_team: int, p_base_pos: Vector3) -> void:
	team = p_team
	base_position = p_base_pos
	_home_parent = get_parent()
	if not _initialized:
		_initialized = true
		_build_flag_visuals()
		_build_drop_ring()
		_build_trigger_area()
	return_to_base("init", true)


func get_team() -> int:
	return team


func get_state() -> int:
	return state


func get_carrier() -> Node3D:
	return carrier if is_instance_valid(carrier) else null


func get_return_timer() -> float:
	return return_timer


func is_at_base() -> bool:
	return state == GameConstants.FlagState.AT_BASE


func is_carried() -> bool:
	return state == GameConstants.FlagState.CARRIED


func is_dropped() -> bool:
	return state == GameConstants.FlagState.DROPPED


func get_flag_position() -> Vector3:
	if state == GameConstants.FlagState.CARRIED and carrier != null and is_instance_valid(carrier):
		return carrier.global_position
	return global_position


func _physics_process(delta: float) -> void:
	if _pickup_grace_timer > 0.0:
		_pickup_grace_timer = maxf(0.0, _pickup_grace_timer - delta)

	if state == GameConstants.FlagState.CARRIED:
		if carrier == null or not is_instance_valid(carrier) or not _is_unit_alive(carrier):
			var drop_pos := global_position
			drop(drop_pos)
		return

	if state == GameConstants.FlagState.DROPPED:
		return_timer -= delta
		if return_timer <= 0.0:
			return_to_base("timeout")
			return

	# Check overlapping bodies for responsive pickup/return even if already standing inside
	if trigger_area != null and trigger_area.monitoring and _pickup_grace_timer <= 0.0:
		for body in trigger_area.get_overlapping_bodies():
			if body is Node3D:
				_handle_unit_touch(body as Node3D)
				if state == GameConstants.FlagState.CARRIED:
					break


func pickup(unit: Node3D) -> bool:
	if unit == null or not is_instance_valid(unit):
		return false
	if state == GameConstants.FlagState.CARRIED:
		return false
	if not ("team" in unit) or int(unit.get("team")) == team:
		return false
	if not _is_unit_alive(unit):
		return false
	if unit.has_method("get_carried_flag") and unit.get_carried_flag() != null:
		return false

	carrier = unit
	state = GameConstants.FlagState.CARRIED
	return_timer = 0.0
	_set_drop_ring_visible(false)

	if unit.has_method("set_carried_flag"):
		unit.set_carried_flag(self)

	if trigger_area != null:
		trigger_area.set_deferred("monitoring", false)

	var mount_point: Node3D = unit.get_flag_mount_point() if unit.has_method("get_flag_mount_point") else unit
	call_deferred("_attach_to_mount", mount_point)
	if not Engine.is_in_physics_frame():
		_attach_to_mount(mount_point)

	state_changed.emit(team, state, carrier, return_timer)
	return true


func drop(world_pos: Vector3) -> void:
	var prev_carrier := carrier
	if prev_carrier != null and is_instance_valid(prev_carrier) and prev_carrier.has_method("set_carried_flag"):
		if prev_carrier.get_carried_flag() == self:
			prev_carrier.set_carried_flag(null)

	carrier = null
	state = GameConstants.FlagState.DROPPED
	return_timer = GameConstants.FLAG_AUTO_RETURN_SEC
	_pickup_grace_timer = 0.25

	var clamped := GameConstants.clamp_to_playable_field(
		Vector3(world_pos.x, 0.0, world_pos.z),
		GameConstants.FIELD_HALF_X - GameConstants.FLAG_DROP_CLAMP_X,
		GameConstants.FIELD_HALF_Z - GameConstants.FLAG_DROP_CLAMP_Z
	)
	clamped.y = 0.0

	_detach_to_home(clamped)
	_set_drop_ring_visible(true)
	if trigger_area != null:
		trigger_area.set_deferred("monitoring", true)

	state_changed.emit(team, state, null, return_timer)


func return_to_base(_reason: String = "returned", silent: bool = false) -> void:
	var prev_carrier := carrier
	if prev_carrier != null and is_instance_valid(prev_carrier) and prev_carrier.has_method("set_carried_flag"):
		if prev_carrier.get_carried_flag() == self:
			prev_carrier.set_carried_flag(null)

	carrier = null
	state = GameConstants.FlagState.AT_BASE
	return_timer = 0.0
	_pickup_grace_timer = 0.0

	var target_pos := Vector3(base_position.x, GameConstants.BASE_PEDESTAL_HEIGHT, base_position.z)
	_detach_to_home(target_pos)
	_set_drop_ring_visible(false)
	if trigger_area != null:
		trigger_area.set_deferred("monitoring", true)

	if not silent:
		state_changed.emit(team, state, null, 0.0)


func _attach_to_mount(mount_point: Node3D) -> void:
	if state != GameConstants.FlagState.CARRIED:
		return
	if mount_point == null or not is_instance_valid(mount_point):
		return
	if get_parent() != mount_point:
		if get_parent() != null:
			reparent(mount_point, false)
		else:
			mount_point.add_child(self)
	position = Vector3.ZERO
	rotation = Vector3.ZERO
	scale = Vector3.ONE * CARRIED_SCALE


func _detach_to_home(target_world_pos: Vector3) -> void:
	if _home_parent != null and is_instance_valid(_home_parent) and get_parent() != _home_parent:
		call_deferred("_finish_detach_to_home", target_world_pos)
		if not Engine.is_in_physics_frame():
			_finish_detach_to_home(target_world_pos)
		return
	scale = Vector3.ONE
	rotation = Vector3.ZERO
	global_position = target_world_pos


func _finish_detach_to_home(target_world_pos: Vector3) -> void:
	if state == GameConstants.FlagState.CARRIED:
		return
	if _home_parent != null and is_instance_valid(_home_parent) and get_parent() != _home_parent:
		reparent(_home_parent, false)
	scale = Vector3.ONE
	rotation = Vector3.ZERO
	global_position = target_world_pos


func _on_body_entered(body: Node3D) -> void:
	if _pickup_grace_timer > 0.0:
		return
	_handle_unit_touch(body)


func _handle_unit_touch(unit: Node3D) -> void:
	if state == GameConstants.FlagState.CARRIED:
		return
	if unit == null or not is_instance_valid(unit) or not ("team" in unit):
		return
	if not _is_unit_alive(unit):
		return

	var unit_team := int(unit.get("team"))
	if unit_team == team:
		if state == GameConstants.FlagState.DROPPED:
			return_to_base("friendly_touch")
	else:
		pickup(unit)


func _is_unit_alive(unit: Node3D) -> bool:
	if "is_alive" in unit:
		return bool(unit.get("is_alive"))
	return true


# ---------------------------------------------------------------------------
# Visuals & Trigger Construction
# ---------------------------------------------------------------------------

func _build_flag_visuals() -> void:
	_visual_root = Node3D.new()
	_visual_root.name = "VisualRoot"
	add_child(_visual_root)

	var suffix := "azure" if team == GameConstants.Team.AZURE else "crimson"

	# Pole
	var pole_path := "res://assets/models/flag_pole.glb"
	var pole_loaded := false
	if ResourceLoader.exists(pole_path):
		var packed := load(pole_path) as PackedScene
		if packed != null:
			var pole := packed.instantiate() as Node3D
			if pole != null:
				pole.name = "FlagPole"
				_set_visual_layer_recursive(pole, GameConstants.VIS_LAYER_ACTORS_VFX)
				_visual_root.add_child(pole)
				pole_loaded = true
	if not pole_loaded:
		var pole_fb := MeshInstance3D.new()
		pole_fb.name = "FlagPoleFallback"
		var cm := CylinderMesh.new()
		cm.top_radius = 0.045
		cm.bottom_radius = 0.055
		cm.height = 4.4
		pole_fb.mesh = cm
		pole_fb.position = Vector3(0.0, 2.2, 0.0)
		pole_fb.layers = GameConstants.VIS_LAYER_ACTORS_VFX
		var pm := StandardMaterial3D.new()
		pm.albedo_color = Color("#DCE3EC")
		pm.metallic = 0.78
		pm.roughness = 0.28
		pole_fb.material_override = pm
		_visual_root.add_child(pole_fb)

	# Cloth with animated wave shader
	var cloth_mat := _make_flag_cloth_material(suffix)
	var cloth_path := "res://assets/models/flag_cloth_%s.glb" % suffix
	var cloth_loaded := false
	if ResourceLoader.exists(cloth_path):
		var packed := load(cloth_path) as PackedScene
		if packed != null:
			var cloth := packed.instantiate() as Node3D
			if cloth != null:
				cloth.name = "FlagCloth"
				cloth.position = FLAG_CLOTH_OFFSET
				_set_visual_layer_recursive(cloth, GameConstants.VIS_LAYER_ACTORS_VFX)
				_apply_material_recursive(cloth, cloth_mat)
				_visual_root.add_child(cloth)
				cloth_loaded = true
	if not cloth_loaded:
		var cloth_fb := MeshInstance3D.new()
		cloth_fb.name = "FlagClothFallback"
		var pm := PlaneMesh.new()
		pm.size = Vector2(2.1, 1.15)
		pm.subdivide_width = 16
		pm.subdivide_depth = 8
		pm.orientation = PlaneMesh.FACE_Z
		cloth_fb.mesh = pm
		cloth_fb.position = FLAG_CLOTH_OFFSET + Vector3(1.05, 0.575, 0.0)
		cloth_fb.layers = GameConstants.VIS_LAYER_ACTORS_VFX
		cloth_fb.material_override = cloth_mat
		_visual_root.add_child(cloth_fb)


func _make_flag_cloth_material(suffix: String) -> Material:
	if ResourceLoader.exists(SHADER_FLAG_WAVE):
		var sh := load(SHADER_FLAG_WAVE) as Shader
		if sh != null:
			var sm := ShaderMaterial.new()
			sm.shader = sh
			sm.set_shader_parameter("flag_color", GameConstants.get_team_color(team))
			sm.set_shader_parameter("accent_color", GameConstants.get_team_accent_color(team))
			sm.set_shader_parameter("wind_speed", 4.2)
			sm.set_shader_parameter("wave_amplitude", 0.22)
			var emblem_path := "res://assets/textures/flag_emblem_%s.png" % suffix
			if ResourceLoader.exists(emblem_path):
				var tex := load(emblem_path) as Texture2D
				if tex != null:
					sm.set_shader_parameter("emblem_texture", tex)
					sm.set_shader_parameter("use_emblem", true)
			return sm

	var fb := StandardMaterial3D.new()
	fb.albedo_color = GameConstants.get_team_color(team)
	fb.cull_mode = BaseMaterial3D.CULL_DISABLED
	fb.roughness = 0.7
	return fb


func _build_drop_ring() -> void:
	drop_ring = MeshInstance3D.new()
	drop_ring.name = "DropRing"
	var plane := PlaneMesh.new()
	plane.size = Vector2(3.0, 3.0)
	drop_ring.mesh = plane
	drop_ring.position = Vector3(0.0, 0.05, 0.0)
	drop_ring.layers = GameConstants.VIS_LAYER_ACTORS_VFX
	drop_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	drop_ring.visible = false

	if ResourceLoader.exists(SHADER_ENERGY_RING):
		var sh := load(SHADER_ENERGY_RING) as Shader
		if sh != null:
			var sm := ShaderMaterial.new()
			sm.shader = sh
			sm.set_shader_parameter("ring_color", GameConstants.COLOR_NEUTRAL_YELLOW)
			sm.set_shader_parameter("emission_strength", 2.8)
			sm.set_shader_parameter("pulse_speed", 5.0)
			sm.set_shader_parameter("show_chevron", false)
			drop_ring.material_override = sm
			add_child(drop_ring)
			return

	var fb := StandardMaterial3D.new()
	fb.albedo_color = GameConstants.COLOR_NEUTRAL_YELLOW
	fb.emission_enabled = true
	fb.emission = GameConstants.COLOR_NEUTRAL_YELLOW
	fb.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	drop_ring.material_override = fb
	add_child(drop_ring)


func _set_drop_ring_visible(vis: bool) -> void:
	if drop_ring != null:
		drop_ring.visible = vis


func _build_trigger_area() -> void:
	trigger_area = Area3D.new()
	trigger_area.name = "FlagTrigger"
	trigger_area.collision_layer = GameConstants.LAYER_FLAG_TRIGGER
	trigger_area.collision_mask = GameConstants.MASK_BOTH_TEAMS
	trigger_area.monitoring = true
	trigger_area.monitorable = true

	var col := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = 1.45
	cyl.height = 3.2
	col.shape = cyl
	col.position = Vector3(0.0, 1.5, 0.0)
	trigger_area.add_child(col)

	trigger_area.body_entered.connect(_on_body_entered)
	add_child(trigger_area)


func _set_visual_layer_recursive(node: Node, layer_mask: int) -> void:
	if node is VisualInstance3D:
		(node as VisualInstance3D).layers = layer_mask
	for child in node.get_children():
		_set_visual_layer_recursive(child, layer_mask)


func _apply_material_recursive(node: Node, mat: Material) -> void:
	if node is MeshInstance3D:
		(node as MeshInstance3D).material_override = mat
	for child in node.get_children():
		_apply_material_recursive(child, mat)
