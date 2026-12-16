extends RefCounted
## Publishes the current project to the configured level server.
##
## Owns the slug, the request shape, project packaging, the persisted
## server/key/author settings and the HTTP status mapping. The upload itself is
## an injectable Callable, so tests (and captures) never touch the network:
##
## uploader: Callable(request: Dictionary, done: Callable) -> void
##   request: { url: String, headers: PackedStringArray, body: String, id: String }
##   done:    { ok: bool, status: int, body: String, error: String }

const Model := preload("res://src/online/levels_model.gd")
const SourceScript := preload("res://src/online/levels_source.gd")

const CFG_PATH := "user://online_levels.cfg"
const CFG_SECTION := "online"
const URL_KEY := "catalog_url"
const API_KEY := "api_key"
const AUTHOR_KEY := "author"
const UPLOAD_PATH := "api/levels"
const MAX_ID := 64
const MAX_TAGS := 8

var base_url := ""
var api_key := ""
var uploader := Callable()


func _init(base := "", key := "", post := Callable()) -> void:
	base_url = base.strip_edges().trim_suffix("/")
	api_key = key.strip_edges()
	uploader = post


# --------------------------------------------------------------------------
# Slug
# --------------------------------------------------------------------------

## Lowercase a-z, 0-9, "_" and "-" only, at most 64 chars. Everything else
## collapses into a single separator; empty titles become "level".
static func slugify(title: String) -> String:
	var out := ""
	var last_sep := false
	for ch in title.to_lower():
		var keep := (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9") or ch == "_" or ch == "-"
		if keep:
			out += ch
			last_sep = ch == "-" or ch == "_"
		elif not last_sep:
			out += "-"
			last_sep = true
	out = out.trim_prefix("-").trim_prefix("_").trim_suffix("-").trim_suffix("_")
	if out.length() > MAX_ID:
		out = out.substr(0, MAX_ID)
		while out.ends_with("-") or out.ends_with("_"):
			out = out.left(-1)
	return out if out != "" else "level"


# --------------------------------------------------------------------------
# Request
# --------------------------------------------------------------------------

## Comma string, array or PackedStringArray -> clean unique tag list.
static func normalize_tags(value: Variant) -> Array:
	var raw: Array = []
	if value is Array:
		raw = value
	elif value is PackedStringArray:
		for item in value:
			raw.append(item)
	elif value is String:
		raw = value.split(",", false)
	var out: Array = []
	for item in raw:
		var tag := str(item).strip_edges()
		if tag != "" and not out.has(tag):
			out.append(tag)
		if out.size() >= MAX_TAGS:
			break
	return out


## Builds the POST request for /api/levels. The payload is expected to be
## already base64 encoded in meta["payload_base64"] (or raw bytes).
static func build_request(meta: Dictionary, base := "", key := "") -> Dictionary:
	var target := (base if base != "" else str(meta.get("base_url", ""))).strip_edges().trim_suffix("/")
	var api := (key if key != "" else str(meta.get("api_key", ""))).strip_edges()
	var body := {
		"id": slugify(str(meta.get("id", meta.get("title", "")))),
		"title": str(meta.get("title", "")).strip_edges(),
		"author": str(meta.get("author", "")).strip_edges(),
		"description": str(meta.get("description", "")).strip_edges(),
		"category": str(meta.get("category", "")).strip_edges(),
		"tags": normalize_tags(meta.get("tags", [])),
		"version": str(meta.get("version", "1.0")).strip_edges(),
		"payload_base64": str(meta.get("payload_base64", "")),
	}
	var headers := PackedStringArray(["Content-Type: application/json"])
	if api != "":
		headers.append("X-API-Key: " + api)
	return {
		"url": Model.join_url(target, UPLOAD_PATH),
		"headers": headers,
		"body": JSON.stringify(body),
		"id": str(body["id"]),
	}


## Sends the level. [param done] always fires once with
## { ok, status, error, id }.
func publish(meta: Dictionary, payload: PackedByteArray, done: Callable) -> void:
	var target := str(meta.get("base_url", base_url)).strip_edges()
	var key := str(meta.get("api_key", api_key)).strip_edges()
	if target == "":
		done.call(_result(false, 0, "No server URL configured.", ""))
		return
	if not SourceScript.is_valid_base(target):
		done.call(_result(false, 0, "Server URL must start with https:// (or http://).", ""))
		return
	if key == "":
		done.call(_result(false, 0, "Add your API key to publish.", ""))
		return
	if not uploader.is_valid():
		done.call(_result(false, 0, "No uploader available.", ""))
		return
	var enriched := meta.duplicate()
	enriched["base_url"] = target
	enriched["api_key"] = key
	enriched["payload_base64"] = Marshalls.raw_to_base64(payload) if not payload.is_empty() else ""
	var request := build_request(enriched)
	uploader.call(request, func(raw: Dictionary) -> void:
		done.call(normalize_response(raw, request["id"])))


static func _result(ok: bool, status: int, error: String, id: String) -> Dictionary:
	return {"ok": ok, "status": status, "error": error, "id": id}


## Maps a transport response to a clear message. 401/409/413/5xx and network
## failures each get their own text.
static func normalize_response(raw: Dictionary, id := "") -> Dictionary:
	var status := int(raw.get("status", 0))
	if bool(raw.get("ok", false)) and status >= 200 and status < 300:
		return _result(true, status, "", id)
	var mapped := error_for_status(status)
	var body := str(raw.get("body", ""))
	var json := JSON.new()
	if json.parse(body) == OK and json.data is Dictionary:
		var detail := str(json.data.get("error", json.data.get("message", ""))).strip_edges()
		if mapped == "" and detail != "":
			mapped = detail
		elif detail != "" and mapped != "":
			mapped = "%s (%s)" % [mapped, detail]
	if mapped == "":
		var reason := str(raw.get("error", "")).strip_edges()
		mapped = reason if reason != "" else "Publish failed (%d)." % status
	return _result(false, status, mapped, id)


static func error_for_status(status: int) -> String:
	match status:
		401:
			return "API key rejected (401). Check the key and try again."
		403:
			return "This key is not allowed to publish (403)."
		404:
			return "Publish endpoint not found (404). Check the server URL."
		409:
			return "That id already exists (409). Pick another id."
		413:
			return "Project too large for the server (413)."
		429:
			return "Too many publishes (429). Wait a moment."
	if status >= 500:
		return "Server error (%d). Try again later." % status
	return ""


# --------------------------------------------------------------------------
# Packaging
# --------------------------------------------------------------------------

## Saves [param project] to a unique hidden temp .ezp through the real store,
## reads the bytes back and deletes the temp file. Never touches a user file.
static func package_project(store: ProjectIO, project: ProjectData) -> Dictionary:
	var empty := {"ok": false, "bytes": PackedByteArray(), "error": ""}
	if store == null or project == null:
		empty["error"] = "Nothing to package."
		return empty
	var dir := store.ensure_projects_root()
	DirAccess.make_dir_recursive_absolute(dir)
	var temp := ""
	var n := 0
	while true:
		temp = dir.path_join(".publish_%d_%d.ezp" % [Time.get_ticks_usec(), n])
		if not FileAccess.file_exists(temp):
			break
		n += 1
	var err := store.save(project, temp)
	if err != OK:
		_remove(temp)
		empty["error"] = "Could not package the project (%s)." % error_string(err)
		return empty
	var bytes := FileAccess.get_file_as_bytes(temp)
	_remove(temp)
	_remove(temp + ".bak")
	if bytes.is_empty():
		empty["error"] = "Packaged project is empty."
		return empty
	return {"ok": true, "bytes": bytes, "error": ""}


static func _remove(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)


# --------------------------------------------------------------------------
# Config (shared file with the browser state and the source URL)
# --------------------------------------------------------------------------

static func read_config(cfg_path := CFG_PATH) -> Dictionary:
	var out := {"catalog_url": "", "api_key": "", "author": ""}
	var cfg := ConfigFile.new()
	if cfg.load(cfg_path) != OK:
		return out
	out["catalog_url"] = str(cfg.get_value(CFG_SECTION, URL_KEY, "")).strip_edges()
	out["api_key"] = str(cfg.get_value(CFG_SECTION, API_KEY, "")).strip_edges()
	out["author"] = str(cfg.get_value(CFG_SECTION, AUTHOR_KEY, "")).strip_edges()
	return out


## Load-modify-save, so likes/installed sections written by the browser stay.
static func save_config(cfg_path: String, values: Dictionary) -> Error:
	var cfg := ConfigFile.new()
	cfg.load(cfg_path)
	for key in [URL_KEY, API_KEY, AUTHOR_KEY]:
		if values.has(key):
			cfg.set_value(CFG_SECTION, key, str(values[key]).strip_edges())
	var dir := cfg_path.get_base_dir()
	if dir != "":
		DirAccess.make_dir_recursive_absolute(dir)
	return cfg.save(cfg_path)
