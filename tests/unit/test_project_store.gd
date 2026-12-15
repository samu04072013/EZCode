extends TestCase
## P5 - project persistence on the simulated project storage.

const StoreScript := preload("res://src/io/project_store.gd")
const BrowserModel := preload("res://src/io/project_browser_model.gd")

var _root := ""
var _prev_env := ""
var _store: Variant


func before_each() -> void:
	_prev_env = OS.get_environment("EZCODE_PROJECTS_ROOT")
	_root = "/tmp/opencode/p5_test_%d_%d" % [Time.get_ticks_usec(), randi() % 100000]
	DirAccess.make_dir_recursive_absolute(_root)
	OS.set_environment("EZCODE_PROJECTS_ROOT", _root)
	_store = StoreScript.new()


func after_each() -> void:
	OS.set_environment("EZCODE_PROJECTS_ROOT", _prev_env)
	_remove_tree(_root)


# --------------------------------------------------------------------------
# Roundtrip
# --------------------------------------------------------------------------

func test_save_and_load_roundtrip() -> void:
	var p := ProjectData.new_demo()
	var path: String = _store.ensure_projects_root().path_join("neon_pong.ezp")
	assert_eq(_store.save(p, path), OK, "save")
	assert_true(FileAccess.file_exists(path))

	var q: ProjectData = _store.load_project(path)
	assert_not_null(q, "load")
	if q == null:
		return
	assert_eq(q.project_name, p.project_name)
	assert_eq(q.entry_script, p.entry_script)
	assert_eq(q.scripts.size(), p.scripts.size())
	assert_eq(String(q.scripts["main.lua"]), String(p.scripts["main.lua"]))
	assert_eq(String(q.scripts["lib/util.lua"]), String(p.scripts["lib/util.lua"]))

	# Sprite binary data, palette and integer fields.
	assert_eq(q.sprites.size(), p.sprites.size())
	assert_eq(int(q.sprites["ball"]["w"]), 8)
	assert_eq(int(q.sprites["ball"]["h"]), 8)
	var pa: PackedByteArray = p.sprites["ball"]["frames"][0]["pixels"]
	var qa: PackedByteArray = q.sprites["ball"]["frames"][0]["pixels"]
	assert_eq(qa.size(), pa.size())
	assert_true(qa == pa, "sprite pixels survive the archive")
	assert_eq(typeof(q.sprites["ball"]["frames"][0]["duration_ms"]), TYPE_INT)
	var pp: PackedColorArray = p.sprites["ball"]["palette"]
	var qp: PackedColorArray = q.sprites["ball"]["palette"]
	assert_eq(qp.size(), pp.size())
	assert_true(pp[6].is_equal_approx(qp[6]), "palette colors survive")

	# Sounds.
	assert_eq(int(q.sounds["blip"]["bpm"]), 140)
	assert_eq(int(q.sounds["blip"]["steps"]), 16)
	var note: Dictionary = q.sounds["blip"]["channels"][0]["notes"][0]
	assert_eq(int(note["step"]), 0)
	assert_eq(int(note["note"]), 72)
	assert_eq(typeof(note["step"]), TYPE_INT)

	# Graphs, including Vector2 positions and integer connection ids.
	assert_eq(q.graphs["on_start"]["nodes"].size(), p.graphs["on_start"]["nodes"].size())
	var pos: Vector2 = q.graphs["on_start"]["nodes"][1]["pos"]
	assert_true(pos.is_equal_approx(Vector2(330, 60)), "node position survives")
	var conn: Dictionary = q.graphs["on_start"]["connections"][0]
	assert_eq(typeof(conn["from"]), TYPE_INT)
	assert_eq(int(conn["from"]), 1)
	assert_eq(int(conn["to"]), 2)

	# Settings.
	assert_eq(String(q.settings["target_mode"]), "tv")
	assert_eq(int(q.settings["autosave_seconds"]), 60)


func test_save_writes_metadata_and_thumbnail() -> void:
	var p := ProjectData.new_demo()
	var path: String = _store.ensure_projects_root().path_join("meta.ezp")
	assert_eq(_store.save(p, path), OK)
	var info: Dictionary = _store.project_info(path)
	assert_true(bool(info["ok"]), "project info reads back")
	assert_eq(String(info["name"]), "Neon Pong")
	assert_eq(int(info["counts"]["scripts"]), p.scripts.size())
	assert_eq(int(info["counts"]["sprites"]), p.sprites.size())
	assert_eq(int(info["counts"]["sounds"]), p.sounds.size())
	assert_eq(int(info["counts"]["graphs"]), p.graphs.size())
	assert_true(info["thumbnail"] is Image, "thumbnail generated")
	assert_gt(float(int(info["size"])), 0.0)


