extends SceneTree
## Builds the bundled online-level payloads.
##
## For every entry in res://src/online/catalog.json this tool builds the
## matching ProjectData variant (level_variants.gd) and writes it through the
## real ProjectStore.save() into a staging directory, then copies the finished
## .ezp archive to res://src/online/levels/<id>.ezp. It also refreshes the
## catalog's size_kb so the browser shows the true cartridge size.
##
## Run headless from the repo root:
##   godot --headless --path . -s src/online/build_levels.gd

const Variants := preload("res://src/online/level_variants.gd")
const StoreScript := preload("res://src/io/project_store.gd")

const CatalogPath := "res://src/online/catalog.json"
const LevelsDir := "res://src/online/levels"
const StagingRoot := "user://online_build"


func _initialize() -> void:
	var code := _run()
	quit(code)


func _run() -> int:
	var catalog := _read_catalog()
	if catalog.is_empty() or not catalog.get("levels") is Array:
		push_error("build_levels: cannot read %s" % CatalogPath)
		return 1
	var levels: Array = catalog["levels"]
	if levels.is_empty():
		push_error("build_levels: catalog has no levels")
		return 1

	var previous_root := OS.get_environment("EZCODE_PROJECTS_ROOT")
	_remove_tree(StagingRoot)
	DirAccess.make_dir_recursive_absolute(StagingRoot)
	OS.set_environment("EZCODE_PROJECTS_ROOT", StagingRoot)
	var store: ProjectIO = StoreScript.new()
	var made_dir := DirAccess.make_dir_recursive_absolute(LevelsDir)
	if made_dir != OK and not DirAccess.dir_exists_absolute(LevelsDir):
		push_error("build_levels: cannot create %s (%s)" % [LevelsDir, error_string(made_dir)])
		OS.set_environment("EZCODE_PROJECTS_ROOT", previous_root)
		return 1

	var built := 0
	for i in levels.size():
		var entry: Dictionary = levels[i]
		var id := String(entry.get("id", ""))
		var title := String(entry.get("title", id.capitalize()))
		if id == "":
			push_error("build_levels: catalog entry %d has no id" % i)
			continue
		var project := Variants.build(id, title)
		if project == null:
			push_error("build_levels: no variant for %s" % id)
			continue
		var staged: String = store.ensure_projects_root().path_join(id + ".ezp")
		var err := store.save(project, staged)
		if err != OK:
			push_error("build_levels: save %s failed: %s" % [id, store.last_error if store.has_method("last_error") else error_string(err)])
			continue
		var target := LevelsDir.path_join(id + ".ezp")
		if not _copy(staged, target):
			push_error("build_levels: cannot copy %s to %s" % [staged, target])
			continue
		# Verify the committed payload is a real, loadable project.
		if store.load_project(target) == null:
			push_error("build_levels: generated %s does not load back" % target)
			continue
		entry["payload"] = target
		entry["size_kb"] = maxi(1, int(ceil(_file_size(target) / 1024.0)))
		entry["likes"] = int(entry.get("likes", 0))
		levels[i] = entry
		built += 1
		print("  built %-16s %5d KB  %s" % [id, int(entry["size_kb"]), title])

	catalog["levels"] = levels
	_write_catalog(catalog)
	OS.set_environment("EZCODE_PROJECTS_ROOT", previous_root)
	_remove_tree(StagingRoot)
	print("build_levels: %d/%d payloads ready in %s" % [built, levels.size(), LevelsDir])
	return 0 if built == levels.size() else 1


# --------------------------------------------------------------------------
# Helpers
# --------------------------------------------------------------------------

func _read_catalog() -> Dictionary:
	if not FileAccess.file_exists(CatalogPath):
		return {}
	var f := FileAccess.open(CatalogPath, FileAccess.READ)
	if f == null:
		return {}
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	return parsed if parsed is Dictionary else {}


func _write_catalog(catalog: Dictionary) -> void:
	catalog["format"] = int(catalog.get("format", 1))
	var f := FileAccess.open(CatalogPath, FileAccess.WRITE)
	if f == null:
		push_error("build_levels: cannot write %s" % CatalogPath)
		return
	f.store_string(JSON.stringify(catalog, "\t", false) + "\n")
	f.close()


## Copies one file across Godot filesystems (user:// -> res://).
func _copy(from: String, to: String) -> bool:
	var src := FileAccess.open(from, FileAccess.READ)
	if src == null:
		return false
	var bytes := src.get_buffer(src.get_length())
	src.close()
	var dst := FileAccess.open(to, FileAccess.WRITE)
	if dst == null:
		return false
	dst.store_buffer(bytes)
	dst.close()
	return true


func _file_size(path: String) -> int:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return 0
	var n := f.get_length()
	f.close()
	return n


func _remove_tree(path: String) -> void:
	var da := DirAccess.open(path)
	if da == null:
		return
	for file_name in da.get_files():
		DirAccess.remove_absolute(path.path_join(file_name))
	for sub in da.get_directories():
		_remove_tree(path.path_join(sub))
	DirAccess.remove_absolute(path)
