class_name VKModel
extends RefCounted
## Data model behind the on-screen keyboard (P2). Pure and headless-
## testable: layers of key rows, a cursor, one-shot shift, and activation
## results the UI turns into typing.
##
## Keys are strings. Single/multi character keys are literal text;
## "@name" keys are actions (shift, space, back, enter, tab). The "Lua"
## layer holds contextual keywords/operators; on the "snippets" layer
## keys are snippet ids resolved through LuaSuggestions.SNIPPETS.

const ACTION_PREFIX := "@"

var layers: Array = []
var layer := 0
var row := 0
var col := 0
var shift := false


func _init() -> void:
	layers = [
		{"name": "ABC", "kind": "text", "rows": [
			["q", "w", "e", "r", "t", "y", "u", "i", "o", "p"],
			["a", "s", "d", "f", "g", "h", "j", "k", "l"],
			["@shift", "z", "x", "c", "v", "b", "n", "m", "@back"],
			["@tab", "@space", "@enter"],
		]},
		{"name": "123", "kind": "text", "rows": [
			["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"],
			["-", "=", "_", "+", "(", ")"],
			["[", "]", "{", "}", "\"", "'"],
			["@tab", "@space", "@enter", "@back"],
		]},
		{"name": "#+=", "kind": "text", "rows": [
			[".", ",", ":", ";", "=", "==", "~="],
			["<", ">", "<=", ">=", "*", "/", "%"],
			["..", "...", "#", "@back"],
			["@tab", "@space", "@enter"],
		]},
		{"name": "Lua", "kind": "text", "rows": [
			["if", "then", "else", "elseif", "end"],
			["for", "while", "do", "function", "local"],
			["return", "nil", "true", "false", "and", "or", "not"],
			["==", "~=", "<=", ">=", "..", "=", "+"],
			["-", "*", "/", "%", "#", "(", ")", "{"],
			["@tab", "@space", "@enter", "@back"],
		]},
		{"name": "Snip", "kind": "snippets", "rows": [
			["function", "if"],
			["for", "while"],
			["local", "print"],
			["return", "table.insert"],
			["end", "then"],
		]},
	]


func reset() -> void:
	layer = 0
	row = 0
	col = 0
	shift = false


func layer_count() -> int:
	return layers.size()


func current_layer() -> Dictionary:
	return layers[layer]


func layer_name() -> String:
	return String(current_layer()["name"])


func layer_kind() -> String:
	return String(current_layer()["kind"])


func rows() -> Array:
	return current_layer()["rows"]


func current_row() -> Array:
	var r: Array = rows()[clampi(row, 0, rows().size() - 1)]
	return r


func current_key() -> String:
	var r := current_row()
	return String(r[clampi(col, 0, r.size() - 1)])


func set_cursor(r: int, c: int) -> void:
	row = clampi(r, 0, rows().size() - 1)
	col = clampi(c, 0, current_row().size() - 1)


func set_layer(index: int) -> void:
	layer = wrapi(index, 0, layers.size())
	row = clampi(row, 0, rows().size() - 1)
	col = clampi(col, 0, current_row().size() - 1)


func switch_layer(delta: int) -> void:
	set_layer(layer + delta)


## Move the cursor. Returns true when it moved (clamped at the edges).
func move(dx: int, dy: int) -> bool:
	var old_row := row
	var old_col := col
	if dy != 0:
		row = clampi(row + dy, 0, rows().size() - 1)
		col = clampi(col, 0, current_row().size() - 1)
	if dx != 0:
		col = clampi(col + dx, 0, current_row().size() - 1)
	return row != old_row or col != old_col


## What pressing the current key does.
## { type: "text", text } | { type: "action", action } | { type: "snippet", text }
func activate() -> Dictionary:
	var key := current_key()
	if key.begins_with(ACTION_PREFIX):
		var action := key.substr(1)
		if action == "shift":
			shift = not shift
		return {"type": "action", "action": action}
	if layer_kind() == "snippets":
		return {"type": "snippet", "text": String(LuaSuggestions.SNIPPETS.get(key, key))}
	var text := key
	if shift and text.length() == 1 and _is_letter(text):
		text = text.to_upper()
		shift = false
	return {"type": "text", "text": text}


## Label shown on a key cap (shift-aware, readable words for actions).
func display_key(key: String) -> String:
	if key.begins_with(ACTION_PREFIX):
		match key.substr(1):
			"shift":
				return "Shift"
			"space":
				return "Space"
			"back":
				return "Del"
			"enter":
				return "Enter"
			"tab":
				return "Tab"
			_:
				return key.substr(1).capitalize()
	if shift and key.length() == 1 and _is_letter(key):
		return key.to_upper()
	return key


func find_key(key: String) -> Vector2i:
	var all_rows: Array = rows()
	for r in all_rows.size():
		var row_keys: Array = all_rows[r]
		for c in row_keys.size():
			if String(row_keys[c]) == key:
				return Vector2i(r, c)
	return Vector2i(-1, -1)


func _is_letter(c: String) -> bool:
	return (c >= "a" and c <= "z") or (c >= "A" and c <= "Z")
