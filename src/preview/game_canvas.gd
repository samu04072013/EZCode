class_name PreviewCanvas
extends Control
## The game screen: a 640x360 logical viewport drawn with an integer scale
## (pixel-perfect at any size) from the display list filled by the Lua API.

const DrawBuffer := preload("res://src/preview/draw_buffer.gd")

const LOGICAL_SIZE := Vector2(640, 360)
const FONT_SIZE := 16

var buffer
var project
var placeholder_text := ""
var placeholder_hint := ""
var show_scanlines := true
## 0 = auto-fit integer scale, otherwise an explicit integer zoom (1,2,3,4,6).
var fixed_scale := 0

var _mono: Font
var _tex_cache := {}


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true


## Effective integer scale: the selected zoom, or the largest that fits.
func scale_factor() -> int:
	if fixed_scale > 0:
		return fixed_scale
	if size.x < 1.0 or size.y < 1.0:
		return 1
	return maxi(1, int(floor(minf(size.x / LOGICAL_SIZE.x, size.y / LOGICAL_SIZE.y))))


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("#04060c"))
	var factor := scale_factor()
	var origin := ((size - LOGICAL_SIZE * float(factor)) * 0.5).floor()
	draw_set_transform(origin, 0.0, Vector2(float(factor), float(factor)))

	draw_rect(Rect2(Vector2.ZERO, LOGICAL_SIZE), ThemeFactory.BG_DEEP)

	if buffer != null:
		for cmd in buffer.commands:
			_draw_command(cmd)

	if show_scanlines:
		_draw_scanlines()
	if placeholder_text != "" and (buffer == null or buffer.commands.is_empty()):
		_draw_placeholder()

	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# Neon frame around the scaled screen (drawn outside the game transform
	# so the border keeps a crisp physical width at every zoom).
	var screen := Rect2(origin, LOGICAL_SIZE * float(factor))
	draw_rect(screen.grow(2.0), Color(ThemeFactory.MINT, 0.20), false, 6.0)
	draw_rect(screen.grow(1.0), ThemeFactory.MINT, false, 2.0)


# --------------------------------------------------------------------------
# Command replay
# --------------------------------------------------------------------------

func _draw_command(cmd: Dictionary) -> void:
	match String(cmd.get("cmd", "")):
		"cls":
			var bg := _color(int(cmd.get("c", 0)))
			if bg.a <= 0.0:
				bg = ThemeFactory.BG_DEEP
			draw_rect(Rect2(Vector2.ZERO, LOGICAL_SIZE), bg)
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

func _draw_scanlines() -> void:
	var line_color := Color(0, 0, 0, 0.055)
	var y := 0.0
	while y < LOGICAL_SIZE.y:
		draw_line(Vector2(0, y), Vector2(LOGICAL_SIZE.x, y), line_color, 1.0)
		y += 3.0


func _draw_placeholder() -> void:
	for x in range(0, int(LOGICAL_SIZE.x) + 1, 40):
		draw_line(Vector2(x, 0), Vector2(x, LOGICAL_SIZE.y), Color(ThemeFactory.LINE, 0.30))
	for y in range(0, int(LOGICAL_SIZE.y) + 1, 40):
		draw_line(Vector2(0, y), Vector2(LOGICAL_SIZE.x, y), Color(ThemeFactory.LINE, 0.30))

	var font := _font()
	var center := LOGICAL_SIZE * 0.5

	var badge := center + Vector2(0, -70)
	draw_circle(badge, 28.0, Color(ThemeFactory.MINT, 0.10))
	draw_colored_polygon(PackedVector2Array([
		badge + Vector2(-7, -12), badge + Vector2(-7, 12), badge + Vector2(13, 0),
	]), ThemeFactory.MINT)

	var title_size := 22
	var tw := font.get_string_size(placeholder_text, HORIZONTAL_ALIGNMENT_LEFT, -1, title_size).x
	draw_string(font, Vector2((LOGICAL_SIZE.x - tw) * 0.5, center.y + 6.0),
			placeholder_text, HORIZONTAL_ALIGNMENT_LEFT, -1, title_size, ThemeFactory.AMBER)
	if placeholder_hint != "":
		var hint_size := 15
		var hw := font.get_string_size(placeholder_hint, HORIZONTAL_ALIGNMENT_LEFT, -1, hint_size).x
		draw_string(font, Vector2((LOGICAL_SIZE.x - hw) * 0.5, center.y + 34.0),
				placeholder_hint, HORIZONTAL_ALIGNMENT_LEFT, -1, hint_size, ThemeFactory.TEXT_DIM)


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
