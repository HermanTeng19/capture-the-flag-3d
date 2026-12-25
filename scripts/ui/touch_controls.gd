class_name TouchControls
extends Control
## Brawl Stars-style translucent dual virtual joysticks + ergonomic right-thumb arc buttons
## (DASH, RELOAD, AUTO toggle). Supports independent simultaneous multi-touch indices.

const MOVE_DEADZONE := 0.12
const AIM_MANUAL_THRESHOLD := 0.30

var _player_controller: Node = null
var _player_unit: Node = null
var _controls_enabled: bool = true
var _blocked_rects_provider: Callable = Callable()

var _safe_left: float = 0.0
var _safe_top: float = 0.0
var _safe_right: float = 0.0
var _safe_bottom: float = 0.0

# Layout metrics (recomputed on resize / safe margin changes)
var _is_phone: bool = false
var _stick_radius: float = 70.0
var _thumb_radius: float = 28.0
var _move_rest_center: Vector2 = Vector2.ZERO
var _aim_rest_center: Vector2 = Vector2.ZERO
var _dash_center: Vector2 = Vector2.ZERO
var _dash_radius: float = 34.0
var _reload_center: Vector2 = Vector2.ZERO
var _reload_radius: float = 32.0
var _auto_rect: Rect2 = Rect2()

# Live multi-touch state
var _move_touch_idx: int = -1
var _move_origin: Vector2 = Vector2.ZERO
var _move_knob_offset: Vector2 = Vector2.ZERO

var _aim_touch_idx: int = -1
var _aim_origin: Vector2 = Vector2.ZERO
var _aim_knob_offset: Vector2 = Vector2.ZERO
var _aim_is_manual: bool = false

var _dash_touch_idx: int = -1
var _reload_touch_idx: int = -1
var _auto_touch_idx: int = -1

# Live HUD feedback state
var _dash_ready_ratio: float = 1.0
var _ammo: int = GameConstants.MAX_AMMO
var _max_ammo: int = GameConstants.MAX_AMMO
var _is_reloading: bool = false
var _auto_aim_enabled: bool = true
var _pulse_time: float = 0.0

var _connected_signals: Array[Dictionary] = []


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if not resized.is_connected(_recompute_layout):
		resized.connect(_recompute_layout)
	_recompute_layout()


func _process(delta: float) -> void:
	if not visible:
		return
	_pulse_time += delta
	queue_redraw()


func bind_player(player_controller: Node, player_unit: Node) -> void:
	_disconnect_signals()
	_release_all_touches()
	_player_controller = player_controller
	_player_unit = player_unit

	if is_instance_valid(_player_unit):
		_connect_sig(_player_unit, &"ammo_changed", _on_ammo_changed)
		_connect_sig(_player_unit, &"dash_cooldown_changed", _on_dash_cooldown_changed)

	if is_instance_valid(_player_controller):
		_connect_sig(_player_controller, &"control_mode_changed", _on_control_mode_changed)
		if _player_controller.has_method("is_auto_aim_enabled"):
			_auto_aim_enabled = bool(_player_controller.call("is_auto_aim_enabled"))

	_recompute_layout()
	queue_redraw()


func set_safe_margins(left: float, top: float, right: float, bottom: float) -> void:
	_safe_left = maxf(0.0, left)
	_safe_top = maxf(0.0, top)
	_safe_right = maxf(0.0, right)
	_safe_bottom = maxf(0.0, bottom)
	_recompute_layout()
	queue_redraw()


func set_controls_enabled(enabled: bool) -> void:
	_controls_enabled = enabled
	if not enabled:
		_release_all_touches()
	queue_redraw()


func set_blocked_rects_provider(cb: Callable) -> void:
	_blocked_rects_provider = cb


