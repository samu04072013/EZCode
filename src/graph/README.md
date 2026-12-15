# Logic graph editor (P3)

Visual node editor for game logic. Graphs live in `ProjectData.graphs` and
compile to real Lua 5.4 that is always visible in the read-only preview pane.

## Files

| File | Role |
| --- | --- |
| `graph_view.tscn` / `graph_view.gd` | Editor UI: toolbar, GraphEdit canvas, palette, inspector, Lua preview, dialogs |
| `graph_model.gd` | Pure data model + connection validation + project serialization |
| `graph_codegen.gd` | Graph -> Lua compiler and `main.lua` bridge insertion |
| `node_defs.gd` | Node type registry: ports, properties, family colors, palette filter |
| `graph_node.gd` | One canvas node (`GraphNode` subclass): family-tinted title bar, port rows, summary |

Everything except `graph_view.gd` / `graph_node.gd` is UI-free and covered by
`tests/unit/test_graph_editor.gd` under the headless runner.

## Project schema

`ProjectData.graphs` is a `String id -> Dictionary` map:

```gdscript
{
  "logic": {
    "nodes": [ { "id": 1, "type": "event_on_start", "pos": Vector2(80, 80), "props": {} } ],
    "connections": [ { "from": 1, "from_port": 0, "to": 2, "to_port": 0 } ]
  }
}
```

`from_port` / `to_port` are indexes into the node type's output / input port
lists (`node_defs.gd`). Positions serialize as Vector2 through
`ProjectData.to_dict()` / `from_dict()`.

## Node types

| Family (color) | Types |
| --- | --- |
| Event (mint) | `event_on_start`, `event_on_update`, `event_on_input` |
| Action (cyan) | `action_print`, `action_set_var`, `action_play_sound` |
| Logic (violet) | `branch_if`, `math_op` |
| Lua (amber) | `call_lua` |

Ports are typed: exec (mint) and value (violet). `math_op` produces a value that
can be wired into `branch_if`'s `cond` input, inlining the expression in the
generated `if`.

Legacy type names from older projects (`event_start`, ...) are normalized on
load (`GraphNodeDefs.ALIASES`).

## Connection rules

`GraphModel.validate_connection()` rejects self loops, duplicates, missing
ports, exec/value mismatches and a second connection into a value input. Exec
inputs may merge several flows.

## Code generation convention

Each event node compiles to an exported function:

```lua
function graph_on_start()
  print("Hello from the graph!")
  speed = 120
  sfx("blip")
end
```

- `event_on_update` -> `graph_on_update(dt)`
- `event_on_input` -> `graph_on_input()` wrapping the chain in `if btn("a") then ... end`
- Duplicate events get `_2`, `_3` suffixes.
- Branches become `if cond then ... else ... end`; cycles are skipped with a
  comment; output is capped at 4000 lines.

"Export Lua" writes this to `ProjectData.scripts["graph_<id>.lua"]`.
"Insert call" appends an idempotent bridge to `main.lua` that wraps the global
`start()` / `update(dt)` and calls the generated functions (input events are
polled inside update).

## Controls

- Canvas: A / click "Node" opens the palette, B deselects, X deletes the
  selected node with confirmation, d-pad (or left stick) nudges the selected
  node, right-click opens the palette at the cursor.
- L / R (shoulders) cycle canvas -> inspector -> Lua preview.
- Palette: type to filter, up/down to choose, A / Enter to add.
- Inspector: title and property editors, per-port Link/Disconnect for
  controller-friendly wiring, Delete node.
- Mouse: drag nodes, drag ports to connect, drag a connection end to empty
  space to create + connect a node, right-click to disconnect.

## Verify

```bash
tests/run_tests.sh
godot --path . tools/capture.tscn -- --out=evidence/build/p3/graph_tv.png --tool=graph --mode=tv
godot --path . tools/capture.tscn -- --out=evidence/build/p3/graph_tv_palette.png --tool=graph --mode=tv --extra=palette
godot --path . tools/capture.tscn -- --out=evidence/build/p3/graph_tv_inspector.png --tool=graph --mode=tv --extra=inspector
godot --path . tools/capture.tscn -- --out=evidence/build/p3/graph_tv_link.png --tool=graph --mode=tv --extra=link
godot --path . tools/capture.tscn -- --out=evidence/build/p3/graph_tv_confirm.png --tool=graph --mode=tv --extra=confirm
godot --path . tools/capture.tscn -- --out=evidence/build/p3/graph_handheld.png --tool=graph --mode=handheld
```
