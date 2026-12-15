class_name GraphModel
extends RefCounted
## Data model for one logic graph. Mirrors the ProjectData.graphs schema:
##   { "nodes": [ {id, type, pos, props} ],
##     "connections": [ {from, from_port, to, to_port} ] }
## Pure data - no UI nodes - so it runs under the headless test runner.

const SCHEMA_NODE_KEYS := ["id", "type", "pos", "props"]

var graph_id := "logic"
var nodes: Array = []
var connections: Array = []


# --------------------------------------------------------------------------
# Construction / serialization
# --------------------------------------------------------------------------

static func create(id: String) -> GraphModel:
	var g := GraphModel.new()
	g.graph_id = sanitize_id(id)
	return g


static func from_dict(id: String, d: Dictionary) -> GraphModel:
	var g := GraphModel.new()
	g.graph_id = id
	for raw in d.get("nodes", []):
		if not (raw is Dictionary):
			continue
		var n: Dictionary = raw
		var type_name := GraphNodeDefs.normalize_type(String(n.get("type", "")))
		if type_name == "":
			type_name = "call_lua"
		var props: Variant = _deep(n.get("props", {}))
		if not (props is Dictionary):
			props = {}
		# Legacy/demo property names + fill in defaults for missing fields.
		if type_name == "action_print" and not props.has("text"):
			props["text"] = props.get("message", "")
		if type_name == "action_play_sound" and not props.has("sound"):
			props["sound"] = props.get("id", "blip")
		var defaults: Dictionary = GraphNodeDefs.default_props(type_name)
		for key in defaults:
			if not props.has(key):
				props[key] = defaults[key]
		var node := {
			"id": int(n.get("id", 0)),
			"type": type_name,
			"pos": to_pos(n.get("pos", Vector2.ZERO)),
			"props": props,
		}
		if node["id"] <= 0:
			continue
		g.nodes.append(node)
	for raw in d.get("connections", []):
		if not (raw is Dictionary):
			continue
		var c: Dictionary = raw
		var conn := {
			"from": int(c.get("from", 0)),
			"from_port": int(c.get("from_port", 0)),
			"to": int(c.get("to", 0)),
			"to_port": int(c.get("to_port", 0)),
		}
		# Reject dangling, duplicate or self connections from hand-edited files.
		if g.validate_connection(int(conn.from), int(conn.from_port), int(conn.to), int(conn.to_port)) == "":
			g.connections.append(conn)
	return g


func to_dict() -> Dictionary:
	var out_nodes := []
	for n in nodes:
		out_nodes.append({
			"id": int(n.id),
			"type": String(n.type),
			"pos": n.pos,
			"props": _deep(n.props),
		})
	var out_conns := []
	for c in connections:
		out_conns.append({
			"from": int(c.from),
			"from_port": int(c.from_port),
			"to": int(c.to),
			"to_port": int(c.to_port),
		})
	return {"nodes": out_nodes, "connections": out_conns}


func duplicate_graph(new_id := "") -> GraphModel:
	var g := GraphModel.from_dict(new_id if new_id != "" else graph_id, to_dict())
	return g


static func sanitize_id(raw: String) -> String:
	var s := raw.strip_edges().to_lower()
	var out := ""
	for ch in s:
		if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9") or ch == "_":
			out += ch
		elif ch == " " or ch == "-" or ch == ".":
			out += "_"
	while out.contains("__"):
		out = out.replace("__", "_")
	out = out.strip_edges().trim_prefix("_").trim_suffix("_")
	if out == "":
		out = "logic"
	if out[0] >= "0" and out[0] <= "9":
		out = "g_" + out
	return out


# --------------------------------------------------------------------------
# Nodes
# --------------------------------------------------------------------------

func has_node(id: int) -> bool:
	return not node_by_id(id).is_empty()


func node_by_id(id: int) -> Dictionary:
	for n in nodes:
		if int(n.id) == id:
			return n
	return {}


func next_id() -> int:
	var top := 0
	for n in nodes:
		top = maxi(top, int(n.id))
	return top + 1


func add_node(type_name: String, pos: Vector2, props := {}) -> Dictionary:
	var t := GraphNodeDefs.normalize_type(type_name)
	if t == "":
		return {}
	var merged: Dictionary = GraphNodeDefs.default_props(t)
	for k in props:
		merged[String(k)] = props[k]
	var node := {"id": next_id(), "type": t, "pos": pos, "props": merged}
	nodes.append(node)
	return node


