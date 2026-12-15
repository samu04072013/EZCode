extends TestCase
## P3 graph editor: model, validation, Lua codegen, persistence, palette.
## Headless-safe - no UI nodes are instantiated here.


# --------------------------------------------------------------------------
# Code generation
# --------------------------------------------------------------------------

func test_codegen_linear_chain() -> void:
	var g := GraphModel.create("linear")
	var start := g.add_node("event_on_start", Vector2.ZERO)
	var say := g.add_node("action_print", Vector2(200, 0), {"text": "hello"})
	var setv := g.add_node("action_set_var", Vector2(400, 0), {"name": "speed", "value": "120"})
	var snd := g.add_node("action_play_sound", Vector2(600, 0), {"sound": "blip"})
	assert_true(g.connect_nodes(int(start.id), 0, int(say.id), 0))
	assert_true(g.connect_nodes(int(say.id), 0, int(setv.id), 0))
	assert_true(g.connect_nodes(int(setv.id), 0, int(snd.id), 0))

	var code := g.compile()
	assert_true(code.contains("function graph_on_start()"), code)
	assert_true(code.contains("print(\"hello\")"), code)
	assert_true(code.contains("speed = 120"), code)
	assert_true(code.contains("sfx(\"blip\")"), code)
	var i_print := code.find("print(\"hello\")")
	var i_set := code.find("speed = 120")
	var i_sfx := code.find("sfx(\"blip\")")
	assert_true(i_print >= 0 and i_print < i_set and i_set < i_sfx, "execution order")
	assert_true(code.contains("\nend\n"), "function closed")


func test_codegen_branch() -> void:
	var g := GraphModel.create("branchy")
	var start := g.add_node("event_on_start", Vector2.ZERO)
	var br := g.add_node("branch_if", Vector2(200, 0), {"condition": "score > 3"})
	var win := g.add_node("action_print", Vector2(400, 0), {"text": "win"})
	var lose := g.add_node("action_print", Vector2(400, 120), {"text": "lose"})
	assert_true(g.connect_nodes(int(start.id), 0, int(br.id), 0))
	assert_true(g.connect_nodes(int(br.id), 0, int(win.id), 0))
	assert_true(g.connect_nodes(int(br.id), 1, int(lose.id), 0))

	var code := g.compile()
	assert_true(code.contains("if score > 3 then"), code)
	assert_true(code.contains("else"), code)
	assert_true(code.contains("print(\"win\")"), code)
	assert_true(code.contains("print(\"lose\")"), code)
	var i_if := code.find("if score > 3 then")
	var i_win := code.find("print(\"win\")")
	var i_else := code.find("else")
	var i_lose := code.find("print(\"lose\")")
	assert_true(i_if < i_win and i_win < i_else and i_else < i_lose, "branch order")
	assert_true(code.contains("end\n"), "if closed")


func test_codegen_branch_without_else() -> void:
	var g := GraphModel.create("ifonly")
	var start := g.add_node("event_on_start", Vector2.ZERO)
	var br := g.add_node("branch_if", Vector2(200, 0), {"condition": "ready"})
	var yes := g.add_node("action_print", Vector2(400, 0), {"text": "yes"})
	g.connect_nodes(int(start.id), 0, int(br.id), 0)
	g.connect_nodes(int(br.id), 0, int(yes.id), 0)
	var code := g.compile()
	assert_true(code.contains("if ready then"), code)
	assert_false(code.contains("else"), code)


func test_codegen_multiple_events() -> void:
	var g := GraphModel.create("multi")
	var s1 := g.add_node("event_on_start", Vector2.ZERO)
	var s2 := g.add_node("event_on_start", Vector2(0, 200))
	var upd := g.add_node("event_on_update", Vector2(0, 400))
	var p1 := g.add_node("action_print", Vector2(200, 0), {"text": "one"})
	var p2 := g.add_node("action_print", Vector2(200, 200), {"text": "two"})
	var p3 := g.add_node("action_print", Vector2(200, 400), {"text": "tick"})
	g.connect_nodes(int(s1.id), 0, int(p1.id), 0)
	g.connect_nodes(int(s2.id), 0, int(p2.id), 0)
	g.connect_nodes(int(upd.id), 0, int(p3.id), 0)

	var report := g.compile_report()
	var functions: Array = report.functions
	assert_eq(functions.size(), 3)
	assert_true(functions.has("graph_on_start"))
	assert_true(functions.has("graph_on_start_2"))
	assert_true(functions.has("graph_on_update"))
	var code := String(report.code)
	assert_true(code.contains("function graph_on_update(dt)"), code)
	assert_eq(code.count("function graph_on_start"), 2)


