extends Node
## Procedural 16-bit PCM WAV audio synthesizer & pooled 2D/3D SFX manager.
## Registered as Autoload singleton `AudioManager`.
## Safe under `--headless` (Dummy audio driver).

const SAMPLE_RATE := 44100
const POOL_3D_SIZE := 16
const POOL_2D_SIZE := 8

const SFX_PAINTBALL_SHOT := &"paintball_shot"
const SFX_SPLAT_IMPACT := &"splat_impact"
const SFX_HIT_CONFIRM := &"hit_confirm"
const SFX_DASH := &"dash"
const SFX_RELOAD := &"reload"
const SFX_TAG_OUT := &"tag_out"
const SFX_PLAYER_TAG_OUT := &"player_tag_out"
const SFX_FLAG_PICKUP := &"flag_pickup"
const SFX_FLAG_RETURN := &"flag_return"
const SFX_FLAG_CAPTURE := &"flag_capture"
const SFX_MATCH_WIN := &"match_win"
const SFX_MATCH_LOSE := &"match_lose"
const SFX_UI_CLICK := &"ui_click"
const SFX_HEAL_PICKUP := &"heal_pickup"
const SFX_STAR_SPAWN := &"star_spawn"
const SFX_STAR_PICKUP := &"star_pickup"
const SFX_SHOT_SMG := &"shot_smg"
const SFX_SHOT_SHOTGUN := &"shot_shotgun"
const SFX_SHOT_RAILGUN := &"shot_railgun"
const SFX_WEAPON_UNLOCK := &"weapon_unlock"
const SFX_WEAPON_LOCKED := &"weapon_locked"

var _streams: Dictionary = {}
var _players_3d: Array[AudioStreamPlayer3D] = []
var _players_2d: Array[AudioStreamPlayer] = []
var _next_3d_index := 0
var _next_2d_index := 0
var _sfx_volume_db := -4.0
var _muted := false
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	_create_audio_pools()
	_synthesize_default_streams()


func _exit_tree() -> void:
	for p3d in _players_3d:
		if is_instance_valid(p3d):
			p3d.stop()
			p3d.stream = null
	for p2d in _players_2d:
		if is_instance_valid(p2d):
			p2d.stop()
			p2d.stream = null
	_players_3d.clear()
	_players_2d.clear()
	_streams.clear()


func _create_audio_pools() -> void:
	for i in POOL_3D_SIZE:
		var p3d := AudioStreamPlayer3D.new()
		p3d.name = "SFX3D_%d" % i
		p3d.max_distance = 58.0
		p3d.unit_size = 10.0
		p3d.volume_db = _sfx_volume_db
		p3d.bus = &"Master"
		add_child(p3d)
		_players_3d.append(p3d)

	for i in POOL_2D_SIZE:
		var p2d := AudioStreamPlayer.new()
		p2d.name = "SFX2D_%d" % i
		p2d.volume_db = _sfx_volume_db
		p2d.bus = &"Master"
		add_child(p2d)
		_players_2d.append(p2d)


# ---------------------------------------------------------------------------
# Public Playback API (Interface Contract)
# ---------------------------------------------------------------------------

func play_paintball_shot(world_pos: Vector3, pitch_jitter: float = 0.08) -> void:
	_play_3d(SFX_PAINTBALL_SHOT, world_pos, -2.0, 1.0 + _rng.randf_range(-pitch_jitter, pitch_jitter))


func play_splat_impact(world_pos: Vector3, pitch_jitter: float = 0.12) -> void:
	_play_3d(SFX_SPLAT_IMPACT, world_pos, -3.5, 1.0 + _rng.randf_range(-pitch_jitter, pitch_jitter))


func play_hit_confirm() -> void:
	_play_2d(SFX_HIT_CONFIRM, -4.0, 1.0 + _rng.randf_range(-0.03, 0.04))


func play_dash(world_pos: Vector3) -> void:
	_play_3d(SFX_DASH, world_pos, -3.0, _rng.randf_range(0.95, 1.08))


func play_reload(world_pos: Vector3) -> void:
	_play_3d(SFX_RELOAD, world_pos, -2.5, _rng.randf_range(0.96, 1.04))


func play_tag_out(is_player: bool, world_pos: Vector3 = Vector3.ZERO) -> void:
	if is_player:
		_play_2d(SFX_PLAYER_TAG_OUT, 0.5, 1.0)
	else:
		_play_3d(SFX_TAG_OUT, world_pos, 0.0, _rng.randf_range(0.94, 1.06))


