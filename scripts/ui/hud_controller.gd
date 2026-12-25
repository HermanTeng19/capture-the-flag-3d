class_name HUDController
extends CanvasLayer
## Sleek dark translucent sports-broadcast HUD for Capture the Flag.
## Displays pill scoreboard, flag badges, animated event ticker, tactical minimap,
## player status card (smooth health + white damage lag bar, dash bar, ammo),
## tag-out respawn banner, and match end overlay.

var _game_manager: Node = null
var _player_unit: Node = null
var _player_controller: Node = null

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
var _is_touch_mode: bool = false
var _is_keyboard_mode: bool = true
var _auto_aim_enabled: bool = true
var _rotate_dismissed: bool = false
var _mobile_start_pending: bool = false
var _updating_scale_factor: bool = false

# Tracked UI nodes
@onready var _top_center: VBoxContainer = $Root/TopCenter
@onready var _mobile_action_spacer: Control = $Root/TopCenter/MobileActionSpacer
@onready var _mobile_action_bar: HBoxContainer = $Root/MobileActionBar
@onready var _mobile_mode_btn: Button = $Root/MobileActionBar/MobileModeButton
@onready var _mobile_arsenal_btn: Button = $Root/MobileActionBar/MobileArsenalButton
@onready var _top_right: Control = $Root/TopRight
@onready var _bottom_left: VBoxContainer = $Root/BottomLeft
@onready var _status_card: PanelContainer = $Root/BottomLeft/StatusCard
@onready var _keybind_pill: PanelContainer = $Root/BottomLeft/KeybindPill
@onready var _touch_controls: TouchControls = $Root/TouchControls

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
@onready var _weapon_dot: ColorRect = $Root/BottomLeft/StatusCard/VBox/WeaponRow/WeaponDot
@onready var _weapon_badge_label: Label = $Root/BottomLeft/StatusCard/VBox/WeaponRow/WeaponBadgeLabel
@onready var _mode_pill_btn: Button = $Root/BottomLeft/StatusCard/VBox/WeaponRow/ModePillButton
@onready var _arsenal_btn: Button = $Root/BottomLeft/StatusCard/VBox/WeaponRow/ArsenalButton

@onready var _respawn_banner: PanelContainer = $Root/RespawnBanner
@onready var _respawn_sub_label: Label = $Root/RespawnBanner/VBox/RespawnTimeLabel
@onready var _respawn_progress: ColorRect = $Root/RespawnBanner/VBox/ProgressTrack/ProgressFill

@onready var _arsenal_overlay: Control = $Root/ArsenalOverlay
@onready var _arsenal_card: PanelContainer = $Root/ArsenalOverlay/ArsenalCard
@onready var _arsenal_wins_label: Label = $Root/ArsenalOverlay/ArsenalCard/VBox/HeaderRow/ArsenalWinsLabel
@onready var _arsenal_mode_btn: Button = $Root/ArsenalOverlay/ArsenalCard/VBox/HeaderRow/ArsenalModeButton
@onready var _arsenal_grid: GridContainer = $Root/ArsenalOverlay/ArsenalCard/VBox/ArsenalGrid
@onready var _arsenal_close_btn: Button = $Root/ArsenalOverlay/ArsenalCard/VBox/CloseArsenalButton

@onready var _match_end_overlay: Control = $Root/MatchEndOverlay
@onready var _end_card: PanelContainer = $Root/MatchEndOverlay/EndCard
@onready var _match_end_title: Label = $Root/MatchEndOverlay/EndCard/VBox/EndTitle
@onready var _match_end_score: Label = $Root/MatchEndOverlay/EndCard/VBox/ScoreWinsRow/FinalScore
@onready var _end_wins_label: Label = $Root/MatchEndOverlay/EndCard/VBox/ScoreWinsRow/WinsBadge/EndWinsLabel
@onready var _unlock_banner: PanelContainer = $Root/MatchEndOverlay/EndCard/VBox/UnlockBanner
@onready var _unlock_label: Label = $Root/MatchEndOverlay/EndCard/VBox/UnlockBanner/UnlockLabel
@onready var _weapon_grid: GridContainer = $Root/MatchEndOverlay/EndCard/VBox/WeaponGrid
@onready var _match_end_accent: ColorRect = $Root/MatchEndOverlay/EndCard/VBox/EndAccent
@onready var _end_mode_btn: Button = $Root/MatchEndOverlay/EndCard/VBox/ActionRow/EndModeButton
@onready var _play_again_btn: Button = $Root/MatchEndOverlay/EndCard/VBox/ActionRow/PlayAgainButton

@onready var _mode_select_overlay: Control = $Root/ModeSelectOverlay
@onready var _mode_card: PanelContainer = $Root/ModeSelectOverlay/ModeCard
@onready var _mode_grid: GridContainer = $Root/ModeSelectOverlay/ModeCard/VBox/ModeGrid
@onready var _mode_close_btn: Button = $Root/ModeSelectOverlay/ModeCard/VBox/CloseModeButton

@onready var _rotate_overlay: Control = $Root/RotateOverlay
@onready var _rotate_continue_btn: Button = $Root/RotateOverlay/RotateCard/VBox/ContinueButton
@onready var _mobile_start_overlay: Control = $Root/MobileStartOverlay
@onready var _mobile_start_card: PanelContainer = $Root/MobileStartOverlay/MobileStartCard
@onready var _start_mode_grid: GridContainer = $Root/MobileStartOverlay/MobileStartCard/VBox/StartModeGrid
@onready var _mobile_start_btn: Button = $Root/MobileStartOverlay/MobileStartCard/VBox/StartButton

var _connected_signals: Array[Dictionary] = []
var _current_team_size: int = 4
var _pending_start_mode: int = 4
var _last_progression_snapshot: Dictionary = {
	"total_wins": 0,
	"unlocked": ["starter_carbine"],
	"equipped": "starter_carbine",
	"newly_unlocked": [],
}


