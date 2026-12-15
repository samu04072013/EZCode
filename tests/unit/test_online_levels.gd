extends TestCase
## P10 - Online Levels browser: catalog parsing, search/filter/sort, likes,
## installed detection and install/remove through the real ProjectStore on a
## temp project root (EZCODE_PROJECTS_ROOT, like the other storage tests).

const Model := preload("res://src/online/levels_model.gd")
const StateScript := preload("res://src/online/levels_state.gd")
const InstallerScript := preload("res://src/online/level_installer.gd")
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
