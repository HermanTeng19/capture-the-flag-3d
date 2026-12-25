extends Node
## Shared enums, dimensions, collision layer masks, color palette, and helper contracts
## for Capture the Flag. Registered as Autoload singleton `GameConstants`.

enum Team { AZURE = 0, CRIMSON = 1 }
enum FlagState { AT_BASE = 0, CARRIED = 1, DROPPED = 2 }
enum AIRole { ATTACKER = 0, DEFENDER = 1, SUPPORT = 2 }
enum MatchState { PLAYING = 0, MATCH_OVER = 1 }

# ---------------------------------------------------------------------------
# Arena Dimensions & Coordinate Contract (1 unit = 1 meter, Y-up)
# Azure Base at -X, Crimson Base at +X, North Bleachers at -Z, Near Side at +Z
# ---------------------------------------------------------------------------
const FIELD_WIDTH := 56.0
const FIELD_DEPTH := 32.0
const FIELD_HALF_X := 28.0
const FIELD_HALF_Z := 16.0
const BASE_X := 22.0
const BASE_PEDESTAL_RADIUS := 2.6
const BASE_PEDESTAL_HEIGHT := 0.28
const FLAG_DROP_CLAMP_X := 26.2
const FLAG_DROP_CLAMP_Z := 14.2
const AIM_PLANE_Y := 1.05

# Top-down camera tuning
const CAMERA_PITCH_DEG := -53.0
const CAMERA_FOV_DEG := 40.0
const CAMERA_LOOKAHEAD_MAX := 2.5

# ---------------------------------------------------------------------------
# Match Rules & Combat Constants
# ---------------------------------------------------------------------------
const TEAM_SIZE := 4
const DEFAULT_TEAM_SIZE := 4
const TEAM_SIZE_OPTIONS: PackedInt32Array = [2, 3, 4, 5]
const TEAM_MODE_LABELS: Dictionary = {
	2: "DUEL",
	3: "SKIRMISH",
	4: "CLASSIC",
	5: "CHAOS",
}
const TEAM_MODE_SUBTITLES: Dictionary = {
	2: "Fast 1v1 + 1 Bot · Tight Tactical",
	3: "Balanced 6-Player Action",
	4: "Standard Speedball Arena",
	5: "All-Out 10-Player Paint War",
}
const TEAM_MODE_COLORS: Dictionary = {
	2: Color("#38BDF8"),
	3: Color("#4ADE80"),
	4: Color("#FFD41F"),
	5: Color("#FB7185"),
}
const SCORE_LIMIT := 3
const MATCH_DURATION_SEC := 240.0
const RESPAWN_TIME_SEC := 3.0
const ENEMY_RESPAWN_TIME_SEC := 10.0
const SPAWN_PROTECTION_SEC := 1.5
const FLAG_AUTO_RETURN_SEC := 18.0

# Balance & Reward Pickups
const HEALTH_BOTTLE_HEAL := 50.0
const HEALTH_BOTTLE_COUNT := 2
const HEALTH_BOTTLE_LIFETIME_SEC := 12.0
const HEALTH_BOTTLE_RESPAWN_DELAY_SEC := 1.5
const HEALTH_BOTTLE_WARN_SEC := 3.0
const SUPER_STAR_DURATION_SEC := 7.0
const SUPER_STAR_MAX_PER_MATCH := 2
const SUPER_STAR_SPEED_MULT := 1.15

const MAX_HP := 100.0
const PAINTBALL_DAMAGE := 22.0
const PAINTBALL_SPEED := 38.0
const PAINTBALL_MAX_RANGE := 52.0

const MOVE_SPEED := 8.2
const MOVE_ACCEL := 48.0
const DASH_SPEED := 18.0
const DASH_DURATION := 0.20
const DASH_COOLDOWN := 2.2

const MAX_AMMO := 24
const FIRE_INTERVAL := 0.13
const RELOAD_DURATION := 1.35
const PLAYER_SPREAD_DEG := 2.2
const AI_SPREAD_DEG := 2.8
const AI_LEAD_WEIGHT := 0.65

