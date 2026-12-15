class_name GraphNodeDefs
extends RefCounted
## Registry for every logic-graph node type: ports, properties and palette
## metadata. Pure data - safe to use from headless tests (no UI nodes).

const PORT_EXEC := 0
const PORT_VALUE := 1

const FAMILY_EVENT := "event"
const FAMILY_ACTION := "action"
const FAMILY_LOGIC := "logic"
const FAMILY_LUA := "lua"

const FAMILY_ORDER: Array[String] = [FAMILY_EVENT, FAMILY_ACTION, FAMILY_LOGIC, FAMILY_LUA]

const FAMILY_LABELS := {
	FAMILY_EVENT: "Events",
	FAMILY_ACTION: "Actions",
	FAMILY_LOGIC: "Logic",
	FAMILY_LUA: "Lua",
}

## type -> definition. `inputs`/`outputs` are ordered port lists; the index in
## each list is the port number stored in connections.
const TYPES := {
	"event_on_start": {
		"title": "On Start",
		"family": FAMILY_EVENT,
		"desc": "Runs once when the game starts.",
		"inputs": [],
		"outputs": [{"name": "then", "type": PORT_EXEC}],
		"props": [],
	},
	"event_on_update": {
		"title": "On Update",
		"family": FAMILY_EVENT,
		"desc": "Runs every frame. Receives dt (seconds).",
		"inputs": [],
		"outputs": [{"name": "then", "type": PORT_EXEC}],
		"props": [],
	},
	"event_on_input": {
		"title": "On Input",
		"family": FAMILY_EVENT,
		"desc": "Runs while a button is held down.",
		"inputs": [],
		"outputs": [{"name": "then", "type": PORT_EXEC}],
		"props": [{
			"key": "key", "label": "Button", "kind": "choice", "default": "a",
			"options": ["a", "b", "x", "y", "left", "right", "up", "down"],
		}],
	},
	"action_print": {
		"title": "Print",
		"family": FAMILY_ACTION,
		"desc": "Draws text on screen.",
		"inputs": [{"name": "in", "type": PORT_EXEC}],
		"outputs": [{"name": "then", "type": PORT_EXEC}],
		"props": [{"key": "text", "label": "Text", "kind": "text", "default": "Hello from the graph!"}],
	},
	"action_set_var": {
		"title": "Set Variable",
		"family": FAMILY_ACTION,
		"desc": "Assigns a value to a Lua variable.",
		"inputs": [{"name": "in", "type": PORT_EXEC}],
		"outputs": [{"name": "then", "type": PORT_EXEC}],
		"props": [
			{"key": "name", "label": "Name", "kind": "text", "default": "score"},
			{"key": "value", "label": "Value (Lua)", "kind": "text", "default": "0"},
		],
	},
	"action_play_sound": {
		"title": "Play Sound",
		"family": FAMILY_ACTION,
		"desc": "Plays one of the project's chiptune sounds.",
		"inputs": [{"name": "in", "type": PORT_EXEC}],
		"outputs": [{"name": "then", "type": PORT_EXEC}],
		"props": [{"key": "sound", "label": "Sound", "kind": "choice_project_sound", "default": "blip"}],
	},
	"branch_if": {
		"title": "If",
		"family": FAMILY_LOGIC,
		"desc": "Splits the flow on a Lua condition.",
		"inputs": [
			{"name": "in", "type": PORT_EXEC},
			{"name": "cond", "type": PORT_VALUE},
		],
		"outputs": [
			{"name": "true", "type": PORT_EXEC},
			{"name": "false", "type": PORT_EXEC},
		],
		"props": [{"key": "condition", "label": "Condition (Lua)", "kind": "text", "default": "true"}],
	},
	"math_op": {
		"title": "Math",
		"family": FAMILY_LOGIC,
		"desc": "Computes a value; wire the result into an If condition.",
		"inputs": [
			{"name": "a", "type": PORT_VALUE},
			{"name": "b", "type": PORT_VALUE},
		],
		"outputs": [{"name": "result", "type": PORT_VALUE}],
		"props": [
			{"key": "a", "label": "A (Lua)", "kind": "text", "default": "0"},
			{"key": "b", "label": "B (Lua)", "kind": "text", "default": "0"},
			{"key": "op", "label": "Operator", "kind": "choice", "default": "+",
				"options": ["+", "-", "*", "/", "%", "^", "==", "~=", "<", ">", "<=", ">="]},
		],
	},
	"call_lua": {
		"title": "Lua Code",
		"family": FAMILY_LUA,
		"desc": "Runs a snippet of Lua inline.",
		"inputs": [{"name": "in", "type": PORT_EXEC}],
		"outputs": [{"name": "then", "type": PORT_EXEC}],
		"props": [{"key": "code", "label": "Lua", "kind": "multiline", "default": "print(\"hello from Lua\")"}],
	},
}

