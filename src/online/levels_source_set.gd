extends RefCounted
## Loads levels from every configured source and keeps per-source status.
##
## One source is one entry of the SOURCES list ({label, url}). The merged
## catalog keeps the first source's copy of a duplicated id and stamps every
## level with its origin (source_url/source_label). Empty catalogs are a
## first-class EMPTY state, never an error; errors are reserved for servers
## that cannot be reached or return an invalid catalog.
##
## Networking stays injectable:
## fetcher: Callable(url: String, done: Callable) -> void
##   done receives { ok: bool, status: int, body: String, error: String }

const Model := preload("res://src/online/levels_model.gd")
const SourceScript := preload("res://src/online/levels_source.gd")

var sources: Array = []
var fetcher := Callable()
var entries: Array = []
## url -> { label, status: "online"|"empty"|"error", count, error }
var statuses: Dictionary = {}

var _queue: Array = []
var _done := Callable()
var _seen := {}

var _lookup_queue: Array = []
var _lookup_target := ""
var _lookup_done := Callable()


func _init(list: Array = [], fetch := Callable()) -> void:
	sources = SourceScript.parse_sources(list)
	fetcher = fetch


# --------------------------------------------------------------------------
# All sources
# --------------------------------------------------------------------------

## Fetches every source in list order, then calls [param done] once with
## summary().
func fetch_all(done: Callable) -> void:
	entries.clear()
	statuses.clear()
	_seen.clear()
	_queue = sources.duplicate()
	_done = done
	_step()


func _step() -> void:
	if _queue.is_empty():
		var finished := _done
		_done = Callable()
		if finished.is_valid():
			finished.call(summary())
		return
	var item: Dictionary = _queue.pop_front()
	var url := str(item.get("url", ""))
	var label := str(item.get("label", url))
	var source := SourceScript.new(url, fetcher)
	source.fetch(func(result: Dictionary) -> void:
		_record(url, label, result)
		_step())


func _record(url: String, label: String, result: Dictionary) -> void:
	if not bool(result.get("ok", false)):
		statuses[url] = {
			"label": label, "status": "error", "count": 0,
			"error": short_error(str(result.get("error", "Unreachable"))),
		}
		return
	var levels: Array = result.get("levels", [])
	if levels.is_empty():
		statuses[url] = {"label": label, "status": "empty", "count": 0, "error": ""}
		return
	for level in levels:
		var id := str(level.get("id", ""))
		if id == "" or _seen.has(id):
			continue
		_seen[id] = true
		var copy: Dictionary = level.duplicate(true)
		copy["source_url"] = url
		copy["source_label"] = label
		entries.append(copy)
	statuses[url] = {"label": label, "status": "online", "count": levels.size(), "error": ""}


## { levels, statuses, online, empty, errors, no_sources, all_empty }
func summary() -> Dictionary:
	var online := 0
	var empty := 0
	var errors := 0
	for url in statuses:
		match str(statuses[url].get("status", "")):
			"online":
				online += 1
			"empty":
				empty += 1
			"error":
				errors += 1
	return {
		"levels": entries,
		"statuses": statuses,
		"online": online,
		"empty": empty,
		"errors": errors,
		"no_sources": sources.is_empty(),
		"all_empty": not sources.is_empty() and entries.is_empty() and errors == 0,
	}


## Short reason for a status chip: "ERROR · Cannot connect".
static func short_error(message: String) -> String:
	var text := message.strip_edges().trim_suffix(".")
	if text.length() > 52:
		text = text.substr(0, 52).strip_edges() + "…"
	return text


## One source's status without touching the current merge.
func test_source(url: String, done: Callable) -> void:
	var source := SourceScript.new(url, fetcher)
	source.fetch(func(result: Dictionary) -> void:
		if not bool(result.get("ok", false)):
			done.call({
				"status": "error", "count": 0,
				"error": short_error(str(result.get("error", "Unreachable"))),
			})
			return
		var levels: Array = result.get("levels", [])
		done.call({
			"status": "online" if not levels.is_empty() else "empty",
			"count": levels.size(), "error": "",
		}))


# --------------------------------------------------------------------------
# Share-code lookup
# --------------------------------------------------------------------------

## Finds the level behind a share code on any configured source and loads it
## from that source's /api/levels/<id> endpoint.
## done receives { ok, level, source_url, error }.
func lookup_code(code: String, done: Callable) -> void:
	var wanted := Model.normalize_share_code(code)
	if wanted == "":
		done.call({
			"ok": false, "level": {}, "source_url": "",
			"error": "That is not a share code. Codes look like EZ-4F7K-2M9Q.",
		})
		return
	for level in entries:
		if Model.share_code(str(level.get("id", ""))) == wanted:
			done.call({
				"ok": true, "level": level,
				"source_url": str(level.get("source_url", "")), "error": "",
			})
			return
	_lookup_queue = sources.duplicate()
	_lookup_target = wanted
	_lookup_done = done
	_lookup_step()


func _lookup_step() -> void:
	if _lookup_queue.is_empty():
		var finished := _lookup_done
		_lookup_done = Callable()
		var hint := ""
		if not sources.is_empty():
			hint = " If a friend shared it, check SOURCES for their server (e.g. %s)." % \
				str(sources[0].get("url", ""))
		finished.call({
			"ok": false, "level": {}, "source_url": "",
			"error": "No level found for %s.%s" % [_lookup_target, hint],
		})
		return
	var item: Dictionary = _lookup_queue.pop_front()
	var url := str(item.get("url", ""))
	var label := str(item.get("label", url))
	var source := SourceScript.new(url, fetcher)
	source.fetch(func(result: Dictionary) -> void:
		if not bool(result.get("ok", false)):
			_lookup_step()
			return
		var found_id := ""
		for level in result.get("levels", []):
			if Model.share_code(str(level.get("id", ""))) == _lookup_target:
				found_id = str(level.get("id", ""))
				break
		if found_id == "":
			_lookup_step()
			return
		_fetch_level(url, label, found_id))


func _fetch_level(url: String, label: String, id: String) -> void:
	var endpoint := Model.join_url(url, "api/levels/" + id.uri_encode())
	fetcher.call(endpoint, func(raw: Dictionary) -> void:
		var finished := _lookup_done
		_lookup_done = Callable()
		if not bool(raw.get("ok", false)):
			finished.call({
				"ok": false, "level": {}, "source_url": url,
				"error": "%s has the code but the level could not be loaded (%s)." % [
					label, short_error(str(raw.get("error", "request failed")))],
			})
			return
		var parsed: Variant = null
		var json := JSON.new()
		if json.parse(str(raw.get("body", ""))) == OK:
			parsed = json.data
		var raw_level: Dictionary = {}
		if parsed is Dictionary:
			raw_level = parsed["level"] if parsed.get("level") is Dictionary else parsed
		var level := Model.normalize_entry(raw_level, url)
		if level.is_empty():
			finished.call({
				"ok": false, "level": {}, "source_url": url,
				"error": "%s returned no usable level data." % label,
			})
			return
		level["source_url"] = url
		level["source_label"] = label
		finished.call({"ok": true, "level": level, "source_url": url, "error": ""}))
