extends Control
## Procedural cover art for a catalog level.
##
## No image assets ship with the catalog: each thumbnail is drawn from the
## level id (deterministic seed) with its category accent, so every entry gets
## a distinct little cartridge label at any size. Row thumbnails and the big
## detail hero use the same drawing at different scales.

const CATEGORY_COLORS := {
	"Arcade": Color("#ff5d8f"),
	"Shooter": Color("#5ed4ff"),
	"Roguelike": Color("#a78bfa"),
	"Music": Color("#ffc857"),
	"Cozy": Color("#b6f05c"),
	"Puzzle": Color("#20e3b2"),
}

var _level: Dictionary = {}
var _hero := false


func setup(level: Dictionary, hero := false) -> void:
	_level = level
	_hero = hero
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	queue_redraw()


static func accent_for(category: String) -> Color:
	return CATEGORY_COLORS.get(category, ThemeFactory.MINT)


func _draw() -> void:
	var rect := Rect2(Vector2.ZERO, size)
	if rect.size.x < 8 or rect.size.y < 8:
		return
	var accent := accent_for(String(_level.get("category", "")))
	var bg := ThemeFactory.PANEL_2

	var card := StyleBoxFlat.new()
	card.bg_color = bg
	card.set_corner_radius_all(8)
	card.border_color = Color(accent, 0.45)
	card.set_border_width_all(1)
	draw_style_box(card, rect)

	var w := rect.size.x
	var h := rect.size.y
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(String(_level.get("id", "level")))

	# Sky tint + horizon glow.
	draw_rect(Rect2(1, 1, w - 2, h * 0.6), Color(accent, 0.07))
	draw_rect(Rect2(1, h * 0.55, w - 2, h * 0.45 - 1), Color(accent, 0.12))

	# Stars.
	var star_count := 22 if _hero else 14
	for i in star_count:
		var sx := floorf(rng.randf_range(4, w - 4))
		var sy := floorf(rng.randf_range(4, h * 0.55))
		draw_rect(Rect2(sx, sy, 1, 1), Color(1, 1, 1, rng.randf_range(0.20, 0.65)))

	# City / terrain silhouette along the horizon.
	var baseline := floorf(h * 0.74)
	var towers := 7 if _hero else 5
	for i in towers:
		var tw := rng.randf_range(w * 0.04, w * 0.13)
		var th := rng.randf_range(h * 0.10, h * 0.42)
		var tx := rng.randf_range(w * 0.02, w * 0.92)
		var shade := 0.18 + 0.05 * (i % 4)
		draw_rect(Rect2(tx, baseline - th, tw, th), Color(accent, shade))
		if rng.randf() > 0.55:
			var lit_y := baseline - th + rng.randf_range(4, maxf(5, th - 6))
			draw_rect(Rect2(tx + tw * 0.3, lit_y, maxf(1, tw * 0.25), 1), Color(1, 1, 1, 0.5))

	# Motif: a ringed "planet" over the skyline.
	var cx := w * rng.randf_range(0.36, 0.64)
	var cy := h * rng.randf_range(0.30, 0.44)
	var radius := minf(w, h) * (0.20 if _hero else 0.17)
	draw_circle(Vector2(cx, cy), radius, Color(accent, 0.92))
	draw_circle(Vector2(cx, cy), radius * 0.66, bg.darkened(0.12))
	draw_circle(Vector2(cx - radius * 0.22, cy - radius * 0.22), radius * 0.24, Color(1, 1, 1, 0.75))
	draw_arc(Vector2(cx, cy), radius * 1.45, 0.25, 2.9, 20, Color(accent, 0.55), 1.5)

	# Ground line + a running strip of track.
	draw_rect(Rect2(1, baseline, w - 2, 1), Color(accent, 0.55))
	var track_y := baseline + maxf(2, h * 0.05)
	var seg := maxf(3, w * 0.08)
	for i in int((w - 8) / (seg * 2)):
		draw_rect(Rect2(6 + i * seg * 2, track_y, seg, maxf(1, h * 0.025)), Color(accent, 0.35))

	# Bottom "cartridge" stripe: equalizer bars in the accent.
	var bar_y := h * 0.86
	draw_rect(Rect2(w * 0.07, bar_y, w * 0.86, maxf(3, h * 0.09)), Color(0, 0, 0, 0.30))
	var bars := 8 if _hero else 5
	var bar_w := (w * 0.8) / bars
	for i in bars:
		var bh := maxf(1, h * 0.055 * (0.4 + 0.6 * rng.randf()))
		draw_rect(Rect2(w * 0.09 + i * bar_w, bar_y + maxf(1, h * 0.09) - bh, bar_w * 0.62, bh),
			Color(accent, 0.75 if i % 2 == 0 else 0.4))

	# Subtle scanlines on the hero only.
	if _hero:
		for y in range(3, int(h), 3):
			draw_rect(Rect2(2, y, w - 4, 1), Color(0, 0, 0, 0.06))

	# Corner tick, like a cartridge label print mark.
	draw_rect(Rect2(w - 16, 7, 9, 2), Color(accent, 0.9))
	draw_rect(Rect2(w - 16, 11, 5, 2), Color(accent, 0.45))
