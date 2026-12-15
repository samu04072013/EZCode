class_name PreviewDrawBuffer
extends RefCounted
## Display list for the preview game viewport.
##
## The Lua game API never touches the scene tree: every draw call lands here
## as a small command dictionary and PreviewCanvas replays the list in
## _draw(). Keeping it as plain data makes the drawing API testable headless.

## Hard cap so a runaway game loop cannot eat memory.
const MAX_COMMANDS := 8192

var commands: Array[Dictionary] = []
## Palette override. Empty means the shared ProjectData.DEFAULT_PALETTE.
var palette: Array[Color] = []
var dropped := 0


func _init(pal: Array[Color] = []) -> void:
	if pal.is_empty():
		for c in ProjectData.DEFAULT_PALETTE:
			palette.append(c)
	else:
		palette = pal.duplicate()


# --------------------------------------------------------------------------
# Palette
# --------------------------------------------------------------------------

## Map a game palette index onto a color. Out-of-range indices wrap the way
## PICO-8 does (16 -> 0, -1 -> 15). Index 0 is transparent.
static func default_color(index: int) -> Color:
	return ProjectData.DEFAULT_PALETTE[posmod(index, ProjectData.DEFAULT_PALETTE.size())]


func palette_color(index: int) -> Color:
	if palette.is_empty():
		return default_color(index)
	return palette[posmod(index, palette.size())]


# --------------------------------------------------------------------------
# Commands
# --------------------------------------------------------------------------

## Clear the screen. Like a framebuffer, the previous frame's commands are
## discarded here so a game that never calls cls keeps accumulating (capped).
func cls(c: int = 0) -> void:
	commands.clear()
	dropped = 0
	_push("cls", {"c": c})


func rectfill(x: Variant, y: Variant, w: Variant, h: Variant, c: int = 5) -> void:
	var rx := float(x)
	var ry := float(y)
	var rw := float(w)
	var rh := float(h)
	if rw < 0.0:
		rx += rw
		rw = -rw
	if rh < 0.0:
		ry += rh
		rh = -rh
	_push("rectfill", {"x": rx, "y": ry, "w": rw, "h": rh, "c": c})


func circfill(x: Variant, y: Variant, r: Variant, c: int = 5) -> void:
	_push("circfill", {"x": float(x), "y": float(y), "r": maxf(0.0, float(r)), "c": c})


func print_text(text: String, x: Variant = 0.0, y: Variant = 0.0, c: int = 5) -> void:
	_push("print", {"text": text, "x": float(x), "y": float(y), "c": c})


func spr(id: Variant, x: Variant, y: Variant) -> void:
	_push("spr", {"id": id, "x": float(x), "y": float(y)})


func clear() -> void:
	commands.clear()
	dropped = 0


func count(cmd: String) -> int:
	var n := 0
	for c in commands:
		if String(c.get("cmd", "")) == cmd:
			n += 1
	return n


func last() -> Dictionary:
	return commands.back() if not commands.is_empty() else {}


func _push(cmd: String, args: Dictionary) -> void:
	if commands.size() >= MAX_COMMANDS:
		dropped += 1
		return
	var entry := {"cmd": cmd}
	entry.merge(args)
	commands.append(entry)
