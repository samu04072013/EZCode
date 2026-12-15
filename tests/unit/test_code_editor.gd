extends TestCase
## P2 - Lua code editor: highlighter lexer, suggestion building,
## on-screen keyboard model and immediate-mode REPL state.


# --------------------------------------------------------------------------
# Helpers
# --------------------------------------------------------------------------

func _token_map(line: String, state: Dictionary = {}) -> Dictionary:
	var out := {}
	var res := LuaHighlighter.classify_line(line, state)
	for t in res["tokens"]:
		var text := line.substr(int(t["start"]), int(t["length"]))
		if not out.has(text):
			out[text] = String(t["type"])
	return out


func _labels(entries: Array) -> Array:
	var out := []
	for e in entries:
		out.append(String(e["label"]))
	return out


# --------------------------------------------------------------------------
# Syntax highlighter
# --------------------------------------------------------------------------

func test_highlighter_keywords_numbers_and_operators() -> void:
	var m := _token_map("local x = 42 + 7")
	assert_eq(m.get("local"), "keyword")
	assert_eq(m.get("42"), "number")
	assert_eq(m.get("7"), "number")
	assert_eq(m.get("+"), "operator")
	assert_eq(m.get("="), "operator")


func test_highlighter_strings_comments_and_api() -> void:
	var m := _token_map('print("hello") -- draw it')
	assert_eq(m.get("print"), "api")
	assert_eq(m.get("\"hello\""), "string")
	assert_eq(m.get("-- draw it"), "comment")

	var m2 := _token_map("local s = 'a\\'b'")
	assert_eq(m2.get("'a\\'b'"), "string")


func test_highlighter_function_names_and_builtins() -> void:
	var m := _token_map("function update(dt)")
	assert_eq(m.get("function"), "keyword")
	assert_eq(m.get("update"), "function")

	var m2 := _token_map("for k, v in pairs(t) do")
	assert_eq(m2.get("for"), "keyword")
	assert_eq(m2.get("pairs"), "builtin")
	assert_eq(m2.get("t"), "ident")

	var m3 := _token_map("rectfill(1, 2, 3, 4, 6)")
	assert_eq(m3.get("rectfill"), "api")


func test_highlighter_numbers_hex_and_exponent() -> void:
	var m := _token_map("x = 0x1F")
	assert_eq(m.get("0x1F"), "number")
	var m2 := _token_map("y = 1.5e-3")
	assert_eq(m2.get("1.5e-3"), "number")


func test_highlighter_multiline_comment_state() -> void:
	var r1 := LuaHighlighter.classify_line("--[[ note")
	assert_eq(int(r1["state"]["long_level"]), 0)
	assert_eq(String(r1["state"]["long_kind"]), "comment")

	var r2 := LuaHighlighter.classify_line("still here ]] local y = 1", r1["state"])
	assert_eq(int(r2["state"]["long_level"]), -1)
	var first: Dictionary = r2["tokens"][0]
	assert_eq(String(first["type"]), "comment")
	assert_eq(int(first["length"]), "still here ]]".length())
	var m := _token_map("still here ]] local y = 1", r1["state"])
	assert_eq(m.get("local"), "keyword")


func test_highlighter_multiline_string_state() -> void:
	var r1 := LuaHighlighter.classify_line("s = [[hello")
	assert_eq(String(r1["state"]["long_kind"]), "string")
	assert_eq(int(r1["state"]["long_level"]), 0)
	var r2 := LuaHighlighter.classify_line("world]] print(s)", r1["state"])
	assert_eq(int(r2["state"]["long_level"]), -1)
	var m := _token_map("world]] print(s)", r1["state"])
	assert_eq(m.get("world]]"), "string")
	assert_eq(m.get("print"), "api")


func test_highlighter_type_at() -> void:
	var text := "local x = 42\nprint(x)"
	assert_eq(LuaHighlighter.type_at(text, 0), "keyword")
	assert_eq(LuaHighlighter.type_at(text, 10), "number")
	assert_eq(LuaHighlighter.type_at(text, 14), "api")


# --------------------------------------------------------------------------
# Suggestions
# --------------------------------------------------------------------------

