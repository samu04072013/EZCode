extends Control
## Hero illustration for the main menu: a stylised console screen whose motif
## changes with the featured entry. Pure primitives, no textures.

var mode: StringName = &"play"
var accent: Color = ThemeFactory.MINT


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)


func set_mode(m: StringName, color: Color = ThemeFactory.MINT) -> void:
	mode = m
	accent = color
	queue_redraw()


func _draw() -> void:
	var w := size.x
	var h := size.y
	if w < 40.0 or h < 40.0:
		return
	var pad := 10.0
	var screen := Rect2(Vector2(pad, pad), Vector2(w - pad * 2.0, h - pad * 2.0))

	# Ambient glow behind the screen.
	for i in 4:
		draw_circle(screen.get_center(), minf(w, h) * (0.52 - i * 0.07), Color(accent, 0.012 + i * 0.006))

	# Screen frame.
	var frame := StyleBoxFlat.new()
	frame.bg_color = Color(ThemeFactory.BG_DEEP, 0.92)
	frame.border_color = Color(accent, 0.30)
	frame.set_border_width_all(1)
	frame.set_corner_radius_all(10)
	draw_style_box(frame, screen)

	# Dotted grid inside the screen.
	var step := 16.0
	var gx := screen.position.x + 8.0
	while gx < screen.end.x - 4.0:
		var gy := screen.position.y + 8.0
		while gy < screen.end.y - 4.0:
			draw_circle(Vector2(gx, gy), 0.7, Color(1, 1, 1, 0.035))
			gy += step
		gx += step

	# Scanlines.
	var line_y := screen.position.y + 6.0
	while line_y < screen.end.y - 3.0:
		draw_line(Vector2(screen.position.x + 3, line_y), Vector2(screen.end.x - 3, line_y), Color(0, 0, 0, 0.18), 1.0)
		line_y += 4.0

	var c := accent
	var u := minf(w, h) / 160.0
	var mid := screen.get_center()
	match mode:
		&"play":
			_draw_play_screen(mid, u, c)
		&"coop":
			_draw_coop_screen(mid, u, c)
		&"levels":
			_draw_levels_screen(mid, u, c)
		&"create":
			_draw_create_screen(mid, u, c)
		&"settings":
			_draw_settings_screen(mid, u, c)
		&"quit":
			_draw_quit_screen(mid, u, c)
		_:
			draw_circle(mid, 18.0 * u, c)

	# Corner ticks - console HUD flavour.
	var tick := 8.0
	for corner in [
		[Vector2(screen.position.x + 6, screen.position.y + 6), Vector2(1, 1)],
		[Vector2(screen.end.x - 6, screen.position.y + 6), Vector2(-1, 1)],
		[Vector2(screen.position.x + 6, screen.end.y - 6), Vector2(1, -1)],
		[Vector2(screen.end.x - 6, screen.end.y - 6), Vector2(-1, -1)],
	]:
		var p: Vector2 = corner[0]
		var d: Vector2 = corner[1]
		draw_line(p, p + Vector2(tick * d.x, 0), Color(c, 0.5), 1.2)
		draw_line(p, p + Vector2(0, tick * d.y), Color(c, 0.5), 1.2)


func _draw_play_screen(mid: Vector2, u: float, c: Color) -> void:
	# Play triangle.
	draw_colored_polygon(PackedVector2Array([
		mid + Vector2(-12, -16) * u, mid + Vector2(18, 0) * u, mid + Vector2(-12, 16) * u,
	]), c)
	# Signal arcs, as if the console is broadcasting.
	for i in 3:
		draw_arc(mid + Vector2(24, -20) * u, (10.0 + i * 9.0) * u, -PI * 0.45, PI * 0.45, 18, Color(c, 0.55 - i * 0.14), 1.6 * u, true)
	# Two player pips.
	draw_circle(mid + Vector2(-46, 22) * u, 4.0 * u, ThemeFactory.CYAN)
	draw_circle(mid + Vector2(-34, 22) * u, 4.0 * u, ThemeFactory.PINK)


func _draw_coop_screen(mid: Vector2, u: float, c: Color) -> void:
	var a := mid + Vector2(-22, 6) * u
	var b := mid + Vector2(22, 6) * u
	draw_line(a, b, Color(c, 0.7), 2.0 * u, true)
	for i in 5:
		var t := float(i) / 4.0
		draw_circle(a.lerp(b, t), 1.7 * u, Color(c, 0.5 + 0.5 * sin(t * PI)))
	# Two stylised heads + shoulders.
	for pair in [[a, ThemeFactory.CYAN], [b, ThemeFactory.PINK]]:
		var p: Vector2 = pair[0]
		var col: Color = pair[1]
		draw_circle(p + Vector2(0, -14) * u, 7.0 * u, col)
		draw_arc(p + Vector2(0, 4) * u, 11.0 * u, PI, TAU, 16, Color(col, 0.8), 2.0 * u, true)


func _draw_levels_screen(mid: Vector2, u: float, c: Color) -> void:
	for i in 3:
		var r := Rect2(mid + Vector2(-42 + i * 6, -22 + i * 12) * u, Vector2(72, 20) * u)
		draw_rect(r, Color(ThemeFactory.PANEL_2, 0.95))
		draw_rect(r, Color(c, 0.35 + i * 0.2), false, 1.4 * u)
		draw_rect(Rect2(r.position + Vector2(6, 6) * u, Vector2(20, 8) * u), Color(c, 0.25 + i * 0.2))
		draw_line(r.position + Vector2(32, 8) * u, r.position + Vector2(64, 8) * u, Color(c, 0.4), 1.5 * u, true)
		draw_line(r.position + Vector2(32, 13) * u, r.position + Vector2(52, 13) * u, Color(c, 0.22), 1.2 * u, true)


func _draw_create_screen(mid: Vector2, u: float, c: Color) -> void:
	var w := maxf(1.0, 2.2 * u)
	draw_line(mid + Vector2(-26, -18) * u, mid + Vector2(-42, 0) * u, c, w, true)
	draw_line(mid + Vector2(-42, 0) * u, mid + Vector2(-26, 18) * u, c, w, true)
	draw_line(mid + Vector2(26, -18) * u, mid + Vector2(42, 0) * u, c, w, true)
	draw_line(mid + Vector2(42, 0) * u, mid + Vector2(26, 18) * u, c, w, true)
	draw_line(mid + Vector2(7, -22) * u, mid + Vector2(-7, 22) * u, Color(c, 0.55), w, true)
	draw_circle(mid + Vector2(0, 0) * u, 52.0 * u, Color(c, 0.03))


func _draw_settings_screen(mid: Vector2, u: float, c: Color) -> void:
	for i in 3:
		var y := mid.y + (-18.0 + i * 18.0) * u
		var x0 := mid.x - 44.0 * u
		var x1 := mid.x + 44.0 * u
		draw_line(Vector2(x0, y), Vector2(x1, y), Color(c, 0.45), maxf(1.0, 2.0 * u), true)
		var knob := mid.x + (-18.0 if i == 0 else (24.0 if i == 1 else 2.0)) * u
		draw_circle(Vector2(knob, y), 5.0 * u, c)
		draw_circle(Vector2(knob, y), 9.0 * u, Color(c, 0.16))


func _draw_quit_screen(mid: Vector2, u: float, c: Color) -> void:
	draw_arc(mid, 26.0 * u, -PI * 0.78, PI * 0.78, 28, c, maxf(1.5, 2.4 * u), true)
	draw_line(mid + Vector2(0, -34) * u, mid + Vector2(0, 2) * u, c, maxf(1.5, 2.4 * u), true)
