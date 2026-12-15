extends Control
## Hand-drawn tracker grid: 4 channels x up to 32 steps.
## Dense console UI (no per-cell nodes). Controller / keyboard / mouse.

signal cursor_changed(channel: int, step: int)
signal cell_activated(channel: int, step: int)
signal cell_cleared(channel: int, step: int)
signal length_adjusted(delta: int)
signal request_play

const PatternScript := preload("res://src/assets/sound_editor/sound_pattern.gd")

const CHANNEL_COLORS := [
	Color("#20e3b2"), Color("#5ed4ff"), Color("#ff5d8f"), Color("#ffc857"),
]
const STEP_COL := 30.0
const HEADER_H := 30.0
const COL_GAP := 4.0
const ROW_MIN := 12.0
const ROW_MAX := 18.0

var pattern: RefCounted = null
var cursor_channel := 0
var cursor_step := 0
var playhead := -1

var _font: Font = null
var _bg: StyleBoxFlat
var _row_h := 15.0
var _ch_w := 100.0
var _grid_top := HEADER_H


func _ready() -> void:
	focus_mode = Control.FOCUS_ALL
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	_bg = StyleBoxFlat.new()
	_bg.bg_color = ThemeFactory.BG_DEEP
	_bg.set_corner_radius_all(12)
	_bg.set_border_width_all(1)
	_bg.border_color = ThemeFactory.LINE
	_bg.content_margin_left = 8
	_bg.content_margin_right = 8
	_bg.content_margin_top = 8
	_bg.content_margin_bottom = 8
	focus_entered.connect(_on_focus_changed)
	focus_exited.connect(_on_focus_changed)
	custom_minimum_size = Vector2(380, 380)


func _on_focus_changed() -> void:
	queue_redraw()


func set_pattern(p: RefCounted) -> void:
	pattern = p
	cursor_channel = 0
	cursor_step = 0
	playhead = -1
	queue_redraw()


func set_cursor(ch: int, step: int, emit_signal := true) -> void:
	cursor_channel = clampi(ch, 0, PatternScript.CHANNEL_COUNT - 1)
	var max_step: int = pattern.steps if pattern != null else PatternScript.MAX_STEPS
	cursor_step = clampi(step, 0, max_step - 1)
	queue_redraw()
	if emit_signal:
		cursor_changed.emit(cursor_channel, cursor_step)


func set_playhead(step: int) -> void:
	if playhead == step:
		return
	playhead = step
	queue_redraw()


func channel_color(ch: int) -> Color:
	return CHANNEL_COLORS[clampi(ch, 0, CHANNEL_COLORS.size() - 1)]


# --------------------------------------------------------------------------
# Input
# --------------------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	if pattern == null:
		return
	if event is InputEventMouseButton and event.pressed:
		grab_focus()
		var cell := _cell_at(event.position)
		if event.button_index == MOUSE_BUTTON_LEFT:
			if cell.x >= 0:
				if cell.x == cursor_channel and cell.y == cursor_step:
					cell_activated.emit(cursor_channel, cursor_step)
				else:
					set_cursor(cell.x, cell.y)
			accept_event()
			return
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			if cell.x >= 0:
				set_cursor(cell.x, cell.y)
				cell_cleared.emit(cursor_channel, cursor_step)
			accept_event()
			return

	if event.is_action_pressed(&"ui_left"):
		if cursor_channel <= 0:
			_escape(SIDE_LEFT)
		else:
			set_cursor(cursor_channel - 1, cursor_step)
		accept_event()
	elif event.is_action_pressed(&"ui_right"):
		if cursor_channel >= PatternScript.CHANNEL_COUNT - 1:
			_escape(SIDE_RIGHT)
		else:
			set_cursor(cursor_channel + 1, cursor_step)
		accept_event()
	elif event.is_action_pressed(&"ui_up"):
		set_cursor(cursor_channel, wrapi(cursor_step - 1, 0, pattern.steps))
		accept_event()
	elif event.is_action_pressed(&"ui_down"):
		set_cursor(cursor_channel, wrapi(cursor_step + 1, 0, pattern.steps))
		accept_event()
	elif event.is_action_pressed(&"btn_accept"):
		cell_activated.emit(cursor_channel, cursor_step)
		accept_event()
	elif event.is_action_pressed(&"ui_cancel") or event.is_action_pressed(&"btn_stop"):
		cell_cleared.emit(cursor_channel, cursor_step)
		accept_event()
	elif event.is_action_pressed(&"tab_prev"):
		length_adjusted.emit(-1)
		accept_event()
	elif event.is_action_pressed(&"tab_next"):
		length_adjusted.emit(1)
		accept_event()
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_DELETE or event.keycode == KEY_BACKSPACE:
			cell_cleared.emit(cursor_channel, cursor_step)
			accept_event()
		elif event.keycode == KEY_P or event.keycode == KEY_SPACE:
			request_play.emit()
			accept_event()
		elif event.keycode == KEY_BRACKETLEFT:
			length_adjusted.emit(-1)
			accept_event()
		elif event.keycode == KEY_BRACKETRIGHT:
			length_adjusted.emit(1)
			accept_event()


