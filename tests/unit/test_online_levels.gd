extends TestCase
## P10 - Online Levels browser: catalog parsing, search/filter/sort, likes,
## installed detection and install/remove through the real ProjectStore on a
## temp project root (EZCODE_PROJECTS_ROOT, like the other storage tests).

const Model := preload("res://src/online/levels_model.gd")
const StateScript := preload("res://src/online/levels_state.gd")
const InstallerScript := preload("res://src/online/level_installer.gd")
const SourceScript := preload("res://src/online/levels_source.gd")
const SourceSetScript := preload("res://src/online/levels_source_set.gd")
const PublisherScript := preload("res://src/online/levels_publisher.gd")
const StoreScript := preload("res://src/io/project_store.gd")

var _root := ""
var _prev_env := ""
var _cfg := ""
var _store: Variant
var _state: Variant
var _installer: Variant


func before_each() -> void:
	_prev_env = OS.get_environment("EZCODE_PROJECTS_ROOT")
	_root = "/tmp/opencode/p10_test_%d_%d" % [Time.get_ticks_usec(), randi() % 100000]
	DirAccess.make_dir_recursive_absolute(_root)
	OS.set_environment("EZCODE_PROJECTS_ROOT", _root)
	_cfg = _root.path_join("online_levels.cfg")
	_store = StoreScript.new()
	_state = StateScript.new(_cfg)
	_state.load_state()
	_installer = InstallerScript.new(_store, _state)


func after_each() -> void:
	OS.set_environment("EZCODE_PROJECTS_ROOT", _prev_env)
	_remove_tree(_root)


# --------------------------------------------------------------------------
# Catalog
# --------------------------------------------------------------------------

func test_shipped_catalog_parses_and_ships_payloads() -> void:
	var levels: Array = Model.load_catalog()
	assert_true(levels.size() >= 5, "at least five bundled levels")
	assert_eq(levels.size(), 6, "the shipped catalog has six levels")
	var ids := {}
	for level in levels:
		var id := String(level["id"])
		assert_true(id != "")
		assert_false(ids.has(id), "id unique: %s" % id)
		ids[id] = true
		assert_true(String(level["title"]) != "")
		assert_true(String(level["author"]) != "")
		assert_true(String(level["description"]) != "")
		assert_true(level["tags"] is Array and not (level["tags"] as Array).is_empty())
		assert_gt(float(level["likes"]), 0.0)
		assert_gt(float(level["size_kb"]), 0.0)
		assert_true(String(level["updated"]).length() >= 10)
		assert_true(String(level["payload"]).begins_with("res://src/online/levels/"))
		assert_true(FileAccess.file_exists(String(level["payload"])),
			"payload shipped for %s" % id)
	assert_true(ids.has("neon_runner"))
	assert_true(ids.has("gravity_golf"))


func test_every_payload_is_a_loadable_project() -> void:
	for level in Model.load_catalog():
		var project: ProjectData = _store.load_project(String(level["payload"]))
		assert_not_null(project, "payload loads: %s" % String(level["id"]))
		if project != null:
			assert_eq(project.project_name, String(level["title"]))
			assert_true(project.scripts.size() > 0, "payload has scripts")
			assert_true(project.sprites.size() > 0, "payload has sprites")
			assert_true(project.graphs.size() > 0, "payload has graphs")


func test_catalog_rejects_malformed_entries() -> void:
	var levels: Array = Model.parse_catalog({"levels": [
		{"id": "good", "title": "Good Level", "likes": "7", "tags": ["A", 5], "size_kb": "12"},
		{"id": "", "title": "No Id"},
		{"id": "no_title"},
		"junk",
		42,
		{"id": "good", "title": "Duplicate Id"},
		{"id": "neg", "title": "Negative", "likes": -5, "size_kb": 0},
	]})
	assert_eq(levels.size(), 2, "only the two valid, unique entries survive")
	assert_eq(String(levels[0]["id"]), "good")
	assert_eq(int(levels[0]["likes"]), 7, "numeric strings coerce")
	assert_eq(int(levels[0]["size_kb"]), 12)
	assert_eq(String(levels[0]["payload"]), "res://src/online/levels/good.ezp")
	assert_eq(String(levels[0]["category"]), "A", "category falls back to the first tag")
	assert_eq(int(levels[1]["likes"]), 0, "negative likes clamp")
	assert_eq(int(levels[1]["size_kb"]), 1, "zero size clamps to 1 KB")
	assert_eq(Model.parse_catalog("nope").size(), 0)
	assert_eq(Model.parse_catalog([1, {"id": "x"}]).size(), 0)


# --------------------------------------------------------------------------
# Search / filter / sort
# --------------------------------------------------------------------------

func test_search_matches_title_author_tags_and_description() -> void:
	var levels := _fixture()
	assert_eq(Model.filter_levels(levels, "space").size(), 2, "tag and description")
	assert_eq(Model.filter_levels(levels, "ann").size(), 2, "author")
	assert_eq(String(Model.filter_levels(levels, "farm")[0]["id"]), "beta", "title, case-insensitive")
	assert_eq(String(Model.filter_levels(levels, "ZERO-G")[0]["id"]), "gamma", "description")
	assert_eq(Model.filter_levels(levels, "space fast").size(), 1, "all terms must match")
	assert_eq(Model.filter_levels(levels, "space farm").size(), 0)
	assert_eq(Model.filter_levels(levels, "   ").size(), 4, "blank query keeps all")


func test_category_filter_combines_with_search() -> void:
	var levels := _fixture()
	var categories := Model.categories(levels)
	assert_eq(String(categories[0]), "All")
	assert_eq(categories.size(), 5)
	assert_true(categories.has("Puzzle"))
	assert_eq(Model.filter_levels(levels, "", "Puzzle").size(), 1)
	assert_eq(String(Model.filter_levels(levels, "", "Puzzle")[0]["id"]), "gamma")
	assert_eq(Model.filter_levels(levels, "space", "Puzzle").size(), 1)
	assert_eq(Model.filter_levels(levels, "farm", "Puzzle").size(), 0)
	assert_eq(Model.filter_levels(levels, "", "All").size(), levels.size())


