extends Control
## Tiny vector icon drawn with Godot primitives (no font glyphs), so the tool
## model stays legible and identical on every platform and resolution.
## Instantiate through UIKit.tool_icon(kind, color, size).

var kind: StringName = &"code"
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
	var w := maxf(1.0, 2.0 * u)
	match kind:
		&"code":
			draw_line(Vector2(9, 7) * u, Vector2(4, 12) * u, c, w, true)
			draw_line(Vector2(4, 12) * u, Vector2(9, 17) * u, c, w, true)
			draw_line(Vector2(15, 7) * u, Vector2(20, 12) * u, c, w, true)
			draw_line(Vector2(20, 12) * u, Vector2(15, 17) * u, c, w, true)
			draw_line(Vector2(13.5, 6) * u, Vector2(10.5, 18) * u, Color(c, 0.55), w, true)
		&"graph":
			var a := Vector2(6, 18) * u
			var b := Vector2(12, 6) * u
			var d := Vector2(19, 17) * u
			draw_line(a, b, c, w, true)
			draw_line(b, d, c, w, true)
			draw_line(a, d, Color(c, 0.45), w, true)
			draw_circle(a, 2.8 * u, c)
			draw_circle(b, 2.8 * u, c)
			draw_circle(d, 2.8 * u, c)
		&"sprite":
			for ix in 3:
				for iy in 3:
					var r := Rect2(Vector2(6 + ix * 4.2, 6 + iy * 4.2) * u, Vector2(3.2, 3.2) * u)
					draw_rect(r, c if (ix + iy) % 2 == 0 else Color(c, 0.35))
		&"sound":
			var heights := [8.0, 15.0, 19.0, 12.0]
			for i in heights.size():
				var h: float = heights[i] * u
				var x := (5.5 + i * 4.4) * u
				draw_rect(Rect2(Vector2(x, 12 * u - h / 2.0), Vector2(2.4 * u, h)), c)
		&"files":
			draw_rect(Rect2(Vector2(5, 8) * u, Vector2(14, 10) * u), Color(c, 0.22))
			draw_rect(Rect2(Vector2(5, 8) * u, Vector2(14, 10) * u), c, false, w)
			draw_rect(Rect2(Vector2(7.5, 5.5) * u, Vector2(6, 3) * u), c)
		&"run":
			draw_colored_polygon(PackedVector2Array([
				Vector2(8, 5) * u, Vector2(19, 12) * u, Vector2(8, 19) * u,
			]), c)
		&"menu":
			for i in 3:
				draw_line(Vector2(5, 7 + i * 5) * u, Vector2(19, 7 + i * 5) * u, c, w, true)
		_:
			draw_circle(Vector2(12, 12) * u, 5.0 * u, c)
