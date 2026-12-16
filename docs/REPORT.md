# EZCode - final report

An on-console game creation studio: controller-first, keyboard and mouse friendly.
Godot 4.7 front end, embedded Lua 5.4 runtime, controller-first.

Built and verified in this workspace. `progress.html` is the live dashboard.

## What exists

| Piece | Where | State |
| --- | --- | --- |
| P1 Editor shell and layout | `src/ui/` | Built; lost 4 blind rounds (see below) |
| P2 Lua code editor | `src/code/` | Won blind round 1 |
| P3 Visual logic graph | `src/graph/` | Won blind round 2 |
| P4 Sprite editor | `src/assets/sprite_editor/` | Won blind round 1 |
| P4 Chiptune sound editor | `src/assets/sound_editor/` | Won blind round 1 |
| P5 Project save/load (SD) | `src/io/` | Round 1 lost; round 2 delivered, final verdict pending |
| P6 Preview and hot reload | `src/preview/` | Won blind round 2 |
| P7 Lua runtime and perf | `src/lua/`, `addons/ezlua/` | Won blind round 1 |

Full test suite: **187 passed, 0 failed** (`tests/run_tests.sh`).

Run the app: `godot --path .`
Screenshots: `tools/capture_all.sh` (or `godot --path . tools/capture.tscn -- --out=shot.png --tool=code --mode=tv`)
1080p/4K proof: add `--size=1920x1080` or `--size=3840x2160`.

## Display target

The UI uses a 720p logical grid that scales through the project's
`canvas_items` stretch, verified at 1280x720, 1920x1080 and 3840x2160.
Godot handles windowing and docking; UI scale and layout are user settings.
Platform seams are isolated in `ProjectIO` (storage) and `LuaHost` (runtime).

## How it was judged

Real SmileBASIC 4 and PICO-8 screenshots were gathered in `reference/`
(24 files, sourced in `reference/SOURCES.md`, capabilities in `NOTES.md`).
Each round, our screenshot was anonymized (`--blind`), shuffled A/B/C with
the references, and given to a fresh harsh critic that never saw the
answer key (`docs/JUDGING.md`). Keys live in `.judge_keys/`.

### Round results

- **P2 code editor** - WON round 1. Critic: the only frame with the whole
  authoring loop (code, caret, controller keyboard).
- **P3 logic graph** - WON round 2 after adding trace mode, a linear
  execution list, a quick-add palette and validation markers.
- **P4 sprite editor** - WON round 1 against SmileBASIC's paint tool and
  PICO-8's sprite editor.
- **P4 sound editor** - WON round 1 against the PICO-8 SFX tracker.
- **P7 Lua runtime** - WON round 1 against the benchmark runtimes, with a
  measured benchmark appendix (110M Lua instructions/s, 3.4 ms per
  10k-particle frame, hard instruction budget).
- **P6 preview loop** - WON round 2 after making the running game fill the
  screen, adding a state chip, run cluster, severity log and source pane.
- **P5 project browser** - round 1 lost to PICO-8 SPLORE. Round 2 rebuilt it
  as a dedicated surface with dirty state, row verbs, search and 720p
  legibility (172 tests green). Final blind verdict was still pending at
  write time.
- **P1 editor shell** - lost all four blind rounds (PICO-8 SPLORE and
  SmileBASIC won). Each round rebuilt more: command palette, focus ring,
  tool icons, context panel, then a couch-scale type redesign with 48px
  targets and a workspace hero panel. The critic's final report described a
  "3D viewport" that does not exist in EZCode, which suggests its reading of
  dense 720p UI had reached its limit. This is the one piece where the
  benchmark still wins, and it is reported as such.

## Honest limitations

- The critics judge downscaled screenshots; for dense 720p UI they
  occasionally misread content. Verdicts were cross-checked against the
  answer keys and pixel statistics, and ambiguous ones were treated as losses.
- No verified PICO-8 code-editor still was obtainable for reference; the
  PICO-8 console screen stood in for its code workflow.
- Project storage is simulated (`user://projects/ezcode`, override with
  `EZCODE_PROJECTS_ROOT`); free space is a quota.
- Lua is native (GDExtension, Godot-cpp pinned to a 4.7 commit); other platforms build the same extension. Performance figures on low-power hardware are documented projections, not console measurements.
- No physical gamepad was available; controller paths were exercised through
  the input map and headless probes.
- Autosave dirtiness is signal-based; some in-tool edits may not mark dirty.
- Sprite thumbnails and cartridge labels are procedurally drawn.
- The graph trace evaluates simple expressions; Lua-only expressions show
  verbatim.

## Addendum - menu, online levels and the level server

- **Main menu** (`src/menu/`) is the boot scene: Create, Online Play,
  Online Co-op, Online Levels, Settings, Quit. Online Play and Co-op share a
  real ENet LAN lobby (roster, ready, start); game-state sync is not
  implemented, and the UI says so.
- **Online Levels** (`src/online/`) browses a bundled catalog and an optional
  HTTP source (`EZCODE_LEVELS_URL` or `[online] catalog_url` in
  `user://online_levels.cfg`), installs levels through the project store,
  and can publish the current project to a server configured from the UI.
- **Level server** (`server/`): a dependency-free Python API for
  self-hosters - catalog, payload download, publish, likes, delete - with
  file storage, Docker, tests and a GitHub Action. Self-hosting is intended,
  since players share servers on forums.
- **Static mirror** (`web/`): a Pages-deployable catalog built from level
  folders by a GitHub Action, for read-only sharing.
- **Settings** (P1): UI scale, Wide/Compact layout, input mode, remappable
  actions, and controller/keyboard glyphs that follow connected devices and
  the actual bindings.

## AI disclosure

This project was made mostly with AI. I have NOT read the code or the
package - I am not a professional programmer. I only came up with the idea,
and I playtest a lot to make sure the quality is acceptable.