func test_sort_popular_new_small() -> void:
	var levels := _fixture()

	var popular := Model.sort_levels(levels, "popular")
	assert_eq(String(popular[0]["id"]), "beta", "most liked first")
	var prev := 999999
	for level in popular:
		assert_true(int(level["likes"]) <= prev, "popular is descending")
		prev = int(level["likes"])

	var fresh := Model.sort_levels(levels, "new")
	assert_eq(String(fresh[0]["id"]), "beta", "newest update first")
	assert_eq(String(fresh[fresh.size() - 1]["id"]), "gamma", "oldest last")

	var small := Model.sort_levels(levels, "small")
	assert_eq(String(small[0]["id"]), "delta", "smallest payload first")
	assert_eq(String(small[small.size() - 1]["id"]), "gamma", "biggest payload last")
	prev = -1
	for level in small:
		assert_true(int(level["size_kb"]) >= prev, "small is ascending")
		prev = int(level["size_kb"])

	# A local like feeds the Popular order.
	var boosted := Model.sort_levels(levels, "popular", {"gamma": 1000})
	assert_eq(String(boosted[0]["id"]), "gamma")

	# apply() runs filter + sort in one shot.
	var applied := Model.apply(levels, "ann", "Puzzle", "new")
	assert_eq(applied.size(), 1)
	assert_eq(String(applied[0]["id"]), "gamma")


# --------------------------------------------------------------------------
# Likes + installed state
# --------------------------------------------------------------------------

func test_like_toggle_persists_in_config() -> void:
	var level: Dictionary = _fixture()[0]
	var id := String(level["id"])
	var base := int(level["likes"])
	assert_false(_state.is_liked(id))
	assert_eq(_state.effective_likes(level), base)

	assert_true(_state.toggle_like(id), "first toggle likes")
	assert_true(_state.is_liked(id))
	assert_eq(_state.effective_likes(level), base + 1)
	assert_eq(_state.like_bonus().size(), 1)
	assert_eq(_state.save_state(), OK)
	assert_true(FileAccess.file_exists(_cfg))

	var reloaded: Variant = StateScript.new(_cfg)
	assert_eq(reloaded.load_state(), OK)
	assert_true(reloaded.is_liked(id), "like survives a restart")
	assert_eq(reloaded.effective_likes(level), base + 1)

	assert_false(reloaded.toggle_like(id), "second toggle unlikes")
	assert_eq(reloaded.effective_likes(level), base)
	assert_eq(reloaded.like_bonus().size(), 0)
	assert_eq(reloaded.save_state(), OK)
	var again: Variant = StateScript.new(_cfg)
	again.load_state()
	assert_false(again.is_liked(id))


func test_install_remove_roundtrip_through_real_store() -> void:
	var level: Dictionary = Model.load_catalog()[0]
	var id := String(level["id"])
	assert_false(_installer.is_installed(id))

	var result: Dictionary = _installer.install(level)
	assert_true(bool(result["ok"]), String(result["error"]))
	var target := String(result["path"])
	assert_true(target.begins_with(_store.ensure_projects_root() + "/"))
	assert_true(FileAccess.file_exists(target))
	assert_true(_installer.is_installed(id))

	var project: ProjectData = _store.load_project(target)
	assert_not_null(project, "installed copy loads through ProjectStore")
	if project != null:
		assert_eq(project.project_name, String(level["title"]))

	# The install is recorded on disk, not just in memory.
	var reloaded: Variant = StateScript.new(_cfg)
	reloaded.load_state()
	assert_true(reloaded.is_installed(id))
	assert_eq(reloaded.installed_path(id), target)

	# Installing again is a no-op that reports the existing copy.
	var again: Dictionary = _installer.install(level)
	assert_true(bool(again["ok"]))
	assert_true(bool(again["already"]))
	assert_eq(String(again["path"]), target)

	assert_eq(_installer.remove(id), OK)
	assert_false(FileAccess.file_exists(target), "installed copy deleted")
	assert_false(_installer.is_installed(id))
	var cleared: Variant = StateScript.new(_cfg)
	cleared.load_state()
	assert_false(cleared.is_installed(id))


func test_install_never_overwrites_an_existing_file() -> void:
	var level: Dictionary = Model.load_catalog()[0]
	var root: String = _store.ensure_projects_root()
	var blocker := root.path_join(StoreScript.sanitize_file_name(String(level["title"])) + ".ezp")
	var f := FileAccess.open(blocker, FileAccess.WRITE)
	assert_not_null(f)
	if f != null:
		f.store_string("not a project")
		f.close()

	var result: Dictionary = _installer.install(level)
	assert_true(bool(result["ok"]), String(result["error"]))
	assert_ne(String(result["path"]), blocker, "a unique name is used")
	var check := FileAccess.open(blocker, FileAccess.READ)
	assert_not_null(check)
	if check != null:
		assert_eq(check.get_as_text(), "not a project")
		check.close()
	assert_eq(_installer.remove(String(level["id"])), OK)


func test_installed_detection_follows_the_file() -> void:
	var level: Dictionary = Model.load_catalog()[0]
	var id := String(level["id"])
	var result: Dictionary = _installer.install(level)
	assert_true(bool(result["ok"]))
	var target := String(result["path"])
	assert_true(_installer.is_installed(id))
	# Deleted outside the browser: the badge must disappear too.
	DirAccess.remove_absolute(target)
	assert_false(_installer.is_installed(id))


func test_install_fails_cleanly_without_payload() -> void:
	var result: Dictionary = _installer.install({
		"id": "ghost", "title": "Ghost",
		"payload": "res://src/online/levels/ghost.ezp",
	})
	assert_false(bool(result["ok"]))
	assert_true(String(result["error"]).to_lower().contains("missing"))
	assert_eq(_state.installed_ids().size(), 0, "nothing recorded on failure")


# --------------------------------------------------------------------------
# Formatting + the simulated download readout
# --------------------------------------------------------------------------

func test_formatting_and_download_readout() -> void:
	assert_eq(Model.fmt_size(3), "3 KB")
	assert_eq(Model.fmt_size(2048), "2.0 MB")
	assert_eq(Model.fmt_date("2026-11-02"), "Nov 2, 2026")
	assert_eq(Model.fmt_date(""), "unknown")
	assert_eq(Model.fmt_date("garbage"), "garbage")
	assert_eq(Model.fmt_tags(["Arcade", "Fast", "Combo"], 2), "Arcade · Fast")

	var half: Dictionary = Model.download_text(0.5, 100)
	assert_eq(int(half["percent"]), 50)
	assert_eq(int(half["done_kb"]), 50)
	assert_eq(int(half["eta"]), 1)
	assert_true(String(half["text"]).contains("50%"))
	assert_true(String(half["text"]).contains("ETA"))

	var done: Dictionary = Model.download_text(1.0, 100)
	assert_eq(int(done["percent"]), 100)
	assert_eq(int(done["eta"]), 0)
	assert_eq(int(Model.download_text(-1.0, 100)["percent"]), 0, "progress clamps low")
	assert_eq(int(Model.download_text(2.0, 100)["percent"]), 100, "progress clamps high")


