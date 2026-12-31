extends Node

signal mute_changed(muted: bool)
signal volume_changed()

const SNAP_STEPS := 10
const MASTER_BUS := 0
const MIX_RATE := 22050
const CHIME_VOICES := 16
const GLOBAL_CHIME_COOLDOWN_MS := 130

var volume: int = 100 : set = set_volume
var soundscape_volume: int = 80 : set = set_soundscape_volume
var chimes_volume: int = 75 : set = set_chimes_volume
var ui_volume: int = 85 : set = set_ui_volume
var is_muted: bool = false

var _ui_hover_player: AudioStreamPlayer = null
var _ui_click_player: AudioStreamPlayer = null
var _last_ui_hover_ms: int = 0

var _bus_soundscape: int = -1
var _bus_chimes: int = -1
var _bus_ui: int = -1
var _record_effect: AudioEffectRecord = null

var _layer_players: Array[AudioStreamPlayer] = []
var _layer_targets: Array[float] = []
var _layer_current: Array[float] = []

var _chime_pool: Array[AudioStreamPlayer] = []
var _chime_banks: Dictionary = {} # event_type -> Array[AudioStreamWAV]
var _team_banks: Dictionary = {} # event_type -> Array[Array[AudioStreamWAV]] (6 team voices)
var _team_voice_map: Dictionary = {} # team_name -> int (0..5)
var _last_event_ms: Dictionary = {}
var _last_any_chime_ms: int = 0

var _leading_level: int = 1
var _soundscape_started: bool = false
var _game_ended: bool = false
var _rng := RandomNumberGenerator.new()

func _ready() -> void:
	_rng.randomize()
	_setup_buses()
	_bake_soundscape_layers()
	_bake_chimes()
	_bake_ui_sounds()
	set_volume(volume)
	set_soundscape_volume(soundscape_volume)
	set_chimes_volume(chimes_volume)
	set_ui_volume(ui_volume)
	set_leading_level(1)
	start_soundscape()

# -----------------------------------------------------------------------------
# BUS & VOLUME CONTROLS
# -----------------------------------------------------------------------------
func _ensure_bus(bus_name: String) -> int:
	var idx := AudioServer.get_bus_index(bus_name)
	if idx == -1:
		idx = AudioServer.bus_count
		AudioServer.add_bus(idx)
		AudioServer.set_bus_name(idx, bus_name)
		AudioServer.set_bus_send(idx, "Master")
	return idx

func _setup_buses() -> void:
	if AudioServer.get_bus_effect_count(MASTER_BUS) == 0:
		var lim := AudioEffectLimiter.new()
		lim.ceiling_db = -1.5
		lim.threshold_db = -6.0
		lim.soft_clip_db = 3.0
		AudioServer.add_bus_effect(MASTER_BUS, lim)
	_record_effect = AudioEffectRecord.new()
	AudioServer.add_bus_effect(MASTER_BUS, _record_effect)

	_bus_soundscape = _ensure_bus("Soundscape")
	if AudioServer.get_bus_effect_count(_bus_soundscape) == 0:
		var rev := AudioEffectReverb.new()
		rev.room_size = 0.78
		rev.damping = 0.62
		rev.wet = 0.26
		rev.dry = 0.85
		AudioServer.add_bus_effect(_bus_soundscape, rev)

	_bus_chimes = _ensure_bus("Chimes")
	if AudioServer.get_bus_effect_count(_bus_chimes) == 0:
		var crev := AudioEffectReverb.new()
		crev.room_size = 0.54
		crev.damping = 0.50
		crev.wet = 0.16
		crev.dry = 0.90
		AudioServer.add_bus_effect(_bus_chimes, crev)

	_bus_ui = _ensure_bus("UI")

func _apply_bus_volume(bus_idx: int, pct: int, headroom_db: float = 0.0) -> void:
	if bus_idx < 0:
		return
	if pct <= 0:
		AudioServer.set_bus_mute(bus_idx, true)
	else:
		AudioServer.set_bus_mute(bus_idx, false)
		AudioServer.set_bus_volume_db(bus_idx, linear_to_db(pct / 100.0) + headroom_db)