func play_flag_pickup(team: int) -> void:
	var pitch := 1.04 if team == GameConstants.Team.AZURE else 0.94
	_play_2d(SFX_FLAG_PICKUP, -1.0, pitch)


func play_flag_return(team: int) -> void:
	var pitch := 1.02 if team == GameConstants.Team.AZURE else 0.96
	_play_2d(SFX_FLAG_RETURN, -1.5, pitch)


func play_flag_capture(team: int) -> void:
	var pitch := 1.03 if team == GameConstants.Team.AZURE else 0.92
	_play_2d(SFX_FLAG_CAPTURE, 0.5, pitch)


func play_match_end(victory: bool) -> void:
	_play_2d(SFX_MATCH_WIN if victory else SFX_MATCH_LOSE, 1.0, 1.0)


func play_ui_click() -> void:
	_play_2d(SFX_UI_CLICK, -6.0, _rng.randf_range(0.98, 1.03))


func play_heal_pickup(world_pos: Vector3) -> void:
	_play_3d(SFX_HEAL_PICKUP, world_pos, -1.0, _rng.randf_range(0.98, 1.04))


func play_star_spawn() -> void:
	_play_2d(SFX_STAR_SPAWN, -0.5, 1.0)


func play_star_pickup() -> void:
	_play_2d(SFX_STAR_PICKUP, 0.5, 1.0)


func play_weapon_shot(world_pos: Vector3, profile: StringName = &"carbine") -> void:
	match profile:
		&"smg":
			_play_3d(SFX_SHOT_SMG, world_pos, -2.5, 1.0 + _rng.randf_range(-0.06, 0.08))
		&"shotgun":
			_play_3d(SFX_SHOT_SHOTGUN, world_pos, 0.5, 1.0 + _rng.randf_range(-0.05, 0.05))
		&"railgun":
			_play_3d(SFX_SHOT_RAILGUN, world_pos, 0.8, 1.0 + _rng.randf_range(-0.03, 0.04))
		_:
			_play_3d(SFX_PAINTBALL_SHOT, world_pos, -2.0, 1.0 + _rng.randf_range(-0.08, 0.08))


func play_weapon_unlock() -> void:
	_play_2d(SFX_WEAPON_UNLOCK, 0.8, 1.0)


func play_weapon_locked() -> void:
	_play_2d(SFX_WEAPON_LOCKED, -4.0, 1.0)


func set_muted(muted: bool) -> void:
	_muted = muted


func is_muted() -> bool:
	return _muted


func set_sfx_volume_db(volume_db: float) -> void:
	_sfx_volume_db = volume_db
	for p3d in _players_3d:
		p3d.volume_db = _sfx_volume_db
	for p2d in _players_2d:
		p2d.volume_db = _sfx_volume_db


func register_stream(sfx_id: StringName, stream: AudioStream) -> void:
	if stream != null:
		_streams[sfx_id] = stream


func get_stream(sfx_id: StringName) -> AudioStream:
	return _streams.get(sfx_id, null)


func build_wav_16bit_mono(samples: PackedFloat32Array, sample_rate: int = SAMPLE_RATE) -> AudioStreamWAV:
	var byte_data := PackedByteArray()
	byte_data.resize(samples.size() * 2)
	for i in samples.size():
		var clamped := clampf(samples[i], -1.0, 1.0)
		var int_val := int(round(clamped * 32767.0))
		byte_data.encode_s16(i * 2, int_val)
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = sample_rate
	wav.stereo = false
	wav.data = byte_data
	return wav


# ---------------------------------------------------------------------------
# Internal Pooled Playback
# ---------------------------------------------------------------------------

func _play_3d(sfx_id: StringName, world_pos: Vector3, vol_offset_db: float, pitch: float) -> void:
	if _muted or _players_3d.is_empty():
		return
	var stream: AudioStream = _streams.get(sfx_id, null)
	if stream == null:
		return
	var player := _players_3d[_next_3d_index]
	_next_3d_index = (_next_3d_index + 1) % _players_3d.size()
	player.global_position = world_pos
	player.stream = stream
	player.volume_db = _sfx_volume_db + vol_offset_db
	player.pitch_scale = pitch
	player.play()


