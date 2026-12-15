extends SceneTree
## P7 - headless Lua runtime benchmark.
##
## Usage:
##   godot --headless --path . -s src/lua/benchmark.gd
##   godot --headless --path . -s src/lua/benchmark.gd -- --frames=120 --particles=20000
##
## Measures VM startup, memory per VM, a representative 10k-particle
## update/draw workload, Lua instruction throughput and the cost of a
## Lua -> GDScript Callable crossing. Results feed PERFORMANCE.md.

const HOST_SCRIPT := preload("res://src/lua/lua_host_impl.gd")

var _frames := 60
var _particles := 10000
var _vms := 8


func _initialize() -> void:
	_parse_args()
	var probe: Variant = HOST_SCRIPT.new()
	if not probe.is_available():
		print("ezlua: SKIP - native Lua runtime not available (build addons/ezlua)")
		quit(0)
		return
	probe.stop()

	var results := {}
	results["runtime"] = "Lua 5.4 (system liblua5.4) via ezlua GDExtension"
	results["particles"] = _particles
	results["frames"] = _frames

	_bench_startup(results)
	_bench_memory(results)
	_bench_workload(results)
	_bench_throughput(results)
	_bench_crossing(results)
	_bench_output(results)

	print("\n== EZCode Lua benchmark ==")
	for key in results:
		print("  %-28s %s" % [key, str(results[key])])
	print("\nJSON: ", JSON.stringify(results))

	quit(0)


func _parse_args() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--frames="):
			_frames = maxi(int(arg.trim_prefix("--frames=")), 1)
		elif arg.begins_with("--particles="):
			_particles = maxi(int(arg.trim_prefix("--particles=")), 1)
		elif arg.begins_with("--vms="):
			_vms = maxi(int(arg.trim_prefix("--vms=")), 1)


func _bench_startup(results: Dictionary) -> void:
	var times: Array[float] = []
	var hosts: Array = []
	for i in _vms:
		var h: Variant = HOST_SCRIPT.new()
		var t0 := Time.get_ticks_usec()
		h.start({})
		times.append(float(Time.get_ticks_usec() - t0) / 1000.0)
		hosts.append(h)
	var total := 0.0
	var worst := 0.0
	for t in times:
		total += t
		worst = maxf(worst, t)
	results["startup_ms_avg"] = snappedf(total / float(times.size()), 0.001)
	results["startup_ms_max"] = snappedf(worst, 0.001)
	for h in hosts:
		h.stop()


func _bench_memory(results: Dictionary) -> void:
	var h: Variant = HOST_SCRIPT.new()
	h.start({})
	h.run_source("local t = {} for i = 1, 1000 do t[i] = {i, i * 2} end")
	var base: Dictionary = h.stats()
	results["memory_idle_kb"] = snappedf(float(base.get("memory_kb", 0.0)), 0.1)
	results["memory_allocated_kb"] = int(base.get("allocated_kb", 0))
	h.stop()


func _bench_workload(results: Dictionary) -> void:
	var h: Variant = HOST_SCRIPT.new()
	h.start({})
	h.set_frame_budget(50_000_000, 0.0)
	var source := """
particles = {}
for i = 1, %d do
    particles[i] = {x = i %% 1280, y = (i * 7) %% 720, vx = 1.5, vy = -0.5, life = 2.0}
end

function update(dt)
    for i = 1, #particles do
        local p = particles[i]
        p.x = p.x + p.vx * dt
        p.y = p.y + p.vy * dt
        p.vy = p.vy + 60 * dt
        p.life = p.life - dt
        if p.life <= 0 then
            p.life = 2.0
            p.x = 0
            p.y = 0
        end
    end
end

function draw(dt)
    local alive = 0
    for i = 1, #particles do
        if particles[i].life > 0 then alive = alive + 1 end
    end
    return alive
end
""" % _particles
	var load: Dictionary = h.run_source(source)
	if not bool(load.get("ok", false)):
		results["workload_error"] = String(load.get("error", "unknown"))
		h.stop()
		return
	var workload_mem: Dictionary = h.stats()
	results["memory_workload_kb"] = snappedf(float(workload_mem.get("memory_kb", 0.0)), 0.1)

	var total_us := 0
	var worst_us := 0
	for i in _frames:
		var t0 := Time.get_ticks_usec()
		h.frame(1.0 / 60.0)
		var dt := Time.get_ticks_usec() - t0
		total_us += dt
		worst_us = maxi(worst_us, dt)
	results["frame_ms_avg"] = snappedf(float(total_us) / 1000.0 / float(_frames), 0.001)
	results["frame_ms_max"] = snappedf(float(worst_us) / 1000.0, 0.001)
	results["frame_headroom_60fps_pct"] = snappedf(100.0 * (1.0 - (float(total_us) / 1000.0 / float(_frames)) / 16.667), 1.0)
	var stats: Dictionary = h.stats()
	results["frame_instructions_total"] = int(stats.get("instructions", 0))
	h.stop()


func _bench_throughput(results: Dictionary) -> void:
	var h: Variant = HOST_SCRIPT.new()
	h.start({})
	h.set_budget(100_000_000, 0.0)
	var r: Dictionary = h.run_source("local s = 0 for i = 1, 1000000 do s = s + i end return s")
	if bool(r.get("ok", false)):
		var stats: Dictionary = h.stats()
		results["loop_1m_ms"] = snappedf(float(stats.get("last_chunk_ms", 0.0)), 0.001)
		results["mega_instructions_per_s"] = snappedf(
				float(stats.get("instructions", 0)) / 1000.0 / maxf(float(stats.get("last_chunk_ms", 1.0)), 0.001), 1.0)
	h.stop()


func _bench_crossing(results: Dictionary) -> void:
	var h: Variant = HOST_SCRIPT.new()
	h.start({})
	var sink := func(_a: Variant, _b: Variant) -> int: return 1
	h.expose("sink", sink)
	var calls := 10000
	var r: Dictionary = h.run_source("function hammer(n) local s = 0 for i = 1, n do s = s + sink(i, i * 2) end return s end")
	if bool(r.get("ok", false)):
		var t0 := Time.get_ticks_usec()
		var c: Dictionary = h.call_function("hammer", [calls])
		var us := Time.get_ticks_usec() - t0
		if bool(c.get("ok", false)):
			results["callable_crossing_us"] = snappedf(float(us) / float(calls), 0.01)
	h.stop()


func _bench_output(results: Dictionary) -> void:
	var h: Variant = HOST_SCRIPT.new()
	h.start({})
	var lines: Array = []
	h.output_line.connect(func(t: String) -> void: lines.append(t))
	var t0 := Time.get_ticks_usec()
	h.run_source("for i = 1, 1000 do print('line ', i) end")
	var ms := float(Time.get_ticks_usec() - t0) / 1000.0
	results["print_1000_ms"] = snappedf(ms, 0.001)
	results["print_1000_lines"] = lines.size()
	h.stop()