func _ready() -> void:
	_event_ticker.visible = false
	_event_ticker.modulate.a = 0.0
	_respawn_banner.visible = false
	_match_end_overlay.visible = false
	if _arsenal_overlay != null:
		_arsenal_overlay.visible = false
	if _mode_select_overlay != null:
		_mode_select_overlay.visible = false
	if _unlock_banner != null:
		_unlock_banner.visible = false
	if _rotate_overlay != null:
		_rotate_overlay.visible = false
	if _touch_controls != null:
		_touch_controls.visible = false
		_touch_controls.set_blocked_rects_provider(_get_touch_blocked_rects)

	_mobile_start_pending = (
		OS.has_feature("web")
		and GameConstants.is_touch_device()
		and not GameConstants.is_touch_preview_requested()
	)
	if _mobile_start_overlay != null:
		_mobile_start_overlay.visible = _mobile_start_pending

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
	if _arsenal_btn != null and not _arsenal_btn.pressed.is_connected(_on_arsenal_btn_pressed):
		_arsenal_btn.pressed.connect(_on_arsenal_btn_pressed)
	if _mobile_arsenal_btn != null and not _mobile_arsenal_btn.pressed.is_connected(_on_arsenal_btn_pressed):
		_mobile_arsenal_btn.pressed.connect(_on_arsenal_btn_pressed)
	if _mode_pill_btn != null and not _mode_pill_btn.pressed.is_connected(_on_mode_btn_pressed):
		_mode_pill_btn.pressed.connect(_on_mode_btn_pressed)
	if _mobile_mode_btn != null and not _mobile_mode_btn.pressed.is_connected(_on_mode_btn_pressed):
		_mobile_mode_btn.pressed.connect(_on_mode_btn_pressed)
	if _arsenal_mode_btn != null and not _arsenal_mode_btn.pressed.is_connected(_on_mode_btn_pressed):
		_arsenal_mode_btn.pressed.connect(_on_mode_btn_pressed)
	if _end_mode_btn != null and not _end_mode_btn.pressed.is_connected(_on_mode_btn_pressed):
		_end_mode_btn.pressed.connect(_on_mode_btn_pressed)
	if _mode_close_btn != null and not _mode_close_btn.pressed.is_connected(close_mode_select):
		_mode_close_btn.pressed.connect(close_mode_select)
	if _arsenal_close_btn != null and not _arsenal_close_btn.pressed.is_connected(close_arsenal):
		_arsenal_close_btn.pressed.connect(close_arsenal)
	if _rotate_continue_btn != null and not _rotate_continue_btn.pressed.is_connected(_on_rotate_continue_pressed):
		_rotate_continue_btn.pressed.connect(_on_rotate_continue_pressed)
	if _mobile_start_btn != null and not _mobile_start_btn.pressed.is_connected(_on_mobile_start_pressed):
		_mobile_start_btn.pressed.connect(_on_mobile_start_pressed)

	_rebuild_weapon_ui(_last_progression_snapshot)
	_rebuild_mode_ui(_current_team_size)
	_rebuild_start_mode_buttons()

	var vp := get_viewport()
	if vp != null and not vp.size_changed.is_connected(_apply_responsive_layout):
		vp.size_changed.connect(_apply_responsive_layout)

	_is_touch_mode = GameConstants.is_touch_device()
	_apply_responsive_layout()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var key_ev := event as InputEventKey
		if key_ev.pressed and not key_ev.echo:
			if key_ev.keycode == KEY_ESCAPE and is_mode_select_open():
				close_mode_select()
				var vp_mode := get_viewport()
				if vp_mode != null:
					vp_mode.set_input_as_handled()
				return
			if key_ev.keycode == KEY_ESCAPE and is_arsenal_open():
				close_arsenal()
				var vp_esc := get_viewport()
				if vp_esc != null:
					vp_esc.set_input_as_handled()
				return
			if _match_ended and _match_end_overlay != null and _match_end_overlay.visible and not is_mode_select_open():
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
	if _arsenal_overlay != null:
		_arsenal_overlay.visible = false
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
		_connect_defensive(_game_manager, &"progression_updated", _on_progression_updated)
		_connect_defensive(_game_manager, &"team_size_changed", _on_team_size_changed)
		if _game_manager.has_method("get_team_size"):
			_current_team_size = int(_game_manager.call("get_team_size"))
		if _game_manager.has_method("get_progression_snapshot"):
			var snap: Variant = _game_manager.call("get_progression_snapshot")
			if snap is Dictionary:
				_last_progression_snapshot = snap

	if is_instance_valid(_player_unit):
		_connect_defensive(_player_unit, &"health_changed", _on_health_changed)
		_connect_defensive(_player_unit, &"ammo_changed", _on_ammo_changed)
		_connect_defensive(_player_unit, &"dash_cooldown_changed", _on_dash_cooldown_changed)
		_connect_defensive(_player_unit, &"star_shield_updated", _on_star_shield_updated)
		_connect_defensive(_player_unit, &"weapon_changed", _on_weapon_changed)
		var pc: Node = _player_unit.get_node_or_null("PlayerController")
		_player_controller = pc
		if is_instance_valid(pc):
			_connect_defensive(pc, &"control_mode_changed", _on_control_mode_changed)
			_connect_defensive(pc, &"touch_mode_changed", _on_touch_mode_changed)
			if pc.has_method("is_keyboard_mode"):
				_is_keyboard_mode = bool(pc.call("is_keyboard_mode"))
			if pc.has_method("is_auto_aim_enabled"):
				_auto_aim_enabled = bool(pc.call("is_auto_aim_enabled"))
			if pc.has_method("is_touch_mode"):
				_is_touch_mode = bool(pc.call("is_touch_mode"))
			update_control_mode(_is_keyboard_mode, _auto_aim_enabled)
		if _touch_controls != null:
			_touch_controls.bind_player(pc, _player_unit)

	# Initial reset of HUD values
	_azure_score_label.text = "0"
	_crimson_score_label.text = "0"
	_set_flag_badge(_azure_flag_badge, GameConstants.FlagState.AT_BASE, GameConstants.Team.AZURE)
	_set_flag_badge(_crimson_flag_badge, GameConstants.FlagState.AT_BASE, GameConstants.Team.CRIMSON)
	_update_health_display(GameConstants.MAX_HP, GameConstants.MAX_HP)
	_lag_health_ratio = 1.0
	_update_ammo_display(GameConstants.MAX_AMMO, GameConstants.MAX_AMMO, false)
	_update_dash_display(1.0)
	_rebuild_weapon_ui(_last_progression_snapshot)
	_rebuild_mode_ui(_current_team_size)
	_apply_responsive_layout()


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
	if _arsenal_overlay != null:
		_arsenal_overlay.visible = false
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

	if is_instance_valid(_game_manager) and _game_manager.has_method("get_progression_snapshot"):
		var snap: Variant = _game_manager.call("get_progression_snapshot")
		if snap is Dictionary:
			_last_progression_snapshot = snap
	_rebuild_weapon_ui(_last_progression_snapshot)
	_rebuild_mode_ui(_current_team_size)
	_apply_responsive_layout()

	_match_end_overlay.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(_match_end_overlay, "modulate:a", 1.0, 0.28)
	_update_touch_controls_enabled()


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
	_is_keyboard_mode = is_keyboard
	_auto_aim_enabled = auto_aim_enabled
	update_control_mode(is_keyboard, auto_aim_enabled)