func remove_node(id: int) -> bool:
	var idx := -1
	for i in nodes.size():
		if int(nodes[i].id) == id:
			idx = i
			break
	if idx < 0:
		return false
	nodes.remove_at(idx)
	connections = connections.filter(func(c: Dictionary) -> bool:
		return int(c.from) != id and int(c.to) != id)
	return true


func set_node_pos(id: int, pos: Vector2) -> void:
	var n := node_by_id(id)
	if not n.is_empty():
		n["pos"] = pos


func set_node_prop(id: int, key: String, value: Variant) -> void:
	var n := node_by_id(id)
	if n.is_empty():
		return
	var props: Dictionary = n["props"]
	props[key] = value


func node_prop(id: int, key: String, fallback: Variant = "") -> Variant:
	var n := node_by_id(id)
	if n.is_empty():
		return fallback
	return n["props"].get(key, fallback)


func node_title(id: int) -> String:
	var n := node_by_id(id)
	if n.is_empty():
		return "?"
	var custom := String(n["props"].get("_title", ""))
	return custom if custom != "" else GraphNodeDefs.title(String(n.type))


# --------------------------------------------------------------------------
# Connections
# --------------------------------------------------------------------------

## Returns "" when the connection is legal, else a human-readable reason.
func validate_connection(from_id: int, from_port: int, to_id: int, to_port: int) -> String:
	var a := node_by_id(from_id)
	var b := node_by_id(to_id)
	if a.is_empty() or b.is_empty():
		return "node not found"
	if from_id == to_id:
		return "cannot connect a node to itself"
	var out_type := GraphNodeDefs.port_type(String(a.type), false, from_port)
	var in_type := GraphNodeDefs.port_type(String(b.type), true, to_port)
	if out_type < 0 or in_type < 0:
		return "port does not exist"
	if out_type != in_type:
		return "port types do not match (%s is not %s)" % [
			_port_type_name(out_type), _port_type_name(in_type)]
	for c in connections:
		if int(c.from) == from_id and int(c.from_port) == from_port \
				and int(c.to) == to_id and int(c.to_port) == to_port:
			return "connection already exists"
	if in_type == GraphNodeDefs.PORT_VALUE:
		for c in connections:
			if int(c.to) == to_id and int(c.to_port) == to_port:
				return "value input already has a connection"
	return ""


func connect_nodes(from_id: int, from_port: int, to_id: int, to_port: int) -> bool:
	if validate_connection(from_id, from_port, to_id, to_port) != "":
		return false
	connections.append({"from": from_id, "from_port": from_port, "to": to_id, "to_port": to_port})
	return true


func disconnect_nodes(from_id: int, from_port: int, to_id: int, to_port: int) -> bool:
	for i in connections.size():
		var c: Dictionary = connections[i]
		if int(c.from) == from_id and int(c.from_port) == from_port \
				and int(c.to) == to_id and int(c.to_port) == to_port:
			connections.remove_at(i)
			return true
	return false


func input_connections(id: int, port := -1) -> Array:
	return connections.filter(func(c: Dictionary) -> bool:
		return int(c.to) == id and (port < 0 or int(c.to_port) == port))


func output_connections(id: int, port := -1) -> Array:
	return connections.filter(func(c: Dictionary) -> bool:
		return int(c.from) == id and (port < 0 or int(c.from_port) == port))


func connection_count_for_node(id: int) -> int:
	return input_connections(id).size() + output_connections(id).size()


# --------------------------------------------------------------------------
# Compilation
# --------------------------------------------------------------------------

func compile() -> String:
	return String(compile_report().code)


func compile_report() -> Dictionary:
	return GraphCodegen.compile(self)


# --------------------------------------------------------------------------
# Helpers
# --------------------------------------------------------------------------

static func to_pos(value: Variant) -> Vector2:
	if value is Vector2:
		return value
	if value is Vector2i:
		return Vector2(value)
	if value is Array and value.size() >= 2:
		return Vector2(float(value[0]), float(value[1]))
	if value is Dictionary:
		if String(value.get("__type", "")) == "vec2":
			return Vector2(float(value.get("x", 0)), float(value.get("y", 0)))
		if value.has("x") and value.has("y"):
			return Vector2(float(value.x), float(value.y))
	return Vector2.ZERO


func _port_type_name(t: int) -> String:
	return "value" if t == GraphNodeDefs.PORT_VALUE else "exec"


static func _deep(v: Variant) -> Variant:
	if v is Dictionary:
		return (v as Dictionary).duplicate(true)
	if v is Array:
		return (v as Array).duplicate(true)
	return v
