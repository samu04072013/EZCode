extends Control
## Controller-first text prompt with an on-screen keyboard.
## Used for naming / renaming sounds. D-pad moves, A presses, B cancels.
## A physical keyboard can type directly.

signal submitted(text: String)
signal cancelled

const ROWS := [
	["A", "B", "C", "D", "E", "F", "G", "H", "I", "J"],
	["K", "L", "M", "N", "O", "P", "Q", "R", "S", "T"],
	["U", "V", "W", "X", "Y", "Z", "0", "1", "2", "3"],
	["4", "5", "6", "7", "8", "9", " ", "-", "_", "."],
	["BKSP", "CANCEL", "OK"],
]
const MAX_LEN := 24

var _title := "NAME"
var _text := ""
var _cursor := Vector2i(0, 0)
var _font: Font = null
var _panel := Rect2()
var _key_rects: Array = [] # [{ rect: Rect2, label: String, row: int, col: int }]


func _ready() -> void:
	visible = false
	focus_mode = Control.FOCUS_ALL
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	z_index = 30


func open(title: String, initial := "") -> void:
	_title = title
	_text = String(initial).substr(0, MAX_LEN)
	_cursor = Vector2i(0, 0)
	visible = true
	grab_focus()
	queue_redraw()


func close() -> void:
	visible = false


func is_open() -> bool:
	return visible


func _gui_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		for k in _key_rects:
			if (k["rect"] as Rect2).has_point(event.position):
				_cursor = Vector2i(int(k["col"]), int(k["row"]))
				_activate()
				accept_event()
				return
		return

	if event.is_action_pressed(&"ui_left"):
		_cursor.y = wrapi(_cursor.y - 1, 0, ROWS[_cursor.x].size())
		queue_redraw()
		accept_event()
	elif event.is_action_pressed(&"ui_right"):
		_cursor.y = wrapi(_cursor.y + 1, 0, ROWS[_cursor.x].size())
		queue_redraw()
		accept_event()
	elif event.is_action_pressed(&"ui_up"):
		_cursor.x = wrapi(_cursor.x - 1, 0, ROWS.size())
		_cursor.y = mini(_cursor.y, ROWS[_cursor.x].size() - 1)
		queue_redraw()
		accept_event()
	elif event.is_action_pressed(&"ui_down"):
		_cursor.x = wrapi(_cursor.x + 1, 0, ROWS.size())
		_cursor.y = mini(_cursor.y, ROWS[_cursor.x].size() - 1)
		queue_redraw()
		accept_event()
	elif event.is_action_pressed(&"btn_accept"):
		_activate()
		accept_event()
	elif event.is_action_pressed(&"ui_cancel"):
		_cancel()
		accept_event()
	elif event is InputEventKey and event.pressed and not event.echo:
		var kc: int = event.keycode
		if kc == KEY_BACKSPACE:
			_text = _text.substr(0, maxi(_text.length() - 1, 0))
			queue_redraw()
			accept_event()
		elif kc == KEY_ENTER or kc == KEY_KP_ENTER:
			_submit()
			accept_event()
		elif kc == KEY_ESCAPE:
			_cancel()
			accept_event()
		elif event.unicode > 0 and _text.length() < MAX_LEN:
			var c := char(event.unicode)
			if c.strip_edges() == c or c == " ":
				_text += c
				queue_redraw()
			accept_event()


func _activate() -> void:
	var label: String = ROWS[_cursor.x][_cursor.y]
	match label:
		"BKSP":
			_text = _text.substr(0, maxi(_text.length() - 1, 0))
			queue_redraw()
		"CANCEL":
			_cancel()
		"OK":
			_submit()
		_:
			if _text.length() < MAX_LEN:
				_text += label
				queue_redraw()


func _submit() -> void:
	var t := _text
	close()
	submitted.emit(t)


func _cancel() -> void:
	close()
	cancelled.emit()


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
	var pw := minf(size.x - 60.0, 620.0)
	var ph := minf(size.y - 40.0, 380.0)
	_panel = Rect2((size.x - pw) * 0.5, (size.y - ph) * 0.5, pw, ph)
	var style := StyleBoxFlat.new()
	style.bg_color = ThemeFactory.PANEL
	style.set_corner_radius_all(18)
	style.set_border_width_all(2)
	style.border_color = ThemeFactory.CYAN
	draw_style_box(style, _panel)

	var pad := 24.0
	var x := _panel.position.x + pad
	var y := _panel.position.y + 20

	_text_at(Vector2(x, y + 10), _title, 13, ThemeFactory.TEXT_DIM)

	var field := Rect2(x, y + 22, _panel.size.x - pad * 2.0, 40)
	draw_rect(field, ThemeFactory.BG_DEEP)
	draw_rect(field, ThemeFactory.LINE, false, 1.0)
	var shown := _text
	_text_at(Vector2(field.position.x + 10, field.position.y + 27), shown, 22, ThemeFactory.TEXT)
	var caret_x := field.position.x + 10 + _font.get_string_size(shown, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x
	if int(Time.get_ticks_msec() / 500) % 2 == 0:
		draw_rect(Rect2(caret_x + 1, field.position.y + 9, 2, 24), ThemeFactory.MINT)

	# On-screen keys -------------------------------------------------------
	_key_rects.clear()
	var top := field.end.y + 16.0
	var row_h := ( _panel.end.y - 54.0 - top) / float(ROWS.size())
	for r in ROWS.size():
		var row: Array = ROWS[r]
		var gap := 6.0
		var key_w := (_panel.size.x - pad * 2.0 - gap * (row.size() - 1)) / float(row.size())
		for c in row.size():
			var label: String = row[c]
			var w := key_w
			var kx := x + c * (key_w + gap)
			if label == "BKSP":
				w = key_w
			var rect := Rect2(kx, top + r * row_h, w, row_h - gap)
			_key_rects.append({"rect": rect, "label": label, "row": r, "col": c})
			var selected := _cursor.x == r and _cursor.y == c
			var fill := ThemeFactory.MINT if selected else ThemeFactory.PANEL_2
			if label == "OK":
				fill = ThemeFactory.MINT if selected else ThemeFactory.PANEL_3
			elif label == "CANCEL":
				fill = ThemeFactory.PINK if selected else ThemeFactory.PANEL_2
			draw_rect(rect, fill)
			draw_rect(rect, ThemeFactory.CYAN if selected else ThemeFactory.LINE, false, 2.0 if selected else 1.0)
			var fs := 12 if label.length() > 1 else 16
			var col := ThemeFactory.INK if selected else ThemeFactory.TEXT_DIM
			if selected and label != "OK" and label != "CANCEL":
				col = ThemeFactory.INK
			var tw := _font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			_text_at(Vector2(rect.position.x + (rect.size.x - tw) * 0.5, rect.position.y + rect.size.y * 0.5 + fs * 0.36),
				label, fs, col)

	_text_at(Vector2(x, _panel.end.y - 14), "D-PAD Move  ·  A Press  ·  B Cancel  ·  Keyboard types", 11, ThemeFactory.TEXT_FAINT)


func _text_at(pos: Vector2, text: String, font_size: int, color: Color) -> void:
	draw_string(_font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)
