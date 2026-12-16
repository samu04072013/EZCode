extends TestCase
## P10 - Online Levels browser: catalog parsing, search/filter/sort, likes,
## installed detection and install/remove through the real ProjectStore on a
## temp project root (EZCODE_PROJECTS_ROOT, like the other storage tests).

const Model := preload("res://src/online/levels_model.gd")
const StateScript := preload("res://src/online/levels_state.gd")
const InstallerScript := preload("res://src/online/level_installer.gd")
const SourceScript := preload("res://src/online/levels_source.gd")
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

func test_source_url_resolution_priority() -> void:
	assert_eq(SourceScript.resolve_source_url("https://env.example", "https://cfg.example"),
		"https://env.example", "env wins")
	assert_eq(SourceScript.resolve_source_url("  ", " https://cfg.example/ "),
		"https://cfg.example", "cfg used when env is blank, trailing slash trimmed")
	assert_eq(SourceScript.resolve_source_url("", ""), "")
	assert_eq(SourceScript.resolve_source_url("", "  "), "")


func test_catalog_url_from_cfg_file() -> void:
	var cfg_path := _root.path_join("source.cfg")
	var missing := SourceScript.read_cfg_url(cfg_path)
	assert_eq(missing, "", "missing cfg reads as empty")
	var cfg := ConfigFile.new()
	cfg.set_value("online", "catalog_url", "https://levels.example.dev/")
	assert_eq(cfg.save(cfg_path), OK)
	assert_eq(SourceScript.read_cfg_url(cfg_path), "https://levels.example.dev/")
	assert_eq(SourceScript.resolve_source_url("", SourceScript.read_cfg_url(cfg_path)),
		"https://levels.example.dev")


func test_base_url_validation_and_catalog_join() -> void:
	assert_true(SourceScript.is_valid_base("https://levels.example.dev"))
	assert_true(SourceScript.is_valid_base("http://127.0.0.1:8080"))
	assert_false(SourceScript.is_valid_base(""))
	assert_false(SourceScript.is_valid_base("levels.example.dev"))
	assert_false(SourceScript.is_valid_base("ftp://levels.example.dev"))
	assert_false(SourceScript.is_valid_base("https://"))
	assert_false(SourceScript.is_valid_base("https:///path"))
	assert_eq(SourceScript.catalog_url("https://x.dev/"), "https://x.dev/catalog.json")
	assert_eq(SourceScript.catalog_url("https://x.dev/sub"), "https://x.dev/sub/catalog.json")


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
	assert_false(bool(empty["ok"]))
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
	assert_true(str(none_result[0]["error"]).to_lower().contains("no remote"))
	assert_eq(urls.size(), 1, "fetcher not called without a source")

	# Bad URL: rejected before any request.
	var bad: Variant = SourceScript.new("not-a-url",
		func(_u: String, _d: Callable) -> void: urls.append("bad"))
	var bad_result: Array = []
	bad.fetch(func(r: Dictionary) -> void: bad_result.append(r))
	assert_false(bool(bad_result[0]["ok"]))
	assert_true(str(bad_result[0]["error"]).to_lower().contains("bad source"))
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
