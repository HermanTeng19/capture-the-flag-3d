class_name PickupItem
extends Node3D
## World pickup actor supporting:
## - HEALTH_BOTTLE: timed emerald med-bottle (+50 HP, rapid blink in last 3s, expires after 12s)
## - SUPER_STAR: rare golden Mario-style star granting 7.0s rainbow invincibility shield

signal collected(pickup: PickupItem, collector: Node3D)
signal expired(pickup: PickupItem)

enum PickupType { HEALTH_BOTTLE = 0, SUPER_STAR = 1 }

const MODEL_HEALTH := "res://assets/models/pickup_health_bottle.glb"
const MODEL_STAR := "res://assets/models/pickup_super_star.glb"
const SHADER_ENERGY_RING := "res://shaders/energy_ring.gdshader"

@export var pickup_type: int = PickupType.HEALTH_BOTTLE

var lifetime_remaining: float = GameConstants.HEALTH_BOTTLE_LIFETIME_SEC
var spawn_slot: int = -1
var spawn_index: int = -1
var projectile_pool: Node = null

var _visual_root: Node3D
var _ring_mesh: MeshInstance3D
var _trigger_area: Area3D
var _bob_phase: float = 0.0
var _consumed: bool = false
var _initialized: bool = false
var _base_visual_y: float = 0.35


func _ready() -> void:
	if not _initialized:
		setup(pickup_type, spawn_slot, spawn_index, projectile_pool)


func setup(p_type: int, p_slot: int = -1, p_spawn_index: int = -1, p_projectile_pool: Node = null) -> void:
	var type_changed := _initialized and pickup_type != p_type
	pickup_type = p_type
	spawn_slot = p_slot
	spawn_index = p_spawn_index
	projectile_pool = p_projectile_pool
	_consumed = false
	_bob_phase = randf() * TAU

	if pickup_type == PickupType.HEALTH_BOTTLE:
		lifetime_remaining = GameConstants.HEALTH_BOTTLE_LIFETIME_SEC
		_base_visual_y = 0.32
	else:
		lifetime_remaining = 9999.0
		_base_visual_y = 0.52

	if _initialized:
		if type_changed:
			_rebuild_pickup_nodes()
		return
	_initialized = true
	_build_visuals()
	_build_energy_ring()
	_build_trigger_area()


func _rebuild_pickup_nodes() -> void:
	if _visual_root != null and is_instance_valid(_visual_root):
		_visual_root.queue_free()
		_visual_root = null
	if _ring_mesh != null and is_instance_valid(_ring_mesh):
		_ring_mesh.queue_free()
		_ring_mesh = null
	if _trigger_area != null and is_instance_valid(_trigger_area):
		_trigger_area.queue_free()
		_trigger_area = null
	_build_visuals()
	_build_energy_ring()
	_build_trigger_area()


func is_consumed() -> bool:
	return _consumed


func is_expiring() -> bool:
	if pickup_type == PickupType.HEALTH_BOTTLE:
		return lifetime_remaining <= GameConstants.HEALTH_BOTTLE_WARN_SEC
	return false


func get_minimap_type() -> String:
	return "health" if pickup_type == PickupType.HEALTH_BOTTLE else "star"


func tick_pickup(delta: float) -> void:
	if _consumed:
		return

	_bob_phase += delta
	if _visual_root != null:
		var rot_speed := 1.9 if pickup_type == PickupType.HEALTH_BOTTLE else 2.8
		var bob_amp := 0.14 if pickup_type == PickupType.HEALTH_BOTTLE else 0.22
		var bob_freq := 2.8 if pickup_type == PickupType.HEALTH_BOTTLE else 3.6
		_visual_root.rotation.y += rot_speed * delta
		_visual_root.position.y = _base_visual_y + sin(_bob_phase * bob_freq) * bob_amp

	if pickup_type == PickupType.HEALTH_BOTTLE:
		lifetime_remaining = maxf(0.0, lifetime_remaining - delta)
		if is_expiring():
			var blink_on := sin(_bob_phase * 22.0) > -0.15
			if _visual_root != null:
				_visual_root.visible = blink_on
			if _ring_mesh != null:
				_ring_mesh.visible = blink_on
		if lifetime_remaining <= 0.0:
			expire_now()
			return

	# Check overlapping bodies every tick so a player standing on spawn picks it up cleanly
	if _trigger_area != null and _trigger_area.monitoring:
		for body in _trigger_area.get_overlapping_bodies():
			if body is Node3D:
				try_collect_by(body as Node3D)
				if _consumed:
					break


func _process(delta: float) -> void:
	tick_pickup(delta)


func expire_now() -> void:
	if _consumed:
		return
	_consumed = true
	if _trigger_area != null:
		_trigger_area.set_deferred("monitoring", false)
	expired.emit(self)


func try_collect_by(unit: Node3D) -> bool:
	if _consumed or unit == null or not is_instance_valid(unit):
		return false
	if not ("team" in unit) or int(unit.get("team")) != GameConstants.Team.AZURE:
		return false
	if "is_alive" in unit and not bool(unit.get("is_alive")):
		return false

	var is_hum := bool(unit.get("is_human")) if "is_human" in unit else false

	if pickup_type == PickupType.HEALTH_BOTTLE:
		var curr_hp := float(unit.get("hp")) if "hp" in unit else 100.0
		var max_h := float(unit.get("max_hp")) if "max_hp" in unit else 100.0
		if is_hum:
			if curr_hp >= max_h - 0.01:
				return false
		else:
			if curr_hp >= max_h * 0.65:
				return false
		if not unit.has_method("heal"):
			return false
		var healed: bool = bool(unit.call("heal", GameConstants.HEALTH_BOTTLE_HEAL))
		if not healed:
			return false
		_consumed = true
		if _trigger_area != null:
			_trigger_area.set_deferred("monitoring", false)
		if AudioManager.has_method("play_heal_pickup"):
			AudioManager.call("play_heal_pickup", global_position)
		_spawn_pickup_burst(Color("#10B981"))
		collected.emit(self, unit)
		return true

	# SUPER_STAR: strictly human player
	if not is_hum:
		return false
	if not unit.has_method("activate_star_shield"):
		return false
	unit.call("activate_star_shield", GameConstants.SUPER_STAR_DURATION_SEC)
	_consumed = true
	if _trigger_area != null:
		_trigger_area.set_deferred("monitoring", false)
	if AudioManager.has_method("play_star_pickup"):
		AudioManager.call("play_star_pickup")
	_spawn_pickup_burst(Color("#FFD41F"))
	collected.emit(self, unit)
	return true