# --------------------------------------------------------------------------
# Remote source (injectable fetchers - no network in tests)
# --------------------------------------------------------------------------

func test_source_url_ignores_env_var() -> void:
	var prev := OS.get_environment("EZCODE_LEVELS_URL")
	OS.set_environment("EZCODE_LEVELS_URL", "https://env.example")
	assert_eq(SourceScript.resolve_source_url(""), "", "the env var is not used")
	var cfg_path := _root.path_join("source_only.cfg")
	var cfg := ConfigFile.new()
	cfg.set_value("online", "catalog_url", " https://cfg.example/ ")
	assert_eq(cfg.save(cfg_path), OK)
	assert_eq(SourceScript.configured_url(cfg_path), "https://cfg.example",
		"only the persisted cfg URL is used, normalized")
	OS.set_environment("EZCODE_LEVELS_URL", prev)


func test_catalog_url_from_cfg_file() -> void:
	var cfg_path := _root.path_join("source.cfg")
	var missing := SourceScript.read_cfg_url(cfg_path)
	assert_eq(missing, "", "missing cfg reads as empty")
	var cfg := ConfigFile.new()
	cfg.set_value("online", "catalog_url", "https://levels.example.dev/")
	assert_eq(cfg.save(cfg_path), OK)
	assert_eq(SourceScript.read_cfg_url(cfg_path), "https://levels.example.dev/")
	assert_eq(SourceScript.resolve_source_url(SourceScript.read_cfg_url(cfg_path)),
		"https://levels.example.dev")


func test_base_url_validation_and_catalog_join() -> void:
	assert_true(SourceScript.is_valid_base("https://levels.example.dev"))
	assert_true(SourceScript.is_valid_base("http://127.0.0.1:8080"))
	assert_true(SourceScript.is_valid_base("/tmp/levels"), "absolute local path")
	assert_true(SourceScript.is_valid_base("res://src/online"), "res:// path")
	assert_true(SourceScript.is_valid_base("user://levels"), "user:// path")
	assert_true(SourceScript.is_valid_base("file:///tmp/levels"), "file:// path")
	assert_false(SourceScript.is_valid_base(""))
	assert_false(SourceScript.is_valid_base("levels.example.dev"))
	assert_false(SourceScript.is_valid_base("ftp://levels.example.dev"))
	assert_false(SourceScript.is_valid_base("https://"))
	assert_false(SourceScript.is_valid_base("https:///path"))
	assert_eq(SourceScript.normalize_base("  https://x.dev/  "), "https://x.dev")
	assert_eq(SourceScript.normalize_base("/tmp/levels/"), "/tmp/levels")
	assert_eq(SourceScript.normalize_base("file:///tmp/levels/"), "/tmp/levels")
	assert_eq(SourceScript.catalog_url("https://x.dev/"), "https://x.dev/catalog.json")
	assert_eq(SourceScript.catalog_url("https://x.dev/sub"), "https://x.dev/sub/catalog.json")
	assert_eq(SourceScript.catalog_url("/tmp/levels/"), "/tmp/levels/catalog.json")


func test_payload_url_resolution() -> void:
	assert_eq(SourceScript.resolve_payload("https://x.dev/c", "levels/a.ezp"),
		"https://x.dev/c/levels/a.ezp")
	assert_eq(SourceScript.resolve_payload("https://x.dev/c/", "/levels/a.ezp"),
		"https://x.dev/c/levels/a.ezp")
	assert_eq(SourceScript.resolve_payload("https://x.dev/c", "./levels/a.ezp"),
		"https://x.dev/c/levels/a.ezp")
	assert_eq(SourceScript.resolve_payload("https://x.dev/c", "https://cdn.example/a.ezp"),
		"https://cdn.example/a.ezp", "absolute payload wins")
	assert_eq(SourceScript.resolve_payload("https://x.dev/c", "res://src/online/levels/a.ezp"),
		"res://src/online/levels/a.ezp", "bundled paths are not joined")
	assert_eq(SourceScript.resolve_payload("https://x.dev/c", ""), "")


func test_remote_catalog_normalization() -> void:
	var levels: Array = Model.parse_catalog({"levels": [
		{"id": "a", "title": "A", "payload": "levels/a.ezp", "tags": ["Arcade", 2], "likes": "12"},
		{"id": "b", "title": "B"},
		{"id": "c", "title": "C", "payload": "https://cdn.example/c.ezp"},
		{"id": "", "title": "No id"},
		{"id": "a", "title": "Duplicate"},
	]}, "https://levels.example.dev")
	assert_eq(levels.size(), 3)
	assert_eq(str(levels[0]["payload"]), "https://levels.example.dev/levels/a.ezp")
	assert_eq(int(levels[0]["likes"]), 12)
	assert_eq(str(levels[0]["tags"][1]), "2")
	assert_eq(str(levels[1]["payload"]), "https://levels.example.dev/b.ezp",
		"missing payload defaults under the remote base")
	assert_eq(str(levels[2]["payload"]), "https://cdn.example/c.ezp")
	# Without a base, the bundled payload location is kept.
	var local: Array = Model.parse_catalog([{"id": "x", "title": "X"}])
	assert_true(str(local[0]["payload"]).begins_with("res://src/online/levels/"))


