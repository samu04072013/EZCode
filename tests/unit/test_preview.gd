extends TestCase
## P6 preview tests: runner state machine, draw-command buffer, hot reload
## hashing, palette mapping, game API surface and the graph compiler.
## Headless-safe: everything under test is RefCounted and the LuaHost is a
## local fake, so no window, autoload or native extension is needed.

const Runner := preload("res://src/preview/preview_runner.gd")
const DrawBuffer := preload("res://src/preview/draw_buffer.gd")
const GameAPI := preload("res://src/preview/game_api.gd")
const GraphCompiler := preload("res://src/preview/graph_compiler.gd")
const CanvasNode := preload("res://src/preview/game_canvas.gd")
const LogModel := preload("res://src/preview/log_model.gd")
const Style := preload("res://src/preview/preview_style.gd")
const Players := preload("res://src/preview/players.gd")
const Boot := preload("res://src/preview/preview_boot.gd")


## Minimal LuaHost stand-in that records the calls the runner makes.
class FakeLua extends LuaHost:
	var started := 0
	var stopped := 0
	var resets := 0
	var frames := 0
	var last_dt := -1.0
	var start_function_calls := 0
	var run_calls: Array[String] = []
	var error_on_run := ""
	var error_line := 0

	func _init() -> void:
		available = true

	func start(_api: Dictionary = {}) -> void:
		started += 1

	func stop() -> void:
		stopped += 1

	func reset(api: Dictionary = {}) -> void:
		resets += 1
		super.reset(api)

	func run_source(_source: String, script_name := "main.lua") -> Dictionary:
		run_calls.append(script_name)
		if error_on_run == script_name:
			return {"ok": false, "error": "%s:%d: boom" % [script_name, error_line], "output": []}
		return {"ok": true, "error": "", "output": []}

	func call_function(name: String, _args: Array = []) -> Dictionary:
		if name == "start":
			start_function_calls += 1
		return {"ok": true}

	func has_function(name: String) -> bool:
		return name == "start"

	func frame(dt: float) -> void:
		frames += 1
		last_dt = dt


func _make_runner(host: LuaHost = null, sources = null):
	var lua: LuaHost = host if host != null else FakeLua.new()
	var src: Dictionary = sources if sources != null else {"main.lua": "print('hi')"}
	var runner = Runner.new(lua)
	runner.source_provider = func() -> Dictionary: return src
	runner.api_provider = func() -> Dictionary: return {}
	return runner


# --------------------------------------------------------------------------
# Runner state machine
# --------------------------------------------------------------------------

func test_runner_start_stop_state_machine() -> void:
	var lua := FakeLua.new()
	var runner = _make_runner(lua)
	runner.call_start_function = true
	assert_eq(runner.state, Runner.STATE_IDLE)
	assert_true(runner.start())
	assert_eq(runner.state, Runner.STATE_RUNNING)
	assert_eq(lua.started, 1)
	assert_eq(lua.run_calls.size(), 1)
	assert_eq(lua.run_calls[0], "main.lua")
	assert_eq(lua.start_function_calls, 1)
	runner.stop()
	assert_eq(runner.state, Runner.STATE_IDLE)
	assert_gt(float(lua.stopped), 0.0)


func test_runner_leaves_start_to_frame_by_default() -> void:
	# A full LuaHost runs start() on the first frame; the runner must not
	# call it a second time.
	var lua := FakeLua.new()
	var runner = _make_runner(lua)
	assert_false(runner.call_start_function)
	assert_true(runner.start())
	assert_eq(lua.start_function_calls, 0)
	assert_eq(lua.started, 1)


func test_runner_pause_resume_step() -> void:
	var lua := FakeLua.new()
	var runner = _make_runner(lua)
	assert_true(runner.start())
	var frames := lua.frames
	runner.pause()
	assert_eq(runner.state, Runner.STATE_PAUSED)
	runner.tick(Runner.FRAME_STEP)
	assert_eq(lua.frames, frames, "tick must not advance a paused game")
	assert_true(runner.step())
	assert_eq(lua.frames, frames + 1)
	assert_eq(lua.last_dt, Runner.FRAME_STEP)
	runner.resume()
	assert_eq(runner.state, Runner.STATE_RUNNING)
	assert_false(runner.step(), "step only works while paused")
	runner.tick(Runner.FRAME_STEP)
	assert_eq(lua.frames, frames + 2)