func _on_touch_mode_changed(is_touch: bool) -> void:
	_is_touch_mode = is_touch
	update_control_mode(_is_keyboard_mode, _auto_aim_enabled)
	_apply_responsive_layout()


func update_control_mode(is_keyboard: bool, auto_aim_enabled: bool) -> void:
	_is_keyboard_mode = is_keyboard
	_auto_aim_enabled = auto_aim_enabled
	if _control_mode_label == null or _control_mode_badge == null:
		return
	var style := _control_mode_badge.get_theme_stylebox("panel") as StyleBoxFlat
	if _is_touch_mode:
		if auto_aim_enabled:
			_control_mode_label.text = "TOUCH • AUTO"
			_control_mode_label.add_theme_color_override("font_color", Color("#22D3EE"))
			if style != null:
				style = style.duplicate() as StyleBoxFlat
				style.bg_color = Color(0.03, 0.12, 0.18, 0.90)
				style.border_color = Color(0.13, 0.83, 0.93, 0.55)
				_control_mode_badge.add_theme_stylebox_override("panel", style)
		else:
			_control_mode_label.text = "TOUCH • MAN"
			_control_mode_label.add_theme_color_override("font_color", Color("#FBBF24"))
			if style != null:
				style = style.duplicate() as StyleBoxFlat
				style.bg_color = Color(0.16, 0.11, 0.03, 0.90)
				style.border_color = Color(0.98, 0.75, 0.14, 0.55)
				_control_mode_badge.add_theme_stylebox_override("panel", style)
	elif not is_keyboard:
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


func _on_rotate_continue_pressed() -> void:
	AudioManager.play_ui_click()
	_rotate_dismissed = true
	if _rotate_overlay != null:
		_rotate_overlay.visible = false
	_update_touch_controls_enabled()


func show_mobile_start_for_preview(show: bool) -> void:
	_mobile_start_pending = show
	if _mobile_start_overlay != null:
		_mobile_start_overlay.visible = show
	_rebuild_start_mode_buttons()
	var vp := get_viewport()
	if vp != null:
		_layout_weapon_modals(vp.get_visible_rect().size)
	_update_touch_controls_enabled()


func _get_touch_blocked_rects() -> Array[Rect2]:
	var rects: Array[Rect2] = []
	var btns: Array[Button] = [_mode_pill_btn, _arsenal_btn, _mobile_mode_btn, _mobile_arsenal_btn]
	for btn in btns:
		if btn != null and btn.is_visible_in_tree():
			rects.append(btn.get_global_rect())
	return rects


func _on_mobile_start_pressed() -> void:
	AudioManager.play_ui_click()
	_mobile_start_pending = false
	if _mobile_start_overlay != null:
		_mobile_start_overlay.visible = false
	if OS.has_feature("web") and not OS.has_feature("web_ios"):
		JavaScriptBridge.eval("try { const el = document.documentElement; if (el.requestFullscreen && !document.fullscreenElement) { el.requestFullscreen().catch(() => {}); } } catch(e) {}")
	if is_instance_valid(_game_manager):
		if _pending_start_mode != _current_team_size and _game_manager.has_method("start_match_with_mode"):
			_current_team_size = _pending_start_mode
			_game_manager.call("start_match_with_mode", _pending_start_mode)
		elif _game_manager.has_method("restart_match"):
			_game_manager.call("restart_match")
	_rebuild_mode_ui(_current_team_size)
	_update_touch_controls_enabled()


func _update_mobile_content_scale(is_touch: bool) -> void:
	if _updating_scale_factor:
		return
	var tree := get_tree()
	if tree == null or tree.root == null:
		return
	var win := tree.root
	if win.content_scale_mode != Window.CONTENT_SCALE_MODE_CANVAS_ITEMS:
		return

	var factor := 1.0
	if is_touch:
		var css_size := GameConstants.get_web_css_viewport_size()
		if css_size.x <= 1.0 or css_size.y <= 1.0:
			css_size = Vector2(win.size)
		if css_size.x > 1.0 and css_size.y > 1.0:
			var base_w := 1600.0
			var base_h := 900.0
			var base_aspect := base_w / base_h
			var aspect := css_size.x / maxf(1.0, css_size.y)
			var vp0_w := base_h * aspect if aspect >= base_aspect else base_w
			var vp0_h := base_h if aspect >= base_aspect else base_w / maxf(0.2, aspect)
			var css_short := minf(css_size.x, css_size.y)
			if css_short < 520.0:
				if css_size.x >= css_size.y:
					var desired_h := maxf(clampf(css_size.y, 410.0, 460.0), 820.0 / maxf(0.5, aspect))
					factor = clampf(vp0_h / desired_h, 1.0, 2.4)
				else:
					var desired_w := clampf(css_size.x, 420.0, 500.0)
					factor = clampf(vp0_w / desired_w, 1.0, 3.85)
			elif css_short < 1100.0:
				if css_size.x >= css_size.y:
					var desired_w := clampf(css_size.x, 1020.0, 1280.0)
					factor = clampf(vp0_w / desired_w, 1.0, 1.65)
				else:
					var desired_w := clampf(css_size.x, 768.0, 920.0)
					factor = clampf(vp0_w / desired_w, 1.0, 2.15)

	if absf(win.content_scale_factor - factor) > 0.015:
		_updating_scale_factor = true
		win.content_scale_factor = factor
		_updating_scale_factor = false


