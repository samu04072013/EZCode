class_name PixelCanvas
extends Control
## Pixel-art canvas: draws the sprite grid, handles mouse + controller +
## keyboard editing, zoom/pan, onion skin and animation playback frames.
## The model stays in SpriteModel; this control only renders and edits it.

signal cursor_moved(pos: Vector2i, color_index: int)
signal model_changed
signal color_step_requested(delta: int)
signal color_picked(index: int)
signal tool_step_requested(delta: int)
signal tool_selected(tool: int)
signal play_toggle_requested
signal onion_toggle_requested
signal undo_requested
signal redo_requested
signal zoom_changed(zoom: float)
signal frame_step_requested(delta: int)

enum Tool { PENCIL, ERASER, FILL, LINE, RECT, PICKER }
const TOOL_COUNT := 6
const TOOL_LABELS: Array[String] = ["Pencil", "Eraser", "Fill", "Line", "Rect", "Pick"]

const MIN_ZOOM := 4.0
const MAX_ZOOM := 48.0
const FAST_STEP := 4

var model: SpriteModel = null
var tool := Tool.PENCIL
var color_index := 6
var onion_enabled := false
var playing := false
var play_frame := -1
var zoom := 16.0
var pan := Vector2.ZERO
var cursor := Vector2i.ZERO

var _painting := false
var _panning := false
var _pan_last := Vector2.ZERO
var _shape_anchor := Vector2i(-1, -1)
var _shape_kind := -1
var _shape_from_mouse := false
var _hold_dir := Vector2i.ZERO
var _hold_t := 0.0
var _rstick_x_t := 0.0
var _rstick_y_t := 0.0
var _fit_pending := true


func _ready() -> void:
	focus_mode = Control.FOCUS_ALL
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	resized.connect(_on_resized)


# --------------------------------------------------------------------------
# Public state
# --------------------------------------------------------------------------

func set_model(m: SpriteModel) -> void:
	model = m
	_shape_anchor = Vector2i(-1, -1)
	_painting = false
	if model != null:
		cursor = Vector2i(model.width / 2, model.height / 2)
	_fit_pending = true
	if is_inside_tree():
		fit_zoom()
	_emit_cursor()
	queue_redraw()


func set_tool(t: int) -> void:
	tool = clampi(t, 0, TOOL_COUNT - 1)
	_shape_anchor = Vector2i(-1, -1)
	queue_redraw()


func set_color_index(i: int) -> void:
	color_index = i
	_emit_cursor()
	queue_redraw()


func set_onion(v: bool) -> void:
	onion_enabled = v
	queue_redraw()


func set_playing(v: bool) -> void:
	playing = v
	if v and model != null:
		play_frame = model.current_frame
	else:
		play_frame = -1
	queue_redraw()


func show_play_frame(i: int) -> void:
	play_frame = i
	queue_redraw()


func fit_zoom() -> void:
	if model == null or size.x < 32 or size.y < 32:
		_fit_pending = true
		return
	_fit_pending = false
	var avail := size - Vector2(72, 72)
	var fit := minf(avail.x / float(model.width), avail.y / float(model.height))
	zoom = clampf(floorf(fit), MIN_ZOOM, MAX_ZOOM)
	pan = Vector2.ZERO
	zoom_changed.emit(zoom)
	queue_redraw()


func zoom_by(factor: float) -> void:
	_zoom_at(factor, size * 0.5)


func current_color_under_cursor() -> int:
	if model == null:
		return -1
	return model.get_pixel(cursor.x, cursor.y)


# --------------------------------------------------------------------------
# Layout helpers
# --------------------------------------------------------------------------

func _cell() -> float:
	return maxf(1.0, floorf(zoom))


func _origin() -> Vector2:
	if model == null:
		return size * 0.5
	var s := Vector2(model.width, model.height) * _cell()
	return ((size - s) * 0.5 + pan).round()


func _sprite_area() -> Rect2:
	if model == null:
		return Rect2()
	return Rect2(_origin(), Vector2(model.width, model.height) * _cell())