# --------------------------------------------------------------------------
# Atomic saves
# --------------------------------------------------------------------------

func test_atomic_save_keeps_backup_and_leaves_no_temp() -> void:
	var p := ProjectData.new_demo()
	var path: String = _store.ensure_projects_root().path_join("atomic.ezp")
	assert_eq(_store.save(p, path), OK)
	p.project_name = "Atomic v2"
	assert_eq(_store.save(p, path), OK)

	var names := _files_in(_store.ensure_projects_root())
	assert_false(names.has("atomic.ezp.tmp"), "no .tmp left behind")
	assert_false(names.has("atomic.ezp.bak.tmp"), "no backup temp left behind")
	assert_true(names.has("atomic.ezp.bak"), "previous save kept as .bak")

	var backup: ProjectData = _store.load_project(path + ".bak")
	assert_not_null(backup)
	assert_eq(backup.project_name, "Neon Pong")
	var current: ProjectData = _store.load_project(path)
	assert_eq(current.project_name, "Atomic v2")


func test_save_creates_missing_directories() -> void:
	var p := ProjectData.new()
	p.project_name = "Nested"
	var path: String = _store.projects_root().path_join("a/b/c/nested.ezp")
	assert_eq(_store.save(p, path), OK)
	assert_true(FileAccess.file_exists(path))
	assert_not_null(_store.load_project(path))


func test_refuses_saves_outside_sd() -> void:
	var p := ProjectData.new()
	var outside := "/tmp/opencode/p5_escape.ezp"
	if FileAccess.file_exists(outside):
		DirAccess.remove_absolute(outside)
	assert_ne(_store.save(p, outside), OK)
	assert_false(FileAccess.file_exists(outside))
	assert_ne(_store.save(p, _root + "/../p5_escape_up.ezp"), OK)
	assert_false(FileAccess.file_exists("/tmp/opencode/p5_escape_up.ezp"))


# --------------------------------------------------------------------------
# Robustness
# --------------------------------------------------------------------------

func test_corrupt_archives_return_null_without_crashing() -> void:
	var root: String = _store.ensure_projects_root()

	var garbage := root.path_join("garbage.ezp")
	var f := FileAccess.open(garbage, FileAccess.WRITE)
	f.store_string("this is definitely not a zip archive")
	f.close()
	assert_null(_store.load_project(garbage))
	assert_true(_store.last_error.length() > 0, "an error message is set")

	var no_doc := root.path_join("no_doc.ezp")
	_write_zip(no_doc, {"meta.json": "{\"name\":\"x\"}"})
	assert_null(_store.load_project(no_doc))

	var bad_json := root.path_join("bad_json.ezp")
	_write_zip(bad_json, {"project.json": "{oops"})
	assert_null(_store.load_project(bad_json))

	var wrong_shape := root.path_join("wrong_shape.ezp")
	_write_zip(wrong_shape, {"project.json": "[1, 2, 3]"})
	assert_null(_store.load_project(wrong_shape))

	assert_null(_store.load_project(root.path_join("missing.ezp")))
	assert_true(_store.last_error.length() > 0)


func test_malformed_document_shapes_fail_cleanly() -> void:
	var root: String = _store.ensure_projects_root()

	var bad_scripts := root.path_join("bad_scripts.ezp")
	_write_zip(bad_scripts, {"project.json": JSON.stringify({
		"format_version": 1, "scripts": [1, 2, 3],
	})})
	assert_null(_store.load_project(bad_scripts))
	assert_true(_store.last_error.to_lower().contains("malformed"), _store.last_error)

	var bad_sprites := root.path_join("bad_sprites.ezp")
	_write_zip(bad_sprites, {"project.json": JSON.stringify({
		"format_version": 1, "sprites": "nope",
	})})
	assert_null(_store.load_project(bad_sprites))

	# Nested garbage must not crash the integer normalizer.
	var weird := root.path_join("weird.ezp")
	_write_zip(weird, {"project.json": JSON.stringify({
		"format_version": 1,
		"sprites": {"x": {"w": 8, "h": 8, "frames": "nope"}},
		"sounds": {"y": {"channels": 7}},
		"graphs": {"g": {"nodes": "nope", "connections": 5}},
	})})
	var q: ProjectData = _store.load_project(weird)
	assert_not_null(q, "nested garbage is tolerated")
	if q != null:
		assert_eq(String(q.sprites["x"]["frames"]), "nope")
		assert_eq(int(q.sprites["x"]["w"]), 8)


