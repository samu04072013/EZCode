class_name SpriteModel
extends RefCounted
## Pixel-art document model for the sprite editor.
##
## Pure data + operations: no scene tree, no rendering, so it runs under the
## headless test runner. The editor view owns one of these per open sprite and
## writes to_dict() back into App.project.sprites.
##
## Schema (shared contract): { w, h, palette: PackedColorArray,
##   frames: [ { pixels: PackedByteArray, duration_ms } ] }

const MAX_UNDO := 64
const MIN_DURATION_MS := 16
const MAX_DURATION_MS := 2000
const DEFAULT_DURATION_MS := 100
const MAX_DIM := 128

var width := 16
var height := 16
var palette := PackedColorArray()
## Array of { "pixels": PackedByteArray, "duration_ms": int }.
var frames: Array = []
var current_frame := 0

var _undo: Array = []
var _redo: Array = []
var _stroke_depth := 0
var _stroke_pushed := false


func _init(w := 16, h := 16, pal := PackedColorArray()) -> void:
	new_sprite(w, h, pal)


# --------------------------------------------------------------------------
# Lifecycle
# --------------------------------------------------------------------------

static func default_palette() -> PackedColorArray:
	return PackedColorArray(ProjectData.DEFAULT_PALETTE)


static func make_frame(w: int, h: int, duration_ms := DEFAULT_DURATION_MS) -> Dictionary:
	var px := PackedByteArray()
	px.resize(w * h)
	return {"pixels": px, "duration_ms": clampi(duration_ms, MIN_DURATION_MS, MAX_DURATION_MS)}


func new_sprite(w := 16, h := 16, pal := PackedColorArray()) -> void:
	width = clampi(w, 1, MAX_DIM)
	height = clampi(h, 1, MAX_DIM)
	palette = pal.duplicate() if not pal.is_empty() else default_palette()
	frames = [make_frame(width, height)]
	current_frame = 0
	clear_history()


func clear_history() -> void:
	_undo.clear()
	_redo.clear()
	_stroke_depth = 0
	_stroke_pushed = false


# --------------------------------------------------------------------------
# Loading / saving the shared project schema
# --------------------------------------------------------------------------

func load_sprite(d: Dictionary) -> Error:
	if not d.has("w") or not d.has("h"):
		return ERR_INVALID_DATA
	var w := int(d.get("w", 0))
	var h := int(d.get("h", 0))
	if w <= 0 or h <= 0 or w > MAX_DIM or h > MAX_DIM:
		return ERR_INVALID_DATA
	width = w
	height = h
	palette = _as_color_array(d.get("palette", null))
	if palette.is_empty():
		palette = default_palette()

	frames.clear()
	var raw_frames: Variant = d.get("frames", [])
	if raw_frames is Array:
		for f in raw_frames:
			if not f is Dictionary:
				continue
			var px := _as_bytes(f.get("pixels", null))
			if px.size() != width * height:
				px.resize(width * height)
			var dur := clampi(int(f.get("duration_ms", DEFAULT_DURATION_MS)),
					MIN_DURATION_MS, MAX_DURATION_MS)
			frames.append({"pixels": px, "duration_ms": dur})
	if frames.is_empty():
		frames.append(make_frame(width, height))
	_normalize_frame_pixels()
	current_frame = 0
	clear_history()
	return OK


func to_dict() -> Dictionary:
	var out_frames: Array = []
	for f in frames:
		out_frames.append({
			"pixels": (f["pixels"] as PackedByteArray).duplicate(),
			"duration_ms": int(f["duration_ms"]),
		})
	return {
		"w": width,
		"h": height,
		"palette": palette.duplicate(),
		"frames": out_frames,
	}


static func _as_color_array(v: Variant) -> PackedColorArray:
	var out := PackedColorArray()
	if v is PackedColorArray:
		out = (v as PackedColorArray).duplicate()
	elif v is Array:
		for c in v:
			if c is Color:
				out.append(c)
	return out


static func _as_bytes(v: Variant) -> PackedByteArray:
	if v is PackedByteArray:
		return (v as PackedByteArray).duplicate()
	if v is Array:
		var out := PackedByteArray()
		for b in v:
			out.append(int(b) & 0xff)
		return out
	return PackedByteArray()


func _normalize_frame_pixels() -> void:
	# Keep colour indices inside the palette so renderers can index safely.
	var limit := maxi(1, palette.size()) - 1
	for f in frames:
		var px: PackedByteArray = f["pixels"]
		var dirty := false
		for i in px.size():
			if int(px[i]) > limit:
				px[i] = 0
				dirty = true
		if dirty:
			f["pixels"] = px


# --------------------------------------------------------------------------
# Queries
# --------------------------------------------------------------------------

func in_bounds(x: int, y: int) -> bool:
	return x >= 0 and y >= 0 and x < width and y < height


func frame_index(frame := -1) -> int:
	if frames.is_empty():
		return -1
	if frame < 0:
		return clampi(current_frame, 0, frames.size() - 1)
	return clampi(frame, 0, frames.size() - 1)


func frame_count() -> int:
	return frames.size()


