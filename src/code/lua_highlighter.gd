class_name LuaHighlighter
extends SyntaxHighlighter
## Lua syntax highlighting for EZCode's code editor (P2).
##
## The lexer is a pure static function pair so it can be unit-tested
## headless without a TextEdit attached; the SyntaxHighlighter subclass
## only maps the tokens onto the TextEdit that owns it.
##
## Token types: keyword, builtin, api, function, string, number, comment,
## constant, operator, ident, punct. Uncoloured types fall back to the
## editor text colour.

const KEYWORDS := {
	"and": true, "break": true, "do": true, "else": true, "elseif": true,
	"end": true, "false": true, "for": true, "function": true, "goto": true,
	"if": true, "in": true, "local": true, "nil": true, "not": true, "or": true,
	"repeat": true, "return": true, "then": true, "true": true, "until": true,
	"while": true,
}

## EZCode game API exposed to Lua (see docs/CONTRACTS.md). Distinct colour.
const GAME_API := {
	"print": true, "cls": true, "rectfill": true, "circfill": true,
	"sprite": true, "spr": true, "sfx": true, "btn": true, "key": true,
	"time": true,
}

const BUILTINS := {
	"_G": true, "_ENV": true, "_VERSION": true,
	"assert": true, "collectgarbage": true, "dofile": true, "error": true,
	"getmetatable": true, "ipairs": true, "load": true, "loadfile": true,
	"next": true, "pairs": true, "pcall": true, "rawequal": true,
	"rawget": true, "rawlen": true, "rawset": true, "require": true,
	"select": true, "setmetatable": true, "tonumber": true, "tostring": true,
	"type": true, "xpcall": true,
	"coroutine": true, "debug": true, "io": true, "math": true, "os": true,
	"string": true, "table": true, "utf8": true,
}

const CONSTANTS := {
	"self": true,
}

## Readable, restrained palette: violet keywords, cyan library names,
## amber game API, mint definitions, lime strings, coral numbers,
## muted blue-grey comments. No rainbow noise.
const COLORS := {
	"keyword": Color("#c7a6ff"),
	"builtin": Color("#5ed4ff"),
	"api": Color("#ffc857"),
	"function": Color("#20e3b2"),
	"string": Color("#b6f05c"),
	"number": Color("#ff8f5d"),
	"comment": Color("#6c7793"),
	"constant": Color("#ff5d8f"),
	"operator": Color("#8b9bc4"),
}

const DEFAULT_COLOR := Color("#e9edf8")

const OPERATOR_CHARS := "+-*/%^#=<>~&|"

var _line_tokens: Array = []
var _line_states: Array = []


# --------------------------------------------------------------------------
# SyntaxHighlighter integration
# --------------------------------------------------------------------------

func _clear_highlighting_cache() -> void:
	_line_tokens.clear()
	_line_states.clear()


func _get_line_syntax_highlighting(line: int) -> Dictionary:
	var te := get_text_edit()
	if te == null or line < 0 or line >= te.get_line_count():
		return {}
	_ensure_line(te, line)
	var out := {}
	var text := te.get_line(line)
	# Fill the default first so punctuation never inherits a neighbour's colour.
	for col in text.length():
		out[col] = {"color": DEFAULT_COLOR}
	if line < _line_tokens.size():
		for t in _line_tokens[line]:
			var kind := String(t["type"])
			if not COLORS.has(kind):
				continue
			var style := {"color": COLORS[kind]}
			if kind == "comment":
				style["italic"] = true
			var start := int(t["start"])
			var stop := mini(start + int(t["length"]), text.length())
			for col in range(start, stop):
				out[col] = style
	return out


func _ensure_line(te: TextEdit, line: int) -> void:
	while _line_tokens.size() <= line:
		var idx := _line_tokens.size()
		var st: Dictionary = _line_states[idx] if idx < _line_states.size() else {}
		var res := classify_line(te.get_line(idx), st)
		_line_tokens.append(res["tokens"])
		if _line_states.size() <= idx + 1:
			_line_states.append(res["state"])


# --------------------------------------------------------------------------
# Pure lexer (unit-tested)
# --------------------------------------------------------------------------

