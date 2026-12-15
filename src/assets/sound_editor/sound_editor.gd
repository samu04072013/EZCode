extends Control
## P4b - Chiptune sound editor.
##
## Tracker (4 channels x 32 steps) + 2-octave piano entry, per-channel
## waveform, real synthesized playback, sound list CRUD and undo/redo.
## The pattern model lives in sound_pattern.gd, the synth in
## chiptune_synth.gd so both are headless-testable.

const PatternScript := preload("res://src/assets/sound_editor/sound_pattern.gd")
const SynthScript := preload("res://src/assets/sound_editor/chiptune_synth.gd")
const GridScript := preload("res://src/assets/sound_editor/tracker_grid.gd")
const PianoScript := preload("res://src/assets/sound_editor/piano_popup.gd")
const WavePreviewScript := preload("res://src/assets/sound_editor/wave_preview.gd")
const UndoScript := preload("res://src/assets/sound_editor/undo_stack.gd")
const PromptScript := preload("res://src/assets/sound_editor/name_prompt.gd")

var pattern: RefCounted = null
var synth: Node = null
var undo: RefCounted = null
var sound_name := ""
var selected_channel := 0
var selected_step := 0
var _last_note := 60
var _pending_prompt := ""

# Widgets -------------------------------------------------------------------
var _grid: Control = null
var _piano: Control = null
var _prompt: Control = null
var _wave_preview: Control = null
var _sound_list: VBoxContainer = null
var _sound_buttons := {}
var _sound_group: ButtonGroup = null
var _play_button: Button = null
var _loop_button: Button = null
var _undo_button: Button = null
var _redo_button: Button = null
var _save_label: Label = null
var _channel_label: Label = null
var _cell_title: Label = null
var _freq_label: Label = null
var _mute_button: Button = null
var _solo_button: Button = null
var _wave_buttons: Array = []
var _value_labels := {}
var _value_buttons := {}


func _ready() -> void:
	theme = App.theme
	set_anchors_preset(Control.PRESET_FULL_RECT)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL

	synth = SynthScript.new()
	synth.name = "ChiptuneSynth"
	add_child(synth)
	undo = UndoScript.new()

	_build()

	synth.step_changed.connect(_on_playhead)
	synth.playback_finished.connect(_on_playback_finished)
	App.project_changed.connect(_on_project_changed)

	var ids: Array = App.project.sound_ids()
	if ids.is_empty():
		App.project.sounds["sound_1"] = _empty_sound_dict()
		ids = ["sound_1"]
	_load_sound(String(ids[0]), true)
	_grid.grab_focus()

	var extra := String(App.debug_flags.get("extra", ""))
	if extra == "piano":
		call_deferred("_open_piano")
	elif extra == "playing":
		call_deferred("_toggle_play")


# --------------------------------------------------------------------------
# UI construction
# --------------------------------------------------------------------------

func _build() -> void:
	var root := HBoxContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 10)
	add_child(root)

	root.add_child(_build_left_panel())
	root.add_child(_build_center_panel())
	root.add_child(_build_right_panel())

	_piano = PianoScript.new()
	add_child(_piano)
	_piano.note_chosen.connect(_on_piano_note)
	_piano.closed.connect(func() -> void: _grid.grab_focus())

	_prompt = PromptScript.new()
	add_child(_prompt)
	_prompt.submitted.connect(_on_prompt_submitted)
	_prompt.cancelled.connect(_on_prompt_cancelled)


