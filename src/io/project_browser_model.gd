class_name ProjectBrowserModel
extends RefCounted
## Pure state and formatting for the project browser.
##
## Deliberately free of App/UI references so it can be unit tested in the
## headless runner: search filtering, row-verb availability, the current
## project's dirty indicator and the list formatting all live here.

## Fingerprint of the document that was last written/loaded, used to tell
## whether the in-memory project still matches project storage.
var baseline_path := ""
var baseline_fingerprint := 0
var has_baseline := false


# --------------------------------------------------------------------------
# Dirty tracking
# --------------------------------------------------------------------------

func reset(path: String, document_fingerprint: int) -> void:
	baseline_path = path
	baseline_fingerprint = document_fingerprint
	has_baseline = true


func clear_baseline() -> void:
	baseline_path = ""
	baseline_fingerprint = 0
	has_baseline = false


func matches_path(path: String) -> bool:
	return has_baseline and baseline_path == path


func is_dirty(project: ProjectData) -> bool:
	if not has_baseline:
		return true
	return fingerprint(project) != baseline_fingerprint


## {dirty, text, tone} for the current-project strip. tone is "ok" or "warn".
func dirty_state(project: ProjectData, current_path: String) -> Dictionary:
	if current_path == "":
		return {"dirty": true, "text": "Unsaved", "tone": "warn"}
	if not matches_path(current_path):
		return {"dirty": true, "text": "Unsaved changes", "tone": "warn"}
	if is_dirty(project):
		return {"dirty": true, "text": "Unsaved changes", "tone": "warn"}
	return {"dirty": false, "text": "Saved to SD", "tone": "ok"}


## Cheap content fingerprint: Variant hashing walks dictionaries/arrays and
## hashes packed byte arrays by content, so sprite edits change the result.
static func fingerprint(project: ProjectData) -> int:
	if project == null:
		return 0
	var acc := 7
	var parts: Array = [
		project.project_name,
		project.entry_script,
		project.scripts,
		project.sprites,
		project.sounds,
		project.graphs,
		project.settings,
	]
	for part in parts:
		acc = (acc * 31 + hash(part)) & 0x7fffffff
	return acc


# --------------------------------------------------------------------------
# List helpers
# --------------------------------------------------------------------------

## Case-insensitive filter over project name and path; every whitespace
## separated term must match. An empty query keeps everything.
static func filter_entries(entries: Array, query: String) -> Array:
	var q := query.strip_edges().to_lower()
	if q == "":
		return entries.duplicate()
	var terms := q.split(" ", false)
	var out: Array = []
	for entry in entries:
		if not entry is Dictionary:
			continue
		var haystack := "%s %s" % [entry.get("name", ""), entry.get("path", "")]
		haystack = haystack.to_lower()
		var all := true
		for term in terms:
			if not haystack.contains(term):
				all = false
				break
		if all:
			out.append(entry)
	return out


## Which row verbs make sense for an entry (broken archives can only be
## deleted; nothing can be done without a selection).
static func verbs_for(entry: Dictionary) -> Dictionary:
	var has := not entry.is_empty() and String(entry.get("path", "")) != ""
	var usable := has and not bool(entry.get("broken", false))
	return {
		"open": usable,
		"rename": usable,
		"duplicate": usable,
		"delete": has,
	}


# --------------------------------------------------------------------------
# Formatting
# --------------------------------------------------------------------------

static func fmt_bytes(n: int) -> String:
	if n < 1024:
		return "%d B" % n
	if n < 1024 * 1024:
		return "%.1f KB" % (n / 1024.0)
	if n < 1024 * 1024 * 1024:
		return "%.1f MB" % (n / 1048576.0)
	return "%.2f GB" % (n / 1073741824.0)


## Relative for the last day, then a local date/time. `now` is injectable
## for tests; pass -1 to use the clock.
static func fmt_modified(unix: int, now: int = -1) -> String:
	if unix <= 0:
		return "unknown"
	if now < 0:
		now = int(Time.get_unix_time_from_system())
	var diff := maxi(0, now - unix)
	if diff < 60:
		return "just now"
	if diff < 3600:
		return "%d min ago" % int(diff / 60.0)
	if diff < 86400:
		return "%d h ago" % int(diff / 3600.0)
	var bias := int(Time.get_time_zone_from_system().get("bias", 0)) * 60
	var d := Time.get_datetime_dict_from_unix_time(unix + bias)
	var months: Array[String] = ["Jan", "Feb", "Mar", "Apr", "May", "Jun",
		"Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
	return "%s %d, %02d:%02d" % [months[clampi(int(d.month) - 1, 0, 11)],
		int(d.day), int(d.hour), int(d.minute)]


static func fmt_counts(counts: Dictionary) -> String:
	var bits: Array[String] = []
	for key in ["scripts", "sprites", "sounds", "graphs"]:
		var n := int(counts.get(key, 0))
		if n > 0:
			bits.append("%d %s" % [n, key if n != 1 else key.trim_suffix("s")])
	return " · ".join(bits) if not bits.is_empty() else "empty project"
