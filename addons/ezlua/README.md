# ezlua - embedded Lua 5.4 GDExtension

Native Lua 5.4 VM for EZCode, exposed to GDScript as the `LuaVM` class.
`src/lua/lua_host_impl.gd` wraps it behind the `LuaHost` contract.

## What it provides

`LuaVM` (RefCounted):

| Method | Purpose |
| --- | --- |
| `create()` / `close()` / `is_open()` | VM lifecycle |
| `open_sandboxed_libs()` | base+math+string+table+utf8 only; no io/os/package/debug, no `load`/`dofile`/`loadfile`/`require`, `print` routed to the output buffer |
| `set_global_callable(name, Callable)` | expose a Godot function to Lua |
| `set_global(name, Variant)` / `get_global(name)` | plain values |
| `run_source(source, script_name)` | compile+run a chunk, returns `{ok, error, line, traceback, budget_exceeded}` |
| `call_function(name, args)` | call a Lua function, returns the same dict plus `result` |
| `has_function(name)` | |
| `drain_output()` | lines printed since the last drain |
| `set_budget(instructions, time_ms)` | per-call instruction + wall-clock budget (Lua count hook) |
| `set_output_limit(lines)` / `set_memory_limit_kb(kb)` | memory discipline |
| `stats()` | `memory_kb`, `allocated_kb`, `last_chunk_ms`, `instructions`, `budget_hits` |

The instruction budget is enforced with `lua_sethook(LUA_MASKCOUNT, 1000)`:
a runaway `while true do end` is stopped after the configured number of VM
instructions and reported as a normal Lua error carrying the source line.

## Dependencies

- Godot 4.7.2 (`godot` on PATH)
- g++, scons, python3
- Lua 5.4 headers and library (`lua5.4`, `liblua5.4`) - on this machine
  `/usr/include/lua5.4` and `/usr/lib64/liblua5.4.so`
- godot-cpp, vendored at `third_party/godot-cpp`

## Build

```bash
cd addons/ezlua

# 1. Build godot-cpp once (only when it changes).
#    deprecated=no is required: see the version note below.
cd third_party/godot-cpp
scons -j16 platform=linux target=template_debug deprecated=no
cd ../..

# 2. Build the extension (SConstruct defaults deprecated=no).
scons -j16 platform=linux target=template_debug
# release: scons -j16 platform=linux target=template_release
```

The result lands in `bin/libezlua.<platform>.<target>.<arch>.so` and is
declared in `ezlua.gdextension`. Godot loads it automatically on project
start.

### godot-cpp version note

There is no `godot-4.7-stable` tag. The vendored checkout is commit
`5ffd70e` ("Sync with upstream ... 4.7-stable"), whose bundled
`extension_api.json` is the Godot 4.7 API. Later godot-cpp `master`
commits target the 4.8 interface and refuse to load on a 4.7 engine.

Build with `deprecated=no`: this Godot 4.7.2 binary dropped the deprecated
`get_godot_version` interface function (it only exposes
`get_godot_version2`), and godot-cpp otherwise insists on loading every
function listed in `gdextension_interface.json`. With `deprecated=no`
godot-cpp uses the modern `get_godot_version2` entry point.

## Switch port notes

Lua 5.4 itself is portable C99 - for the Switch port compile `lua` sources
for the target ABI (aarch64) instead of linking the system library, and
build godot-cpp with the matching Godot Switch template. The VM, sandbox,
budget hook and host API do not change. `SConstruct` reads `LUA_DIR` for
non-Linux platforms; on Linux it uses the system Lua 5.4.