func _build_left_panel() -> Control:
	var panel := PanelContainer.new()
	panel.theme_type_variation = "Raised"
	panel.custom_minimum_size = Vector2(214, 0)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	panel.add_child(v)

	var head := HBoxContainer.new()
	var title := Label.new()
	title.text = "SOUNDS"
	title.theme_type_variation = "Badge"
	head.add_child(title)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(spacer)
	head.add_child(_badge("♪ SFX"))
	v.add_child(head)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(scroll)
	_sound_list = VBoxContainer.new()
	_sound_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_sound_list.add_theme_constant_override("separation", 4)
	scroll.add_child(_sound_list)

	var actions := GridContainer.new()
	actions.columns = 2
	actions.add_theme_constant_override("h_separation", 4)
	actions.add_theme_constant_override("v_separation", 4)
	var new_btn := _small_button("New", "GhostButton")
	new_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	new_btn.pressed.connect(_prompt_new)
	actions.add_child(new_btn)
	var dup_btn := _small_button("Dup", "GhostButton")
	dup_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dup_btn.pressed.connect(_duplicate_sound)
	actions.add_child(dup_btn)
	var rename_btn := _small_button("Rename", "GhostButton")
	rename_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rename_btn.pressed.connect(_prompt_rename)
	actions.add_child(rename_btn)
	var del_btn := _small_button("Delete", "GhostButton")
	del_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	del_btn.pressed.connect(_delete_sound)
	actions.add_child(del_btn)
	v.add_child(actions)

	var sep := HSeparator.new()
	v.add_child(sep)

	var hist := HBoxContainer.new()
	hist.add_theme_constant_override("separation", 4)
	_undo_button = _small_button("Undo", "GhostButton")
	_undo_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_undo_button.pressed.connect(_undo_last)
	hist.add_child(_undo_button)
	_redo_button = _small_button("Redo", "GhostButton")
	_redo_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_redo_button.pressed.connect(_redo_last)
	hist.add_child(_redo_button)
	v.add_child(hist)

	var save := _small_button("Save Project", "PrimaryButton")
	save.pressed.connect(_save_project)
	v.add_child(save)
	_save_label = Label.new()
	_save_label.theme_type_variation = "Faint"
	_save_label.text = "edits sync to the project"
	_save_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_save_label)
	return panel


func _build_center_panel() -> Control:
	var panel := PanelContainer.new()
	panel.theme_type_variation = "Raised"
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	panel.add_child(v)

	var head := HBoxContainer.new()
	var title := Label.new()
	title.text = "TRACKER"
	title.theme_type_variation = "Badge"
	head.add_child(title)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(spacer)
	head.add_child(_badge("4 CH · 32 STEP"))
	v.add_child(head)

	_grid = GridScript.new()
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_grid.cursor_changed.connect(_on_grid_cursor)
	_grid.cell_activated.connect(_on_cell_activated)
	_grid.cell_cleared.connect(_on_cell_cleared)
	_grid.length_adjusted.connect(_on_length_adjusted)
	_grid.request_play.connect(_toggle_play)
	v.add_child(_grid)

	var hint := Label.new()
	hint.theme_type_variation = "Faint"
	hint.text = "D-PAD Move  ·  A Edit note  ·  B Clear  ·  Y Play  ·  L/R Length"
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(hint)
	return panel


func _build_right_panel() -> Control:
	var panel := PanelContainer.new()
	panel.theme_type_variation = "Raised"
	panel.custom_minimum_size = Vector2(258, 0)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	panel.add_child(v)

	# Transport ------------------------------------------------------------
	v.add_child(_section("TRANSPORT"))
	var transport := HBoxContainer.new()
	transport.add_theme_constant_override("separation", 6)
	_play_button = _small_button("▶ Play", "PrimaryButton")
	_play_button.custom_minimum_size = Vector2(104, 30)
	_play_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_play_button.pressed.connect(_toggle_play)
	transport.add_child(_play_button)
	_loop_button = _small_button("Loop")
	_loop_button.toggle_mode = true
	_loop_button.button_pressed = true
	_loop_button.custom_minimum_size = Vector2(60, 30)
	_loop_button.pressed.connect(_toggle_loop)
	transport.add_child(_loop_button)
	v.add_child(transport)

	# Tempo ---------------------------------------------------------------
	v.add_child(_section("TEMPO"))
	v.add_child(_value_row("BPM", "bpm", _change_bpm.bind(-5), _change_bpm.bind(5)))
	v.add_child(_value_row("STEPS", "steps", _change_steps.bind(-4), _change_steps.bind(4)))

	# Channel -------------------------------------------------------------
	_channel_label = _section("CHANNEL 1")
	v.add_child(_channel_label)
	var waves := HBoxContainer.new()
	waves.add_theme_constant_override("separation", 4)
	for i in PatternScript.CHANNEL_COUNT:
		var idx := i
		var wave: String = PatternScript.WAVES[i]
		var b := _small_button(String(PatternScript.WAVE_LABELS[wave]), "GhostButton")
		b.toggle_mode = true
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(0, 26)
		b.pressed.connect(_set_wave.bind(idx))
		waves.add_child(b)
		_wave_buttons.append(b)
	v.add_child(waves)
	var flags := HBoxContainer.new()
	flags.add_theme_constant_override("separation", 4)
	_mute_button = _small_button("Mute", "GhostButton")
	_mute_button.toggle_mode = true
	_mute_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mute_button.pressed.connect(_toggle_mute)
	flags.add_child(_mute_button)
	_solo_button = _small_button("Solo", "GhostButton")
	_solo_button.toggle_mode = true
	_solo_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_solo_button.pressed.connect(_toggle_solo)
	flags.add_child(_solo_button)
	v.add_child(flags)

	_wave_preview = WavePreviewScript.new()
	_wave_preview.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(_wave_preview)

	# Cell inspector --------------------------------------------------------
	_cell_title = _section("CELL 00")
	v.add_child(_cell_title)
	v.add_child(_value_row("NOTE", "note", _change_note.bind(-1), _change_note.bind(1)))
	v.add_child(_value_row("LEN", "len", _change_len.bind(-1), _change_len.bind(1)))
	v.add_child(_value_row("VOL", "vol", _change_vol.bind(-0.05), _change_vol.bind(0.05)))

	_freq_label = Label.new()
	_freq_label.theme_type_variation = "Faint"
	_freq_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_freq_label)

	var tail := Control.new()
	tail.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(tail)
	return panel