func _get_safe_insets_vp() -> Vector4:
	# Returns Vector4(left, top, right, bottom) in viewport coordinates safely clamped
	var vp := get_viewport()
	if vp == null:
		return Vector4.ZERO
	var vp_size := vp.get_visible_rect().size
	if OS.has_feature("web"):
		var web_css := GameConstants.get_web_safe_insets_css()
		if web_css.length_squared() > 0.0:
			var css_sz := GameConstants.get_web_css_viewport_size()
			if css_sz.x > 1.0 and css_sz.y > 1.0:
				var wsx := vp_size.x / css_sz.x
				var wsy := vp_size.y / css_sz.y
				return Vector4(
					clampf(web_css.x * wsx, 0.0, 64.0),
					clampf(web_css.y * wsy, 0.0, 48.0),
					clampf(web_css.z * wsx, 0.0, 64.0),
					clampf(web_css.w * wsy, 0.0, 40.0)
				)
	var win_size := Vector2(DisplayServer.window_get_size())
	if win_size.x <= 1.0 or win_size.y <= 1.0:
		return Vector4.ZERO
	var safe := DisplayServer.get_display_safe_area()
	if safe.size.x <= 0 or safe.size.y <= 0:
		return Vector4.ZERO
	var sx := vp_size.x / win_size.x
	var sy := vp_size.y / win_size.y
	var win_pos := Vector2(DisplayServer.window_get_position())
	var left := clampf((safe.position.x - win_pos.x) * sx, 0.0, 56.0)
	var top := clampf((safe.position.y - win_pos.y) * sy, 0.0, 44.0)
	var right := clampf((win_pos.x + win_size.x - safe.end.x) * sx, 0.0, 56.0)
	var bottom := clampf((win_pos.y + win_size.y - safe.end.y) * sy, 0.0, 36.0)
	return Vector4(left, top, right, bottom)


func _apply_responsive_layout() -> void:
	if _updating_scale_factor:
		return
	_update_mobile_content_scale(_is_touch_mode)
	var vp := get_viewport()
	var vp_size := vp.get_visible_rect().size if vp != null else Vector2(1600, 900)
	var insets := _get_safe_insets_vp()
	var safe_l := insets.x
	var safe_t := insets.y
	var safe_r := insets.z
	var safe_b := insets.w

	# Rotate prompt (touch mode + portrait only)
	var is_portrait := vp_size.x < vp_size.y * 1.05
	if _rotate_overlay != null:
		_rotate_overlay.visible = _is_touch_mode and is_portrait and not _rotate_dismissed
	if not is_portrait:
		_rotate_dismissed = false

	if not _is_touch_mode:
		# Desktop layout — preserved 100% verbatim
		if _touch_controls != null:
			_touch_controls.visible = false
		if _mobile_action_bar != null:
			_mobile_action_bar.visible = false
		if _mobile_action_spacer != null:
			_mobile_action_spacer.visible = false
		if _keybind_pill != null:
			_keybind_pill.visible = true
		if _top_center != null:
			_top_center.pivot_offset = Vector2(210.0, 0.0)
			_top_center.scale = Vector2.ONE
			_top_center.offset_left = -210.0
			_top_center.offset_top = 14.0
			_top_center.offset_right = 210.0
			_top_center.offset_bottom = 112.0
		if _top_right != null:
			_top_right.pivot_offset = Vector2(258.0, 0.0)
			_top_right.scale = Vector2.ONE
			_top_right.offset_left = -272.0
			_top_right.offset_top = 14.0
			_top_right.offset_right = -14.0
			_top_right.offset_bottom = 190.0
		if _bottom_left != null:
			_bottom_left.pivot_offset = Vector2.ZERO
			_bottom_left.scale = Vector2.ONE
			_bottom_left.anchor_top = 1.0
			_bottom_left.anchor_bottom = 1.0
			_bottom_left.offset_left = 16.0
			_bottom_left.offset_top = -222.0
			_bottom_left.offset_right = 460.0
			_bottom_left.offset_bottom = -14.0
			_bottom_left.grow_vertical = Control.GROW_DIRECTION_BEGIN
			_bottom_left.alignment = BoxContainer.ALIGNMENT_END
			if _star_shield_banner != null and _status_card != null:
				_bottom_left.move_child(_star_shield_banner, 0)
		_layout_weapon_modals(vp_size)
		_update_touch_controls_enabled()
		return

	# Touch mode — responsive Phone (< 1000px) vs Tablet/iPad (>= 1000px), plus narrow portrait stack
	var is_phone := vp_size.x < 1000.0
	var is_narrow_portrait := is_portrait and vp_size.x < 680.0
	if _touch_controls != null:
		_touch_controls.visible = true
		_touch_controls.set_safe_margins(safe_l, safe_t, safe_r, safe_b)
	if _keybind_pill != null:
		_keybind_pill.visible = false

	var btn_h := 38.0 if is_phone else 42.0
	var mode_w := 116.0 if is_phone else 136.0
	var ars_w := 108.0 if is_phone else 128.0
	var btn_font := 13 if is_phone else 14

	if is_narrow_portrait:
		var tc_p_scale := clampf((vp_size.x - 16.0) / 420.0, 0.56, 0.90)
		if _top_center != null:
			_top_center.pivot_offset = Vector2(210.0, 0.0)
			_top_center.scale = Vector2(tc_p_scale, tc_p_scale)
			_top_center.offset_left = -210.0
			_top_center.offset_top = safe_t + 6.0
			_top_center.offset_right = 210.0
			_top_center.offset_bottom = _top_center.offset_top + 140.0

		var p_bar_top := safe_t + 54.0 * tc_p_scale + 10.0
		if _mobile_action_bar != null:
			_mobile_action_bar.visible = true
			if _mobile_mode_btn != null:
				_mobile_mode_btn.custom_minimum_size = Vector2(mode_w, btn_h)
				_mobile_mode_btn.add_theme_font_size_override("font_size", btn_font)
			if _mobile_arsenal_btn != null:
				_mobile_arsenal_btn.custom_minimum_size = Vector2(ars_w, btn_h)
				_mobile_arsenal_btn.add_theme_font_size_override("font_size", btn_font)
			var p_bar_half_w := (mode_w + ars_w + 16.0) * 0.5
			_mobile_action_bar.offset_left = -p_bar_half_w
			_mobile_action_bar.offset_right = p_bar_half_w
			_mobile_action_bar.offset_top = p_bar_top
			_mobile_action_bar.offset_bottom = p_bar_top + btn_h
		if _mobile_action_spacer != null:
			_mobile_action_spacer.visible = true
			_mobile_action_spacer.custom_minimum_size = Vector2(0.0, 58.0)

		var row_top := p_bar_top + btn_h + 8.0
		if _bottom_left != null:
			_bottom_left.pivot_offset = Vector2.ZERO
			_bottom_left.scale = Vector2(0.54, 0.54)
			_bottom_left.anchor_top = 0.0
			_bottom_left.anchor_bottom = 0.0
			_bottom_left.offset_left = safe_l + 6.0
			_bottom_left.offset_top = row_top
			_bottom_left.offset_right = _bottom_left.offset_left + 340.0
			_bottom_left.offset_bottom = _bottom_left.offset_top + 220.0
			_bottom_left.grow_vertical = Control.GROW_DIRECTION_END
			_bottom_left.alignment = BoxContainer.ALIGNMENT_BEGIN
			if _star_shield_banner != null and _status_card != null:
				_bottom_left.move_child(_status_card, 0)

		if _top_right != null:
			_top_right.pivot_offset = Vector2(258.0, 0.0)
			_top_right.scale = Vector2(0.50, 0.50)
			var p_margin_r := safe_r + 6.0
			_top_right.offset_right = -p_margin_r
			_top_right.offset_left = -p_margin_r - 258.0
			_top_right.offset_top = row_top
			_top_right.offset_bottom = _top_right.offset_top + 176.0
	else:
		# Move StatusCard (+ StarShieldBanner below it) cleanly to Top-Left
		if _bottom_left != null:
			var bl_scale := 0.66 if is_phone else 0.84
			_bottom_left.pivot_offset = Vector2.ZERO
			_bottom_left.scale = Vector2(bl_scale, bl_scale)
			_bottom_left.anchor_top = 0.0
			_bottom_left.anchor_bottom = 0.0
			_bottom_left.offset_left = safe_l + (8.0 if is_phone else 14.0)
			_bottom_left.offset_top = safe_t + (6.0 if is_phone else 14.0)
			_bottom_left.offset_right = _bottom_left.offset_left + 340.0
			_bottom_left.offset_bottom = _bottom_left.offset_top + 220.0
			_bottom_left.grow_vertical = Control.GROW_DIRECTION_END
			_bottom_left.alignment = BoxContainer.ALIGNMENT_BEGIN
			if _star_shield_banner != null and _status_card != null:
				_bottom_left.move_child(_status_card, 0)

		# Top-Center Scoreboard scaled neatly for phone width
		if _top_center != null:
			var tc_scale := 0.76 if is_phone else 0.96
			_top_center.pivot_offset = Vector2(210.0, 0.0)
			_top_center.scale = Vector2(tc_scale, tc_scale)
			_top_center.offset_left = -210.0
			_top_center.offset_top = safe_t + (6.0 if is_phone else 14.0)
			_top_center.offset_right = 210.0
			_top_center.offset_bottom = _top_center.offset_top + 140.0

		# Prominent unscaled MobileActionBar centered right beneath Scoreboard
		if _mobile_action_bar != null:
			_mobile_action_bar.visible = true
			var bar_top := safe_t + (54.0 if is_phone else 74.0)
			if _mobile_mode_btn != null:
				_mobile_mode_btn.custom_minimum_size = Vector2(mode_w, btn_h)
				_mobile_mode_btn.add_theme_font_size_override("font_size", btn_font)
			if _mobile_arsenal_btn != null:
				_mobile_arsenal_btn.custom_minimum_size = Vector2(ars_w, btn_h)
				_mobile_arsenal_btn.add_theme_font_size_override("font_size", btn_font)
			var bar_half_w := (mode_w + ars_w + 16.0) * 0.5
			_mobile_action_bar.offset_left = -bar_half_w
			_mobile_action_bar.offset_right = bar_half_w
			_mobile_action_bar.offset_top = bar_top
			_mobile_action_bar.offset_bottom = bar_top + btn_h
		if _mobile_action_spacer != null:
			_mobile_action_spacer.visible = true
			_mobile_action_spacer.custom_minimum_size = Vector2(0.0, 58.0 if is_phone else 56.0)

		# Top-Right Minimap Frame scaled neatly to avoid any overlap
		if _top_right != null:
			var tr_scale := 0.72 if is_phone else 0.88
			_top_right.pivot_offset = Vector2(258.0, 0.0)
			_top_right.scale = Vector2(tr_scale, tr_scale)
			var margin_r := safe_r + (8.0 if is_phone else 14.0)
			_top_right.offset_right = -margin_r
			_top_right.offset_left = -margin_r - 258.0
			_top_right.offset_top = safe_t + (6.0 if is_phone else 14.0)
			_top_right.offset_bottom = _top_right.offset_top + 176.0

	_layout_weapon_modals(vp_size)
	_update_touch_controls_enabled()


