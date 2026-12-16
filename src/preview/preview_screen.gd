class_name PreviewScreen
extends Control
## One clipped player viewport of the preview.
##
## The world is still 640x360 logical; a screen shows a rectangular window of
## it (its view_rect) shifted by the player's camera offset. PreviewCanvas
## positions and sizes each screen, clip_contents keeps drawing inside it.

const DrawBuffer := preload("res://src/preview/draw_buffer.gd")

const FONT_SIZE := 16

var buffer
var project
## World-space rectangle this screen shows (logical pixels).
var view_rect := Rect2(0, 0, 640, 360)
## Per-player camera offset in world pixels.
var camera_offset := Vector2.ZERO
## Integer scale from logical pixels to screen pixels.
var render_scale := 1
var show_scanlines := true

var _mono: Font
var _tex_cache := {}


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true


func _draw() -> void:
	# Opaque backing so nothing from under the viewport bleeds through.
	draw_rect(Rect2(Vector2.ZERO, size), Color("#04060c"))
	var factor := float(render_scale)
	var origin := (-view_rect.position - camera_offset) * factor
	draw_set_transform(origin, 0.0, Vector2(factor, factor))
	draw_rect(view_rect, ThemeFactory.BG_DEEP)
	if buffer != null:
		for cmd in buffer.commands:
			_draw_command(cmd)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	if show_scanlines:
		_draw_scanlines(factor)


# --------------------------------------------------------------------------
# Command replay
# --------------------------------------------------------------------------

func _draw_command(cmd: Dictionary) -> void:
	match String(cmd.get("cmd", "")):
		"cls":
			var bg := _color(int(cmd.get("c", 0)))
			if bg.a <= 0.0:
				bg = ThemeFactory.BG_DEEP
			draw_rect(view_rect, bg)
		"rectfill":
			var rc := _color(int(cmd.get("c", 5)))
			if rc.a <= 0.0:
				return
			draw_rect(Rect2(float(cmd.get("x", 0)), float(cmd.get("y", 0)),
					float(cmd.get("w", 0)), float(cmd.get("h", 0))), rc)
		"circfill":
			var cc := _color(int(cmd.get("c", 5)))
			if cc.a <= 0.0:
				return
			draw_circle(Vector2(float(cmd.get("x", 0)), float(cmd.get("y", 0))),
					maxf(0.0, float(cmd.get("r", 0))), cc)
		"print":
			var tc := _color(int(cmd.get("c", 5)))
			if tc.a <= 0.0:
				return
			var font := _font()
			draw_string(font, Vector2(float(cmd.get("x", 0)),
					float(cmd.get("y", 0)) + font.get_ascent(FONT_SIZE)),
					String(cmd.get("text", "")), HORIZONTAL_ALIGNMENT_LEFT, -1,
					FONT_SIZE, tc)
		"spr":
			_draw_sprite(cmd.get("id", ""), float(cmd.get("x", 0)), float(cmd.get("y", 0)))


func _color(index: int) -> Color:
	if buffer != null:
		return buffer.palette_color(index)
	return DrawBuffer.default_color(index)


# --------------------------------------------------------------------------
# Sprites
# --------------------------------------------------------------------------

func _draw_sprite(id: Variant, x: float, y: float) -> void:
	if project == null:
		return
	var key := _resolve_sprite(id)
	if key == "":
		return
	var tex := _sprite_texture(key)
	if tex == null:
		return
	draw_texture(tex, Vector2(x, y))


func _resolve_sprite(id: Variant) -> String:
	if id is String or id is StringName:
		var name := String(id)
		return name if project.sprites.has(name) else ""
	var ids: Array = project.sprite_ids()
	if ids.is_empty():
		return ""
	return String(ids[posmod(_as_int(id), ids.size())])


func _sprite_texture(key: String) -> Texture2D:
	var entry: Dictionary = project.sprites.get(key, {})
	if entry.is_empty():
		return null
	var frames: Array = entry.get("frames", [])
	if frames.is_empty():
		return null
	var frame_index := _frame_index(entry)
	var cache_key := "%s#%d" % [key, frame_index]
	if _tex_cache.has(cache_key):
		return _tex_cache[cache_key] as Texture2D

	var frame: Dictionary = frames[frame_index]
	var pixels: PackedByteArray = frame.get("pixels", PackedByteArray())
	var w := int(entry.get("w", 8))
	var h := int(entry.get("h", 8))
	if w <= 0 or h <= 0 or pixels.size() < w * h:
		return null
	var palette: PackedColorArray = entry.get("palette", PackedColorArray())

	var img := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
	for py in h:
		for px in w:
			var pi := int(pixels[py * w + px])
			var col := Color(0, 0, 0, 0)
			if pi > 0:
				col = palette[pi] if pi < palette.size() else DrawBuffer.default_color(pi)
			img.set_pixel(px, py, col)
	var tex := ImageTexture.create_from_image(img)
	_tex_cache[cache_key] = tex
	return tex


func _frame_index(entry: Dictionary) -> int:
	var frames: Array = entry.get("frames", [])
	if frames.size() <= 1:
		return 0
	var total := 0
	for f in frames:
		total += maxi(1, int((f as Dictionary).get("duration_ms", 100)))
	if total <= 0:
		return 0
	var t := Time.get_ticks_msec() % total
	var acc := 0
	for i in frames.size():
		acc += maxi(1, int((frames[i] as Dictionary).get("duration_ms", 100)))
		if t < acc:
			return i
	return 0


# --------------------------------------------------------------------------
# Chrome
# --------------------------------------------------------------------------

func _draw_scanlines(factor: float) -> void:
	var line_color := Color(0, 0, 0, 0.055)
	var step := maxf(2.0, 3.0 * factor)
	var y := 0.0
	while y < size.y:
		draw_line(Vector2(0, y), Vector2(size.x, y), line_color, 1.0)
		y += step


func _font() -> Font:
	if _mono == null:
		_mono = ThemeFactory.mono_font()
		if _mono == null:
			_mono = ThemeDB.fallback_font
	return _mono


static func _as_int(value: Variant) -> int:
	if value is float or value is int:
		return int(value)
	if value is String and (value as String).is_valid_int():
		return int(value)
	return 0
