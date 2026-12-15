# CONTRACTS

Shared interfaces every piece builds against. Owned by the orchestrator.
Do not edit files outside your piece's directory; use these APIs instead.

## App (autoload, `src/core/app.gd`)

```gdscript
App.project      # ProjectData - the shared document
App.mode         # &"tv" | &"handheld"
App.active_tool  # &"code" | &"graph" | &"sprite" | &"sound" | &"files"
App.theme        # Theme
App.io           # ProjectIO
App.lua          # LuaHost
App.debug_flags  # Dictionary set by the capture harness
App.current_path # last saved/loaded path

App.set_tool(id)        App.cycle_tool(delta)
App.set_mode(m)         App.toggle_mode()
App.toast(text)         App.set_status(text)
App.request_run()       App.request_stop()
App.set_preview_state({"running": bool, ...})
App.save_now()          App.load_path(path)      App.new_project()

# signals
project_changed  mode_changed(mode)  tool_changed(tool)
toast_requested(text)  run_requested  stop_requested
preview_state_changed(state)  status_changed(text)
lua_output(text)  project_saved(path)  project_loaded(path)
```

## ProjectData (`src/core/project_data.gd`)

```gdscript
project_name, entry_script, settings
scripts: { "main.lua": "..." }
sprites: { "ball": { w, h, palette: PackedColorArray,
                     frames: [ { pixels: PackedByteArray, duration_ms } ] } }
sounds:  { "blip": { bpm, steps, channels: [ { wave, notes: [
                     { step, note, len, vol } ] } ] } }
graphs:  { "on_start": { nodes: [ { id, type, pos, props } ],
                         connections: [ { from, from_port, to, to_port } ] } }

to_dict() -> Dictionary      from_dict(d) -> Error
new_demo() -> ProjectData     summary() -> String
DEFAULT_PALETTE             # 16 colors, index 0 transparent
```

## ProjectIO (`src/core/project_io.gd`) - implemented by P5

```gdscript
projects_root() -> String          ensure_projects_root() -> String
default_save_path(project) -> String
save(project, path) -> Error
load_project(path) -> ProjectData   # null on failure
list_projects() -> Array            # [{path, name, modified}]
```

The desktop build simulates project storage under `user://projects/ezcode/`;
`EZCODE_PROJECTS_ROOT` overrides it. On other platforms, `projects_root()` maps to the
console's SD mount.

## LuaHost (`src/core/lua_host.gd`) - implemented by P7

```gdscript
signal output_line(text)   signal runtime_error(message, line)
is_available() -> bool
start(api: Dictionary)     # api: Lua global name -> Godot Callable
stop()  reset(api)  expose(name, value)
run_source(source, script_name) -> { ok, error, output }
call_function(name, args) -> { ok, error, output }
has_function(name) -> bool
frame(dt: float)            # one game frame
stats() -> Dictionary      # for the perf HUD
```

Game API exposed to Lua (P7 owns the exact set, keep these names):

```
print  cls  rectfill  circfill  sprite/spr  sfx  btn  key  time
```

## View paths and debug flags

The shell loads these scene paths if they exist, else shows a placeholder:

```
res://src/code/code_view.tscn
res://src/graph/graph_view.tscn
res://src/assets/sprite_view.tscn
res://src/assets/sound_view.tscn
res://src/io/files_view.tscn
```

The shell also mounts optional full-screen overlays (they connect to App signals
themselves): `res://src/preview/preview_overlay.tscn` (P6).

Capture harness flags (`tools/capture.tscn`):

```
--tool=code|graph|sprite|sound|files   --mode=tv|handheld
--blind            strip branding for blind judging
--extra=<name>     piece-specific hook, e.g. "keyboard", "preview"
--size=WxH         render at a real output resolution (e.g. 1920x1080,
                   3840x2160) through the actual canvas_items stretch.
                   Default 1280x720.
```

Output target: the UI is resolution-independent (720p base, 1080p and 4K verified). Never hardcode
720p claims; the 720p grid is only the logical design base.

Views should read `App.debug_flags` for `--extra` in their `_ready()`.

## Tests

Every piece adds `tests/unit/test_<piece>.gd` extending `TestCase`.
Helpers: `assert_true`, `assert_eq`, `assert_not_null`, `assert_gt`, ...
Run: `tests/run_tests.sh`. Keep the whole suite green before reporting.

## Rendering / capture

`godot --path . tools/capture.tscn -- --out=/tmp/x.png --tool=code --mode=tv`
requires a display. Producing the standard set: `tools/capture_all.sh`.