func _apply_master_volume() -> void:
	if is_muted or volume <= 0:
		AudioServer.set_bus_mute(MASTER_BUS, true)
	else:
		AudioServer.set_bus_mute(MASTER_BUS, false)
		AudioServer.set_bus_volume_db(MASTER_BUS, linear_to_db(volume / 100.0))

func set_muted(muted: bool) -> void:
	if is_muted == muted:
		return
	is_muted = muted
	_apply_master_volume()
	mute_changed.emit(is_muted)
	volume_changed.emit()
	print("[Audio] ", "Muted" if is_muted else "Unmuted")

func toggle_mute() -> void:
	set_muted(not is_muted)

func set_volume(value: int) -> void:
	volume = clampi(value, 0, 100)
	if volume > 0 and is_muted:
		is_muted = false
		mute_changed.emit(false)
	_apply_master_volume()
	volume_changed.emit()

func set_soundscape_volume(value: int) -> void:
	soundscape_volume = clampi(value, 0, 100)
	_apply_bus_volume(_bus_soundscape, soundscape_volume, -5.5)
	volume_changed.emit()

func set_chimes_volume(value: int) -> void:
	chimes_volume = clampi(value, 0, 100)
	_apply_bus_volume(_bus_chimes, chimes_volume, -6.0)
	volume_changed.emit()

func set_ui_volume(value: int) -> void:
	ui_volume = clampi(value, 0, 100)
	_apply_bus_volume(_bus_ui, ui_volume, -2.5)
	volume_changed.emit()

# -----------------------------------------------------------------------------
# PROCEDURAL PCM SYNTHESIS HELPERS (16-bit mono AudioStreamWAV)
# -----------------------------------------------------------------------------
func _samples_to_wav(samples: PackedFloat32Array, loop: bool = false) -> AudioStreamWAV:
	var n := samples.size()
	if not loop and n > 64:
		var fade_len := mini(int(0.015 * MIX_RATE), n / 4)
		for i in range(fade_len):
			var u := float(i) / float(max(fade_len - 1, 1))
			var w_in := 0.5 - 0.5 * cos(PI * u)
			var w_out := 0.5 + 0.5 * cos(PI * u)
			samples[i] *= w_in
			samples[n - fade_len + i] *= w_out

	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	for i in range(n):
		var s := clampf(samples[i], -0.95, 0.95)
		var v := int(round(s * 32767.0))
		bytes[i * 2] = v & 0xFF
		bytes[i * 2 + 1] = (v >> 8) & 0xFF

	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = MIX_RATE
	wav.stereo = false
	wav.data = bytes
	if loop:
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = n
	return wav

func _loop_freq(target_hz: float, dur: float) -> float:
	return maxf(1.0, round(target_hz * dur)) / dur

