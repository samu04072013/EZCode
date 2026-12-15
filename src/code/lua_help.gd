class_name LuaHelp
extends RefCounted
## Compact inline help for Lua keywords and the EZCode game API (P2).
## Each entry is { sig: call signature, line: one-line description }.

const ENTRIES := {
	# --- EZCode game API (docs/CONTRACTS.md) ------------------------------
	"print": {"sig": "print(msg, x?, y?, color?)", "line": "Draw text at the console position or at x, y."},
	"cls": {"sig": "cls(color?)", "line": "Clear the screen to a palette colour."},
	"rectfill": {"sig": "rectfill(x, y, w, h, color)", "line": "Fill a rectangle with a palette colour."},
	"circfill": {"sig": "circfill(x, y, r, color)", "line": "Fill a circle with a palette colour."},
	"sprite": {"sig": "sprite(id, x, y, flip?)", "line": "Draw a project sprite at x, y."},
	"spr": {"sig": "spr(id, x, y, flip?)", "line": "Short form of sprite()."},
	"sfx": {"sig": "sfx(name)", "line": "Play a project sound effect once."},
	"btn": {"sig": "btn(dir?) -> x, y", "line": "Read the d-pad/stick, or one button."},
	"key": {"sig": "key(code) -> bool", "line": "True while a keyboard key is held."},
	"time": {"sig": "time() -> seconds", "line": "Seconds since the game started."},
	# --- Lua basics --------------------------------------------------------
	"function": {"sig": "function name(args) ... end", "line": "Declare a function."},
	"local": {"sig": "local name = value", "line": "Declare a local variable."},
	"if": {"sig": "if cond then ... elseif ... else ... end", "line": "Branch on a condition."},
	"for": {"sig": "for i = a, b[, step] do ... end", "line": "Numeric or generic loop."},
	"while": {"sig": "while cond do ... end", "line": "Loop while a condition holds."},
	"repeat": {"sig": "repeat ... until cond", "line": "Loop until a condition holds."},
	"return": {"sig": "return value", "line": "Leave a function, optionally with a value."},
	"nil": {"sig": "nil", "line": "The absence of a value."},
	"true": {"sig": "true", "line": "Boolean true."},
	"false": {"sig": "false", "line": "Boolean false."},
	"pairs": {"sig": "pairs(t) -> k, v", "line": "Iterate all key/value pairs of a table."},
	"ipairs": {"sig": "ipairs(t) -> i, v", "line": "Iterate the array part of a table."},
	"type": {"sig": "type(v) -> string", "line": "Name of a value's type."},
	"tostring": {"sig": "tostring(v) -> string", "line": "Convert a value to text."},
	"tonumber": {"sig": "tonumber(v, base?) -> number", "line": "Convert text to a number."},
	"require": {"sig": "require(name) -> module", "line": "Load a module from the project."},
	"error": {"sig": "error(msg)", "line": "Raise a Lua error."},
	"assert": {"sig": "assert(cond, msg?)", "line": "Error unless a condition is true."},
	"pcall": {"sig": "pcall(fn, ...) -> ok, result", "line": "Call a function, trapping errors."},
	"select": {"sig": "select(n, ...)", "line": "Pick arguments after the nth."},
	"next": {"sig": "next(t, k?) -> k, v", "line": "Step through a table."},
	"setmetatable": {"sig": "setmetatable(t, mt)", "line": "Attach a metatable to a table."},
	"math": {"sig": "math.abs(x), math.floor(x), math.random()", "line": "Lua's math library."},
	"math.abs": {"sig": "math.abs(x) -> number", "line": "Absolute value."},
	"math.floor": {"sig": "math.floor(x) -> number", "line": "Round down to an integer."},
	"math.ceil": {"sig": "math.ceil(x) -> number", "line": "Round up to an integer."},
	"math.max": {"sig": "math.max(a, b, ...) -> number", "line": "Largest argument."},
	"math.min": {"sig": "math.min(a, b, ...) -> number", "line": "Smallest argument."},
	"math.random": {"sig": "math.random([m [, n]]) -> number", "line": "Random number."},
	"math.sqrt": {"sig": "math.sqrt(x) -> number", "line": "Square root."},
	"math.sin": {"sig": "math.sin(rad) -> number", "line": "Sine of an angle in radians."},
	"math.cos": {"sig": "math.cos(rad) -> number", "line": "Cosine of an angle in radians."},
	"math.pi": {"sig": "math.pi", "line": "Pi (3.14159...)."},
	"string": {"sig": "string.format(fmt, ...), string.sub(s, i, j)", "line": "Lua's string library."},
	"string.format": {"sig": "string.format(fmt, ...) -> string", "line": "Build a formatted string."},
	"table": {"sig": "table.insert(t, v), table.remove(t, i)", "line": "Lua's table library."},
	"table.insert": {"sig": "table.insert(t, v)", "line": "Append a value to a table."},
	"table.remove": {"sig": "table.remove(t, i?) -> v", "line": "Remove a table entry."},
	"coroutine": {"sig": "coroutine.create(fn), coroutine.yield()", "line": "Lua's coroutine library."},
	"self": {"sig": "self", "line": "The current object inside a method."},
}

const MAX_WORD := 48


## Look up a word (supports dotted names such as math.abs or math.abs(x)).
## Returns {} when unknown.
static func lookup(word: String) -> Dictionary:
	var w := word.strip_edges()
	w = w.trim_prefix("(").trim_suffix(")")
	if w == "":
		return {}
	if ENTRIES.has(w):
		return ENTRIES[w]
	# math.abs -> math, then abs
	var dot := w.find(".")
	if dot > 0:
		var head := w.substr(0, dot)
		if ENTRIES.has(head):
			return ENTRIES[head]
		var tail := w.substr(w.rfind(".") + 1)
		if ENTRIES.has(tail):
			return ENTRIES[tail]
	return {}


static func has(word: String) -> bool:
	return not lookup(word).is_empty()


## The word under a caret inside `line`, for inline help. Uses the same
## identifier rules as the lexer (dots stay part of the word).
static func word_at(line: String, column: int) -> String:
	if line == "":
		return ""
	var col := clampi(column, 0, line.length())
	var start := col
	while start > 0 and _is_word_char(line[start - 1]):
		start -= 1
	var stop := col
	while stop < line.length() and _is_word_char(line[stop]):
		stop += 1
	var w := line.substr(start, stop - start)
	return w.substr(0, MAX_WORD)


static func _is_word_char(c: String) -> bool:
	return c == "_" or c == "." or (c >= "a" and c <= "z") or (c >= "A" and c <= "Z") or (c >= "0" and c <= "9")