func _play_2d(sfx_id: StringName, vol_offset_db: float, pitch: float) -> void:
	if _muted or _players_2d.is_empty():
		return
	var stream: AudioStream = _streams.get(sfx_id, null)
	if stream == null:
		return
	var player := _players_2d[_next_2d_index]
	_next_2d_index = (_next_2d_index + 1) % _players_2d.size()
	player.stream = stream
	player.volume_db = _sfx_volume_db + vol_offset_db
	player.pitch_scale = pitch
	player.play()


# ---------------------------------------------------------------------------
# Procedural SFX Synthesis (punched-up competitive arcade audio)
# ---------------------------------------------------------------------------

func _synthesize_default_streams() -> void:
	_streams[SFX_PAINTBALL_SHOT] = build_wav_16bit_mono(_gen_pneumatic_pop(0.095))
	_streams[SFX_SPLAT_IMPACT] = build_wav_16bit_mono(_gen_wet_splat(0.135))
	_streams[SFX_HIT_CONFIRM] = build_wav_16bit_mono(_gen_hit_tick(0.068))
	_streams[SFX_DASH] = build_wav_16bit_mono(_gen_air_whoosh(0.19))
	_streams[SFX_RELOAD] = build_wav_16bit_mono(_gen_reload_click(0.26))
	_streams[SFX_TAG_OUT] = build_wav_16bit_mono(_gen_tag_buzz(0.32, false))
	_streams[SFX_PLAYER_TAG_OUT] = build_wav_16bit_mono(_gen_tag_buzz(0.46, true))
	_streams[SFX_FLAG_PICKUP] = build_wav_16bit_mono(_gen_brass_fanfare([523.25, 659.25, 783.99], 0.08, 0.44))
	_streams[SFX_FLAG_RETURN] = build_wav_16bit_mono(_gen_arpeggio([659.25, 587.33, 783.99], 0.075, 0.38))
	_streams[SFX_FLAG_CAPTURE] = build_wav_16bit_mono(_gen_brass_fanfare([523.25, 659.25, 783.99, 1046.5], 0.115, 0.52))
	_streams[SFX_MATCH_WIN] = build_wav_16bit_mono(_gen_brass_fanfare([523.25, 659.25, 783.99, 987.77, 1046.5], 0.13, 0.54))
	_streams[SFX_MATCH_LOSE] = build_wav_16bit_mono(_gen_brass_fanfare([392.0, 369.99, 329.63, 261.63], 0.16, 0.46))
	_streams[SFX_UI_CLICK] = build_wav_16bit_mono(_gen_tone_burst(980.0, 1340.0, 0.036, 0.32))
	_streams[SFX_HEAL_PICKUP] = build_wav_16bit_mono(_gen_heal_chime())
	_streams[SFX_STAR_SPAWN] = build_wav_16bit_mono(_gen_star_twinkle())
	_streams[SFX_STAR_PICKUP] = build_wav_16bit_mono(_gen_star_power_jingle())
	_streams[SFX_SHOT_SMG] = build_wav_16bit_mono(_gen_smg_pop(0.062))
	_streams[SFX_SHOT_SHOTGUN] = build_wav_16bit_mono(_gen_shotgun_blast(0.185))
	_streams[SFX_SHOT_RAILGUN] = build_wav_16bit_mono(_gen_railgun_crack(0.24))
	_streams[SFX_WEAPON_UNLOCK] = build_wav_16bit_mono(_gen_weapon_unlock_fanfare())
	_streams[SFX_WEAPON_LOCKED] = build_wav_16bit_mono(_gen_locked_click())


func _gen_pneumatic_pop(duration: float) -> PackedFloat32Array:
	var n := int(SAMPLE_RATE * duration)
	var out := PackedFloat32Array()
	out.resize(n)
	var phase := 0.0
	var lp := 0.0
	for i in n:
		var t := float(i) / float(SAMPLE_RATE)
		var u := clampf(t / duration, 0.0, 1.0)
		var env := exp(-t * 46.0) * minf(t * 1400.0, 1.0)
		# Crisp pitch-dropped pneumatic bolt thump
		var freq := lerpf(390.0, 88.0, pow(u, 0.58))
		phase += TAU * freq / float(SAMPLE_RATE)
		var thump := sin(phase) * 0.72 + sin(phase * 2.0) * 0.14
		# Pressurized CO2 thwip transient
		var noise := _rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, noise, lerpf(0.55, 0.14, u))
		var transient := (noise - lp) * exp(-t * 135.0) * 0.48
		var tail := lp * exp(-t * 58.0) * 0.28
		out[i] = clampf((thump + transient + tail) * env * 0.78, -1.0, 1.0)
	return out