func test_error_fallback_responses() -> void:
	var ok: Dictionary = SourceScript.parse_response({"ok": true, "status": 200,
		"body": JSON.stringify({"levels": [{"id": "a", "title": "A", "payload": "a.ezp"}]})},
		"https://x.dev")
	assert_true(bool(ok["ok"]))
	assert_eq(ok["levels"].size(), 1)
	assert_eq(str(ok["levels"][0]["payload"]), "https://x.dev/a.ezp")

	var offline: Dictionary = SourceScript.parse_response(
		{"ok": false, "status": 0, "error": "Cannot resolve host."}, "https://x.dev")
	assert_false(bool(offline["ok"]))
	assert_eq(offline["levels"].size(), 0)
	assert_true(str(offline["error"]).contains("Cannot resolve"))
	assert_true(str(SourceScript.parse_response({"ok": false}, "https://x.dev")["error"]) != "")

	var not_found: Dictionary = SourceScript.parse_response({"ok": true, "status": 404, "body": ""}, "https://x.dev")
	assert_false(bool(not_found["ok"]))
	assert_true(str(not_found["error"]).contains("404"))

	var server: Dictionary = SourceScript.parse_response({"ok": true, "status": 500, "body": ""}, "https://x.dev")
	assert_false(bool(server["ok"]))
	assert_true(str(server["error"]).contains("500"))

	var bad_json: Dictionary = SourceScript.parse_response({"ok": true, "status": 200, "body": "{not json"}, "https://x.dev")
	assert_false(bool(bad_json["ok"]))
	assert_true(str(bad_json["error"]).to_lower().contains("json"))

	var empty: Dictionary = SourceScript.parse_response({"ok": true, "status": 200, "body": "{\"levels\": []}"}, "https://x.dev")
	assert_true(bool(empty["ok"]), "an empty catalog is a valid EMPTY response")
	assert_eq((empty["levels"] as Array).size(), 0)
	var garbage: Dictionary = SourceScript.parse_response({"ok": true, "status": 200, "body": "42"}, "https://x.dev")
	assert_false(bool(garbage["ok"]))
	assert_false(bool(SourceScript.parse_response({"ok": true, "status": 200, "body": ""}, "https://x.dev")["ok"]))


func test_catalog_merge_prefers_remote() -> void:
	var remote: Array = Model.parse_catalog([
		{"id": "a", "title": "Remote A", "payload": "a.ezp"},
		{"id": "b", "title": "Remote B", "payload": "b.ezp"},
	], "https://x.dev")
	var local: Array = Model.parse_catalog([
		{"id": "b", "title": "Local B"},
		{"id": "c", "title": "Local C"},
	])
	var merged: Array = SourceScript.merge_catalogs(remote, local)
	assert_eq(merged.size(), 3)
	assert_eq(str(merged[0]["title"]), "Remote A")
	assert_eq(str(merged[1]["title"]), "Remote B", "remote wins on id collision")
	assert_eq(str(merged[2]["title"]), "Local C", "local fills the rest")
	assert_eq(SourceScript.merge_catalogs([], local).size(), 2)
	assert_eq(SourceScript.merge_catalogs(remote, []).size(), 2)


func test_local_path_catalog_and_connection_check() -> void:
	var dir := _root.path_join("local_catalog")
	var payload_dir := dir.path_join("levels")
	DirAccess.make_dir_recursive_absolute(payload_dir)
	var payload := FileAccess.open(payload_dir.path_join("a.ezp"), FileAccess.WRITE)
	assert_not_null(payload)
	if payload != null:
		payload.store_buffer("fake".to_utf8_buffer())
		payload.close()
	var catalog_file := FileAccess.open(dir.path_join("catalog.json"), FileAccess.WRITE)
	assert_not_null(catalog_file)
	if catalog_file != null:
		catalog_file.store_string(JSON.stringify({"levels": [
			{"id": "local_a", "title": "Local A", "payload": "levels/a.ezp"},
		]}))
		catalog_file.close()

	# TEST CONNECTION for a local path: no fetcher, read straight from disk.
	var source: Variant = SourceScript.new(dir)
	var results: Array = []
	source.fetch(func(r: Dictionary) -> void: results.append(r))
	assert_eq(results.size(), 1)
	assert_true(bool(results[0]["ok"]), "local catalog reads without a fetcher")
	assert_eq(results[0]["levels"].size(), 1)
	assert_eq(str(results[0]["levels"][0]["payload"]), dir.path_join("levels/a.ezp"))

	# Missing catalog.json -> clear error.
	var missing: Variant = SourceScript.new(_root.path_join("no_such_dir"))
	var missing_result: Array = []
	missing.fetch(func(r: Dictionary) -> void: missing_result.append(r))
	assert_false(bool(missing_result[0]["ok"]))
	assert_true(str(missing_result[0]["error"]).contains("404"))


func test_injected_catalog_fetch() -> void:
	var urls: Array = []
	var source: Variant = SourceScript.new("https://levels.example.dev/",
		func(url: String, done: Callable) -> void:
			urls.append(url)
			done.call({"ok": true, "status": 200, "body": JSON.stringify({"levels": [
				{"id": "a", "title": "A", "payload": "a.ezp"},
			]})}))
	var results: Array = []
	source.fetch(func(r: Dictionary) -> void: results.append(r))
	assert_eq(urls.size(), 1)
	assert_eq(str(urls[0]), "https://levels.example.dev/catalog.json")
	assert_eq(results.size(), 1)
	assert_true(bool(results[0]["ok"]))
	assert_eq(str(results[0]["url"]), "https://levels.example.dev/catalog.json")

	# No source configured: a clear error, the fetcher is never called.
	var none: Variant = SourceScript.new("", func(_u: String, _d: Callable) -> void: urls.append("nope"))
	var none_result: Array = []
	none.fetch(func(r: Dictionary) -> void: none_result.append(r))
	assert_false(bool(none_result[0]["ok"]))
	assert_true(str(none_result[0]["error"]).to_lower().contains("no server"))
	assert_eq(urls.size(), 1, "fetcher not called without a source")

	# Bad URL: rejected before any request.
	var bad: Variant = SourceScript.new("not-a-url",
		func(_u: String, _d: Callable) -> void: urls.append("bad"))
	var bad_result: Array = []
	bad.fetch(func(r: Dictionary) -> void: bad_result.append(r))
	assert_false(bool(bad_result[0]["ok"]))
	assert_true(str(bad_result[0]["error"]).to_lower().contains("bad server"))
	assert_eq(urls.size(), 1)

	# Transport failure surfaces its reason.
	var broken: Variant = SourceScript.new("https://x.dev",
		func(_u: String, done: Callable) -> void: done.call({"ok": false, "status": 0, "error": "No network."}))
	var broken_result: Array = []
	broken.fetch(func(r: Dictionary) -> void: broken_result.append(r))
	assert_false(bool(broken_result[0]["ok"]))
	assert_true(str(broken_result[0]["error"]).contains("No network"))