func _cell_at(pos: Vector2) -> Vector2i:
	if model == null:
		return Vector2i(-1, -1)
	var cell := _cell()
	var o := _origin()
	var p := Vector2i(floorf((pos.x - o.x) / cell), floorf((pos.y - o.y) / cell))
	if p.x < 0 or p.y < 0 or p.x >= model.width or p.y >= model.height:
		return Vector2i(-1, -1)
	return p


func _clamp_pan() -> void:
	if model == null:
		return
	var s := Vector2(model.width, model.height) * _cell()
	var limit := Vector2(size.x * 0.5 + s.x * 0.5, size.y * 0.5 + s.y * 0.5) - Vector2(48, 48)
	pan.x = clampf(pan.x, -maxf(limit.x, 0.0), maxf(limit.x, 0.0))
	pan.y = clampf(pan.y, -maxf(limit.y, 0.0), maxf(limit.y, 0.0))


func _zoom_at(factor: float, anchor: Vector2) -> void:
	if model == null:
		return
	var old_cell := _cell()
	var sprite_pt := (anchor - _origin()) / old_cell
	var new_zoom := clampf(zoom * factor, MIN_ZOOM, MAX_ZOOM)
	if is_equal_approx(new_zoom, zoom):
		return
	zoom = new_zoom
	var cell := _cell()
	var base := (size - Vector2(model.width, model.height) * cell) * 0.5
	pan = anchor - base - sprite_pt * cell
	_clamp_pan()
	zoom_changed.emit(zoom)
	queue_redraw()


func _on_resized() -> void:
	if _fit_pending:
		fit_zoom()
	else:
		_clamp_pan()
	queue_redraw()


# --------------------------------------------------------------------------
# Cursor / painting
# --------------------------------------------------------------------------

func _move_cursor(delta: Vector2i) -> void:
	if model == null:
		return
	var next := Vector2i(
		clampi(cursor.x + delta.x, 0, model.width - 1),
		clampi(cursor.y + delta.y, 0, model.height - 1))
	if next == cursor:
		return
	cursor = next
	if _painting:
		_paint_at(cursor)
	_emit_cursor()
	queue_redraw()


func _set_cursor(p: Vector2i) -> void:
	if model == null or p.x < 0:
		return
	if p == cursor:
		_emit_cursor()
		return
	cursor = p
	if _painting:
		_paint_at(cursor)
	_emit_cursor()
	queue_redraw()


func _emit_cursor() -> void:
	cursor_moved.emit(cursor, current_color_under_cursor())


func _paint_at(p: Vector2i) -> void:
	if model == null:
		return
	var c := 0 if tool == Tool.ERASER else color_index
	model.paint(p.x, p.y, c)
	queue_redraw()


func _press(from_mouse := false) -> void:
	if model == null:
		return
	match tool:
		Tool.PENCIL, Tool.ERASER:
			if not _painting:
				_painting = true
				model.begin_stroke()
				_paint_at(cursor)
		Tool.FILL:
			if model.fill(cursor.x, cursor.y, color_index) > 0:
				model_changed.emit()
			queue_redraw()
		Tool.PICKER:
			var idx := model.get_pixel(cursor.x, cursor.y)
			if idx >= 0:
				color_picked.emit(idx)
		Tool.LINE, Tool.RECT:
			if _shape_anchor.x < 0:
				_shape_anchor = cursor
				_shape_kind = tool
				_shape_from_mouse = from_mouse
			else:
				_commit_shape()


func _release() -> void:
	if _painting:
		_painting = false
		if model != null:
			model.end_stroke()
		model_changed.emit()
	elif _shape_anchor.x >= 0 and _shape_from_mouse:
		_commit_shape()


func _commit_shape() -> void:
	if model == null or _shape_anchor.x < 0:
		return
	model.begin_stroke()
	if _shape_kind == Tool.LINE:
		model.line(_shape_anchor.x, _shape_anchor.y, cursor.x, cursor.y, color_index)
	else:
		model.rect(_shape_anchor.x, _shape_anchor.y, cursor.x, cursor.y, color_index)
	model.end_stroke()
	_shape_anchor = Vector2i(-1, -1)
	_shape_from_mouse = false
	model_changed.emit()
	queue_redraw()