func _recompute_layout() -> void:
	var s := size
	if s.x <= 10.0 or s.y <= 10.0:
		var vp := get_viewport()
		if vp != null:
			s = vp.get_visible_rect().size
	_is_phone = s.x < 1000.0

	if _is_phone:
		_stick_radius = 62.0
		_thumb_radius = 25.0
		_dash_radius = 32.0
		_reload_radius = 30.0
		var auto_w := 90.0
		var auto_h := 34.0
		_move_rest_center = Vector2(_safe_left + _stick_radius + 26.0, s.y - _safe_bottom - _stick_radius - 20.0)
		_aim_rest_center = Vector2(s.x - _safe_right - _stick_radius - 28.0, s.y - _safe_bottom - _stick_radius - 22.0)
		_dash_center = _aim_rest_center + Vector2(-112.0, -14.0)
		_reload_center = _aim_rest_center + Vector2(-88.0, -90.0)
		var auto_center := _aim_rest_center + Vector2(6.0, -114.0)
		_auto_rect = Rect2(auto_center - Vector2(auto_w * 0.5, auto_h * 0.5), Vector2(auto_w, auto_h))
	else:
		_stick_radius = 76.0
		_thumb_radius = 31.0
		_dash_radius = 38.0
		_reload_radius = 34.0
		var auto_w := 106.0
		var auto_h := 38.0
		_move_rest_center = Vector2(_safe_left + _stick_radius + 42.0, s.y - _safe_bottom - _stick_radius - 36.0)
		_aim_rest_center = Vector2(s.x - _safe_right - _stick_radius - 42.0, s.y - _safe_bottom - _stick_radius - 38.0)
		_dash_center = _aim_rest_center + Vector2(-136.0, -18.0)
		_reload_center = _aim_rest_center + Vector2(-106.0, -110.0)
		var auto_center := _aim_rest_center + Vector2(6.0, -138.0)
		_auto_rect = Rect2(auto_center - Vector2(auto_w * 0.5, auto_h * 0.5), Vector2(auto_w, auto_h))

	if _move_touch_idx == -1:
		_move_origin = _move_rest_center
	if _aim_touch_idx == -1:
		_aim_origin = _aim_rest_center


func _input(event: InputEvent) -> void:
	if not visible or not _controls_enabled:
		return

	if event is InputEventScreenTouch:
		var ev := event as InputEventScreenTouch
		var p := ev.position
		if ev.pressed:
			_handle_touch_down(ev.index, p)
		else:
			_handle_touch_up(ev.index)
	elif event is InputEventScreenDrag:
		var drag := event as InputEventScreenDrag
		_handle_touch_drag(drag.index, drag.position)


func _handle_touch_down(idx: int, p: Vector2) -> void:
	# 0. Never steal taps targeting interactive HUD buttons
	if _blocked_rects_provider.is_valid():
		var blocked_rects: Variant = _blocked_rects_provider.call()
		if blocked_rects is Array:
			for raw_r in blocked_rects:
				if raw_r is Rect2 and (raw_r as Rect2).grow(10.0).has_point(p):
					return

	# 1. Right-thumb ergonomic buttons take top priority (independent multi-touch)
	if p.distance_to(_dash_center) <= _dash_radius + 12.0 and _dash_touch_idx == -1:
		_dash_touch_idx = idx
		if is_instance_valid(_player_controller) and _player_controller.has_method("trigger_touch_dash"):
			_player_controller.call("trigger_touch_dash")
		queue_redraw()
		return

	if p.distance_to(_reload_center) <= _reload_radius + 12.0 and _reload_touch_idx == -1:
		_reload_touch_idx = idx
		if is_instance_valid(_player_controller) and _player_controller.has_method("trigger_touch_reload"):
			_player_controller.call("trigger_touch_reload")
		queue_redraw()
		return

	if _auto_rect.grow(8.0).has_point(p) and _auto_touch_idx == -1:
		_auto_touch_idx = idx
		if is_instance_valid(_player_controller) and _player_controller.has_method("toggle_touch_auto_aim"):
			_player_controller.call("toggle_touch_auto_aim")
		queue_redraw()
		return

	var s := size
	if s.x <= 10.0:
		return
	var top_guard := maxf(104.0, _safe_top + 96.0) if _is_phone else maxf(124.0, _safe_top + 112.0)
	var bottom_guard := s.y - _safe_bottom
	if p.y <= top_guard or p.y >= bottom_guard:
		return

	# 2. Left Floating Movement Stick
	if p.x < s.x * 0.48 and _move_touch_idx == -1:
		_move_touch_idx = idx
		_move_origin = Vector2(
			clampf(p.x, _safe_left + _stick_radius * 0.6, s.x * 0.44),
			clampf(p.y, top_guard + _stick_radius * 0.4, bottom_guard - _stick_radius * 0.5)
		)
		_move_knob_offset = Vector2.ZERO
		if is_instance_valid(_player_controller) and _player_controller.has_method("set_touch_move_vector"):
			_player_controller.call("set_touch_move_vector", Vector2.ZERO)
		queue_redraw()
		return

	# 3. Right Aim-Fire Stick (tap/hold = quick-fire auto-aim, drag >= 30% = manual aim+fire)
	if p.x >= s.x * 0.48 and p.y > maxf(110.0, _safe_top + 96.0) and _aim_touch_idx == -1:
		_aim_touch_idx = idx
		if p.distance_to(_aim_rest_center) <= _stick_radius * 1.15:
			_aim_origin = _aim_rest_center
		else:
			_aim_origin = Vector2(
				clampf(p.x, s.x * 0.54, s.x - _safe_right - _stick_radius * 0.6),
				clampf(p.y, top_guard + _stick_radius * 0.6, bottom_guard - _stick_radius * 0.5)
			)
		_update_aim_from_point(p)
		queue_redraw()


