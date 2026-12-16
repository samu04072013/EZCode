extends RefCounted
## Remote catalog source for the Online Levels browser.
##
## Reads the server URL persisted in user://online_levels.cfg, fetches
## `<base>/catalog.json`, normalizes it with the same schema as the bundled
## catalog and merges it over the LOCAL catalog. The base may be an http(s)
## URL or a local path (res://, user:// or an absolute directory). Networking
## stays injectable so tests and captures never touch the network: the view
## passes HTTPRequest-backed Callables, tests pass fakes.
##
## fetcher: Callable(url: String, done: Callable) -> void
##   done receives { ok: bool, status: int, body: String, error: String }
##
## payload_fetcher: Callable(url, cache_path, on_progress, done) -> void
##   on_progress receives { bytes: int, elapsed: float }
##   done receives { ok: bool, status: int, path: String, error: String }

const Model := preload("res://src/online/levels_model.gd")

const CFG_PATH := "user://online_levels.cfg"
const CFG_SECTION := "online"
const CFG_KEY := "catalog_url"
const CACHE_DIR := "user://online_cache"
const CATALOG_FILE := "catalog.json"

var base_url := ""
var fetcher := Callable()
var payload_fetcher := Callable()


func _init(base := "", fetch := Callable()) -> void:
	base_url = normalize_base(base)
	fetcher = fetch


# --------------------------------------------------------------------------
# URL resolution
# --------------------------------------------------------------------------

## The server URL is configured in the UI and persisted in the cfg file -
## there is deliberately no environment-variable override.
static func resolve_source_url(cfg_url: String) -> String:
	return normalize_base(cfg_url)


static func read_cfg_url(cfg_path := CFG_PATH) -> String:
	var cfg := ConfigFile.new()
	if cfg.load(cfg_path) != OK:
		return ""
	return str(cfg.get_value(CFG_SECTION, CFG_KEY, "")).strip_edges()


static func configured_url(cfg_path := CFG_PATH) -> String:
	return resolve_source_url(read_cfg_url(cfg_path))


## Trims whitespace and a trailing slash; file:// paths become plain paths.
static func normalize_base(url: String) -> String:
	var u := url.strip_edges()
	if u.begins_with("file://"):
		u = u.trim_prefix("file://")
	return u.trim_suffix("/")


static func is_http_base(url: String) -> bool:
	var u := normalize_base(url)
	return u.begins_with("https://") or u.begins_with("http://")


static func is_local_base(url: String) -> bool:
	var u := normalize_base(url)
	return u.begins_with("res://") or u.begins_with("user://") or u.begins_with("/")


## A base we are willing to send requests to or read from: http(s) with a
## host, or a local directory path.
static func is_valid_base(url: String) -> bool:
	var u := normalize_base(url)
	if u == "":
		return false
	if is_local_base(u):
		return true
	if not is_http_base(u):
		return false
	var parts := u.split("://", true, 1)
	if parts.size() < 2:
		return false
	var host := parts[1].strip_edges()
	return host != "" and not host.begins_with("/")


static func catalog_url(base: String) -> String:
	return Model.join_url(normalize_base(base), CATALOG_FILE)


## Relative payloads resolve against the catalog base; absolute URLs and
## res:// paths are kept as they are.
static func resolve_payload(base: String, payload: String) -> String:
	var p := payload.strip_edges()
	if p == "":
		return ""
	if p.contains("://") and not p.begins_with("file://"):
		return p
	if p.begins_with("file://"):
		p = p.trim_prefix("file://")
	var b := normalize_base(base)
	if b == "":
		return p
	return Model.join_url(b, p)


# --------------------------------------------------------------------------
# Catalog fetching
# --------------------------------------------------------------------------

## Fetches and parses the catalog. [param done] always fires once with
## { ok, status, levels, error, url } - synchronously for fake fetchers or
## local paths, later for HTTPRequest.
func fetch(done: Callable) -> void:
	var result := {"ok": false, "status": 0, "levels": [], "error": "", "url": ""}
	if base_url == "":
		result["error"] = "No server URL configured."
		done.call(result)
		return
	if not is_valid_base(base_url):
		result["error"] = "Bad server URL: %s" % base_url
		done.call(result)
		return
	var url := catalog_url(base_url)
	result["url"] = url
	# A local path is read straight from disk - no network involved.
	if is_local_base(base_url):
		done.call(_read_local_catalog(url))
		return
	if not fetcher.is_valid():
		result["error"] = "No network fetcher available."
		done.call(result)
		return
	fetcher.call(url, func(raw: Dictionary) -> void:
		var parsed := parse_response(raw, base_url)
		parsed["url"] = url
		done.call(parsed))


func _read_local_catalog(url: String) -> Dictionary:
	if not FileAccess.file_exists(url):
		return parse_response({"ok": false, "status": 404}, base_url)
	var body := FileAccess.get_file_as_string(url)
	return parse_response({"ok": true, "status": 200, "body": body}, base_url)