func _cancel() -> void:
	if _shape_anchor.x >= 0:
		_shape_anchor = Vector2i(-1, -1)
		_shape_from_mouse = false
		queue_redraw()
	else:
		tool_step_requested.emit(1)


# --------------------------------------------------------------------------
# Mouse
# --------------------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		_on_mouse_button(event)
	elif event is InputEventMouseMotion:
		_on_mouse_motion(event)
	elif event is InputEventKey:
		if (event.pressed and _handle_key(event)) or (not event.pressed and _handle_key_release(event)):
			accept_event()
	elif event is InputEventJoypadButton:
		if _handle_pad(event):
			accept_event()


func _on_mouse_button(event: InputEventMouseButton) -> void:
	if event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
		_zoom_at(1.15, event.position)
		accept_event()
	elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
		_zoom_at(1.0 / 1.15, event.position)
		accept_event()
	elif event.button_index == MOUSE_BUTTON_LEFT:
		grab_focus()
		var p := _cell_at(event.position)
		if event.pressed and p.x >= 0:
			_set_cursor(p)
			_press(true)
		else:
			_release()
		accept_event()
	elif event.button_index == MOUSE_BUTTON_MIDDLE:
		_panning = event.pressed
		_pan_last = event.position
		accept_event()
	elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
		var p := _cell_at(event.position)
		if p.x >= 0 and model != null:
			_set_cursor(p)
			var idx := model.get_pixel(p.x, p.y)
			if idx >= 0:
				color_picked.emit(idx)
		accept_event()


func _on_mouse_motion(event: InputEventMouseMotion) -> void:
	if _panning:
		pan += event.position - _pan_last
		_pan_last = event.position
		_clamp_pan()
		queue_redraw()
		accept_event()
		return
	var p := _cell_at(event.position)
	if p.x >= 0:
		_set_cursor(p)


# --------------------------------------------------------------------------
# Keyboard
# --------------------------------------------------------------------------

func _handle_key(event: InputEventKey) -> bool:
	if model == null:
		return false
	# Undo / redo.
	if event.ctrl_pressed and event.keycode == KEY_Z:
		if event.shift_pressed:
			redo_requested.emit()
		else:
			undo_requested.emit()
		return true
	if event.ctrl_pressed and event.keycode == KEY_Y:
		redo_requested.emit()
		return true
	# Movement.
	var step := FAST_STEP if event.shift_pressed else 1
	var dir := Vector2i.ZERO
	if event.is_action_pressed(&"ui_left"):
		dir = Vector2i(-step, 0)
	elif event.is_action_pressed(&"ui_right"):
		dir = Vector2i(step, 0)
	elif event.is_action_pressed(&"ui_up"):
		dir = Vector2i(0, -step)
	elif event.is_action_pressed(&"ui_down"):
		dir = Vector2i(0, step)
	if dir != Vector2i.ZERO:
		# Held-key repeats are handled by _poll_direction_repeat().
		if not event.echo:
			_move_cursor(dir)
		return true
	# Accept / cancel.
	if event.is_action_pressed(&"btn_accept") or event.keycode == KEY_SPACE:
		_press()
		return true
	if event.is_action_pressed(&"btn_cancel"):
		_cancel()
		return true
	# Tools (letters).
	var tool_hotkey := -1
	match event.keycode:
		KEY_P: tool_hotkey = Tool.PENCIL
		KEY_E: tool_hotkey = Tool.ERASER
		KEY_G: tool_hotkey = Tool.FILL
		KEY_L: tool_hotkey = Tool.LINE
		KEY_R: tool_hotkey = Tool.RECT
		KEY_I: tool_hotkey = Tool.PICKER
	if tool_hotkey >= 0:
		tool_selected.emit(tool_hotkey)
		return true
	# Palette cycle.
	if event.keycode == KEY_BRACKETLEFT:
		color_step_requested.emit(-1)
		return true
	if event.keycode == KEY_BRACKETRIGHT:
		color_step_requested.emit(1)
		return true
	# Zoom.
	if event.keycode in [KEY_EQUAL, KEY_PLUS, KEY_KP_ADD]:
		_zoom_at(1.2, size * 0.5)
		return true
	if event.keycode in [KEY_MINUS, KEY_KP_SUBTRACT]:
		_zoom_at(1.0 / 1.2, size * 0.5)
		return true
	if event.keycode == KEY_F:
		fit_zoom()
		return true
	# Direct palette slots 0-9.
	if event.keycode >= KEY_0 and event.keycode <= KEY_9:
		var digit := event.keycode - KEY_0
		color_picked.emit(digit)
		return true
	return false


