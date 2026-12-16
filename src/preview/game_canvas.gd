class_name PreviewCanvas
extends Control
## The game screen container.
##
## Single mode is one 640x360 logical screen, integer-scaled (2x at 720p,
## 3x at 1080p, 6x at 4K). Split modes divide that same logical canvas
## between 1-4 players: each player gets a clipped viewport with its own
## camera offset and a thin divider. Screens are child Controls so
## clip_contents gives real per-viewport clipping.

const Screen := preload("res://src/preview/preview_screen.gd")

const LOGICAL_SIZE := Vector2(640, 360)
const SPLIT_MODES: Array[String] = ["none", "vertical", "horizontal"]
const PLAYER_COLORS: Array[int] = [6, 11, 13, 8]

var buffer
var project
var placeholder_text := ""
var placeholder_hint := ""
var show_scanlines := true
## 0 = auto-fit integer scale, otherwise an explicit integer zoom.
var fixed_scale := 0
## "none", "vertical" (columns) or "horizontal" (rows).
var split_mode := "none"
var player_count := 1

var _screens: Array = []
var _cameras: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO]
var _overlay: Control


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	resized.connect(_relayout)
	_relayout()


## Effective integer scale: the selected zoom, or the largest that fits.
func scale_factor() -> int:
	if fixed_scale > 0:
		return fixed_scale
	if size.x < 1.0 or size.y < 1.0:
		return 1
	return maxi(1, int(floor(minf(size.x / LOGICAL_SIZE.x, size.y / LOGICAL_SIZE.y))))


# --------------------------------------------------------------------------
# Split layout
# --------------------------------------------------------------------------

## Logical rects for each player. The 640x360 canvas is divided evenly;
## any remainder goes to the first viewports so the parts always sum to
## exactly 640 (or 360).
static func split_rects(count: int, mode: String) -> Array[Rect2]:
	var out: Array[Rect2] = []
	var n := clampi(count, 1, 4)
	if n <= 1 or (mode != "vertical" and mode != "horizontal"):
		out.append(Rect2(Vector2.ZERO, LOGICAL_SIZE))
		return out
	if mode == "vertical":
		var widths := _divide(int(LOGICAL_SIZE.x), n)
		var x := 0
		for w in widths:
			out.append(Rect2(x, 0, w, int(LOGICAL_SIZE.y)))
			x += w
	else:
		var heights := _divide(int(LOGICAL_SIZE.y), n)
		var y := 0
		for h in heights:
			out.append(Rect2(0, y, int(LOGICAL_SIZE.x), h))
			y += h
	return out


## Split `total` into `n` integer parts, remainder on the first parts.
static func _divide(total: int, n: int) -> Array[int]:
	var out: Array[int] = []
	if n <= 0:
		return out
	var base := total / n
	var rem := total % n
	for i in n:
		out.append(base + (1 if i < rem else 0))
	return out


func set_players(n: int) -> void:
	var next := clampi(n, 1, 4)
	if next == player_count:
		return
	player_count = next
	_relayout()


func set_split(mode: String) -> void:
	var m := mode.to_lower()
	if not SPLIT_MODES.has(m) or m == split_mode:
		return
	split_mode = m
	_relayout()


func set_camera(player: int, offset: Vector2) -> void:
	if player < 1 or player > 4:
		return
	_cameras[player - 1] = offset
	if player - 1 < _screens.size():
		var screen = _screens[player - 1]
		screen.camera_offset = offset
		screen.queue_redraw()


func camera_offset(player: int) -> Vector2:
	if player < 1 or player > 4:
		return Vector2.ZERO
	return _cameras[player - 1]


func set_placeholder(text: String, hint := "") -> void:
	placeholder_text = text
	placeholder_hint = hint
	if _overlay != null:
		_overlay.placeholder_text = text
		_overlay.placeholder_hint = hint
		_overlay.queue_redraw()


## Rebuild the viewports (call after changing scale, project or buffer).
func refresh() -> void:
	_relayout()


## Redraw the game surfaces for one new frame.
func redraw() -> void:
	for s in _screens:
		s.queue_redraw()
	if _overlay != null:
		_overlay.queue_redraw()