# ---------------------------------------------------------------------------
# 4-Tier Weapon Progression Catalog
# ---------------------------------------------------------------------------
const WEAPON_UNLOCKS_ENFORCED := true

const WEAPON_ORDER: PackedStringArray = [
	"starter_carbine",
	"rapid_smg",
	"scatter_shotgun",
	"rail_sniper",
]

const WEAPONS: Dictionary = {
	"starter_carbine": {
		"tier": 1,
		"name": "Standard Marker",
		"short_name": "T1 CARBINE",
		"unlock_wins": 0,
		"model_path": "res://assets/models/weapon_t1_carbine.glb",
		"damage": 22.0,
		"pellets": 1,
		"fire_interval": 0.13,
		"projectile_speed": 38.0,
		"max_range": 52.0,
		"spread_deg": 2.0,
		"max_ammo": 24,
		"reload_duration": 1.35,
		"projectile_scale": 1.0,
		"splatter_scale": 1.0,
		"recoil_strength": 1.0,
		"camera_shake": 0.075,
		"move_speed_mult": 1.0,
		"sfx_profile": &"carbine",
		"accent_color": Color("#38BDF8"),
		"stat_summary": "Balanced · 22 DMG · 24 Mag",
	},
	"rapid_smg": {
		"tier": 2,
		"name": "Cyclone SMG",
		"short_name": "T2 CYCLONE",
		"unlock_wins": 1,
		"model_path": "res://assets/models/weapon_t2_smg.glb",
		"damage": 17.0,
		"pellets": 1,
		"fire_interval": 0.072,
		"projectile_speed": 42.0,
		"max_range": 48.0,
		"spread_deg": 3.4,
		"max_ammo": 36,
		"reload_duration": 1.10,
		"projectile_scale": 0.85,
		"splatter_scale": 0.85,
		"recoil_strength": 0.65,
		"camera_shake": 0.048,
		"move_speed_mult": 1.06,
		"sfx_profile": &"smg",
		"accent_color": Color("#22D3EE"),
		"stat_summary": "14/s Rapid · +6% Spd · 36 Mag",
	},
	"scatter_shotgun": {
		"tier": 3,
		"name": "Splash Shotgun",
		"short_name": "T3 SHOTGUN",
		"unlock_wins": 2,
		"model_path": "res://assets/models/weapon_t3_shotgun.glb",
		"damage": 14.0,
		"pellets": 5,
		"fire_interval": 0.38,
		"projectile_speed": 34.0,
		"max_range": 34.0,
		"spread_deg": 15.0,
		"max_ammo": 10,
		"reload_duration": 1.45,
		"projectile_scale": 1.15,
		"splatter_scale": 1.35,
		"recoil_strength": 1.60,
		"camera_shake": 0.155,
		"move_speed_mult": 0.99,
		"sfx_profile": &"shotgun",
		"accent_color": Color("#FACC15"),
		"stat_summary": "5-Shot Fan · 70 Burst · Mega Splats",
	},
	"rail_sniper": {
		"tier": 4,
		"name": "Apex Railgun",
		"short_name": "T4 RAILGUN",
		"unlock_wins": 3,
		"model_path": "res://assets/models/weapon_t4_railgun.glb",
		"damage": 55.0,
		"pellets": 1,
		"fire_interval": 0.38,
		"projectile_speed": 72.0,
		"max_range": 68.0,
		"spread_deg": 0.3,
		"max_ammo": 10,
		"reload_duration": 1.35,
		"projectile_scale": 1.55,
		"splatter_scale": 1.50,
		"recoil_strength": 1.75,
		"camera_shake": 0.175,
		"move_speed_mult": 0.97,
		"sfx_profile": &"railgun",
		"accent_color": Color("#F472B6"),
		"stat_summary": "72m/s Rail · 55 DMG · 2-Shot KO",
	},
}