func _gen_wet_splat(duration: float) -> PackedFloat32Array:
	var n := int(SAMPLE_RATE * duration)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	var lp2 := 0.0
	for i in n:
		var t := float(i) / float(SAMPLE_RATE)
		var u := clampf(t / duration, 0.0, 1.0)
		var env := exp(-t * 28.0) * minf(t * 1100.0, 1.0)
		var raw := _rng.randf_range(-1.0, 1.0)
		var alpha := lerpf(0.42, 0.055, u)
		lp = lerpf(lp, raw, alpha)
		lp2 = lerpf(lp2, lp, 0.35)
		# Juicy resonant liquid pop + staggered micro-droplet slap
		var bubble1 := sin(TAU * (310.0 - t * 1400.0) * t) * exp(-t * 46.0) * 0.34
		var bubble2 := sin(TAU * (520.0 - t * 1800.0) * maxf(0.0, t - 0.022)) * exp(-absf(t - 0.032) * 85.0) * 0.22
		var crackle := (lp - lp2) * 1.45
		out[i] = clampf((lp2 * 1.25 + crackle + bubble1 + bubble2) * env * 0.74, -1.0, 1.0)
	return out


func _gen_hit_tick(duration: float) -> PackedFloat32Array:
	var n := int(SAMPLE_RATE * duration)
	var out := PackedFloat32Array()
	out.resize(n)
	var phase1 := 0.0
	var phase2 := 0.0
	for i in n:
		var t := float(i) / float(SAMPLE_RATE)
		var u := float(i) / float(n)
		phase1 += TAU * lerpf(1260.0, 1680.0, u) / float(SAMPLE_RATE)
		phase2 += TAU * lerpf(2520.0, 2240.0, u) / float(SAMPLE_RATE)
		var env := (1.0 - u) * (1.0 - u) * minf(t * 2400.0, 1.0)
		out[i] = clampf((sin(phase1) * 0.68 + sin(phase2) * 0.26) * env * 0.56, -1.0, 1.0)
	return out


func _gen_air_whoosh(duration: float) -> PackedFloat32Array:
	var n := int(SAMPLE_RATE * duration)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	for i in n:
		var u := float(i) / float(n)
		var env := sin(u * PI)
		var raw := _rng.randf_range(-1.0, 1.0)
		var alpha := 0.08 + 0.28 * sin(u * PI)
		lp = lerpf(lp, raw, alpha)
		out[i] = lp * env * 0.66
	return out


func _gen_reload_click(duration: float) -> PackedFloat32Array:
	var n := int(SAMPLE_RATE * duration)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / float(SAMPLE_RATE)
		var click1 := exp(-absf(t - 0.025) * 195.0) * sin(TAU * 780.0 * t)
		var latch := exp(-absf(t - 0.092) * 140.0) * sin(TAU * 420.0 * t) * 0.38
		var click2 := exp(-absf(t - 0.165) * 165.0) * sin(TAU * 1180.0 * t)
		out[i] = (click1 * 0.56 + latch + click2 * 0.72) * 0.55
	return out


func _gen_tag_buzz(duration: float, heavy: bool) -> PackedFloat32Array:
	var n := int(SAMPLE_RATE * duration)
	var out := PackedFloat32Array()
	out.resize(n)
	var base_f := 152.0 if heavy else 228.0
	var phase_a := 0.0
	var phase_b := 0.0
	for i in n:
		var t := float(i) / float(SAMPLE_RATE)
		var u := clampf(t / duration, 0.0, 1.0)
		var env := exp(-u * 3.2) * minf(t * 420.0, 1.0)
		var f := lerpf(base_f * 1.12, base_f * 0.78, u)
		phase_a += TAU * f / float(SAMPLE_RATE)
		phase_b += TAU * (f * 1.018) / float(SAMPLE_RATE)
		# Crisp dual-detuned stadium buzzer with controlled odd harmonics
		var raw_a := sin(phase_a) * 0.55 + sin(phase_a * 2.0) * 0.24 + sin(phase_a * 3.0) * 0.16
		var raw_b := sin(phase_b) * 0.45 + sin(phase_b * 3.0) * 0.18
		var buzz := tanh((raw_a + raw_b) * 1.25)
		out[i] = buzz * env * 0.62
	return out