func test_runner_offline_is_graceful() -> void:
	var lua := FakeLua.new()
	lua.available = false
	var runner = _make_runner(lua)
	var errors: Array = []
	runner.error_reported.connect(func(message: String, _line: int) -> void: errors.append(message))
	assert_false(runner.start())
	assert_true(runner.offline)
	assert_eq(runner.state, Runner.STATE_IDLE)
	assert_eq(lua.started, 0)
	assert_eq(errors.size(), 1)
	assert_true(String(errors[0]).to_lower().contains("offline"))


func test_runner_reports_script_error() -> void:
	var lua := FakeLua.new()
	lua.error_on_run = "main.lua"
	lua.error_line = 7
	var runner = _make_runner(lua)
	assert_false(runner.start())
	assert_eq(runner.state, Runner.STATE_ERROR)
	assert_true(runner.has_error())
	assert_eq(runner.last_error_line, 7)
	assert_true(runner.last_error.contains("boom"))


func test_runner_catches_runtime_error_signal() -> void:
	var lua := FakeLua.new()
	var runner = _make_runner(lua)
	assert_true(runner.start())
	lua.runtime_error.emit("attempt to index nil", 12)
	assert_eq(runner.state, Runner.STATE_ERROR)
	assert_eq(runner.last_error, "attempt to index nil")
	assert_eq(runner.last_error_line, 12)
	runner.dispose()


func test_runner_runs_libraries_before_entry() -> void:
	var lua := FakeLua.new()
	var sources := {"main.lua": "print(1)", "lib/util.lua": "x = 1", "aaa.lua": "y = 2"}
	var runner = _make_runner(lua, sources)
	assert_true(runner.start())
	assert_eq(lua.run_calls.size(), 3)
	assert_eq(lua.run_calls[0], "aaa.lua")
	assert_eq(lua.run_calls[2], "main.lua")


func test_runner_stats_shape() -> void:
	var lua := FakeLua.new()
	var runner = _make_runner(lua)
	assert_true(runner.start())
	runner.tick()
	var st: Dictionary = runner.stats()
	for key in ["fps", "frame_ms", "lua_ms", "memory_kb", "frames", "reloads", "last_reload_ms"]:
		assert_true(st.has(key), "stats missing %s" % key)
	assert_eq(int(st["frames"]), 1)
	assert_gt(float(st["fps"]), 0.0)


# --------------------------------------------------------------------------
# Hot reload
# --------------------------------------------------------------------------

func test_scripts_hash_detects_changes() -> void:
	var a := {"main.lua": "print(1)", "lib.lua": "x = 1"}
	var b := {"lib.lua": "x = 1", "main.lua": "print(1)"}
	assert_eq(Runner.scripts_hash(a), Runner.scripts_hash(b), "hash must be order independent")
	b["main.lua"] = "print(2)"
	assert_ne(Runner.scripts_hash(a), Runner.scripts_hash(b))
	assert_eq(Runner.scripts_hash({}), Runner.scripts_hash({}))


func test_hot_reload_restarts_once_per_change() -> void:
	var lua := FakeLua.new()
	var sources := {"main.lua": "print(1)"}
	var runner = _make_runner(lua, sources)
	assert_true(runner.start())
	assert_false(runner.check_hot_reload(sources), "unchanged scripts must not reload")
	sources["main.lua"] = "print(2)"
	assert_true(runner.check_hot_reload(sources))
	assert_eq(runner.reload_count, 1)
	assert_eq(lua.resets, 1)
	assert_false(runner.check_hot_reload(sources), "hash is refreshed after a reload")
	sources["main.lua"] = "print(3)"
	assert_true(runner.check_hot_reload(sources))
	assert_eq(runner.reload_count, 2)