func test_injected_payload_fetch_and_cache_path() -> void:
	var calls: Array = []
	var source: Variant = SourceScript.new("https://levels.example.dev", Callable())
	source.payload_fetcher = func(url: String, cache: String, on_progress: Callable, done: Callable) -> void:
		calls.append({"url": url, "cache": cache})
		on_progress.call({"bytes": 512, "elapsed": 0.5})
		done.call({"ok": true, "status": 200, "path": cache, "error": ""})
	var progress: Array = []
	var finished: Array = []
	source.fetch_payload({"id": "Neon Runner!", "title": "Neon Runner", "payload": "levels/neon.ezp", "size_kb": 3},
		func(d: Dictionary) -> void: progress.append(d),
		func(r: Dictionary) -> void: finished.append(r))
	assert_eq(calls.size(), 1)
	assert_eq(str(calls[0]["url"]), "https://levels.example.dev/levels/neon.ezp")
	assert_eq(str(calls[0]["cache"]), SourceScript.cache_path("Neon Runner!"))
	assert_true(str(calls[0]["cache"]).begins_with("user://online_cache/"))
	assert_true(str(calls[0]["cache"]).ends_with(".ezp"))
	assert_eq(progress.size(), 1)
	assert_eq(int(progress[0]["bytes"]), 512)
	assert_eq(finished.size(), 1)
	assert_true(bool(finished[0]["ok"]))

	# Cache names never contain path separators or traversal dots.
	var safe: String = SourceScript.cache_path("../../evil / name")
	assert_true(safe.begins_with("user://online_cache/"))
	assert_false(safe.get_file().contains(".."))
	assert_false(safe.get_file().contains("/"))
	assert_false(safe.get_file().begins_with("."))

	# A bundled payload is not downloaded over the network.
	var local_result: Array = []
	source.fetch_payload({"id": "x", "payload": "res://src/online/levels/x.ezp"},
		func(_d: Dictionary) -> void: pass,
		func(r: Dictionary) -> void: local_result.append(r))
	assert_false(bool(local_result[0]["ok"]))
	assert_true(str(local_result[0]["error"]).to_lower().contains("not a remote"))
	assert_eq(calls.size(), 1, "payload fetcher not called for local payloads")

	# No payload fetcher: an error instead of a hang.
	var bare: Variant = SourceScript.new("https://x.dev")
	var bare_result: Array = []
	bare.fetch_payload({"id": "a", "payload": "a.ezp"},
		func(_d: Dictionary) -> void: pass,
		func(r: Dictionary) -> void: bare_result.append(r))
	assert_false(bool(bare_result[0]["ok"]))


func test_install_from_cached_download() -> void:
	var level: Dictionary = Model.load_catalog()[0]
	var cached := _root.path_join("cached.ezp")
	var bytes := FileAccess.get_file_as_bytes(str(level["payload"]))
	var f := FileAccess.open(cached, FileAccess.WRITE)
	assert_not_null(f)
	if f == null:
		return
	f.store_buffer(bytes)
	f.close()

	var result: Dictionary = _installer.install(level, cached)
	assert_true(bool(result["ok"]), str(result["error"]))
	assert_true(_installer.is_installed(str(level["id"])))
	var project: ProjectData = _store.load_project(str(result["path"]))
	assert_not_null(project, "cached download installs as a verified project")
	if project != null:
		assert_eq(project.project_name, str(level["title"]))
	assert_eq(_installer.remove(str(level["id"])), OK)


# --------------------------------------------------------------------------
# Publishing (injectable uploader - no network in tests)
# --------------------------------------------------------------------------

func test_publish_slug_generation() -> void:
	assert_eq(PublisherScript.slugify("Neon Pong"), "neon-pong")
	assert_eq(PublisherScript.slugify("  Hello, World!!  "), "hello-world")
	assert_eq(PublisherScript.slugify("keep_underscores-and-dashes"), "keep_underscores-and-dashes")
	assert_eq(PublisherScript.slugify("MiXeD 123"), "mixed-123")
	assert_eq(PublisherScript.slugify(""), "level", "empty titles still get an id")
	assert_eq(PublisherScript.slugify("!!!"), "level")
	assert_eq(PublisherScript.slugify("a".repeat(80)).length(), 64, "capped at 64")
	var long: String = PublisherScript.slugify("word ".repeat(30))
	assert_true(long.length() <= 64)
	assert_false(long.ends_with("-"))
	for ch in long:
		assert_true("abcdefghijklmnopqrstuvwxyz0123456789_-".contains(ch),
			"slug only uses a-z0-9_-: %s" % ch)
	assert_eq(PublisherScript.slugify("Pong ⚡ Édition"), "pong-dition", "unicode folds to separators")


func test_publish_request_shape() -> void:
	var request: Dictionary = PublisherScript.build_request({
		"id": "My Level!!", "title": "My Level", "author": "ann",
		"description": "A test level", "category": "Arcade",
		"tags": "Fast, Fun, Fast", "version": "1.2",
		"payload_base64": "QUJD",
		"base_url": "https://levels.example.dev/",
	})
	assert_eq(str(request["url"]), "https://levels.example.dev/api/levels")
	assert_eq(str(request["id"]), "my-level")
	var headers: PackedStringArray = request["headers"]
	assert_true(headers.has("Content-Type: application/json"))
	for header in headers:
		assert_false(str(header).begins_with("X-API-Key"), "no API key header is ever sent")

	var body: Dictionary = JSON.parse_string(str(request["body"]))
	for key in ["id", "title", "author", "description", "category", "tags", "version", "payload_base64"]:
		assert_true(body.has(key), "body has %s" % key)
	assert_eq(str(body["id"]), "my-level")
	assert_eq(str(body["title"]), "My Level")
	assert_eq(str(body["payload_base64"]), "QUJD")
	assert_eq(body["tags"], ["Fast", "Fun"], "tags are trimmed and deduped")
	assert_eq(str(body["version"]), "1.2")
	assert_false(body.has("api_key"))


func test_package_project_base64_and_temp_cleanup() -> void:
	var project := ProjectData.new_demo()
	project.project_name = "Publish Me"
	var packed: Dictionary = PublisherScript.package_project(_store, project)
	assert_true(bool(packed["ok"]), str(packed["error"]))
	var bytes: PackedByteArray = packed["bytes"]
	assert_gt(float(bytes.size()), 0.0)

	# No temp file left behind in project storage.
	var leftovers := 0
	var da := DirAccess.open(_store.ensure_projects_root())
	assert_not_null(da)
	if da != null:
		for file_name in da.get_files():
			if str(file_name).begins_with(".publish_"):
				leftovers += 1
	assert_eq(leftovers, 0, "temp .ezp deleted after packaging")

	# The bytes are a real, loadable .ezp.
	var check_path := _root.path_join("check.ezp")
	var f := FileAccess.open(check_path, FileAccess.WRITE)
	assert_not_null(f)
	if f != null:
		f.store_buffer(bytes)
		f.close()
	var loaded: ProjectData = _store.load_project(check_path)
	assert_not_null(loaded)
	if loaded != null:
		assert_eq(loaded.project_name, "Publish Me")

	# Base64 roundtrip through the request body.
	var request: Dictionary = PublisherScript.build_request({
		"id": "publish-me", "title": "Publish Me",
		"payload_base64": Marshalls.raw_to_base64(bytes),
	}, "https://x.dev")
	var body: Dictionary = JSON.parse_string(str(request["body"]))
	var decoded := Marshalls.base64_to_raw(str(body["payload_base64"]))
	assert_true(decoded == bytes, "payload survives base64")

	assert_false(bool(PublisherScript.package_project(null, project)["ok"]))
	assert_false(bool(PublisherScript.package_project(_store, null)["ok"]))