func _handle_touch_drag(idx: int, p: Vector2) -> void:
	if idx == _move_touch_idx:
		var raw := (p - _move_origin) / _stick_radius
		var mag := raw.length()
		var clamped := raw / maxf(1.0, mag)
		_move_knob_offset = clamped * _stick_radius
		var out_vec := Vector2.ZERO
		if mag >= MOVE_DEADZONE:
			var remapped := clampf((mag - MOVE_DEADZONE) / (1.0 - MOVE_DEADZONE), 0.0, 1.0)
			out_vec = raw.normalized() * remapped
		if is_instance_valid(_player_controller) and _player_controller.has_method("set_touch_move_vector"):
			_player_controller.call("set_touch_move_vector", out_vec)
		queue_redraw()
	elif idx == _aim_touch_idx:
		_update_aim_from_point(p)
		queue_redraw()


func _update_aim_from_point(p: Vector2) -> void:
	var raw := (p - _aim_origin) / _stick_radius
	var mag := raw.length()
	var clamped := raw / maxf(1.0, mag)
	_aim_knob_offset = clamped * _stick_radius
	if mag >= AIM_MANUAL_THRESHOLD:
		_aim_is_manual = true
		if is_instance_valid(_player_controller):
			if _player_controller.has_method("set_touch_quick_fire"):
				_player_controller.call("set_touch_quick_fire", false)
			if _player_controller.has_method("set_touch_aim_vector"):
				_player_controller.call("set_touch_aim_vector", raw.normalized(), true)
	else:
		_aim_is_manual = false
		if is_instance_valid(_player_controller):
			if _player_controller.has_method("set_touch_aim_vector"):
				_player_controller.call("set_touch_aim_vector", Vector2.ZERO, false)
			if _player_controller.has_method("set_touch_quick_fire"):
				_player_controller.call("set_touch_quick_fire", true)


func _handle_touch_up(idx: int) -> void:
	if idx == _move_touch_idx:
		_move_touch_idx = -1
		_move_origin = _move_rest_center
		_move_knob_offset = Vector2.ZERO
		if is_instance_valid(_player_controller) and _player_controller.has_method("set_touch_move_vector"):
			_player_controller.call("set_touch_move_vector", Vector2.ZERO)
		queue_redraw()
	elif idx == _aim_touch_idx:
		_aim_touch_idx = -1
		_aim_origin = _aim_rest_center
		_aim_knob_offset = Vector2.ZERO
		_aim_is_manual = false
		if is_instance_valid(_player_controller):
			if _player_controller.has_method("set_touch_aim_vector"):
				_player_controller.call("set_touch_aim_vector", Vector2.ZERO, false)
			if _player_controller.has_method("set_touch_quick_fire"):
				_player_controller.call("set_touch_quick_fire", false)
		queue_redraw()
	elif idx == _dash_touch_idx:
		_dash_touch_idx = -1
		queue_redraw()
	elif idx == _reload_touch_idx:
		_reload_touch_idx = -1
		queue_redraw()
	elif idx == _auto_touch_idx:
		_auto_touch_idx = -1
		queue_redraw()