func test_codegen_input_event_uses_btn() -> void:
	var g := GraphModel.create("input")
	var ev := g.add_node("event_on_input", Vector2.ZERO, {"key": "left"})
	var p := g.add_node("action_print", Vector2(200, 0), {"text": "left!"})
	g.connect_nodes(int(ev.id), 0, int(p.id), 0)
	var code := g.compile()
	assert_true(code.contains("function graph_on_input()"), code)
	assert_true(code.contains("if btn(\"left\") then"), code)


func test_codegen_math_feeds_branch_condition() -> void:
	var g := GraphModel.create("mathy")
	var start := g.add_node("event_on_start", Vector2.ZERO)
	var br := g.add_node("branch_if", Vector2(200, 0), {"condition": "false"})
	var math := g.add_node("math_op", Vector2(0, 200), {"a": "1", "b": "2", "op": "+"})
	var yes := g.add_node("action_print", Vector2(400, 0), {"text": "big"})
	g.connect_nodes(int(start.id), 0, int(br.id), 0)
	g.connect_nodes(int(math.id), 0, int(br.id), 1)
	g.connect_nodes(int(br.id), 0, int(yes.id), 0)
	var code := g.compile()
	assert_true(code.contains("if (1 + 2) then"), code)


func test_codegen_lua_node_and_escaping() -> void:
	var g := GraphModel.create("luacode")
	var start := g.add_node("event_on_start", Vector2.ZERO)
	var lua := g.add_node("call_lua", Vector2(200, 0), {"code": "local x = 1\nprint(\"q\\\"q\")"})
	g.connect_nodes(int(start.id), 0, int(lua.id), 0)
	var code := g.compile()
	assert_true(code.contains("local x = 1"), code)
	assert_true(code.contains("print(\"q\\\"q\")"), code)


func test_codegen_cycle_does_not_hang() -> void:
	var g := GraphModel.create("cycle")
	var a := g.add_node("action_print", Vector2.ZERO, {"text": "a"})
	var b := g.add_node("action_print", Vector2(200, 0), {"text": "b"})
	g.connect_nodes(int(a.id), 0, int(b.id), 0)
	g.connect_nodes(int(b.id), 0, int(a.id), 0)
	var code := g.compile()
	assert_true(code.contains("cycle"), code)


# --------------------------------------------------------------------------
# Connection validation
# --------------------------------------------------------------------------

func test_connection_validation() -> void:
	var g := GraphModel.create("valid")
	var start := g.add_node("event_on_start", Vector2.ZERO)
	var say := g.add_node("action_print", Vector2(200, 0))
	var br := g.add_node("branch_if", Vector2(400, 0))
	var m1 := g.add_node("math_op", Vector2(200, 200))
	var m2 := g.add_node("math_op", Vector2(200, 300))

	assert_true(g.validate_connection(int(start.id), 0, int(say.id), 0) == "")
	assert_true(g.connect_nodes(int(start.id), 0, int(say.id), 0))

	# Self loop.
	var self_msg := g.validate_connection(int(say.id), 0, int(say.id), 0)
	assert_true(self_msg.contains("itself"), self_msg)

	# Duplicate.
	var dup := g.validate_connection(int(start.id), 0, int(say.id), 0)
	assert_true(dup.contains("already"), dup)
	assert_false(g.connect_nodes(int(start.id), 0, int(say.id), 0))

	# Type mismatch: exec output into a value input.
	var mismatch := g.validate_connection(int(say.id), 0, int(br.id), 1)
	assert_true(mismatch.contains("types"), mismatch)

	# Missing port.
	var missing := g.validate_connection(int(say.id), 9, int(br.id), 0)
	assert_true(missing.contains("port"), missing)

	# Value input accepts one connection only.
	assert_true(g.connect_nodes(int(m1.id), 0, int(br.id), 1))
	var second := g.validate_connection(int(m2.id), 0, int(br.id), 1)
	assert_true(second.contains("already has"), second)

	# Exec input can merge several flows.
	assert_true(g.connect_nodes(int(start.id), 0, int(br.id), 0))
	assert_true(g.connect_nodes(int(say.id), 0, int(br.id), 0))


