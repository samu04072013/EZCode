# `.ezp` project format

One EZCode project is one `.ezp` file: an ordinary ZIP archive. A project
lives under the project root returned by `ProjectIO.projects_root()` (simulated as
`user://projects/ezcode/` on desktop; `EZCODE_PROJECTS_ROOT` overrides the root;
other platforms can point it at their own storage directory.

```
my_game.ezp
├── project.json           ProjectData.to_dict() - the whole document
├── meta.json              browser metadata (see below)
└── assets/
    └── thumbnail.png      96x54 cartridge label drawn from the project
```

`project.json` is the exact dictionary produced by `ProjectData.to_dict()`
(scripts, sprites, sounds, graphs, settings), so `ProjectData.from_dict()`
reads it back. Binary data (sprite pixels, palettes) is embedded with the
existing typed-JSON encoding of the core data model.

## meta.json

```json
{
  "format_version": 2,
  "name": "Neon Pong",
  "app_version": "1.0",
  "engine": "Godot 4.7.2.stable...",
  "created": 1765800000,
  "modified": 1765800123,
  "modified_iso": "2026-12-15T08:42:03Z",
  "entry_script": "main.lua",
  "counts": {"scripts": 2, "sprites": 2, "sounds": 2, "graphs": 1},
  "summary": "Neon Pong - 2 scripts, 2 sprites, 2 sounds, 1 graphs",
  "thumbnail": "assets/thumbnail.png"
}
```

`created` is preserved when a project is overwritten. The project browser
reads only `meta.json` and the thumbnail to build the list, so listing does
not load whole documents.

## Atomic saves

`ProjectStore.save()` never writes the target in place:

1. write the archive to `<path>.tmp`;
2. reopen it and compare `project.json` byte-for-byte with what was written,
   and check the name in `meta.json`;
3. copy the previous `<path>` to `<path>.bak` (replacing the old backup);
4. rename `<path>.tmp` over `<path>` (atomic on POSIX filesystems).

A crash or a full project storage at any point leaves either the old project, the
new project, or both (plus the backup) - never a half-written `.ezp`. The
project browser exposes the backup as "Restore previous save (.bak)".

## Migration

`_migrate_meta()` upgrades `meta.json`:

- v1 (no `format_version`) had only `{name, version, modified}`; the browser
  fields are filled in and `format_version` becomes 2.
- archives without `meta.json` are read from `project.json` itself.
- newer `format_version` values are read forward-compatibly.

`_migrate_project_dict()` upgrades `project.json`:

- a missing `format_version` is a pre-versioned document and is stamped 1;
- JSON turns every number into a float, so known integer fields (graph ids,
  sound steps, sprite dimensions and frame durations) are restored to ints.

## Safety

Every ZIP entry name is checked before use: absolute paths, drive letters
and `..` segments are rejected, and the archive is refused with a clear
error. Save paths are resolved with `simplify_path()` and must stay inside
the SD root. Corrupt archives (bad ZIP, bad JSON, wrong field shapes) return
`null` with a message in `last_error` - they never crash the editor.

## Free space

Godot has no portable "disk free" API, so the browser shows a simulated
512 MB quota (`EZCODE_PROJECT_QUOTA` overrides it) minus the bytes actually
used under the SD root.
