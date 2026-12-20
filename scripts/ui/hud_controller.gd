class_name HUDController
extends CanvasLayer
## Sleek dark translucent sports-broadcast HUD for Capture the Flag.
## Displays pill scoreboard, flag badges, animated event ticker, tactical minimap,
## player status card (smooth health + white damage lag bar, dash bar, ammo),
## tag-out respawn banner, and match end overlay.

var _game_manager: Node = null
var _player_unit: Node = null

var _health_ratio: float = 1.0
var _lag_health_ratio: float = 1.0
var _lag_hold_timer: float = 0.0
var _dash_ratio: float = 1.0
var _ticker_timer: float = 0.0
var _is_respawning: bool = false
var _match_ended: bool = false
var _low_time_pulse: float = 0.0
var _star_shield_active: bool = false
var _star_shield_remaining: float = 0.0
var _star_shield_max: float = 7.0
var _star_banner_style: StyleBoxFlat = null

# Tracked UI nodes
@onready var _azure_score_label: Label = $Root/TopCenter/Scoreboard/HBox/AzureScore
@onready var _crimson_score_label: Label = $Root/TopCenter/Scoreboard/HBox/CrimsonScore
@onready var _timer_label: Label = $Root/TopCenter/Scoreboard/HBox/TimerBox/TimerLabel
@onready var _azure_flag_badge: Label = $Root/TopCenter/Scoreboard/HBox/AzureInfo/AzureFlagBadge
@onready var _crimson_flag_badge: Label = $Root/TopCenter/Scoreboard/HBox/CrimsonInfo/CrimsonFlagBadge
@onready var _event_ticker: PanelContainer = $Root/TopCenter/EventTicker
@onready var _event_ticker_label: Label = $Root/TopCenter/EventTicker/VBox/TickerLabel
@onready var _event_ticker_accent: ColorRect = $Root/TopCenter/EventTicker/VBox/TickerAccent

@onready var _minimap_view: MinimapView = $Root/TopRight/MinimapFrame/VBox/MinimapView

@onready var _hp_value_label: Label = $Root/BottomLeft/StatusCard/VBox/HpHeader/HpValue
@onready var _control_mode_badge: PanelContainer = $Root/BottomLeft/StatusCard/VBox/HpHeader/ControlModeBadge
@onready var _control_mode_label: Label = $Root/BottomLeft/StatusCard/VBox/HpHeader/ControlModeBadge/ModeBadgeLabel
@onready var _star_shield_banner: PanelContainer = $Root/BottomLeft/StarShieldBanner
@onready var _star_shield_label: Label = $Root/BottomLeft/StarShieldBanner/VBox/StarLabel
@onready var _star_shield_fill: ColorRect = $Root/BottomLeft/StarShieldBanner/VBox/ProgressTrack/ProgressFill
@onready var _hp_bar_bg: Control = $Root/BottomLeft/StatusCard/VBox/HpBarContainer
@onready var _hp_lag_fill: ColorRect = $Root/BottomLeft/StatusCard/VBox/HpBarContainer/LagFill
@onready var _hp_fill: ColorRect = $Root/BottomLeft/StatusCard/VBox/HpBarContainer/HpFill
@onready var _dash_fill: ColorRect = $Root/BottomLeft/StatusCard/VBox/BottomRow/DashColumn/DashTrack/DashFill
@onready var _dash_status_label: Label = $Root/BottomLeft/StatusCard/VBox/BottomRow/DashColumn/DashHeader/DashState
@onready var _ammo_value_label: Label = $Root/BottomLeft/StatusCard/VBox/BottomRow/AmmoColumn/AmmoValue
@onready var _ammo_state_label: Label = $Root/BottomLeft/StatusCard/VBox/BottomRow/AmmoColumn/AmmoLabel

@onready var _respawn_banner: PanelContainer = $Root/RespawnBanner
@onready var _respawn_sub_label: Label = $Root/RespawnBanner/VBox/RespawnTimeLabel
@onready var _respawn_progress: ColorRect = $Root/RespawnBanner/VBox/ProgressTrack/ProgressFill

