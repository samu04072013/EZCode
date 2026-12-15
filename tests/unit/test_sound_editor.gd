extends TestCase
## P4b - sound editor: pattern model, limits, project roundtrip and
## the pure synth math. Runs headless (no audio device needed).

const PatternScript := preload("res://src/assets/sound_editor/sound_pattern.gd")
const SynthScript := preload("res://src/assets/sound_editor/chiptune_synth.gd")


func _new_pattern() -> RefCounted:
	return PatternScript.new("test")


# --------------------------------------------------------------------------
# Note model
# --------------------------------------------------------------------------

func test_note_set_get_clear() -> void:
	var p := _new_pattern()
	assert_true(p.set_note(0, 0, 60, 2, 0.5))
	var n: Variant = p.get_note(0, 0)
	assert_not_null(n)
	assert_eq(int(n["note"]), 60)
	assert_eq(int(n["len"]), 2)
	assert_eq(float(n["vol"]), 0.5)
	assert_true(p.has_note(0, 0))
	assert_eq(p.note_count(0), 1)
	assert_eq(p.note_count(), 1)
	assert_true(p.clear_note(0, 0))
	assert_null(p.get_note(0, 0))
	assert_false(p.clear_note(0, 0))


func test_note_replace_keeps_values() -> void:
	var p := _new_pattern()
	p.set_note(0, 4, 60, 3, 0.4)
	p.set_note(0, 4, 64) # len / vol omitted -> keep
	var n: Variant = p.get_note(0, 4)
	assert_eq(int(n["note"]), 64)
	assert_eq(int(n["len"]), 3)
	assert_eq(float(n["vol"]), 0.4)
	assert_eq(p.note_count(0), 1)


func test_note_length_edit() -> void:
	var p := _new_pattern()
	p.set_note(0, 2, 64)
	assert_eq(int(p.get_note(0, 2)["len"]), 1)
	assert_true(p.set_note_len(0, 2, 3))
	assert_eq(int(p.get_note(0, 2)["len"]), 3)
	assert_true(p.set_note_len(0, 2, 0))
	assert_eq(int(p.get_note(0, 2)["len"]), 1, "len floors at 1")
	assert_true(p.set_note_len(0, 2, 999))
	assert_eq(int(p.get_note(0, 2)["len"]), PatternScript.MAX_STEPS - 2, "len clamps to pattern end")
	assert_false(p.set_note_len(1, 5, 2), "no note to edit")


func test_per_cell_volume() -> void:
	var p := _new_pattern()
	p.set_note(0, 0, 60)
	assert_true(p.set_note_vol(0, 0, 1.7))
	assert_eq(float(p.get_note(0, 0)["vol"]), 1.0)
	assert_true(p.set_note_vol(0, 0, -0.3))
	assert_eq(float(p.get_note(0, 0)["vol"]), 0.0)
	assert_false(p.set_note_vol(2, 9, 0.5))


# --------------------------------------------------------------------------
# Pattern limits
# --------------------------------------------------------------------------

func test_note_limits() -> void:
	var p := _new_pattern()
	assert_false(p.set_note(4, 0, 60), "channel out of range")
	assert_false(p.set_note(-1, 0, 60))
	assert_false(p.set_note(0, 32, 60), "step out of range")
	p.set_note(0, 0, 200)
	assert_eq(int(p.get_note(0, 0)["note"]), PatternScript.MAX_NOTE)
	p.set_note(0, 1, -5)
	assert_eq(int(p.get_note(0, 1)["note"]), PatternScript.MIN_NOTE)
	p.set_note(0, 2, 60, 1000, 5.0)
	assert_eq(int(p.get_note(0, 2)["len"]), PatternScript.MAX_STEPS - 2)
	assert_eq(float(p.get_note(0, 2)["vol"]), 1.0)


func test_bpm_and_steps_clamp() -> void:
	var p := _new_pattern()
	assert_true(p.set_bpm(10))
	assert_eq(p.bpm, PatternScript.MIN_BPM)
	assert_true(p.set_bpm(999))
	assert_eq(p.bpm, PatternScript.MAX_BPM)
	assert_false(p.set_bpm(PatternScript.MAX_BPM))
	assert_true(p.set_steps(1))
	assert_eq(p.steps, PatternScript.MIN_STEPS)
	assert_true(p.set_steps(99))
	assert_eq(p.steps, PatternScript.MAX_STEPS)


