# Lua runtime performance (P7)

The embedded Lua VM must run user games at 60 fps on console-class
hardware while never letting a bad script freeze the editor. This
document records what was measured, how, and the budgets we ship.

## How it is measured

Headless benchmark harness: `src/lua/benchmark.gd`.

```bash
godot --headless --path . -s src/lua/benchmark.gd
# options after --:
godot --headless --path . -s src/lua/benchmark.gd -- --frames=120 --particles=20000 --vms=16
```

It measures, through the real `LuaHostImpl` + `LuaVM` GDExtension:

- **VM startup** - `start()` (create state, open sandboxed libs, install the
  game API) averaged over `--vms` fresh VMs.
- **Memory per VM** - `stats().memory_kb` (Lua heap via
  `lua_gc(LUA_GCCOUNT)`) idle and after the particle workload.
- **Representative workload** - 10k particles stored as Lua tables,
  `update(dt)` integrating position/velocity/life and `draw(dt)` counting
  alive particles, driven through `frame()` for 60 frames.
- **Raw throughput** - a 1M-iteration numeric loop, reported in Lua
  instructions/second (count hook) and ms.
- **Callable crossing** - 10k Lua -> GDScript `Callable` calls with two
  arguments, reported in microseconds per call.
- **Print throughput** - 1000 `print()` calls through the output buffer and
  the `output_line` signal.

## Measured results

### Environment

- Godot 4.7.2 (`4.7.2.stable.gentoo`), headless
- Lua 5.4 (system `liblua5.4`) through the `ezlua` GDExtension
- AMD Ryzen 7 7730U (Zen 3, 8C/16T), Linux; Lua runs single-threaded
- Command: `godot --headless --path . -s src/lua/benchmark.gd`

### Results

| Metric | Value |
| --- | --- |
| VM startup (`start()`, 8 VMs) | **0.078 ms** average, 0.17 ms worst |
| Lua heap, idle VM | **117 KB** |
| Lua heap, 10k-particle workload | **2.6 MB** (2694.5 KB) |
| 10k particles, `frame()` (update+draw), 60 frames | **3.4 ms** average, 3.9 ms worst |
| Frame headroom at 60 fps (desktop) | **79%** of 16.67 ms still free |
| Lua instructions, 10k-particle frame | **~282k** (16.92M / 60 frames) |
| 1M-iteration numeric loop | **~18 ms** (~110M Lua instructions/s) |
| Lua -> GDScript callable crossing (2 args) | **0.5 us** per call |
| 1000 `print()` lines through the host | **1.69 ms** |

The whole VM boots in well under a millisecond and a 10k-particle
update+draw frame costs about a fifth of a 60 fps frame on this desktop
CPU, so the runtime itself is not the bottleneck in the editor loop.

## Low-power hardware projections

These are projections, not measurements on console hardware. Lua is a
single-threaded interpreter, so only single-core performance matters - a
low-power console CPU core can be several times slower than the desktop
CPU measured above.

| Question | Estimate |
| --- | --- |
| 10k particle frame on low-power hardware | ~14-27 ms (assuming 4-8x slower than this Zen 3 core) -> does **not** hold 60 fps, fine for 30 fps |
| Particles that fit an 8 ms Lua frame | ~3k-5k at 60 fps |
| Instruction throughput | ~15-30M Lua instructions/s -> 8 ms is ~120k-240k instructions |
| VM memory | same ~117 KB baseline + the game's own tables; a 64-128 MB cap is plenty on a 4 GB-class device |
| Startup / hot reset | negligible (<1 ms desktop, still well under a frame on slower hardware) |

Because a low-power CPU is far slower than the desktop, the **wall-clock
budget (8 ms)**, not the instruction cap, is what protects the frame on
constrained hardware; the 500k instruction cap is a secondary backstop.
Games with heavy per-frame scripts should tune with `set_frame_budget()`
after profiling on the target device.

## Frame budgets

The design target is 720p60 on modest hardware: **16.67 ms per frame**,
with the EZCode UI and Godot renderer sharing that frame. The runtime
budgets shipped in `src/lua/lua_host_impl.gd` are:

| Budget | Value | Rationale |
| --- | --- | --- |
| Preview frame, instructions | 250k | Runaway `update`/`draw` is stopped mid-frame with a normal Lua error carrying the line number. |
| Preview frame, wall clock | 8 ms | Leaves ~8 ms for the editor UI and rendering at 60 fps. |
| Interactive call (`run_source`/`call_function`) | 1M instructions / 500 ms | REPL-ish calls may compile and run a whole game setup, but still cannot hang the editor. |
| VM heap cap | optional, `set_memory_limit_kb()` | 64-128 MB per game is comfortable on a 4 GB-class device; OOM surfaces as a Lua error, not a crash. |
| Output lines | 2000 per drain | A `print` in a loop cannot exhaust memory. |

The count hook runs every 1000 Lua instructions, so budget enforcement
costs well under 1% of a normal frame while still reacting within a
fraction of a millisecond of VM time.

## Design notes / where the time goes

- One `lua_State` per running game, no per-frame state creation. The
  output buffer, callable table and allocator state are reused.
- `print` goes to an internal buffer drained once per call; the host emits
  one signal per line.
- Lua -> Godot calls are dispatched by a single C closure that converts
  arguments to a Godot `Array` and the return value back to Lua.
- The sandbox opens only `_G` (base), `math`, `string`, `table` and
  `utf8`; `io`, `os`, `package`, `debug`, `load`, `dofile`, `loadfile`,
  `require`, `collectgarbage`, `warn` and `string.dump` are removed.
- Memory is tracked by the VM's custom allocator, so `set_memory_limit_kb`
  enforces a hard cap without relying on the host OS.
- Hot reset (`reset(api)`) closes and rebuilds the state; exposed values
  survive so a reloaded script sees the same API.