@onready var _match_end_overlay: Control = $Root/MatchEndOverlay
@onready var _match_end_title: Label = $Root/MatchEndOverlay/EndCard/VBox/EndTitle
@onready var _match_end_score: Label = $Root/MatchEndOverlay/EndCard/VBox/FinalScore
@onready var _match_end_accent: ColorRect = $Root/MatchEndOverlay/EndCard/VBox/EndAccent
@onready var _play_again_btn: Button = $Root/MatchEndOverlay/EndCard/VBox/PlayAgainButton

var _connected_signals: Array[Dictionary] = []


func _ready() -> void:
	_event_ticker.visible = false
	_event_ticker.modulate.a = 0.0
	_respawn_banner.visible = false
	_match_end_overlay.visible = false
	if _star_shield_banner != null:
		_star_shield_banner.visible = false
		var sb := _star_shield_banner.get_theme_stylebox("panel") as StyleBoxFlat
		if sb != null:
			_star_banner_style = sb.duplicate() as StyleBoxFlat
			_star_shield_banner.add_theme_stylebox_override("panel", _star_banner_style)
	_set_flag_badge(_azure_flag_badge, GameConstants.FlagState.AT_BASE, GameConstants.Team.AZURE)
	_set_flag_badge(_crimson_flag_badge, GameConstants.FlagState.AT_BASE, GameConstants.Team.CRIMSON)
	_update_timer_display(GameConstants.MATCH_DURATION_SEC)
	_update_ammo_display(GameConstants.MAX_AMMO, GameConstants.MAX_AMMO, false)
	_update_health_display(GameConstants.MAX_HP, GameConstants.MAX_HP)
	_update_dash_display(1.0)
	update_control_mode(true, true)

	if _play_again_btn != null and not _play_again_btn.pressed.is_connected(_on_play_again_pressed):
		_play_again_btn.pressed.connect(_on_play_again_pressed)


func _unhandled_input(event: InputEvent) -> void:
	if not _match_ended or _match_end_overlay == null or not _match_end_overlay.visible:
		return
	if event is InputEventKey:
		var key_ev := event as InputEventKey
		if key_ev.pressed and not key_ev.echo:
			if key_ev.keycode == KEY_ENTER or key_ev.keycode == KEY_KP_ENTER or key_ev.keycode == KEY_SPACE:
				_on_play_again_pressed()
				var vp := get_viewport()
				if vp != null:
					vp.set_input_as_handled()