## Older project files (and the demo project) use shorter type names.
const ALIASES := {
	"event_start": "event_on_start",
	"event_update": "event_on_update",
	"event_input": "event_on_input",
	"action_set": "action_set_var",
	"action_sound": "action_play_sound",
	"branch": "branch_if",
	"math": "math_op",
	"lua": "call_lua",
}


static func normalize_type(type_name: String) -> String:
	var t := type_name.strip_edges()
	if TYPES.has(t):
		return t
	return String(ALIASES.get(t, ""))


static func has_type(type_name: String) -> bool:
	return TYPES.has(normalize_type(type_name))


static func all_types() -> Array:
	var out: Array = TYPES.keys()
	out.sort()
	return out


static func definition(type_name: String) -> Dictionary:
	return TYPES.get(normalize_type(type_name), {})


static func title(type_name: String) -> String:
	return String(definition(type_name).get("title", type_name))


static func description(type_name: String) -> String:
	return String(definition(type_name).get("desc", ""))


static func family(type_name: String) -> String:
	return String(definition(type_name).get("family", FAMILY_ACTION))


static func family_label(type_name: String) -> String:
	return String(FAMILY_LABELS.get(family(type_name), "Nodes"))


static func family_color(type_name: String) -> Color:
	match family(type_name):
		FAMILY_EVENT:
			return ThemeFactory.MINT
		FAMILY_ACTION:
			return ThemeFactory.CYAN
		FAMILY_LOGIC:
			return ThemeFactory.VIOLET
		FAMILY_LUA:
			return ThemeFactory.AMBER
	return ThemeFactory.TEXT_DIM


static func port_color(port_type: int) -> Color:
	return ThemeFactory.VIOLET if port_type == PORT_VALUE else ThemeFactory.MINT


static func inputs(type_name: String) -> Array:
	return definition(type_name).get("inputs", [])


static func outputs(type_name: String) -> Array:
	return definition(type_name).get("outputs", [])


static func props(type_name: String) -> Array:
	return definition(type_name).get("props", [])


static func prop_def(type_name: String, key: String) -> Dictionary:
	for p in props(type_name):
		if String(p.get("key", "")) == key:
			return p
	return {}


static func default_props(type_name: String) -> Dictionary:
	var out := {}
	for p in props(type_name):
		out[String(p.get("key", ""))] = p.get("default", "")
	return out


static func is_event(type_name: String) -> bool:
	return family(type_name) == FAMILY_EVENT


## Palette filtering used by the UI and covered by tests.
## `query` matches title, type id, family and description (case-insensitive).
static func filter(query: String, family_filter := "") -> Array:
	var q := query.strip_edges().to_lower()
	var matches := []
	for t in TYPES.keys():
		var def: Dictionary = TYPES[t]
		if family_filter != "" and String(def.get("family", "")) != family_filter:
			continue
		var haystack := "%s %s %s %s" % [
			String(def.get("title", "")), String(t),
			String(FAMILY_LABELS.get(def.get("family", ""), "")),
			String(def.get("desc", ""))]
		if q == "" or haystack.to_lower().contains(q):
			matches.append(String(t))
	matches.sort_custom(func(a: String, b: String) -> bool:
		var fa := FAMILY_ORDER.find(family(a))
		var fb := FAMILY_ORDER.find(family(b))
		if fa != fb:
			return fa < fb
		return title(a) < title(b))
	return matches


static func port_name(type_name: String, is_input: bool, index: int) -> String:
	var list: Array = inputs(type_name) if is_input else outputs(type_name)
	if index < 0 or index >= list.size():
		return "?"
	return String(list[index].get("name", "?"))


static func port_type(type_name: String, is_input: bool, index: int) -> int:
	var list: Array = inputs(type_name) if is_input else outputs(type_name)
	if index < 0 or index >= list.size():
		return -1
	return int(list[index].get("type", PORT_EXEC))
