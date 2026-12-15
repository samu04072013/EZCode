# Lua runtime performance (P7)

The embedded Lua VM must run user games at 60 fps on Switch-class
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

<!-- RESULTS -->

## Switch budgets

The Switch-class target is 720p60: **16.67 ms per frame**, with the EZCode
UI and Godot renderer sharing that frame. The runtime budgets shipped in
`src/lua/lua_host_impl.gd` are:

| Budget | Value | Rationale |
| --- | --- | --- |
| Preview frame, instructions | 250k | Runaway `update`/`draw` is stopped mid-frame with a normal Lua error carrying the line number. |
| Preview frame, wall clock | 8 ms | Leaves ~8 ms for the editor UI and rendering at 60 fps. |
| Interactive call (`run_source`/`call_function`) | 1M instructions / 500 ms | REPL-ish calls may compile and run a whole game setup, but still cannot hang the editor. |
| VM heap cap | optional, `set_memory_limit_kb()` | 64-128 MB per game is comfortable on a 4 GB-class console; OOM surfaces as a Lua error, not a crash. |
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