# 8 dramatic, playful, ramping drone layers (1 per leading level, 1..8)
func _bake_soundscape_layers() -> void:
	var dur := 8.0
	var n := int(dur * MIX_RATE)
	var layers: Array[PackedFloat32Array] = []

	# Lvl 1: Deep D2 sub-drone + warm paper air
	var l0 := PackedFloat32Array(); l0.resize(n)
	var f_d2 := _loop_freq(73.42, dur)
	var lfo0 := _loop_freq(1.0 / dur, dur)
	var air := 0.0
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		air = lerpf(air, _rng.randf_range(-1.0, 1.0), 0.012)
		l0[i] = sin(TAU * f_d2 * t) * (0.86 + 0.14 * sin(TAU * lfo0 * t)) * 0.16 + air * 0.025
	layers.append(l0)

	# Lvl 2: Detuned A2 fifth with slow organic beating
	var l1 := PackedFloat32Array(); l1.resize(n)
	var f_a2a := _loop_freq(110.00, dur)
	var f_a2b := _loop_freq(110.25, dur)
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		l1[i] = (sin(TAU * f_a2a * t) * 0.55 + sin(TAU * f_a2b * t) * 0.45) * 0.13
	layers.append(l1)

	# Lvl 3: Breathing F#3 + D3 pad with expressive pitch vibrato
	var l2 := PackedFloat32Array(); l2.resize(n)
	var f_fs3 := _loop_freq(185.00, dur)
	var f_d3 := _loop_freq(146.83, dur)
	var vib3 := _loop_freq(3.5, dur)
	var lfo2 := _loop_freq(2.0 / dur, dur)
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		var env := 0.70 + 0.30 * sin(TAU * lfo2 * t - PI * 0.5)
		var w := sin(TAU * f_fs3 * t + 0.22 * sin(TAU * vib3 * t))
		l2[i] = (w * 0.65 + sin(TAU * f_d3 * t) * 0.35) * env * 0.115
	layers.append(l2)

	# Lvl 4: Playful syncopated marimba pulse (bouncy momentum)
	var l3 := PackedFloat32Array(); l3.resize(n)
	var pulse_notes: Array[float] = [
		_loop_freq(146.83, dur), _loop_freq(220.00, dur),
		_loop_freq(185.00, dur), _loop_freq(220.00, dur),
	]
	var steps := 16.0
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		var pos := t * (steps / dur)
		var s_idx := int(floor(pos))
		var b_pos := fmod(pos, 1.0)
		var accent := 1.0 if (s_idx % 4 == 0) else (0.75 if (s_idx % 4 == 2) else 0.40)
		var atk := minf(1.0, b_pos * 20.0)
		var env := atk * exp(-b_pos * 8.5) * accent
		var hz := pulse_notes[s_idx % pulse_notes.size()]
		l3[i] = (sin(TAU * hz * t) + 0.25 * sin(TAU * hz * 2.0 * t)) * env * 0.095
	layers.append(l3)

	# Lvl 5: Whimsical Lydian #4 tension (E4 + G#4) with slow vibrato swell
	var l4 := PackedFloat32Array(); l4.resize(n)
	var f_e4 := _loop_freq(329.63, dur)
	var f_gs4 := _loop_freq(415.30, dur) # Lydian #4 adds playful tension!
	var vib5 := _loop_freq(4.5, dur)
	var lfo4 := _loop_freq(2.0 / dur, dur)
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		var env := 0.55 + 0.45 * cos(TAU * lfo4 * t)
		var s_e := sin(TAU * f_e4 * t + 0.18 * sin(TAU * vib5 * t))
		var s_g := sin(TAU * f_gs4 * t + 0.24 * cos(TAU * vib5 * t))
		l4[i] = (s_e * 0.58 + s_g * 0.42) * env * 0.09
	layers.append(l4)

	# Lvl 6: Trembling AM-vibrato upper harmonic ostinato (A4 + B4)
	var l5 := PackedFloat32Array(); l5.resize(n)
	var f_a4 := _loop_freq(440.00, dur)
	var f_b4 := _loop_freq(493.88, dur)
	var trem6 := _loop_freq(6.0, dur)
	var lfo5 := _loop_freq(3.0 / dur, dur)
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		var trem := 0.58 + 0.42 * sin(TAU * trem6 * t)
		var s_a := sin(TAU * f_a4 * t) * (0.55 + 0.45 * sin(TAU * lfo5 * t))
		var s_b := sin(TAU * f_b4 * t) * (0.55 + 0.45 * cos(TAU * lfo5 * t))
		l5[i] = (s_a * 0.6 + s_b * 0.4) * trem * 0.085
	layers.append(l5)

	# Lvl 7: High detuned chorus wobble (D5 + F#5 + G#5 tension)
	var l6 := PackedFloat32Array(); l6.resize(n)
	var f_d5 := _loop_freq(587.33, dur)
	var f_fs5 := _loop_freq(739.99, dur)
	var f_gs5 := _loop_freq(830.61, dur)
	var vib7 := _loop_freq(5.5, dur)
	var lfo6 := _loop_freq(4.0 / dur, dur)
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		var env := 0.50 + 0.50 * sin(TAU * lfo6 * t + 0.8)
		var wobble := 0.30 * sin(TAU * vib7 * t)
		var sig := sin(TAU * f_d5 * t + wobble) * 0.45 + sin(TAU * f_fs5 * t - wobble) * 0.35 + sin(TAU * f_gs5 * t + wobble) * 0.20
		l6[i] = sig * env * 0.075
	layers.append(l6)

	# Lvl 8: Urgent, sparkling endgame climax pulse (A5 + D6 rapid shimmer)
	var l7 := PackedFloat32Array(); l7.resize(n)
	var f_a5 := _loop_freq(880.00, dur)
	var f_d6 := _loop_freq(1174.66, dur)
	var pulse8 := _loop_freq(8.0, dur)
	var vib8 := _loop_freq(6.5, dur)
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		var env := 0.42 + 0.58 * pow(0.5 + 0.5 * sin(TAU * pulse8 * t), 2.0)
		var s := sin(TAU * f_a5 * t + 0.25 * sin(TAU * vib8 * t)) * 0.6 + sin(TAU * f_d6 * t) * 0.4
		l7[i] = s * env * 0.068
	layers.append(l7)

	_layer_targets.resize(layers.size())
	_layer_current.resize(layers.size())
	for idx in range(layers.size()):
		_layer_targets[idx] = 0.0
		_layer_current[idx] = 0.0
		var p := AudioStreamPlayer.new()
		p.name = "SoundscapeLayer%d" % idx
		p.bus = "Soundscape"
		p.stream = _samples_to_wav(layers[idx], true)
		p.volume_db = -80.0
		add_child(p)
		_layer_players.append(p)

