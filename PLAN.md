# PLAN

Goal: an on-console game studio that beats SmileBASIC 4 and PICO-8 at
on-console game creation with Lua, judged blind from real screenshots.

## Benchmarks

- **SmileBASIC 4**: split-screen BASIC editor, inline help, on-screen
  keyboard, USB keyboard/mouse, Paint Tool, Smile Tool, immediate RUN, trace
  debugger. Reference screenshots gathered in `reference/`.
- **PICO-8**: integrated Lua editor, console/immediate mode, sprite editor,
  sfx tracker, map editor, one-key RUN, tight edit-run loop.

## Pieces

Each piece is independently improvable and judged on its own.

| ID | Piece | Owner artifacts |
| --- | --- | --- |
| P1 | Core editor UI layout, settings and input glyphs | `src/ui/` |
| P2 | Lua code editor: highlighting, controller text input | `src/code/` |
| P3 | Visual node/graph editor for game logic | `src/graph/` |
| P4 | Asset creation: sprite editor + sound editor | `src/assets/` |
| P5 | Project save/load to project storage | `src/io/` |
| P6 | Real-time preview + hot reload | `src/preview/` |
| P7 | Lua runtime integration + performance | `src/lua/`, `addons/ezlua/` |
| P9 | Main menu + LAN lobby (online play / co-op) | `src/menu/` |
| P10 | Online levels browser | `src/online/` |

## The loop

For every piece:

1. **Builder** subagent (fresh context) implements the piece against
   `docs/CONTRACTS.md`, with tests.
2. **Critic** subagent (fresh context) receives a blind set of screenshots:
   ours plus real SmileBASIC 4 / PICO-8 material, all renamed A/B/C with
   branding stripped. It must say which gives the better UX for on-console
   game creation in Lua, be harsh, and name the single biggest gap.
3. Verdict goes back to the **builder** for the next round.
4. Repeat until the critic picks ours blind.

The answer key lives only in the orchestrator's notes. Critics never see
labels, sources, or this file.

## Proof

- `tests/` headless suite must stay green.
- Every round's screenshots are archived under `evidence/`.
- `progress.html` is the live dashboard.