func test_hot_reload_manual_mode_needs_user() -> void:
	var lua := FakeLua.new()
	var sources := {"main.lua": "print(1)"}
	var runner = _make_runner(lua, sources)
	assert_true(runner.start())
	runner.manual_reload = true
	sources["main.lua"] = "print(2)"
	assert_false(runner.check_hot_reload(sources), "soft reload mode waits for the user")
	assert_eq(runner.reload_count, 0)
	assert_true(runner.check_hot_reload(sources, true), "forced reload applies the change")
	assert_eq(runner.reload_count, 1)


# --------------------------------------------------------------------------
# Draw buffer + palette
# --------------------------------------------------------------------------

func test_draw_buffer_records_commands() -> void:
	var buf = DrawBuffer.new()
	buf.cls(1)
	buf.rectfill(10, 20, -30, 40, 6)
	buf.circfill(5, 5, 3, 11)
	buf.print_text("HI", 2, 3, 5)
	buf.spr("ball", 1, 2)
	assert_eq(buf.commands.size(), 5)
	assert_eq(buf.count("rectfill"), 1)
	assert_eq(String(buf.commands[0]["cmd"]), "cls")
	var rect: Dictionary = buf.commands[1]
	assert_eq(float(rect["x"]), -20.0, "negative width normalizes the origin")
	assert_eq(float(rect["w"]), 30.0)


func test_draw_buffer_cls_resets_frame() -> void:
	var buf = DrawBuffer.new()
	buf.rectfill(0, 0, 4, 4, 5)
	buf.rectfill(0, 0, 4, 4, 5)
	buf.cls(2)
	assert_eq(buf.commands.size(), 1)
	buf.rectfill(1, 1, 2, 2, 3)
	assert_eq(buf.commands.size(), 2)


func test_draw_buffer_is_capped() -> void:
	var buf = DrawBuffer.new()
	for i in DrawBuffer.MAX_COMMANDS + 25:
		buf.rectfill(0, 0, 1, 1, 5)
	assert_eq(buf.commands.size(), DrawBuffer.MAX_COMMANDS)
	assert_gt(float(buf.dropped), 0.0)


func test_palette_mapping() -> void:
	assert_eq(DrawBuffer.default_color(6), ProjectData.DEFAULT_PALETTE[6])
	assert_eq(DrawBuffer.default_color(0).a, 0.0, "index 0 is transparent")
	assert_eq(DrawBuffer.default_color(16), ProjectData.DEFAULT_PALETTE[0], "indices wrap")
	assert_eq(DrawBuffer.default_color(-1), ProjectData.DEFAULT_PALETTE[15])
	var buf = DrawBuffer.new()
	assert_eq(buf.palette_color(11), ProjectData.DEFAULT_PALETTE[11])
	assert_eq(buf.palette_color(0), ProjectData.DEFAULT_PALETTE[0])


# --------------------------------------------------------------------------
# Game API
# --------------------------------------------------------------------------

func test_game_api_exposes_contract() -> void:
	var buf = DrawBuffer.new()
	var api = GameAPI.new(buf, ProjectData.new_demo(), null)
	var funcs: Dictionary = api.build_api()
	for name in ["print", "cls", "rectfill", "circfill", "spr", "sprite", "sfx", "btn", "key", "time"]:
		assert_true(funcs.has(name), "missing %s" % name)
	funcs["cls"].call(1)
	funcs["rectfill"].call(2, 3, 4, 5, 6)
	funcs["circfill"].call(10, 10, 4, 11)
	funcs["spr"].call("ball", 8, 8)
	assert_eq(buf.count("cls"), 1)
	assert_eq(buf.count("rectfill"), 1)
	assert_eq(buf.count("circfill"), 1)
	assert_eq(buf.count("spr"), 1)


func test_game_api_print_cursor() -> void:
	var buf = DrawBuffer.new()
	var api = GameAPI.new(buf, null, null)
	var funcs: Dictionary = api.build_api()
	funcs["print"].call("A")
	funcs["print"].call("B")
	funcs["print"].call("C", 100, 200, 5)
	funcs["print"].call("D")
	assert_eq(buf.commands.size(), 4)
	assert_eq(float(buf.commands[1]["y"]), float(buf.commands[0]["y"]) + GameAPI.FONT_LINE)
	assert_eq(float(buf.commands[2]["x"]), 100.0)
	assert_eq(float(buf.commands[3]["y"]), float(buf.commands[1]["y"]) + GameAPI.FONT_LINE,
			"explicit coordinates do not move the cursor")
	funcs["cls"].call(1)
	funcs["print"].call("E")
	var last: Dictionary = buf.commands[buf.commands.size() - 1]
	assert_eq(float(last["y"]), 0.0, "cls resets the print cursor")