func test_steps_trim_notes() -> void:
	var p := _new_pattern()
	p.set_note(0, 10, 60, 4)
	p.set_note(1, 6, 62, 8)
	assert_true(p.set_steps(8))
	assert_null(p.get_note(0, 10), "note beyond the new end is dropped")
	assert_not_null(p.get_note(1, 6))
	assert_eq(int(p.get_note(1, 6)["len"]), 2, "held note trimmed to the end")


func test_channel_count_and_waves() -> void:
	var p := _new_pattern()
	assert_eq(p.channels.size(), 4)
	assert_true(p.set_wave(1, "triangle"))
	assert_eq(String(p.channels[1]["wave"]), "triangle")
	assert_false(p.set_wave(1, "triangle"), "same wave is a no-op")
	assert_false(p.set_wave(1, "bogus"))
	assert_false(p.set_wave(9, "saw"))


func test_mute_and_solo() -> void:
	var p := _new_pattern()
	assert_true(p.is_channel_audible(0))
	p.toggle_mute(0)
	assert_false(p.is_channel_audible(0))
	assert_true(p.is_channel_audible(1))
	p.toggle_mute(0)
	p.toggle_solo(1)
	assert_false(p.is_channel_audible(0), "solo mutes the others")
	assert_true(p.is_channel_audible(1))
	p.toggle_solo(1)
	assert_true(p.is_channel_audible(0))


func test_from_dict_is_tolerant() -> void:
	var p := _new_pattern()
	assert_eq(p.from_dict({
		"bpm": 999, "steps": 2,
		"channels": [{"wave": "bogus", "notes": [
			{"step": 99, "note": 60},
			{"step": 1, "note": 61, "len": -4, "vol": 9},
		]}],
	}), OK)
	assert_eq(p.bpm, PatternScript.MAX_BPM)
	assert_eq(p.steps, PatternScript.MIN_STEPS)
	assert_eq(p.channels.size(), 4)
	assert_eq(String(p.channels[0]["wave"]), "square")
	assert_eq(p.note_count(), 1)
	assert_eq(int(p.get_note(0, 1)["len"]), 1)
	assert_eq(float(p.get_note(0, 1)["vol"]), 1.0)
	assert_eq(p.from_dict(null), ERR_INVALID_DATA)


# --------------------------------------------------------------------------
# Save / load roundtrip through ProjectData
# --------------------------------------------------------------------------

func test_project_roundtrip() -> void:
	var p := _new_pattern()
	p.set_bpm(163)
	p.set_steps(24)
	p.set_note(0, 0, 60, 2, 0.8)
	p.set_note(3, 23, 84, 1, 0.3)
	p.set_wave(1, "triangle")

	var proj := ProjectData.new()
	proj.sounds["lead"] = p.to_dict()
	var decoded := ProjectData.new()
	assert_eq(decoded.from_dict(proj.to_dict()), OK)

	var q: RefCounted = PatternScript.new("lead")
	assert_eq(q.from_dict(decoded.sounds["lead"]), OK)
	assert_eq(q.bpm, 163)
	assert_eq(q.steps, 24)
	assert_eq(String(q.channels[1]["wave"]), "triangle")
	assert_eq(int(q.get_note(0, 0)["note"]), 60)
	assert_eq(int(q.get_note(3, 23)["note"]), 84)
	assert_eq(JSON.stringify(q.to_dict()), JSON.stringify(p.to_dict()))


func test_demo_sounds_load() -> void:
	var demo := ProjectData.new_demo()
	assert_true(demo.sounds.has("blip"))
	var p := _new_pattern()
	assert_eq(p.from_dict(demo.sounds["blip"]), OK)
	assert_eq(p.bpm, 140)
	assert_eq(p.steps, 16)
	assert_eq(p.note_count(), 3)


# --------------------------------------------------------------------------
# Music helpers
# --------------------------------------------------------------------------