func bind_game(game_manager: Node, player_unit: Node, bunker_footprints: Array) -> void:
	_disconnect_all_signals()
	_game_manager = game_manager
	_player_unit = player_unit
	_match_ended = false
	_is_respawning = false
	_match_end_overlay.visible = false
	_respawn_banner.visible = false
	_event_ticker.visible = false
	_event_ticker.modulate.a = 0.0
	_ticker_timer = 0.0
	_star_shield_active = false
	_star_shield_remaining = 0.0
	if _star_shield_banner != null:
		_star_shield_banner.visible = false
		var sb := _star_shield_banner.get_theme_stylebox("panel") as StyleBoxFlat
		if sb != null:
			_star_banner_style = sb.duplicate() as StyleBoxFlat
			_star_shield_banner.add_theme_stylebox_override("panel", _star_banner_style)

	if _minimap_view != null:
		_minimap_view.set_bunkers(bunker_footprints)

	if is_instance_valid(_game_manager):
		_connect_defensive(_game_manager, &"score_changed", _on_score_changed)
		_connect_defensive(_game_manager, &"match_time_updated", _on_match_time_updated)
		_connect_defensive(_game_manager, &"flag_state_changed", _on_flag_state_changed)
		_connect_defensive(_game_manager, &"player_respawn_updated", _on_player_respawn_updated)
		_connect_defensive(_game_manager, &"banner_event", _on_banner_event)
		_connect_defensive(_game_manager, &"match_ended", _on_match_ended)

	if is_instance_valid(_player_unit):
		_connect_defensive(_player_unit, &"health_changed", _on_health_changed)
		_connect_defensive(_player_unit, &"ammo_changed", _on_ammo_changed)
		_connect_defensive(_player_unit, &"dash_cooldown_changed", _on_dash_cooldown_changed)
		_connect_defensive(_player_unit, &"star_shield_updated", _on_star_shield_updated)
		var pc: Node = _player_unit.get_node_or_null("PlayerController")
		if is_instance_valid(pc):
			_connect_defensive(pc, &"control_mode_changed", _on_control_mode_changed)
			var is_kb := true
			var auto_aim := true
			if pc.has_method("is_keyboard_mode"):
				is_kb = bool(pc.call("is_keyboard_mode"))
			if pc.has_method("is_auto_aim_enabled"):
				auto_aim = bool(pc.call("is_auto_aim_enabled"))
			update_control_mode(is_kb, auto_aim)

	# Initial reset of HUD values
	_azure_score_label.text = "0"
	_crimson_score_label.text = "0"
	_set_flag_badge(_azure_flag_badge, GameConstants.FlagState.AT_BASE, GameConstants.Team.AZURE)
	_set_flag_badge(_crimson_flag_badge, GameConstants.FlagState.AT_BASE, GameConstants.Team.CRIMSON)
	_update_health_display(GameConstants.MAX_HP, GameConstants.MAX_HP)
	_lag_health_ratio = 1.0
	_update_ammo_display(GameConstants.MAX_AMMO, GameConstants.MAX_AMMO, false)
	_update_dash_display(1.0)


func _process(delta: float) -> void:
	# Smooth white damage lag bar
	if _lag_health_ratio > _health_ratio:
		if _lag_hold_timer > 0.0:
			_lag_hold_timer -= delta
		else:
			_lag_health_ratio = move_toward(_lag_health_ratio, _health_ratio, delta * 0.72)
	else:
		_lag_health_ratio = _health_ratio
	_apply_bar_widths()

	# Event ticker slide/fade lifecycle
	if _ticker_timer > 0.0:
		_ticker_timer -= delta
		var alpha := 1.0
		if _ticker_timer < 0.45:
			alpha = clampf(_ticker_timer / 0.45, 0.0, 1.0)
		_event_ticker.modulate.a = alpha
		if _ticker_timer <= 0.0:
			_event_ticker.visible = false

	# Poll live minimap snapshot from game_manager
	if is_instance_valid(_game_manager) and _minimap_view != null:
		if _game_manager.has_method("get_minimap_snapshot"):
			var snapshot: Variant = _game_manager.call("get_minimap_snapshot")
			if snapshot is Dictionary:
				_minimap_view.update_snapshot(snapshot)

	_low_time_pulse += delta

	# Animated rainbow/gold Star Shield banner shimmer
	if _star_shield_active and _star_shield_banner != null and _star_shield_banner.visible:
		var hue := fposmod(_low_time_pulse * 0.85, 1.0)
		var rainbow := Color.from_hsv(hue, 0.78, 1.0)
		var gold := Color("#FFD41F")
		var accent := rainbow.lerp(gold, 0.42)
		if _star_shield_remaining <= 2.0:
			var blink := 1.0 if sin(_low_time_pulse * 22.0) >= 0.0 else 0.52
			_star_shield_banner.modulate.a = blink
		else:
			_star_shield_banner.modulate.a = 1.0
		if _star_shield_fill != null:
			_star_shield_fill.color = accent
		if _star_banner_style != null:
			_star_banner_style.border_color = accent


# ---------------------------------------------------------------------------
# Signal Callbacks
# ---------------------------------------------------------------------------

func _on_score_changed(azure_score: int, crimson_score: int) -> void:
	_azure_score_label.text = str(azure_score)
	_crimson_score_label.text = str(crimson_score)
	_punch_control(_azure_score_label)
	_punch_control(_crimson_score_label)


func _on_match_time_updated(time_remaining: float) -> void:
	_update_timer_display(time_remaining)