# ---------------------------------------------------------------------------
# Paint Splatter Decal Pool Constants
# Decal local +Y is aligned with hit_normal; size.y is kept shallow (~0.35m)
# so paint splatters never bleed through the backside of thin bunkers/props.
# ---------------------------------------------------------------------------
const MAX_SPLATTERS := 400
const MAX_SPLATTERS_MOBILE := 160
const SPLATTER_PROJECTION_DEPTH := 0.35
const SPLATTER_MIN_DIAMETER := 0.75
const SPLATTER_MAX_DIAMETER := 1.35
const SPLATTER_VARIANT_COUNT := 6
const SPLATTER_SURFACE_OFFSET := 0.02

# ---------------------------------------------------------------------------
# 3D Physics Collision Layers (matches project.godot [layer_names]/3d_physics)
# ---------------------------------------------------------------------------
const LAYER_WORLD_GROUND := 1 << 0       # Layer 1: WorldGround
const LAYER_COVER_HARD := 1 << 1         # Layer 2: CoverHard
const LAYER_ARENA_BOUNDARY := 1 << 2     # Layer 3: ArenaBoundary
const LAYER_TEAM_AZURE_BODY := 1 << 3    # Layer 4: TeamAzureBody
const LAYER_TEAM_CRIMSON_BODY := 1 << 4  # Layer 5: TeamCrimsonBody
const LAYER_AZURE_PROJECTILE := 1 << 5   # Layer 6: AzureProjectile
const LAYER_CRIMSON_PROJECTILE := 1 << 6 # Layer 7: CrimsonProjectile
const LAYER_FLAG_TRIGGER := 1 << 7       # Layer 8: FlagTrigger
const LAYER_BASE_ZONE_TRIGGER := 1 << 8  # Layer 9: BaseZoneTrigger
const LAYER_AIM_RAYCAST_PLANE := 1 << 9  # Layer 10: AimRaycastPlane

const MASK_BOTH_TEAMS := LAYER_TEAM_AZURE_BODY | LAYER_TEAM_CRIMSON_BODY
const MASK_LOS_BLOCKERS := LAYER_COVER_HARD | LAYER_ARENA_BOUNDARY
const MASK_CHARACTER_COLLISION := (
	LAYER_WORLD_GROUND
	| LAYER_COVER_HARD
	| LAYER_ARENA_BOUNDARY
	| LAYER_TEAM_AZURE_BODY
	| LAYER_TEAM_CRIMSON_BODY
)
const MASK_AZURE_PROJECTILE := (
	LAYER_WORLD_GROUND
	| LAYER_COVER_HARD
	| LAYER_ARENA_BOUNDARY
	| LAYER_TEAM_CRIMSON_BODY
)
const MASK_CRIMSON_PROJECTILE := (
	LAYER_WORLD_GROUND
	| LAYER_COVER_HARD
	| LAYER_ARENA_BOUNDARY
	| LAYER_TEAM_AZURE_BODY
)

# ---------------------------------------------------------------------------
# 3D Visual Render Layers (isolates Decal projection from characters & VFX)
# ---------------------------------------------------------------------------
const VIS_LAYER_ARENA_SURFACES := 1 << 0    # Layer 1: Decal target surfaces
const VIS_LAYER_ACTORS_VFX := 1 << 1        # Layer 2: Players, flags, paintballs, rings
const VIS_LAYER_STADIUM_EXTERIOR := 1 << 2  # Layer 3: Bleachers, floodlights, trees

# ---------------------------------------------------------------------------
# Art Direction Color Palette (Sunlit Competitive Arcade Sports)
# ---------------------------------------------------------------------------
const COLOR_AZURE_PRIMARY := Color("#147EFB")
const COLOR_AZURE_ACCENT := Color("#22D3EE")
const COLOR_AZURE_DARK := Color("#0B2A4A")
const COLOR_AZURE_PAINT := Color("#1AA3FF")
const COLOR_AZURE_PAINT_BRIGHT := Color("#00D4FF")