func pixels(frame := -1) -> PackedByteArray:
	var i := frame_index(frame)
	return frames[i]["pixels"] if i >= 0 else PackedByteArray()


func get_pixel(x: int, y: int, frame := -1) -> int:
	if frames.is_empty() or not in_bounds(x, y):
		return -1
	return int(pixels(frame)[y * width + x])


func color_index(y: int, x: int, frame := -1) -> int:
	return get_pixel(x, y, frame)


func frame_duration(frame := -1) -> int:
	var i := frame_index(frame)
	return int(frames[i]["duration_ms"]) if i >= 0 else DEFAULT_DURATION_MS


func total_duration_ms() -> int:
	var total := 0
	for f in frames:
		total += int(f["duration_ms"])
	return maxi(total, DEFAULT_DURATION_MS)


func is_blank() -> bool:
	for f in frames:
		for b in (f["pixels"] as PackedByteArray):
			if b != 0:
				return false
	return true


# --------------------------------------------------------------------------
# Undo / redo
# --------------------------------------------------------------------------

func can_undo() -> bool:
	return not _undo.is_empty()


func can_redo() -> bool:
	return not _redo.is_empty()


func undo_count() -> int:
	return _undo.size()


func redo_count() -> int:
	return _redo.size()


## Group a drag (pencil stroke) into one undo step. Every call must be
## matched by end_stroke().
func begin_stroke() -> void:
	_stroke_depth += 1
	if _stroke_depth == 1:
		_stroke_pushed = false


func end_stroke() -> void:
	if _stroke_depth == 0:
		return
	_stroke_depth -= 1
	if _stroke_depth == 0:
		_stroke_pushed = false


func undo() -> bool:
	if _undo.is_empty():
		return false
	_redo.append(_snapshot())
	_restore(_undo.pop_back())
	return true


func redo() -> bool:
	if _redo.is_empty():
		return false
	_undo.append(_snapshot())
	_restore(_redo.pop_back())
	return true


func _record() -> void:
	if _stroke_depth > 0:
		if _stroke_pushed:
			return
		_stroke_pushed = true
	_push_snapshot()


func _push_snapshot() -> void:
	_undo.append(_snapshot())
	if _undo.size() > MAX_UNDO:
		_undo.pop_front()
	_redo.clear()


func _snapshot() -> Dictionary:
	var fs: Array = []
	for f in frames:
		fs.append({
			"pixels": (f["pixels"] as PackedByteArray).duplicate(),
			"duration_ms": int(f["duration_ms"]),
		})
	return {"frames": fs, "current_frame": current_frame}


func _restore(s: Dictionary) -> void:
	frames.clear()
	for f in s["frames"]:
		frames.append({
			"pixels": (f["pixels"] as PackedByteArray).duplicate(),
			"duration_ms": int(f["duration_ms"]),
		})
	current_frame = clampi(int(s["current_frame"]), 0, frames.size() - 1)


# --------------------------------------------------------------------------
# Pixel operations
# --------------------------------------------------------------------------

func _clamp_color(color: int) -> int:
	return clampi(color, 0, maxi(0, palette.size() - 1))


func paint(x: int, y: int, color: int, frame := -1) -> bool:
	if frames.is_empty() or not in_bounds(x, y):
		return false
	color = _clamp_color(color)
	var fi := frame_index(frame)
	var px: PackedByteArray = frames[fi]["pixels"]
	var at := y * width + x
	if int(px[at]) == color:
		return false
	_record()
	px[at] = color
	frames[fi]["pixels"] = px
	return true


## Flood fill (4-connected). Returns the number of pixels changed.
func fill(x: int, y: int, color: int, frame := -1) -> int:
	if frames.is_empty() or not in_bounds(x, y):
		return 0
	color = _clamp_color(color)
	var fi := frame_index(frame)
	var px: PackedByteArray = frames[fi]["pixels"]
	var target := int(px[y * width + x])
	if target == color:
		return 0
	_record()
	var changed := 0
	var stack: Array[Vector2i] = [Vector2i(x, y)]
	while not stack.is_empty():
		var p: Vector2i = stack.pop_back()
		if p.x < 0 or p.y < 0 or p.x >= width or p.y >= height:
			continue
		var at := p.y * width + p.x
		if int(px[at]) != target:
			continue
		px[at] = color
		changed += 1
		stack.append(Vector2i(p.x + 1, p.y))
		stack.append(Vector2i(p.x - 1, p.y))
		stack.append(Vector2i(p.x, p.y + 1))
		stack.append(Vector2i(p.x, p.y - 1))
	frames[fi]["pixels"] = px
	return changed


static func line_points(x0: int, y0: int, x1: int, y1: int) -> Array[Vector2i]:
	var pts: Array[Vector2i] = []
	var dx := absi(x1 - x0)
	var dy := -absi(y1 - y0)
	var sx := 1 if x0 < x1 else -1
	var sy := 1 if y0 < y1 else -1
	var err := dx + dy
	var x := x0
	var y := y0
	while true:
		pts.append(Vector2i(x, y))
		if x == x1 and y == y1:
			break
		var e2 := err * 2
		if e2 >= dy:
			err += dy
			x += sx
		if e2 <= dx:
			err += dx
			y += sy
	return pts


