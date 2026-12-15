class_name FrameStrip
extends Control
## Horizontal filmstrip of animation frames with live thumbnails.
## D-pad / arrow keys step frames when focused.

signal frame_selected(index: int)
signal cancel_requested
signal focus_actions_requested

const CELL_W := 62.0
const THUMB := 48.0
const PAD := 6.0

var model: SpriteModel = null
var playing_frame := -1


func _ready() -> void:
	focus_mode = Control.FOCUS_ALL
	mouse_filter = Control.MOUSE_FILTER_STOP


func set_model(m: SpriteModel) -> void:
	model = m
	queue_redraw()


func _visible_count() -> int:
	if model == null:
		return 0
	return maxi(1, int(floor((size.x - PAD * 2.0) / CELL_W)))


func _first_visible() -> int:
	if model == null:
		return 0
	var count := _visible_count()
	var cur := model.current_frame
	if cur < count:
		return 0
	return mini(cur - count + 1, maxi(0, model.frame_count() - count))


func _frame_at(pos: Vector2) -> int:
	if model == null:
		return -1
	var first := _first_visible()
	var i := first + int(floor((pos.x - PAD) / CELL_W))
	if i < first or i >= model.frame_count():
		return -1
	if pos.y < PAD or pos.y > size.y - PAD:
		return -1
	return i


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		grab_focus()
		var idx := _frame_at(event.position)
		if idx >= 0:
			frame_selected.emit(idx)
		accept_event()
		return
	if event is InputEventKey and event.pressed:
		if _handle_nav(event):
			accept_event()
	elif event is InputEventJoypadButton and event.pressed:
		if _handle_nav(event):
			accept_event()


func _handle_nav(event: InputEvent) -> bool:
	if model == null:
		return false
	var delta := 0
	if event.is_action_pressed(&"ui_left"):
		delta = -1
	elif event.is_action_pressed(&"ui_right"):
		delta = 1
	elif event.is_action_pressed(&"ui_down"):
		focus_actions_requested.emit()
		return true
	elif event.is_action_pressed(&"ui_up"):
		return true
	elif event.is_action_pressed(&"btn_accept"):
		return true
	elif event.is_action_pressed(&"btn_cancel"):
		cancel_requested.emit()
		return true
	else:
		return false
	var next := clampi(model.current_frame + delta, 0, model.frame_count() - 1)
	if next != model.current_frame:
		frame_selected.emit(next)
	return true


func _notification(what: int) -> void:
	if what == NOTIFICATION_FOCUS_ENTER or what == NOTIFICATION_FOCUS_EXIT:
		queue_redraw()


func _draw() -> void:
	var font := get_theme_default_font()
	draw_rect(Rect2(Vector2.ZERO, size), ThemeFactory.BG_DEEP)
	if model == null:
		return
	var first := _first_visible()
	var count := _visible_count()
	for slot in count:
		var i := first + slot
		if i >= model.frame_count():
			break
		var cell := Rect2(Vector2(PAD + slot * CELL_W, PAD), Vector2(THUMB + 6, size.y - PAD * 2))
		var thumb := Rect2(cell.position + Vector2(3, 2), Vector2(THUMB, THUMB))
		# Checkerboard + pixels.
		var check := 6.0
		var n := int(ceil(THUMB / check))
		for yy in n:
			for xx in n:
				var shade := ThemeFactory.PANEL if (xx + yy) % 2 == 0 else ThemeFactory.BG_DEEP.lightened(0.05)
				var p := thumb.position + Vector2(xx, yy) * check
				var sz := Vector2(minf(check, thumb.end.x - p.x), minf(check, thumb.end.y - p.y))
				draw_rect(Rect2(p, sz), shade)
		var px := model.pixels(i)
		var sx := THUMB / float(model.width)
		var sy := THUMB / float(model.height)
		for y in model.height:
			for x in model.width:
				var idx := int(px[y * model.width + x])
				if idx <= 0:
					continue
				var c: Color = model.palette[idx] if idx < model.palette.size() else Color.MAGENTA
				draw_rect(Rect2(thumb.position + Vector2(x * sx, y * sy),
						Vector2(ceili(sx), ceili(sy))), c)
		var is_current := i == model.current_frame
		draw_rect(thumb.grow(2), ThemeFactory.PINK if is_current else ThemeFactory.LINE,
				false, 2.0 if is_current else 1.0)
		if i == playing_frame:
			draw_rect(thumb.grow(4), ThemeFactory.MINT, false, 2.0)
		if font != null:
			var label := "%d · %dms" % [i + 1, model.frame_duration(i)]
			draw_string(font, cell.position + Vector2(4, THUMB + 16), label,
					HORIZONTAL_ALIGNMENT_LEFT, -1, 10,
					ThemeFactory.TEXT if is_current else ThemeFactory.TEXT_FAINT)
	if has_focus():
		draw_rect(Rect2(Vector2.ZERO, size), Color(ThemeFactory.PINK, 0.55), false, 1.0)