func test_connection_removal_and_node_delete() -> void:
	var g := GraphModel.create("cleanup")
	var a := g.add_node("event_on_start", Vector2.ZERO)
	var b := g.add_node("action_print", Vector2(200, 0))
	g.connect_nodes(int(a.id), 0, int(b.id), 0)
	assert_eq(g.connections.size(), 1)
	assert_true(g.disconnect_nodes(int(a.id), 0, int(b.id), 0))
	assert_eq(g.connections.size(), 0)
	g.connect_nodes(int(a.id), 0, int(b.id), 0)
	assert_true(g.remove_node(int(b.id)))
	assert_eq(g.connections.size(), 0)
	assert_eq(g.nodes.size(), 1)


# --------------------------------------------------------------------------
# Persistence through ProjectData
# --------------------------------------------------------------------------

func test_graph_roundtrip_through_project_data() -> void:
	var g := GraphModel.create("round_trip")
	var start := g.add_node("event_on_start", Vector2(40, 60))
	var br := g.add_node("branch_if", Vector2(240, 60), {"condition": "hp < 3"})
	var p := g.add_node("action_print", Vector2(440, 20), {"text": "low"})
	var snd := g.add_node("action_play_sound", Vector2(440, 160), {"sound": "jump"})
	g.connect_nodes(int(start.id), 0, int(br.id), 0)
	g.connect_nodes(int(br.id), 0, int(p.id), 0)
	g.connect_nodes(int(br.id), 1, int(snd.id), 0)

	var project := ProjectData.new()
	project.graphs[g.graph_id] = g.to_dict()
	var restored := ProjectData.new()
	assert_eq(restored.from_dict(project.to_dict()), OK)

	var g2 := GraphModel.from_dict("round_trip", restored.graphs["round_trip"])
	assert_eq(g2.nodes.size(), 4)
	assert_eq(g2.connections.size(), 3)
	var pos: Variant = g2.node_by_id(int(start.id)).pos
	assert_true(pos is Vector2, "positions decode back to Vector2")
	assert_eq(pos, Vector2(40, 60))
	assert_eq(g2.compile(), g.compile(), "codegen survives the roundtrip")


func test_demo_graph_loads_and_compiles() -> void:
	var p := ProjectData.new_demo()
	assert_true(p.graphs.has("on_start"))
	var g := GraphModel.from_dict("on_start", p.graphs["on_start"])
	assert_eq(g.nodes.size(), 4)
	assert_eq(g.connections.size(), 3)
	var code := g.compile()
	assert_true(code.contains("print(\"Hello from the graph!\")"), code)
	assert_true(code.contains("speed = 120"), code)
	assert_true(code.contains("sfx(\"blip\")"), code)
	assert_true(code.contains("function graph_on_start()"), code)


func test_legacy_node_type_alias() -> void:
	var g := GraphModel.from_dict("legacy", {
		"nodes": [{"id": 1, "type": "event_start", "pos": Vector2.ZERO, "props": {}}],
		"connections": [],
	})
	assert_eq(String(g.nodes[0].type), "event_on_start")
	assert_true(g.compile().contains("function graph_on_start()"))


func test_from_dict_rejects_bad_connections() -> void:
	var g := GraphModel.from_dict("bad", {
		"nodes": [
			{"id": 1, "type": "event_on_start", "pos": Vector2.ZERO, "props": {}},
			{"id": 2, "type": "action_print", "pos": Vector2.ZERO, "props": {}},
		],
		"connections": [
			{"from": 1, "from_port": 0, "to": 2, "to_port": 0},
			{"from": 1, "from_port": 0, "to": 2, "to_port": 0},
			{"from": 2, "from_port": 0, "to": 2, "to_port": 0},
			{"from": 1, "from_port": 0, "to": 99, "to_port": 0},
		],
	})
	assert_eq(g.connections.size(), 1)


# --------------------------------------------------------------------------
# Palette
# --------------------------------------------------------------------------

func test_palette_filtering() -> void:
	assert_true(GraphNodeDefs.filter("print").has("action_print"))
	assert_false(GraphNodeDefs.filter("print").has("call_lua"))
	assert_eq(GraphNodeDefs.filter("zzzzz").size(), 0)
	assert_eq(GraphNodeDefs.filter("", GraphNodeDefs.FAMILY_EVENT).size(), 3)
	assert_true(GraphNodeDefs.filter("SOUND").has("action_play_sound"), "case-insensitive")
	assert_true(GraphNodeDefs.filter("if").has("branch_if"))
	assert_true(GraphNodeDefs.filter("lua").has("call_lua"))
	assert_true(GraphNodeDefs.filter("event").size() >= 3, "family label searchable")