func test_publish_config_persistence() -> void:
	var cfg_path := _root.path_join("publish.cfg")
	var seed_cfg := ConfigFile.new()
	seed_cfg.set_value("likes", "neon_runner", true)
	seed_cfg.set_value("installed", "neon_runner", "/tmp/x.ezp")
	seed_cfg.set_value("online", "api_key", "legacy_key")
	assert_eq(seed_cfg.save(cfg_path), OK)

	var empty: Dictionary = PublisherScript.read_config(cfg_path)
	assert_eq(str(empty["catalog_url"]), "")
	assert_false(empty.has("api_key"), "legacy api_key is not read")

	assert_eq(PublisherScript.save_config(cfg_path, {
		"catalog_url": "https://levels.example.dev",
		"author": "ann",
	}), OK)
	var read: Dictionary = PublisherScript.read_config(cfg_path)
	assert_eq(str(read["catalog_url"]), "https://levels.example.dev")
	assert_eq(str(read["author"]), "ann")
	assert_false(read.has("api_key"))

	# Browser state and the ONLINE source share the same file; the legacy key
	# is left untouched but unused.
	var check := ConfigFile.new()
	assert_eq(check.load(cfg_path), OK)
	assert_true(bool(check.get_value("likes", "neon_runner", false)))
	assert_eq(str(check.get_value("installed", "neon_runner", "")), "/tmp/x.ezp")
	assert_eq(str(check.get_value("online", "api_key", "")), "legacy_key",
		"legacy key preserved, never sent")
	assert_eq(SourceScript.read_cfg_url(cfg_path), "https://levels.example.dev")

	var missing: Dictionary = PublisherScript.read_config(_root.path_join("nope.cfg"))
	assert_eq(str(missing["catalog_url"]), "")


func test_publish_error_mapping() -> void:
	assert_true(PublisherScript.error_for_status(401).contains("401"))
	assert_true(PublisherScript.error_for_status(409).contains("409"))
	assert_true(PublisherScript.error_for_status(413).contains("413"))
	assert_true(PublisherScript.error_for_status(503).contains("503"))
	assert_eq(PublisherScript.error_for_status(204), "")

	var ok: Dictionary = PublisherScript.normalize_response({"ok": true, "status": 201}, "demo")
	assert_true(bool(ok["ok"]))
	assert_eq(str(ok["id"]), "demo")

	var unauthorized: Dictionary = PublisherScript.normalize_response(
		{"ok": true, "status": 401, "body": "{\"error\":\"bad key\"}"})
	assert_false(bool(unauthorized["ok"]))
	assert_true(str(unauthorized["error"]).contains("401"))

	var conflict: Dictionary = PublisherScript.normalize_response({"ok": true, "status": 409})
	assert_true(str(conflict["error"]).contains("409"))
	var too_big: Dictionary = PublisherScript.normalize_response({"ok": true, "status": 413})
	assert_true(str(too_big["error"]).contains("413"))
	var server: Dictionary = PublisherScript.normalize_response({"ok": true, "status": 503})
	assert_true(str(server["error"]).contains("503"))

	var offline: Dictionary = PublisherScript.normalize_response(
		{"ok": false, "status": 0, "error": "Cannot resolve host."})
	assert_false(bool(offline["ok"]))
	assert_true(str(offline["error"]).contains("Cannot resolve"))

	var detail: Dictionary = PublisherScript.normalize_response(
		{"ok": false, "status": 418, "body": "{\"error\":\"teapot\"}"})
	assert_eq(str(detail["error"]), "teapot", "server detail used when no status mapping")


func test_publish_injected_uploader() -> void:
	var requests: Array = []
	var publisher: Variant = PublisherScript.new("https://levels.example.dev",
		func(request: Dictionary, done: Callable) -> void:
			requests.append(request)
			done.call({"ok": true, "status": 201, "body": "{\"id\":\"demo\"}"}))
	var results: Array = []
	publisher.publish({"id": "demo", "title": "Demo", "author": "ann", "tags": "A,B", "version": "1.0"},
		"payload".to_utf8_buffer(), func(r: Dictionary) -> void: results.append(r))
	assert_eq(requests.size(), 1)
	assert_eq(results.size(), 1)
	assert_true(bool(results[0]["ok"]))
	assert_eq(str(results[0]["id"]), "demo")
	var body: Dictionary = JSON.parse_string(str(requests[0]["body"]))
	assert_eq(Marshalls.base64_to_raw(str(body["payload_base64"])).get_string_from_utf8(), "payload")

	# No URL: clear error, uploader never runs.
	var no_url_calls: Array = []
	var no_url: Variant = PublisherScript.new("",
		func(_request: Dictionary, _done: Callable) -> void: no_url_calls.append(1))
	var no_url_result: Array = []
	no_url.publish({"title": "X"}, PackedByteArray(),
		func(r: Dictionary) -> void: no_url_result.append(r))
	assert_false(bool(no_url_result[0]["ok"]))
	assert_true(str(no_url_result[0]["error"]).to_lower().contains("server url"))
	assert_eq(no_url_calls.size(), 0)

	# Transport error maps through.
	var failing: Variant = PublisherScript.new("https://x.dev",
		func(_request: Dictionary, done: Callable) -> void:
			done.call({"ok": false, "status": 0, "error": "No network."}))
	var failing_result: Array = []
	failing.publish({"title": "X"}, PackedByteArray(),
		func(r: Dictionary) -> void: failing_result.append(r))
	assert_false(bool(failing_result[0]["ok"]))
	assert_true(str(failing_result[0]["error"]).contains("No network"))


# --------------------------------------------------------------------------
# Multiple sources, share codes, origins
# --------------------------------------------------------------------------