func _handle_key_release(event: InputEventKey) -> bool:
	if event.is_action_released(&"btn_accept") or event.keycode == KEY_SPACE:
		_release()
		return true
	return false


# --------------------------------------------------------------------------
# Controller
# --------------------------------------------------------------------------

func _handle_pad(event: InputEventJoypadButton) -> bool:
	if model == null:
		return false
	if event.button_index == JOY_BUTTON_START:
		onion_toggle_requested.emit()
		return true
	if event.button_index == JOY_BUTTON_LEFT_STICK:
		undo_requested.emit()
		return true
	if event.button_index == JOY_BUTTON_RIGHT_STICK:
		redo_requested.emit()
		return true
	# Shoulders are the fast-move modifier: keep them from cycling tools.
	if event.is_action(&"tab_prev") or event.is_action(&"tab_next"):
		return true
	if not event.pressed:
		if event.is_action(&"btn_accept"):
			_release()
			return true
		return false
	var step := FAST_STEP if (Input.is_action_pressed(&"tab_prev")
			or Input.is_action_pressed(&"tab_next")) else 1
	if event.is_action(&"ui_left"):
		_move_cursor(Vector2i(-step, 0))
	elif event.is_action(&"ui_right"):
		_move_cursor(Vector2i(step, 0))
	elif event.is_action(&"ui_up"):
		_move_cursor(Vector2i(0, -step))
	elif event.is_action(&"ui_down"):
		_move_cursor(Vector2i(0, step))
	elif event.is_action(&"btn_accept"):
		_press()
	elif event.is_action(&"btn_cancel"):
		_cancel()
	elif event.is_action(&"btn_tools"):
		play_toggle_requested.emit()
	else:
		return false
	return true


func _process(delta: float) -> void:
	if not has_focus() or model == null:
		return
	_poll_stick_pan(delta)
	_poll_triggers(delta)
	_poll_right_stick(delta)
	_poll_direction_repeat(delta)


func _poll_triggers(delta: float) -> void:
	var pads := Input.get_connected_joypads()
	if pads.is_empty():
		return
	var pad: int = pads[0]
	var zl := Input.get_joy_axis(pad, JOY_AXIS_TRIGGER_LEFT)
	var zr := Input.get_joy_axis(pad, JOY_AXIS_TRIGGER_RIGHT)
	if zl > 0.4:
		_zoom_at(1.0 - 1.5 * delta, size * 0.5)
	elif zr > 0.4:
		_zoom_at(1.0 + 1.5 * delta, size * 0.5)


func _poll_stick_pan(delta: float) -> void:
	var pads := Input.get_connected_joypads()
	if pads.is_empty():
		return
	var pad: int = pads[0]
	var v := Vector2(
		Input.get_joy_axis(pad, JOY_AXIS_LEFT_X),
		Input.get_joy_axis(pad, JOY_AXIS_LEFT_Y))
	if v.length() < 0.22:
		return
	pan -= v * 460.0 * delta
	_clamp_pan()
	queue_redraw()


func _poll_right_stick(delta: float) -> void:
	var pads := Input.get_connected_joypads()
	if pads.is_empty():
		return
	var pad: int = pads[0]
	var rx := Input.get_joy_axis(pad, JOY_AXIS_RIGHT_X)
	if absf(rx) > 0.55:
		_rstick_x_t -= delta
		if _rstick_x_t <= 0.0:
			color_step_requested.emit(1 if rx > 0.0 else -1)
			_rstick_x_t = 0.14
	else:
		_rstick_x_t = 0.0
	var ry := Input.get_joy_axis(pad, JOY_AXIS_RIGHT_Y)
	if absf(ry) > 0.55:
		_rstick_y_t -= delta
		if _rstick_y_t <= 0.0:
			frame_step_requested.emit(1 if ry > 0.0 else -1)
			_rstick_y_t = 0.14
	else:
		_rstick_y_t = 0.0