func test_legacy_archive_without_meta() -> void:
	var path: String = _store.ensure_projects_root().path_join("bare.ezp")
	_write_zip(path, {"project.json": JSON.stringify(ProjectData.new_demo().to_dict())})
	assert_not_null(_store.load_project(path))
	var info: Dictionary = _store.project_info(path)
	assert_true(bool(info["ok"]), "browser falls back to the document")
	assert_eq(String(info["name"]), "Neon Pong")
	assert_eq(int(info["counts"]["scripts"]), 2)


func test_refuses_unsafe_zip_entries() -> void:
	var path: String = _store.ensure_projects_root().path_join("evil.ezp")
	var doc := ProjectData.new_demo().to_dict()
	_write_zip(path, {
		"project.json": JSON.stringify(doc),
		"../escape.txt": "boom",
	})
	assert_null(_store.load_project(path))
	assert_true(_store.last_error.to_lower().contains("unsafe"), _store.last_error)

	var absolute: String = _store.ensure_projects_root().path_join("absolute.ezp")
	_write_zip(absolute, {
		"project.json": JSON.stringify(doc),
		"/etc/passwd": "boom",
	})
	assert_null(_store.load_project(absolute))


func test_migration_from_v1_meta() -> void:
	var root: String = _store.ensure_projects_root()
	var path := root.path_join("legacy.ezp")
	var doc := ProjectData.new_demo().to_dict()
	doc.erase("format_version")  # pre-versioned document
	var meta := {"name": "Legacy Cart", "version": "0.4", "modified": 123456}
	_write_zip(path, {
		"meta.json": JSON.stringify(meta),
		"project.json": JSON.stringify(doc),
	})

	var q: ProjectData = _store.load_project(path)
	assert_not_null(q, "legacy archive loads")
	if q == null:
		return
	assert_eq(q.project_name, "Neon Pong")
	# JSON numbers are normalized back to the schema's integer fields.
	assert_eq(typeof(q.graphs["on_start"]["connections"][0]["from"]), TYPE_INT)
	assert_eq(typeof(q.sounds["blip"]["channels"][0]["notes"][0]["step"]), TYPE_INT)

	var info: Dictionary = _store.project_info(path)
	assert_true(bool(info["ok"]))
	assert_eq(String(info["name"]), "Legacy Cart")
	assert_true(int(info["format_version"]) >= 2, "meta migrated to the current version")


# --------------------------------------------------------------------------
# Browsing
# --------------------------------------------------------------------------

func test_list_projects_after_saves() -> void:
	var root: String = _store.ensure_projects_root()
	var a := ProjectData.new_demo()
	a.project_name = "Alpha"
	var b := ProjectData.new_demo()
	b.project_name = "Beta"
	assert_eq(_store.save(a, root.path_join("alpha.ezp")), OK)
	assert_eq(_store.save(b, root.path_join("beta.ezp")), OK)
	var f := FileAccess.open(root.path_join("notes.txt"), FileAccess.WRITE)
	f.store_string("not a project")
	f.close()

	var list: Array = _store.list_projects()
	assert_eq(list.size(), 2, "only .ezp files are listed")
	var names: Array = []
	for entry in list:
		names.append(String(entry["name"]))
		assert_true(String(entry["path"]).ends_with(".ezp"))
		assert_true(int(entry["modified"]) > 0)
	assert_true(names.has("Alpha"))
	assert_true(names.has("Beta"))


func test_rename_and_delete() -> void:
	var root: String = _store.ensure_projects_root()
	var p := ProjectData.new_demo()
	var old := root.path_join("neon_pong.ezp")
	assert_eq(_store.save(p, old), OK)

	var renamed: String = _store.rename_project(old, "Cool Game")
	assert_eq(renamed, root.path_join("cool_game.ezp"))
	assert_false(FileAccess.file_exists(old), "old file removed")
	var q: ProjectData = _store.load_project(renamed)
	assert_not_null(q)
	assert_eq(q.project_name, "Cool Game")

	# Name collision is refused, nothing is lost.
	var other := root.path_join("other.ezp")
	assert_eq(_store.save(ProjectData.new_demo(), other), OK)
	assert_eq(_store.rename_project(renamed, "Other"), "")
	assert_true(FileAccess.file_exists(renamed))

	assert_eq(_store.delete_project(renamed), OK)
	assert_false(FileAccess.file_exists(renamed))
	assert_null(_store.load_project(renamed))