func _escape(side: int) -> void:
	var next := find_valid_focus_neighbor(side)
	if next != null and next != self:
		next.grab_focus()


func _cell_at(pos: Vector2) -> Vector2i:
	if pattern == null or pos.y < _grid_top:
		return Vector2i(-1, -1)
	var step := int((pos.y - _grid_top) / _row_h)
	if step < 0 or step >= pattern.steps:
		return Vector2i(-1, -1)
	var x := pos.x - STEP_COL - 8.0
	if x < 0:
		return Vector2i(-1, -1)
	var ch := int(x / (_ch_w + COL_GAP))
	if ch < 0 or ch >= PatternScript.CHANNEL_COUNT:
		return Vector2i(-1, -1)
	return Vector2i(ch, step)


# --------------------------------------------------------------------------
# Drawing
# --------------------------------------------------------------------------

func _draw() -> void:
	if _font == null:
		_font = ThemeFactory.mono_font()
		if _font == null:
			_font = get_theme_default_font()

	draw_style_box(_bg, Rect2(Vector2.ZERO, size))
	var content := Rect2(Vector2(8, 8), size - Vector2(16, 16))
	if pattern == null:
		_text(content.position + Vector2(8, 20), "no pattern", 13, ThemeFactory.TEXT_FAINT)
		return

	_grid_top = content.position.y + HEADER_H
	_row_h = clampf((content.size.y - HEADER_H) / float(PatternScript.MAX_STEPS), ROW_MIN, ROW_MAX)
	_ch_w = (content.size.x - STEP_COL - COL_GAP * 3.0) / 4.0

	_draw_header(content)
	_draw_rows(content)
	_draw_cursor_cell()


func _draw_header(content: Rect2) -> void:
	for ch in 4:
		var x := content.position.x + STEP_COL + ch * (_ch_w + COL_GAP)
		var rect := Rect2(x, content.position.y, _ch_w, HEADER_H - 6)
		var col: Color = CHANNEL_COLORS[ch]
		var active := ch == cursor_channel
		var audible: bool = pattern.is_channel_audible(ch)
		draw_rect(rect, Color(col, 0.16 if active else 0.07))
		draw_rect(Rect2(rect.position, Vector2(rect.size.x, 3)), col if audible else Color(col, 0.3))
		var wave := String(pattern.channels[ch].get("wave", "square"))
		var label: String = PatternScript.WAVE_LABELS.get(wave, "SQR")
		_text(Vector2(x + 5, rect.position.y + 15), "%d %s" % [ch + 1, label],
			12, col if audible else Color(col, 0.45))
		var flags := ""
		if bool(pattern.channels[ch].get("mute", false)):
			flags += "M"
		if bool(pattern.channels[ch].get("solo", false)):
			flags += "S"
		if flags != "":
			_text(Vector2(x + _ch_w - 16, rect.position.y + 15), flags, 10, ThemeFactory.AMBER)
		if active:
			draw_rect(Rect2(rect.position, Vector2(rect.size.x, 1)), ThemeFactory.CYAN)