func test_game_api_input_and_time_are_headless_safe() -> void:
	var buf = DrawBuffer.new()
	var api = GameAPI.new(buf, null, null)
	var funcs: Dictionary = api.build_api()
	assert_eq(funcs["btn"].call("left"), Vector2.ZERO)
	assert_false(funcs["btn"].call("a"))
	assert_false(funcs["key"].call("space"))
	assert_false(funcs["key"].call("not-a-key"))
	assert_true(float(funcs["time"].call()) >= 0.0)


# --------------------------------------------------------------------------
# Graph compiler
# --------------------------------------------------------------------------

func test_graph_compiler_emits_lua() -> void:
	var graph := {
		"nodes": [
			{"id": 1, "type": "event_start", "pos": Vector2.ZERO, "props": {}},
			{"id": 2, "type": "action_print", "pos": Vector2.ZERO, "props": {"message": "Hello"}},
			{"id": 3, "type": "action_set_var", "pos": Vector2.ZERO, "props": {"name": "speed", "value": "120"}},
		],
		"connections": [
			{"from": 1, "from_port": 0, "to": 2, "to_port": 0},
			{"from": 1, "from_port": 0, "to": 3, "to_port": 0},
		],
	}
	var code: String = GraphCompiler.compile(graph, "on_start")
	assert_true(code.contains("print(\"Hello\")"), code)
	assert_true(code.contains("speed = 120"), code)
	assert_true(code.contains("on_start"), code)
	assert_eq(GraphCompiler.compile({"nodes": [], "connections": []}, "empty"), "")


func test_graph_compiler_guards_cycles() -> void:
	var graph := {
		"nodes": [
			{"id": 1, "type": "event_start", "props": {}},
			{"id": 2, "type": "action_print", "props": {"message": "x"}},
		],
		"connections": [
			{"from": 1, "to": 2},
			{"from": 2, "to": 2},
		],
	}
	var code: String = GraphCompiler.compile(graph, "loop")
	assert_true(code.contains("max depth"), "cycle should be cut")
	assert_true(code.length() < 20000)


# --------------------------------------------------------------------------
# Canvas scaling (720p / 1080p / 4K output)
# --------------------------------------------------------------------------

func test_canvas_integer_scaling_and_zoom() -> void:
	var canvas = CanvasNode.new()
	canvas.size = Vector2(1280, 720)
	assert_eq(canvas.scale_factor(), 2, "720p viewport fits 640x360 twice")
	canvas.size = Vector2(1920, 1080)
	assert_eq(canvas.scale_factor(), 3, "1080p viewport fits 640x360 three times")
	canvas.size = Vector2(3840, 2160)
	assert_eq(canvas.scale_factor(), 6, "4K viewport fits 640x360 six times")
	canvas.size = Vector2(800, 500)
	assert_eq(canvas.scale_factor(), 1)
	canvas.fixed_scale = 4
	assert_eq(canvas.scale_factor(), 4, "explicit 4x zoom wins over auto-fit")
	canvas.free()


# --------------------------------------------------------------------------
# Log model (severity colors, cap, source context for jump-to-error)
# --------------------------------------------------------------------------

func test_log_model_severities() -> void:
	var log = LogModel.new()
	log.add("info", "hello")
	log.add("out", "printed")
	log.add("warn", "careful")
	log.add("error", "boom", "stack", "main.lua", 12)
	assert_eq(log.count(), 4)
	assert_eq(log.count_of("error"), 1)
	assert_true(log.has_error())
	assert_eq(String(log.last_error()["script"]), "main.lua")
	assert_eq(int(log.last_error()["line"]), 12)
	assert_ne(LogModel.severity_color("error"), LogModel.severity_color("info"))
	assert_eq(LogModel.severity_tag("error"), "x")
	assert_eq(LogModel.severity_label("warn"), "WARN")
	log.clear()
	assert_eq(log.count(), 0)
	assert_false(log.has_error())


