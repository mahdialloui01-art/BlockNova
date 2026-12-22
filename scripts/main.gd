extends Control

const GRID := 10
# BlockNova neon-violet background palette.
const BACKGROUND_COLOR := Color("#1B1464") # أزرق بنفسجي غني
const GRID_COLOR := Color("#2E3A8C")       # خطوط الشبكة
const GRID_GLOW := Color("#2EF2FF")        # توهج سماوي ساطع
const PANEL_COLOR := Color("#141B4D")      # خلفية اللوحات
const PANEL_BORDER := Color("#6C7BFF")     # حدود اللوحات
const BACKGROUND_GLOW := Color("#7B2FF7")  # توهج بنفسجي

# Six distinct, vivid jewel tones with a warm premium balance.
# Keep each index stable: saved boards store color indices, not Color values.
const COLORS := [
	Color("#1FD675"), # أخضر
	Color("#14C8FF"), # سماوي
	Color("#9D5CFF"), # بنفسجي
	Color("#FF8A1F"), # برتقالي
	Color("#FF4576"), # وردي
	Color("#FFC928")  # أصفر
]
const SHAPES := [
	[Vector2i(0,0)],
	[Vector2i(0,0),Vector2i(1,0)],
	[Vector2i(0,0),Vector2i(0,1),Vector2i(1,1)],
	[Vector2i(0,0),Vector2i(1,0),Vector2i(2,0)],
	[Vector2i(0,0),Vector2i(0,1),Vector2i(0,2)],
	[Vector2i(0,0),Vector2i(1,0),Vector2i(2,0),Vector2i(1,1)],
	[Vector2i(0,0),Vector2i(1,0),Vector2i(0,1),Vector2i(1,1)],
	[Vector2i(0,0),Vector2i(1,0),Vector2i(2,0),Vector2i(3,0)],
	[Vector2i(0,0),Vector2i(0,1),Vector2i(0,2),Vector2i(0,3)],
	[Vector2i(0,0),Vector2i(1,0),Vector2i(2,0),Vector2i(0,1),Vector2i(1,1),Vector2i(2,1)]
]

enum Screen { HOME, SETTINGS, PLAYING, PAUSED }
var screen: Screen = Screen.HOME
var board: Array = []
var pieces: Array = []
var piece_colors: Array = []
var score := 0
var combo_streak := 0
var combo_missed_placements := 0
var best := 0
var selected := -1
var dragging := false
var pointer := Vector2.ZERO
# Only the finger that started a touch drag may move or release that piece.
var _active_touch_index := -1
# Cell inside the grabbed piece that stays under the user's finger.
var drag_cell_offset := Vector2i.ZERO
var game_over := false
var cell := 34.0
var board_origin := Vector2.ZERO
var board_size := 0.0
var tray_y := 0.0
var font: Font
var use_3d_visuals := false
var sound_enabled := true # Sound effects
var music_enabled := true
var voice_enabled := true
var vibration_enabled := true
var daily_mode := false
var daily_date_key := ""
var daily_best := 0
var daily_streak := 0
var daily_best_streak := 0
var daily_last_completed_date := ""
var weekly_mode := false
var weekly_week_key := ""
var weekly_best := 0
# Lifetime statistics are local to this installation and begin with this update.
var lifetime_games_finished := 0
var lifetime_pieces_placed := 0
var lifetime_lines_cleared := 0
var lifetime_total_score := 0
var lifetime_best_combo := 0
var challenge_history: Array = []
var run_placements := 0
var _game_over_recorded := false
var config: ConfigFile
var game_rng := RandomNumberGenerator.new()
var home_ui: CanvasLayer
var _sfx_players: Dictionary = {}
var _music_player: AudioStreamPlayer
var _combo_voice_player: AudioStreamPlayer
var _combo_voice_streams: Dictionary = {}
var _theme_color := Color("#27DDF2")
var _theme_target := Color("#27DDF2")
var placement_note_index := 0
var _last_cleared_cells: Array[Vector2i] = []
var _last_cleared_colors: Dictionary = {}
var combo_popup_time := 0.0
var combo_popup_level := 0

func _setup_audio() -> void:
	# Layered, original game-audio palette. Generated locally so no external
	# asset downloads, licensing uncertainty, or missing-file startup failures.
	for effect in ["ui", "pickup", "place", "clear", "combo", "error", "gameover"]:
		var player := AudioStreamPlayer.new()
		player.name = "SFX_" + effect
		player.volume_db = -9.0
		match effect:
			"place": player.volume_db = -4.0
			"clear", "combo": player.volume_db = -2.5
			"gameover": player.volume_db = -3.5
			"error": player.volume_db = -7.0
		player.stream = _make_sfx_stream(effect)
		add_child(player)
		_sfx_players[effect] = player
	_music_player = AudioStreamPlayer.new()
	_music_player.name = "ModernAmbientMusic"
	_music_player.volume_db = -19.0
	# Defer the CPU- and memory-heavy generated music until the preference
	# actually enables playback. Players who keep music disabled avoid synthesis.
	add_child(_music_player)
	_combo_voice_player = AudioStreamPlayer.new()
	_combo_voice_player.name = "ComboMilestoneVoice"
	_combo_voice_player.volume_db = -1.5
	add_child(_combo_voice_player)
	# Let the home screen render before synthesizing the optional music buffer.
	call_deferred("_start_music_after_ui_ready")

func _make_music_stream() -> AudioStreamWAV:
	# Original Modern Hybrid Cinematic score: an 8-second stereo loop with
	# warm Dm9/Bbmaj7/Fadd9/Cadd9 pads, felt-piano plucks, sub-bass and glass air.
	# Synthesized as clean 48 kHz / 16-bit stereo audio for modern mobile playback.
	const sample_rate := 48000
	const duration := 10.0
	const bar_duration := 2.5
	const sample_count := int(sample_rate * duration)
	const crossfade_seconds := 0.30
	const crossfade_frames := int(sample_rate * crossfade_seconds)
	var progression := [
		[146.83, 174.61, 220.00, 261.63, 329.63],
		[116.54, 146.83, 174.61, 220.00, 261.63],
		[174.61, 220.00, 261.63, 329.63, 392.00],
		[130.81, 164.81, 196.00, 246.94, 293.66]
	]
	var bass_roots := [73.42, 58.27, 87.31, 65.41]
	var left := PackedFloat32Array()
	var right := PackedFloat32Array()
	left.resize(sample_count)
	right.resize(sample_count)
	for i in range(sample_count):
		var t := float(i) / float(sample_rate)
		var bar := posmod(int(t / bar_duration), 4)
		var local_bar := fmod(t, bar_duration)
		var chord: Array = progression[bar]
		var previous_chord: Array = progression[posmod(bar - 1, 4)]
		var pad_current := 0.0
		var pad_previous := 0.0
		for note_index in range(chord.size()):
			var frequency := float(chord[note_index])
			pad_current += sin(TAU * frequency * t) * 0.014
			pad_current += sin(TAU * frequency * 1.0017 * t + 0.17) * 0.008
			pad_current += sin(TAU * frequency * 2.002 * t) * 0.0022
			if local_bar < crossfade_seconds:
				var previous_frequency := float(previous_chord[note_index])
				pad_previous += sin(TAU * previous_frequency * t) * 0.014
				pad_previous += sin(TAU * previous_frequency * 1.0017 * t + 0.17) * 0.008
				pad_previous += sin(TAU * previous_frequency * 2.002 * t) * 0.0022
		var chord_blend := smoothstep(0.0, crossfade_seconds, local_bar)
		var breathing := 0.91 + 0.09 * sin(TAU * 0.055 * t)
		var pad := lerpf(pad_previous, pad_current, chord_blend) * breathing
		var bass_t := fmod(local_bar, 1.0)
		var bass_frequency := float(bass_roots[bar])
		var bass_envelope := exp(-3.8 * bass_t) * (1.0 - exp(-bass_t * 45.0))
		var bass := sin(TAU * bass_frequency * bass_t) * bass_envelope * 0.105
		var beat_t := fmod(local_bar, 0.5)
		var beat_index := mini(int(local_bar / 0.5), 3)
		var pluck := 0.0
		if beat_t < 0.32:
			var pluck_frequency := float(chord[beat_index]) * 2.0
			pluck = _piano_voice(pluck_frequency, beat_t, 0.16)
			pluck += _modern_pluck(pluck_frequency * 1.5, beat_t, 0.13, 5.6)
		# Slow stereo shimmer supplies width while leaving the bass firmly centered.
		var motion := sin(TAU * 0.032 * t)
		var air_phase := TAU * 1046.5 * t + 0.34 * sin(TAU * 0.071 * t)
		var air := (sin(air_phase) + 0.42 * sin(air_phase * 1.498) + 0.18 * sin(air_phase * 2.01)) * 0.008
		var left_sample := pad * 0.82 + bass * 0.76 + pluck * (0.82 + motion * 0.12) + air * (0.78 + motion * 0.22)
		var right_sample := pad * 0.82 + bass * 0.76 + pluck * (0.82 - motion * 0.12) + air * (0.78 - motion * 0.22)
		# Gentle saturation rounds peaks without audible hard clipping.
		left[i] = left_sample / (1.0 + absf(left_sample) * 0.72)
		right[i] = right_sample / (1.0 + absf(right_sample) * 0.72)
	# Equal-power-like overlap at the loop seam prevents a click on repeat.
	for i in range(crossfade_frames):
		var blend := float(i) / float(maxi(crossfade_frames - 1, 1))
		var head_index := i
		var tail_index := sample_count - crossfade_frames + i
		var mixed_left := lerpf(left[tail_index], left[head_index], blend)
		var mixed_right := lerpf(right[tail_index], right[head_index], blend)
		left[head_index] = mixed_left
		right[head_index] = mixed_right
		left[tail_index] = mixed_left
		right[tail_index] = mixed_right
	var pcm := PackedByteArray()
	pcm.resize(sample_count * 4)
	for i in range(sample_count):
		pcm.encode_s16(i * 4, int(round(clampf(left[i], -1.0, 1.0) * 32767.0)))
		pcm.encode_s16(i * 4 + 2, int(round(clampf(right[i], -1.0, 1.0) * 32767.0)))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = sample_rate
	stream.stereo = true
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_begin = 0
	stream.loop_end = sample_count
	stream.data = pcm
	return stream