# -----------------------------------------------------------------------------
# VARIED CHIME SYNTHESIZERS (Kalimba, FM Bell, Wood-Knock, Arpeggio)
# -----------------------------------------------------------------------------
func _synth_kalimba(freq: float, dur: float, gain: float = 0.15) -> AudioStreamWAV:
	var n := int(dur * MIX_RATE)
	var out := PackedFloat32Array(); out.resize(n)
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		var atk := minf(1.0, t / 0.008)
		var dec := exp(-t * (5.8 / dur))
		var body := sin(TAU * freq * t) + 0.26 * sin(TAU * freq * 2.0 * t) * exp(-t * 16.0) + 0.08 * sin(TAU * freq * 3.0 * t) * exp(-t * 24.0)
		out[i] = body * atk * dec * gain
	return _samples_to_wav(out, false)

func _synth_fm_bell(freq: float, mod_ratio: float, mod_idx: float, dur: float, gain: float = 0.13) -> AudioStreamWAV:
	var n := int(dur * MIX_RATE)
	var out := PackedFloat32Array(); out.resize(n)
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		var atk := minf(1.0, t / 0.010)
		var dec := exp(-t * (4.8 / dur))
		var mod := sin(TAU * freq * mod_ratio * t) * mod_idx * exp(-t * 9.0)
		out[i] = sin(TAU * freq * t + mod) * atk * dec * gain
	return _samples_to_wav(out, false)

func _synth_soft_knock(start_hz: float, end_hz: float, dur: float, gain: float = 0.15) -> AudioStreamWAV:
	var n := int(dur * MIX_RATE)
	var out := PackedFloat32Array(); out.resize(n)
	var phase := 0.0
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		var u := t / dur
		phase += TAU * lerpf(start_hz, end_hz, u) / float(MIX_RATE)
		var env := minf(1.0, t / 0.012) * exp(-u * 6.5)
		out[i] = sin(phase) * env * gain
	return _samples_to_wav(out, false)