func test_palette_family_colors() -> void:
	assert_eq(GraphNodeDefs.family_color("event_on_start"), ThemeFactory.MINT)
	assert_eq(GraphNodeDefs.family_color("action_print"), ThemeFactory.CYAN)
	assert_eq(GraphNodeDefs.family_color("branch_if"), ThemeFactory.VIOLET)
	assert_eq(GraphNodeDefs.family_color("call_lua"), ThemeFactory.AMBER)


# --------------------------------------------------------------------------
# Export helpers
# --------------------------------------------------------------------------

func test_export_filename() -> void:
	assert_eq(GraphCodegen.export_filename("on_start"), "graph_on_start.lua")
	assert_eq(GraphCodegen.export_filename("My Graph!"), "graph_my_graph.lua")


func test_bridge_insert_is_idempotent() -> void:
	var main := "function start()\n  print(\"hi\")\nend\n"
	var once := GraphCodegen.insert_bridge(main, "logic", ["graph_on_start", "graph_on_update"])
	var twice := GraphCodegen.insert_bridge(once, "logic", ["graph_on_start", "graph_on_update"])
	assert_eq(once, twice)
	assert_eq(once.count(">>> EZCode graph bridge"), 1)
	assert_true(once.contains("graph_on_start()"), once)
	assert_true(once.contains("graph_on_update(dt)"), once)
	assert_true(once.contains("function start()"), "original code kept")


func test_bridge_without_functions_is_noop() -> void:
	var main := "print(1)\n"
	assert_eq(GraphCodegen.insert_bridge(main, "empty", []), main)


func test_lua_target_sanitizing() -> void:
	assert_eq(GraphCodegen.lua_target("score"), "score")
	assert_eq(GraphCodegen.lua_target("player.hp"), "player.hp")
	assert_eq(GraphCodegen.lua_target("end"), "_G[\"end\"]")
	assert_eq(GraphCodegen.lua_target("my var"), "_G[\"my var\"]")


# --------------------------------------------------------------------------
# Trace engine
# --------------------------------------------------------------------------

func test_trace_linear_chain() -> void:
	var g := GraphModel.create("trace_linear")
	var start := g.add_node("event_on_start", Vector2.ZERO)
	var p := g.add_node("action_print", Vector2(200, 0), {"text": "hi"})
	var s := g.add_node("action_set_var", Vector2(400, 0), {"name": "speed", "value": "120"})
	var snd := g.add_node("action_play_sound", Vector2(600, 0), {"sound": "blip"})
	g.connect_nodes(int(start.id), 0, int(p.id), 0)
	g.connect_nodes(int(p.id), 0, int(s.id), 0)
	g.connect_nodes(int(s.id), 0, int(snd.id), 0)

	var tr := GraphTrace.new()
	tr.build(g)
	assert_eq(tr.steps.size(), 4)
	assert_eq(tr.cursor, -1)
	assert_true(tr.step())
	assert_eq(int(tr.current_step().node_id), int(start.id))
	assert_eq(tr.current_step().kind, "event")
	tr.run_to_end()
	assert_true(tr.is_finished())
	assert_eq(String(tr.node_values[int(p.id)]), "hi")
	assert_eq(int(tr.variables["speed"]), 120)
	assert_eq(String(tr.node_values[int(snd.id)]), "sfx blip")


func test_trace_branch_uses_variable_state() -> void:
	var g := GraphModel.create("trace_branch")
	var start := g.add_node("event_on_start", Vector2.ZERO)
	var setv := g.add_node("action_set_var", Vector2(200, 0), {"name": "score", "value": "5"})
	var br := g.add_node("branch_if", Vector2(400, 0), {"condition": "score > 3"})
	var yes := g.add_node("action_print", Vector2(600, 0), {"text": "big"})
	var no := g.add_node("action_print", Vector2(600, 120), {"text": "small"})
	g.connect_nodes(int(start.id), 0, int(setv.id), 0)
	g.connect_nodes(int(setv.id), 0, int(br.id), 0)
	g.connect_nodes(int(br.id), 0, int(yes.id), 0)
	g.connect_nodes(int(br.id), 1, int(no.id), 0)

	var tr := GraphTrace.new()
	tr.build(g)
	tr.run_to_end()
	var branch_step := {}
	for s in tr.steps:
		if String(s.kind) == "branch":
			branch_step = s
	assert_true(not branch_step.is_empty())
	assert_true(String(branch_step.reason).contains("score > 3"), String(branch_step.reason))
	assert_true(String(branch_step.reason).contains("true"), String(branch_step.reason))
	assert_eq(String(tr.node_states[int(br.id)]), "branch_true")
	assert_eq(String(tr.node_values[int(yes.id)]), "big")
	assert_false(tr.node_values.has(int(no.id)), "untaken arm is not simulated")


