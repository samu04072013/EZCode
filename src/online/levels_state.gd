extends RefCounted
## Local likes + installed state for the online-levels browser.
##
## Persisted in user://online_levels.cfg (a ConfigFile) so likes survive a
## restart and the browser can tell which catalog levels already have a copy
## in project storage. The catalog itself is read-only.

const DEFAULT_PATH := "user://online_levels.cfg"
const LIKES_SECTION := "likes"
const INSTALLED_SECTION := "installed"
const ORIGINS_SECTION := "origins"

var path := DEFAULT_PATH
var last_error := ""

var _likes := {}
var _installed := {}
## level id -> { source_url, level_id } for levels installed from a source.
var _origins := {}


func _init(cfg_path := DEFAULT_PATH) -> void:
	path = cfg_path


# --------------------------------------------------------------------------
# Persistence
# --------------------------------------------------------------------------

func load_state() -> Error:
	_likes.clear()
	_installed.clear()
	_origins.clear()
	last_error = ""
	if not FileAccess.file_exists(path):
		return ERR_FILE_NOT_FOUND
	var cfg := ConfigFile.new()
	var err := cfg.load(path)
	if err != OK:
		last_error = error_string(err)
		return err
	if cfg.has_section(LIKES_SECTION):
		for key in cfg.get_section_keys(LIKES_SECTION):
			if bool(cfg.get_value(LIKES_SECTION, key, false)):
				_likes[String(key)] = true
	if cfg.has_section(INSTALLED_SECTION):
		for key in cfg.get_section_keys(INSTALLED_SECTION):
			var target := str(cfg.get_value(INSTALLED_SECTION, key, ""))
			if target != "":
				_installed[String(key)] = target
	if cfg.has_section(ORIGINS_SECTION):
		for key in cfg.get_section_keys(ORIGINS_SECTION):
			var origin := _parse_origin(cfg.get_value(ORIGINS_SECTION, key, ""))
			if not origin.is_empty():
				_origins[String(key)] = origin
	return OK


func save_state() -> Error:
	# Keep every other section ([online] sources, author, legacy keys) but
	# fully own these three so removals stick.
	var cfg := ConfigFile.new()
	cfg.load(path)
	for section in [LIKES_SECTION, INSTALLED_SECTION, ORIGINS_SECTION]:
		if cfg.has_section(section):
			cfg.erase_section(section)
	for id in _likes:
		cfg.set_value(LIKES_SECTION, String(id), true)
	for id in _installed:
		cfg.set_value(INSTALLED_SECTION, String(id), String(_installed[id]))
	for id in _origins:
		cfg.set_value(ORIGINS_SECTION, String(id), JSON.stringify(_origins[id]))
	var dir := path.get_base_dir()
	if dir != "" and not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)
	var err := cfg.save(path)
	last_error = "" if err == OK else error_string(err)
	return err


func clear() -> void:
	_likes.clear()
	_installed.clear()
	_origins.clear()


# --------------------------------------------------------------------------
# Likes
# --------------------------------------------------------------------------

func is_liked(id: String) -> bool:
	return _likes.has(id)


## Flips the like and returns the new state.
func toggle_like(id: String) -> bool:
	if id == "":
		return false
	if _likes.has(id):
		_likes.erase(id)
		return false
	_likes[id] = true
	return true


## id -> 1 for every liked level; feeds the Popular sort.
func like_bonus() -> Dictionary:
	var out := {}
	for id in _likes:
		out[String(id)] = 1
	return out


func effective_likes(level: Dictionary) -> int:
	var id := str(level.get("id", ""))
	return int(level.get("likes", 0)) + (1 if _likes.has(id) else 0)


func liked_ids() -> Array:
	return _likes.keys()


# --------------------------------------------------------------------------
# Installed copies
# --------------------------------------------------------------------------

func set_installed(id: String, project_path: String) -> void:
	if id == "":
		return
	if project_path == "":
		_installed.erase(id)
	else:
		_installed[id] = project_path


func installed_path(id: String) -> String:
	return String(_installed.get(id, ""))


## True only when the recorded copy still exists on project storage - a file
## removed outside the browser is reported as not installed.
func is_installed(id: String) -> bool:
	var target := installed_path(id)
	return target != "" and FileAccess.file_exists(target)


func clear_installed(id: String) -> void:
	_installed.erase(id)
	_origins.erase(id)


func installed_ids() -> Array:
	return _installed.keys()


# --------------------------------------------------------------------------
# Origins (levels installed from an online source)
# --------------------------------------------------------------------------

func set_origin(id: String, source_url: String, level_id := "") -> void:
	if id == "" or source_url.strip_edges() == "":
		return
	_origins[id] = {
		"source_url": source_url.strip_edges(),
		"level_id": level_id if level_id != "" else id,
	}


func origin_for(id: String) -> Dictionary:
	var origin: Variant = _origins.get(id, {})
	return (origin as Dictionary).duplicate() if origin is Dictionary else {}


func has_origin(id: String) -> bool:
	return _origins.has(id)


func clear_origin(id: String) -> void:
	_origins.erase(id)


## Origin of whatever level is installed at [param project_path], with the
## catalog id added under "id". {} for a plain local project.
func origin_for_path(project_path: String) -> Dictionary:
	if project_path == "":
		return {}
	for id in _installed:
		if str(_installed[id]) == project_path and _origins.has(id):
			var origin: Dictionary = (_origins[id] as Dictionary).duplicate()
			origin["id"] = String(id)
			return origin
	return {}


static func _parse_origin(value: Variant) -> Dictionary:
	var data: Variant = value
	if value is String:
		var json := JSON.new()
		if json.parse(str(value)) != OK:
			return {}
		data = json.data
	if not data is Dictionary:
		return {}
	var url := str(data.get("source_url", "")).strip_edges()
	if url == "":
		return {}
	return {"source_url": url, "level_id": str(data.get("level_id", "")).strip_edges()}
