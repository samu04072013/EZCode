extends RefCounted
## Remote catalog source for the Online Levels browser.
##
## Resolves where the online catalog lives (env var -> user cfg -> none),
## fetches `<base>/catalog.json`, normalizes it with the same schema as the
## bundled catalog and merges it over the LOCAL catalog. Networking stays
## injectable so tests and captures never touch the network: the view passes
## HTTPRequest-backed Callables, tests pass fakes.
##
## fetcher: Callable(url: String, done: Callable) -> void
##   done receives { ok: bool, status: int, body: String, error: String }
##
## payload_fetcher: Callable(url, cache_path, on_progress, done) -> void
##   on_progress receives { bytes: int, elapsed: float }
##   done receives { ok: bool, status: int, path: String, error: String }

const Model := preload("res://src/online/levels_model.gd")

const ENV_KEY := "EZCODE_LEVELS_URL"
const CFG_PATH := "user://online_levels.cfg"
const CFG_SECTION := "online"
const CFG_KEY := "catalog_url"
const CACHE_DIR := "user://online_cache"
const CATALOG_FILE := "catalog.json"

var base_url := ""
var fetcher := Callable()
var payload_fetcher := Callable()


func _init(base := "", fetch := Callable()) -> void:
	base_url = base.strip_edges().trim_suffix("/")
	fetcher = fetch


# --------------------------------------------------------------------------
# URL resolution
# --------------------------------------------------------------------------

## Priority: EZCODE_LEVELS_URL, then the catalog_url key, then nothing.
static func resolve_source_url(env_url: String, cfg_url: String) -> String:
	var chosen := env_url.strip_edges()
	if chosen == "":
		chosen = cfg_url.strip_edges()
	return chosen.trim_suffix("/")


static func read_cfg_url(cfg_path := CFG_PATH) -> String:
	var cfg := ConfigFile.new()
	if cfg.load(cfg_path) != OK:
		return ""
	return str(cfg.get_value(CFG_SECTION, CFG_KEY, "")).strip_edges()


static func configured_url(cfg_path := CFG_PATH) -> String:
	return resolve_source_url(OS.get_environment(ENV_KEY), read_cfg_url(cfg_path))


## A base URL we are willing to send requests to: http(s) with a host.
static func is_valid_base(url: String) -> bool:
	var u := url.strip_edges()
	if not (u.begins_with("https://") or u.begins_with("http://")):
		return false
	var parts := u.split("://", true, 1)
	if parts.size() < 2:
		return false
	var host := parts[1].strip_edges()
	return host != "" and not host.begins_with("/")


static func catalog_url(base: String) -> String:
	return Model.join_url(base, CATALOG_FILE)


## Relative payloads resolve against the catalog base; absolute URLs and
## res:// paths are kept as they are.
static func resolve_payload(base: String, payload: String) -> String:
	var p := payload.strip_edges()
	if p == "":
		return ""
	if p.contains("://"):
		return p
	return Model.join_url(base, p)


# --------------------------------------------------------------------------
# Catalog fetching
# --------------------------------------------------------------------------

## Fetches and parses the remote catalog. [param done] always fires once with
## { ok, status, levels, error, url } - synchronously for fake fetchers, later
## for HTTPRequest.
func fetch(done: Callable) -> void:
	var result := {"ok": false, "status": 0, "levels": [], "error": "", "url": ""}
	if base_url == "":
		result["error"] = "No remote source configured."
		done.call(result)
		return
	if not is_valid_base(base_url):
		result["error"] = "Bad source URL: %s" % base_url
		done.call(result)
		return
	if not fetcher.is_valid():
		result["error"] = "No network fetcher available."
		done.call(result)
		return
	var url := catalog_url(base_url)
	result["url"] = url
	fetcher.call(url, func(raw: Dictionary) -> void:
		var parsed := parse_response(raw, base_url)
		parsed["url"] = url
		done.call(parsed))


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
	var levels := Model.parse_catalog(parsed, base)
	if levels.is_empty():
		return failure("Catalog has no usable levels.", status)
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
