extends Control
## Controller-first 2-octave piano for note entry in the sound editor.
## D-pad moves, A places the note, B closes. Mouse and a physical
## tracker-style keyboard (Z S X D C V G B H N J M) work too.

signal note_chosen(note: int)
signal closed

const PatternScript := preload("res://src/assets/sound_editor/sound_pattern.gd")
const WHITE_CLASSES := [0, 2, 4, 5, 7, 9, 11]
const BLACK_CLASSES := [1, 3, 6, 8, 10]
const WHITE_OFFSET := {0: 0, 2: 1, 4: 2, 5: 3, 7: 4, 9: 5, 11: 6}
## Physical key -> semitone offset from the low C of the window.
const KEY_MAP := {
	KEY_Z: 0, KEY_S: 1, KEY_X: 2, KEY_D: 3, KEY_C: 4, KEY_V: 5, KEY_G: 6,
	KEY_B: 7, KEY_H: 8, KEY_N: 9, KEY_J: 10, KEY_M: 11, KEY_COMMA: 12,
	KEY_L: 13, KEY_PERIOD: 14, KEY_SEMICOLON: 15, KEY_SLASH: 16,
}

var _note := 60
var _base := 60
var _channel := 0
var _step := 0
var _color := ThemeFactory.MINT
var _font: Font = null
var _keys: Array = [] # [{ note: int, rect: Rect2, black: bool }]
var _panel := Rect2()
var _piano := Rect2()


func _ready() -> void:
	visible = false
	focus_mode = Control.FOCUS_ALL
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	z_index = 20


func open(channel: int, step: int, note: int, color: Color) -> void:
	_channel = channel
	_step = step
	_color = color
	_note = clampi(note, PatternScript.MIN_NOTE, PatternScript.MAX_NOTE)
	_base = clampi((_note / 12) * 12, 12, 84)
	visible = true
	grab_focus()
	queue_redraw()


func close() -> void:
	if not visible:
		return
	visible = false
	closed.emit()


func is_open() -> bool:
	return visible


func _gui_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		for k in _keys:
			if (k["rect"] as Rect2).has_point(event.position):
				if int(k["note"]) == _note:
					_choose()
				else:
					_note = int(k["note"])
					queue_redraw()
				accept_event()
				return
		if not _panel.has_point(event.position):
			close()
			accept_event()
		return

	if event.is_action_pressed(&"ui_left"):
		_move(-1)
		accept_event()
	elif event.is_action_pressed(&"ui_right"):
		_move(1)
		accept_event()
	elif event.is_action_pressed(&"ui_up"):
		_move(12)
		accept_event()
	elif event.is_action_pressed(&"ui_down"):
		_move(-12)
		accept_event()
	elif event.is_action_pressed(&"btn_accept"):
		_choose()
		accept_event()
	elif event.is_action_pressed(&"ui_cancel"):
		close()
		accept_event()
	elif event is InputEventKey and event.pressed and not event.echo:
		var kc: int = event.keycode
		if KEY_MAP.has(kc):
			var n := _base + int(KEY_MAP[kc])
			if n >= PatternScript.MIN_NOTE and n <= PatternScript.MAX_NOTE:
				_note = n
				queue_redraw()
			accept_event()


func _move(delta: int) -> void:
	var n := clampi(_note + delta, PatternScript.MIN_NOTE, PatternScript.MAX_NOTE)
	_note = n
	if _note < _base:
		_base = maxi(_base - 12, 12)
	elif _note > _base + 23:
		_base = mini(_base + 12, 84)
	queue_redraw()


func _choose() -> void:
	var n := _note
	close()
	note_chosen.emit(n)


# --------------------------------------------------------------------------
# Drawing
# --------------------------------------------------------------------------

