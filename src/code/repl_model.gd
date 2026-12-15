class_name ReplModel
extends RefCounted
## Immediate-mode REPL state (P2): command history with shell-style
## up/down, plus formatting of LuaHost.run_source results for display.
## Pure data so it is unit-testable headless.

const MAX_HISTORY := 50

var history: Array[String] = []
var index := 0


func remember(command: String) -> void:
	var cmd := command.strip_edges()
	if cmd == "":
		return
	if history.size() > 0 and history[history.size() - 1] == cmd:
		index = history.size()
		return
	history.append(command)
	while history.size() > MAX_HISTORY:
		history.pop_front()
	index = history.size()


## Previous history entry (older). "" when there is none.
func prev() -> String:
	if history.is_empty():
		return ""
	index = maxi(index - 1, 0)
	return history[index]


## Next history entry (newer). "" returns to the empty prompt.
func next() -> String:
	if history.is_empty():
		return ""
	index = mini(index + 1, history.size())
	return history[index] if index < history.size() else ""


func reset_cursor() -> void:
	index = history.size()


## { ok: bool, text: String } from a LuaHost.run_source result.
static func format_result(result: Dictionary) -> Dictionary:
	var ok := bool(result.get("ok", false))
	var error := String(result.get("error", ""))
	var output: Array = []
	var raw: Variant = result.get("output", [])
	if raw is Array:
		for line in raw:
			output.append(str(line))
	elif raw is String:
		if String(raw) != "":
			output.append(String(raw))
	var text := ""
	if not output.is_empty():
		text = "  ".join(output)
	elif error != "":
		text = error
	elif ok:
		text = "ok"
	if not ok and error != "" and not output.is_empty():
		text = "%s  %s" % [text, error]
	return {"ok": ok, "text": text}