func _synth_arpeggio(freqs: Array[float], step_s: float, note_dur: float, gain: float = 0.14) -> AudioStreamWAV:
	var total_dur := step_s * float(freqs.size() - 1) + note_dur
	var n := int(total_dur * MIX_RATE)
	var out := PackedFloat32Array(); out.resize(n)
	for k in range(freqs.size()):
		var f := freqs[k]
		var start_i := int(float(k) * step_s * MIX_RATE)
		var len_i := int(note_dur * MIX_RATE)
		for j in range(len_i):
			var idx := start_i + j
			if idx >= n:
				break
			var t := float(j) / float(MIX_RATE)
			var atk := minf(1.0, t / 0.014)
			var dec := exp(-t * (4.6 / note_dur))
			out[idx] += (sin(TAU * f * t) + 0.20 * sin(TAU * f * 2.0 * t) * exp(-t * 8.0)) * atk * dec * gain
	return _samples_to_wav(out, false)

func _bake_chimes() -> void:
	# Take (pgt): 5 varied kalimba & bell notes across D-major pentatonic
	_chime_banks["pgt"] = [
		_synth_kalimba(440.00, 0.20, 0.14),
		_synth_kalimba(493.88, 0.19, 0.14),
		_synth_kalimba(587.33, 0.21, 0.13),
		_synth_fm_bell(659.25, 2.0, 0.7, 0.22, 0.12),
		_synth_kalimba(739.99, 0.18, 0.12),
	]
	# Drop (pdr): 3 muted lower wood/kalimba notes
	_chime_banks["pdr"] = [
		_synth_kalimba(293.66, 0.18, 0.14),
		_synth_kalimba(329.63, 0.17, 0.13),
		_synth_soft_knock(310.0, 220.0, 0.14, 0.14),
	]
	# Broadcast (pbc): 3 glassy sonar pings
	_chime_banks["pbc"] = [
		_synth_fm_bell(659.25, 2.5, 0.9, 0.30, 0.10),
		_synth_fm_bell(739.99, 2.0, 0.8, 0.28, 0.10),
		_synth_fm_bell(880.00, 1.5, 0.7, 0.32, 0.095),
	]
	# Fork / Egg (pfk) & Hatch (eht)
	_chime_banks["pfk"] = [
		_synth_soft_knock(230.0, 340.0, 0.14, 0.14),
		_synth_soft_knock(260.0, 390.0, 0.14, 0.14),
	]
	_chime_banks["eht"] = [
		_synth_arpeggio([587.33, 739.99, 880.00], 0.045, 0.34, 0.14),
		_synth_arpeggio([659.25, 880.00, 1174.66], 0.045, 0.34, 0.13),
	]
	_chime_banks["ebo"] = [
		_synth_arpeggio([440.00, 587.33], 0.05, 0.28, 0.14),
	]
	# Unclaimed / dead egg (edi): soft descending hollow sigh
	_chime_banks["edi"] = [
		_synth_arpeggio([293.66, 220.00], 0.085, 0.30, 0.12),
		_synth_arpeggio([329.63, 246.94], 0.085, 0.30, 0.12),
	]
	# Expulse (pex): soft muted wood knock
	_chime_banks["pex"] = [
		_synth_soft_knock(210.0, 115.0, 0.14, 0.15),
		_synth_soft_knock(190.0, 100.0, 0.15, 0.15),
	]
	# Incantation start (pic) & complete (pie)
	_chime_banks["pic"] = [
		_synth_arpeggio([293.66, 440.00, 587.33], 0.06, 0.45, 0.12),
		_synth_arpeggio([329.63, 493.88, 659.25], 0.06, 0.45, 0.12),
	]
	_chime_banks["pie"] = [
		_synth_arpeggio([440.00, 587.33, 739.99], 0.055, 0.48, 0.13),
	]
	# Level up (plv) & Death (pdi)
	_chime_banks["plv"] = [
		_synth_arpeggio([293.66, 369.99, 440.00, 587.33], 0.065, 0.58, 0.15),
	]
	_chime_banks["pdi"] = [
		_synth_arpeggio([369.99, 293.66], 0.09, 0.38, 0.12),
		_synth_arpeggio([329.63, 246.94], 0.09, 0.38, 0.12),
	]
	# Game Over (seg): lush D Major 9 resolution fanfare that rings into the reverb
	_chime_banks["seg"] = [
		_synth_arpeggio([146.83, 293.66, 369.99, 440.00, 587.33, 659.25, 739.99], 0.085, 1.85, 0.17),
	]

	# Per-team pentatonic voice banks (6 distinct registers/timbres in D Major Pentatonic)
	# Slot 0..2: warm low-to-mid kalimbas | Slot 3..5: brighter mid-to-high kalimba & FM bells
	_team_banks["pgt"] = [
		[_synth_kalimba(293.66, 0.21, 0.14), _synth_kalimba(329.63, 0.20, 0.14)],            # Team 0: D4 / E4
		[_synth_kalimba(369.99, 0.20, 0.14), _synth_kalimba(440.00, 0.20, 0.14)],            # Team 1: F#4 / A4
		[_synth_kalimba(440.00, 0.19, 0.13), _synth_kalimba(493.88, 0.19, 0.13)],            # Team 2: A4 / B4
		[_synth_kalimba(493.88, 0.19, 0.13), _synth_fm_bell(587.33, 2.0, 0.55, 0.21, 0.12)], # Team 3: B4 / D5
		[_synth_fm_bell(587.33, 2.0, 0.65, 0.21, 0.12), _synth_fm_bell(659.25, 2.0, 0.65, 0.21, 0.12)], # Team 4: D5 / E5
		[_synth_fm_bell(739.99, 1.5, 0.60, 0.20, 0.11), _synth_fm_bell(880.00, 1.5, 0.55, 0.19, 0.11)], # Team 5: F#5 / A5
	]
	_team_banks["pdr"] = [
		[_synth_soft_knock(240.0, 175.0, 0.14, 0.14), _synth_kalimba(220.00, 0.18, 0.13)],   # Team 0: A3
		[_synth_kalimba(246.94, 0.18, 0.13), _synth_soft_knock(280.0, 200.0, 0.14, 0.14)],   # Team 1: B3
		[_synth_kalimba(293.66, 0.18, 0.13), _synth_soft_knock(310.0, 220.0, 0.14, 0.13)],   # Team 2: D4
		[_synth_kalimba(329.63, 0.17, 0.13), _synth_kalimba(293.66, 0.17, 0.12)],            # Team 3: E4 / D4
		[_synth_kalimba(369.99, 0.17, 0.12), _synth_kalimba(329.63, 0.17, 0.12)],            # Team 4: F#4 / E4
		[_synth_kalimba(440.00, 0.16, 0.12), _synth_kalimba(369.99, 0.16, 0.12)],            # Team 5: A4 / F#4
	]
	_team_banks["pbc"] = [
		[_synth_fm_bell(440.00, 2.0, 0.75, 0.30, 0.10)],                                     # Team 0: A4 ping
		[_synth_fm_bell(493.88, 2.0, 0.75, 0.30, 0.10)],                                     # Team 1: B4 ping
		[_synth_fm_bell(587.33, 2.0, 0.80, 0.29, 0.10)],                                     # Team 2: D5 ping
		[_synth_fm_bell(659.25, 2.5, 0.85, 0.29, 0.10)],                                     # Team 3: E5 ping
		[_synth_fm_bell(739.99, 2.0, 0.80, 0.28, 0.095)],                                    # Team 4: F#5 ping
		[_synth_fm_bell(880.00, 1.5, 0.70, 0.28, 0.095)],                                    # Team 5: A5 ping
	]

	for i in range(CHIME_VOICES):
		var p := AudioStreamPlayer.new()
		p.name = "ChimeVoice%d" % i
		p.bus = "Chimes"
		add_child(p)
		_chime_pool.append(p)