func _draw() -> void:
	if not visible:
		return
	if _font == null:
		_font = ThemeFactory.mono_font()
		if _font == null:
			_font = get_theme_default_font()

	draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.58))

	var pw := minf(size.x - 48.0, 760.0)
	var ph := minf(size.y - 40.0, 340.0)
	_panel = Rect2((size.x - pw) * 0.5, (size.y - ph) * 0.5, pw, ph)
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = ThemeFactory.PANEL
	panel_style.set_corner_radius_all(18)
	panel_style.set_border_width_all(2)
	panel_style.border_color = _color
	draw_style_box(panel_style, _panel)

	var pad := 26.0
	var x := _panel.position.x + pad
	var y := _panel.position.y + 18
	_text(Vector2(x, y + 12), "NOTE ENTRY", 13, ThemeFactory.TEXT_DIM)
	_text(Vector2(x, y + 32), "CH %d  ·  STEP %02d" % [_channel + 1, _step], 12, ThemeFactory.TEXT_FAINT)

	var name := PatternScript.note_name(_note)
	var name_w := _font.get_string_size(name, HORIZONTAL_ALIGNMENT_LEFT, -1, 40).x
	_text(Vector2(_panel.end.x - pad - name_w, y + 34), name, 40, _color)
	var hz := PatternScript.note_to_frequency(_note)
	var hz_text := "%.1f Hz" % hz
	var hz_w := _font.get_string_size(hz_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
	_text(Vector2(_panel.end.x - pad - hz_w, y + 52), hz_text, 12, ThemeFactory.TEXT_FAINT)

	var piano_top := _panel.position.y + 78.0
	var piano_h := _panel.size.y - 78.0 - 46.0
	_piano = Rect2(x, piano_top, _panel.size.x - pad * 2.0, piano_h)
	_layout_keys()
	_draw_keys()

	var hint := "D-PAD Pick  ·  A Place  ·  B Cancel  ·  Up/Down Octave"
	if App.mode == App.MODE_HANDHELD:
		hint = "D-PAD Pick · A Place · B Cancel"
	_text(Vector2(x, _panel.end.y - 16), hint, 12, ThemeFactory.TEXT_FAINT)


func _layout_keys() -> void:
	_keys.clear()
	var white_w := _piano.size.x / 14.0
	var white_h := _piano.size.y
	var black_w := white_w * 0.62
	var black_h := white_h * 0.62
	for octave in 2:
		for pc in WHITE_CLASSES:
			var wi: int = octave * 7 + int(WHITE_OFFSET[pc])
			var r := Rect2(_piano.position.x + wi * white_w, _piano.position.y, white_w - 1.0, white_h)
			_keys.append({"note": _base + octave * 12 + pc, "rect": r, "black": false})
	for octave in 2:
		for pc in BLACK_CLASSES:
			var prev_white := -1
			for i in WHITE_CLASSES.size():
				if WHITE_CLASSES[i] < pc:
					prev_white = i
			var wi: int = octave * 7 + prev_white + 1
			var cx := _piano.position.x + wi * white_w
			var r := Rect2(cx - black_w * 0.5, _piano.position.y, black_w, black_h)
			_keys.append({"note": _base + octave * 12 + pc, "rect": r, "black": true})


func _draw_keys() -> void:
	# Whites first, then blacks on top.
	for k in _keys:
		if k["black"]:
			continue
		var r: Rect2 = k["rect"]
		var selected := int(k["note"]) == _note
		draw_rect(r, _color if selected else Color("#e9edf8"))
		draw_rect(r, ThemeFactory.INK, false, 1.0)
		if selected:
			draw_rect(r, ThemeFactory.CYAN, false, 2.0)
		var pc := int(k["note"]) % 12
		if pc == 0:
			var label := "C%d" % (int(k["note"]) / 12 - 1)
			_text(Vector2(r.position.x + 5, r.end.y - 7), label, 11, ThemeFactory.INK if not selected else ThemeFactory.INK)
	for k in _keys:
		if not k["black"]:
			continue
		var r: Rect2 = k["rect"]
		var selected := int(k["note"]) == _note
		draw_rect(r, ThemeFactory.MINT if selected else ThemeFactory.INK)
		draw_rect(r, ThemeFactory.BG_DEEP, false, 1.0)
		if selected:
			draw_rect(r, ThemeFactory.CYAN, false, 2.0)


func _text(pos: Vector2, text: String, font_size: int, color: Color) -> void:
	draw_string(_font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)