func test_duplicate_project() -> void:
	var root: String = _store.ensure_projects_root()
	var src := root.path_join("neon_pong.ezp")
	assert_eq(_store.save(ProjectData.new_demo(), src), OK)

	var copy: String = _store.duplicate_project(src, "My Copy")
	assert_eq(copy, root.path_join("my_copy.ezp"))
	var q: ProjectData = _store.load_project(copy)
	assert_eq(q.project_name, "My Copy")
	assert_eq(_store.duplicate_project(src), root.path_join("neon_pong_copy.ezp"))


func test_paths_and_free_space() -> void:
	var p := ProjectData.new_demo()
	var path: String = _store.default_save_path(p)
	assert_true(path.begins_with(_store.ensure_projects_root()))
	assert_true(path.ends_with("neon_pong.ezp"))
	assert_true(_store.sd_capacity() > 0)
	assert_true(_store.free_space() > 0)
	assert_true(_store.free_space() <= _store.sd_capacity())
	var before: int = _store.free_space()
	assert_eq(_store.save(p, path), OK)
	assert_true(_store.free_space() < before, "saving consumes simulated space")


# --------------------------------------------------------------------------
# Performance
# --------------------------------------------------------------------------

func test_large_project_save_is_quick() -> void:
	var p := ProjectData.new()
	p.project_name = "Big Cart"
	var w := 512
	var h := 512
	var frames: Array = []
	var frame_bytes: Array = []
	var seed := 12345
	for f in 4:
		var px := PackedByteArray()
		px.resize(w * h)
		for i in px.size():
			seed = (seed * 1664525 + 1013904223) & 0x7fffffff
			px[i] = (seed >> 16) % 16
		frame_bytes.append(px)
		frames.append({"pixels": px, "duration_ms": 80})
	p.sprites["big"] = {
		"w": w, "h": h,
		"palette": PackedColorArray(ProjectData.DEFAULT_PALETTE),
		"frames": frames,
	}
	p.scripts["main.lua"] = "-- a fairly long script\n".repeat(4000)

	var path: String = _store.ensure_projects_root().path_join("big.ezp")
	var t0 := Time.get_ticks_msec()
	assert_eq(_store.save(p, path), OK)
	var save_ms := Time.get_ticks_msec() - t0
	t0 = Time.get_ticks_msec()
	var q: ProjectData = _store.load_project(path)
	var load_ms := Time.get_ticks_msec() - t0

	assert_not_null(q)
	if q == null:
		return
	assert_eq(q.sprites["big"]["frames"].size(), 4)
	assert_eq(int(q.sprites["big"]["frames"][0]["pixels"].size()), w * h)
	assert_true(q.sprites["big"]["frames"][3]["pixels"] == frame_bytes[3], "1 MB of pixel data roundtrips")
	assert_eq(String(q.scripts["main.lua"]).length(), String(p.scripts["main.lua"]).length())
	var size_kb := int(_file_size(path) / 1024.0)
	print("      [p5] 1 MB project: save %d ms, load %d ms, %d KB on disk" % [save_ms, load_ms, size_kb])
	assert_true(save_ms < 10000, "save is not pathologically slow (%d ms)" % save_ms)
	assert_true(load_ms < 10000, "load is not pathologically slow (%d ms)" % load_ms)


# --------------------------------------------------------------------------
# Browser model (search, row verbs, dirty indicator)
# --------------------------------------------------------------------------

func test_search_filters_projects() -> void:
	var entries: Array = [
		{"name": "Neon Pong", "path": "user://projects/ezcode/neon_pong.ezp"},
		{"name": "Star Drifter", "path": "user://projects/ezcode/star_drifter.ezp"},
		{"name": "Chip Tune", "path": "user://projects/ezcode/chip_tune.ezp"},
	]
	assert_eq(BrowserModel.filter_entries(entries, "").size(), 3)
	assert_eq(BrowserModel.filter_entries(entries, "star").size(), 1)
	assert_eq(BrowserModel.filter_entries(entries, "PONG").size(), 1)
	assert_eq(BrowserModel.filter_entries(entries, "star drifter").size(), 1, "all terms must match")
	assert_eq(BrowserModel.filter_entries(entries, "star pong").size(), 0)
	assert_eq(BrowserModel.filter_entries(entries, "ezp").size(), 3, "paths are searchable")
	assert_eq(BrowserModel.filter_entries(entries, "  ").size(), 3, "blank query keeps all")