## Classify one line. `state` carries multi-line long strings/comments.
## Returns { tokens: [{start, length, type}], state: {...next line...} }.
static func classify_line(line: String, state: Dictionary = {}) -> Dictionary:
	var tokens: Array = []
	var long_level := int(state.get("long_level", -1))
	var long_kind := String(state.get("long_kind", ""))
	var n := line.length()
	var i := 0

	# Continuation of a long comment/string from a previous line.
	if long_level >= 0:
		var close := _find_long_close(line, 0, long_level)
		if close >= 0:
			tokens.append(_tok(0, close, long_kind))
			i = close
			long_level = -1
			long_kind = ""
		else:
			tokens.append(_tok(0, n, long_kind))
			return {"tokens": tokens, "state": {"long_level": long_level, "long_kind": long_kind}}

	var prev_word := ""
	while i < n:
		var c := line[i]
		if c == "-" and i + 1 < n and line[i + 1] == "-":
			var lvl := _long_open_level(line, i + 2)
			if lvl >= 0:
				var content := i + 2 + lvl + 2
				var close2 := _find_long_close(line, content, lvl)
				if close2 >= 0:
					tokens.append(_tok(i, close2 - i, "comment"))
					i = close2
					continue
				tokens.append(_tok(i, n - i, "comment"))
				return {"tokens": tokens, "state": {"long_level": lvl, "long_kind": "comment"}}
			tokens.append(_tok(i, n - i, "comment"))
			break
		elif c == "[":
			var lvl2 := _long_open_level(line, i)
			if lvl2 >= 0:
				var content2 := i + lvl2 + 2
				var close3 := _find_long_close(line, content2, lvl2)
				if close3 >= 0:
					tokens.append(_tok(i, close3 - i, "string"))
					i = close3
					continue
				tokens.append(_tok(i, n - i, "string"))
				return {"tokens": tokens, "state": {"long_level": lvl2, "long_kind": "string"}}
			tokens.append(_tok(i, 1, "punct"))
			i += 1
		elif c == '"' or c == "'":
			var j := i + 1
			while j < n:
				if line[j] == "\\":
					j += 2
					continue
				if line[j] == c:
					j += 1
					break
				j += 1
			j = mini(j, n)
			tokens.append(_tok(i, j - i, "string"))
			i = j
		elif _is_digit(c) or (c == "." and i + 1 < n and _is_digit(line[i + 1])):
			var j2 := i + 1
			var hex := c == "0" and i + 1 < n and (line[i + 1] == "x" or line[i + 1] == "X")
			var seen_dot := c == "."
			var seen_exp := false
			while j2 < n:
				var d := line[j2]
				if _is_digit(d) or d == "_":
					j2 += 1
				elif hex and j2 == i + 1 and (d == "x" or d == "X"):
					j2 += 1
				elif hex and _is_hex_letter(d):
					j2 += 1
				elif d == "." and not seen_dot and not seen_exp:
					seen_dot = true
					j2 += 1
				elif (d == "e" or d == "E") and not hex and not seen_exp:
					seen_exp = true
					j2 += 1
					if j2 < n and (line[j2] == "+" or line[j2] == "-"):
						j2 += 1
				else:
					break
			tokens.append(_tok(i, j2 - i, "number"))
			i = j2
		elif _is_ident_start(c):
			var j3 := i + 1
			while j3 < n and _is_ident(line[j3]):
				j3 += 1
			var word := line.substr(i, j3 - i)
			var ttype := "ident"
			if GAME_API.has(word):
				ttype = "api"
			elif KEYWORDS.has(word):
				ttype = "keyword"
			elif CONSTANTS.has(word):
				ttype = "constant"
			elif BUILTINS.has(word):
				ttype = "builtin"
			elif prev_word == "function":
				ttype = "function"
			tokens.append(_tok(i, j3 - i, ttype))
			prev_word = word
			i = j3
		else:
			var two := line.substr(i, 2)
			if two in ["==", "~=", "<=", ">=", "..", "//", "::"]:
				tokens.append(_tok(i, 2, "operator"))
				i += 2
			else:
				tokens.append(_tok(i, 1, "operator" if OPERATOR_CHARS.contains(c) else "punct"))
				i += 1
	return {"tokens": tokens, "state": {"long_level": -1, "long_kind": ""}}


## All tokens of `text`, flattened, with absolute character offsets.
static func tokenize(text: String) -> Array:
	var out: Array = []
	var state := {}
	var offset := 0
	var lines := text.split("\n")
	for line in lines:
		var res := classify_line(line, state)
		for t in res["tokens"]:
			var tt: Dictionary = t.duplicate()
			tt["start"] = int(tt["start"]) + offset
			out.append(tt)
		state = res["state"]
		offset += line.length() + 1
	return out


## First token type at character `index` in `text` (or "").
static func type_at(text: String, index: int) -> String:
	for t in tokenize(text):
		if index >= int(t["start"]) and index < int(t["start"]) + int(t["length"]):
			return String(t["type"])
	return ""


static func _tok(start: int, length: int, type: String) -> Dictionary:
	return {"start": start, "length": length, "type": type}


static func _long_open_level(line: String, from: int) -> int:
	if from >= line.length() or line[from] != "[":
		return -1
	var j := from + 1
	while j < line.length() and line[j] == "=":
		j += 1
	if j < line.length() and line[j] == "[":
		return j - from - 1
	return -1


static func _find_long_close(line: String, from: int, level: int) -> int:
	var close := "]" + "=".repeat(level) + "]"
	var idx := line.find(close, from)
	return idx + close.length() if idx >= 0 else -1


static func _is_digit(c: String) -> bool:
	return c >= "0" and c <= "9"


static func _is_hex_letter(c: String) -> bool:
	var l := c.to_lower()
	return (l >= "a" and l <= "f")


static func _is_ident_start(c: String) -> bool:
	return c == "_" or (c >= "a" and c <= "z") or (c >= "A" and c <= "Z")


static func _is_ident(c: String) -> bool:
	return _is_ident_start(c) or _is_digit(c)