func _on_flag_state_changed(team: int, state: int, _extra: Variant = null) -> void:
	if team == GameConstants.Team.AZURE:
		_set_flag_badge(_azure_flag_badge, state, team)
	else:
		_set_flag_badge(_crimson_flag_badge, state, team)


func _on_player_respawn_updated(is_respawning: bool, remaining_sec: float = 0.0) -> void:
	_is_respawning = is_respawning
	if _match_ended:
		_respawn_banner.visible = false
		return
	_respawn_banner.visible = is_respawning
	if is_respawning:
		var clamped := maxf(0.0, remaining_sec)
		_respawn_sub_label.text = "RESPAWNING IN %.1fs" % clamped
		var ratio := clampf(1.0 - clamped / GameConstants.RESPAWN_TIME_SEC, 0.0, 1.0)
		_respawn_progress.anchor_right = ratio


func _on_banner_event(message: String, accent_variant: Variant = GameConstants.Team.AZURE) -> void:
	if message.is_empty():
		return
	_event_ticker_label.text = message.to_upper()
	var accent_col := GameConstants.COLOR_NEUTRAL_YELLOW
	if accent_variant is Color:
		accent_col = accent_variant
	elif accent_variant is int:
		if accent_variant == GameConstants.Team.AZURE:
			accent_col = GameConstants.COLOR_AZURE_ACCENT
		elif accent_variant == GameConstants.Team.CRIMSON:
			accent_col = GameConstants.COLOR_CRIMSON_ACCENT
	_event_ticker_accent.color = accent_col
	_event_ticker.visible = true
	_event_ticker.modulate.a = 1.0
	_ticker_timer = 2.85
	_punch_control(_event_ticker)


func _on_match_ended(winner_team: int, azure_score: int, crimson_score: int) -> void:
	_match_ended = true
	_respawn_banner.visible = false
	_star_shield_active = false
	if _star_shield_banner != null:
		_star_shield_banner.visible = false
	_match_end_overlay.visible = true
	_match_end_score.text = "AZURE  %d  —  %d  CRIMSON" % [azure_score, crimson_score]

	if winner_team == GameConstants.Team.AZURE:
		_match_end_title.text = "VICTORY!"
		_match_end_title.add_theme_color_override("font_color", Color("#22D3EE"))
		_match_end_accent.color = GameConstants.COLOR_AZURE_PRIMARY
	elif winner_team == GameConstants.Team.CRIMSON:
		_match_end_title.text = "DEFEAT!"
		_match_end_title.add_theme_color_override("font_color", Color("#FF5B4D"))
		_match_end_accent.color = GameConstants.COLOR_CRIMSON_PRIMARY
	else:
		_match_end_title.text = "DRAW!"
		_match_end_title.add_theme_color_override("font_color", GameConstants.COLOR_NEUTRAL_YELLOW)
		_match_end_accent.color = GameConstants.COLOR_NEUTRAL_YELLOW

	_match_end_overlay.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(_match_end_overlay, "modulate:a", 1.0, 0.28)


func _on_health_changed(hp: float, max_hp: float) -> void:
	_update_health_display(hp, max_hp)


func _on_ammo_changed(ammo: int, max_ammo: int, is_reloading: bool) -> void:
	_update_ammo_display(ammo, max_ammo, is_reloading)


func _on_dash_cooldown_changed(ready_ratio: float) -> void:
	_update_dash_display(ready_ratio)


func _on_star_shield_updated(active: bool, remaining_sec: float) -> void:
	_star_shield_active = active and remaining_sec > 0.0
	_star_shield_remaining = maxf(0.0, remaining_sec)
	if _star_shield_banner == null:
		return
	if not _star_shield_active or _match_ended:
		_star_shield_banner.visible = false
		_star_shield_banner.modulate.a = 1.0
		return
	if _star_shield_remaining > _star_shield_max:
		_star_shield_max = _star_shield_remaining
	_star_shield_banner.visible = true
	if _star_shield_label != null:
		_star_shield_label.text = "★ STAR SHIELD  %.1fs ★" % _star_shield_remaining
	if _star_shield_fill != null:
		var ratio := clampf(_star_shield_remaining / maxf(0.1, _star_shield_max), 0.0, 1.0)
		_star_shield_fill.anchor_right = ratio


