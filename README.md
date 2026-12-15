# EZCode

An on-console game creation studio for Nintendo Switch-class hardware.
Godot 4.7 front end, Lua 5.4 scripting, controller-first.

Think SmileBASIC 4's immediacy and PICO-8's tight Lua workflow, with a
modern 10-foot editor, a visual logic graph, pixel-art and chiptune tools,
and SD-card project storage.

## Runs today

```bash
godot --path .                 # launch the editor
tests/run_tests.sh             # headless unit tests
tools/capture_all.sh           # render the screenshot set (needs a display)
```

## Controls

| Action | Controller | Keyboard |
| --- | --- | --- |
| Accept / select | A (right face) | Enter |
| Back / cancel | B (bottom face) | Esc |
| Run game | Y | F5 |
| Stop game | X | F6 |
| Next / previous tool | L / R | Q / E |
| Cycle tool | X | Tab |
| TV / handheld mode | Minus | F7 |
| Save project | - | Ctrl+S |

Mouse and USB keyboard are first-class citizens, matching SmileBASIC 4's
USB keyboard/mouse support.

## Design target and Switch

The whole app is built around console constraints: a 720p logical grid
that scales crisply to 1080p handheld and 1080p-4K TV output (Switch 2),
a 60 fps UI budget, 4 GB-class memory discipline, controller-only
navigation, and SD-card project storage. Platform specifics live behind
abstractions (`ProjectIO` for storage, `LuaHost` for the runtime), so a
Nintendo SDK port slots in without touching the tools. Shipping on real
Switch hardware requires Nintendo's developer program and a Godot port -
this repo targets the same constraints on desktop while keeping that path
clean.

## Architecture

- `src/core/` - shared state (`App` autoload), project document, contracts for IO and Lua.
- `src/ui/` - theme and editor shell.
- `src/code/` - Lua code editor, syntax highlighting, controller text input.
- `src/graph/` - visual node/graph logic editor.
- `src/assets/` - sprite and sound editors.
- `src/io/` - project save/load to the SD card abstraction.
- `src/preview/` - real-time preview, hot reload, performance HUD.
- `src/lua/` - Lua runtime integration (native extension when present).
- `tests/` - headless test suite.
- `tools/` - screenshot harness and the live progress page generator.

See `PLAN.md` for the piece breakdown and judging protocol, and
`docs/CONTRACTS.md` for the interfaces every piece builds against.