func test_share_code_derivation() -> void:
	var code: String = Model.share_code("neon_runner")
	assert_eq(code, Model.share_code("neon_runner"), "deterministic")
	assert_ne(code, Model.share_code("star_drifter"), "different ids differ")
	assert_true(code.begins_with("EZ-"))
	var parts := code.split("-")
	assert_eq(parts.size(), 3)
	assert_eq(parts[1].length(), 4)
	assert_eq(parts[2].length(), 4)
	for ch in parts[1] + parts[2]:
		assert_true("23456789ABCDEFGHJKLMNPQRSTUVWXYZ".contains(ch), "code alphabet: %s" % ch)
	assert_eq(Model.normalize_share_code(code.to_lower().replace("-", " ")), code)
	assert_eq(Model.normalize_share_code("  ez4f7k2m9q "), "EZ-4F7K-2M9Q")
	assert_eq(Model.normalize_share_code("nope"), "")
	assert_eq(Model.normalize_share_code("EZ-1234"), "")


func test_sources_cfg_migration_and_roundtrip() -> void:
	var cfg_path := _root.path_join("sources.cfg")
	var cfg := ConfigFile.new()
	cfg.set_value("online", "catalog_url", "https://old.example/")
	cfg.set_value("online", "api_key", "legacy")
	cfg.set_value("likes", "x", true)
	assert_eq(cfg.save(cfg_path), OK)

	var list: Array = SourceScript.load_sources(cfg_path)
	assert_eq(list.size(), 1, "legacy catalog_url migrates into the list")
	assert_eq(str(list[0]["url"]), "https://old.example")
	assert_eq(str(list[0]["label"]), "old.example")

	var check := ConfigFile.new()
	assert_eq(check.load(cfg_path), OK)
	assert_true(str(check.get_value("online", "servers", "")).contains("old.example"),
		"migration is persisted")
	assert_eq(str(check.get_value("online", "api_key", "")), "legacy", "other keys preserved")
	assert_eq(SourceScript.load_sources(cfg_path).size(), 1, "no duplicate on next read")

	assert_eq(SourceScript.save_sources(cfg_path, [
		{"label": "Home", "url": "https://a.example/"},
		{"label": "Club", "url": "http://b.example:8080"},
		{"label": "Club dup", "url": "http://b.example:8080"},
	]), OK)
	var saved: Array = SourceScript.load_sources(cfg_path)
	assert_eq(saved.size(), 2, "duplicate URLs drop")
	assert_eq(str(saved[0]["url"]), "https://a.example")
	assert_eq(str(saved[0]["label"]), "Home")
	assert_eq(SourceScript.read_cfg_url(cfg_path), "https://a.example", "catalog_url mirrors first")
	assert_eq(SourceScript.load_sources(_root.path_join("none.cfg")).size(), 0)


func test_multi_source_merge_and_statuses() -> void:
	var responses := {
		"https://a.example/catalog.json": {"ok": true, "status": 200, "body": JSON.stringify({"levels": [
			{"id": "alpha", "title": "Alpha", "payload": "levels/alpha.ezp"},
			{"id": "shared", "title": "Shared A", "payload": "levels/shared.ezp"},
		]})},
		"https://b.example/catalog.json": {"ok": true, "status": 200, "body": JSON.stringify({"levels": [
			{"id": "shared", "title": "Shared B", "payload": "levels/shared.ezp"},
			{"id": "beta", "title": "Beta", "payload": "levels/beta.ezp"},
		]})},
		"https://empty.example/catalog.json": {"ok": true, "status": 200, "body": "{\"levels\": []}"},
		"https://down.example/catalog.json": {"ok": false, "status": 0, "error": "Cannot connect."},
	}
	var hub: Variant = SourceSetScript.new([
		{"label": "A", "url": "https://a.example"},
		{"label": "B", "url": "https://b.example"},
		{"label": "Empty", "url": "https://empty.example"},
		{"label": "Down", "url": "https://down.example"},
	], func(url: String, done: Callable) -> void:
		done.call(responses.get(url, {"ok": false, "status": 404, "error": "missing"})))
	var results: Array = []
	hub.fetch_all(func(r: Dictionary) -> void: results.append(r))
	assert_eq(results.size(), 1)
	var summary: Dictionary = results[0]
	assert_eq((summary["levels"] as Array).size(), 3, "merged and deduped")
	assert_eq(str(summary["levels"][0]["source_label"]), "A")
	assert_eq(str(summary["levels"][1]["title"]), "Shared A", "first source wins duplicates")
	assert_eq(str(summary["levels"][2]["id"]), "beta")
	assert_eq(str(summary["statuses"]["https://a.example"]["status"]), "online")
	assert_eq(int(summary["statuses"]["https://a.example"]["count"]), 2)
	assert_eq(str(summary["statuses"]["https://empty.example"]["status"]), "empty")
	assert_eq(str(summary["statuses"]["https://down.example"]["status"]), "error")
	assert_true(str(summary["statuses"]["https://down.example"]["error"]).contains("Cannot connect"))
	assert_eq(int(summary["online"]), 2)
	assert_eq(int(summary["empty"]), 1)
	assert_eq(int(summary["errors"]), 1)
	assert_false(bool(summary["all_empty"]))

	var tested: Array = []
	hub.test_source("https://empty.example", func(s: Dictionary) -> void: tested.append(s))
	hub.test_source("https://a.example", func(s: Dictionary) -> void: tested.append(s))
	hub.test_source("https://down.example", func(s: Dictionary) -> void: tested.append(s))
	assert_eq(str(tested[0]["status"]), "empty")
	assert_eq(str(tested[1]["status"]), "online")
	assert_eq(int(tested[1]["count"]), 2)
	assert_eq(str(tested[2]["status"]), "error")


func test_empty_sources_are_not_errors() -> void:
	var hub: Variant = SourceSetScript.new([{"label": "Empty", "url": "https://empty.example"}],
		func(_url: String, done: Callable) -> void:
			done.call({"ok": true, "status": 200, "body": "{\"levels\": []}"}))
	var results: Array = []
	hub.fetch_all(func(r: Dictionary) -> void: results.append(r))
	assert_eq(str(results[0]["statuses"]["https://empty.example"]["status"]), "empty")
	assert_eq(int(results[0]["errors"]), 0, "an empty catalog is not an error")
	assert_true(bool(results[0]["all_empty"]))
	assert_eq((results[0]["levels"] as Array).size(), 0)

	var none: Variant = SourceSetScript.new([], Callable())
	var none_results: Array = []
	none.fetch_all(func(r: Dictionary) -> void: none_results.append(r))
	assert_true(bool(none_results[0]["no_sources"]))
	assert_false(bool(none_results[0]["all_empty"]))


