extends TestCase
## P7 - Lua runtime integration tests.
##
## These exercise the real embedded Lua 5.4 VM through LuaHostImpl. If the
## ezlua GDExtension is not built on this machine the runtime-specific
## tests skip (they print a note and return) instead of failing the suite.

const HOST_SCRIPT := preload("res://src/lua/lua_host_impl.gd")

var host: Variant


func before_each() -> void:
	host = HOST_SCRIPT.new()
	host.start({})


func after_each() -> void:
	host.stop()


func _require_runtime() -> bool:
	if not host.is_available():
		print("       (skipped: ezlua GDExtension not built)")
		return false
	return true


func test_runtime_is_available_when_built() -> void:
	if not _require_runtime():
		return
	assert_true(host.is_available())
	assert_true(bool(host.stats().get("started", false)))


func test_run_source_returns_output() -> void:
	if not _require_runtime():
		return
	var r: Dictionary = host.run_source("print('hello')\nprint(1 + 2)")
	assert_true(bool(r.get("ok")), String(r.get("error")))
	assert_eq(int(r.get("line")), 0)
	var out: Array = r.get("output")
	assert_eq(out.size(), 2)
	assert_eq(String(out[0]), "hello")
	assert_eq(String(out[1]), "3")
	# Output is drained, so a second run starts empty.
	var r2: Dictionary = host.run_source("print('again')")
	assert_eq((r2.get("output") as Array).size(), 1)


func test_error_reports_line_number() -> void:
	if not _require_runtime():
		return
	var r: Dictionary = host.run_source("local a = 1\nlocal b = 2\nerror('boom')", "game.lua")
	assert_false(bool(r.get("ok")))
	assert_eq(int(r.get("line")), 3)
	assert_true(String(r.get("error")).contains("boom"))


func test_syntax_error_reports_line_number() -> void:
	if not _require_runtime():
		return
	var r: Dictionary = host.run_source("local a = 1\nlocal b = = 2")
	assert_false(bool(r.get("ok")))
	assert_eq(int(r.get("line")), 2)


func test_sandbox_denies_os_io() -> void:
	if not _require_runtime():
		return
	var r: Dictionary = host.run_source("print(type(os), type(io), type(package), type(debug))")
	assert_true(bool(r.get("ok")), String(r.get("error")))
	assert_eq(String((r.get("output") as Array)[0]), "nil\tnil\tnil\tnil")
	var denied: Dictionary = host.run_source("os.time()")
	assert_false(bool(denied.get("ok")))
	# File loading is not reachable either.
	var load: Dictionary = host.run_source("dofile('x.lua')")
	assert_false(bool(load.get("ok")))


func test_instruction_budget_stops_infinite_loop() -> void:
	if not _require_runtime():
		return
	host.set_budget(20_000, 0.0)
	var t0 := Time.get_ticks_msec()
	var r: Dictionary = host.run_source("while true do end")
	var elapsed := Time.get_ticks_msec() - t0
	assert_false(bool(r.get("ok")))
	assert_true(String(r.get("error")).contains("budget"), String(r.get("error")))
	assert_true(bool(r.get("budget_exceeded")))
	assert_eq(int(r.get("line")), 1)
	assert_true(elapsed < 2000, "budget took %d ms" % elapsed)


func test_call_function_roundtrip() -> void:
	if not _require_runtime():
		return
	var def: Dictionary = host.run_source(
		"function add(a, b) return a + b end\n" +
		"function greet(name) return 'hi ' .. name end\n" +
		"function pairs_out() return {x = 1, y = 2} end")
	assert_true(bool(def.get("ok")), String(def.get("error")))

	var add: Dictionary = host.call_function("add", [2, 3])
	assert_true(bool(add.get("ok")))
	assert_eq(int(add.get("result")), 5)

	var greet: Dictionary = host.call_function("greet", ["lua"])
	assert_true(bool(greet.get("ok")))
	assert_eq(String(greet.get("result")), "hi lua")

	var table: Dictionary = host.call_function("pairs_out")
	assert_true(bool(table.get("ok")))
	var d: Dictionary = table.get("result")
	assert_eq(int(d.get("x")), 1)
	assert_eq(int(d.get("y")), 2)

	var missing: Dictionary = host.call_function("does_not_exist")
	assert_false(bool(missing.get("ok")))
	assert_true(String(missing.get("error")).contains("does_not_exist"))