func _release_all_touches() -> void:
	if _move_touch_idx != -1:
		_handle_touch_up(_move_touch_idx)
	if _aim_touch_idx != -1:
		_handle_touch_up(_aim_touch_idx)
	_dash_touch_idx = -1
	_reload_touch_idx = -1
	_auto_touch_idx = -1


func _on_ammo_changed(ammo: int, max_ammo: int, is_reloading: bool) -> void:
	_ammo = ammo
	_max_ammo = max_ammo
	_is_reloading = is_reloading


func _on_dash_cooldown_changed(ready_ratio: float) -> void:
	_dash_ready_ratio = clampf(ready_ratio, 0.0, 1.0)


func _on_control_mode_changed(_is_keyboard: bool, auto_aim_enabled: bool) -> void:
	_auto_aim_enabled = auto_aim_enabled


func _draw() -> void:
	var font := ThemeDB.fallback_font
	var move_active := _move_touch_idx != -1
	var aim_active := _aim_touch_idx != -1

	# 1. Left Floating Movement Joystick
	var move_alpha := 0.85 if move_active else 0.42
	_draw_joystick(
		_move_origin,
		_move_origin + _move_knob_offset,
		_stick_radius,
		_thumb_radius,
		Color(0.13, 0.83, 0.93, move_alpha),
		Color(0.05, 0.09, 0.14, 0.40 if move_active else 0.24),
		false,
		move_active,
		font,
		"MOVE"
	)

	# 2. Right Aim-Fire Joystick (Crimson/Amber arcade ring)
	var aim_accent := Color(1.0, 0.46, 0.24, 0.92 if aim_active else 0.50)
	if aim_active and _aim_is_manual:
		aim_accent = Color(1.0, 0.30, 0.22, 0.95)
	_draw_joystick(
		_aim_origin,
		_aim_origin + _aim_knob_offset,
		_stick_radius,
		_thumb_radius,
		aim_accent,
		Color(0.14, 0.05, 0.05, 0.44 if aim_active else 0.26),
		true,
		aim_active,
		font,
		"AIM / FIRE" if not aim_active else ("MANUAL" if _aim_is_manual else "AUTO-FIRE")
	)

	# 3. DASH Circular Button w/ live cooldown sweep
	var dash_ready := _dash_ready_ratio >= 0.99
	var dash_pressed := _dash_touch_idx != -1
	var dash_col := Color("#22D3EE") if dash_ready else Color("#0284C7")
	draw_circle(_dash_center, _dash_radius, Color(0.04, 0.09, 0.14, 0.82 if dash_pressed else 0.68))
	if dash_ready:
		var pulse := 0.72 + 0.28 * sin(_pulse_time * 5.0)
		draw_arc(_dash_center, _dash_radius, 0.0, TAU, 32, Color(dash_col.r, dash_col.g, dash_col.b, pulse), 3.0, true)
	else:
		draw_arc(_dash_center, _dash_radius, 0.0, TAU, 32, Color(1, 1, 1, 0.16), 2.4, true)
		var sweep := TAU * _dash_ready_ratio
		draw_arc(_dash_center, _dash_radius, -PI * 0.5, -PI * 0.5 + sweep, 28, dash_col, 3.6, true)
	_draw_centered_text(font, _dash_center + Vector2(0, 4), "DASH" if dash_ready else "%d%%" % int(round(_dash_ready_ratio * 100.0)), 11 if _is_phone else 13, Color(0.92, 0.98, 1.0, 0.96 if dash_ready else 0.70))

	# 4. RELOAD Circular Button w/ live ammo counter
	var reload_pressed := _reload_touch_idx != -1
	var reload_col := Color("#FFD41F") if _is_reloading else (Color("#FF7A1A") if _ammo <= 5 else Color("#F59E0B"))
	draw_circle(_reload_center, _reload_radius, Color(0.11, 0.08, 0.03, 0.84 if reload_pressed else 0.68))
	draw_arc(_reload_center, _reload_radius, 0.0, TAU, 28, Color(reload_col.r, reload_col.g, reload_col.b, 0.85 if not _is_reloading else 0.45), 2.6, true)
	if _is_reloading:
		var spin := _pulse_time * 6.5
		draw_arc(_reload_center, _reload_radius - 1.5, spin, spin + PI * 1.15, 20, Color("#FFD41F"), 3.2, true)
	_draw_centered_text(font, _reload_center + Vector2(0, -1), "RLD" if _is_reloading else str(_ammo), 13 if _is_phone else 15, Color(1.0, 0.96, 0.86, 0.98))
	_draw_centered_text(font, _reload_center + Vector2(0, 11), "RELOAD", 7 if _is_phone else 8, Color(0.95, 0.84, 0.56, 0.85))

	# 5. AUTO Toggle Pill
	var auto_pressed := _auto_touch_idx != -1
	var auto_bg := Color(0.03, 0.14, 0.20, 0.88 if auto_pressed else 0.76) if _auto_aim_enabled else Color(0.16, 0.10, 0.03, 0.88 if auto_pressed else 0.76)
	var auto_border := Color("#22D3EE") if _auto_aim_enabled else Color("#FBBF24")
	var auto_sb := StyleBoxFlat.new()
	auto_sb.bg_color = auto_bg
	auto_sb.border_color = auto_border
	auto_sb.set_border_width_all(2)
	auto_sb.set_corner_radius_all(int(_auto_rect.size.y * 0.5))
	draw_style_box(auto_sb, _auto_rect)
	_draw_centered_text(
		font,
		_auto_rect.get_center() + Vector2(0, 4),
		"AUTO ON" if _auto_aim_enabled else "MANUAL",
		10 if _is_phone else 11,
		auto_border
	)