func test_log_model_caps_entries() -> void:
	var log = LogModel.new()
	log.max_entries = 5
	for i in 8:
		log.add("out", "line %d" % i)
	assert_eq(log.count(), 5)
	assert_eq(String(log.entry_at(4)["text"]), "line 7")
	assert_eq(String(log.entry_at(0)["text"]), "line 3", "oldest lines are dropped")


func test_source_context_window() -> void:
	var scripts := {"main.lua": "line1\nline2\nline3\nline4\nline5\nline6"}
	var ctx: Array = LogModel.source_context(scripts, "main.lua", 3, 1)
	assert_eq(ctx.size(), 3)
	assert_eq(int(ctx[0]["number"]), 2)
	assert_eq(int(ctx[1]["number"]), 3)
	assert_true(bool(ctx[1]["is_error"]))
	assert_false(bool(ctx[0]["is_error"]))
	var head: Array = LogModel.source_context(scripts, "main.lua", 1, 2)
	assert_eq(int(head[0]["number"]), 1, "window clamps at the start")
	assert_eq(head.size(), 3)
	var tail: Array = LogModel.source_context(scripts, "main.lua", 6, 2)
	assert_eq(int(tail[tail.size() - 1]["number"]), 6, "window clamps at the end")
	assert_eq(LogModel.source_context(scripts, "nope.lua", 2).size(), 0)
	var top: Array = LogModel.source_context(scripts, "main.lua", 0, 1)
	assert_eq(int(top[0]["number"]), 1)
	assert_false(bool(top[0]["is_error"]))


# --------------------------------------------------------------------------
# Readability budget (TV distance, 720p)
# --------------------------------------------------------------------------

func test_preview_text_contrast_budget() -> void:
	# Worst case: the translucent bar over a pure-white game frame.
	var worst_bar: Color = Style.bar_bg_over(Color.WHITE)
	assert_gt(Style.contrast_ratio(Style.TEXT_HI, worst_bar), 7.0, "HUD values")
	assert_gt(Style.contrast_ratio(Style.TEXT_MID, worst_bar), 4.5, "hint bar")
	assert_gt(Style.contrast_ratio(Style.TEXT_LO, worst_bar), 4.5, "HUD keys")
	# Log list on the console background.
	assert_gt(Style.contrast_ratio(LogModel.severity_color("info"), Style.CONSOLE_BG), 7.0)
	assert_gt(Style.contrast_ratio(LogModel.severity_color("out"), Style.CONSOLE_BG), 7.0)
	assert_gt(Style.contrast_ratio(LogModel.severity_color("warn"), Style.CONSOLE_BG), 4.5)
	assert_gt(Style.contrast_ratio(LogModel.severity_color("error"), Style.CONSOLE_BG), 4.5)
	# Source pane on the drawer background.
	assert_gt(Style.contrast_ratio(Style.SOURCE_TEXT, Style.DRAWER_BG), 7.0)
	assert_gt(Style.contrast_ratio(Style.LINE_NUMBER, Style.DRAWER_BG), 4.5)
	assert_gt(Style.contrast_ratio(Style.TEXT_MID, Style.DRAWER_BG), 4.5)


# --------------------------------------------------------------------------
# Local multiplayer: device assignment
# --------------------------------------------------------------------------

func test_player_assignment() -> void:
	var p = Players.new()
	# no pads -> keyboard is player 1
	p.set_pads([])
	assert_eq(p.count(), 1)
	assert_true(p.is_keyboard(1))
	assert_eq(p.device_for(1), Players.KEYBOARD)
	# one pad
	p.set_pads([3])
	assert_eq(p.count(), 1)
	assert_eq(p.device_for(1), 3)
	assert_false(p.is_keyboard(1))
	# pads fill players in order
	p.set_pads([0, 2])
	assert_eq(p.count(), 2)
	assert_eq(p.device_for(1), 0)
	assert_eq(p.device_for(2), 2)
	# four pads
	p.set_pads([0, 1, 2, 3])
	assert_eq(p.count(), 4)
	assert_eq(p.device_for(4), 3)
	# never more than four players
	p.set_pads([0, 1, 2, 3, 4, 5])
	assert_eq(p.count(), 4)
	# all pads disconnected -> keyboard comes back
	p.set_pads([])
	assert_eq(p.count(), 1)
	assert_true(p.is_keyboard(1))


