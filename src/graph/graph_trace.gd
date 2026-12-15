class_name GraphTrace
extends RefCounted
## GDScript execution simulator for the logic graph - no Lua runtime needed.
##
## build() walks every event chain exactly like the code generator would and
## records a linear list of steps (node, indentation, what it did, why a branch
## was taken, variable snapshot). step() then reveals them one by one so the
## editor can highlight the current node and show last values as badges.
##
## Values are evaluated with Godot's Expression parser for simple literals,
## arithmetic and comparisons. Anything it cannot parse (calls like btn("a"),
## Lua-only syntax) is shown verbatim and treated as false in a condition.

const MAX_STEPS := 400
const DT := 1.0 / 60.0
const SHORT_LEN := 26

var steps: Array = []
var cursor := -1
var node_values: Dictionary = {}
var node_states: Dictionary = {}
var variables: Dictionary = {}
var truncated := false

var _model: GraphModel
var _sim_vars: Dictionary = {}


func build(model: GraphModel) -> void:
	_model = model
	steps.clear()
	_sim_vars.clear()
	truncated = false
	reset()
	if model == null:
		return
	var events := []
	for n in model.nodes:
		if GraphNodeDefs.is_event(String(n.type)):
			events.append(n)
	events.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.id) < int(b.id))
	for ev in events:
		_walk_event(ev)
	if steps.is_empty():
		steps.append(_info_step("Nothing to run", "Add an event node to start a trace."))


func reset() -> void:
	cursor = -1
	node_values.clear()
	node_states.clear()
	variables.clear()


## Reveals the next step. Returns false when the trace is finished.
func step() -> bool:
	if cursor + 1 >= steps.size():
		return false
	cursor += 1
	var s: Dictionary = steps[cursor]
	var id := int(s.get("node_id", 0))
	if id > 0:
		node_values[id] = String(s.get("value", ""))
		node_states[id] = String(s.get("state", "done"))
	variables = (s.get("vars", {}) as Dictionary).duplicate()
	return true


func run_to_end() -> void:
	while step():
		pass


func is_finished() -> bool:
	return cursor >= steps.size() - 1


func current_step() -> Dictionary:
	if cursor < 0 or cursor >= steps.size():
		return {}
	return steps[cursor]


func current_node_id() -> int:
	return int(current_step().get("node_id", 0))


func progress_text() -> String:
	if steps.is_empty():
		return "empty"
	if cursor < 0:
		return "ready · %d steps" % steps.size()
	if is_finished():
		return "done · %d/%d" % [cursor + 1, steps.size()]
	return "step %d/%d" % [cursor + 1, steps.size()]


# --------------------------------------------------------------------------
# Simulation
# --------------------------------------------------------------------------

func _walk_event(ev: Dictionary) -> void:
	var id := int(ev.id)
	var type := String(ev.type)
	var detail := ""
	var value := ""
	match type:
		"event_on_start":
			detail = "Game start"
			value = "start"
		"event_on_update":
			detail = "Frame update (dt = %.3fs)" % DT
			value = "update"
		"event_on_input":
			var key := String(ev.props.get("key", "a"))
			detail = "Simulating btn(\"%s\") held" % key
			value = "input " + key
	_append(id, "event", detail, value, "done", 0)
	_walk_from(id, 0, 1, [id])


func _walk_from(node_id: int, port: int, depth: int, stack: Array) -> void:
	if steps.size() >= MAX_STEPS:
		return
	for c in _model.output_connections(node_id, port):
		_walk_node(int(c.to), depth, stack)
		if steps.size() >= MAX_STEPS:
			return


func _walk_node(id: int, depth: int, stack: Array) -> void:
	if steps.size() >= MAX_STEPS:
		return
	if stack.has(id):
		_append(id, "error", "Cycle stopped here", "↺ cycle", "error", depth,
			"node is already on the current path")
		return
	var node := _model.node_by_id(id)
	if node.is_empty():
		return
	var type := String(node.type)
	if GraphNodeDefs.is_event(type):
		_append(id, "event", "Nested event ignored", "skip", "warning", depth)
		return
	stack.append(id)
	match type:
		"action_print":
			var text := String(node.props.get("text", ""))
			_append(id, "action", "print(\"%s\")" % text, _short(text), "done", depth)
		"action_set_var":
			var vname := String(node.props.get("name", ""))
			var raw := String(node.props.get("value", ""))
			var ev := _eval(raw)
			var display := ""
			if ev.ok:
				_sim_vars[vname] = ev.value
				display = "%s = %s" % [vname, _fmt(ev.value)]
			else:
				_sim_vars[vname] = raw
				display = "%s = %s" % [vname, raw]
			_append(id, "action", display, _short(display), "done", depth)
		"action_play_sound":
			var sound := String(node.props.get("sound", "blip"))
			_append(id, "action", "sfx(\"%s\")" % sound, _short("sfx " + sound), "done", depth)
		"branch_if":
			_walk_branch(node, depth, stack)
		"call_lua":
			var code := String(node.props.get("code", ""))
			var first := String(code.split("\n")[0]) if code != "" else "(empty)"
			_append(id, "lua", first, "lua", "done", depth)
		"math_op":
			_append(id, "logic", "Math node (value only)", _short(_math_text(node)), "done", depth)
		_:
			_append(id, "info", type, "", "done", depth)
	if type != "branch_if":
		_walk_from(id, 0, depth, stack)
	stack.pop_back()