func _on_body_entered(body: Node3D) -> void:
	try_collect_by(body)


func _spawn_pickup_burst(_tint: Color) -> void:
	if projectile_pool != null and projectile_pool.has_method("spawn_paint_burst"):
		projectile_pool.spawn_paint_burst(global_position + Vector3(0.0, 0.7, 0.0), Vector3.UP, GameConstants.Team.AZURE, false)


func _build_visuals() -> void:
	_visual_root = Node3D.new()
	_visual_root.name = "VisualRoot"
	_visual_root.position = Vector3(0.0, _base_visual_y, 0.0)
	add_child(_visual_root)

	var model_path := MODEL_HEALTH if pickup_type == PickupType.HEALTH_BOTTLE else MODEL_STAR
	if ResourceLoader.exists(model_path):
		var packed := load(model_path) as PackedScene
		if packed != null:
			var inst := packed.instantiate() as Node3D
			if inst != null:
				inst.name = "PickupModel"
				inst.scale = Vector3.ONE * (1.28 if pickup_type == PickupType.HEALTH_BOTTLE else 1.25)
				_set_visual_layer_recursive(inst, GameConstants.VIS_LAYER_ACTORS_VFX)
				_visual_root.add_child(inst)
				return

	# Clean procedural fallback
	var mesh_inst := MeshInstance3D.new()
	mesh_inst.layers = GameConstants.VIS_LAYER_ACTORS_VFX
	var mat := StandardMaterial3D.new()
	if pickup_type == PickupType.HEALTH_BOTTLE:
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.24
		cyl.bottom_radius = 0.28
		cyl.height = 0.75
		mesh_inst.mesh = cyl
		mat.albedo_color = Color("#10B981")
		mat.emission_enabled = true
		mat.emission = Color("#34D399")
		mat.emission_energy_multiplier = 1.4
	else:
		var ico := SphereMesh.new()
		ico.radius = 0.45
		mesh_inst.mesh = ico
		mat.albedo_color = Color("#FFD41F")
		mat.emission_enabled = true
		mat.emission = Color("#FFD41F")
		mat.emission_energy_multiplier = 1.8
	mesh_inst.material_override = mat
	_visual_root.add_child(mesh_inst)


func _build_energy_ring() -> void:
	_ring_mesh = MeshInstance3D.new()
	_ring_mesh.name = "PickupGroundRing"
	var plane := PlaneMesh.new()
	var d := 1.95 if pickup_type == PickupType.HEALTH_BOTTLE else 2.65
	plane.size = Vector2(d, d)
	_ring_mesh.mesh = plane
	_ring_mesh.position = Vector3(0.0, 0.04, 0.0)
	_ring_mesh.layers = GameConstants.VIS_LAYER_ACTORS_VFX
	_ring_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var col := Color("#10B981") if pickup_type == PickupType.HEALTH_BOTTLE else Color("#FFD41F")
	var em := 1.25 if pickup_type == PickupType.HEALTH_BOTTLE else 1.65
	var speed := 3.2 if pickup_type == PickupType.HEALTH_BOTTLE else 5.2

	if ResourceLoader.exists(SHADER_ENERGY_RING):
		var sh := load(SHADER_ENERGY_RING) as Shader
		if sh != null:
			var sm := ShaderMaterial.new()
			sm.shader = sh
			sm.set_shader_parameter("ring_color", col)
			sm.set_shader_parameter("emission_strength", em)
			sm.set_shader_parameter("pulse_speed", speed)
			sm.set_shader_parameter("show_chevron", false)
			_ring_mesh.material_override = sm
			add_child(_ring_mesh)
			return

	var fb := StandardMaterial3D.new()
	fb.albedo_color = col
	fb.emission_enabled = true
	fb.emission = col
	fb.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ring_mesh.material_override = fb
	add_child(_ring_mesh)


func _build_trigger_area() -> void:
	_trigger_area = Area3D.new()
	_trigger_area.name = "PickupTrigger"
	_trigger_area.collision_layer = GameConstants.LAYER_FLAG_TRIGGER
	_trigger_area.collision_mask = GameConstants.LAYER_TEAM_AZURE_BODY
	_trigger_area.monitoring = true
	_trigger_area.monitorable = false

	var col := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = 1.25 if pickup_type == PickupType.HEALTH_BOTTLE else 1.45
	cyl.height = 2.6
	col.shape = cyl
	col.position = Vector3(0.0, 1.2, 0.0)
	_trigger_area.add_child(col)

	_trigger_area.body_entered.connect(_on_body_entered)
	add_child(_trigger_area)


func _set_visual_layer_recursive(node: Node, layer_mask: int) -> void:
	if node is VisualInstance3D:
		(node as VisualInstance3D).layers = layer_mask
	for child in node.get_children():
		_set_visual_layer_recursive(child, layer_mask)
