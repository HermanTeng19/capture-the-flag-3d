class_name MinimapView
extends Control
## Real-time tactical minimap rendered cleanly via CanvasItem._draw().
## Displays turf markings, bunker footprints, base circles, live flags,
## teammates, enemies, and human player directional aim chevron.

var _bunkers: Array = []
var _combatants: Array = []
var _flags: Array = []
var _pickups: Array = []
var _pulse_time: float = 0.0

const PAD := 6.0


func _ready() -> void:
	custom_minimum_size = Vector2(236, 138)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(delta: float) -> void:
	_pulse_time += delta
	queue_redraw()


func set_bunkers(footprints: Array) -> void:
	_bunkers = footprints.duplicate(true)
	queue_redraw()


func update_snapshot(snapshot: Dictionary) -> void:
	if snapshot.has("combatants") and snapshot["combatants"] is Array:
		_combatants = snapshot["combatants"]
	else:
		_combatants = []
	if snapshot.has("flags") and snapshot["flags"] is Array:
		_flags = snapshot["flags"]
	else:
		_flags = []
	if snapshot.has("pickups") and snapshot["pickups"] is Array:
		_pickups = snapshot["pickups"]
	else:
		_pickups = []
	queue_redraw()


func _world_to_map(world_xz: Vector2, map_rect: Rect2) -> Vector2:
	var u := (world_xz.x + GameConstants.FIELD_HALF_X) / GameConstants.FIELD_WIDTH
	var v := (world_xz.y + GameConstants.FIELD_HALF_Z) / GameConstants.FIELD_DEPTH
	return Vector2(
		map_rect.position.x + clampf(u, 0.0, 1.0) * map_rect.size.x,
		map_rect.position.y + clampf(v, 0.0, 1.0) * map_rect.size.y
	)


func _extract_xz(value: Variant) -> Vector2:
	if value is Vector2:
		return value
	if value is Vector3:
		return Vector2((value as Vector3).x, (value as Vector3).z)
	return Vector2.ZERO


func _draw() -> void:
	var map_rect := Rect2(Vector2(PAD, PAD), size - Vector2(PAD * 2.0, PAD * 2.0))
	if map_rect.size.x <= 4.0 or map_rect.size.y <= 4.0:
		return

	var scale_x := map_rect.size.x / GameConstants.FIELD_WIDTH
	var scale_z := map_rect.size.y / GameConstants.FIELD_DEPTH
	var avg_scale := (scale_x + scale_z) * 0.5

	# Turf background with subtle alternating mowed stripes
	var stripe_count := 14
	var stripe_w := map_rect.size.x / float(stripe_count)
	for i in stripe_count:
		var col := Color(0.145, 0.365, 0.195, 0.96) if i % 2 == 0 else Color(0.118, 0.310, 0.162, 0.96)
		var r := Rect2(map_rect.position.x + float(i) * stripe_w, map_rect.position.y, stripe_w + 0.5, map_rect.size.y)
		draw_rect(r, col, true)

	# Base territory zone circles
	var azure_base := _world_to_map(Vector2(-GameConstants.BASE_X, 0.0), map_rect)
	var crimson_base := _world_to_map(Vector2(GameConstants.BASE_X, 0.0), map_rect)
	var zone_r := 4.65 * avg_scale
	draw_circle(azure_base, zone_r, Color(0.08, 0.49, 0.98, 0.24))
	draw_arc(azure_base, zone_r, 0.0, TAU, 24, Color(0.13, 0.83, 0.93, 0.80), 1.4, true)
	draw_circle(crimson_base, zone_r, Color(0.96, 0.25, 0.18, 0.24))
	draw_arc(crimson_base, zone_r, 0.0, TAU, 24, Color(1.0, 0.48, 0.10, 0.80), 1.4, true)

	# White sports field markings (outer border, midfield line, center circle)
	var line_col := Color(0.94, 0.97, 0.94, 0.62)
	draw_rect(map_rect.grow(-1.5), line_col, false, 1.3)
	var mid_x := map_rect.position.x + map_rect.size.x * 0.5
	draw_line(
		Vector2(mid_x, map_rect.position.y + 1.5),
		Vector2(mid_x, map_rect.end.y - 1.5),
		line_col,
		1.2,
		true
	)
	draw_arc(map_rect.get_center(), 4.2 * avg_scale, 0.0, TAU, 28, line_col, 1.2, true)

	# Bunker footprints
	for raw_fp in _bunkers:
		if not (raw_fp is Dictionary):
			continue
		var fp: Dictionary = raw_fp
		var pos_xz := _extract_xz(fp.get("pos", Vector2.ZERO))
		var map_pos := _world_to_map(pos_xz, map_rect)
		var fsize: Vector2 = fp.get("size", Vector2(2.0, 2.0))
		var shape: String = str(fp.get("shape", "rect")).to_lower()
		var color: Color = fp.get("color", GameConstants.COLOR_NEUTRAL_YELLOW)
		var rot: float = float(fp.get("rot", 0.0))

		if shape == "circle" or shape == "cylinder" or shape == "can":
			var rad := maxf(2.2, (fsize.x * 0.5) * avg_scale)
			draw_circle(map_pos, rad, color.darkened(0.08))
			draw_arc(map_pos, rad, 0.0, TAU, 16, Color(1, 1, 1, 0.45), 1.0, true)
		else:
			var w := maxf(3.0, fsize.x * scale_x)
			var h := maxf(3.0, fsize.y * scale_z)
			draw_set_transform(map_pos, -rot, Vector2.ONE)
			var rr := Rect2(-w * 0.5, -h * 0.5, w, h)
			draw_rect(rr, color.darkened(0.06), true)
			draw_rect(rr, Color(1, 1, 1, 0.42), false, 0.9)
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# Active pickups (Health Bottles & Super Star)
	for raw_p in _pickups:
		if not (raw_p is Dictionary):
			continue
		_draw_pickup_icon(raw_p, map_rect)

	# Combatant markers (draw non-human first so human player is always crisp on top)
	var human_entry: Dictionary = {}
	for raw_c in _combatants:
		if not (raw_c is Dictionary):
			continue
		var c: Dictionary = raw_c
		if not bool(c.get("alive", c.get("is_alive", true))):
			continue
		if bool(c.get("is_human", false)):
			human_entry = c
			continue
		_draw_combatant_dot(c, map_rect)

	if not human_entry.is_empty():
		_draw_human_marker(human_entry, map_rect)

	# Live flag icons
	for raw_f in _flags:
		if not (raw_f is Dictionary):
			continue
		_draw_flag_icon(raw_f, map_rect)