func _draw_joystick(
	origin: Vector2,
	knob: Vector2,
	outer_r: float,
	inner_r: float,
	accent: Color,
	fill_bg: Color,
	is_aim: bool,
	is_active: bool,
	font: Font,
	label_text: String
) -> void:
	draw_circle(origin, outer_r, fill_bg)
	draw_arc(origin, outer_r, 0.0, TAU, 36, accent, 2.8 if is_active else 2.0, true)

	# Directional notches on rim
	for i in 4:
		var ang := float(i) * (PI * 0.5)
		var dir := Vector2(cos(ang), sin(ang))
		draw_line(origin + dir * (outer_r - 9.0), origin + dir * (outer_r - 2.0), Color(accent.r, accent.g, accent.b, accent.a * 0.65), 1.8, true)

	if is_aim:
		# Subtle inner 30% quick-fire threshold ring
		draw_arc(origin, outer_r * AIM_MANUAL_THRESHOLD, 0.0, TAU, 20, Color(1, 1, 1, 0.22), 1.2, true)

	# Thumb nub
	var nub_col := Color(accent.r, accent.g, accent.b, 0.92 if is_active else 0.55)
	draw_circle(knob, inner_r + 2.0, Color(0, 0, 0, 0.30))
	draw_circle(knob, inner_r, nub_col)
	draw_circle(knob, inner_r * 0.62, Color(1.0, 1.0, 1.0, 0.32 if is_active else 0.16))

	# Small icon/crosshair inside aim nub
	if is_aim:
		var cc := Color(1, 1, 1, 0.90 if is_active else 0.65)
		draw_line(knob + Vector2(-8, 0), knob + Vector2(8, 0), cc, 1.8, false)
		draw_line(knob + Vector2(0, -8), knob + Vector2(0, 8), cc, 1.8, false)

	_draw_centered_text(font, origin + Vector2(0, outer_r - 12.0), label_text, 8 if _is_phone else 9, Color(1, 1, 1, 0.55 if not is_active else 0.85))


func _draw_centered_text(font: Font, center: Vector2, text: String, font_size: int, color: Color) -> void:
	if font == null or text.is_empty():
		return
	var text_size := font.get_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, -1, font_size)
	draw_string(font, Vector2(center.x - text_size.x * 0.5, center.y), text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)


func _connect_sig(target: Object, sig_name: StringName, cb: Callable) -> void:
	if is_instance_valid(target) and target.has_signal(sig_name) and not target.is_connected(sig_name, cb):
		target.connect(sig_name, cb)
		_connected_signals.append({"target": target, "signal": sig_name, "callable": cb})


func _disconnect_signals() -> void:
	for entry in _connected_signals:
		var target: Object = entry["target"]
		if is_instance_valid(target) and target.is_connected(entry["signal"], entry["callable"]):
			target.disconnect(entry["signal"], entry["callable"])
	_connected_signals.clear()
