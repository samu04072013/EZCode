class_name ProjectData
extends Resource
## Shared project document for every EZCode tool.
## Owned by core. Serialized by ProjectStore (src/io).

const FORMAT_VERSION := 1

## Default 16-color palette. Index 0 is transparent.
const DEFAULT_PALETTE: Array[Color] = [
	Color(0, 0, 0, 0),
	Color("#0d1020"), Color("#232a45"), Color("#47547a"), Color("#8b9bc4"),
	Color("#eef2ff"), Color("#20e3b2"), Color("#0fa383"), Color("#5ed4ff"),
	Color("#2a7fff"), Color("#a78bfa"), Color("#ff5d8f"), Color("#ff8f5d"),
	Color("#ffc857"), Color("#b6f05c"), Color("#ff5c5c"),
]

var project_name := "Untitled"
var format_version := FORMAT_VERSION
var settings := {
	"target_mode": "tv",
	"lua_sandbox": true,
	"autosave_seconds": 60,
	"ui_scale": 1.0,
}
## String path -> String source. Example: "main.lua".
var scripts := {}
## String id -> { "w", "h", "palette": PackedColorArray,
##   "frames": [ { "pixels": PackedByteArray, "duration_ms": int } ] }
var sprites := {}
## String id -> { "bpm", "steps", "channels": [ { "wave", "notes": [ {step,note,len,vol} ] } ] }
var sounds := {}
## String id -> { "nodes": [ {id,type,pos,props} ], "connections": [ {from,from_port,to,to_port} ] }
var graphs := {}
var entry_script := "main.lua"


# --------------------------------------------------------------------------
# Construction
# --------------------------------------------------------------------------

static func new_demo() -> ProjectData:
	var p := ProjectData.new()
	p.project_name = "Neon Pong"
	p.scripts["main.lua"] = DEMO_MAIN
	p.scripts["lib/util.lua"] = DEMO_UTIL
	p.sprites["ball"] = _demo_ball()
	p.sprites["paddle"] = _demo_paddle()
	p.sounds["blip"] = {
		"bpm": 140, "steps": 16,
		"channels": [{
			"wave": "square",
			"notes": [
				{"step": 0, "note": 72, "len": 2, "vol": 0.7},
				{"step": 4, "note": 76, "len": 2, "vol": 0.6},
				{"step": 8, "note": 79, "len": 4, "vol": 0.5},
			],
		}],
	}
	p.sounds["jump"] = {
		"bpm": 120, "steps": 16,
		"channels": [{
			"wave": "triangle",
			"notes": [
				{"step": 0, "note": 60, "len": 1, "vol": 0.8},
				{"step": 2, "note": 67, "len": 1, "vol": 0.7},
				{"step": 4, "note": 72, "len": 2, "vol": 0.6},
			],
		}],
	}
	p.graphs["on_start"] = {
		"nodes": [
			{"id": 1, "type": "event_start", "pos": Vector2(60, 90), "props": {}},
			{"id": 2, "type": "action_print", "pos": Vector2(330, 60), "props": {"message": "Hello from the graph!"}},
			{"id": 3, "type": "action_set_var", "pos": Vector2(330, 230), "props": {"name": "speed", "value": "120"}},
			{"id": 4, "type": "action_play_sound", "pos": Vector2(620, 145), "props": {"sound": "blip"}},
		],
		"connections": [
			{"from": 1, "from_port": 0, "to": 2, "to_port": 0},
			{"from": 1, "from_port": 0, "to": 3, "to_port": 0},
			{"from": 2, "from_port": 0, "to": 4, "to_port": 0},
		],
	}
	return p


static func _demo_ball() -> Dictionary:
	var rows := [
		"000bb000",
		"00bbbb00",
		"0bb55bb0",
		"bb5555bb",
		"bb5555bb",
		"0bb55bb0",
		"00bbbb00",
		"000bb000",
	]
	return _sprite_from_rows(rows, {"0": 0, "b": 11, "5": 5})


static func _demo_paddle() -> Dictionary:
	var rows := [
		"060060",
		"060060",
		"060060",
		"060060",
		"060060",
		"060060",
		"060060",
		"060060",
	]
	return _sprite_from_rows(rows, {"0": 0, "6": 6})


static func _sprite_from_rows(rows: Array, legend: Dictionary) -> Dictionary:
	var h := rows.size()
	var w: int = String(rows[0]).length()
	var pixels := PackedByteArray()
	pixels.resize(w * h)
	for y in h:
		var row: String = rows[y]
		for x in w:
			var ch := row.substr(x, 1)
			pixels[y * w + x] = int(legend.get(ch, 0))
	var palette := PackedColorArray(DEFAULT_PALETTE)
	return {
		"w": w, "h": h, "palette": palette,
		"frames": [{"pixels": pixels, "duration_ms": 100}],
	}


# --------------------------------------------------------------------------
# Queries
# --------------------------------------------------------------------------

func script_names() -> Array:
	var names: Array = scripts.keys()
	names.sort()
	return names

func sprite_ids() -> Array:
	var ids: Array = sprites.keys()
	ids.sort()
	return ids