func _draw_combatant_dot(c: Dictionary, map_rect: Rect2) -> void:
	var pos_xz := _extract_xz(c.get("pos", c.get("position", Vector2.ZERO)))
	var map_pos := _world_to_map(pos_xz, map_rect)
	var team: int = int(c.get("team", GameConstants.Team.AZURE))
	var fill := GameConstants.COLOR_AZURE_PRIMARY if team == GameConstants.Team.AZURE else GameConstants.COLOR_CRIMSON_PRIMARY
	var outline := Color(0.95, 0.98, 1.0, 0.85) if team == GameConstants.Team.AZURE else Color(0.18, 0.05, 0.05, 0.90)
	draw_circle(map_pos, 4.4, outline)
	draw_circle(map_pos, 3.3, fill)
	if bool(c.get("carrying_flag", c.get("has_flag", false))):
		var pulse := 0.65 + 0.35 * sin(_pulse_time * 9.0)
		draw_arc(map_pos, 6.2 + pulse * 1.4, 0.0, TAU, 16, Color(1.0, 0.92, 0.25, pulse), 1.4, true)


func _draw_human_marker(c: Dictionary, map_rect: Rect2) -> void:
	var pos_xz := _extract_xz(c.get("pos", c.get("position", Vector2.ZERO)))
	var map_pos := _world_to_map(pos_xz, map_rect)

	var aim_vec := Vector2(1.0, 0.0)
	if c.has("aim_dir"):
		var raw_aim := _extract_xz(c["aim_dir"])
		if raw_aim.length_squared() > 0.0001:
			aim_vec = raw_aim.normalized()
	elif c.has("facing"):
		var raw_f := _extract_xz(c["facing"])
		if raw_f.length_squared() > 0.0001:
			aim_vec = raw_f.normalized()
	elif c.has("aim_yaw"):
		var yaw := float(c["aim_yaw"])
		aim_vec = Vector2(-sin(yaw), -cos(yaw)).normalized()

	var perp := Vector2(-aim_vec.y, aim_vec.x)
	var arrow := PackedVector2Array([
		map_pos + aim_vec * 9.2,
		map_pos + aim_vec * 2.2 + perp * 4.4,
		map_pos + aim_vec * 3.8,
		map_pos + aim_vec * 2.2 - perp * 4.4,
	])
	draw_colored_polygon(arrow, Color(0.13, 0.89, 1.0, 0.95))

	# Bright white-cyan human core dot
	draw_circle(map_pos, 5.2, Color(0.05, 0.92, 1.0, 0.95))
	draw_circle(map_pos, 3.6, Color(1.0, 1.0, 1.0, 1.0))

	if bool(c.get("carrying_flag", c.get("has_flag", false))):
		var pulse := 0.65 + 0.35 * sin(_pulse_time * 9.0)
		draw_arc(map_pos, 7.6 + pulse * 1.4, 0.0, TAU, 18, Color(1.0, 0.92, 0.25, pulse), 1.6, true)


