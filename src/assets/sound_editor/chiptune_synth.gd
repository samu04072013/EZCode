extends Node
## Chiptune synthesizer + sequencer for the sound editor (P4b).
##
## Real audio: an AudioStreamGenerator is fed synthesized samples every
## frame from the active pattern (4 channels, simple oscillators with an
## AD envelope). The pure waveform / envelope / frequency math is static
## so the headless tests never need an audio device.
##
## The synth is owned by the sound editor scene; pattern is a
## SoundPattern instance (see sound_pattern.gd).

signal step_changed(step: int)
signal playback_finished

const PatternScript := preload("res://src/assets/sound_editor/sound_pattern.gd")

const MIX_RATE := 22050.0
const BUFFER_LENGTH := 0.12
const CHANNEL_GAIN := 0.26
const ATTACK := 0.006
const SUSTAIN := 0.62

var pattern: RefCounted = null
var playing := false
var looping := true

var _player: AudioStreamPlayer = null
var _playback: AudioStreamGeneratorPlayback = null
var _time := 0.0
var _phases := PackedFloat64Array([0.0, 0.0, 0.0, 0.0])
## Per channel: {} or { t0, dur, freq, vol, wave }
var _voices: Array = [{}, {}, {}, {}]
var _last_step := -1


func _ready() -> void:
	set_process(true)


func _process(_delta: float) -> void:
	if playing:
		_fill_buffer()


func _exit_tree() -> void:
	stop()


# --------------------------------------------------------------------------
# Transport
# --------------------------------------------------------------------------

func start(from_step := 0) -> void:
	if pattern == null:
		return
	_ensure_player()
	if _player == null or _playback == null:
		return
	if not _player.playing:
		_player.play()
		_playback = _player.get_stream_playback() as AudioStreamGeneratorPlayback
	if _playback == null:
		return
	playing = true
	_time = float(maxi(from_step, 0)) * PatternScript.step_duration(pattern.bpm)
	_last_step = -1
	_voices = [{}, {}, {}, {}]
	_phases = PackedFloat64Array([0.0, 0.0, 0.0, 0.0])
	_fill_buffer()


func stop() -> void:
	playing = false
	if _player != null and _player.playing:
		_player.stop()
	_playback = null
	_voices = [{}, {}, {}, {}]
	_last_step = -1


func toggle() -> void:
	if playing:
		stop()
	else:
		start(0)


func _ensure_player() -> void:
	if _player != null:
		return
	if not is_inside_tree():
		return
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = MIX_RATE
	gen.buffer_length = BUFFER_LENGTH
	_player = AudioStreamPlayer.new()
	_player.name = "SynthPlayer"
	_player.stream = gen
	_player.bus = &"Master"
	add_child(_player)
	_player.play()
	_playback = _player.get_stream_playback() as AudioStreamGeneratorPlayback


# --------------------------------------------------------------------------
# Sample rendering
# --------------------------------------------------------------------------

func _fill_buffer() -> void:
	if _playback == null or pattern == null:
		return
	var frames := _playback.get_frames_available()
	if frames <= 0:
		return
	var buf := PackedVector2Array()
	buf.resize(frames)
	var total := PatternScript.pattern_duration(pattern.steps, pattern.bpm)
	var finished := false
	for i in frames:
		if _time >= total:
			if looping:
				_time = fmod(_time, total)
				_last_step = -1
			else:
				finished = true
				break
		var s := _sample_at(_time)
		_time += 1.0 / MIX_RATE
		buf[i] = Vector2(s, s)
	if buf.size() > 0:
		_playback.push_buffer(buf)
	if finished:
		stop()
		playback_finished.emit()


func _sample_at(t: float) -> float:
	if pattern == null:
		return 0.0
	var step_len: float = PatternScript.step_duration(pattern.bpm)
	var steps: int = maxi(pattern.steps, 1)
	var step := int(t / step_len) % steps
	if step != _last_step:
		_last_step = step
		_trigger_step(step, t)
		step_changed.emit(step)

	var mix := 0.0
	for ch in PatternScript.CHANNEL_COUNT:
		var v: Dictionary = _voices[ch]
		if v.is_empty():
			continue
		var age := t - float(v["t0"])
		var dur := float(v["dur"])
		if age < 0.0 or age >= dur:
			_voices[ch] = {}
			continue
		var freq := float(v["freq"])
		_phases[ch] = fposmod(_phases[ch] + freq / MIX_RATE, 1.0)
		var amp := envelope(age, dur, float(v["vol"]))
		mix += wave_value(String(v["wave"]), _phases[ch]) * amp * CHANNEL_GAIN
	return clampf(mix, -1.0, 1.0)


func _trigger_step(step: int, t: float) -> void:
	if pattern == null:
		return
	var step_len: float = PatternScript.step_duration(pattern.bpm)
	for ch in PatternScript.CHANNEL_COUNT:
		if not pattern.is_channel_audible(ch):
			_voices[ch] = {}
			continue
		var n: Variant = pattern.get_note(ch, step)
		if n == null:
			continue
		var hold := int(n.get("len", 1))
		_voices[ch] = {
			"t0": t,
			"dur": maxf(float(hold) * step_len, 0.02),
			"freq": PatternScript.note_to_frequency(int(n.get("note", 60))),
			"vol": float(n.get("vol", 0.7)),
			"wave": String(pattern.channels[ch].get("wave", "square")),
		}


# --------------------------------------------------------------------------
# Pure DSP math (headless-testable)
# --------------------------------------------------------------------------

## AD envelope: quick attack, linear decay to sustain, short release.
static func envelope(age: float, duration: float, vol := 1.0) -> float:
	if duration <= 0.0 or age < 0.0 or age >= duration:
		return 0.0
	var attack := minf(ATTACK, duration * 0.2)
	var release := minf(0.045, duration * 0.35)
	var amp := 1.0
	if age < attack:
		amp = age / attack
	else:
		var decay_span := maxf(duration - attack - release, 0.0001)
		var k := clampf((age - attack) / decay_span, 0.0, 1.0)
		amp = lerpf(1.0, SUSTAIN, k)
		if age > duration - release:
			amp *= clampf((duration - age) / release, 0.0, 1.0)
	return amp * clampf(vol, 0.0, 1.0)


## One oscillator sample for a phase in [0, 1).
static func wave_value(wave: String, phase: float) -> float:
	var p := fposmod(phase, 1.0)
	match wave:
		"triangle":
			return 1.0 - 4.0 * absf(p - 0.5)
		"saw":
			return 2.0 * p - 1.0
		"noise":
			return noise_value(p)
		_:
			return 1.0 if p < 0.5 else -1.0


## Deterministic stepped noise so captures and tests are reproducible.
static func noise_value(phase: float) -> float:
	var i := int(floor(fposmod(phase, 1.0) * 64.0))
	var h := (i * 1103515245 + 12345) & 0x7fffffff
	return float(h % 2001) / 1000.0 - 1.0