func _gen_tone_burst(f_start: float, f_end: float, duration: float, gain: float) -> PackedFloat32Array:
	var n := int(SAMPLE_RATE * duration)
	var out := PackedFloat32Array()
	out.resize(n)
	var phase := 0.0
	for i in n:
		var u := float(i) / float(n)
		var freq := lerpf(f_start, f_end, u)
		phase += TAU * freq / float(SAMPLE_RATE)
		var env := (1.0 - u) * minf(u * 16.0, 1.0)
		out[i] = sin(phase) * env * gain
	return out


func _gen_brass_fanfare(notes: Array, note_dur: float, gain: float) -> PackedFloat32Array:
	var total_n := int(SAMPLE_RATE * note_dur * float(notes.size() + 1.5))
	var out := PackedFloat32Array()
	out.resize(total_n)
	var step_n := int(SAMPLE_RATE * note_dur)
	for idx in notes.size():
		var freq := float(notes[idx])
		var start := idx * step_n
		var dur_n := int(SAMPLE_RATE * note_dur * (2.6 if idx == notes.size() - 1 else 1.85))
		var phase := 0.0
		for j in dur_n:
			var out_idx := start + j
			if out_idx >= total_n:
				break
			var t := float(j) / float(SAMPLE_RATE)
			phase += TAU * freq / float(SAMPLE_RATE)
			var attack := minf(t * 220.0, 1.0)
			var decay := exp(-t * (5.2 if idx == notes.size() - 1 else 8.4))
			var env := attack * decay
			# Warm brass-like harmonic stack (bright on attack, mellow on sustain)
			var bright := lerpf(0.38, 0.14, clampf(t * 4.5, 0.0, 1.0))
			var wave := (
				sin(phase) * 0.62
				+ sin(phase * 2.0) * bright
				+ sin(phase * 3.0) * (bright * 0.52)
				+ sin(phase * 4.0) * (bright * 0.22)
			)
			out[out_idx] = clampf(out[out_idx] + wave * env * gain, -1.0, 1.0)
	return out


func _gen_arpeggio(notes: Array, note_dur: float, gain: float) -> PackedFloat32Array:
	var total_n := int(SAMPLE_RATE * note_dur * float(notes.size() + 1))
	var out := PackedFloat32Array()
	out.resize(total_n)
	var step_n := int(SAMPLE_RATE * note_dur)
	for idx in notes.size():
		var freq := float(notes[idx])
		var start := idx * step_n
		var dur_n := int(SAMPLE_RATE * note_dur * 1.9)
		var phase := 0.0
		for j in dur_n:
			var out_idx := start + j
			if out_idx >= total_n:
				break
			var t := float(j) / float(SAMPLE_RATE)
			phase += TAU * freq / float(SAMPLE_RATE)
			var env := exp(-t * 9.5) * minf(t * 280.0, 1.0)
			var wave := sin(phase) * 0.72 + sin(phase * 2.0) * 0.2
			out[out_idx] = clampf(out[out_idx] + wave * env * gain, -1.0, 1.0)
	return out


func _gen_heal_chime() -> PackedFloat32Array:
	# Soft bottle cork pop + ascending sparkling heal arpeggio
	var notes := [587.33, 739.99, 880.0, 1174.66]
	var note_dur := 0.068
	var total_n := int(SAMPLE_RATE * 0.42)
	var out := PackedFloat32Array()
	out.resize(total_n)
	# Cork pop transient at t=0..0.05s
	var pop_n := int(SAMPLE_RATE * 0.05)
	var pop_phase := 0.0
	for i in pop_n:
		var t := float(i) / float(SAMPLE_RATE)
		var u := float(i) / float(pop_n)
		pop_phase += TAU * lerpf(280.0, 620.0, u) / float(SAMPLE_RATE)
		var env := exp(-t * 68.0) * minf(t * 1400.0, 1.0)
		out[i] = clampf(sin(pop_phase) * env * 0.42, -1.0, 1.0)
	# Sparkling ascending bell chimes
	var step_n := int(SAMPLE_RATE * note_dur)
	for idx in notes.size():
		var freq := float(notes[idx])
		var start := int(SAMPLE_RATE * 0.03) + idx * step_n
		var dur_n := int(SAMPLE_RATE * 0.19)
		var phase := 0.0
		for j in dur_n:
			var out_idx := start + j
			if out_idx >= total_n:
				break
			var t := float(j) / float(SAMPLE_RATE)
			phase += TAU * freq / float(SAMPLE_RATE)
			var env := exp(-t * 11.5) * minf(t * 480.0, 1.0)
			var chime := sin(phase) * 0.68 + sin(phase * 2.0) * 0.24 + sin(phase * 3.0) * 0.10
			out[out_idx] = clampf(out[out_idx] + chime * env * 0.46, -1.0, 1.0)
	return out