func test_per_player_input_with_fake_devices() -> void:
	var p = Players.new()
	p.set_pads([0, 1])
	p.joy_axis = func(device: int, axis: int) -> float:
		if axis == JOY_AXIS_LEFT_X:
			return -1.0 if device == 0 else 1.0
		return 0.0
	p.joy_button = func(device: int, button: int) -> bool:
		return device == 1 and button == JOY_BUTTON_B
	assert_eq(p.direction(1), Vector2(-1, 0))
	assert_eq(p.direction(2), Vector2(1, 0))
	assert_false(p.button(1, "a"))
	assert_true(p.button(2, "a"))
	# unassigned players are safe
	assert_eq(p.direction(4), Vector2.ZERO)
	assert_false(p.button(4, "a"))


func test_keyboard_player_input() -> void:
	var p = Players.new()
	p.set_pads([])
	p.key_down = func(code: int) -> bool:
		return code == KEY_LEFT or code == KEY_SPACE
	assert_eq(p.direction(1), Vector2(-1, 0))
	assert_true(p.button(1, "a"))
	assert_false(p.button(1, "b"))
	assert_true(p.key(1, "left"))


func test_player_colors_and_mapping() -> void:
	var p = Players.new()
	assert_eq(p.color_index(1), Players.COLORS[0])
	assert_eq(p.color_index(4), Players.COLORS[3])
	assert_eq(p.color_index(9), Players.COLORS[3], "colors clamp to P4")
	p.set_pads([])
	assert_eq(p.mapping_text(), "P1 keyboard")
	p.set_pads([0, 1])
	assert_eq(p.mapping_text(), "P1 pad 0 · P2 pad 1")


# --------------------------------------------------------------------------
# Local multiplayer: Lua API surface
# --------------------------------------------------------------------------

func test_multiplayer_api_surface() -> void:
	var buf = DrawBuffer.new()
	var canvas = CanvasNode.new()
	canvas.size = Vector2(1280, 720)
	var p = Players.new()
	p.set_pads([0, 1])
	p.joy_axis = func(device: int, axis: int) -> float:
		if axis == JOY_AXIS_LEFT_X:
			return -1.0 if device == 0 else 1.0
		return 0.0
	p.joy_button = func(device: int, button: int) -> bool:
		return device == 0 and button == JOY_BUTTON_B
	var api = GameAPI.new(buf, ProjectData.new_demo(), null, p, canvas)
	var funcs := api.build_api()
	for name in ["players", "player_color", "split", "camera"]:
		assert_true(funcs.has(name), "missing %s" % name)
	assert_eq(funcs["players"].call(), 2)
	# backwards compatible single-argument btn/key
	assert_eq(funcs["btn"].call("left"), Vector2(-1, 0))
	assert_eq(funcs["btn"].call(2, "left"), Vector2(1, 0))
	assert_true(funcs["btn"].call(1, "a"))
	assert_false(funcs["btn"].call(2, "a"))
	assert_true(funcs["key"].call(1, "left"))
	assert_eq(funcs["player_color"].call(3), Players.COLORS[2])
	funcs["split"].call("horizontal")
	assert_eq(canvas.split_mode, "horizontal")
	funcs["camera"].call(2, 10, 4)
	assert_eq(canvas.camera_offset(2), Vector2(10, 4))
	canvas.free()


# --------------------------------------------------------------------------
# Splitscreen layout
# --------------------------------------------------------------------------

