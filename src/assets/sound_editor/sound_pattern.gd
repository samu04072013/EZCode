extends RefCounted
## Chiptune pattern model for the sound editor (P4b).
##
## Serialized shape matches ProjectData.sounds entries exactly:
##   { "bpm": int, "steps": int, "channels": [
##       { "wave": String, "notes": [ {"step", "note", "len", "vol"} ] } ] }
##
## Mute / solo are editor-only state and are deliberately not serialized.
## Everything here is headless-safe (no audio device, no scene tree).

const CHANNEL_COUNT := 4
const MIN_STEPS := 4
const MAX_STEPS := 32
const MIN_BPM := 40
const MAX_BPM := 300
const DEFAULT_BPM := 120
const MIN_NOTE := 24 # C1
const MAX_NOTE := 96 # C7
const DEFAULT_VOL := 0.7
const DEFAULT_LEN := 1

const WAVES := ["square", "triangle", "saw", "noise"]
const DEFAULT_WAVES := ["square", "square", "triangle", "noise"]
const WAVE_LABELS := {"square": "SQR", "triangle": "TRI", "saw": "SAW", "noise": "NSE"}
const NOTE_NAMES := ["C-", "C#", "D-", "D#", "E-", "F-", "F#", "G-", "G#", "A-", "A#", "B-"]

var sound_name := "sound"
var bpm := DEFAULT_BPM
var steps := MAX_STEPS
## Array of { wave: String, mute: bool, solo: bool, notes: Array }
var channels: Array = []


func _init(p_name := "sound") -> void:
	sound_name = String(p_name)
	reset()


## Fresh 4-channel pattern with sensible default instruments.
func reset() -> void:
	bpm = DEFAULT_BPM
	steps = MAX_STEPS
	channels.clear()
	for i in CHANNEL_COUNT:
		channels.append(_make_channel(DEFAULT_WAVES[i]))


func _make_channel(wave: String) -> Dictionary:
	return {"wave": wave, "mute": false, "solo": false, "notes": []}


func duplicate_pattern() -> RefCounted:
	var copy: RefCounted = get_script().new(sound_name)
	copy.from_dict(to_dict())
	return copy


# --------------------------------------------------------------------------
# Queries
# --------------------------------------------------------------------------

func valid_channel(ch: int) -> bool:
	return ch >= 0 and ch < CHANNEL_COUNT


func valid_step(step: int) -> bool:
	return step >= 0 and step < steps


## Index of the note on (channel, step) or -1.
func note_index(ch: int, step: int) -> int:
	if not valid_channel(ch):
		return -1
	var notes: Array = channels[ch]["notes"]
	for i in notes.size():
		if int(notes[i].get("step", -1)) == step:
			return i
	return -1


func get_note(ch: int, step: int) -> Variant:
	var i := note_index(ch, step)
	if i < 0:
		return null
	return channels[ch]["notes"][i]


func has_note(ch: int, step: int) -> bool:
	return note_index(ch, step) >= 0


func note_count(ch := -1) -> int:
	if valid_channel(ch):
		return (channels[ch]["notes"] as Array).size()
	var total := 0
	for c in channels:
		total += (c["notes"] as Array).size()
	return total


## True when the channel would be heard (mute / any-solo rules).
func is_channel_audible(ch: int) -> bool:
	if not valid_channel(ch):
		return false
	if bool(channels[ch].get("mute", false)):
		return false
	var any_solo := false
	for c in channels:
		if bool(c.get("solo", false)):
			any_solo = true
			break
	if not any_solo:
		return true
	return bool(channels[ch].get("solo", false))


# --------------------------------------------------------------------------
# Note editing
# --------------------------------------------------------------------------

## Place or replace a note. len / vol < 0 keep the existing value (or the
## defaults). Values are clamped to the pattern limits. Returns false only
## when the channel or step is out of range.
func set_note(ch: int, step: int, note: int, len := -1, vol := -1.0) -> bool:
	if not valid_channel(ch) or not valid_step(step):
		return false
	var i := note_index(ch, step)
	var out_len := DEFAULT_LEN
	var out_vol := DEFAULT_VOL
	if i >= 0:
		out_len = int(channels[ch]["notes"][i].get("len", DEFAULT_LEN))
		out_vol = float(channels[ch]["notes"][i].get("vol", DEFAULT_VOL))
	if len >= 0:
		out_len = len
	if vol >= 0.0:
		out_vol = vol
	out_len = clampi(out_len, 1, steps - step)
	out_vol = clampf(out_vol, 0.0, 1.0)
	var entry := {
		"step": step,
		"note": clampi(note, MIN_NOTE, MAX_NOTE),
		"len": out_len,
		"vol": out_vol,
	}
	if i >= 0:
		channels[ch]["notes"][i] = entry
	else:
		channels[ch]["notes"].append(entry)
		_sort_notes(ch)
	return true


func clear_note(ch: int, step: int) -> bool:
	var i := note_index(ch, step)
	if i < 0:
		return false
	channels[ch]["notes"].remove_at(i)
	return true


func set_note_len(ch: int, step: int, len: int) -> bool:
	var n: Variant = get_note(ch, step)
	if n == null:
		return false
	n["len"] = clampi(len, 1, steps - step)
	return true


func set_note_vol(ch: int, step: int, vol: float) -> bool:
	var n: Variant = get_note(ch, step)
	if n == null:
		return false
	n["vol"] = clampf(vol, 0.0, 1.0)
	return true