const COLOR_CRIMSON_PRIMARY := Color("#F43F2E")
const COLOR_CRIMSON_ACCENT := Color("#FF7A1A")
const COLOR_CRIMSON_DARK := Color("#4A1410")
const COLOR_CRIMSON_PAINT := Color("#FF3B2F")
const COLOR_CRIMSON_PAINT_BRIGHT := Color("#FF6B1A")

const COLOR_NEUTRAL_YELLOW := Color("#FFD41F")
const COLOR_STRIPE_WHITE := Color("#F8FAFC")
const COLOR_CHARCOAL := Color("#22272E")

const COLOR_GRASS_LIGHT := Color("#3FA34D")
const COLOR_GRASS_DARK := Color("#318A3E")
const COLOR_LINE_WHITE := Color("#F4F7F2")
const COLOR_WOOD_RAIL := Color("#B88655")
const COLOR_STEEL_GREY := Color("#9AA5B1")
const COLOR_CONCRETE := Color("#D6D3CD")

const SPAWN_Z_OFFSETS: PackedFloat32Array = [-4.5, -1.5, 1.5, 4.5]

var _web_touch_checked: bool = false
var _web_touch_detected: bool = false


func get_opposite_team(team: int) -> int:
	return Team.CRIMSON if team == Team.AZURE else Team.AZURE


func _detect_web_touch() -> bool:
	if not OS.has_feature("web"):
		return false
	if not _web_touch_checked:
		_web_touch_checked = true
		if Engine.has_singleton("JavaScriptBridge"):
			var res: Variant = JavaScriptBridge.eval(
				"(function(){try{return Boolean((navigator.maxTouchPoints && navigator.maxTouchPoints > 0) || ('ontouchstart' in window) || (window.matchMedia && window.matchMedia('(pointer: coarse)').matches));}catch(e){return false;}})()"
			)
			_web_touch_detected = (res is bool and res)
	return _web_touch_detected


func get_web_css_viewport_size() -> Vector2:
	if not OS.has_feature("web") or not Engine.has_singleton("JavaScriptBridge"):
		return Vector2.ZERO
	var res: Variant = JavaScriptBridge.eval(
		"(function(){try{var vv=window.visualViewport;var w=(vv&&vv.width)?vv.width:(window.innerWidth||0);var h=(vv&&vv.height)?vv.height:(window.innerHeight||0);return Math.round(w)+','+Math.round(h);}catch(e){return '0,0';}})()"
	)
	if res is String:
		var parts := (res as String).split(",")
		if parts.size() == 2:
			var w := parts[0].to_float()
			var h := parts[1].to_float()
			if w > 1.0 and h > 1.0:
				return Vector2(w, h)
	return Vector2.ZERO


func get_web_safe_insets_css() -> Vector4:
	if not OS.has_feature("web") or not Engine.has_singleton("JavaScriptBridge"):
		return Vector4.ZERO
	var res: Variant = JavaScriptBridge.eval(
		"(function(){try{return window.__ctfSafeInsets?window.__ctfSafeInsets():'0,0,0,0';}catch(e){return '0,0,0,0';}})()"
	)
	if res is String:
		var parts := (res as String).split(",")
		if parts.size() == 4:
			return Vector4(
				maxf(0.0, parts[0].to_float()),
				maxf(0.0, parts[1].to_float()),
				maxf(0.0, parts[2].to_float()),
				maxf(0.0, parts[3].to_float())
			)
	return Vector4.ZERO


func is_mobile_platform() -> bool:
	return (
		OS.has_feature("mobile")
		or OS.has_feature("android")
		or OS.has_feature("ios")
		or OS.has_feature("web_android")
		or OS.has_feature("web_ios")
		or (OS.has_feature("web") and _detect_web_touch())
	)


func is_touch_device() -> bool:
	if is_mobile_platform() or DisplayServer.is_touchscreen_available() or is_touch_preview_requested():
		return true
	return _detect_web_touch()


func is_touch_preview_requested() -> bool:
	return "--touch-preview" in OS.get_cmdline_user_args()