func _draw_flag_icon(f: Dictionary, map_rect: Rect2) -> void:
	var pos_xz := _extract_xz(f.get("pos", f.get("position", Vector2.ZERO)))
	var map_pos := _world_to_map(pos_xz, map_rect)
	var team: int = int(f.get("team", GameConstants.Team.AZURE))
	var state: int = int(f.get("state", GameConstants.FlagState.AT_BASE))
	var flag_col := GameConstants.COLOR_AZURE_ACCENT if team == GameConstants.Team.AZURE else GameConstants.COLOR_CRIMSON_ACCENT

	# Subtle pulsing ring when flag is away from base
	if state != GameConstants.FlagState.AT_BASE:
		var pulse := 0.5 + 0.5 * sin(_pulse_time * 8.0)
		var ring_col := Color(1.0, 0.90, 0.20, 0.45 + 0.50 * pulse) if state == GameConstants.FlagState.DROPPED else Color(flag_col.r, flag_col.g, flag_col.b, 0.45 + 0.45 * pulse)
		draw_arc(map_pos, 5.8 + pulse * 3.0, 0.0, TAU, 16, ring_col, 1.5, true)

	# Small crisp flagpole + pennant triangle
	var pole_bottom := map_pos + Vector2(0.0, 3.2)
	var pole_top := map_pos + Vector2(0.0, -5.8)
	draw_line(pole_bottom, pole_top, Color(0.98, 0.99, 1.0, 0.98), 1.7, true)
	var pennant := PackedVector2Array([
		pole_top,
		pole_top + Vector2(6.8, 2.3),
		pole_top + Vector2(0.0, 4.8),
	])
	draw_colored_polygon(pennant, flag_col)
	draw_polyline(PackedVector2Array([pennant[0], pennant[1], pennant[2], pennant[0]]), Color(1, 1, 1, 0.9), 0.9, true)


func _draw_pickup_icon(p: Dictionary, map_rect: Rect2) -> void:
	var pos_xz := _extract_xz(p.get("pos", p.get("position", Vector2.ZERO)))
	var map_pos := _world_to_map(pos_xz, map_rect)
	var ptype := str(p.get("type", "health")).to_lower()
	var expiring := bool(p.get("expiring", false))

	if ptype == "star":
		var pulse := 0.5 + 0.5 * sin(_pulse_time * 8.5)
		var halo_r := 7.0 + pulse * 3.0
		draw_arc(map_pos, halo_r, 0.0, TAU, 18, Color(1.0, 0.88, 0.25, 0.45 + 0.45 * pulse), 1.6, true)
		var star_pts := PackedVector2Array()
		var outer_r := 5.8 + pulse * 0.9
		var inner_r := outer_r * 0.46
		for i in 10:
			var ang := -PI * 0.5 + float(i) * (PI / 5.0)
			var r := outer_r if i % 2 == 0 else inner_r
			star_pts.append(map_pos + Vector2(cos(ang), sin(ang)) * r)
		draw_colored_polygon(star_pts, Color("#FFD41F"))
		var outline := star_pts.duplicate()
		outline.append(star_pts[0])
		draw_polyline(outline, Color(1.0, 1.0, 0.92, 0.95), 0.9, true)
	else:
		# Blink rapidly when Health Bottle is expiring soon
		var alpha := 1.0
		if expiring:
			alpha = 0.28 + 0.72 * (0.5 + 0.5 * sin(_pulse_time * 18.0))
		draw_circle(map_pos, 5.4, Color(0.43, 0.91, 0.72, alpha * 0.92))
		draw_circle(map_pos, 4.3, Color(0.06, 0.73, 0.51, alpha))
		# Crisp white medical cross (+)
		var cross_col := Color(1.0, 1.0, 1.0, alpha)
		draw_line(map_pos + Vector2(-2.6, 0.0), map_pos + Vector2(2.6, 0.0), cross_col, 1.6, false)
		draw_line(map_pos + Vector2(0.0, -2.6), map_pos + Vector2(0.0, 2.6), cross_col, 1.6, false)