func test_split_layout_rects() -> void:
	var one: Array = CanvasNode.split_rects(1, "vertical")
	assert_eq(one.size(), 1)
	assert_eq(one[0], Rect2(0, 0, 640, 360), "a single player is never split")
	var two: Array = CanvasNode.split_rects(2, "vertical")
	assert_eq(two.size(), 2)
	assert_eq(two[0], Rect2(0, 0, 320, 360))
	assert_eq(two[1], Rect2(320, 0, 320, 360))
	var three: Array = CanvasNode.split_rects(3, "vertical")
	assert_eq(three.size(), 3)
	assert_eq(int(three[0].size.x), 214, "remainder goes to the first viewport")
	assert_eq(int(three[0].size.x + three[1].size.x + three[2].size.x), 640)
	var two_h: Array = CanvasNode.split_rects(2, "horizontal")
	assert_eq(two_h[1], Rect2(0, 180, 640, 180))
	var four_h: Array = CanvasNode.split_rects(4, "horizontal")
	assert_eq(four_h.size(), 4)
	assert_eq(four_h[3], Rect2(0, 270, 640, 90))
	var four_v: Array = CanvasNode.split_rects(4, "vertical")
	assert_eq(four_v[3], Rect2(480, 0, 160, 360))


func test_split_canvas_applies_cameras() -> void:
	var canvas = CanvasNode.new()
	canvas.size = Vector2(1280, 720)
	canvas.set_players(2)
	canvas.set_split("vertical")
	assert_eq(canvas.split_mode, "vertical")
	canvas.set_camera(2, Vector2(30, 5))
	assert_eq(canvas.camera_offset(2), Vector2(30, 5))
	canvas.set_split("none")
	assert_eq(canvas.split_mode, "none")
	canvas.free()


# --------------------------------------------------------------------------
# Sample games
# --------------------------------------------------------------------------

func test_samples_exist() -> void:
	for name in ["split_duel", "arena_brawl"]:
		var path := "res://src/preview/samples/%s.lua" % name
		assert_true(FileAccess.file_exists(path), path)
		var src := FileAccess.get_file_as_string(path)
		assert_true(src.contains("function update(dt)"), name)
		assert_true(src.contains("function draw()"), name)
		assert_true(src.contains("player_color("), name)


func _real_lua_host():
	var path := "res://src/lua/lua_host_impl.gd"
	if not ResourceLoader.exists(path):
		return null
	var script = load(path)
	if script == null:
		return null
	var host = script.new()
	if host == null or not host.is_available():
		return null
	return host


func test_samples_run_on_lua_host() -> void:
	var host = _real_lua_host()
	if host == null:
		return  # native Lua runtime not built in this environment
	for sample in [["split_duel", 2], ["arena_brawl", 4]]:
		var name: String = sample[0]
		var pad_count: int = sample[1]
		var buf = DrawBuffer.new()
		var canvas = CanvasNode.new()
		canvas.size = Vector2(1280, 720)
		var p = Players.new()
		var pads: Array = []
		for i in pad_count:
			pads.append(i)
		p.set_pads(pads)
		p.joy_axis = func(_device: int, axis: int) -> float:
			return 1.0 if axis == JOY_AXIS_LEFT_X else 0.0
		# keep the API object alive: its Callables are what Lua calls
		var game_api = GameAPI.new(buf, ProjectData.new_demo(), null, p, canvas)
		var api = game_api.build_api()
		var errors: Array = []
		host.runtime_error.connect(func(message: String, line: int) -> void:
			errors.append("%s:%d" % [message, line]))
		host.start(api)
		var shim: Dictionary = host.run_source(Boot.BTN_SHIM, "boot.lua")
		assert_true(bool(shim.get("ok", false)), "%s shim: %s" % [name, shim.get("error", "")])
		var source := FileAccess.get_file_as_string("res://src/preview/samples/%s.lua" % name)
		var res: Dictionary = host.run_source(source, name + ".lua")
		assert_true(bool(res.get("ok", false)), "%s: %s" % [name, res.get("error", "")])
		for i in 8:
			host.frame(1.0 / 60.0)
		assert_eq(errors, [], "%s errors: %s" % [name, errors])
		assert_gt(float(buf.commands.size()), 0.0, name)
		if name == "split_duel":
			assert_eq(canvas.split_mode, "vertical")
		host.stop()
		canvas.free()