static func rect_points(x0: int, y0: int, x1: int, y1: int, filled := false) -> Array[Vector2i]:
	var pts: Array[Vector2i] = []
	var lo_x := mini(x0, x1)
	var hi_x := maxi(x0, x1)
	var lo_y := mini(y0, y1)
	var hi_y := maxi(y0, y1)
	if filled:
		for y in range(lo_y, hi_y + 1):
			for x in range(lo_x, hi_x + 1):
				pts.append(Vector2i(x, y))
	else:
		for x in range(lo_x, hi_x + 1):
			pts.append(Vector2i(x, lo_y))
			if hi_y != lo_y:
				pts.append(Vector2i(x, hi_y))
		for y in range(lo_y + 1, hi_y):
			pts.append(Vector2i(lo_x, y))
			if hi_x != lo_x:
				pts.append(Vector2i(hi_x, y))
	return pts


func _draw_points(points: Array[Vector2i], color: int, frame := -1) -> int:
	if frames.is_empty():
		return 0
	color = _clamp_color(color)
	var fi := frame_index(frame)
	var px: PackedByteArray = frames[fi]["pixels"]
	var targets: Array[Vector2i] = []
	var seen := {}
	for p in points:
		if not in_bounds(p.x, p.y) or seen.has(p):
			continue
		seen[p] = true
		if int(px[p.y * width + p.x]) != color:
			targets.append(p)
	if targets.is_empty():
		return 0
	_record()
	for p in targets:
		px[p.y * width + p.x] = color
	frames[fi]["pixels"] = px
	return targets.size()


func line(x0: int, y0: int, x1: int, y1: int, color: int, frame := -1) -> int:
	return _draw_points(line_points(x0, y0, x1, y1), color, frame)


func rect(x0: int, y0: int, x1: int, y1: int, color: int, filled := false, frame := -1) -> int:
	return _draw_points(rect_points(x0, y0, x1, y1, filled), color, frame)


func pick(x: int, y: int, frame := -1) -> int:
	return get_pixel(x, y, frame)


func clear_frame(frame := -1) -> bool:
	var fi := frame_index(frame)
	if fi < 0:
		return false
	var px: PackedByteArray = frames[fi]["pixels"]
	var any := false
	for b in px:
		if b != 0:
			any = true
			break
	if not any:
		return false
	_record()
	var blank := PackedByteArray()
	blank.resize(width * height)
	frames[fi]["pixels"] = blank
	return true


## Change the canvas size, keeping the top-left pixels (each frame).
func resize(new_w: int, new_h: int) -> void:
	new_w = clampi(new_w, 1, MAX_DIM)
	new_h = clampi(new_h, 1, MAX_DIM)
	if new_w == width and new_h == height:
		return
	_record()
	var copy_w := mini(new_w, width)
	var copy_h := mini(new_h, height)
	for f in frames:
		var old: PackedByteArray = f["pixels"]
		var np := PackedByteArray()
		np.resize(new_w * new_h)
		for y in copy_h:
			for x in copy_w:
				np[y * new_w + x] = old[y * width + x]
		f["pixels"] = np
	width = new_w
	height = new_h


# --------------------------------------------------------------------------
# Frame operations
# --------------------------------------------------------------------------

func set_current_frame(index: int) -> void:
	if frames.is_empty():
		return
	current_frame = clampi(index, 0, frames.size() - 1)


func add_frame() -> int:
	if frames.is_empty():
		frames.append(make_frame(width, height))
		current_frame = 0
		return 0
	_record()
	var at := current_frame + 1
	frames.insert(at, make_frame(width, height))
	current_frame = at
	return at


func duplicate_frame() -> int:
	if frames.is_empty():
		return -1
	_record()
	var src: Dictionary = frames[current_frame]
	var at := current_frame + 1
	frames.insert(at, {
		"pixels": (src["pixels"] as PackedByteArray).duplicate(),
		"duration_ms": int(src["duration_ms"]),
	})
	current_frame = at
	return at


func delete_frame() -> bool:
	if frames.size() <= 1:
		return false
	_record()
	frames.remove_at(current_frame)
	current_frame = clampi(current_frame, 0, frames.size() - 1)
	return true


func move_frame(from_index: int, to_index: int) -> bool:
	if frames.size() < 2:
		return false
	from_index = clampi(from_index, 0, frames.size() - 1)
	to_index = clampi(to_index, 0, frames.size() - 1)
	if from_index == to_index:
		return false
	_record()
	var f: Dictionary = frames.pop_at(from_index)
	frames.insert(to_index, f)
	current_frame = to_index
	return true


func set_frame_duration(ms: int, frame := -1) -> void:
	var fi := frame_index(frame)
	if fi < 0:
		return
	var v := clampi(ms, MIN_DURATION_MS, MAX_DURATION_MS)
	if int(frames[fi]["duration_ms"]) == v:
		return
	_record()
	frames[fi]["duration_ms"] = v