func _on_control_mode_changed(is_keyboard: bool, auto_aim_enabled: bool) -> void:
	update_control_mode(is_keyboard, auto_aim_enabled)


func update_control_mode(is_keyboard: bool, auto_aim_enabled: bool) -> void:
	if _control_mode_label == null or _control_mode_badge == null:
		return
	var style := _control_mode_badge.get_theme_stylebox("panel") as StyleBoxFlat
	if not is_keyboard:
		_control_mode_label.text = "MOUSE"
		_control_mode_label.add_theme_color_override("font_color", Color("#CBD5E1"))
		if style != null:
			style = style.duplicate() as StyleBoxFlat
			style.bg_color = Color(0.10, 0.12, 0.16, 0.88)
			style.border_color = Color(0.80, 0.84, 0.88, 0.45)
			_control_mode_badge.add_theme_stylebox_override("panel", style)
	elif auto_aim_enabled:
		_control_mode_label.text = "KB • AUTO-AIM"
		_control_mode_label.add_theme_color_override("font_color", Color("#22D3EE"))
		if style != null:
			style = style.duplicate() as StyleBoxFlat
			style.bg_color = Color(0.03, 0.12, 0.18, 0.90)
			style.border_color = Color(0.13, 0.83, 0.93, 0.55)
			_control_mode_badge.add_theme_stylebox_override("panel", style)
	else:
		_control_mode_label.text = "KB • MANUAL"
		_control_mode_label.add_theme_color_override("font_color", Color("#FBBF24"))
		if style != null:
			style = style.duplicate() as StyleBoxFlat
			style.bg_color = Color(0.16, 0.11, 0.03, 0.90)
			style.border_color = Color(0.98, 0.75, 0.14, 0.55)
			_control_mode_badge.add_theme_stylebox_override("panel", style)


func _on_play_again_pressed() -> void:
	AudioManager.play_ui_click()
	if is_instance_valid(_game_manager) and _game_manager.has_method("restart_match"):
		_game_manager.call("restart_match")


# ---------------------------------------------------------------------------
# Visual Helpers
# ---------------------------------------------------------------------------

func _update_timer_display(time_remaining: float) -> void:
	var secs := maxi(0, int(ceil(time_remaining)))
	var mins := secs / 60
	var rem := secs % 60
	_timer_label.text = "%02d:%02d" % [mins, rem]
	if time_remaining <= 30.0 and time_remaining > 0.0:
		var flash := Color("#FF5B4D").lerp(Color("#FFFFFF"), 0.25 + 0.25 * sin(_low_time_pulse * 8.0))
		_timer_label.add_theme_color_override("font_color", flash)
	else:
		_timer_label.add_theme_color_override("font_color", Color("#F8FAFC"))


func _set_flag_badge(label: Label, state: int, _team: int) -> void:
	if label == null:
		return
	match state:
		GameConstants.FlagState.CARRIED:
			label.text = "TAKEN"
			label.add_theme_color_override("font_color", Color("#FF6B4A"))
		GameConstants.FlagState.DROPPED:
			label.text = "DROPPED"
			label.add_theme_color_override("font_color", Color("#FFD41F"))
		_:
			label.text = "HOME"
			label.add_theme_color_override("font_color", Color("#4ADE80"))


func _update_health_display(hp: float, max_hp: float) -> void:
	var safe_max := maxf(1.0, max_hp)
	var new_ratio := clampf(hp / safe_max, 0.0, 1.0)
	if new_ratio < _health_ratio - 0.005:
		_lag_hold_timer = 0.26
	_health_ratio = new_ratio
	_hp_value_label.text = "%d / %d" % [maxi(0, int(ceil(hp))), int(round(safe_max))]

	var fill_col := Color("#22C55E")
	if _health_ratio <= 0.25:
		fill_col = Color("#EF4444")
	elif _health_ratio <= 0.55:
		fill_col = Color("#F59E0B")
	_hp_fill.color = fill_col
	_apply_bar_widths()