func _relayout() -> void:
	for s in _screens:
		remove_child(s)
		s.free()
	_screens.clear()

	var rects := split_rects(player_count, split_mode)
	var factor := scale_factor()
	var total := LOGICAL_SIZE * float(factor)
	var origin := ((size - total) * 0.5).floor()

	for i in rects.size():
		var r: Rect2 = rects[i]
		var screen = Screen.new()
		screen.buffer = buffer
		screen.project = project
		screen.view_rect = r
		screen.camera_offset = _cameras[i]
		screen.render_scale = factor
		screen.show_scanlines = show_scanlines
		screen.position = origin + r.position * float(factor)
		screen.size = r.size * float(factor)
		add_child(screen)
		_screens.append(screen)

	if _overlay == null:
		_overlay = FrameOverlay.new()
		add_child(_overlay)
	# New screens are appended after the overlay; keep the frame/dividers on top.
	move_child(_overlay, get_child_count() - 1)
	_overlay.position = origin
	_overlay.size = total
	_overlay.scale_factor = factor
	_overlay.view_rects = rects
	_overlay.placeholder_text = placeholder_text
	_overlay.placeholder_hint = placeholder_hint
	_overlay.queue_redraw()


# --------------------------------------------------------------------------
# Frame + dividers + placeholder, drawn above the game screens.
# --------------------------------------------------------------------------

class FrameOverlay extends Control:
	var scale_factor := 1
	var view_rects: Array = []
	var placeholder_text := ""
	var placeholder_hint := ""
	var _mono: Font

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		# Thin dividers between viewports.
		for i in range(1, view_rects.size()):
			var prev: Rect2 = view_rects[i - 1]
			var r: Rect2 = view_rects[i]
			var color := Color(ThemeFactory.MINT, 0.45)
			if absf(r.position.x - (prev.position.x + prev.size.x)) < 1.0:
				draw_line(Vector2(r.position.x * scale_factor, 0),
						Vector2(r.position.x * scale_factor, size.y), color, 2.0)
			elif r.position.y > 0.0:
				draw_line(Vector2(0, r.position.y * scale_factor),
						Vector2(size.x, r.position.y * scale_factor), color, 2.0)

		# Neon frame around the whole screen.
		draw_rect(Rect2(Vector2.ZERO, size).grow(-2.0), Color(ThemeFactory.MINT, 0.20), false, 6.0)
		draw_rect(Rect2(Vector2.ZERO, size).grow(-1.0), ThemeFactory.MINT, false, 2.0)

		if placeholder_text != "":
			_draw_placeholder()

	func _draw_placeholder() -> void:
		draw_set_transform(Vector2.ZERO, 0.0, Vector2(float(scale_factor), float(scale_factor)))
		for x in range(0, 641, 40):
			draw_line(Vector2(x, 0), Vector2(x, 360), Color(ThemeFactory.LINE, 0.30))
		for y in range(0, 361, 40):
			draw_line(Vector2(0, y), Vector2(640, y), Color(ThemeFactory.LINE, 0.30))

		var font := _font()
		var center := Vector2(320, 180)
		var badge := center + Vector2(0, -70)
		draw_circle(badge, 28.0, Color(ThemeFactory.MINT, 0.10))
		draw_colored_polygon(PackedVector2Array([
			badge + Vector2(-7, -12), badge + Vector2(-7, 12), badge + Vector2(13, 0),
		]), ThemeFactory.MINT)

		var title_size := 22
		var tw := font.get_string_size(placeholder_text, HORIZONTAL_ALIGNMENT_LEFT, -1, title_size).x
		draw_string(font, Vector2((640.0 - tw) * 0.5, center.y + 6.0),
				placeholder_text, HORIZONTAL_ALIGNMENT_LEFT, -1, title_size, ThemeFactory.AMBER)
		if placeholder_hint != "":
			var hint_size := 15
			var hw := font.get_string_size(placeholder_hint, HORIZONTAL_ALIGNMENT_LEFT, -1, hint_size).x
			draw_string(font, Vector2((640.0 - hw) * 0.5, center.y + 34.0),
					placeholder_hint, HORIZONTAL_ALIGNMENT_LEFT, -1, hint_size, ThemeFactory.TEXT_DIM)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	func _font() -> Font:
		if _mono == null:
			_mono = ThemeFactory.mono_font()
			if _mono == null:
				_mono = ThemeDB.fallback_font
		return _mono