func test_row_verb_state() -> void:
	var ok: Dictionary = BrowserModel.verbs_for({"path": "user://x/alpha.ezp"})
	assert_true(bool(ok["open"]))
	assert_true(bool(ok["rename"]))
	assert_true(bool(ok["duplicate"]))
	assert_true(bool(ok["delete"]))

	var broken: Dictionary = BrowserModel.verbs_for({"path": "user://x/bad.ezp", "broken": true})
	assert_false(bool(broken["open"]), "broken archive cannot be opened")
	assert_false(bool(broken["rename"]))
	assert_false(bool(broken["duplicate"]))
	assert_true(bool(broken["delete"]), "broken archive can still be deleted")

	var none: Dictionary = BrowserModel.verbs_for({})
	assert_false(bool(none["open"]))
	assert_false(bool(none["delete"]))


func test_dirty_indicator_tracks_edits() -> void:
	var p := ProjectData.new_demo()
	var model := BrowserModel.new()
	var fp: int = BrowserModel.fingerprint(p)
	model.reset("user://x/neon_pong.ezp", fp)
	assert_false(model.is_dirty(p), "fresh baseline is clean")
	var clean: Dictionary = model.dirty_state(p, "user://x/neon_pong.ezp")
	assert_false(bool(clean["dirty"]))
	assert_eq(String(clean["tone"]), "ok")

	# Script edit is detected.
	p.scripts["main.lua"] = String(p.scripts["main.lua"]) + "\n-- edit"
	assert_true(model.is_dirty(p), "script edits make it dirty")
	var dirty: Dictionary = model.dirty_state(p, "user://x/neon_pong.ezp")
	assert_true(bool(dirty["dirty"]))
	assert_eq(String(dirty["tone"]), "warn")
	assert_true(String(dirty["text"]).to_lower().contains("unsaved"))

	# Sprite pixel edit is detected too (content hashing, not just sizes).
	model.reset("user://x/neon_pong.ezp", BrowserModel.fingerprint(p))
	assert_false(model.is_dirty(p))
	p.sprites["ball"]["frames"][0]["pixels"][0] = 9
	assert_true(model.is_dirty(p), "sprite pixel edits make it dirty")

	# A project that has never been saved has no baseline.
	var unsaved: Dictionary = model.dirty_state(p, "")
	assert_true(bool(unsaved["dirty"]))
	assert_true(String(unsaved["text"]).to_lower().contains("unsaved"))


func test_browser_formatting() -> void:
	assert_eq(BrowserModel.fmt_bytes(512), "512 B")
	assert_eq(BrowserModel.fmt_bytes(2048), "2.0 KB")
	assert_eq(BrowserModel.fmt_bytes(3 * 1024 * 1024), "3.0 MB")
	var now := 1_800_000_000
	assert_eq(BrowserModel.fmt_modified(now - 20, now), "just now")
	assert_eq(BrowserModel.fmt_modified(now - 120, now), "2 min ago")
	assert_eq(BrowserModel.fmt_modified(now - 7200, now), "2 h ago")
	assert_eq(BrowserModel.fmt_modified(0, now), "unknown")
	assert_eq(BrowserModel.fmt_counts({"scripts": 2, "sprites": 1, "sounds": 0, "graphs": 3}),
		"2 scripts · 1 sprite · 3 graphs")
	assert_eq(BrowserModel.fmt_counts({}), "empty project")


# --------------------------------------------------------------------------
# Helpers
# --------------------------------------------------------------------------

func _write_zip(path: String, entries: Dictionary) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var zip := ZIPPacker.new()
	assert_eq(zip.open(path), OK)
	for entry_name in entries:
		assert_eq(zip.start_file(String(entry_name)), OK)
		assert_eq(zip.write_file(String(entries[entry_name]).to_utf8_buffer()), OK)
		assert_eq(zip.close_file(), OK)
	assert_eq(zip.close(), OK)


func _files_in(path: String) -> Array:
	var out: Array = []
	var da := DirAccess.open(path)
	if da == null:
		return out
	out.append_array(da.get_files())
	return out


func _file_size(path: String) -> int:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return 0
	return f.get_length()


func _remove_tree(path: String) -> void:
	var da := DirAccess.open(path)
	if da == null:
		return
	for file_name in da.get_files():
		DirAccess.remove_absolute(path.path_join(file_name))
	for sub in da.get_directories():
		_remove_tree(path.path_join(sub))
	DirAccess.remove_absolute(path)