func _start_music_after_ui_ready() -> void:
	# Yield through the first rendered frame, then leave a short startup window
	# for the home screen and touch controls before doing CPU-heavy synthesis.
	await get_tree().process_frame
	await get_tree().create_timer(0.35).timeout
	if not is_instance_valid(_music_player) or not music_enabled:
		return
	_update_music_state()

func _update_music_state() -> void:
	if not is_instance_valid(_music_player):
		return
	if music_enabled:
		if _music_player.stream == null:
			_music_player.stream = _make_music_stream()
		if not _music_player.playing:
			_music_player.play()
	else:
		_music_player.stop()

func _play_voice_cue(cue: String) -> void:
	# Offline, pre-rendered voice lines: no network, Android TTS dependency, or runtime synthesis.
	if not voice_enabled or not is_instance_valid(_combo_voice_player):
		return
	var voice_paths := {
		"good": "res://assets/audio/voice_good.wav",
		"amazing": "res://assets/audio/voice_amazing.wav",
		"unstoppable": "res://assets/audio/voice_unstoppable.wav",
		"legendary": "res://assets/audio/voice_legendary.wav",
		"game_over": "res://assets/audio/voice_game_over.wav"
	}
	var voice_path := str(voice_paths.get(cue, ""))
	if voice_path.is_empty():
		return
	var voice_stream := _combo_voice_streams.get(cue) as AudioStream
	if voice_stream == null:
		voice_stream = load(voice_path) as AudioStream
		if voice_stream == null:
			push_warning("Voice cue asset could not be loaded: " + voice_path)
			return
		_combo_voice_streams[cue] = voice_stream
	_combo_voice_player.stop()
	_combo_voice_player.stream = voice_stream
	_combo_voice_player.play()

func _play_combo_voice(level: int) -> void:
	var cue := ""
	if level >= 10:
		cue = "legendary"
	elif level >= 8:
		cue = "unstoppable"
	elif level >= 5:
		cue = "amazing"
	elif level >= 3:
		cue = "good"
	if not cue.is_empty():
		_play_voice_cue(cue)

func _make_sfx_stream(effect: String, note_index: int = 0, combo_index: int = 0) -> AudioStreamWAV:
	const sample_rate := 48000
	var duration := 0.12
	match effect:
		"ui": duration = 0.075
		"pickup": duration = 0.11
		"place": duration = 0.115
		"clear": duration = 0.82
		"combo": duration = 0.92
		"error": duration = 0.17
		"gameover": duration = 0.62
	var sample_count: int = maxi(1, int(round(sample_rate * duration)))
	var samples := PackedFloat32Array()
	samples.resize(sample_count)
	var placement_offsets := [-75.0, 55.0, -60.0, 85.0, -45.0, 100.0, -90.0, 65.0, -55.0, 90.0, -80.0, 45.0]
	var placement_pitch: float = 2050.0 + placement_offsets[posmod(note_index, placement_offsets.size())]
	var combo_shift: float = pow(2.0, float(mini(combo_index, 18) * 2) / 12.0)
	var combo_root: float = minf(520.0 * combo_shift, 1080.0)
	var lowpass_state := 0.0
	var highpass_previous_input := 0.0
	var highpass_previous_output := 0.0
	var error_phase := 0.0
	for i in range(sample_count):
		var t := float(i) / float(sample_rate)
		var normalized_t := float(i) / float(sample_count)
		var sample := 0.0
		match effect:
			"place":
				# Short, tactile wooden/plastic click. Main resonances stay in 1.5–3 kHz.
				var attack := minf(1.0, t * 700.0)
				var body := sin(TAU * placement_pitch * t) * exp(-42.0 * t) * 0.58
				body += sin(TAU * minf(placement_pitch * 1.25, 2990.0) * t) * exp(-58.0 * t) * 0.24
				body += sin(TAU * minf(placement_pitch * 1.43, 2990.0) * t) * exp(-78.0 * t) * 0.10
				var tap := (sin(TAU * 4700.0 * t) * 0.55 + sin(TAU * 6900.0 * t) * 0.25) * exp(-125.0 * t)
				var placement_tone := _modern_pluck(740.0 + float(posmod(note_index, 7)) * 42.0, t, 0.22, 19.0)
				sample = (body + tap * 0.12) * attack * 0.72 + placement_tone
			"clear", "combo":
				# Warm synthesized grand-piano arpeggio: C/E/G-style triad, with each
				# consecutive combo transposed upward by two semitones.
				var note_duration := 0.15
				var note_slot := mini(int(t / note_duration), 3)
				var note_offsets := [0.0, 3.0, 7.0, 10.0]
				var note_frequency: float = minf(combo_root * pow(2.0, note_offsets[note_slot] / 12.0), 1190.0)
				var local_t := fmod(t, note_duration)
				if t < note_duration * 4.0:
					# Keep the warm piano body, then add a modern glassy synth-pluck layer.
					sample = _piano_voice(note_frequency, local_t, 0.62 if effect == "clear" else 0.70)
					sample += _modern_pluck(note_frequency * 1.5, local_t, 0.38, 5.8)
					var shimmer_frequency := clampf(note_frequency * 5.02, 2500.0, 5900.0)
					sample += sin(TAU * shimmer_frequency * local_t) * exp(-15.0 * local_t) * 0.045
					if effect == "combo":
						# A restrained sub impact gives multi-line clears cinematic weight.
						var impact_frequency := lerpf(92.0, 48.0, minf(t / 0.28, 1.0))
						sample += sin(TAU * impact_frequency * t) * exp(-8.5 * t) * 0.19
					else:
						# A bright upper harmonic makes a single clear feel crystalline.
						sample += _modern_pluck(note_frequency * 2.0, local_t, 0.12, 4.2)
			"error":
				# Muted downward drop: 300 Hz to 100 Hz during the first 100 ms.
				var drop_t := minf(t / 0.1, 1.0)
				var drop_frequency := 300.0 * pow(100.0 / 300.0, drop_t)
				var error_env := exp(-13.0 * t) * minf(1.0, t * 90.0)
				error_phase += drop_frequency / float(sample_rate)
				sample = (sin(TAU * error_phase) * 0.78 + sin(TAU * error_phase * 0.5) * 0.12) * error_env
			"ui":
				# Short, polished digital-glass chime for modern interface feedback.
				sample = _modern_pluck(880.0, t, 0.42, 12.0) + _piano_voice(1318.51, t, 0.12)
			"pickup":
				# A brighter rising synth key with a soft piano undertone.
				sample = _modern_pluck(987.77, t, 0.52, 9.0) + _piano_voice(659.25, t, 0.16)
			"gameover":
				# Three descending piano notes instead of a synthetic pitch sweep.
				var gameover_slot := mini(int(t / 0.19), 2)
				var gameover_freqs := [523.25, 392.00, 261.63]
				var gameover_local := fmod(t, 0.19)
				sample = _piano_voice(gameover_freqs[gameover_slot], gameover_local, 0.48) + _modern_pluck(gameover_freqs[gameover_slot] * 1.5, gameover_local, 0.22, 6.0)
			_:
				var env := exp(-8.0 * normalized_t)
				sample = sin(TAU * 520.0 * t) * env * 0.3
		# DSP: high-pass placement at 150 Hz; low-pass invalid drops at 800 Hz.
		if effect == "place":
			var hp_rc := 1.0 / (TAU * 150.0)
			var hp_dt := 1.0 / float(sample_rate)
			var hp_alpha := hp_rc / (hp_rc + hp_dt)
			var hp_output := hp_alpha * (highpass_previous_output + sample - highpass_previous_input)
			highpass_previous_input = sample
			highpass_previous_output = hp_output
			sample = hp_output
		elif effect == "error":
			var lp_alpha := 1.0 - exp(-TAU * 800.0 / float(sample_rate))
			lowpass_state += lp_alpha * (sample - lowpass_state)
			sample = lowpass_state
		samples[i] = clampf(sample, -1.0, 1.0)
	# A quiet pair of delayed repeats adds a short room-like tail to line clears.
	if effect == "clear" or effect == "combo":
		var delay_one := int(0.105 * float(sample_rate))
		var delay_two := int(0.205 * float(sample_rate))
		for i in range(sample_count):
			var echo := 0.0
			if i >= delay_one:
				echo += samples[i - delay_one] * 0.20
			if i >= delay_two:
				echo += samples[i - delay_two] * 0.10
			samples[i] = clampf(samples[i] + echo, -1.0, 1.0)
	var pcm := PackedByteArray()
	pcm.resize(sample_count * 2)
	for i in range(sample_count):
		pcm.encode_s16(i * 2, int(round(samples[i] * 32767.0)))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = sample_rate
	stream.stereo = false
	stream.data = pcm
	return stream