func _update_dash_display(ready_ratio: float) -> void:
	_dash_ratio = clampf(ready_ratio, 0.0, 1.0)
	_dash_fill.anchor_right = _dash_ratio
	if _dash_ratio >= 0.99:
		_dash_fill.color = Color("#22D3EE")
		_dash_status_label.text = "READY"
		_dash_status_label.add_theme_color_override("font_color", Color("#67E8F9"))
	else:
		_dash_fill.color = Color("#0284C7")
		_dash_status_label.text = "%d%%" % int(round(_dash_ratio * 100.0))
		_dash_status_label.add_theme_color_override("font_color", Color("#94A3B8"))


func _update_ammo_display(ammo: int, max_ammo: int, is_reloading: bool) -> void:
	if is_reloading:
		_ammo_value_label.text = "RELOADING..."
		_ammo_value_label.add_theme_color_override("font_color", Color("#FFD41F"))
		_ammo_state_label.text = "HOPPER"
	else:
		_ammo_value_label.text = "%d / %d" % [ammo, max_ammo]
		if ammo <= 5:
			_ammo_value_label.add_theme_color_override("font_color", Color("#FF7A1A"))
		else:
			_ammo_value_label.add_theme_color_override("font_color", Color("#F8FAFC"))
		_ammo_state_label.text = "AMMO"


func _apply_bar_widths() -> void:
	if _hp_fill != null:
		_hp_fill.anchor_right = _health_ratio
	if _hp_lag_fill != null:
		_hp_lag_fill.anchor_right = _lag_health_ratio


func _punch_control(ctrl: Control) -> void:
	if ctrl == null:
		return
	ctrl.pivot_offset = ctrl.size * 0.5
	ctrl.scale = Vector2(1.08, 1.08)
	var tw := create_tween()
	tw.tween_property(ctrl, "scale", Vector2.ONE, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


# ---------------------------------------------------------------------------
# Defensive Signal Connection (handles optional extra/fewer args safely)
# ---------------------------------------------------------------------------

func _connect_defensive(target: Object, signal_name: StringName, callable: Callable) -> void:
	if not is_instance_valid(target) or not target.has_signal(signal_name):
		return
	var expected_args := _get_signal_arg_count(target, signal_name)
	var bound_callable := callable
	if signal_name == &"flag_state_changed" and expected_args == 2:
		bound_callable = func(team: int, state: int) -> void:
			_on_flag_state_changed(team, state, null)
	elif signal_name == &"banner_event" and expected_args == 1:
		bound_callable = func(msg: String) -> void:
			_on_banner_event(msg, GameConstants.Team.AZURE)
	elif signal_name == &"match_ended" and expected_args == 1:
		bound_callable = func(winner: int) -> void:
			_on_match_ended(winner, int(_azure_score_label.text), int(_crimson_score_label.text))
	elif signal_name == &"player_respawn_updated" and expected_args == 1:
		bound_callable = func(is_resp: bool) -> void:
			_on_player_respawn_updated(is_resp, 0.0)

	if not target.is_connected(signal_name, bound_callable):
		target.connect(signal_name, bound_callable)
		_connected_signals.append({
			"target": target,
			"signal": signal_name,
			"callable": bound_callable,
		})


func _get_signal_arg_count(target: Object, signal_name: StringName) -> int:
	for sig in target.get_signal_list():
		if sig.get("name", &"") == signal_name:
			var args: Array = sig.get("args", [])
			return args.size()
	return -1


func _disconnect_all_signals() -> void:
	for entry in _connected_signals:
		var target: Object = entry["target"]
		var sig_name: StringName = entry["signal"]
		var cb: Callable = entry["callable"]
		if is_instance_valid(target) and target.is_connected(sig_name, cb):
			target.disconnect(sig_name, cb)
	_connected_signals.clear()