func _layout_weapon_modals(vp_size: Vector2) -> void:
	# Always use 4x1 row on landscape screens (covers iPhone 844x390, iPad 1180x820, Desktop 1600x900)
	var is_landscape := vp_size.x >= 600.0 and vp_size.x > vp_size.y
	var cols := 4 if is_landscape else 2
	if _weapon_grid != null:
		_weapon_grid.columns = cols
	if _arsenal_grid != null:
		_arsenal_grid.columns = cols
	if _mode_grid != null:
		_mode_grid.columns = cols
	if _start_mode_grid != null:
		_start_mode_grid.columns = cols

	if _end_card != null:
		_fit_modal_card(_end_card, 772.0 if is_landscape else 420.0, 410.0 if is_landscape else 460.0, vp_size)
	if _arsenal_card != null:
		_fit_modal_card(_arsenal_card, 760.0 if is_landscape else 420.0, 310.0 if is_landscape else 376.0, vp_size)
	if _mode_card != null:
		_fit_modal_card(_mode_card, 780.0 if is_landscape else 424.0, 336.0 if is_landscape else 392.0, vp_size)
	if _mobile_start_card != null:
		_fit_modal_card(_mobile_start_card, 720.0 if is_landscape else 420.0, 296.0 if is_landscape else 376.0, vp_size)


func _fit_modal_card(card: PanelContainer, nat_w: float, nat_h: float, vp_size: Vector2) -> void:
	var half_w := nat_w * 0.5
	var half_h := nat_h * 0.5
	card.offset_left = -half_w
	card.offset_right = half_w
	card.offset_top = -half_h
	card.offset_bottom = half_h
	card.pivot_offset = Vector2(half_w, half_h)
	var fit := minf(1.0, minf((vp_size.x - 24.0) / maxf(1.0, nat_w), (vp_size.y - 20.0) / maxf(1.0, nat_h)))
	card.scale = Vector2(fit, fit)


func _update_touch_controls_enabled() -> void:
	if _touch_controls == null:
		return
	var blocked := (
		_match_ended
		or is_arsenal_open()
		or is_mode_select_open()
		or (_rotate_overlay != null and _rotate_overlay.visible)
		or (_mobile_start_overlay != null and _mobile_start_overlay.visible)
	)
	_touch_controls.set_controls_enabled(_is_touch_mode and not blocked)


