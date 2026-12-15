class_name GraphValidation
extends RefCounted
## Static analysis of a logic graph: broken ports, unreachable nodes,
## execution cycles, empty required properties and missing entry points.
## Pure data - safe to run headless.

const SEV_ERROR := "error"
const SEV_WARNING := "warning"

## Priority used when picking which marker to show on a node.
const SEVERITY_RANK := {SEV_ERROR: 2, SEV_WARNING: 1}


static func validate(model: GraphModel) -> Array:
	var issues: Array = []
	if model == null:
		return issues
	_validate_connections(model, issues)
	var events := _event_ids(model)
	if events.is_empty():
		_push(issues, _issue(0, SEV_WARNING, "no_event", "No event nodes - nothing will run"))
	_validate_reachability(model, events, issues)
	_validate_cycles(model, issues)
	_validate_props(model, issues)
	_validate_events(model, events, issues)
	return issues


static func summarize(issues: Array) -> String:
	if issues.is_empty():
		return "Graph OK"
	var errors := 0
	var warnings := 0
	for i in issues:
		if String(i.get("severity", SEV_WARNING)) == SEV_ERROR:
			errors += 1
		else:
			warnings += 1
	var counts := []
	if errors > 0:
		counts.append("%d error%s" % [errors, "" if errors == 1 else "s"])
	if warnings > 0:
		counts.append("%d warning%s" % [warnings, "" if warnings == 1 else "s"])
	var bits := []
	for i in issues.slice(0, 2):
		bits.append(String(i.get("message", "")))
	return "%s · %s" % [" · ".join(counts), " · ".join(bits)]


static func has_errors(issues: Array) -> bool:
	for i in issues:
		if String(i.get("severity", SEV_WARNING)) == SEV_ERROR:
			return true
	return false


static func node_issues(issues: Array, id: int) -> Array:
	return issues.filter(func(i: Dictionary) -> bool: return int(i.get("node_id", 0)) == id)


## Short marker text for a node, e.g. "cycle +1" or "unreachable".
static func node_marker(issues: Array) -> String:
	if issues.is_empty():
		return ""
	var worst: Dictionary = issues[0]
	for i in issues:
		if SEVERITY_RANK.get(String(i.get("severity", SEV_WARNING)), 0) \
				> SEVERITY_RANK.get(String(worst.get("severity", SEV_WARNING)), 0):
			worst = i
	var prefix := "✕ " if String(worst.get("severity", "")) == SEV_ERROR else "⚠ "
	var text := prefix + String(worst.get("message", ""))
	if issues.size() > 1:
		text += " +%d" % (issues.size() - 1)
	return text


# --------------------------------------------------------------------------
# Checks
# --------------------------------------------------------------------------

static func _validate_connections(model: GraphModel, issues: Array) -> void:
	var seen := {}
	for c in model.connections:
		var from_id := int(c.from)
		var to_id := int(c.to)
		var from := model.node_by_id(from_id)
		var to := model.node_by_id(to_id)
		if from.is_empty() or to.is_empty():
			_push(issues, _issue(from_id, SEV_ERROR, "dangling",
				"Connection points at a missing node"))
			continue
		if from_id == to_id:
			_push(issues, _issue(from_id, SEV_ERROR, "self_loop",
				"Node is connected to itself"))
		var key := "%d:%d:%d:%d" % [from_id, int(c.from_port), to_id, int(c.to_port)]
		if seen.has(key):
			_push(issues, _issue(from_id, SEV_ERROR, "duplicate", "Duplicate connection"))
		seen[key] = true
		var out_type := GraphNodeDefs.port_type(String(from.type), false, int(c.from_port))
		var in_type := GraphNodeDefs.port_type(String(to.type), true, int(c.to_port))
		if out_type < 0 or in_type < 0:
			_push(issues, _issue(from_id, SEV_ERROR, "invalid_connection",
				"Connection uses a port that does not exist"))
		elif out_type != in_type:
			_push(issues, _issue(from_id, SEV_ERROR, "type_mismatch",
				"Connection mixes exec and value ports"))