func _gen_star_twinkle() -> PackedFloat32Array:
	# Bright shimmering golden star arrival alert
	var notes := [1046.5, 1318.51, 1567.98, 2093.0, 1567.98, 2093.0]
	var note_dur := 0.062
	var total_n := int(SAMPLE_RATE * 0.60)
	var out := PackedFloat32Array()
	out.resize(total_n)
	var step_n := int(SAMPLE_RATE * note_dur)
	for idx in notes.size():
		var freq := float(notes[idx])
		var start := idx * step_n
		var dur_n := int(SAMPLE_RATE * 0.24)
		var phase := 0.0
		for j in dur_n:
			var out_idx := start + j
			if out_idx >= total_n:
				break
			var t := float(j) / float(SAMPLE_RATE)
			phase += TAU * freq / float(SAMPLE_RATE)
			var env := exp(-t * 9.5) * minf(t * 600.0, 1.0)
			var sparkle := sin(phase) * 0.66 + sin(phase * 2.0) * 0.22 + sin(phase * 4.0) * 0.08
			out[out_idx] = clampf(out[out_idx] + sparkle * env * 0.38, -1.0, 1.0)
	return out


func _gen_star_power_jingle() -> PackedFloat32Array:
	# Joyful Mario-style upbeat star-power arpeggio jingle
	var notes := [523.25, 659.25, 783.99, 1046.5, 783.99, 1046.5, 1318.51, 1567.98]
	var note_dur := 0.072
	var total_n := int(SAMPLE_RATE * 0.85)
	var out := PackedFloat32Array()
	out.resize(total_n)
	var step_n := int(SAMPLE_RATE * note_dur)
	for idx in notes.size():
		var freq := float(notes[idx])
		var start := idx * step_n
		var is_last := idx == notes.size() - 1
		var dur_n := int(SAMPLE_RATE * (0.34 if is_last else 0.16))
		var phase := 0.0
		for j in dur_n:
			var out_idx := start + j
			if out_idx >= total_n:
				break
			var t := float(j) / float(SAMPLE_RATE)
			phase += TAU * freq / float(SAMPLE_RATE)
			var env := exp(-t * (5.2 if is_last else 10.5)) * minf(t * 620.0, 1.0)
			# Punchy upbeat arcade square-blend melody + bright harmonic shimmer
			var sq := signf(sin(phase)) * 0.22
			var wave := sin(phase) * 0.56 + sin(phase * 2.0) * 0.24 + sq
			out[out_idx] = clampf(out[out_idx] + wave * env * 0.46, -1.0, 1.0)
	return out


func _gen_smg_pop(duration: float) -> PackedFloat32Array:
	# Silky crisp rapid-fire pneumatic pop (tight transient, zero harsh ear fatigue at 14/s)
	var n := int(SAMPLE_RATE * duration)
	var out := PackedFloat32Array()
	out.resize(n)
	var phase := 0.0
	var lp := 0.0
	for i in n:
		var t := float(i) / float(SAMPLE_RATE)
		var u := clampf(t / duration, 0.0, 1.0)
		var env := exp(-t * 74.0) * minf(t * 2200.0, 1.0)
		var freq := lerpf(620.0, 190.0, pow(u, 0.48))
		phase += TAU * freq / float(SAMPLE_RATE)
		var snap := sin(phase) * 0.68 + sin(phase * 2.0) * 0.14
		var raw := _rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, raw, lerpf(0.48, 0.18, u))
		var puff := (raw - lp) * exp(-t * 195.0) * 0.36
		out[i] = clampf((snap + puff) * env * 0.66, -1.0, 1.0)
	return out