func _poll_direction_repeat(delta: float) -> void:
	var dir := Vector2i.ZERO
	if Input.is_action_pressed(&"ui_left"):
		dir.x -= 1
	if Input.is_action_pressed(&"ui_right"):
		dir.x += 1
	if Input.is_action_pressed(&"ui_up"):
		dir.y -= 1
	if Input.is_action_pressed(&"ui_down"):
		dir.y += 1
	if dir == Vector2i.ZERO or dir != _hold_dir:
		_hold_dir = dir
		_hold_t = -0.30
		return
	_hold_t += delta
	if _hold_t >= 0.0:
		var step := FAST_STEP if (Input.is_action_pressed(&"tab_prev")
				or Input.is_action_pressed(&"tab_next")) else 1
		_move_cursor(dir * step)
		_hold_t = -0.06


# --------------------------------------------------------------------------
# Drawing
# --------------------------------------------------------------------------

func _draw() -> void:
	var font := get_theme_default_font()
	draw_rect(Rect2(Vector2.ZERO, size), ThemeFactory.BG_DEEP)
	if model == null:
		if font != null:
			draw_string(font, Vector2(24, size.y * 0.5), "No sprite selected",
					HORIZONTAL_ALIGNMENT_LEFT, -1, 15, ThemeFactory.TEXT_FAINT)
		return
	var cell := _cell()
	var origin := _origin()
	var area := Rect2(origin, Vector2(model.width, model.height) * cell)
	# Canvas plate.
	draw_rect(area.grow(10), Color(ThemeFactory.PANEL_2, 0.7))
	draw_rect(area.grow(10), ThemeFactory.LINE_SOFT, false, 1.0)
	# Transparency checker (one square per pixel cell).
	for y in model.height:
		for x in model.width:
			var shade := ThemeFactory.PANEL if (x + y) % 2 == 0 else ThemeFactory.BG_DEEP.lightened(0.06)
			draw_rect(Rect2(origin + Vector2(x, y) * cell, Vector2(cell, cell)), shade)
	# Onion skin (previous frame ghost).
	if onion_enabled and not playing and model.current_frame > 0:
		_draw_frame(model.current_frame - 1, origin, cell, 0.30, true)
	# Current frame (or playback frame).
	var fi: int = play_frame if (playing and play_frame >= 0) else model.current_frame
	_draw_frame(fi, origin, cell, 1.0, false)
	# Grid.
	if cell >= 5.0:
		_draw_grid(origin, cell)
	draw_rect(area, ThemeFactory.LINE, false, 1.0)
	_draw_rulers(font, origin, cell, area)
	_draw_shape_preview(origin, cell)
	_draw_cursor(origin, cell, area)
	if playing:
		_draw_play_chip(font)


func _draw_frame(fi: int, origin: Vector2, cell: float, alpha: float, ghost: bool) -> void:
	if fi < 0 or fi >= model.frame_count():
		return
	var px := model.pixels(fi)
	for y in model.height:
		for x in model.width:
			var idx := int(px[y * model.width + x])
			if idx <= 0:
				continue
			var c := _palette_color(idx)
			if ghost:
				c = c.lerp(ThemeFactory.PINK, 0.35)
			if alpha < 1.0:
				c.a *= alpha
			draw_rect(Rect2(origin + Vector2(x, y) * cell, Vector2(cell, cell)), c)


func _palette_color(idx: int) -> Color:
	if model != null and idx >= 0 and idx < model.palette.size():
		return model.palette[idx]
	return Color.MAGENTA