# Physically-inspired piano voice built from inharmonic partials and a fast hammer attack.
# Every partial decays at its own rate, giving a plucked-string/piano character.
# Rich, physically-inspired piano voice: three slightly detuned strings,
# inharmonic upper partials, hammer transient, and a resonant soundboard.
func _piano_voice(frequency: float, local_t: float, velocity: float = 0.7) -> float:
	var t := maxf(local_t, 0.0)
	var attack := 1.0 - exp(-t * 1500.0)
	var release := exp(-t * 2.15)
	# Three piano strings create natural beating and width without a synthetic chorus.
	var string_a := sin(TAU * frequency * t) * 0.37
	var string_b := sin(TAU * frequency * 1.0018 * t + 0.12) * 0.34
	var string_c := sin(TAU * frequency * 0.9983 * t - 0.09) * 0.29
	var fundamental := (string_a + string_b + string_c) * exp(-3.9 * t)
	# Stiff piano strings are slightly inharmonic; upper partials decay faster.
	var partial_2 := sin(TAU * frequency * 2.004 * t) * exp(-6.2 * t) * 0.24
	var partial_3 := sin(TAU * frequency * 3.016 * t) * exp(-9.0 * t) * 0.125
	var partial_4 := sin(TAU * frequency * 4.038 * t) * exp(-12.8 * t) * 0.064
	var partial_5 := sin(TAU * frequency * 5.070 * t) * exp(-17.5 * t) * 0.030
	var partial_6 := sin(TAU * frequency * 6.115 * t) * exp(-23.0 * t) * 0.012
	# Felt hammer noise gives a soft, detailed attack rather than a beep-like onset.
	var hammer := (sin(TAU * 2870.0 * t) * 0.48 + sin(TAU * 4310.0 * t) * 0.31 + sin(TAU * 6170.0 * t) * 0.21) * exp(-105.0 * t) * 0.075
	# Low soundboard modes add warmth and a wooden piano-body character.
	var body := sin(TAU * 118.0 * t) * exp(-5.8 * t) * 0.035
	body += sin(TAU * 226.0 * t) * exp(-7.0 * t) * 0.025
	body += sin(TAU * 347.0 * t) * exp(-8.5 * t) * 0.016
	var tone := fundamental + partial_2 + partial_3 + partial_4 + partial_5 + partial_6 + hammer + body
	return tone * attack * release * velocity

func _modern_pluck(frequency: float, local_t: float, velocity: float = 0.5, decay: float = 12.0) -> float:
	var t := maxf(local_t, 0.0)
	var bend := 0.42 * exp(-34.0 * t)
	var phase := TAU * frequency * t + bend * sin(TAU * frequency * 2.0 * t)
	var fundamental := sin(phase) * 0.72
	var octave := sin(TAU * frequency * 2.01 * t) * 0.19
	var shimmer := sin(TAU * frequency * 4.03 * t) * 0.07
	var transient := sin(TAU * 5800.0 * t) * exp(-95.0 * t) * 0.045
	var envelope := (1.0 - exp(-t * 1800.0)) * exp(-decay * t)
	return (fundamental + octave + shimmer + transient) * envelope * velocity

func _play_sfx(effect: String, note_index: int = 0, combo_index: int = 0) -> void:
	if not sound_enabled or not _sfx_players.has(effect):
		return
	var player: AudioStreamPlayer = _sfx_players[effect]
	player.stop()
	if effect == "place" or effect == "clear" or effect == "combo" or effect == "error":
		player.stream = _make_sfx_stream(effect, note_index, combo_index)
	player.play()

func _trigger_haptic(duration_ms: int, amplitude: float = 0.45) -> void:
	# The vibration preference is user-controlled; desktop builds stay a safe no-op.
	if not vibration_enabled or not OS.has_feature("mobile"):
		return
	Input.vibrate_handheld(clampi(duration_ms, 1, 250), clampf(amplitude, 0.0, 1.0))

func _ready() -> void:
	Input.set_use_accumulated_input(false)
	font = ThemeDB.fallback_font
	_load_settings()
	_setup_audio()
	_setup_home_ui()
	_layout()
	queue_redraw()

func _process(delta: float) -> void:
	# Follow the most common block/tray color with a soft, cinematic transition.
	_theme_target = _dominant_board_color()
	if combo_popup_time > 0.0:
		combo_popup_time = maxf(0.0, combo_popup_time - delta)
		queue_redraw()
	var blend := 1.0 - exp(-delta * 2.6)
	var next_color := _theme_color.lerp(_theme_target, blend)
	var color_delta := maxf(maxf(absf(_theme_color.r - next_color.r), absf(_theme_color.g - next_color.g)), maxf(absf(_theme_color.b - next_color.b), absf(_theme_color.a - next_color.a)))
	if color_delta > 0.0015:
		_theme_color = next_color
		queue_redraw()

func _load_settings() -> void:
	config = ConfigFile.new()
	config.load("user://blocknova.cfg")
	best = int(config.get_value("records", "best", 0))
	sound_enabled = bool(config.get_value("settings", "sound", true))
	# Older saves had one combined sound switch; preserve its value for music.
	music_enabled = bool(config.get_value("settings", "music", sound_enabled))
	voice_enabled = bool(config.get_value("settings", "voice", true))
	vibration_enabled = bool(config.get_value("settings", "vibration", true))
	var saved_daily_streak := clampi(int(config.get_value("daily_progress", "streak", 0)), 0, 999999)
	daily_streak = saved_daily_streak
	daily_best_streak = clampi(int(config.get_value("daily_progress", "best_streak", saved_daily_streak)), saved_daily_streak, 999999)
	daily_last_completed_date = str(config.get_value("daily_progress", "last_completed_date", ""))
	if _date_ordinal(daily_last_completed_date) < 0:
		daily_streak = 0
		daily_last_completed_date = ""
	else:
		daily_streak = _daily_streak_for_today(daily_streak, daily_last_completed_date, _current_date_key())
	lifetime_games_finished = clampi(int(config.get_value("lifetime_stats", "games_finished", 0)), 0, 2000000000)
	lifetime_pieces_placed = clampi(int(config.get_value("lifetime_stats", "pieces_placed", 0)), 0, 2000000000)
	lifetime_lines_cleared = clampi(int(config.get_value("lifetime_stats", "lines_cleared", 0)), 0, 2000000000)
	lifetime_total_score = clampi(int(config.get_value("lifetime_stats", "total_score", 0)), 0, 2000000000)
	lifetime_best_combo = clampi(int(config.get_value("lifetime_stats", "best_combo", 0)), 0, 1000000)
	challenge_history = _sanitize_challenge_history(config.get_value("challenge_history", "entries", []))

	if is_instance_valid(home_ui):
		home_ui.set("best_score", best)
		home_ui.call("set_daily_progress", daily_streak, daily_best_streak)
		home_ui.call("set_lifetime_stats", lifetime_games_finished, lifetime_pieces_placed, lifetime_lines_cleared, lifetime_total_score, lifetime_best_combo)
		home_ui.call("set_challenge_history", challenge_history)
	_refresh_weekly_progress_ui()

func _setup_home_ui() -> void:
	var ui_script = load("res://scripts/home_screen.gd")
	home_ui = ui_script.new()
	home_ui.name = "ProfessionalHomeUI"
	add_child(home_ui)
	home_ui.set("best_score", best)
	home_ui.call("set_daily_progress", daily_streak, daily_best_streak)
	home_ui.call("set_lifetime_stats", lifetime_games_finished, lifetime_pieces_placed, lifetime_lines_cleared, lifetime_total_score, lifetime_best_combo)
	home_ui.call("set_challenge_history", challenge_history)
	_refresh_weekly_progress_ui()
	home_ui.connect("play_requested", Callable(self, "_on_home_play"))
	home_ui.connect("settings_requested", Callable(self, "_on_home_settings"))
	home_ui.connect("daily_challenge_requested", Callable(self, "_on_home_daily_challenge"))
	home_ui.connect("weekly_challenge_requested", Callable(self, "_on_home_weekly_challenge"))
	home_ui.connect("resume_requested", Callable(self, "_on_home_resume"))
	home_ui.call("set_resume_available", _has_saved_session())

func _on_home_play() -> void:
	_play_sfx("ui")
	_clear_saved_session()
	daily_mode = false
	daily_date_key = ""
	daily_best = 0
	weekly_mode = false
	weekly_week_key = ""
	weekly_best = 0
	_restart_current_mode()
	if is_instance_valid(home_ui):
		home_ui.call("set_ui_visible", false)

