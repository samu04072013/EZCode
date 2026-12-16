extends RefCounted
## Installs bundled catalog payloads into project storage and removes them.
##
## Install copies the level's .ezp from the bundled catalog into
## ProjectIO.ensure_projects_root() under a unique name (never overwriting),
## verifies the copy loads, then records it in LevelsState. Remove deletes the
## installed copy through ProjectStore when available.

const StoreScript := preload("res://src/io/project_store.gd")
const DEFAULT_LEVELS_DIR := "res://src/online/levels"

var store: ProjectIO
var state  # LevelsState


func _init(project_store: ProjectIO = null, levels_state = null) -> void:
	store = project_store
	state = levels_state


# --------------------------------------------------------------------------
# Queries
# --------------------------------------------------------------------------

func payload_path(level: Dictionary) -> String:
	var payload := str(level.get("payload", ""))
	if payload != "":
		return payload
	return DEFAULT_LEVELS_DIR.path_join(String(level.get("id", "")) + ".ezp")


func payload_exists(level: Dictionary) -> bool:
	return FileAccess.file_exists(payload_path(level))


func installed_path(id: String) -> String:
	return state.installed_path(id) if state != null else ""


func is_installed(id: String) -> bool:
	return state != null and state.is_installed(id)


# --------------------------------------------------------------------------
# Install / remove
# --------------------------------------------------------------------------

## Returns {ok: bool, path: String, already: bool, error: String}.
## [param source_override] is a local file to install instead of the catalog
## payload (used for a level downloaded from the online source into the cache).
func install(level: Dictionary, source_override := "") -> Dictionary:
	var id := str(level.get("id", ""))
	if id == "":
		return _result(false, "", false, "Level has no id.")
	if store == null:
		return _result(false, "", false, "No project storage available.")
	if state != null and state.is_installed(id):
		return _result(true, state.installed_path(id), true, "")

	var source := source_override if source_override != "" else payload_path(level)
	if not FileAccess.file_exists(source):
		return _result(false, "", false, "Payload missing: %s" % source)
	if store.load_project(source) == null:
		return _result(false, "", false, "Payload is not a readable project.")

	var target := _unique_path(str(level.get("title", id)))
	var err := _copy(source, target)
	if err != OK:
		return _result(false, "", false, "Could not write %s (%s)" % [target, error_string(err)])
	if store.load_project(target) == null:
		DirAccess.remove_absolute(target)
		return _result(false, "", false, "Installed copy did not verify.")

	if state != null:
		state.set_installed(id, target)
		state.save_state()
	return _result(true, target, false, "")


func remove(id: String) -> Error:
	if state == null:
		return ERR_INVALID_PARAMETER
	var target: String = state.installed_path(id)
	if target == "":
		return ERR_FILE_NOT_FOUND
	var err := OK
	if store != null and store.has_method("delete_project"):
		err = store.call("delete_project", target)
	elif FileAccess.file_exists(target):
		err = DirAccess.remove_absolute(target)
	state.clear_installed(id)
	state.save_state()
	return err


## The installed project document, or null.
func installed_project(id: String) -> ProjectData:
	if store == null or not is_installed(id):
		return null
	return store.load_project(state.installed_path(id))


## Duplicates an installed level into a fresh local project (no origin
## recorded), so it can be edited and published as the user's own.
## Returns { ok, path, error }.
func copy_to_local(id: String, suffix := " (Local)") -> Dictionary:
	if state == null or store == null:
		return {"ok": false, "path": "", "error": "No project storage available."}
	if not state.is_installed(id):
		return {"ok": false, "path": "", "error": "That level is not installed."}
	var source: String = state.installed_path(id)
	var project := store.load_project(source)
	if project == null:
		return {"ok": false, "path": "", "error": "The installed copy is unreadable."}
	project.project_name = project.project_name.strip_edges() + suffix
	var target := _unique_path(project.project_name)
	var err := store.save(project, target)
	if err != OK:
		return {"ok": false, "path": "", "error": "Could not save the copy (%s)." % error_string(err)}
	return {"ok": true, "path": target, "error": ""}


# --------------------------------------------------------------------------
# Helpers
# --------------------------------------------------------------------------

func _unique_path(title: String) -> String:
	if store != null and store.has_method("unique_path"):
		return String(store.call("unique_path", title))
	var root := store.ensure_projects_root() if store != null else "user://projects/ezcode"
	var base := StoreScript.sanitize_file_name(title)
	if base == "":
		base = "level"
	var candidate := root.path_join(base + ".ezp")
	var n := 2
	while FileAccess.file_exists(candidate):
		candidate = root.path_join("%s_%d.ezp" % [base, n])
		n += 1
	return candidate


func _copy(from: String, to: String) -> Error:
	var src := FileAccess.open(from, FileAccess.READ)
	if src == null:
		return ERR_FILE_CANT_READ
	var bytes := src.get_buffer(src.get_length())
	src.close()
	var dir := to.get_base_dir()
	DirAccess.make_dir_recursive_absolute(dir)
	var dst := FileAccess.open(to, FileAccess.WRITE)
	if dst == null:
		return ERR_FILE_CANT_WRITE
	dst.store_buffer(bytes)
	dst.close()
	return OK


func _result(ok: bool, path: String, already: bool, error: String) -> Dictionary:
	return {"ok": ok, "path": path, "already": already, "error": error}