# -----------------------------------------------------------------------------
# PUBLIC API: SOUNDSCAPE, EVENT CHIMES & ENDGAME
# -----------------------------------------------------------------------------
func start_soundscape() -> void:
	if _soundscape_started:
		return
	_soundscape_started = true
	_game_ended = false
	for p in _layer_players:
		p.play()

func reset_soundscape() -> void:
	_game_ended = false
	_team_voice_map.clear()
	_soundscape_started = false
	for i in range(_layer_players.size()):
		_layer_current[i] = 0.0
		_layer_players[i].volume_db = -80.0
	set_leading_level(1)
	start_soundscape()

func trigger_game_over() -> void:
	if _game_ended:
		return
	_game_ended = true
	# Fade all soundscape layers down into the reverb echo
	for i in range(_layer_targets.size()):
		_layer_targets[i] = 0.0
	# Play the resonant endgame fanfare
	var voice := _get_free_chime_voice()
	if voice == null and not _chime_pool.is_empty():
		voice = _chime_pool[0]
	if voice and _chime_banks.has("seg"):
		var bank: Array = _chime_banks["seg"]
		voice.stream = bank[0]
		voice.pitch_scale = 1.0
		voice.volume_db = -1.5
		voice.play()

func set_leading_level(level: int) -> void:
	if _game_ended:
		return
	_leading_level = clampi(level, 1, _layer_players.size())
	for i in range(_layer_targets.size()):
		_layer_targets[i] = 1.0 if (i < _leading_level) else 0.0