func test_trace_branch_else_and_math_condition() -> void:
	var g := GraphModel.create("trace_math")
	var start := g.add_node("event_on_start", Vector2.ZERO)
	var m := g.add_node("math_op", Vector2(0, 200), {"a": "1", "b": "2", "op": "+"})
	var br := g.add_node("branch_if", Vector2(200, 0), {"condition": "false"})
	var yes := g.add_node("action_print", Vector2(400, 0), {"text": "yes"})
	var no := g.add_node("action_print", Vector2(400, 120), {"text": "no"})
	g.connect_nodes(int(start.id), 0, int(br.id), 0)
	g.connect_nodes(int(m.id), 0, int(br.id), 1)
	g.connect_nodes(int(br.id), 0, int(yes.id), 0)
	g.connect_nodes(int(br.id), 1, int(no.id), 0)

	var tr := GraphTrace.new()
	tr.build(g)
	tr.run_to_end()
	var branch_step := {}
	for s in tr.steps:
		if String(s.kind) == "branch":
			branch_step = s
	assert_true(String(branch_step.reason).contains("(1 + 2)"), String(branch_step.reason))
	assert_true(String(branch_step.reason).contains("true"), String(branch_step.reason))
	assert_eq(String(tr.node_values[int(yes.id)]), "yes")

	var g2 := GraphModel.create("trace_else")
	var s2 := g2.add_node("event_on_start", Vector2.ZERO)
	var b2 := g2.add_node("branch_if", Vector2(200, 0), {"condition": "1 > 2"})
	var y2 := g2.add_node("action_print", Vector2(400, 0), {"text": "y"})
	var n2 := g2.add_node("action_print", Vector2(400, 100), {"text": "n"})
	g2.connect_nodes(int(s2.id), 0, int(b2.id), 0)
	g2.connect_nodes(int(b2.id), 0, int(y2.id), 0)
	g2.connect_nodes(int(b2.id), 1, int(n2.id), 0)
	var tr2 := GraphTrace.new()
	tr2.build(g2)
	tr2.run_to_end()
	assert_eq(String(tr2.node_states[int(b2.id)]), "branch_false")
	assert_eq(String(tr2.node_values[int(n2.id)]), "n")
	assert_false(tr2.node_values.has(int(y2.id)))


func test_trace_multiple_events_in_order() -> void:
	var g := GraphModel.create("trace_events")
	var start := g.add_node("event_on_start", Vector2.ZERO)
	var upd := g.add_node("event_on_update", Vector2(0, 100))
	var inp := g.add_node("event_on_input", Vector2(0, 200), {"key": "a"})
	var p1 := g.add_node("action_print", Vector2(200, 0), {"text": "a"})
	var p2 := g.add_node("action_print", Vector2(200, 100), {"text": "b"})
	var p3 := g.add_node("action_print", Vector2(200, 200), {"text": "c"})
	g.connect_nodes(int(start.id), 0, int(p1.id), 0)
	g.connect_nodes(int(upd.id), 0, int(p2.id), 0)
	g.connect_nodes(int(inp.id), 0, int(p3.id), 0)
	var tr := GraphTrace.new()
	tr.build(g)
	var event_ids := []
	for s in tr.steps:
		if String(s.kind) == "event":
			event_ids.append(int(s.node_id))
	assert_eq(event_ids, [int(start.id), int(upd.id), int(inp.id)])
	tr.run_to_end()
	assert_eq(String(tr.node_values[int(p3.id)]), "c")


func test_trace_cycle_is_stopped() -> void:
	var g := GraphModel.create("trace_cycle")
	var ev := g.add_node("event_on_start", Vector2.ZERO)
	var a := g.add_node("action_print", Vector2(200, 0), {"text": "a"})
	var b := g.add_node("action_print", Vector2(400, 0), {"text": "b"})
	g.connect_nodes(int(ev.id), 0, int(a.id), 0)
	g.connect_nodes(int(a.id), 0, int(b.id), 0)
	g.connect_nodes(int(b.id), 0, int(a.id), 0)
	var tr := GraphTrace.new()
	tr.build(g)
	tr.run_to_end()
	var saw_cycle := false
	for s in tr.steps:
		if String(s.kind) == "error" and String(s.detail).contains("Cycle"):
			saw_cycle = true
	assert_true(saw_cycle, "cycle step recorded")
	assert_true(tr.steps.size() < 12, "cycle does not explode")


