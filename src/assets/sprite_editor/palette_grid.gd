class_name PaletteGrid
extends Control
## 16-colour swatch grid for the sprite editor. Mouse, keyboard and
## controller navigable; index 0 is marked as transparent.

signal color_selected(index: int)
signal cancel_requested

const COLS := 4
const GAP := 5.0

var palette := PackedColorArray()
var selected_index := 6
var cursor_index := 6


func _ready() -> void:
	focus_mode = Control.FOCUS_ALL
	mouse_filter = Control.MOUSE_FILTER_STOP


func set_palette(pal: PackedColorArray, keep_selection := true) -> void:
	palette = pal.duplicate()
	if not keep_selection:
		selected_index = mini(6, maxi(0, palette.size() - 1))
	selected_index = clampi(selected_index, 0, maxi(0, palette.size() - 1))
	cursor_index = selected_index
	queue_redraw()


func set_selected(index: int) -> void:
	selected_index = clampi(index, 0, maxi(0, palette.size() - 1))
	cursor_index = selected_index
	queue_redraw()


func _rows() -> int:
	return int(ceil(float(palette.size()) / float(COLS)))


func _cell_size() -> Vector2:
	var rows := maxi(_rows(), 1)
	var w := (size.x - GAP * (COLS + 1)) / COLS
	var h := (size.y - GAP * (rows + 1)) / rows
	var s := minf(w, h)
	return Vector2(s, s)


func _cell_rect(index: int) -> Rect2:
	var cs := _cell_size()
	var row := index / COLS
	var col := index % COLS
	var total_w := cs.x * COLS + GAP * (COLS - 1)
	var total_h := cs.y * _rows() + GAP * (maxi(_rows(), 1) - 1)
	var start := (size - Vector2(total_w, total_h)) * 0.5
	return Rect2(start + Vector2(col, row) * (cs + Vector2(GAP, GAP)), cs)


func _index_at(pos: Vector2) -> int:
	for i in palette.size():
		if _cell_rect(i).grow(GAP * 0.5).has_point(pos):
			return i
	return -1


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var idx := _index_at(event.position)
		grab_focus()
		if idx >= 0:
			_select(idx)
		accept_event()
		return
	if event is InputEventKey and event.pressed:
		if _handle_nav(event):
			accept_event()
	elif event is InputEventJoypadButton and event.pressed:
		if _handle_nav(event):
			accept_event()


func _handle_nav(event: InputEvent) -> bool:
	var delta := Vector2i.ZERO
	if event.is_action_pressed(&"ui_left"):
		delta = Vector2i(-1, 0)
	elif event.is_action_pressed(&"ui_right"):
		delta = Vector2i(1, 0)
	elif event.is_action_pressed(&"ui_up"):
		delta = Vector2i(0, -1)
	elif event.is_action_pressed(&"ui_down"):
		delta = Vector2i(0, 1)
	elif event.is_action_pressed(&"btn_accept"):
		_select(cursor_index)
		return true
	elif event.is_action_pressed(&"btn_cancel"):
		cancel_requested.emit()
		return true
	elif event is InputEventJoypadButton and event.button_index == JOY_BUTTON_BACK:
		cancel_requested.emit()
		return true
	else:
		return false
	var next := cursor_index + delta.x + delta.y * COLS
	if next >= 0 and next < palette.size():
		cursor_index = next
		_select(next)
	else:
		queue_redraw()
	return true


func _select(index: int) -> void:
	selected_index = index
	cursor_index = index
	color_selected.emit(index)
	queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_FOCUS_ENTER or what == NOTIFICATION_FOCUS_EXIT:
		queue_redraw()


func _draw() -> void:
	var font := get_theme_default_font()
	for i in palette.size():
		var r := _cell_rect(i)
		var c: Color = palette[i]
		if c.a <= 0.0:
			# Transparency: checkerboard with a diagonal marker.
			draw_rect(r, ThemeFactory.PANEL_2)
			var step := maxf(4.0, r.size.x / 4.0)
			var n := int(ceil(r.size.x / step))
			for yy in n:
				for xx in n:
					if (xx + yy) % 2 == 0:
						continue
					var p := r.position + Vector2(xx, yy) * step
					var sz := Vector2(minf(step, r.end.x - p.x), minf(step, r.end.y - p.y))
					draw_rect(Rect2(p, sz), ThemeFactory.PANEL_3)
			draw_line(r.position, r.end, ThemeFactory.RED, 2.0)
		else:
			draw_rect(r, c)
		draw_rect(r, Color(0, 0, 0, 0.5), false, 1.0)
		if font != null:
			var label := "T" if i == 0 else str(i)
			var lc := ThemeFactory.INK if c.a > 0.4 and c.get_luminance() > 0.45 else ThemeFactory.TEXT_DIM
			draw_string(font, r.position + Vector2(4, r.size.y - 4), label,
					HORIZONTAL_ALIGNMENT_LEFT, -1, 10, lc)
		if i == selected_index:
			draw_rect(r.grow(2), ThemeFactory.MINT, false, 2.5)
		if has_focus() and i == cursor_index:
			draw_rect(r.grow(5), ThemeFactory.PINK, false, 1.5)
