class_name ProjectIO
extends RefCounted
## Storage contract. ProjectStore (owned by the save/load piece)
## implements real persistence on top of this.

const PROJECTS_DIR_NAME := "ezcode"


## Root for project files. Godot's user:// directory is already per-platform;
## EZCODE_PROJECTS_ROOT overrides it for tests and custom installs.
func projects_root() -> String:
	var env := OS.get_environment("EZCODE_PROJECTS_ROOT")
	if env != "":
		return env
	return "user://projects"


func ensure_projects_root() -> String:
	var root := projects_root().path_join(PROJECTS_DIR_NAME)
	DirAccess.make_dir_recursive_absolute(root)
	return root


func default_save_path(p: ProjectData) -> String:
	var name := "untitled"
	if p != null and p.project_name.strip_edges() != "":
		name = p.project_name.to_snake_case()
	return ensure_projects_root().path_join(name + ".ezp")


## Real implementations return OK / an error code.
func save(_p: ProjectData, _path: String) -> Error:
	return ERR_UNAVAILABLE


## Real implementations return a ProjectData or null.
func load_project(_path: String) -> ProjectData:
	return null


## Returns [{path, name, modified}] for the project browser.
func list_projects() -> Array:
	return []
