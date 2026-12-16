# EZCode

![EZCode gameplay](docs/gameplay.gif)

An on-console game creation studio: controller-first, keyboard and mouse
friendly. Godot 4.7 front end, Lua 5.4 scripting.

> **Beta:** not playable in the browser yet - clone the repo and run it locally
> (see below). The QR code in the trailer points to this repository.

Think SmileBASIC 4's immediacy and PICO-8's tight Lua workflow, with a
modern 10-foot editor, a visual logic graph, pixel-art and chiptune tools,
and project storage.

## AI disclosure

This project was made mostly with AI. I have **NOT** read the code or the
package - I am not a professional programmer. I only came up with the idea,
and I playtest a lot to make sure the quality is acceptable.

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
| Save project | - | Ctrl+S |

Bindings are remappable in **Settings** (Menu button). On-screen button icons
follow whatever you bind each action to, and show keyboard keys alongside
controller buttons.

Mouse and USB keyboard are first-class citizens.

## Display and input

The UI is resolution-independent: a 720p logical grid that scales crisply to
1080p and 4K output, with a 60 fps UI budget and 4 GB-class memory discipline.
Godot handles windowing and docking; **Settings** offers a UI scale (75-150%)
and a Wide/Compact layout choice. Everything is controller-navigable.

## Architecture

- `src/core/` - shared state (`App` autoload), project document, contracts for IO and Lua.
- `src/menu/` - main menu, settings entry, LAN lobby for online play and co-op.
- `src/online/` - online levels browser (local catalog, install/play/remove).
- `src/ui/` - theme, editor shell, settings and input glyphs.
- `src/code/` - Lua code editor, syntax highlighting, controller text input.
- `src/graph/` - visual node/graph logic editor.
- `src/assets/` - sprite and sound editors.
- `src/io/` - project save/load on top of the `ProjectIO` storage contract.
- `src/preview/` - real-time preview, hot reload, performance HUD.
- `src/lua/` - Lua runtime integration (native extension when present).
- `server/` - self-hostable level-sharing API (dependency-free Python, Docker, tests).
- `web/` - static level catalog published to GitHub Pages by a workflow.
- `tests/` - headless test suite.
- `tools/` - screenshot harness and the live progress page generator.

See `PLAN.md` for the piece breakdown and judging protocol, and
`docs/CONTRACTS.md` for the interfaces every piece builds against.