func test_trace_reset() -> void:
	var g := GraphModel.create("trace_reset")
	var ev := g.add_node("event_on_start", Vector2.ZERO)
	var p := g.add_node("action_print", Vector2(200, 0), {"text": "x"})
	g.connect_nodes(int(ev.id), 0, int(p.id), 0)
	var tr := GraphTrace.new()
	tr.build(g)
	tr.step()
	tr.step()
	assert_eq(tr.cursor, 1)
	tr.reset()
	assert_eq(tr.cursor, -1)
	assert_eq(tr.node_values.size(), 0)
	assert_eq(tr.variables.size(), 0)


# --------------------------------------------------------------------------
# Validation
# --------------------------------------------------------------------------

func _codes(issues: Array) -> Array:
	var out := []
	for i in issues:
		out.append(String(i.code))
	return out


func test_validation_demo_graph_is_clean() -> void:
	var g := GraphModel.from_dict("on_start", ProjectData.new_demo().graphs["on_start"])
	var issues := GraphValidation.validate(g)
	assert_eq(issues.size(), 0, str(issues))
	assert_eq(GraphValidation.summarize(issues), "Graph OK")


func test_validation_unreachable_and_empty_props() -> void:
	var g := GraphModel.create("validation_bad")
	g.add_node("event_on_start", Vector2.ZERO)
	var dead := g.add_node("action_print", Vector2(200, 0), {"text": ""})
	var issues := GraphValidation.validate(g)
	var codes := _codes(issues)
	assert_true(codes.has("unreachable"), str(codes))
	assert_true(codes.has("empty_prop"), str(codes))
	var mine: Array = GraphValidation.node_issues(issues, int(dead.id))
	assert_true(mine.size() >= 2, str(mine))
	assert_true(GraphValidation.node_marker(mine).begins_with("✕"), GraphValidation.node_marker(mine))


func test_validation_cycle() -> void:
	var g := GraphModel.create("validation_cycle")
	var ev := g.add_node("event_on_start", Vector2.ZERO)
	var a := g.add_node("action_print", Vector2(200, 0), {"text": "a"})
	var b := g.add_node("action_print", Vector2(400, 0), {"text": "b"})
	g.connect_nodes(int(ev.id), 0, int(a.id), 0)
	g.connect_nodes(int(a.id), 0, int(b.id), 0)
	g.connect_nodes(int(b.id), 0, int(a.id), 0)
	var issues := GraphValidation.validate(g)
	assert_true(_codes(issues).has("cycle"), str(_codes(issues)))
	assert_true(GraphValidation.has_errors(issues))


func test_validation_invalid_connection() -> void:
	var g := GraphModel.create("validation_conn")
	var ev := g.add_node("event_on_start", Vector2.ZERO)
	var p := g.add_node("action_print", Vector2(200, 0))
	var br := g.add_node("branch_if", Vector2(400, 0))
	g.connect_nodes(int(ev.id), 0, int(p.id), 0)
	g.connections.append({"from": int(p.id), "from_port": 7, "to": int(br.id), "to_port": 0})
	g.connections.append({"from": int(ev.id), "from_port": 0, "to": int(p.id), "to_port": 0})
	g.connections.append({"from": int(p.id), "from_port": 0, "to": int(br.id), "to_port": 1})
	var codes := _codes(GraphValidation.validate(g))
	assert_true(codes.has("invalid_connection"), str(codes))
	assert_true(codes.has("duplicate"), str(codes))
	assert_true(codes.has("type_mismatch"), str(codes))


func test_validation_no_event_and_dead_event() -> void:
	var g := GraphModel.create("validation_events")
	g.add_node("action_print", Vector2.ZERO, {"text": "orphan"})
	var codes := _codes(GraphValidation.validate(g))
	assert_true(codes.has("no_event"), str(codes))
	assert_true(codes.has("unreachable"), str(codes))

	var g2 := GraphModel.create("validation_dead")
	g2.add_node("event_on_start", Vector2.ZERO)
	var codes2 := _codes(GraphValidation.validate(g2))
	assert_true(codes2.has("dead_event"), str(codes2))