func _gen_shotgun_blast(duration: float) -> PackedFloat32Array:
	# Deep chesty thumping 5-pellet splash cannon blast + crisp scatter tail
	var n := int(SAMPLE_RATE * duration)
	var out := PackedFloat32Array()
	out.resize(n)
	var phase_sub := 0.0
	var phase_mid := 0.0
	var lp := 0.0
	for i in n:
		var t := float(i) / float(SAMPLE_RATE)
		var u := clampf(t / duration, 0.0, 1.0)
		var env := exp(-t * 18.5) * minf(t * 1900.0, 1.0)
		var f_sub := lerpf(165.0, 42.0, pow(u, 0.42))
		var f_mid := lerpf(310.0, 88.0, pow(u, 0.55))
		phase_sub += TAU * f_sub / float(SAMPLE_RATE)
		phase_mid += TAU * f_mid / float(SAMPLE_RATE)
		var thump := tanh(sin(phase_sub) * 1.45 + sin(phase_mid) * 0.48) * 0.72
		var raw := _rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, raw, lerpf(0.52, 0.08, u))
		var scatter := (lp * 0.92 + (raw - lp) * 0.62) * exp(-t * 14.5)
		out[i] = clampf((thump + scatter * 0.76) * env * 0.92, -1.0, 1.0)
	return out


func _gen_railgun_crack(duration: float) -> PackedFloat32Array:
	# Electric high-voltage rail crack + taut sci-fi descending sweep + sub-bass punch
	var n := int(SAMPLE_RATE * duration)
	var out := PackedFloat32Array()
	out.resize(n)
	var phase_hi := 0.0
	var phase_mid := 0.0
	var phase_sub := 0.0
	for i in n:
		var t := float(i) / float(SAMPLE_RATE)
		var u := clampf(t / duration, 0.0, 1.0)
		var f_hi := lerpf(3200.0, 240.0, pow(u, 0.34))
		var f_mid := lerpf(980.0, 150.0, pow(u, 0.48))
		var f_sub := lerpf(210.0, 48.0, pow(u, 0.52))
		phase_hi += TAU * f_hi / float(SAMPLE_RATE)
		phase_mid += TAU * f_mid / float(SAMPLE_RATE)
		phase_sub += TAU * f_sub / float(SAMPLE_RATE)
		var env_hi := exp(-t * 22.0) * minf(t * 2800.0, 1.0)
		var env_mid := exp(-t * 16.0) * minf(t * 2200.0, 1.0)
		var env_sub := exp(-t * 12.0) * minf(t * 2000.0, 1.0)
		var crack := (sin(phase_hi) * 0.46 + signf(sin(phase_hi * 0.5)) * 0.20) * env_hi
		var ring := sin(phase_mid) * 0.34 * env_mid
		var sub := sin(phase_sub) * 0.68 * env_sub
		var arc := _rng.randf_range(-1.0, 1.0) * exp(-t * 78.0) * 0.54
		out[i] = clampf(tanh((crack + ring + sub + arc) * 1.28) * 0.88, -1.0, 1.0)
	return out


func _gen_weapon_unlock_fanfare() -> PackedFloat32Array:
	# Gleaming ascending multi-note reward fanfare
	var notes := [523.25, 659.25, 783.99, 1046.5, 1318.51, 1567.98]
	var step_s := 0.078
	var total_n := int(SAMPLE_RATE * 0.96)
	var out := PackedFloat32Array()
	out.resize(total_n)
	var step_n := int(SAMPLE_RATE * step_s)
	for idx in notes.size():
		var freq := float(notes[idx])
		var start := idx * step_n
		var is_last := idx == notes.size() - 1
		var dur_n := int(SAMPLE_RATE * (0.48 if is_last else 0.24))
		var phase := 0.0
		for j in dur_n:
			var out_idx := start + j
			if out_idx >= total_n:
				break
			var t := float(j) / float(SAMPLE_RATE)
			phase += TAU * freq / float(SAMPLE_RATE)
			var env := exp(-t * (4.2 if is_last else 8.8)) * minf(t * 420.0, 1.0)
			var wave := sin(phase) * 0.58 + sin(phase * 2.0) * 0.26 + sin(phase * 3.0) * 0.12
			out[out_idx] = clampf(out[out_idx] + wave * env * 0.48, -1.0, 1.0)
	return out


func _gen_locked_click() -> PackedFloat32Array:
	var n := int(SAMPLE_RATE * 0.14)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / float(SAMPLE_RATE)
		var c1 := exp(-absf(t - 0.02) * 200.0) * sin(TAU * 280.0 * t)
		var c2 := exp(-absf(t - 0.085) * 190.0) * sin(TAU * 210.0 * t)
		out[i] = clampf((c1 * 0.55 + c2 * 0.65) * 0.55, -1.0, 1.0)
	return out