func get_weapon_config(weapon_id: String) -> Dictionary:
	if WEAPONS.has(weapon_id):
		return WEAPONS[weapon_id]
	return WEAPONS["starter_carbine"]


func get_team_name(team: int) -> String:
	return "AZURE" if team == Team.AZURE else "CRIMSON"


func get_team_color(team: int) -> Color:
	return COLOR_AZURE_PRIMARY if team == Team.AZURE else COLOR_CRIMSON_PRIMARY


func get_team_accent_color(team: int) -> Color:
	return COLOR_AZURE_ACCENT if team == Team.AZURE else COLOR_CRIMSON_ACCENT


func get_team_dark_color(team: int) -> Color:
	return COLOR_AZURE_DARK if team == Team.AZURE else COLOR_CRIMSON_DARK


func get_team_paint_color(team: int, bright: bool = false) -> Color:
	if team == Team.AZURE:
		return COLOR_AZURE_PAINT_BRIGHT if bright else COLOR_AZURE_PAINT
	return COLOR_CRIMSON_PAINT_BRIGHT if bright else COLOR_CRIMSON_PAINT


func get_team_body_layer(team: int) -> int:
	return LAYER_TEAM_AZURE_BODY if team == Team.AZURE else LAYER_TEAM_CRIMSON_BODY


func get_team_projectile_layer(team: int) -> int:
	return LAYER_AZURE_PROJECTILE if team == Team.AZURE else LAYER_CRIMSON_PROJECTILE


func get_team_projectile_mask(team: int) -> int:
	return MASK_AZURE_PROJECTILE if team == Team.AZURE else MASK_CRIMSON_PROJECTILE


func get_base_position(team: int) -> Vector3:
	var x := -BASE_X if team == Team.AZURE else BASE_X
	return Vector3(x, 0.0, 0.0)


func get_spawn_positions(team: int, count: int = TEAM_SIZE) -> Array[Vector3]:
	var x := -25.2 if team == Team.AZURE else 25.2
	var offsets: PackedFloat32Array
	match count:
		2:
			offsets = PackedFloat32Array([-2.2, 2.2])
		3:
			offsets = PackedFloat32Array([-3.6, 0.0, 3.6])
		5:
			offsets = PackedFloat32Array([-5.6, -2.8, 0.0, 2.8, 5.6])
		_:
			offsets = SPAWN_Z_OFFSETS
	var positions: Array[Vector3] = []
	for z_offset in offsets:
		positions.append(clamp_to_playable_field(Vector3(x, 0.0, z_offset), 2.0, 2.0))
	return positions


func get_team_mode_label(team_size: int) -> String:
	return str(TEAM_MODE_LABELS.get(team_size, "CLASSIC"))


func clamp_to_playable_field(pos: Vector3, margin_x: float = 1.8, margin_z: float = 1.8) -> Vector3:
	return Vector3(
		clampf(pos.x, -FIELD_HALF_X + margin_x, FIELD_HALF_X - margin_x),
		pos.y,
		clampf(pos.z, -FIELD_HALF_Z + margin_z, FIELD_HALF_Z - margin_z)
	)


func build_decal_basis_from_normal(hit_normal: Vector3, spin_rad: float = 0.0) -> Basis:
	## Constructs a right-handed orthonormal Basis whose local +Y axis aligns exactly
	## with normalized `hit_normal` (matching Godot Decal projection along -Y/+Y),
	## while avoiding degenerate cross-products on horizontal or inverted surfaces.
	var up := hit_normal.normalized() if hit_normal.length_squared() > 0.0001 else Vector3.UP
	var ref_forward := Vector3.FORWARD if absf(up.dot(Vector3.FORWARD)) < 0.92 else Vector3.RIGHT
	var right := up.cross(ref_forward).normalized()
	var back := right.cross(up).normalized()
	var basis := Basis(right, up, back)
	if absf(spin_rad) > 0.0001:
		basis = basis.rotated(up, spin_rad)
	return basis.orthonormalized()
