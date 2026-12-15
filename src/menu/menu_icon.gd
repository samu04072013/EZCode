extends Control
## Small vector icon set for the front-end entries. Drawn with primitives so it
## never depends on a glyph being present in the UI font.

var kind: StringName = &"create"
var accent: Color = Color.WHITE


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)


func setup(icon_kind: StringName, color: Color, px: int = 20) -> void:
	kind = icon_kind
	accent = color
	custom_minimum_size = Vector2(px, px)
	size = Vector2(px, px)
	queue_redraw()


func _draw() -> void:
	var u := minf(size.x, size.y) / 24.0
	if u <= 0.0:
		return
	var c := accent
	var w := maxf(1.5, 2.0 * u)
	match kind:
		&"create":
			# Pencil over a canvas.
			draw_rect(Rect2(Vector2(4, 8) * u, Vector2(16, 12) * u), Color(c, 0.14))
			draw_rect(Rect2(Vector2(4, 8) * u, Vector2(16, 12) * u), Color(c, 0.7), false, maxf(1.0, 1.4 * u))
			draw_line(Vector2(9, 17) * u, Vector2(18, 6) * u, c, w, true)
			draw_line(Vector2(9, 17) * u, Vector2(10.6, 13.4) * u, c, w, true)
			draw_circle(Vector2(18, 6) * u, 1.6 * u, c)
		&"play":
			draw_arc(Vector2(12, 12) * u, 8.0 * u, 0.0, TAU, 28, Color(c, 0.8), maxf(1.2, 1.6 * u), true)
			draw_colored_polygon(PackedVector2Array([
				Vector2(10, 8) * u, Vector2(17, 12) * u, Vector2(10, 16) * u,
			]), c)
		&"coop":
			# Two linked player nodes.
			draw_circle(Vector2(8, 9) * u, 3.0 * u, Color(c, 0.9))
			draw_circle(Vector2(16, 15) * u, 3.0 * u, Color(c, 0.55))
			draw_line(Vector2(10, 11) * u, Vector2(14, 13) * u, Color(c, 0.85), w, true)
			draw_arc(Vector2(8, 9) * u, 5.0 * u, -2.4, 0.6, 10, Color(c, 0.35), maxf(1.0, 1.2 * u), true)
			draw_arc(Vector2(16, 15) * u, 5.0 * u, 0.7, 3.7, 10, Color(c, 0.35), maxf(1.0, 1.2 * u), true)
		&"levels":
			for i in 3:
				var r := Rect2(Vector2(5 + i * 2.0, 6 + i * 3.0) * u, Vector2(12, 7) * u)
				draw_rect(r, Color(c, 0.16 + i * 0.16))
				draw_rect(r, Color(c, 0.5 + i * 0.18), false, maxf(1.0, 1.2 * u))
			draw_line(Vector2(8, 9) * u, Vector2(14, 9) * u, c, maxf(1.0, 1.2 * u), true)
		&"settings":
			for i in 3:
				var y := (8.0 + i * 4.0) * u
				draw_line(Vector2(5, y / u) * u, Vector2(19, y / u) * u, Color(c, 0.55), maxf(1.0, 1.6 * u), true)
				var knob_x := (8.0 if i == 0 else (16.0 if i == 1 else 11.0)) * u
				draw_circle(Vector2(knob_x, y), 2.0 * u, c)
		&"quit":
			draw_arc(Vector2(12, 13) * u, 7.0 * u, -PI * 0.78, PI * 0.78, 24, c, w, true)
			draw_line(Vector2(12, 4) * u, Vector2(12, 11) * u, c, w, true)
		&"back":
			draw_polyline(PackedVector2Array([
				Vector2(14, 6) * u, Vector2(8, 12) * u, Vector2(14, 18) * u,
			]), c, w, true)
		&"lan":
			draw_circle(Vector2(12, 12) * u, 2.2 * u, c)
			for i in 3:
				var a := TAU * float(i) / 3.0 - PI / 2.0
				draw_line(Vector2(12, 12) * u, (Vector2(12, 12) + Vector2(cos(a), sin(a)) * 7.0) * u, Color(c, 0.7), maxf(1.0, 1.4 * u), true)
				draw_circle((Vector2(12, 12) + Vector2(cos(a), sin(a)) * 7.0) * u, 1.8 * u, Color(c, 0.85))
		_:
			draw_circle(Vector2(12, 12) * u, 5.0 * u, c)
