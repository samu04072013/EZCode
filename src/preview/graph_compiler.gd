class_name PreviewGraphCompiler
extends RefCounted
## Compiles an EZCode logic graph into a small Lua chunk that the preview
## runner loads next to the project's hand-written scripts.
##
## Only the node types the shared demo uses are emitted; unknown nodes become
## a Lua comment so a graph still loads while its action is being built.

const MAX_DEPTH := 32


static func compile(graph: Dictionary, graph_name := "graph") -> String:
	var nodes := {}
	for n in graph.get("nodes", []):
		if n is Dictionary:
			nodes[int(n.get("id", 0))] = n
	var connections: Array = graph.get("connections", [])

	var starts: Array = []
	for id in nodes:
		if String(nodes[id].get("type", "")).begins_with("event_"):
			starts.append(int(id))
	starts.sort()

	var lines: Array[String] = []
	lines.append("-- %s (generated from the Logic graph)" % graph_name)
	for id in starts:
		var body: Array[String] = []
		_walk(nodes, connections, id, body, 0)
		if body.is_empty():
			continue
		lines.append("do")
		for l in body:
			lines.append("  " + l)
		lines.append("end")
	return "\n".join(lines) if lines.size() > 1 else ""


static func _walk(nodes: Dictionary, connections: Array, from_id: int,
		body: Array[String], depth: int) -> void:
	if depth > MAX_DEPTH:
		body.append("-- graph: max depth reached")
		return
	for conn in connections:
		if not conn is Dictionary:
			continue
		if int(conn.get("from", -1)) != from_id:
			continue
		var to_id := int(conn.get("to", 0))
		var node: Dictionary = nodes.get(to_id, {})
		if node.is_empty():
			continue
		var props: Dictionary = node.get("props", {})
		match String(node.get("type", "")):
			"action_print":
				body.append("print(%s)" % _lua_string(String(props.get("message", ""))))
			"action_set_var":
				var var_name := String(props.get("name", "v"))
				if var_name.is_valid_identifier():
					body.append("%s = %s" % [var_name, _lua_value(props.get("value", 0))])
			"action_play_sound":
				body.append("sfx(%s)" % _lua_string(String(props.get("sound", ""))))
			"event_start":
				pass
			_:
				body.append("-- %s" % String(node.get("type", "node")))
		_walk(nodes, connections, to_id, body, depth + 1)


static func _lua_string(value: String) -> String:
	return JSON.stringify(value)


static func _lua_value(value: Variant) -> String:
	match typeof(value):
		TYPE_BOOL:
			return "true" if bool(value) else "false"
		TYPE_INT, TYPE_FLOAT:
			return str(value)
	var text := String(value)
	if text.is_valid_float():
		return text
	return _lua_string(text)