func test_suggestion_prefix_and_word_range() -> void:
	assert_eq(LuaSuggestions.prefix_at("local pri", 9), "pri")
	assert_eq(LuaSuggestions.prefix_at("local pri", 6), "")
	assert_eq(LuaSuggestions.prefix_at("local pri", 8), "pr")
	assert_eq(LuaSuggestions.word_range("local pri", 8), Vector2i(6, 9))
	assert_eq(LuaSuggestions.prefix_at("x = math.fl", 12), "fl")


func test_suggestion_project_functions() -> void:
	var scripts := {
		"main.lua": "function foo()\nend\nlocal function bar()\nend\nbaz = function() end\n",
		"lib/util.lua": "function M.helper() end\n",
	}
	var fns := LuaSuggestions.project_functions(scripts)
	assert_true(fns.has("foo"))
	assert_true(fns.has("bar"))
	assert_true(fns.has("baz"))
	assert_true(fns.has("M.helper"))
	assert_false(fns.has("end"))


func test_suggestion_build_filters_sorts_and_dedupes() -> void:
	var scripts := {"main.lua": "function print_score() end\nlocal function prx() end"}
	var entries := LuaSuggestions.build("pr", scripts)
	var labels := _labels(entries)
	assert_true(labels.has("print"))
	assert_true(labels.has("print_score"))
	assert_true(labels.has("prx"))
	assert_false(labels.has("pairs"))
	assert_eq(labels.count("print"), 1)
	assert_eq(String(entries[0]["label"]), "print")
	assert_eq(String(entries[0]["kind"]), "api")
	assert_true(bool(entries[0]["callable"]))


func test_suggestion_build_empty_prefix_and_limit() -> void:
	var all_entries := LuaSuggestions.build("", {}, [], 6)
	assert_eq(all_entries.size(), 6)
	var one := LuaSuggestions.build("zzz")
	assert_eq(one.size(), 0)


func test_suggestion_buffer_words() -> void:
	var words := LuaSuggestions.buffer_words("score = score + 1\nprint(score)\nif x then end")
	assert_eq(String(words[0]), "score")
	assert_true(words.has("print"))
	assert_false(words.has("then"))
	assert_false(words.has("end"))


# --------------------------------------------------------------------------
# Inline help
# --------------------------------------------------------------------------

func test_help_lookup() -> void:
	assert_true(LuaHelp.has("print"))
	assert_true(LuaHelp.has("rectfill"))
	assert_true(LuaHelp.has("math.floor"))
	assert_false(LuaHelp.has("definitely_not_an_api"))
	var e := LuaHelp.lookup("print")
	assert_true(String(e.get("sig", "")).begins_with("print("))
	assert_true(String(e.get("line", "")).length() > 0)


func test_help_word_at_caret() -> void:
	var line := "local x = math.floor(1.5)"
	assert_eq(LuaHelp.word_at(line, 16), "math.floor")
	assert_eq(LuaHelp.word_at(line, 10), "math.floor")
	assert_eq(LuaHelp.word_at("", 0), "")


# --------------------------------------------------------------------------
# Virtual keyboard model
# --------------------------------------------------------------------------

func test_vk_navigation_and_bounds() -> void:
	var m := VKModel.new()
	assert_eq(m.current_key(), "q")
	assert_true(m.move(1, 0))
	assert_eq(m.current_key(), "w")
	assert_true(m.move(0, 1))
	assert_eq(m.current_key(), "s")
	assert_true(m.move(-1, 0))
	assert_eq(m.current_key(), "a")
	assert_false(m.move(-1, 0))
	assert_eq(m.current_key(), "a")
	assert_true(m.move(0, -1))
	assert_eq(m.current_key(), "q")
	assert_false(m.move(0, -1))


func test_vk_layers_wrap() -> void:
	var m := VKModel.new()
	assert_eq(m.layer_name(), "ABC")
	m.switch_layer(1)
	assert_eq(m.layer_name(), "123")
	assert_eq(m.current_key(), "1")
	m.switch_layer(-2)
	assert_eq(m.layer_name(), "Snip")
	assert_eq(m.layer_kind(), "snippets")
	m.switch_layer(1)
	assert_eq(m.layer_name(), "ABC")