func _walk_branch(node: Dictionary, depth: int, stack: Array) -> void:
	var cond := _branch_condition(node)
	var truthy := _truthy(cond.value) if bool(cond.ok) else false
	var reason := "%s = %s → %s" % [
		String(cond.text),
		_fmt(cond.value) if bool(cond.ok) else "not evaluable",
		"true" if truthy else "false"]
	_append(int(node.id), "branch", "if " + String(cond.text),
		"✓ true" if truthy else "✗ false",
		"branch_true" if truthy else "branch_false", depth, reason)
	_walk_from(int(node.id), 0 if truthy else 1, depth + 1, stack)


# --------------------------------------------------------------------------
# Values
# --------------------------------------------------------------------------

func _branch_condition(node: Dictionary) -> Dictionary:
	for c in _model.input_connections(int(node.id), 1):
		var src := _model.node_by_id(int(c.from))
		if src.is_empty():
			continue
		if String(src.type) == "math_op":
			var text := _math_text(src)
			var r := _eval(text)
			return {"text": text, "value": r.value, "ok": r.ok}
	var raw := String(node.props.get("condition", "true")).strip_edges()
	if raw == "":
		raw = "true"
	var r := _eval(raw)
	return {"text": raw, "value": r.value, "ok": r.ok}


func _math_text(node: Dictionary) -> String:
	return _math_text_in(node, [])


func _math_text_in(node: Dictionary, stack: Array) -> String:
	var id := int(node.id)
	if stack.has(id):
		return "0"
	stack.append(id)
	var a := _operand_text(node, 0, "a", stack)
	var b := _operand_text(node, 1, "b", stack)
	stack.pop_back()
	return "(%s %s %s)" % [a, String(node.props.get("op", "+")), b]


func _operand_text(node: Dictionary, port: int, prop: String, stack: Array) -> String:
	for c in _model.input_connections(int(node.id), port):
		var src := _model.node_by_id(int(c.from))
		if not src.is_empty() and String(src.type) == "math_op":
			return _math_text_in(src, stack)
	var raw := String(node.props.get(prop, "0")).strip_edges()
	return raw if raw != "" else "0"


func _eval(expr: String) -> Dictionary:
	var e := Expression.new()
	var names := PackedStringArray()
	var values := []
	for k in _sim_vars:
		var key := String(k)
		if _is_identifier(key):
			names.append(key)
			values.append(_sim_vars[key])
	var translated := expr.replace("~=", "!=")
	if e.parse(translated, names) != OK:
		return {"ok": false, "value": null}
	var result: Variant = e.execute(values, null, false)
	if e.has_execute_failed():
		return {"ok": false, "value": null}
	return {"ok": true, "value": result}


func _truthy(v: Variant) -> bool:
	if v == null:
		return false
	return bool(v)


func _fmt(v: Variant) -> String:
	if v is String:
		return "\"%s\"" % _short(String(v), 18)
	if v is float:
		var f := float(v)
		if is_equal_approx(f, roundf(f)):
			return str(int(roundf(f)))
		return "%.2f" % f
	return str(v)


func _short(s: String, n := SHORT_LEN) -> String:
	var clean := s.replace("\n", " ").strip_edges()
	if clean.length() <= n:
		return clean
	return clean.substr(0, n - 1) + "…"


func _is_identifier(s: String) -> bool:
	if s == "":
		return false
	var first := s[0]
	if not ((first >= "a" and first <= "z") or (first >= "A" and first <= "Z") or first == "_"):
		return false
	for i in range(1, s.length()):
		var ch := s[i]
		if not ((ch >= "a" and ch <= "z") or (ch >= "A" and ch <= "Z")
				or (ch >= "0" and ch <= "9") or ch == "_"):
			return false
	return true


# --------------------------------------------------------------------------
# Steps
# --------------------------------------------------------------------------

func _append(node_id: int, kind: String, detail: String, value: String,
		state: String, depth: int, reason := "") -> void:
	if steps.size() >= MAX_STEPS:
		if not truncated:
			truncated = true
			steps.append(_info_step("Trace truncated", "Graph is too large to simulate fully."))
		return
	var node := _model.node_by_id(node_id)
	steps.append({
		"node_id": node_id,
		"type": String(node.get("type", "")),
		"title": _model.node_title(node_id) if not node.is_empty() else "?",
		"depth": depth,
		"kind": kind,
		"detail": detail,
		"value": value,
		"state": state,
		"reason": reason,
		"vars": _sim_vars.duplicate(),
	})


func _info_step(title: String, detail: String) -> Dictionary:
	return {
		"node_id": 0, "type": "", "title": title, "depth": 0,
		"kind": "info", "detail": detail, "value": "", "state": "info",
		"reason": "", "vars": {},
	}