func _draw_rows(content: Rect2) -> void:
	var steps: int = pattern.steps
	var total: int = PatternScript.MAX_STEPS
	for step in total:
		var y := _grid_top + step * _row_h
		var rect := Rect2(content.position.x, y, content.size.x, _row_h)
		var beyond := step >= steps

		if step % 4 == 0 and step > 0:
			draw_line(Vector2(rect.position.x, y), Vector2(rect.end.x, y), Color(ThemeFactory.LINE, 0.55), 1)
		if step % 4 == 0:
			draw_rect(rect, Color(1, 1, 1, 0.018))

		# Playhead ------------------------------------------------------
		if step == playhead and not beyond:
			draw_rect(rect, Color(ThemeFactory.MINT, 0.14))
			draw_rect(Rect2(rect.position.x, y, 4, _row_h), ThemeFactory.MINT)
			draw_colored_polygon(PackedVector2Array([
				Vector2(rect.position.x + 6, y + _row_h * 0.5 - 3),
				Vector2(rect.position.x + 6, y + _row_h * 0.5 + 3),
				Vector2(rect.position.x + 10, y + _row_h * 0.5),
			]), ThemeFactory.MINT)

		# Cursor row ------------------------------------------------------
		if step == cursor_step:
			draw_rect(rect, Color(ThemeFactory.CYAN, 0.06 if not has_focus() else 0.09))

		# Step number -----------------------------------------------------
		var num_col := ThemeFactory.TEXT_FAINT
		if step == cursor_step:
			num_col = ThemeFactory.CYAN
		elif step % 4 == 0:
			num_col = ThemeFactory.TEXT_DIM
		if beyond:
			num_col = Color(num_col, 0.35)
		_text(Vector2(rect.position.x + 4, y + _row_h - 4), "%02d" % step, 10, num_col)

		# Channel cells -----------------------------------------------------
		for ch in 4:
			var x := content.position.x + STEP_COL + ch * (_ch_w + COL_GAP)
			var cell := Rect2(x, y, _ch_w, _row_h)
			if beyond:
				continue
			if ch > 0:
				draw_line(Vector2(x - COL_GAP * 0.5, y), Vector2(x - COL_GAP * 0.5, y + _row_h),
					Color(ThemeFactory.LINE_SOFT, 0.55), 1)
			var n: Variant = pattern.get_note(ch, step)
			if n == null:
				continue
			var col: Color = CHANNEL_COLORS[ch]
			if not pattern.is_channel_audible(ch):
				col = Color(col, 0.4)
			draw_rect(cell, Color(col, 0.06))
			_text(Vector2(x + 4, y + _row_h - 4), PatternScript.note_name(int(n.get("note", 60))),
				12, col)
			var ln := int(n.get("len", 1))
			if ln > 1:
				var tail_h := _row_h * float(ln) - 4.0
				draw_rect(Rect2(x + _ch_w - 5, y + _row_h * 0.5, 2, tail_h), Color(col, 0.35))
				_text(Vector2(x + _ch_w - 15, y + _row_h - 4), str(ln), 9, Color(col, 0.5))
			var vol := float(n.get("vol", 0.7))
			draw_rect(Rect2(x + 4, y + _row_h - 2.5, (_ch_w - 12) * vol, 1.5), Color(col, 0.45))

		if beyond:
			draw_rect(rect, Color(ThemeFactory.BG_DEEP, 0.25))

	# End-of-pattern marker
	if steps < total:
		var end_y := _grid_top + steps * _row_h
		draw_line(Vector2(content.position.x, end_y), Vector2(content.end.x, end_y), ThemeFactory.AMBER, 1)
		_text(Vector2(content.position.x + 2, end_y + 10), "END", 9, ThemeFactory.AMBER)


func _draw_cursor_cell() -> void:
	if pattern == null:
		return
	var content := Rect2(Vector2(8, 8), size - Vector2(16, 16))
	var x := content.position.x + STEP_COL + cursor_channel * (_ch_w + COL_GAP)
	var y := _grid_top + cursor_step * _row_h
	var col := ThemeFactory.CYAN if has_focus() else ThemeFactory.TEXT_FAINT
	draw_rect(Rect2(x, y, _ch_w, _row_h), col, false, 2.0)


func _text(pos: Vector2, text: String, font_size: int, color: Color) -> void:
	draw_string(_font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		queue_redraw()