func _section(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.theme_type_variation = "Badge"
	return l


func _badge(text: String) -> Control:
	var p := PanelContainer.new()
	p.theme_type_variation = "Chip"
	var l := Label.new()
	l.text = text
	l.theme_type_variation = "Faint"
	p.add_child(l)
	return p


func _small_button(text: String, variation := "GhostButton") -> Button:
	var b := Button.new()
	b.text = text
	b.theme_type_variation = variation
	b.focus_mode = Control.FOCUS_ALL
	b.add_theme_font_size_override("font_size", 14)
	b.custom_minimum_size = Vector2(0, 26)
	return b


func _value_row(title: String, key: String, on_minus: Callable, on_plus: Callable) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	var l := Label.new()
	l.text = title
	l.theme_type_variation = "Faint"
	l.custom_minimum_size = Vector2(46, 0)
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(l)
	var minus := _small_button("-")
	minus.custom_minimum_size = Vector2(26, 24)
	minus.pressed.connect(on_minus)
	row.add_child(minus)
	var value := Label.new()
	value.theme_type_variation = "MonoSmall"
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	value.custom_minimum_size = Vector2(52, 0)
	value.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(value)
	var plus := _small_button("+")
	plus.custom_minimum_size = Vector2(26, 24)
	plus.pressed.connect(on_plus)
	row.add_child(plus)
	_value_labels[key] = value
	_value_buttons[key] = [minus, plus]
	return row


# --------------------------------------------------------------------------
# Sound document
# --------------------------------------------------------------------------

func _empty_sound_dict() -> Dictionary:
	var p: RefCounted = PatternScript.new("sound")
	return p.to_dict()


func _load_sound(name: String, force := false) -> void:
	if App.project == null:
		return
	if not force and name == sound_name and pattern != null:
		return
	if synth.playing:
		synth.stop()
		_set_playing(false)
	sound_name = name
	pattern = PatternScript.new(name)
	pattern.from_dict(App.project.sounds.get(name, {}))
	synth.pattern = pattern
	undo.clear()
	selected_channel = 0
	selected_step = 0
	_grid.set_pattern(pattern)
	_grid.set_cursor(0, 0, false)
	_rebuild_sound_list()
	_refresh_all()
	_update_undo_buttons()


func _sync_project() -> void:
	if App.project == null or sound_name == "" or pattern == null:
		return
	App.project.sounds[sound_name] = pattern.to_dict()
	_update_sound_selection()


func _save_project() -> void:
	_sync_project()
	App.save_now()


func _on_project_changed() -> void:
	if App.project == null:
		return
	_rebuild_sound_list()
	if App.project.sounds.has(sound_name):
		pattern.from_dict(App.project.sounds[sound_name])
		_refresh_all()
	else:
		var ids: Array = App.project.sound_ids()
		if ids.is_empty():
			App.project.sounds["sound_1"] = _empty_sound_dict()
			ids = ["sound_1"]
		_load_sound(String(ids[0]), true)


func _unique_name(base: String) -> String:
	if not App.project.sounds.has(base):
		return base
	var i := 2
	while App.project.sounds.has("%s_%d" % [base, i]):
		i += 1
	return "%s_%d" % [base, i]


func _prompt_new() -> void:
	_pending_prompt = "new"
	_prompt.open("NEW SOUND", _unique_name("sound"))


func _prompt_rename() -> void:
	_pending_prompt = "rename"
	_prompt.open("RENAME SOUND", sound_name)


func _on_prompt_submitted(text: String) -> void:
	var clean := _sanitize_name(text)
	if clean == "":
		App.toast("Name cannot be empty")
		return
	if clean != sound_name and App.project.sounds.has(clean):
		App.toast("'%s' already exists" % clean)
		return
	match _pending_prompt:
		"new":
			App.project.sounds[clean] = _empty_sound_dict()
			_load_sound(clean, true)
		"rename":
			_rename_sound(clean)
	_pending_prompt = ""
	_grid.grab_focus()


func _on_prompt_cancelled() -> void:
	_pending_prompt = ""
	_grid.grab_focus()


func _sanitize_name(text: String) -> String:
	var clean := text.strip_edges()
	clean = clean.replace("/", "_").replace(":", "_").replace("\\", "_")
	return clean.left(24)


func _rename_sound(new_name: String) -> void:
	if new_name == sound_name:
		return
	var reordered := {}
	for k in App.project.sounds:
		if String(k) == sound_name:
			reordered[new_name] = App.project.sounds[k]
		else:
			reordered[k] = App.project.sounds[k]
	App.project.sounds = reordered
	sound_name = new_name
	pattern.sound_name = new_name
	_rebuild_sound_list()
	_refresh_all()
	App.toast("Renamed to %s" % new_name)


func _duplicate_sound() -> void:
	var copy_name := _unique_name(sound_name + "_copy")
	App.project.sounds[copy_name] = pattern.to_dict().duplicate(true)
	_load_sound(copy_name, true)
	App.toast("Duplicated as %s" % copy_name)


func _delete_sound() -> void:
	if App.project.sounds.size() <= 1:
		App.toast("Keep at least one sound")
		return
	App.project.sounds.erase(sound_name)
	var ids: Array = App.project.sound_ids()
	_load_sound(String(ids[0]), true)
	App.toast("Sound deleted")


func _rebuild_sound_list() -> void:
	if _sound_list == null:
		return
	var focus_inside := false
	var owner := get_viewport().gui_get_focus_owner()
	if owner != null and _sound_list.is_ancestor_of(owner):
		focus_inside = true
	for c in _sound_list.get_children():
		c.queue_free()
	_sound_buttons.clear()
	_sound_group = ButtonGroup.new()
	for id in App.project.sound_ids():
		var sid := String(id)
		var b := Button.new()
		b.theme_type_variation = "GhostButton"
		b.toggle_mode = true
		b.button_group = _sound_group
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size = Vector2(0, 32)
		b.add_theme_font_size_override("font_size", 15)
		b.pressed.connect(_load_sound.bind(sid))
		_sound_list.add_child(b)
		b.focus_neighbor_right = b.get_path_to(_grid) if _grid != null else NodePath()
		_sound_buttons[sid] = b
	_update_sound_selection()
	if focus_inside and _sound_buttons.has(sound_name):
		(_sound_buttons[sound_name] as Button).grab_focus()


func _update_sound_selection() -> void:
	for id in _sound_buttons:
		var b: Button = _sound_buttons[id]
		b.set_pressed_no_signal(String(id) == sound_name)
		b.text = _sound_button_text(String(id))


func _sound_button_text(id: String) -> String:
	var data: Dictionary = App.project.sounds.get(id, {})
	var count := 0
	for ch in data.get("channels", []):
		if ch is Dictionary and ch.get("notes") is Array:
			count += (ch["notes"] as Array).size()
	return "%s   %d" % [id, count]


# --------------------------------------------------------------------------
# Editing
# --------------------------------------------------------------------------

func _apply_edit(fn: Callable) -> void:
	if pattern == null:
		return
	var before := JSON.stringify(pattern.to_dict())
	fn.call()
	var after := JSON.stringify(pattern.to_dict())
	if before == after:
		_refresh_all()
		return
	undo.push({"before": before, "after": after})
	_sync_project()
	_refresh_all()
	_update_undo_buttons()


func _undo_last() -> void:
	var cmd: Variant = undo.undo()
	if cmd == null:
		return
	pattern.from_dict(JSON.parse_string(String(cmd["before"])))
	_after_history()


func _redo_last() -> void:
	var cmd: Variant = undo.redo()
	if cmd == null:
		return
	pattern.from_dict(JSON.parse_string(String(cmd["after"])))
	_after_history()


func _after_history() -> void:
	_sync_project()
	_grid.set_cursor(selected_channel, mini(selected_step, pattern.steps - 1))
	_refresh_all()
	_update_undo_buttons()


func _update_undo_buttons() -> void:
	if _undo_button != null:
		_undo_button.disabled = not undo.can_undo()
	if _redo_button != null:
		_redo_button.disabled = not undo.can_redo()


# Simple bound mutators so undo lambdas never rely on capture semantics.
func _do_set_note(ch: int, step: int, note: int, ln: int, vol: float) -> void:
	pattern.set_note(ch, step, note, ln, vol)


func _do_clear(ch: int, step: int) -> void:
	pattern.clear_note(ch, step)


func _do_len(ch: int, step: int, ln: int) -> void:
	pattern.set_note_len(ch, step, ln)


func _do_vol(ch: int, step: int, vol: float) -> void:
	pattern.set_note_vol(ch, step, vol)


func _do_bpm(value: int) -> void:
	pattern.set_bpm(value)


func _do_steps(value: int) -> void:
	pattern.set_steps(value)


func _do_wave(ch: int, wave: String) -> void:
	pattern.set_wave(ch, wave)


func _change_note(delta: int) -> void:
	var n: Variant = pattern.get_note(selected_channel, selected_step)
	var note := _last_note
	var ln := 1
	var vol: float = PatternScript.DEFAULT_VOL
	if n != null:
		note = int(n.get("note", _last_note))
		ln = int(n.get("len", 1))
		vol = float(n.get("vol", PatternScript.DEFAULT_VOL))
	note = clampi(note + delta, PatternScript.MIN_NOTE, PatternScript.MAX_NOTE)
	_last_note = note
	_apply_edit(_do_set_note.bind(selected_channel, selected_step, note, ln, vol))


func _change_len(delta: int) -> void:
	var n: Variant = pattern.get_note(selected_channel, selected_step)
	if n == null:
		return
	var ln := clampi(int(n.get("len", 1)) + delta, 1, pattern.steps - selected_step)
	_apply_edit(_do_len.bind(selected_channel, selected_step, ln))


func _change_vol(delta: float) -> void:
	var n: Variant = pattern.get_note(selected_channel, selected_step)
	if n == null:
		return
	var vol := clampf(float(n.get("vol", PatternScript.DEFAULT_VOL)) + delta, 0.0, 1.0)
	vol = roundf(vol * 100.0) / 100.0
	_apply_edit(_do_vol.bind(selected_channel, selected_step, vol))


func _change_bpm(delta: int) -> void:
	_apply_edit(_do_bpm.bind(pattern.bpm + delta))


func _change_steps(delta: int) -> void:
	var target := clampi(pattern.steps + delta, PatternScript.MIN_STEPS, PatternScript.MAX_STEPS)
	if target == pattern.steps:
		return
	_apply_edit(_do_steps.bind(target))
	_grid.set_cursor(selected_channel, mini(selected_step, pattern.steps - 1))


func _set_wave(idx: int) -> void:
	var wave: String = PatternScript.WAVES[idx]
	_apply_edit(_do_wave.bind(selected_channel, wave))


func _toggle_mute() -> void:
	pattern.toggle_mute(selected_channel)
	_refresh_channel_section()
	_grid.queue_redraw()


func _toggle_solo() -> void:
	pattern.toggle_solo(selected_channel)
	_refresh_channel_section()
	_grid.queue_redraw()


# --------------------------------------------------------------------------
# Grid events
# --------------------------------------------------------------------------

func _on_grid_cursor(ch: int, step: int) -> void:
	selected_channel = ch
	selected_step = step
	_refresh_channel_section()
	_refresh_cell()


func _on_cell_activated(ch: int, step: int) -> void:
	selected_channel = ch
	selected_step = step
	_open_piano()


func _on_cell_cleared(ch: int, step: int) -> void:
	if pattern.get_note(ch, step) == null:
		return
	_apply_edit(_do_clear.bind(ch, step))


func _on_length_adjusted(delta: int) -> void:
	_change_len(delta)


func _open_piano() -> void:
	if pattern == null:
		return
	var n: Variant = pattern.get_note(selected_channel, selected_step)
	var note := _last_note
	if n != null:
		note = int(n.get("note", _last_note))
	_piano.open(selected_channel, selected_step, note, _grid.channel_color(selected_channel))


func _on_piano_note(note: int) -> void:
	_last_note = note
	var n: Variant = pattern.get_note(selected_channel, selected_step)
	var ln := 1
	var vol: float = PatternScript.DEFAULT_VOL
	if n != null:
		ln = int(n.get("len", 1))
		vol = float(n.get("vol", PatternScript.DEFAULT_VOL))
	var ch := selected_channel
	var st := selected_step
	_apply_edit(_do_set_note.bind(ch, st, note, ln, vol))
	selected_step = wrapi(selected_step + 1, 0, pattern.steps)
	_grid.set_cursor(selected_channel, selected_step)


# --------------------------------------------------------------------------
# Transport
# --------------------------------------------------------------------------

func _toggle_play() -> void:
	if synth.playing:
		synth.stop()
		_set_playing(false)
	else:
		synth.start(0)
		_set_playing(synth.playing)


func _toggle_loop() -> void:
	synth.looping = _loop_button.button_pressed


func _set_playing(p: bool) -> void:
	if _play_button != null:
		_play_button.text = "■ Stop" if p else "▶ Play"
	if _wave_preview != null:
		_wave_preview.active = p
		_wave_preview.queue_redraw()
	if not p and _grid != null:
		_grid.set_playhead(-1)


func _on_playhead(step: int) -> void:
	_grid.set_playhead(step)


func _on_playback_finished() -> void:
	_set_playing(false)


# --------------------------------------------------------------------------
# Refresh
# --------------------------------------------------------------------------

func _refresh_all() -> void:
	if pattern == null:
		return
	_value_labels["bpm"].text = str(pattern.bpm)
	_value_labels["steps"].text = str(pattern.steps)
	_refresh_channel_section()
	_refresh_cell()
	_update_undo_buttons()
	if _play_button != null:
		_play_button.text = "■ Stop" if synth.playing else "▶ Play"
	if _loop_button != null:
		_loop_button.set_pressed_no_signal(synth.looping)
	_grid.queue_redraw()


func _refresh_channel_section() -> void:
	if pattern == null:
		return
	var ch: Dictionary = pattern.channels[selected_channel]
	_channel_label.text = "CHANNEL %d" % (selected_channel + 1)
	for i in _wave_buttons.size():
		var b: Button = _wave_buttons[i]
		b.set_pressed_no_signal(String(ch.get("wave", "square")) == String(PatternScript.WAVES[i]))
	_mute_button.set_pressed_no_signal(bool(ch.get("mute", false)))
	_solo_button.set_pressed_no_signal(bool(ch.get("solo", false)))
	if _wave_preview != null:
		_wave_preview.set_wave(String(ch.get("wave", "square")),
			_grid.channel_color(selected_channel), synth.playing)


func _refresh_cell() -> void:
	if pattern == null:
		return
	_cell_title.text = "CELL %02d" % selected_step
	var n: Variant = pattern.get_note(selected_channel, selected_step)
	if n == null:
		_value_labels["note"].text = "---"
		_value_labels["len"].text = "-"
		_value_labels["vol"].text = "-"
		_freq_label.text = "empty · A opens the piano"
	else:
		_value_labels["note"].text = PatternScript.note_name(int(n.get("note", 60)))
		_value_labels["len"].text = str(int(n.get("len", 1)))
		_value_labels["vol"].text = "%d%%" % roundi(float(n.get("vol", 0.7)) * 100.0)
		_freq_label.text = "%.1f Hz" % PatternScript.note_to_frequency(int(n.get("note", 60)))
	var has_note := n != null
	for key in ["len", "vol"]:
		for b in _value_buttons[key]:
			(b as Button).disabled = not has_note


# --------------------------------------------------------------------------
# Global input
# --------------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if _piano != null and _piano.is_open():
		return
	if _prompt != null and _prompt.is_open():
		return
	if event.is_action_pressed(&"btn_run"):
		_toggle_play()
		get_viewport().set_input_as_handled()
	elif event is InputEventKey and event.pressed and not event.echo and event.ctrl_pressed:
		if event.keycode == KEY_Z:
			if event.shift_pressed:
				_redo_last()
			else:
				_undo_last()
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_Y:
			_redo_last()
			get_viewport().set_input_as_handled()