# --------------------------------------------------------------------------
# Pattern-wide settings
# --------------------------------------------------------------------------

func set_bpm(value: int) -> bool:
	var v := clampi(value, MIN_BPM, MAX_BPM)
	if v == bpm:
		return false
	bpm = v
	return true


## Resize the pattern (4..32 steps). Notes past the end are dropped and
## held notes are trimmed to the new end.
func set_steps(value: int) -> bool:
	var v := clampi(value, MIN_STEPS, MAX_STEPS)
	if v == steps:
		return false
	steps = v
	for ch in channels:
		var kept: Array = []
		for n in ch["notes"]:
			var st := int(n.get("step", 0))
			if st >= steps:
				continue
			n["len"] = clampi(int(n.get("len", 1)), 1, steps - st)
			kept.append(n)
		ch["notes"] = kept
	return true


func set_wave(ch: int, wave: String) -> bool:
	if not valid_channel(ch) or not WAVES.has(wave):
		return false
	if String(channels[ch]["wave"]) == wave:
		return false
	channels[ch]["wave"] = wave
	return true


func toggle_mute(ch: int) -> bool:
	if not valid_channel(ch):
		return false
	channels[ch]["mute"] = not bool(channels[ch]["mute"])
	return true


func toggle_solo(ch: int) -> bool:
	if not valid_channel(ch):
		return false
	channels[ch]["solo"] = not bool(channels[ch]["solo"])
	return true


# --------------------------------------------------------------------------
# Serialization (ProjectData schema)
# --------------------------------------------------------------------------

func to_dict() -> Dictionary:
	var chans: Array = []
	for c in channels:
		var notes: Array = []
		for n in c["notes"]:
			notes.append({
				"step": int(n.get("step", 0)),
				"note": int(n.get("note", 60)),
				"len": int(n.get("len", 1)),
				"vol": float(n.get("vol", DEFAULT_VOL)),
			})
		chans.append({"wave": String(c.get("wave", "square")), "notes": notes})
	return {"bpm": bpm, "steps": steps, "channels": chans}


## Tolerant: missing / malformed fields fall back to defaults and values
## are clamped into the supported ranges. Mute / solo survive a reload.
func from_dict(d: Variant) -> Error:
	if not d is Dictionary:
		return ERR_INVALID_DATA
	var src: Dictionary = d
	var old_mutes: Array = []
	var old_solos: Array = []
	for c in channels:
		old_mutes.append(bool(c.get("mute", false)))
		old_solos.append(bool(c.get("solo", false)))

	bpm = clampi(int(src.get("bpm", DEFAULT_BPM)), MIN_BPM, MAX_BPM)
	steps = clampi(int(src.get("steps", MAX_STEPS)), MIN_STEPS, MAX_STEPS)

	var src_channels: Variant = src.get("channels", [])
	channels.clear()
	for i in CHANNEL_COUNT:
		var mute := bool(old_mutes[i]) if i < old_mutes.size() else false
		var solo := bool(old_solos[i]) if i < old_solos.size() else false
		var ch := _make_channel(DEFAULT_WAVES[i])
		ch["mute"] = mute
		ch["solo"] = solo
		if src_channels is Array and i < (src_channels as Array).size() and src_channels[i] is Dictionary:
			var c: Dictionary = src_channels[i]
			var wave := String(c.get("wave", ch["wave"]))
			if WAVES.has(wave):
				ch["wave"] = wave
			var notes: Variant = c.get("notes", [])
			if notes is Array:
				for n in notes:
					if not n is Dictionary:
						continue
					var st := int(n.get("step", -1))
					if st < 0 or st >= steps:
						continue
					ch["notes"].append({
						"step": st,
						"note": clampi(int(n.get("note", 60)), MIN_NOTE, MAX_NOTE),
						"len": clampi(int(n.get("len", 1)), 1, steps - st),
						"vol": clampf(float(n.get("vol", DEFAULT_VOL)), 0.0, 1.0),
					})
		_dedupe_notes(ch)
		channels.append(ch)
	return OK


func _dedupe_notes(ch: Dictionary) -> void:
	var by_step := {}
	for n in ch["notes"]:
		by_step[int(n["step"])] = n
	var out: Array = by_step.values()
	out.sort_custom(func(a, b): return int(a["step"]) < int(b["step"]))
	ch["notes"] = out


func _sort_notes(ch: int) -> void:
	(channels[ch]["notes"] as Array).sort_custom(func(a, b): return int(a["step"]) < int(b["step"]))


# --------------------------------------------------------------------------
# Music helpers (pure, used by the synth and the tests)
# --------------------------------------------------------------------------

## MIDI note -> Hz. A4 (69) = 440.
static func note_to_frequency(note: int) -> float:
	return 440.0 * pow(2.0, (float(note) - 69.0) / 12.0)


## "C-4" / "A#5" style tracker name.
static func note_name(note: int) -> String:
	var n := clampi(note, 0, 127)
	return "%s%d" % [NOTE_NAMES[n % 12], n / 12 - 1]


## One tracker step = a 16th note.
static func step_duration(p_bpm: int) -> float:
	return 60.0 / float(clampi(p_bpm, MIN_BPM, MAX_BPM)) / 4.0


## Seconds for a whole pattern at the current tempo.
static func pattern_duration(p_steps: int, p_bpm: int) -> float:
	return float(p_steps) * step_duration(p_bpm)