func test_has_function() -> void:
	if not _require_runtime():
		return
	host.run_source("function ready() end")
	assert_true(host.has_function("ready"))
	assert_false(host.has_function("nope"))


func test_frame_calls_start_update_draw() -> void:
	if not _require_runtime():
		return
	var r: Dictionary = host.run_source(
		"counts = {start = 0, update = 0, draw = 0, dt = 0}\n" +
		"function start() counts.start = counts.start + 1 end\n" +
		"function update(dt) counts.update = counts.update + 1; counts.dt = dt end\n" +
		"function draw(dt) counts.draw = counts.draw + 1 end\n" +
		"function get_counts() return counts end")
	assert_true(bool(r.get("ok")), String(r.get("error")))
	host.frame(0.5)
	host.frame(0.25)
	var c: Dictionary = host.call_function("get_counts")
	assert_true(bool(c.get("ok")))
	var counts: Dictionary = c.get("result")
	assert_eq(int(counts.get("start")), 1, "start runs once")
	assert_eq(int(counts.get("update")), 2)
	assert_eq(int(counts.get("draw")), 2)
	assert_eq(float(counts.get("dt")), 0.25)


func test_frame_budget_guards_runaway_update() -> void:
	if not _require_runtime():
		return
	host.set_frame_budget(20_000, 0.0)
	var r: Dictionary = host.run_source("function update(dt) while true do end end")
	assert_true(bool(r.get("ok")))
	var errors: Array = []
	host.runtime_error.connect(func(_msg: String, _line: int) -> void: errors.append(_msg))
	host.frame(0.016)
	assert_eq(errors.size(), 1)
	assert_true(String(errors[0]).contains("budget"))


func test_expose_callable() -> void:
	if not _require_runtime():
		return
	var got: Array = []
	host.expose("record", func(v: Variant) -> void: got.append(v))
	var r: Dictionary = host.run_source("record(42)\nrecord('ok')")
	assert_true(bool(r.get("ok")), String(r.get("error")))
	assert_eq(got.size(), 2)
	assert_eq(int(got[0]), 42)
	assert_eq(String(got[1]), "ok")


func test_output_signal() -> void:
	if not _require_runtime():
		return
	var lines: Array = []
	host.output_line.connect(func(t: String) -> void: lines.append(t))
	host.run_source("print('tick')")
	assert_eq(lines.size(), 1)
	assert_eq(String(lines[0]), "tick")


func test_hot_reset() -> void:
	if not _require_runtime():
		return
	host.run_source("function keep() return 1 end")
	assert_true(host.has_function("keep"))
	host.reset()
	assert_false(host.has_function("keep"))
	var r: Dictionary = host.run_source("function fresh() return 2 end")
	assert_true(bool(r.get("ok")))
	assert_true(host.has_function("fresh"))
	var c: Dictionary = host.call_function("fresh")
	assert_eq(int(c.get("result")), 2)


func test_start_api_callables() -> void:
	if not _require_runtime():
		return
	var hits: Array = []
	host.stop()
	host.start({"ping": func(v: Variant) -> void: hits.append(v)})
	var r: Dictionary = host.run_source("ping(7)")
	assert_true(bool(r.get("ok")), String(r.get("error")))
	assert_eq(hits.size(), 1)
	assert_eq(int(hits[0]), 7)


func test_memory_limit() -> void:
	if not _require_runtime():
		return
	host.set_memory_limit_kb(256)
	var r: Dictionary = host.run_source(
		"local t = {} for i = 1, 200000 do t[i] = ('x'):rep(100) end")
	assert_false(bool(r.get("ok")))
	assert_true(String(r.get("error")).contains("memory"), String(r.get("error")))


func test_stats() -> void:
	if not _require_runtime():
		return
	host.run_source("local t = {} for i = 1, 1000 do t[i] = i end")
	var s: Dictionary = host.stats()
	assert_eq(String(s.get("runtime")), "lua5.4-gdextension")
	assert_true(s.has("memory_kb"))
	assert_gt(float(s.get("memory_kb")), 0.0)
	assert_true(s.has("last_chunk_ms"))
	assert_true(s.has("instructions"))