func _on_home_daily_challenge() -> void:
	_play_sfx("ui")
	_clear_saved_session()
	daily_mode = true
	daily_date_key = ""
	daily_best = 0
	weekly_mode = false
	weekly_week_key = ""
	weekly_best = 0
	_restart_current_mode()
	if is_instance_valid(home_ui):
		home_ui.call("set_ui_visible", false)

func _on_home_weekly_challenge() -> void:
	_play_sfx("ui")
	_clear_saved_session()
	daily_mode = false
	daily_date_key = ""
	daily_best = 0
	weekly_mode = true
	_restart_current_mode()
	if is_instance_valid(home_ui):
		home_ui.call("set_ui_visible", false)

func _seed_daily_challenge() -> void:
	var date := Time.get_date_dict_from_system()
	daily_date_key = "%04d-%02d-%02d" % [int(date["year"]), int(date["month"]), int(date["day"])]
	game_rng.seed = int(date["year"]) * 10000 + int(date["month"]) * 100 + int(date["day"])
	daily_best = int(config.get_value("daily_records", daily_date_key, 0))

func _seed_weekly_challenge() -> void:
	weekly_week_key = _weekly_key_for_date(_current_date_key())
	if weekly_week_key.is_empty():
		weekly_best = 0
		game_rng.randomize()
		_refresh_weekly_progress_ui()
		return
	var monday_ordinal := int(weekly_week_key)
	# The Monday ordinal makes the same weekly seed independent of timezone offsets and DST.
	game_rng.seed = monday_ordinal * 7919 + 17
	weekly_best = maxi(0, int(config.get_value("weekly_records", weekly_week_key, 0)))
	_refresh_weekly_progress_ui()

func _refresh_weekly_progress_ui() -> void:
	if not is_instance_valid(home_ui):
		return
	var current_week_key := _weekly_key_for_date(_current_date_key())
	var current_best := 0
	if not current_week_key.is_empty() and config != null:
		current_best = maxi(0, int(config.get_value("weekly_records", current_week_key, 0)))
	if weekly_mode and weekly_week_key == current_week_key:
		current_best = maxi(current_best, weekly_best)
	home_ui.call("set_weekly_progress", current_week_key, current_best)