func sound_ids() -> Array:
	var ids: Array = sounds.keys()
	ids.sort()
	return ids

func graph_ids() -> Array:
	var ids: Array = graphs.keys()
	ids.sort()
	return ids

func summary() -> String:
	return "%s - %d scripts, %d sprites, %d sounds, %d graphs" % [
		project_name, scripts.size(), sprites.size(), sounds.size(), graphs.size()]


# --------------------------------------------------------------------------
# Serialization helpers (ProjectStore turns these into files)
# --------------------------------------------------------------------------

func to_dict() -> Dictionary:
	return {
		"project_name": project_name,
		"format_version": FORMAT_VERSION,
		"settings": settings.duplicate(true),
		"entry_script": entry_script,
		"scripts": _encode(scripts),
		"sprites": _encode(sprites),
		"sounds": _encode(sounds),
		"graphs": _encode(graphs),
	}

func from_dict(d: Dictionary) -> Error:
	if not d.has("format_version"):
		return ERR_INVALID_DATA
	project_name = String(d.get("project_name", "Untitled"))
	format_version = int(d.get("format_version", 1))
	settings = _decode(d.get("settings", {})).duplicate(true)
	entry_script = String(d.get("entry_script", "main.lua"))
	scripts = _decode(d.get("scripts", {}))
	sprites = _decode(d.get("sprites", {}))
	sounds = _decode(d.get("sounds", {}))
	graphs = _decode(d.get("graphs", {}))
	return OK


static func _encode(v: Variant) -> Variant:
	match typeof(v):
		TYPE_PACKED_BYTE_ARRAY:
			return {"__type": "bytes", "data": Marshalls.raw_to_base64(v)}
		TYPE_VECTOR2:
			return {"__type": "vec2", "x": v.x, "y": v.y}
		TYPE_VECTOR2I:
			return {"__type": "vec2i", "x": v.x, "y": v.y}
		TYPE_COLOR:
			return {"__type": "color", "rgba": [v.r, v.g, v.b, v.a]}
		TYPE_ARRAY:
			var arr: Array = []
			for item in v:
				arr.append(_encode(item))
			return arr
		TYPE_DICTIONARY:
			var out := {}
			for k in v:
				out[str(k)] = _encode(v[k])
			return out
		TYPE_PACKED_COLOR_ARRAY:
			var cols: Array = []
			for c in v:
				cols.append(_encode(c))
			return {"__type": "colors", "data": cols}
		_:
			return v


static func _decode(v: Variant) -> Variant:
	if v is Dictionary:
		match String(v.get("__type", "")):
			"bytes":
				return Marshalls.base64_to_raw(String(v.get("data", "")))
			"vec2":
				return Vector2(float(v.get("x", 0)), float(v.get("y", 0)))
			"vec2i":
				return Vector2i(int(v.get("x", 0)), int(v.get("y", 0)))
			"color":
				var c: Array = v.get("rgba", [0, 0, 0, 1])
				return Color(c[0], c[1], c[2], c[3] if c.size() > 3 else 1.0)
			"colors":
				var out := PackedColorArray()
				for item in v.get("data", []):
					out.append(_decode(item))
				return out
			_:
				var d := {}
				for k in v:
					d[k] = _decode(v[k])
				return d
	if v is Array:
		var arr: Array = []
		for item in v:
			arr.append(_decode(item))
		return arr
	return v


# --------------------------------------------------------------------------
# Demo content
# --------------------------------------------------------------------------

const DEMO_MAIN := """-- Neon Pong
-- Left stick / arrows: move. A: serve.

local ball = { x = 520, y = 180, vx = -170, vy = 95, r = 7 }
local paddle = { x = 64, y = 280, w = 10, h = 88, speed = 320 }
local score = 0

function start()
  print("NEON PONG")
  print("Move with the stick. Score to win.")
end

function update(dt)
  local ax, ay = btn("left")
  paddle.y = clamp(paddle.y + ay * paddle.speed * dt, 0, 360 - paddle.h)
  ball.x = ball.x + ball.vx * dt
  ball.y = ball.y + ball.vy * dt
  if ball.y < ball.r or ball.y > 360 - ball.r then
    ball.vy = -ball.vy
  end
  if ball.x < paddle.x + paddle.w and ball.y > paddle.y
     and ball.y < paddle.y + paddle.h then
    ball.vx = math.abs(ball.vx)
    ball.vy = ball.vy + (ball.y - (paddle.y + paddle.h / 2)) * 2
    score = score + 1
    sfx("blip")
  end
  if ball.x < 0 then
    ball.x, ball.y = 520, 180
    ball.vx, ball.vy = -170, 95
  end
end

function draw()
  cls(1)
  rectfill(paddle.x, paddle.y, paddle.w, paddle.h, 6)
  circfill(ball.x, ball.y, ball.r, 11)
  print("SCORE " .. score, 540, 16, 5)
end
"""

const DEMO_UTIL := """-- Small helpers shared by every script.
function clamp(v, lo, hi)
  if v < lo then return lo end
  if v > hi then return hi end
  return v
end
"""