func test_note_to_frequency() -> void:
	assert_true(absf(PatternScript.note_to_frequency(69) - 440.0) < 0.001, "A4 = 440")
	assert_true(absf(PatternScript.note_to_frequency(57) - 220.0) < 0.001, "octave down halves")
	assert_true(absf(PatternScript.note_to_frequency(81) - 880.0) < 0.001, "octave up doubles")
	assert_true(absf(PatternScript.note_to_frequency(60) - 261.6256) < 0.01, "middle C")


func test_note_names() -> void:
	assert_eq(PatternScript.note_name(60), "C-4")
	assert_eq(PatternScript.note_name(69), "A-4")
	assert_eq(PatternScript.note_name(61), "C#4")
	assert_eq(PatternScript.note_name(24), "C-1")


func test_step_timing() -> void:
	assert_true(absf(PatternScript.step_duration(120) - 0.125) < 0.0001)
	assert_true(absf(PatternScript.step_duration(60) - 0.25) < 0.0001)
	assert_true(absf(PatternScript.pattern_duration(32, 120) - 4.0) < 0.0001)


# --------------------------------------------------------------------------
# Synth math
# --------------------------------------------------------------------------

func test_envelope() -> void:
	assert_eq(SynthScript.envelope(0.0, 0.5, 1.0), 0.0, "starts silent")
	assert_eq(SynthScript.envelope(-0.1, 0.5, 1.0), 0.0)
	assert_eq(SynthScript.envelope(0.5, 0.5, 1.0), 0.0, "ends silent")
	assert_eq(SynthScript.envelope(0.7, 0.5, 1.0), 0.0)
	assert_gt(SynthScript.envelope(0.006, 0.5, 1.0), 0.5, "peak after attack")
	assert_gt(SynthScript.envelope(0.46, 0.5, 1.0), SynthScript.envelope(0.499, 0.5, 1.0),
		"release falls")
	var full := SynthScript.envelope(0.1, 0.5, 1.0)
	var half := SynthScript.envelope(0.1, 0.5, 0.5)
	assert_true(absf(half - full * 0.5) < 0.0001, "volume scales linearly")


func test_wave_shapes() -> void:
	assert_eq(SynthScript.wave_value("square", 0.25), 1.0)
	assert_eq(SynthScript.wave_value("square", 0.75), -1.0)
	assert_eq(SynthScript.wave_value("square", 1.25), 1.0, "phase wraps")
	assert_eq(SynthScript.wave_value("saw", 0.0), -1.0)
	assert_true(absf(SynthScript.wave_value("saw", 0.5)) < 0.0001)
	assert_true(absf(SynthScript.wave_value("triangle", 0.5) - 1.0) < 0.0001)
	assert_true(absf(SynthScript.wave_value("triangle", 0.0) + 1.0) < 0.0001)
	assert_eq(SynthScript.wave_value("bogus", 0.25), 1.0, "unknown wave falls back to square")


func test_noise_is_deterministic() -> void:
	assert_eq(SynthScript.noise_value(0.123), SynthScript.noise_value(0.123))
	assert_ne(SynthScript.noise_value(0.01), SynthScript.noise_value(0.5))
	assert_true(SynthScript.noise_value(0.01) >= -1.0 and SynthScript.noise_value(0.01) <= 1.0)


func test_synth_renders_held_note_then_silence() -> void:
	var p := _new_pattern()
	p.set_note(0, 0, 69, 4, 1.0) # A4, held for 4 steps
	var s: Node = SynthScript.new()
	s.pattern = p
	assert_eq(s.sample_at(0.0), 0.0, "envelope attack starts at zero")
	var energy := 0.0
	for i in range(1, 200):
		energy += absf(s.sample_at(float(i) / 22050.0))
	assert_gt(energy, 0.0, "the voice produces samples")
	assert_eq(s.sample_at(0.6), 0.0, "held note has released")
	s.free()


func test_synth_respects_mute() -> void:
	var p := _new_pattern()
	p.set_note(0, 0, 69, 4, 1.0)
	p.toggle_mute(0)
	var s: Node = SynthScript.new()
	s.pattern = p
	var energy := 0.0
	for i in 200:
		energy += absf(s.sample_at(float(i) / 22050.0))
	assert_eq(energy, 0.0, "muted channel is silent")
	s.free()