func _date_ordinal(date_key: String) -> int:
	# Convert an ISO local-calendar date to a Gregorian day number without
	# timezone/DST arithmetic, so month, year, and leap-day boundaries are stable.
	var parts := date_key.split("-")
	if parts.size() != 3 or parts[0].length() != 4 or parts[1].length() != 2 or parts[2].length() != 2:
		return -1
	for part in parts:
		if not part.is_valid_int():
			return -1
	var year := int(parts[0])
	var month := int(parts[1])
	var day := int(parts[2])
	if year < 1 or month < 1 or month > 12:
		return -1
	var leap_year := year % 4 == 0 and (year % 100 != 0 or year % 400 == 0)
	var month_days := [31, 29 if leap_year else 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
	if day < 1 or day > int(month_days[month - 1]):
		return -1
	var previous_year := year - 1
	var ordinal := 365 * previous_year
	ordinal += floori(float(previous_year) / 4.0)
	ordinal -= floori(float(previous_year) / 100.0)
	ordinal += floori(float(previous_year) / 400.0)
	for month_index in range(month - 1):
		ordinal += int(month_days[month_index])
	return ordinal + day

func _weekly_key_for_date(date_key: String) -> String:
	var ordinal := _date_ordinal(date_key)
	if ordinal < 0:
		return ""
	# Gregorian ordinal 1 is Monday; group dates into Monday-to-Sunday weeks.
	return str(ordinal - posmod(ordinal - 1, 7))

func _next_daily_streak(current_streak: int, last_date: String, completed_date: String) -> int:
	var completed_ordinal := _date_ordinal(completed_date)
	if completed_ordinal < 0:
		return maxi(current_streak, 0)
	var last_ordinal := _date_ordinal(last_date)
	if last_ordinal == completed_ordinal:
		return maxi(current_streak, 0)
	if last_ordinal == completed_ordinal - 1:
		return maxi(current_streak, 0) + 1
	return 1

func _daily_streak_for_today(streak: int, last_date: String, today_date: String) -> int:
	var last_ordinal := _date_ordinal(last_date)
	var today_ordinal := _date_ordinal(today_date)
	if last_ordinal < 0 or today_ordinal < 0:
		return 0
	# Keep the streak visible on the completion date and during the next day.
	# Once a full calendar day is missed, do not display a stale active streak.
	if last_ordinal == today_ordinal or last_ordinal == today_ordinal - 1:
		return maxi(streak, 0)
	return 0

func _daily_reward_count(best_streak: int) -> int:
	var unlocked := 0
	for milestone in [3, 7, 30]:
		if best_streak >= milestone:
			unlocked += 1
	return unlocked

func _record_daily_completion() -> void:
	if not daily_mode or daily_date_key.is_empty() or config == null:
		return
	# Replaying today's challenge must never award the same calendar day twice.
	if daily_last_completed_date == daily_date_key:
		return
	daily_streak = _next_daily_streak(daily_streak, daily_last_completed_date, daily_date_key)
	daily_best_streak = maxi(daily_best_streak, daily_streak)
	daily_last_completed_date = daily_date_key
	config.set_value("daily_progress", "streak", daily_streak)
	config.set_value("daily_progress", "best_streak", daily_best_streak)
	config.set_value("daily_progress", "last_completed_date", daily_last_completed_date)
	config.save("user://blocknova.cfg")
	if is_instance_valid(home_ui):
		home_ui.call("set_daily_progress", daily_streak, daily_best_streak)

func _restart_current_mode() -> void:
	if daily_mode:
		_seed_daily_challenge()
	elif weekly_mode:
		_seed_weekly_challenge()
	else:
		game_rng.randomize()
	_reset_game()

func _on_home_settings() -> void:
	_play_sfx("ui")
	screen = Screen.SETTINGS
	if is_instance_valid(home_ui):
		home_ui.call("set_ui_visible", false)
	queue_redraw()

func _save_settings() -> void:
	config.set_value("records", "best", best)
	config.set_value("settings", "sound", sound_enabled)
	config.set_value("settings", "music", music_enabled)
	config.set_value("settings", "voice", voice_enabled)
	config.set_value("settings", "vibration", vibration_enabled)
	config.save("user://blocknova.cfg")

func _save_lifetime_stats() -> void:
	if config == null:
		return
	config.set_value("lifetime_stats", "games_finished", lifetime_games_finished)
	config.set_value("lifetime_stats", "pieces_placed", lifetime_pieces_placed)
	config.set_value("lifetime_stats", "lines_cleared", lifetime_lines_cleared)
	config.set_value("lifetime_stats", "total_score", lifetime_total_score)
	config.set_value("lifetime_stats", "best_combo", lifetime_best_combo)
	config.save("user://blocknova.cfg")
	if is_instance_valid(home_ui):
		home_ui.call("set_lifetime_stats", lifetime_games_finished, lifetime_pieces_placed, lifetime_lines_cleared, lifetime_total_score, lifetime_best_combo)

func _sanitize_challenge_history(value: Variant) -> Array:
	var sanitized: Array = []
	if not (value is Array):
		return sanitized
	for item in value:
		if not (item is Dictionary):
			continue
		var mode := str(item.get("mode", ""))
		var period_key := str(item.get("period_key", ""))
		if mode != "DAILY" and mode != "WEEKLY":
			continue
		if period_key.is_empty():
			continue
		if mode == "DAILY" and _date_ordinal(period_key) < 1:
			continue
		if mode == "WEEKLY" and (not period_key.is_valid_int() or int(period_key) < 1):
			continue
		sanitized.append({
			"mode": mode,
			"period_key": period_key,
			"completed_at": str(item.get("completed_at", period_key)),
			"score": maxi(int(item.get("score", 0)), 0),
			"pieces": maxi(int(item.get("pieces", 0)), 0)
		})
		if sanitized.size() >= 20:
			break
	return sanitized

func _record_challenge_history() -> void:
	if config == null:
		return
	var mode := ""
	var period_key := ""
	if daily_mode:
		mode = "DAILY"
		period_key = daily_date_key
	elif weekly_mode:
		mode = "WEEKLY"
		period_key = weekly_week_key
	else:
		return
	if period_key.is_empty():
		return
	var entry := {
		"mode": mode,
		"period_key": period_key,
		"completed_at": Time.get_datetime_string_from_system(false, true),
		"score": maxi(score, 0),
		"pieces": maxi(run_placements, 0)
	}
	challenge_history.push_front(entry)
	while challenge_history.size() > 20:
		challenge_history.pop_back()
	config.set_value("challenge_history", "entries", challenge_history)
	config.save("user://blocknova.cfg")
	if is_instance_valid(home_ui):
		home_ui.call("set_challenge_history", challenge_history)

func _record_game_finished() -> void:
	if not game_over or _game_over_recorded or run_placements <= 0:
		return
	_game_over_recorded = true
	lifetime_games_finished += 1
	_save_lifetime_stats()
	_record_challenge_history()

func _current_date_key() -> String:
	var date := Time.get_date_dict_from_system()
	return "%04d-%02d-%02d" % [int(date["year"]), int(date["month"]), int(date["day"])]

func _has_saved_session() -> bool:
	return config != null and bool(config.get_value("session", "available", false))

func _clear_saved_session() -> void:
	if config == null:
		return
	config.set_value("session", "available", false)
	config.save("user://blocknova.cfg")
	if is_instance_valid(home_ui):
		home_ui.call("set_resume_available", false)

func _valid_saved_board(value: Variant) -> bool:
	if not (value is Array) or value.size() != GRID:
		return false
	for row in value:
		if not (row is Array) or row.size() != GRID:
			return false
		for cell_value in row:
			if not (cell_value is int) or int(cell_value) < -1 or int(cell_value) >= COLORS.size():
				return false
	return true

func _migrate_legacy_board(value: Variant) -> Variant:
	# Keep native 10x10 sessions intact and expand older 8x8 sessions into the center.
	if not (value is Array):
		return value
	if value.size() == GRID:
		return value
	if value.size() != 8:
		return value
	for row in value:
		if not (row is Array) or row.size() != 8:
			return value
	var expanded: Array = []
	for y in range(GRID):
		var expanded_row: Array = []
		for x in range(GRID):
			if x >= 1 and x <= 8 and y >= 1 and y <= 8:
				expanded_row.append(value[y - 1][x - 1])
			else:
				expanded_row.append(-1)
		expanded.append(expanded_row)
	return expanded

func _valid_saved_pieces(value: Variant) -> bool:
	if not (value is Array) or value.size() != 3:
		return false
	for shape in value:
		if not (shape is Array):
			return false
		for coordinate in shape:
			if not (coordinate is Vector2i):
				return false
			if coordinate.x < 0 or coordinate.y < 0 or coordinate.x >= 4 or coordinate.y >= 4:
				return false
	return true

func _save_session() -> void:
	if config == null:
		return
	if game_over:
		_clear_saved_session()
		return
	if screen != Screen.PLAYING and screen != Screen.PAUSED:
		return
	if not _valid_saved_board(board) or not _valid_saved_pieces(pieces) or piece_colors.size() != 3:
		return
	var saved_colors: Array[String] = []
	for color in piece_colors:
		if not (color is Color):
			return
		saved_colors.append(color.to_html(true))
	config.set_value("session", "available", true)
	config.set_value("session", "version", 1)
	config.set_value("session", "board", board.duplicate(true))
	config.set_value("session", "pieces", pieces.duplicate(true))
	config.set_value("session", "piece_colors", saved_colors)
	config.set_value("session", "score", score)
	config.set_value("session", "combo_streak", combo_streak)
	config.set_value("session", "combo_missed_placements", combo_missed_placements)
	config.set_value("session", "run_placements", run_placements)
	config.set_value("session", "daily_mode", daily_mode)
	config.set_value("session", "daily_date_key", daily_date_key)
	config.set_value("session", "daily_best", daily_best)
	config.set_value("session", "weekly_mode", weekly_mode)
	config.set_value("session", "weekly_week_key", weekly_week_key)
	config.set_value("session", "weekly_best", weekly_best)
	config.set_value("session", "rng_state", game_rng.state)
	config.set_value("session", "placement_note_index", placement_note_index)
	config.save("user://blocknova.cfg")
	if is_instance_valid(home_ui):
		home_ui.call("set_resume_available", true)

func _restore_saved_session() -> bool:
	if not _has_saved_session() or int(config.get_value("session", "version", 0)) != 1:
		return false
	var saved_board: Variant = config.get_value("session", "board", [])
	# Expand older 8x8 saves into the center of the 10x10 board; preserve native 10x10 saves.
	saved_board = _migrate_legacy_board(saved_board)
	var saved_pieces: Variant = config.get_value("session", "pieces", [])
	var saved_colors: Variant = config.get_value("session", "piece_colors", [])
	if not _valid_saved_board(saved_board) or not _valid_saved_pieces(saved_pieces):
		return false
	if not (saved_colors is Array) or saved_colors.size() != 3:
		return false
	var restored_colors: Array[Color] = []
	for color_text in saved_colors:
		if not (color_text is String) or color_text.is_empty():
			return false
		restored_colors.append(Color.from_string("#" + color_text.trim_prefix("#"), Color.WHITE))
	var restored_daily_mode := bool(config.get_value("session", "daily_mode", false))
	var restored_date := str(config.get_value("session", "daily_date_key", ""))
	var restored_weekly_mode := bool(config.get_value("session", "weekly_mode", false))
	var restored_week_key := str(config.get_value("session", "weekly_week_key", ""))
	if restored_daily_mode and (restored_date != _current_date_key() or restored_weekly_mode):
		return false
	if restored_weekly_mode and (restored_week_key.is_empty() or restored_week_key != _weekly_key_for_date(_current_date_key())):
		return false
	var restored_rng_state: Variant = config.get_value("session", "rng_state", null)
	if not (restored_rng_state is int):
		return false
	board = saved_board.duplicate(true)
	pieces = saved_pieces.duplicate(true)
	piece_colors = restored_colors
	score = maxi(0, int(config.get_value("session", "score", 0)))
	combo_streak = maxi(0, int(config.get_value("session", "combo_streak", 0)))
	combo_missed_placements = clampi(int(config.get_value("session", "combo_missed_placements", 0)), 0, 2)
	run_placements = clampi(int(config.get_value("session", "run_placements", 0)), 0, 1000000)
	_game_over_recorded = false
	daily_mode = restored_daily_mode
	daily_date_key = restored_date
	daily_best = maxi(0, int(config.get_value("session", "daily_best", 0)))
	if daily_mode:
		daily_best = maxi(daily_best, int(config.get_value("daily_records", daily_date_key, 0)))
	weekly_mode = restored_weekly_mode
	weekly_week_key = restored_week_key if restored_weekly_mode else ""
	weekly_best = maxi(0, int(config.get_value("session", "weekly_best", 0))) if restored_weekly_mode else 0
	if weekly_mode:
		weekly_best = maxi(weekly_best, int(config.get_value("weekly_records", weekly_week_key, 0)))
	game_rng.state = int(restored_rng_state)
	placement_note_index = posmod(int(config.get_value("session", "placement_note_index", 0)), 12)
	selected = -1
	dragging = false
	drag_cell_offset = Vector2i.ZERO
	game_over = false
	screen = Screen.PLAYING
	best = maxi(best, score)
	if is_instance_valid(home_ui):
		home_ui.call("set_best_score", best)
		home_ui.call("set_resume_available", true)
	_update_music_state()
	queue_redraw()
	return true

func _on_home_resume() -> void:
	_play_sfx("ui")
	if not _restore_saved_session():
		_clear_saved_session()
		return
	if is_instance_valid(home_ui):
		home_ui.call("set_ui_visible", false)

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_APPLICATION_PAUSED:
		_save_session()

func _layout() -> void:
	var w := size.x
	var h := size.y
	# Keep the 10x10 board broad and nearly square while preserving comfortable touch targets.
	board_size = minf(w * 0.86, h * 0.39)
	cell = board_size / GRID
	board_origin = Vector2((w - board_size) * 0.5, h * 0.228)
	tray_y = h * 0.70

func _reset_game() -> void:
	board.clear()
	for y in range(GRID):
		var row: Array = []
		for x in range(GRID):
			row.append(-1)
		board.append(row)
	score = 0
	combo_streak = 0
	combo_missed_placements = 0
	run_placements = 0
	_game_over_recorded = false
	placement_note_index = 0
	selected = -1
	dragging = false
	game_over = false
	_new_pieces()
	screen = Screen.PLAYING
	queue_redraw()

func _new_pieces() -> void:
	# On the 10x10 board, a random tray can occasionally contain only
	# shapes that do not fit even though empty cells remain. Reroll the tray
	# before declaring game over; this keeps difficulty fair without changing
	# the seeded daily-challenge sequence for a given run.
	var attempts := 0
	while attempts < 16:
		pieces.clear()
		piece_colors.clear()
		for i in range(3):
			pieces.append(SHAPES[game_rng.randi_range(0, SHAPES.size() - 1)].duplicate())
			piece_colors.append(COLORS[game_rng.randi_range(0, COLORS.size() - 1)])
		if _any_move():
			return
		attempts += 1
	# A one-cell piece fits whenever at least one board cell is empty.
	# Keep a final guaranteed option instead of ending on an unlucky tray.
	pieces[0] = SHAPES[0].duplicate()
	piece_colors[0] = COLORS[game_rng.randi_range(0, COLORS.size() - 1)]
	if not _any_move():
		game_over = true
		_play_sfx("gameover")
		_play_voice_cue("game_over")

func _draw() -> void:
	_layout()
	if is_instance_valid(home_ui):
		home_ui.call("set_ui_visible", screen == Screen.HOME)
	var w := size.x
	var h := size.y
	_draw_background()

	match screen:
		Screen.HOME:
			_draw_home()
		Screen.SETTINGS:
			_draw_settings()
		Screen.PLAYING:
			_draw_game()
		Screen.PAUSED:
			_draw_game()
			_draw_modal("PAUSED", "Take a breath. Your board is waiting.", "RESUME", "HOME")
	if screen == Screen.HOME:
		return

func _draw_home() -> void:
	if is_instance_valid(home_ui):
		return
	var w := size.x
	var h := size.y
	_draw_text("BLOCK", Vector2(0,h*0.27), 27, Color("#B85D27"), HORIZONTAL_ALIGNMENT_CENTER,w)
	_draw_text("NOVA", Vector2(0,h*0.35), 64, Color("#FFF8E8"), HORIZONTAL_ALIGNMENT_CENTER,w)
	_draw_text("THINK • PLACE • CLEAR", Vector2(0,h*0.395), 13, Color("#FFF0B0"), HORIZONTAL_ALIGNMENT_CENTER,w)
	_draw_logo_board(Vector2(w*0.5,h*0.56))
	_draw_button(Rect2(w*0.14,h*0.73,w*0.72,62),"PLAY",Color("#FF9F1C"))
	_draw_button(Rect2(w*0.14,h*0.815,w*0.72,54),"SETTINGS",Color("#159E8C"))
	_draw_text("BEST SCORE  "+str(best),Vector2(0,h*0.93),13,Color("#FFF0B0"),HORIZONTAL_ALIGNMENT_CENTER,w)

func _draw_logo_board(center: Vector2) -> void:
	if use_3d_visuals:
		return
	var unit := minf(size.x*0.105,42.0)
	var pattern := [Vector2i(-1,-1),Vector2i(0,-1),Vector2i(1,-1),Vector2i(-1,0),Vector2i(0,0),Vector2i(1,0),Vector2i(0,1),Vector2i(1,1)]
	for i in range(pattern.size()):
		var p := center+Vector2(pattern[i])*unit
		_draw_block(Rect2(p-Vector2(unit*0.43,unit*0.43),Vector2(unit-4,unit-4)),COLORS[i%COLORS.size()])

func _draw_settings() -> void:
	var w := size.x
	var h := size.y
	_draw_text("SETTINGS",Vector2(0,h*0.20),31,Color("#FFF9EF"),HORIZONTAL_ALIGNMENT_CENTER,w)
	_draw_text("MAKE THE EXPERIENCE YOURS",Vector2(0,h*0.235),11,Color("#8FA4C9"),HORIZONTAL_ALIGNMENT_CENTER,w)
	_draw_panel(Rect2(w*0.08,h*0.285,w*0.84,h*0.46),Color("#141F39"),24)
	_draw_text("HAPTIC FEEDBACK",Vector2(w*0.14,h*0.355),14,Color("#C7D2EA"))
	_draw_button(Rect2(w*0.66,h*0.33,w*0.20,42),"ON" if vibration_enabled else "OFF",Color("#27BBD4") if vibration_enabled else Color("#34415D"))
	_draw_text("SOUND EFFECTS",Vector2(w*0.14,h*0.435),14,Color("#C7D2EA"))
	_draw_button(Rect2(w*0.66,h*0.415,w*0.20,42),"ON" if sound_enabled else "OFF",Color("#8B6CFF") if sound_enabled else Color("#34415D"))
	_draw_text("BACKGROUND MUSIC",Vector2(w*0.14,h*0.52),14,Color("#C7D2EA"))
	_draw_button(Rect2(w*0.66,h*0.50,w*0.20,42),"ON" if music_enabled else "OFF",Color("#28B8E8") if music_enabled else Color("#34415D"))
	_draw_text("VOICE ANNOUNCER",Vector2(w*0.14,h*0.605),14,Color("#C7D2EA"))
	_draw_button(Rect2(w*0.66,h*0.585,w*0.20,42),"ON" if voice_enabled else "OFF",Color("#E6A83C") if voice_enabled else Color("#34415D"))
	_draw_text("Music, effects and voice can be controlled independently",Vector2(0,h*0.68),11,Color("#8294B8"),HORIZONTAL_ALIGNMENT_CENTER,w)
	_draw_text("PERSONAL BEST     "+str(best),Vector2(0,h*0.735),15,Color("#F5D77B"),HORIZONTAL_ALIGNMENT_CENTER,w)
	_draw_button(Rect2(w*0.14,h*0.78,w*0.72,58),"BACK",Color("#8B6CFF"))

func _draw_game() -> void:
	var w := size.x
	var h := size.y
	_draw_text("BLOCK NOVA",Vector2(0,h*0.075),27,Color("#F3F6FF"),HORIZONTAL_ALIGNMENT_CENTER,w)
	var challenge_title := "PUZZLE  •  THINK  •  COMBO"
	if daily_mode:
		challenge_title = "DAILY CHALLENGE  •  " + daily_date_key
	elif weekly_mode:
		challenge_title = "WEEKLY CHALLENGE  •  SAME SEED ALL WEEK"
	_draw_text(challenge_title,Vector2(0,h*0.105),10,Color("#8FA4C9"),HORIZONTAL_ALIGNMENT_CENTER,w)
	_draw_panel(Rect2(22,h*0.132,w-44,86),Color("#211D36"),20)
	_draw_text("SCORE",Vector2(42,h*0.162),14,Color("#B9C8E8"))
	_draw_text(str(score),Vector2(42,h*0.218),37,Color("#FFF8E8"))
	var visible_best: int = max(best, score)
	var best_label := "BEST  "
	if daily_mode:
		visible_best = max(daily_best, score)
		best_label = "DAY BEST  "
	elif weekly_mode:
		visible_best = max(weekly_best, score)
		best_label = "WEEK BEST  "
	_draw_text(best_label+str(visible_best),Vector2(w-205,h*0.194),16,Color("#FFE08A"))
	if combo_streak > 0:
		_draw_panel(Rect2(w*0.405,h*0.151,w*0.245,57),Color("#173E49"),15)
		_draw_text("COMBO",Vector2(w*0.405,h*0.176),12,Color("#A8F8EE"),HORIZONTAL_ALIGNMENT_CENTER,w*0.245)
		_draw_text("x"+str(combo_streak),Vector2(w*0.405,h*0.211),25,Color("#66FFF0"),HORIZONTAL_ALIGNMENT_CENTER,w*0.245)
	if combo_popup_time > 0.0 and combo_popup_level > 0:
		var pop_progress := 1.0 - combo_popup_time / 2.0
		var pop_alpha := minf(1.0, combo_popup_time * 2.8)
		var pop_scale := 1.0 + 0.28 * sin(minf(pop_progress * 2.4, 1.0) * PI)
		var popup_milestone := "NICE CHAIN!"
		match combo_popup_level:
			3: popup_milestone = "GOOD!"
			5: popup_milestone = "AMAZING!"
			8: popup_milestone = "UNSTOPPABLE!"
			10: popup_milestone = "LEGENDARY!"
			_:
				popup_milestone = "ON FIRE!" if combo_popup_level > 3 else "NICE CHAIN!"
		var pop_text := "COMBO x%d  •  %s" % [combo_popup_level, popup_milestone]
		var pop_size := int(34.0 * pop_scale)
		var pop_y := board_origin.y + board_size * 0.5 - 12.0 - pop_progress * 58.0
		draw_string(font, Vector2(3, pop_y + 5), pop_text, HORIZONTAL_ALIGNMENT_CENTER, w, pop_size + 2, Color(0.02, 0.01, 0.08, pop_alpha * 0.95))
		draw_string(font, Vector2(0, pop_y), pop_text, HORIZONTAL_ALIGNMENT_CENTER, w, pop_size, Color(1.0, 0.98, 0.82, pop_alpha))
		draw_string(font, Vector2(0, pop_y - 2), pop_text, HORIZONTAL_ALIGNMENT_CENTER, w, pop_size, Color(1.0, 0.72, 0.24, pop_alpha * 0.45))
	_draw_button(Rect2(w-65,18,44,38),"Ⅱ",Color("#805BFF"))
	_draw_text("YOUR BOARD",Vector2(board_origin.x,board_origin.y-24),12,Color("#34DDF0"))
	_draw_text("CHOOSE A SHAPE",Vector2(0,tray_y-26),12,Color("#A8B6D4"),HORIZONTAL_ALIGNMENT_CENTER,w)
	_draw_text("DRAG A SHAPE  •  CLEAR ROWS & COLUMNS",Vector2(0,h*0.94),10,Color("#7F91B6"),HORIZONTAL_ALIGNMENT_CENTER,w)
	if game_over:
		_draw_modal("NO MORE MOVES","Final score: "+str(score),"PLAY AGAIN","HOME")

func _draw_modal(heading: String, subtitle: String, primary: String, secondary: String) -> void:
	var w := size.x
	var h := size.y
	draw_rect(Rect2(Vector2.ZERO,size),Color(0.015,0.025,0.06,0.78))
	_draw_panel(Rect2(28,h*0.36,w-56,250),Color("#17223D"),22)
	_draw_text(heading,Vector2(0,h*0.43),24,Color("#F3F6FF"),HORIZONTAL_ALIGNMENT_CENTER,w)
	_draw_text(subtitle,Vector2(0,h*0.48),13,Color("#A9B7D4"),HORIZONTAL_ALIGNMENT_CENTER,w)
	_draw_button(Rect2(w*0.20,h*0.53,w*0.60,48),primary,Color("#27CFE8"))
	_draw_button(Rect2(w*0.20,h*0.59,w*0.60,42),secondary,Color("#805BFF"))

func _dominant_board_color() -> Color:
	var counts: Array[int] = []
	for i in range(COLORS.size()):
		counts.append(0)
	if board.size() == GRID:
		for row in board:
			if row is Array:
				for value in row:
					var index := int(value)
					if index >= 0 and index < counts.size():
						counts[index] += 1
	# Prefer placed tiles; only use the tray while the board is empty.
	if counts.max() == 0:
		for value in piece_colors:
			for i in range(COLORS.size()):
				if value is Color and value.is_equal_approx(COLORS[i]):
					counts[i] += 1
	var highest: int = int(counts.max())
	var candidates: Array[int] = []
	for i in range(counts.size()):
		if counts[i] == highest:
			candidates.append(i)
	# Rotate equal-count choices gently so ties do not permanently favor green/index 0.
	var dominant_index := candidates[posmod(placement_note_index, candidates.size())]
	return COLORS[dominant_index]

func _draw_background() -> void:
	# Rich violet base with cyan and purple ambient neon glows.
	var bands := 96
	for i in range(bands):
		var t := float(i) / float(bands - 1)
		var base := BACKGROUND_COLOR.lerp(BACKGROUND_GLOW.darkened(0.52), t * 0.42)
		draw_rect(Rect2(0, size.y * t, size.x, size.y / float(bands) + 2.0), base)
	# Large soft glows keep the background dimensional without distracting from gameplay.
	var cyan_glow := Color(GRID_GLOW.r, GRID_GLOW.g, GRID_GLOW.b, 0.10)
	var violet_glow := Color(BACKGROUND_GLOW.r, BACKGROUND_GLOW.g, BACKGROUND_GLOW.b, 0.20)
	draw_circle(Vector2(size.x * 0.12, size.y * 0.18), size.x * 0.62, violet_glow)
	draw_circle(Vector2(size.x * 0.88, size.y * 0.72), size.x * 0.68, cyan_glow)
	# Subtle neon grid texture.
	for i in range(1, 12):
		var x := size.x * float(i) / 12.0
		var y := size.y * float(i) / 12.0
		draw_line(Vector2(x, 0), Vector2(x, size.y), Color(GRID_COLOR.r, GRID_COLOR.g, GRID_COLOR.b, 0.13), 1.0)
		draw_line(Vector2(0, y), Vector2(size.x, y), Color(GRID_COLOR.r, GRID_COLOR.g, GRID_COLOR.b, 0.13), 1.0)

func _draw_panel(rect: Rect2,color: Color,radius: float) -> void:
	var shadow := StyleBoxFlat.new()
	shadow.bg_color = Color("#070B18")
	shadow.set_corner_radius_all(int(radius))
	shadow.shadow_color = Color(0.0, 0.0, 0.0, 0.42)
	shadow.shadow_size = 12
	shadow.shadow_offset = Vector2(0, 7)
	draw_style_box(shadow, rect)
	var panel := StyleBoxFlat.new()
	panel.bg_color = color.lerp(PANEL_COLOR, 0.28)
	panel.set_corner_radius_all(int(radius))
	panel.set_border_width_all(1)
	panel.border_color = PANEL_BORDER
	draw_style_box(panel, rect)
	draw_line(rect.position + Vector2(radius, 1.5), Vector2(rect.end.x - radius, rect.position.y + 1.5), Color(0.62, 0.86, 1.0, 0.12), 1.5, true)

func _draw_button(rect: Rect2,label: String,color: Color) -> void:
	_draw_panel(rect, color, 18)
	var sheen := StyleBoxFlat.new()
	sheen.bg_color = Color(1, 1, 1, 0.12)
	sheen.set_corner_radius_all(14)
	draw_style_box(sheen, Rect2(rect.position + Vector2(5, 4), Vector2(rect.size.x - 10, rect.size.y * 0.32)))
	_draw_text(label,Vector2(0,rect.position.y+rect.size.y*0.62),15,Color.WHITE,HORIZONTAL_ALIGNMENT_CENTER,size.x)

func _draw_text(value: String,pos: Vector2,font_size: int,color: Color,align: HorizontalAlignment=HORIZONTAL_ALIGNMENT_LEFT,width: float=-1.0) -> void:
	var text_width := width if width > 0 else 300.0
	draw_string(font, pos + Vector2(0, 2), value, align, text_width, font_size, Color(0.12, 0.16, 0.22, 0.22))
	draw_string(font,pos,value,align,text_width,font_size,color)

func _input(event: InputEvent) -> void:
	if screen == Screen.HOME and is_instance_valid(home_ui):
		# A gesture can change screens before its release event arrives.
		# Clear the owning finger even while the home UI handles the rest.
		if event is InputEventScreenTouch and not event.pressed and event.index == _active_touch_index:
			_active_touch_index = -1
		return
	if event is InputEventScreenTouch:
		if event.pressed:
			# Ignore additional fingers until the finger that began the gesture releases.
			if _active_touch_index >= 0 and _active_touch_index != event.index:
				return
			if _active_touch_index == -1:
				_active_touch_index = event.index
			_pointer_down(event.position)
		else:
			# A second finger must never release or cancel the active drag.
			if _active_touch_index != event.index:
				return
			_pointer_up(event.position)
			_active_touch_index = -1
	elif event is InputEventScreenDrag:
		if _active_touch_index != event.index:
			return
		if screen == Screen.PLAYING and selected >= 0 and selected < pieces.size() and not pieces[selected].is_empty():
			pointer=event.position
			dragging=true
			queue_redraw()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if _active_touch_index >= 0:
			return
		if event.pressed:
			_pointer_down(event.position)
		else:
			_pointer_up(event.position)
	elif event is InputEventMouseMotion and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		if _active_touch_index >= 0:
			return
		if screen == Screen.PLAYING and selected >= 0 and selected < pieces.size() and not pieces[selected].is_empty():
			pointer=event.position
			dragging=true
			queue_redraw()

func _pointer_down(pos: Vector2) -> void:
	pointer=pos
	var w := size.x
	var h := size.y
	match screen:
		Screen.HOME:
			if pos.y >= h*0.70 and pos.y <= h*0.80:
				_reset_game()
			elif pos.y >= h*0.80 and pos.y <= h*0.90:
				screen=Screen.SETTINGS
			queue_redraw()
			return
		Screen.SETTINGS:
			if pos.y >= h*0.32 and pos.y <= h*0.40 and pos.x >= w*0.60:
				_play_sfx("ui")
				vibration_enabled = not vibration_enabled
			elif pos.y >= h*0.405 and pos.y <= h*0.48 and pos.x >= w*0.60:
				_play_sfx("ui")
				sound_enabled = not sound_enabled
			elif pos.y >= h*0.49 and pos.y <= h*0.565 and pos.x >= w*0.60:
				_play_sfx("ui")
				music_enabled = not music_enabled
			elif pos.y >= h*0.575 and pos.y <= h*0.65 and pos.x >= w*0.60:
				_play_sfx("ui")
				voice_enabled = not voice_enabled
			elif pos.y >= h*0.77:
				_play_sfx("ui")
				screen=Screen.HOME
			_save_settings()
			_update_music_state()
			queue_redraw()
			return
		Screen.PAUSED:
			if pos.y >= h*0.52 and pos.y <= h*0.59:
				_play_sfx("ui")
				screen=Screen.PLAYING
			elif pos.y >= h*0.59 and pos.y <= h*0.67:
				_play_sfx("ui")
				_save_session()
				screen=Screen.HOME
				selected=-1
			queue_redraw()
			return
		Screen.PLAYING:
			if game_over:
				if pos.y >= h*0.52 and pos.y <= h*0.59:
					_play_sfx("ui")
					_restart_current_mode()
				elif pos.y >= h*0.59 and pos.y <= h*0.67:
					_play_sfx("ui")
					_clear_saved_session()
					screen=Screen.HOME
				queue_redraw()
				return
			if pos.x >= w-78 and pos.y < 70:
				_play_sfx("ui")
				screen=Screen.PAUSED
				_save_session()
				queue_redraw()
				return
			var center_y := tray_y+55
			for i in range(3):
				var center_x := w*(float(i)+0.5)/3.0
				if pos.distance_to(Vector2(center_x,center_y)) < 82 and not pieces[i].is_empty():
					var grabbed_cell := _piece_cell_under_finger(i, pos)
					if grabbed_cell.x < 0 or grabbed_cell.y < 0:
						continue
					selected=i
					_play_sfx("pickup")
					_trigger_haptic(12, 0.24)
					drag_cell_offset = grabbed_cell
					dragging=true
					queue_redraw()
					return
			if selected >= 0 and _inside_board(pos):
				_try_place(_cell_at(pos))

func _pointer_up(pos: Vector2) -> void:
	pointer=pos
	if screen == Screen.PLAYING and dragging and selected >= 0:
		if _inside_board(pos):
			_try_place(_cell_at(pos) - drag_cell_offset)
		else:
			# Releasing outside the board cancels the move instead of leaving a stale selection.
			selected = -1
	dragging=false
	drag_cell_offset = Vector2i.ZERO
	queue_redraw()

func _piece_cell_under_finger(piece_index: int, pos: Vector2) -> Vector2i:
	if piece_index < 0 or piece_index >= pieces.size() or pieces[piece_index].is_empty():
		return Vector2i.ZERO
	var shape: Array = pieces[piece_index]
	var minp := Vector2i(99, 99)
	var maxp := Vector2i.ZERO
	for c in shape:
		minp.x = mini(minp.x, c.x)
		minp.y = mini(minp.y, c.y)
		maxp.x = maxi(maxp.x, c.x)
		maxp.y = maxi(maxp.y, c.y)
	# Match the exact dimensions used by the active 3D tray renderer.
	# This keeps the grabbed logical cell aligned with the cube visible under the finger.
	var piece_extent := float(maxi(maxp.x - minp.x + 1, maxp.y - minp.y + 1))
	var unit := minf(cell * 0.44, 140.0 / piece_extent)
	var center := Vector2(size.x * (float(piece_index) + 0.5) / 3.0, tray_y + 55)
	var origin := center - Vector2((maxp.x - minp.x + 1) * unit, (maxp.y - minp.y + 1) * unit) * 0.5
	var nearest := Vector2i.ZERO
	var nearest_distance := INF
	for c in shape:
		var block_center := origin + Vector2(c - minp) * unit + Vector2(unit * 0.5, unit * 0.5)
		var distance := pos.distance_squared_to(block_center)
		if distance < nearest_distance:
			nearest_distance = distance
			nearest = c
	# Keep the broad tray hit region accessible without grabbing a piece
	# when the finger lands in empty space between or around its visible cubes.
	if nearest_distance > pow(unit * 0.62, 2.0):
		return Vector2i(-1, -1)
	return nearest

func _inside_board(pos: Vector2) -> bool:
	return pos.x>=board_origin.x and pos.y>=board_origin.y and pos.x<board_origin.x+board_size and pos.y<board_origin.y+board_size

func _cell_at(pos: Vector2) -> Vector2i:
	return Vector2i(floori((pos.x-board_origin.x)/cell),floori((pos.y-board_origin.y)/cell))

func _can_place(shape: Array,at: Vector2i) -> bool:
	# Never index the board until its dimensions have been verified.
	if board.size() != GRID or shape.is_empty():
		return false
	for y in range(GRID):
		if not (board[y] is Array) or board[y].size() != GRID:
			return false
	for c in shape:
		var x: int = at.x + c.x
		var y: int = at.y + c.y
		if x < 0 or y < 0 or x >= GRID or y >= GRID:
			return false
		if int(board[y][x]) != -1:
			return false
	return true

func _try_place(at: Vector2i) -> void:
	if selected < 0 or selected >= pieces.size() or selected >= piece_colors.size() or pieces[selected].is_empty():
		return
	var shape: Array=pieces[selected]
	if not _can_place(shape,at):
		_play_sfx("error")
		_trigger_haptic(20, 0.28)
		return
	# Validate the board before writing to avoid invalid Android grid access.
	if board.size() != GRID:
		return
	for y in range(GRID):
		if not (board[y] is Array) or board[y].size() != GRID:
			return
	var placed_cells: Array[Vector2i] = []
	for c in shape:
		placed_cells.append(at + c)
	var color_index := 0
	for i in range(COLORS.size()):
		if piece_colors[selected].is_equal_approx(COLORS[i]):
			color_index = i
			break
	var score_before := score
	for c in shape:
		var target_y: int = at.y + c.y
		var target_x: int = at.x + c.x
		if target_y < 0 or target_y >= GRID or target_x < 0 or target_x >= GRID:
			return
		var row: Array = board[target_y]
		row[target_x] = color_index
		board[target_y] = row
	score += shape.size() * 5
	_play_sfx("place", placement_note_index)
	placement_note_index = (placement_note_index + 1) % 12
	pieces[selected]=[]
	selected=-1
	var cleared := _clear_lines()
	_on_placement_resolved(placed_cells, _last_cleared_cells.duplicate(), color_index)
	if cleared > 0:
		_trigger_haptic(64 if cleared >= 2 else 40, 0.58 if cleared >= 2 else 0.42)
		_play_sfx("combo" if cleared >= 2 or combo_streak >= 1 else "clear", 0, combo_streak)
		_update_combo_streak(cleared)
		# Quadratic combo reward: every level is worth more than the level before.
		# x1 = 50, x2 = 200, x3 = 450, x5 = 1250, x10 = 5000.
		score += _combo_score_bonus(combo_streak)
		combo_popup_level = combo_streak
		combo_popup_time = 2.0
		_on_combo_triggered(combo_streak, cleared)
	else:
		_update_combo_streak(0)
		combo_popup_time = 0.0
		_trigger_haptic(22, 0.30)
	run_placements += 1
	lifetime_pieces_placed += 1
	lifetime_lines_cleared += cleared
	lifetime_total_score += maxi(score - score_before, 0)
	lifetime_best_combo = maxi(lifetime_best_combo, combo_streak)
	_save_lifetime_stats()
	if score>best:
		best=score
		_save_settings()
		if is_instance_valid(home_ui):
			home_ui.call("set_best_score", best)
	if daily_mode and not daily_date_key.is_empty() and score > daily_best:
		daily_best = score
		config.set_value("daily_records", daily_date_key, daily_best)
		config.save("user://blocknova.cfg")
	elif weekly_mode and not weekly_week_key.is_empty() and score > weekly_best:
		weekly_best = score
		config.set_value("weekly_records", weekly_week_key, weekly_best)
		config.save("user://blocknova.cfg")
		_refresh_weekly_progress_ui()
	if _all_pieces_used():
		_new_pieces()
	elif not _any_move():
		game_over=true
		_play_sfx("gameover")
		_play_voice_cue("game_over")
		_trigger_haptic(72, 0.56)
	if game_over:
		_record_game_finished()
		_record_daily_completion()
		_clear_saved_session()
	else:
		_save_session()
	queue_redraw()

func _on_placement_resolved(_placed_cells: Array[Vector2i], _cleared_cells: Array[Vector2i], _placed_color_index: int) -> void:
	# Rendering subclasses animate this event; keep the rules layer renderer-independent.
	pass

func _combo_score_bonus(level: int) -> int:
	var safe_level := maxi(level, 0)
	return 50 * safe_level * safe_level


func _update_combo_streak(cleared: int) -> void:
	# Combo accumulates every line cleared across consecutive successful placements.
	# A placement without a clear counts as one missed piece; the third miss resets it.
	if cleared > 0:
		var previous_combo := combo_streak
		combo_streak += cleared
		combo_missed_placements = 0
		# Voice milestones play once when the running combo crosses each threshold.
		for milestone in [3, 5, 8, 10]:
			if previous_combo < milestone and combo_streak >= milestone:
				_play_combo_voice(milestone)
				break
	else:
		combo_missed_placements += 1
		if combo_missed_placements >= 3:
			combo_streak = 0
			combo_missed_placements = 0


func _on_combo_triggered(_level: int, _lines: int) -> void:
	# Rendering subclasses provide the cinematic combo feedback.
	pass

func _clear_lines() -> int:
	_last_cleared_cells.clear()
	_last_cleared_colors.clear()
	if board.size() != GRID:
		return 0
	for y in range(GRID):
		if not (board[y] is Array) or board[y].size() != GRID:
			return 0
	var rows: Array[int]=[]
	var cols: Array[int]=[]
	for y in range(GRID):
		var full=true
		for x in range(GRID):
			if board[y][x]==-1:
				full=false
				break
		if full:
			rows.append(y)
	for x in range(GRID):
		var full=true
		for y in range(GRID):
			if board[y][x]==-1:
				full=false
				break
		if full:
			cols.append(x)
	for y in rows:
		for x in range(GRID):
			_last_cleared_cells.append(Vector2i(x, y))
	for x in cols:
		for y in range(GRID):
			var coordinate := Vector2i(x, y)
			if not _last_cleared_cells.has(coordinate):
				_last_cleared_cells.append(coordinate)
	for coordinate in _last_cleared_cells:
		_last_cleared_colors[coordinate] = int(board[coordinate.y][coordinate.x])
		board[coordinate.y][coordinate.x] = -1
	var cleared=rows.size()+cols.size()
	if cleared>0:
		score+=cleared*cleared*100
		if cleared>=2:
			score+=cleared*75
	return cleared

func _any_move() -> bool:
	if board.size() != GRID:
		return false
	for y in range(GRID):
		if not (board[y] is Array) or board[y].size() != GRID:
			return false
	for shape in pieces:
		if shape.is_empty():
			continue
		for y in range(GRID):
			for x in range(GRID):
				if _can_place(shape,Vector2i(x,y)):
					return true
	return false

func _all_pieces_used() -> bool:
	for piece in pieces:
		if not piece.is_empty():
			return false
	return true

func _draw_block(rect: Rect2, color: Color) -> void:
	# Retained only for the non-gameplay home logo fallback; the board itself is rendered in 3D.
	draw_rect(rect, color, true)
	draw_rect(Rect2(rect.position, Vector2(rect.size.x, 3.0)), color.lightened(0.28), true)