func _draw_grid(origin: Vector2, cell: float) -> void:
	for x in model.width + 1:
		var c := Color(1, 1, 1, 0.14) if x % 8 == 0 else Color(0, 0, 0, 0.22)
		if x == 0 or x == model.width:
			c = Color(ThemeFactory.MINT, 0.35)
		draw_line(origin + Vector2(x, 0) * cell, origin + Vector2(x, model.height) * cell, c, 1.0)
	for y in model.height + 1:
		var c := Color(1, 1, 1, 0.14) if y % 8 == 0 else Color(0, 0, 0, 0.22)
		if y == 0 or y == model.height:
			c = Color(ThemeFactory.MINT, 0.35)
		draw_line(origin + Vector2(0, y) * cell, origin + Vector2(model.width, y) * cell, c, 1.0)


func _draw_rulers(font: Font, origin: Vector2, cell: float, area: Rect2) -> void:
	if font == null:
		return
	var every := 4 if cell >= 13.0 else 8
	var top_y := origin.y - 5.0
	var left_x := origin.x - 5.0
	if top_y > 10.0:
		for x in range(0, model.width, every):
			var label := str(x)
			var pos := Vector2(origin.x + x * cell + cell * 0.5 - 3.0 * label.length(), top_y)
			draw_string(font, pos, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, ThemeFactory.TEXT_FAINT)
	if left_x > 10.0:
		for y in range(0, model.height, every):
			var label := str(y)
			var pos := Vector2(left_x - 6.0 * label.length(), origin.y + y * cell + cell * 0.5 + 4.0)
			draw_string(font, pos, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, ThemeFactory.TEXT_FAINT)
	# Corner readout.
	if font != null and top_y > 10.0 and left_x > 10.0:
		draw_string(font, Vector2(left_x - 44, top_y), "%d×%d" % [model.width, model.height],
				HORIZONTAL_ALIGNMENT_LEFT, -1, 10, ThemeFactory.TEXT_FAINT)


func _draw_shape_preview(origin: Vector2, cell: float) -> void:
	if _shape_anchor.x < 0:
		return
	var pts: Array[Vector2i] = []
	if _shape_kind == Tool.LINE:
		pts = SpriteModel.line_points(_shape_anchor.x, _shape_anchor.y, cursor.x, cursor.y)
	else:
		pts = SpriteModel.rect_points(_shape_anchor.x, _shape_anchor.y, cursor.x, cursor.y)
	var c := _palette_color(color_index)
	c.a = 0.55
	for p in pts:
		draw_rect(Rect2(origin + Vector2(p) * cell, Vector2(cell, cell)), c)
	var a := Rect2(origin + Vector2(_shape_anchor) * cell, Vector2(cell, cell))
	draw_rect(a.grow(2), ThemeFactory.AMBER, false, 2.0)


func _draw_cursor(origin: Vector2, cell: float, area: Rect2) -> void:
	var r := Rect2(origin + Vector2(cursor) * cell, Vector2(cell, cell))
	# Aim guides.
	draw_line(Vector2(area.position.x, r.position.y + cell * 0.5),
			Vector2(area.end.x, r.position.y + cell * 0.5), Color(1, 1, 1, 0.10), 1.0)
	draw_line(Vector2(r.position.x + cell * 0.5, area.position.y),
			Vector2(r.position.x + cell * 0.5, area.end.y), Color(1, 1, 1, 0.10), 1.0)
	draw_rect(r.grow(1), Color(0, 0, 0, 0.85), false, 2.0)
	draw_rect(r, ThemeFactory.PINK, false, 2.0)
	# Corner brackets.
	var ext := 5.0
	var col := ThemeFactory.PINK
	for corner in [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]:
		var sx := 1.0 if corner.x == r.position.x else -1.0
		var sy := 1.0 if corner.y == r.position.y else -1.0
		draw_line(corner, corner + Vector2(ext * sx, 0), col, 2.0)
		draw_line(corner, corner + Vector2(0, ext * sy), col, 2.0)


func _draw_play_chip(font: Font) -> void:
	if font == null:
		return
	var text := "PLAY %d/%d" % [play_frame + 1, model.frame_count()]
	var box := Rect2(Vector2(12, 12), Vector2(10 + text.length() * 8, 24))
	draw_rect(box, Color(ThemeFactory.BG_DEEP, 0.85))
	draw_rect(box, ThemeFactory.MINT, false, 1.0)
	draw_string(font, box.position + Vector2(6, 17), text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 12, ThemeFactory.MINT)