func test_code_lookup_across_sources() -> void:
	var wanted_id := "neon_runner"
	var code: String = Model.share_code(wanted_id)
	var endpoints: Array = []
	var responses := {
		"https://a.example/catalog.json": {"ok": true, "status": 200, "body": JSON.stringify({"levels": [
			{"id": "other", "title": "Other", "payload": "o.ezp"}]})},
		"https://b.example/catalog.json": {"ok": true, "status": 200, "body": JSON.stringify({"levels": [
			{"id": wanted_id, "title": "Neon Runner", "payload": "levels/neon_runner.ezp"}]})},
		("https://b.example/api/levels/" + wanted_id): {"ok": true, "status": 200,
			"body": JSON.stringify({"id": wanted_id, "title": "Neon Runner", "author": "pixelkat",
				"payload": "levels/neon_runner.ezp"})},
	}
	var hub: Variant = SourceSetScript.new([
		{"label": "A", "url": "https://a.example"},
		{"label": "B", "url": "https://b.example"},
	], func(url: String, done: Callable) -> void:
		endpoints.append(url)
		done.call(responses.get(url, {"ok": false, "status": 404, "error": "missing"})))

	var results: Array = []
	hub.lookup_code(code.to_lower(), func(r: Dictionary) -> void: results.append(r))
	assert_eq(results.size(), 1)
	assert_true(bool(results[0]["ok"]))
	assert_eq(str(results[0]["level"]["id"]), wanted_id)
	assert_eq(str(results[0]["source_url"]), "https://b.example")
	assert_true(endpoints.has("https://b.example/api/levels/" + wanted_id))
	assert_false(endpoints.has("https://a.example/api/levels/" + wanted_id))

	var missing: Array = []
	hub.lookup_code("EZ-AAAA-BBBB", func(r: Dictionary) -> void: missing.append(r))
	assert_false(bool(missing[0]["ok"]))
	assert_true(str(missing[0]["error"]).contains("https://a.example"), "suggests a server")

	var invalid: Array = []
	hub.lookup_code("nope", func(r: Dictionary) -> void: invalid.append(r))
	assert_false(bool(invalid[0]["ok"]))
	assert_true(str(invalid[0]["error"]).contains("EZ-"))


func test_origin_tracking_and_copy_to_local() -> void:
	var level: Dictionary = Model.load_catalog()[0]
	var id := str(level["id"])
	var install: Dictionary = _installer.install(level)
	assert_true(bool(install["ok"]), str(install["error"]))
	_state.set_origin(id, "https://a.example", id)
	_state.save_state()

	# Browser state saves must not wipe the [online] sources.
	var online_cfg := ConfigFile.new()
	online_cfg.load(_cfg)
	assert_eq(str(online_cfg.get_value("online", "servers", "")), "",
		"no [online] yet is fine")
	SourceScript.save_sources(_cfg, [{"label": "A", "url": "https://a.example"}])
	assert_eq(_state.save_state(), OK)
	var after_save := ConfigFile.new()
	assert_eq(after_save.load(_cfg), OK)
	assert_true(str(after_save.get_value("online", "servers", "")).contains("a.example"),
		"likes/origins save keeps the source list")

	var reloaded: Variant = StateScript.new(_cfg)
	reloaded.load_state()
	assert_true(reloaded.has_origin(id), "origin survives a restart")
	assert_eq(str(reloaded.origin_for(id)["source_url"]), "https://a.example")
	var origin: Dictionary = reloaded.origin_for_path(str(install["path"]))
	assert_eq(str(origin["id"]), id)
	assert_eq(str(origin["source_url"]), "https://a.example")

	# Republishing is blocked for the installed online level ...
	assert_false(reloaded.origin_for_path(str(install["path"])).is_empty())

	# ... until it is copied to local under a new path with no origin.
	var copy: Dictionary = _installer.copy_to_local(id)
	assert_true(bool(copy["ok"]), str(copy["error"]))
	assert_ne(str(copy["path"]), str(install["path"]))
	var copied: ProjectData = _store.load_project(str(copy["path"]))
	assert_not_null(copied)
	if copied != null:
		assert_true(copied.project_name.ends_with("(Local)"))
	assert_true(reloaded.origin_for_path(str(copy["path"])).is_empty(), "copy is local - publish allowed")
	assert_false(reloaded.origin_for_path(str(install["path"])).is_empty(), "original stays online")

	# Removing the installed level clears its origin.
	assert_eq(_installer.remove(id), OK)
	var cleared: Variant = StateScript.new(_cfg)
	cleared.load_state()
	assert_false(cleared.has_origin(id))
	assert_false(FileAccess.file_exists(str(install["path"])))
	assert_true(cleared.origin_for_path(str(copy["path"])).is_empty())

	assert_false(bool(_installer.copy_to_local("not_installed")["ok"]))


# --------------------------------------------------------------------------
# Helpers
# --------------------------------------------------------------------------

func _fixture() -> Array:
	return Model.parse_catalog([
		{"id": "alpha", "title": "Alpha Blaster", "author": "ann", "category": "Shooter",
			"description": "Fast space action", "tags": ["Space", "Fast"], "likes": 30,
			"size_kb": 120, "updated": "2026-01-10"},
		{"id": "beta", "title": "Beta Farm", "author": "bob", "category": "Cozy",
			"description": "Grow neon sprouts", "tags": ["Chill"], "likes": 90,
			"size_kb": 40, "updated": "2026-03-02"},
		{"id": "gamma", "title": "Gamma Golf", "author": "ann", "category": "Puzzle",
			"description": "Zero-g physics", "tags": ["Space", "Physics"], "likes": 30,
			"size_kb": 220, "updated": "2025-12-24"},
		{"id": "delta", "title": "Delta Tune", "author": "dee", "category": "Music",
			"description": "Tiny tracker", "tags": ["Toy"], "likes": 10,
			"size_kb": 10, "updated": "2026-02-14"},
	])


func _remove_tree(path: String) -> void:
	var da := DirAccess.open(path)
	if da == null:
		return
	for file_name in da.get_files():
		DirAccess.remove_absolute(path.path_join(file_name))
	for sub in da.get_directories():
		_remove_tree(path.path_join(sub))
	DirAccess.remove_absolute(path)