func _get_free_chime_voice() -> AudioStreamPlayer:
	for p in _chime_pool:
		if not p.playing:
			return p
	return null

func _get_team_slot(data: Dictionary) -> int:
	var team_name: String = str(data.get("team", ""))
	if team_name.is_empty() and data.has("player_id"):
		var p: GameData.PlayerData = GameData.get_player(int(data["player_id"]))
		if p != null:
			team_name = str(p.team)
	if team_name.is_empty():
		return -1
	if not _team_voice_map.has(team_name):
		var idx := GameData.teams.keys().find(team_name)
		_team_voice_map[team_name] = (idx if idx >= 0 else _team_voice_map.size()) % 6
	return int(_team_voice_map[team_name])

func play_event(event_type: String, data: Dictionary = {}) -> void:
	if event_type == "seg":
		trigger_game_over()
		return
	if _game_ended or not _chime_banks.has(event_type):
		return
	var now := Time.get_ticks_msec()
	var is_priority := event_type in ["plv", "pic", "pie", "eht", "ebo", "edi"]
	if not is_priority and (now - _last_any_chime_ms) < GLOBAL_CHIME_COOLDOWN_MS:
		return

	var cooldown_ms := 140
	match event_type:
		"pgt", "pdr": cooldown_ms = 160
		"pbc": cooldown_ms = 260
		"pic", "pie": cooldown_ms = 180
		"plv": cooldown_ms = 90
	if now - int(_last_event_ms.get(event_type, 0)) < cooldown_ms:
		return

	var voice := _get_free_chime_voice()
	if voice == null:
		return

	var team_slot := _get_team_slot(data)
	var chosen_stream: AudioStreamWAV
	if team_slot >= 0 and _team_banks.has(event_type):
		var t_banks: Array = _team_banks[event_type]
		var t_bank: Array = t_banks[team_slot % t_banks.size()]
		chosen_stream = t_bank[_rng.randi() % t_bank.size()]
	else:
		var bank: Array = _chime_banks[event_type]
		chosen_stream = bank[team_slot % bank.size()] if team_slot >= 0 else bank[_rng.randi() % bank.size()]
	_last_event_ms[event_type] = now
	_last_any_chime_ms = now
	voice.stream = chosen_stream
	voice.pitch_scale = 1.0
	voice.volume_db = -3.5
	voice.play()