func open_mode_select() -> void:
	if _mode_select_overlay == null:
		return
	if _arsenal_overlay != null:
		_arsenal_overlay.visible = false
	if is_instance_valid(_game_manager) and _game_manager.has_method("get_team_size"):
		_current_team_size = int(_game_manager.call("get_team_size"))
	_rebuild_mode_ui(_current_team_size)
	var vp := get_viewport()
	if vp != null:
		_layout_weapon_modals(vp.get_visible_rect().size)
	_mode_select_overlay.visible = true
	_update_touch_controls_enabled()


func close_mode_select() -> void:
	if _mode_select_overlay != null and _mode_select_overlay.visible:
		AudioManager.play_ui_click()
		_mode_select_overlay.visible = false
		_update_touch_controls_enabled()


func is_mode_select_open() -> bool:
	return _mode_select_overlay != null and _mode_select_overlay.visible


func get_mode_card_count() -> int:
	return _mode_grid.get_child_count() if _mode_grid != null else 0


func _on_mode_btn_pressed() -> void:
	AudioManager.play_ui_click()
	if is_mode_select_open():
		close_mode_select()
	else:
		open_mode_select()


func _on_team_size_changed(team_size: int) -> void:
	_current_team_size = team_size
	_rebuild_mode_ui(_current_team_size)


func _rebuild_mode_ui(active_size: int) -> void:
	var mode_colors: Dictionary = {
		2: Color("#38BDF8"),
		3: Color("#4ADE80"),
		4: Color("#FFD41F"),
		5: Color("#FB7185"),
	}
	var mode_labels: Dictionary = {
		2: "DUEL",
		3: "SKIRMISH",
		4: "CLASSIC",
		5: "CHAOS",
	}
	var mode_subs: Dictionary = {
		2: "Fast 1v1 + 1 Bot · Tight Tactical",
		3: "Balanced 6-Player Action",
		4: "Standard Speedball Arena",
		5: "All-Out 10-Player Paint War",
	}

	if _mode_pill_btn != null:
		_mode_pill_btn.text = "%dv%d" % [active_size, active_size]
		var pill_col: Color = mode_colors.get(active_size, Color("#FFD41F"))
		_mode_pill_btn.add_theme_color_override("font_color", pill_col)
	if _mobile_mode_btn != null:
		_mobile_mode_btn.text = "MODE: %dv%d" % [active_size, active_size]
		var m_col: Color = mode_colors.get(active_size, Color("#FFD41F"))
		_mobile_mode_btn.add_theme_color_override("font_color", m_col)
		var m_sb := _mobile_mode_btn.get_theme_stylebox("normal") as StyleBoxFlat
		if m_sb != null:
			var dup := m_sb.duplicate() as StyleBoxFlat
			dup.border_color = Color(m_col.r, m_col.g, m_col.b, 0.78)
			_mobile_mode_btn.add_theme_stylebox_override("normal", dup)

	_rebuild_start_mode_buttons()

	if _mode_grid == null:
		return
	for child in _mode_grid.get_children():
		_mode_grid.remove_child(child)
		child.queue_free()

	var sizes: Array[int] = [2, 3, 4, 5]
	for sz in sizes:
		var is_active := sz == active_size
		var accent: Color = mode_colors.get(sz, Color("#FFD41F"))
		var label_name := str(mode_labels.get(sz, "CLASSIC"))
		var sub_text := str(mode_subs.get(sz, ""))

		var card := PanelContainer.new()
		card.custom_minimum_size = Vector2(168, 138)
		var card_sb := StyleBoxFlat.new()
		card_sb.set_corner_radius_all(12)
		card_sb.set_border_width_all(2 if is_active else 1)
		card_sb.content_margin_left = 12
		card_sb.content_margin_top = 10
		card_sb.content_margin_right = 12
		card_sb.content_margin_bottom = 10
		if is_active:
			card_sb.bg_color = Color(accent.r * 0.14, accent.g * 0.14, accent.b * 0.16, 0.96)
			card_sb.border_color = accent
		else:
			card_sb.bg_color = Color(0.08, 0.11, 0.16, 0.92)
			card_sb.border_color = Color(accent.r, accent.g, accent.b, 0.42)
		card.add_theme_stylebox_override("panel", card_sb)

		var vbox := VBoxContainer.new()
		vbox.add_theme_constant_override("separation", 5)
		vbox.alignment = BoxContainer.ALIGNMENT_CENTER
		card.add_child(vbox)

		var size_lbl := Label.new()
		size_lbl.text = "%dv%d" % [sz, sz]
		size_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		size_lbl.add_theme_font_size_override("font_size", 24)
		size_lbl.add_theme_color_override("font_color", accent)
		vbox.add_child(size_lbl)

		var name_lbl := Label.new()
		name_lbl.text = label_name
		name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		name_lbl.add_theme_font_size_override("font_size", 13)
		name_lbl.add_theme_color_override("font_color", Color("#F8FAFC"))
		vbox.add_child(name_lbl)

		var sub_lbl := Label.new()
		sub_lbl.text = sub_text
		sub_lbl.custom_minimum_size = Vector2(140, 28)
		sub_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		sub_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		sub_lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
		sub_lbl.add_theme_font_size_override("font_size", 10)
		sub_lbl.add_theme_color_override("font_color", Color(0.76, 0.84, 0.92))
		vbox.add_child(sub_lbl)

		var btn := Button.new()
		btn.custom_minimum_size = Vector2(0, 30)
		btn.focus_mode = Control.FOCUS_NONE
		btn.add_theme_font_size_override("font_size", 11)
		var btn_sb := StyleBoxFlat.new()
		btn_sb.set_corner_radius_all(6)
		btn_sb.set_border_width_all(1)
		btn_sb.border_color = accent
		if is_active:
			btn.text = "ACTIVE ✓"
			btn_sb.bg_color = Color(accent.r * 0.25, accent.g * 0.25, accent.b * 0.28, 0.95)
			btn.add_theme_color_override("font_color", accent)
		else:
			btn.text = "PLAY %dV%d" % [sz, sz]
			btn_sb.bg_color = Color(0.10, 0.42, 0.82, 0.95)
			btn.add_theme_color_override("font_color", Color.WHITE)
		btn.add_theme_stylebox_override("normal", btn_sb)
		btn.add_theme_stylebox_override("hover", btn_sb)
		btn.add_theme_stylebox_override("pressed", btn_sb)
		var target_sz := sz
		btn.pressed.connect(func() -> void:
			AudioManager.play_ui_click()
			_current_team_size = target_sz
			_rebuild_mode_ui(_current_team_size)
			if _mode_select_overlay != null:
				_mode_select_overlay.visible = false
			if is_instance_valid(_game_manager):
				if _game_manager.has_method("start_match_with_mode"):
					_game_manager.call("start_match_with_mode", target_sz)
				elif _game_manager.has_method("set_team_size"):
					_game_manager.call("set_team_size", target_sz, true)
			_update_touch_controls_enabled()
		)
		vbox.add_child(btn)
		_mode_grid.add_child(card)


