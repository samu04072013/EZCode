extends Control
## Full-bleed front-end backdrop: navy gradient, a soft accent glow, a faint
## technical grid and a bottom vignette. Drawn with primitives so it costs no
## textures and scales to any resolution.

var accent := ThemeFactory.MINT


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)


func set_accent(color: Color) -> void:
	accent = color
	queue_redraw()


func _draw() -> void:
	var w := size.x
	var h := size.y
	if w <= 1.0 or h <= 1.0:
		return

	# Vertical gradient: deep at the top, slightly lifted at the bottom.
	draw_polygon(
		PackedVector2Array([Vector2(0, 0), Vector2(w, 0), Vector2(w, h), Vector2(0, h)]),
		PackedColorArray([
			ThemeFactory.BG_DEEP, ThemeFactory.BG_DEEP,
			ThemeFactory.BG, ThemeFactory.BG,
		]))

	# Accent glow in the upper right, built from stacked translucent circles.
	var glow := Vector2(w * 0.86, h * 0.16)
	for i in 7:
		var radius := 300.0 - i * 34.0
		var alpha := 0.006 + i * 0.004
		draw_circle(glow, radius, Color(accent, alpha))
	# Secondary cool glow bottom-left.
	for i in 4:
		draw_circle(Vector2(w * 0.08, h * 0.92), 240.0 - i * 42.0, Color(ThemeFactory.CYAN, 0.005 + i * 0.003))

	# Technical grid.
	var step := 64.0
	var x := 0.0
	while x < w:
		draw_line(Vector2(x, 0), Vector2(x, h), Color(1, 1, 1, 0.016), 1.0)
		x += step
	var y := 0.0
	while y < h:
		draw_line(Vector2(0, y), Vector2(w, y), Color(1, 1, 1, 0.016), 1.0)
		y += step

	# Horizon hairline + bottom vignette keep the content anchored.
	draw_line(Vector2(0, h - 1), Vector2(w, h - 1), Color(accent, 0.10), 1.0)
	draw_polygon(
		PackedVector2Array([Vector2(0, h), Vector2(w, h), Vector2(w, h - 140), Vector2(0, h - 60)]),
		PackedColorArray([
			Color(ThemeFactory.BG_DEEP, 0.65), Color(ThemeFactory.BG_DEEP, 0.65),
			Color(ThemeFactory.BG_DEEP, 0.0), Color(ThemeFactory.BG_DEEP, 0.0),
		]))