func _process(delta: float) -> void:
	if not _soundscape_started:
		return
	var fade_rate := 0.38 if _game_ended else 0.28
	var any_active := false
	for i in range(_layer_players.size()):
		var cur := _layer_current[i]
		var tgt := _layer_targets[i]
		if absf(cur - tgt) > 0.002:
			cur = move_toward(cur, tgt, delta * fade_rate)
			_layer_current[i] = cur
			_layer_players[i].volume_db = -80.0 if cur <= 0.002 else linear_to_db(cur)
		if _layer_current[i] > 0.002:
			any_active = true
	if _game_ended and not any_active:
		for p in _layer_players:
			if p.playing:
				p.stop()
		_soundscape_started = false

func toggle_recording() -> void:
	if _record_effect == null:
		return
	if _record_effect.is_recording_active():
		var rec: AudioStreamWAV = _record_effect.get_recording()
		_record_effect.set_recording_active(false)
		if rec == null:
			push_error("[AudioRecord] No recording buffer captured")
			return
		var dir_path := ProjectSettings.globalize_path("res://captures")
		DirAccess.make_dir_recursive_absolute(dir_path)
		var ts := Time.get_datetime_string_from_system().replace(":", "-").replace("T", "_")
		var full_path := dir_path.path_join("zappy_audio_%s.wav" % ts)
		var err := rec.save_to_wav(full_path)
		if err == OK:
			print("[AudioRecord] Saved: ", full_path)
		else:
			push_error("[AudioRecord] Failed to save: " + full_path)
	else:
		_record_effect.set_recording_active(true)
		print("[AudioRecord] Recording started... (press F11 again to stop & save)")

func _bake_ui_sounds() -> void:
	# Delicate paper-tick hover (~26ms, low-passed soft brush + subtle body)
	var h_dur := 0.026
	var h_n := int(h_dur * MIX_RATE)
	var h_out := PackedFloat32Array()
	h_out.resize(h_n)
	var lp := 0.0
	for i in range(h_n):
		var t := float(i) / float(MIX_RATE)
		var u := t / h_dur
		var env := sin(PI * u) * exp(-u * 3.8)
		lp = lerpf(lp, _rng.randf_range(-1.0, 1.0), 0.18)
		var body := sin(TAU * lerpf(620.0, 420.0, u) * t) * 0.45
		h_out[i] = (body + lp * 0.55) * env * 0.065

	_ui_hover_player = AudioStreamPlayer.new()
	_ui_hover_player.name = "UIHoverPlayer"
	_ui_hover_player.bus = "UI"
	_ui_hover_player.stream = _samples_to_wav(h_out, false)
	add_child(_ui_hover_player)

	# Subtle tactile press click (~38ms, crisp muffled wood/paper tap)
	var c_dur := 0.038
	var c_n := int(c_dur * MIX_RATE)
	var c_out := PackedFloat32Array()
	c_out.resize(c_n)
	var phase := 0.0
	var clp := 0.0
	for i in range(c_n):
		var t := float(i) / float(MIX_RATE)
		var u := t / c_dur
		phase += TAU * lerpf(480.0, 190.0, u) / float(MIX_RATE)
		clp = lerpf(clp, _rng.randf_range(-1.0, 1.0), 0.25)
		var env := minf(1.0, t / 0.004) * exp(-u * 6.5)
		c_out[i] = (sin(phase) * 0.72 + clp * 0.28) * env * 0.11

	_ui_click_player = AudioStreamPlayer.new()
	_ui_click_player.name = "UIClickPlayer"
	_ui_click_player.bus = "UI"
	_ui_click_player.stream = _samples_to_wav(c_out, false)
	add_child(_ui_click_player)

func play_ui_hover() -> void:
	if is_muted or _ui_hover_player == null:
		return
	var now := Time.get_ticks_msec()
	if now - _last_ui_hover_ms < 45:
		return
	_last_ui_hover_ms = now
	_ui_hover_player.play()

func play_ui_click() -> void:
	if is_muted or _ui_click_player == null:
		return
	_ui_click_player.play()