func _rebuild_start_mode_buttons() -> void:
	if _start_mode_grid == null:
		return
	for child in _start_mode_grid.get_children():
		_start_mode_grid.remove_child(child)
		child.queue_free()

	var mode_colors: Dictionary = {
		2: Color("#38BDF8"),
		3: Color("#4ADE80"),
		4: Color("#FFD41F"),
		5: Color("#FB7185"),
	}
	var mode_labels: Dictionary = {
		2: "DUEL",
		3: "SKIRMISH",
		4: "CLASSIC",
		5: "CHAOS",
	}
	var sizes: Array[int] = [2, 3, 4, 5]
	for sz in sizes:
		var is_sel := sz == _pending_start_mode
		var accent: Color = mode_colors.get(sz, Color("#FFD41F"))
		var btn := Button.new()
		btn.custom_minimum_size = Vector2(150, 74)
		btn.focus_mode = Control.FOCUS_NONE
		btn.text = "%dv%d\n%s" % [sz, sz, str(mode_labels.get(sz, "CLASSIC"))]
		btn.add_theme_font_size_override("font_size", 16)
		var sb := StyleBoxFlat.new()
		sb.set_corner_radius_all(12)
		sb.set_border_width_all(3 if is_sel else 1)
		sb.border_color = accent if is_sel else Color(accent.r, accent.g, accent.b, 0.45)
		sb.bg_color = Color(accent.r * 0.18, accent.g * 0.18, accent.b * 0.22, 0.96) if is_sel else Color(0.08, 0.11, 0.16, 0.92)
		btn.add_theme_stylebox_override("normal", sb)
		btn.add_theme_stylebox_override("hover", sb)
		btn.add_theme_stylebox_override("pressed", sb)
		btn.add_theme_color_override("font_color", accent if is_sel else Color("#F8FAFC"))
		var target_sz := sz
		btn.pressed.connect(func() -> void:
			AudioManager.play_ui_click()
			_pending_start_mode = target_sz
			_rebuild_start_mode_buttons()
		)
		_start_mode_grid.add_child(btn)


func open_arsenal() -> void:
	if _arsenal_overlay == null or _match_ended:
		return
	if is_instance_valid(_game_manager) and _game_manager.has_method("get_progression_snapshot"):
		var snap: Variant = _game_manager.call("get_progression_snapshot")
		if snap is Dictionary:
			_last_progression_snapshot = snap
	_rebuild_weapon_ui(_last_progression_snapshot)
	var vp := get_viewport()
	if vp != null:
		_layout_weapon_modals(vp.get_visible_rect().size)
	_arsenal_overlay.visible = true
	_update_touch_controls_enabled()


func close_arsenal() -> void:
	if _arsenal_overlay != null and _arsenal_overlay.visible:
		AudioManager.play_ui_click()
		_arsenal_overlay.visible = false
		_update_touch_controls_enabled()


func is_arsenal_open() -> bool:
	return _arsenal_overlay != null and _arsenal_overlay.visible


func get_weapon_card_count() -> int:
	return _weapon_grid.get_child_count() if _weapon_grid != null else 0


func _on_arsenal_btn_pressed() -> void:
	AudioManager.play_ui_click()
	if is_arsenal_open():
		close_arsenal()
	else:
		open_arsenal()


func _on_progression_updated(snapshot: Dictionary) -> void:
	_last_progression_snapshot = snapshot.duplicate(true)
	_rebuild_weapon_ui(_last_progression_snapshot)


func _on_weapon_changed(weapon_id: String, weapon_cfg: Dictionary) -> void:
	var short_name := str(weapon_cfg.get("short_name", weapon_id.to_upper()))
	var accent: Color = weapon_cfg.get("accent_color", Color("#38BDF8"))
	if _weapon_badge_label != null:
		_weapon_badge_label.text = short_name
		_weapon_badge_label.add_theme_color_override("font_color", accent)
	if _weapon_dot != null:
		_weapon_dot.color = accent
	if _mobile_arsenal_btn != null:
		_mobile_arsenal_btn.add_theme_color_override("font_color", accent)
		var ma_sb := _mobile_arsenal_btn.get_theme_stylebox("normal") as StyleBoxFlat
		if ma_sb != null:
			var dup := ma_sb.duplicate() as StyleBoxFlat
			dup.border_color = Color(accent.r, accent.g, accent.b, 0.78)
			_mobile_arsenal_btn.add_theme_stylebox_override("normal", dup)
	_last_progression_snapshot["equipped"] = weapon_id
	_rebuild_weapon_ui(_last_progression_snapshot)