static func _validate_reachability(model: GraphModel, events: Array, issues: Array) -> void:
	var adjacency := {}
	for n in model.nodes:
		adjacency[int(n.id)] = []
	for c in model.connections:
		var a := int(c.from)
		var b := int(c.to)
		if adjacency.has(a) and adjacency.has(b):
			(adjacency[a] as Array).append(b)
			(adjacency[b] as Array).append(a)
	var visited := {}
	var queue: Array = events.duplicate()
	for id in events:
		visited[id] = true
	while not queue.is_empty():
		var id: int = queue.pop_front()
		for nb in adjacency.get(id, []):
			if not visited.has(nb):
				visited[nb] = true
				queue.append(nb)
	for n in model.nodes:
		if not visited.has(int(n.id)):
			_push(issues, _issue(int(n.id), SEV_WARNING, "unreachable",
				"Unreachable - not connected to any event"))


static func _validate_cycles(model: GraphModel, issues: Array) -> void:
	var edges := {}
	for n in model.nodes:
		edges[int(n.id)] = []
	for c in model.connections:
		var from := model.node_by_id(int(c.from))
		if from.is_empty():
			continue
		if GraphNodeDefs.port_type(String(from.type), false, int(c.from_port)) \
				== GraphNodeDefs.PORT_EXEC:
			(edges[int(c.from)] as Array).append(int(c.to))
	var color := {}
	for n in model.nodes:
		if int(color.get(int(n.id), 0)) == 0:
			_dfs_cycle(int(n.id), edges, color, issues)


static func _dfs_cycle(id: int, edges: Dictionary, color: Dictionary, issues: Array) -> void:
	color[id] = 1
	for nb in edges.get(id, []):
		var c := int(color.get(int(nb), 0))
		if c == 1:
			_push(issues, _issue(int(nb), SEV_ERROR, "cycle",
				"Cycle - execution can loop back to this node"))
		elif c == 0:
			_dfs_cycle(int(nb), edges, color, issues)
	color[id] = 2


static func _validate_props(model: GraphModel, issues: Array) -> void:
	for n in model.nodes:
		var type_name := String(n.type)
		for p in GraphNodeDefs.props(type_name):
			var key := String(p.get("key", ""))
			if key == "":
				continue
			var value: Variant = n.props.get(key, p.get("default", ""))
			if String(value).strip_edges() == "":
				_push(issues, _issue(int(n.id), SEV_ERROR, "empty_prop",
					"\"%s\" is empty" % String(p.get("label", key))))


static func _validate_events(model: GraphModel, events: Array, issues: Array) -> void:
	for id in events:
		if model.output_connections(int(id)).is_empty():
			_push(issues, _issue(int(id), SEV_WARNING, "dead_event",
				"Event has nothing connected"))
	for n in model.nodes:
		if String(n.type) == "branch_if" and model.output_connections(int(n.id)).is_empty():
			_push(issues, _issue(int(n.id), SEV_WARNING, "dead_branch",
				"If has no branches connected"))


# --------------------------------------------------------------------------
# Helpers
# --------------------------------------------------------------------------

static func _event_ids(model: GraphModel) -> Array:
	var ids := []
	for n in model.nodes:
		if GraphNodeDefs.is_event(String(n.type)):
			ids.append(int(n.id))
	ids.sort()
	return ids


static func _issue(node_id: int, severity: String, code: String, message: String) -> Dictionary:
	return {"node_id": node_id, "severity": severity, "code": code, "message": message}


static func _push(issues: Array, issue: Dictionary) -> void:
	for i in issues:
		if int(i.get("node_id", 0)) == int(issue.node_id) \
				and String(i.get("code", "")) == String(issue.code) \
				and String(i.get("message", "")) == String(issue.message):
			return
	issues.append(issue)