func test_vk_layers_order() -> void:
	var m := VKModel.new()
	assert_eq(m.layer_count(), 5)
	var names := []
	for i in m.layer_count():
		m.set_layer(i)
		names.append(m.layer_name())
	assert_eq(names, ["ABC", "123", "#+=", "Lua", "Snip"])
	m.set_layer(3)
	assert_eq(m.layer_kind(), "text")
	m.set_layer(4)
	assert_eq(m.layer_kind(), "snippets")


func test_vk_keyword_layer_types_keywords_and_operators() -> void:
	var m := VKModel.new()
	m.set_layer(3)
	var k := m.find_key("if")
	assert_true(k.x >= 0)
	m.set_cursor(k.x, k.y)
	var res := m.activate()
	assert_eq(String(res["type"]), "text")
	assert_eq(String(res["text"]), "if")
	var op := m.find_key("==")
	assert_true(op.x >= 0)
	m.set_cursor(op.x, op.y)
	assert_eq(String(m.activate()["text"]), "==")
	var plus := m.find_key("+")
	assert_true(plus.x >= 0)
	m.set_cursor(plus.x, plus.y)
	assert_eq(String(m.activate()["text"]), "+")


func test_vk_shift_one_shot() -> void:
	var m := VKModel.new()
	var shift := m.find_key("@shift")
	m.set_cursor(shift.x, shift.y)
	var res := m.activate()
	assert_eq(String(res["type"]), "action")
	assert_eq(String(res["action"]), "shift")
	assert_true(m.shift)

	var a := m.find_key("a")
	m.set_cursor(a.x, a.y)
	var typed := m.activate()
	assert_eq(String(typed["type"]), "text")
	assert_eq(String(typed["text"]), "A")
	assert_false(m.shift)

	var again := m.activate()
	assert_eq(String(again["text"]), "a")


func test_vk_actions_and_snippets() -> void:
	var m := VKModel.new()
	var space := m.find_key("@space")
	m.set_cursor(space.x, space.y)
	assert_eq(String(m.activate()["action"]), "space")

	m.set_layer(4)
	var fn_key := m.find_key("function")
	assert_true(fn_key.x >= 0)
	m.set_cursor(fn_key.x, fn_key.y)
	var res := m.activate()
	assert_eq(String(res["type"]), "snippet")
	assert_true(String(res["text"]).contains("function"))
	assert_true(String(res["text"]).contains("end"))


func test_vk_snippet_set_covers_required_menu() -> void:
	for name in ["function", "if", "for", "local", "print"]:
		assert_true(LuaSuggestions.SNIPPETS.has(name), name)


# --------------------------------------------------------------------------
# Immediate-mode REPL
# --------------------------------------------------------------------------

func test_repl_history_navigation() -> void:
	var r := ReplModel.new()
	r.remember("print(1)")
	r.remember("print(2)")
	assert_eq(r.prev(), "print(2)")
	assert_eq(r.prev(), "print(1)")
	assert_eq(r.prev(), "print(1)")
	assert_eq(r.next(), "print(2)")
	assert_eq(r.next(), "")
	r.remember("print(2)")
	assert_eq(r.history.size(), 2)
	r.remember("   ")
	assert_eq(r.history.size(), 2)


func test_repl_history_cap() -> void:
	var r := ReplModel.new()
	for i in ReplModel.MAX_HISTORY + 10:
		r.remember("cmd %d" % i)
	assert_eq(r.history.size(), ReplModel.MAX_HISTORY)
	assert_eq(r.prev(), "cmd %d" % (ReplModel.MAX_HISTORY + 9))


func test_repl_format_result() -> void:
	var a := ReplModel.format_result({"ok": true, "error": "", "output": ["hello", "world"]})
	assert_eq(a["ok"], true)
	assert_eq(a["text"], "hello  world")
	var b := ReplModel.format_result({"ok": false, "error": "boom", "output": []})
	assert_eq(b["ok"], false)
	assert_eq(b["text"], "boom")
	var c := ReplModel.format_result({"ok": true, "error": "", "output": []})
	assert_eq(c["text"], "ok")