func _rebuild_weapon_ui(snapshot: Dictionary) -> void:
	var wins := int(snapshot.get("total_wins", 0))
	var unlocked: Array = snapshot.get("unlocked", ["starter_carbine"])
	var equipped := str(snapshot.get("equipped", "starter_carbine"))
	var newly: Array = snapshot.get("newly_unlocked", [])
	var unlocks_enforced := bool(snapshot.get("unlocks_enforced", GameConstants.WEAPON_UNLOCKS_ENFORCED))

	if _end_wins_label != null:
		if unlocks_enforced:
			_end_wins_label.text = "WINS: %d" % wins
			_end_wins_label.add_theme_color_override("font_color", Color(1.0, 0.84, 0.25, 1.0))
		else:
			_end_wins_label.text = "FREE TEST MODE • PRESS 1–4 TO SWAP"
			_end_wins_label.add_theme_color_override("font_color", Color("#22D3EE"))
	if _arsenal_wins_label != null:
		if unlocks_enforced:
			_arsenal_wins_label.text = "WINS: %d" % wins
			_arsenal_wins_label.add_theme_color_override("font_color", Color(1.0, 0.84, 0.25, 1.0))
		else:
			_arsenal_wins_label.text = "FREE TEST MODE • PRESS 1–4 TO SWAP"
			_arsenal_wins_label.add_theme_color_override("font_color", Color("#22D3EE"))

	var eq_cfg := GameConstants.get_weapon_config(equipped)
	if _weapon_badge_label != null:
		var eq_accent: Color = eq_cfg.get("accent_color", Color("#38BDF8"))
		_weapon_badge_label.text = str(eq_cfg.get("short_name", "T1 CARBINE"))
		_weapon_badge_label.add_theme_color_override("font_color", eq_accent)
		if _weapon_dot != null:
			_weapon_dot.color = eq_accent
		if _mobile_arsenal_btn != null:
			_mobile_arsenal_btn.add_theme_color_override("font_color", eq_accent)

	if _unlock_banner != null and _unlock_label != null:
		if unlocks_enforced and not newly.is_empty():
			var names: PackedStringArray = []
			for nid in newly:
				var ncfg := GameConstants.get_weapon_config(str(nid))
				names.append(str(ncfg.get("name", str(nid))).to_upper())
			_unlock_label.text = "★ NEW WEAPON UNLOCKED: %s! ★" % ", ".join(names)
			_unlock_banner.visible = true
		else:
			_unlock_banner.visible = false

	_populate_weapon_grid(_weapon_grid, unlocked, equipped, unlocks_enforced)
	_populate_weapon_grid(_arsenal_grid, unlocked, equipped, unlocks_enforced)


func _populate_weapon_grid(grid: GridContainer, unlocked: Array, equipped: String, unlocks_enforced: bool) -> void:
	if grid == null:
		return
	for child in grid.get_children():
		grid.remove_child(child)
		child.queue_free()

	for wid_str in GameConstants.WEAPON_ORDER:
		var wid := str(wid_str)
		var cfg := GameConstants.get_weapon_config(wid)
		var is_unlocked := (not unlocks_enforced) or unlocked.has(wid) or int(cfg.get("unlock_wins", 0)) == 0
		var is_equipped := wid == equipped
		var accent: Color = cfg.get("accent_color", Color("#38BDF8"))
		var tier := int(cfg.get("tier", 1))
		var req_wins := int(cfg.get("unlock_wins", 0))

		var card := PanelContainer.new()
		card.custom_minimum_size = Vector2(166, 128)
		var card_sb := StyleBoxFlat.new()
		card_sb.set_corner_radius_all(10)
		card_sb.set_border_width_all(2 if is_equipped else 1)
		card_sb.content_margin_left = 10
		card_sb.content_margin_top = 8
		card_sb.content_margin_right = 10
		card_sb.content_margin_bottom = 8
		if is_equipped:
			card_sb.bg_color = Color(accent.r * 0.14, accent.g * 0.14, accent.b * 0.16, 0.96)
			card_sb.border_color = accent
		elif is_unlocked:
			card_sb.bg_color = Color(0.08, 0.11, 0.16, 0.92)
			card_sb.border_color = Color(accent.r, accent.g, accent.b, 0.45)
		else:
			card_sb.bg_color = Color(0.05, 0.06, 0.09, 0.85)
			card_sb.border_color = Color(1, 1, 1, 0.12)
		card.add_theme_stylebox_override("panel", card_sb)

		var vbox := VBoxContainer.new()
		vbox.add_theme_constant_override("separation", 5)
		card.add_child(vbox)

		# Tier pill
		var tier_lbl := Label.new()
		tier_lbl.text = "TIER %d" % tier
		tier_lbl.add_theme_font_size_override("font_size", 10)
		tier_lbl.add_theme_color_override("font_color", accent if is_unlocked else Color(0.55, 0.60, 0.68))
		vbox.add_child(tier_lbl)

		# Weapon Name w/ [1]..[4] shortcut prefix
		var name_lbl := Label.new()
		name_lbl.text = "[%d] %s" % [tier, str(cfg.get("name", wid))]
		name_lbl.add_theme_font_size_override("font_size", 13)
		name_lbl.add_theme_color_override("font_color", Color("#F8FAFC") if is_unlocked else Color(0.58, 0.63, 0.70))
		vbox.add_child(name_lbl)

		# Stat Summary
		var stat_lbl := Label.new()
		stat_lbl.text = str(cfg.get("stat_summary", ""))
		stat_lbl.custom_minimum_size = Vector2(140, 28)
		stat_lbl.add_theme_font_size_override("font_size", 10)
		stat_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		stat_lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
		stat_lbl.add_theme_color_override("font_color", Color(0.76, 0.84, 0.92) if is_unlocked else Color(0.42, 0.47, 0.54))
		vbox.add_child(stat_lbl)

		# Action button
		var btn := Button.new()
		btn.custom_minimum_size = Vector2(0, 28)
		btn.focus_mode = Control.FOCUS_NONE
		btn.add_theme_font_size_override("font_size", 11)
		var btn_sb := StyleBoxFlat.new()
		btn_sb.set_corner_radius_all(6)
		if is_equipped:
			btn.text = "EQUIPPED ✓"
			btn.disabled = true
			btn_sb.bg_color = Color(accent.r * 0.25, accent.g * 0.25, accent.b * 0.28, 0.95)
			btn_sb.border_color = accent
			btn_sb.set_border_width_all(1)
			btn.add_theme_color_override("font_disabled_color", accent)
		elif is_unlocked:
			btn.text = "SELECT"
			btn_sb.bg_color = Color(0.10, 0.46, 0.88, 0.95)
			btn_sb.border_color = accent
			btn_sb.set_border_width_all(1)
			btn.add_theme_color_override("font_color", Color.WHITE)
		else:
			btn.text = "LOCKED · %d %s" % [req_wins, "WIN" if req_wins == 1 else "WINS"]
			btn_sb.bg_color = Color(0.12, 0.13, 0.16, 0.85)
			btn_sb.border_color = Color(1, 1, 1, 0.14)
			btn_sb.set_border_width_all(1)
			btn.add_theme_color_override("font_color", Color(0.62, 0.66, 0.72))
		btn.add_theme_stylebox_override("normal", btn_sb)
		btn.add_theme_stylebox_override("hover", btn_sb)
		btn.add_theme_stylebox_override("pressed", btn_sb)
		btn.add_theme_stylebox_override("disabled", btn_sb)

		var target_id := wid
		btn.pressed.connect(func() -> void:
			if is_instance_valid(_game_manager) and _game_manager.has_method("try_select_player_weapon"):
				_game_manager.call("try_select_player_weapon", target_id)
		)
		vbox.add_child(btn)
		grid.add_child(card)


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
