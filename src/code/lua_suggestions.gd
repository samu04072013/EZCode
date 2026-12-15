class_name LuaSuggestions
extends RefCounted
## Builds the autocomplete list for the Lua editor (P2): Lua keywords,
## library names, the EZCode game API, functions defined in the open
## project, and snippet shortcuts. Pure static helpers so the list
## building is unit-testable headless.

const GAME_API: Array[String] = [
	"print", "cls", "rectfill", "circfill", "sprite", "spr", "sfx", "btn", "key", "time",
]

const KEYWORDS: Array[String] = [
	"and", "break", "do", "else", "elseif", "end", "false", "for", "function",
	"goto", "if", "in", "local", "nil", "not", "or", "repeat", "return",
	"then", "true", "until", "while",
]

const BUILTINS: Array[String] = [
	"assert", "coroutine", "error", "ipairs", "math", "next", "pairs", "pcall",
	"require", "select", "setmetatable", "string", "table", "tonumber",
	"tostring", "type", "utf8", "xpcall",
]

const SNIPPETS := {
	"function": "function name(args)\n  \nend",
	"if": "if cond then\n  \nend",
	"for": "for i = 1, 10 do\n  \nend",
	"while": "while cond do\n  \nend",
	"local": "local name = value",
	"print": "print()",
	"return": "return value",
}

const CALLABLE := {
	"print": true, "cls": true, "rectfill": true, "circfill": true,
	"sprite": true, "spr": true, "sfx": true, "btn": true, "key": true,
	"time": true, "pairs": true, "ipairs": true, "next": true, "type": true,
	"tostring": true, "tonumber": true, "require": true, "error": true,
	"assert": true, "pcall": true, "select": true, "setmetatable": true,
}

const KIND_ORDER := {
	"api": 0, "function": 1, "keyword": 2, "builtin": 3, "snippet": 4, "word": 5,
}


## Identifier immediately before the caret (text after the caret is not
## part of the prefix being completed).
static func prefix_at(line: String, column: int) -> String:
	var col := clampi(column, 0, line.length())
	var start := col
	while start > 0 and _is_word_char(line[start - 1]):
		start -= 1
	return line.substr(start, col - start)


## Replace range [start, end) of the identifier around the caret.
static func word_range(line: String, column: int) -> Vector2i:
	var col := clampi(column, 0, line.length())
	var start := col
	while start > 0 and _is_word_char(line[start - 1]):
		start -= 1
	var stop := col
	while stop < line.length() and _is_word_char(line[stop]):
		stop += 1
	return Vector2i(start, stop)


## Names defined by `function name(`, `local function name(` or
## `name = function(` across every project script. Sorted, unique.
static func project_functions(scripts: Dictionary) -> Array[String]:
	var found := {}
	for path in scripts:
		for raw_line in String(scripts[path]).split("\n"):
			var line := raw_line.strip_edges()
			if line.begins_with("--"):
				continue
			var idx := line.find("function")
			if idx >= 0:
				var rest := line.substr(idx + 8).strip_edges()
				var name := _leading_name(rest)
				if name != "":
					found[name] = true
			var eq := line.find("= function")
			if eq > 0:
				var lhs := line.substr(0, eq).strip_edges()
				if lhs.begins_with("local "):
					lhs = lhs.substr(6).strip_edges()
				var name2 := _trailing_name(lhs)
				if name2 != "":
					found[name2] = true
	var out: Array[String] = []
	for k in found:
		out.append(String(k))
	out.sort()
	return out


static func _leading_name(s: String) -> String:
	var name := ""
	for i in s.length():
		var c := s[i]
		if _is_name_char(c):
			name += c
		else:
			break
	return name


static func _trailing_name(s: String) -> String:
	var name := ""
	for i in range(s.length() - 1, -1, -1):
		var c := s[i]
		if _is_name_char(c):
			name = c + name
		else:
			break
	return name


## Full suggestion list for `prefix`. Entries are
## { label, kind, detail, callable }. Case-insensitive prefix match,
## de-duplicated by label, best kind wins.
static func build(prefix: String, scripts: Dictionary = {}, extra: Array = [], limit := 12) -> Array[Dictionary]:
	var entries: Dictionary = {}
	var p := prefix.to_lower()

	for name in GAME_API:
		if _matches(name, p):
			var help: Dictionary = LuaHelp.lookup(name)
			entries[name] = make_entry(name, "api", String(help.get("sig", "")), true)
	for name in project_functions(scripts):
		if _matches(name, p) and not entries.has(name):
			entries[name] = make_entry(name, "function", "project function", true)
	for name in KEYWORDS:
		if _matches(name, p) and not entries.has(name):
			entries[name] = make_entry(name, "keyword")
	for name in BUILTINS:
		if _matches(name, p) and not entries.has(name):
			entries[name] = make_entry(name, "builtin", "", CALLABLE.has(name))
	for name in SNIPPETS:
		if _matches(name, p) and not entries.has(name):
			entries[name] = make_entry(name, "snippet", "snippet")
	for e in extra:
		if e is Dictionary:
			var label := String(e.get("label", ""))
			if label != "" and _matches(label, p) and not entries.has(label):
				entries[label] = e

	var out: Array[Dictionary] = []
	for key in entries:
		out.append(entries[key])
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ka := int(KIND_ORDER.get(String(a["kind"]), 9))
		var kb := int(KIND_ORDER.get(String(b["kind"]), 9))
		if ka != kb:
			return ka < kb
		return String(a["label"]) < String(b["label"]))
	if limit > 0 and out.size() > limit:
		out.resize(limit)
	return out


## Words already in the buffer, most frequent first - the keyboard's
## word-suggestion row when no prefix is being typed.
static func buffer_words(text: String, limit := 6) -> Array[String]:
	var counts := {}
	var i := 0
	var n := text.length()
	while i < n:
		var c := text[i]
		if _is_word_start(c):
			var j := i + 1
			while j < n and _is_word_char(text[j]):
				j += 1
			var w := text.substr(i, j - i)
			if w.length() >= 3 and not KEYWORDS.has(w):
				counts[w] = int(counts.get(w, 0)) + 1
			i = j
		else:
			i += 1
	var words: Array[String] = []
	for k in counts:
		words.append(String(k))
	words.sort_custom(func(a: String, b: String) -> bool:
		var ca := int(counts[a])
		var cb := int(counts[b])
		if ca != cb:
			return ca > cb
		return a < b)
	if limit > 0 and words.size() > limit:
		words.resize(limit)
	return words


static func make_entry(label: String, kind: String, detail := "", callable := false) -> Dictionary:
	return {"label": label, "kind": kind, "detail": detail, "callable": callable}


static func _matches(label: String, lower_prefix: String) -> bool:
	return lower_prefix == "" or label.to_lower().begins_with(lower_prefix)


static func _is_word_char(c: String) -> bool:
	return c == "_" or (c >= "a" and c <= "z") or (c >= "A" and c <= "Z") or (c >= "0" and c <= "9")


static func _is_word_start(c: String) -> bool:
	return c == "_" or (c >= "a" and c <= "z") or (c >= "A" and c <= "Z")


static func _is_name_char(c: String) -> bool:
	return _is_word_char(c) or c == "."