## Turns a transport response into either a normalized catalog or a clear
## error. Never throws: every malformed input maps to an error message.
static func parse_response(raw: Dictionary, base: String) -> Dictionary:
	var status := int(raw.get("status", 0))
	if status == 404:
		return failure("Catalog not found (404).", status)
	if status >= 400:
		return failure("Server error (%d)." % status, status)
	if not bool(raw.get("ok", false)):
		var reason := str(raw.get("error", "")).strip_edges()
		return failure(reason if reason != "" else "Connection failed.", status)
	var body := str(raw.get("body", ""))
	if body.strip_edges() == "":
		return failure("Empty catalog response.", status)
	var json := JSON.new()
	if json.parse(body) != OK:
		return failure("Catalog is not valid JSON.", status)
	var parsed: Variant = json.data
	if not (parsed is Dictionary or parsed is Array):
		return failure("Catalog has no usable levels.", status)
	# A valid catalog with zero levels is EMPTY, not an error - the source hub
	# reports it as such and the UI never paints it red.
	var levels := Model.parse_catalog(parsed, base)
	return {"ok": true, "status": status, "levels": levels, "error": ""}


static func failure(message: String, status := 0) -> Dictionary:
	return {"ok": false, "status": status, "levels": [], "error": message}


## Remote entries win on id collisions, bundled entries fill the rest, so the
## browser never loses the LOCAL catalog when ONLINE is active.
static func merge_catalogs(remote: Array, local: Array) -> Array:
	var seen := {}
	var out: Array = []
	for group in [remote, local]:
		for level in group:
			if not level is Dictionary:
				continue
			var id := str(level.get("id", ""))
			if id == "" or seen.has(id):
				continue
			seen[id] = true
			out.append(level)
	return out


# --------------------------------------------------------------------------
# Payload download
# --------------------------------------------------------------------------

## Downloads [param level]'s .ezp into the cache and reports progress. The
## installer then verifies and copies the cached file into project storage.
func fetch_payload(level: Dictionary, on_progress: Callable, done: Callable) -> void:
	var url := resolve_payload(base_url, str(level.get("payload", "")))
	if not (url.begins_with("https://") or url.begins_with("http://")):
		done.call({"ok": false, "status": 0, "path": "", "error": "Not a remote payload."})
		return
	if not payload_fetcher.is_valid():
		done.call({"ok": false, "status": 0, "path": "", "error": "No network fetcher available."})
		return
	payload_fetcher.call(url, cache_path(str(level.get("id", "level"))), on_progress, done)


static func cache_dir() -> String:
	return CACHE_DIR


static func cache_path(id: String) -> String:
	return CACHE_DIR.path_join(safe_name(id) + ".ezp")


static func safe_name(id: String) -> String:
	var base := id.to_lower().validate_filename().replace(" ", "_").replace(".", "_")
	while base.contains("__"):
		base = base.replace("__", "_")
	base = base.trim_prefix("_").trim_suffix("_")
	return base if base != "" else "level"


# --------------------------------------------------------------------------
# Multiple sources (JSON list under [online] servers)
# --------------------------------------------------------------------------

const SERVERS_KEY := "servers"


## [{label, url}] from the cfg. A legacy single catalog_url migrates into the
## list (and is persisted) on first read; catalog_url stays mirrored to the
## first source for older builds.
static func load_sources(cfg_path := CFG_PATH) -> Array:
	var cfg := ConfigFile.new()
	if cfg.load(cfg_path) != OK:
		return []
	var list := parse_sources(cfg.get_value(CFG_SECTION, SERVERS_KEY, ""))
	if list.is_empty():
		var legacy := str(cfg.get_value(CFG_SECTION, CFG_KEY, "")).strip_edges()
		if legacy != "":
			list = [{"label": label_for_url(legacy), "url": normalize_base(legacy)}]
			_store_sources(cfg, list)
			cfg.save(cfg_path)
	return list


## Accepts a JSON string (as stored in the cfg), an Array of {label, url}
## dictionaries, or an empty value. Invalid/duplicate entries drop out.
static func parse_sources(value: Variant) -> Array:
	var raw: Variant = value
	if value is String:
		var text := str(value).strip_edges()
		if text == "":
			return []
		var json := JSON.new()
		if json.parse(text) != OK:
			return []
		raw = json.data
	if not raw is Array:
		return []
	var out: Array = []
	var seen := {}
	for item in raw:
		if not item is Dictionary:
			continue
		var url := normalize_base(str(item.get("url", "")))
		if url == "" or seen.has(url):
			continue
		seen[url] = true
		var label := str(item.get("label", "")).strip_edges()
		if label == "":
			label = label_for_url(url)
		out.append({"label": label, "url": url})
	return out


static func save_sources(cfg_path: String, sources: Array) -> Error:
	var cfg := ConfigFile.new()
	cfg.load(cfg_path)
	var clean := parse_sources(sources)
	_store_sources(cfg, clean)
	# Mirror the first source so older builds still see one server.
	cfg.set_value(CFG_SECTION, CFG_KEY, str(clean[0].get("url", "")) if not clean.is_empty() else "")
	var dir := cfg_path.get_base_dir()
	if dir != "":
		DirAccess.make_dir_recursive_absolute(dir)
	return cfg.save(cfg_path)


static func _store_sources(cfg: ConfigFile, sources: Array) -> void:
	cfg.set_value(CFG_SECTION, SERVERS_KEY, JSON.stringify(sources))


## Friendly default label: the host for URLs, the folder for local paths.
static func label_for_url(url: String) -> String:
	var u := normalize_base(url)
	if u == "":
		return "Server"
	if is_local_base(u):
		var tail := u.get_file()
		return tail.capitalize() if tail != "" else "Local"
	var parts := u.split("://", true, 1)
	if parts.size() > 1:
		return parts[1].get_slice("/", 0)
	return u
