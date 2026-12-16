extends RefCounted
## Pure data model for the online-levels browser.
##
## Parses the shipped local catalog, searches / filters / sorts it and
## formats the small strings the view shows. No scene tree, no App, no
## filesystem writes - safe to exercise headless in tests.

const CATALOG_PATH := "res://src/online/catalog.json"
const LEVELS_DIR := "res://src/online/levels"
const ALL_CATEGORIES := "All"

const SORT_KEYS: Array[String] = ["popular", "new", "small"]
const SORT_LABELS := {"popular": "POPULAR", "new": "NEW", "small": "SMALL"}

const MONTHS := ["Jan", "Feb", "Mar", "Apr", "May", "Jun",
	"Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

## Speed used by the simulated download readout (the catalog is local).
const SIMULATED_SPEED_KBPS := 1024.0


# --------------------------------------------------------------------------
# Catalog
# --------------------------------------------------------------------------

## Reads and parses catalog.json. Returns [] when the file is missing.
static func load_catalog(path := CATALOG_PATH) -> Array:
	if not FileAccess.file_exists(path):
		return []
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return []
	var text := f.get_as_text()
	f.close()
	return parse_catalog(JSON.parse_string(text))


## Accepts either a plain array of entries or { "levels": [...] } and keeps
## only well-formed, uniquely identified levels. [param payload_base] is the
## remote catalog base URL: relative payload paths resolve against it and a
## missing payload becomes <base>/<id>.ezp instead of the bundled path.
static func parse_catalog(raw: Variant, payload_base := "") -> Array:
	var entries: Array = []
	if raw is Array:
		entries = raw
	elif raw is Dictionary and raw.get("levels") is Array:
		entries = raw["levels"]
	var out: Array = []
	var seen := {}
	for item in entries:
		if not item is Dictionary:
			continue
		var level := normalize_entry(item, payload_base)
		if level.is_empty():
			continue
		var id := str(level["id"])
		if seen.has(id):
			continue
		seen[id] = true
		out.append(level)
	return out


## Joins a base URL and a relative path with exactly one slash.
static func join_url(base: String, path: String) -> String:
	var clean_base := base.strip_edges().trim_suffix("/")
	var clean_path := path.strip_edges().trim_prefix("./").trim_prefix("/")
	if clean_base == "":
		return clean_path
	if clean_path == "":
		return clean_base
	return clean_base + "/" + clean_path


## Coerces one raw JSON entry into the shape the view uses. Returns {} when
## the entry has no usable id or title.
static func normalize_entry(raw: Dictionary, payload_base := "") -> Dictionary:
	var id := str(raw.get("id", "")).strip_edges()
	var title := str(raw.get("title", "")).strip_edges()
	if id == "" or title == "":
		return {}
	var tags: Array = []
	if raw.get("tags") is Array:
		for tag in raw["tags"]:
			var text := str(tag).strip_edges()
			if text != "":
				tags.append(text)
	var category := str(raw.get("category", "")).strip_edges()
	if category == "" and not tags.is_empty():
		category = str(tags[0])
	if category == "":
		category = "Misc"
	var author := str(raw.get("author", "")).strip_edges()
	if author == "":
		author = "unknown"
	var payload := str(raw.get("payload", "")).strip_edges()
	if payload == "":
		if payload_base == "":
			payload = LEVELS_DIR.path_join(id + ".ezp")
		else:
			payload = join_url(payload_base, id + ".ezp")
	elif payload_base != "" and not payload.contains("://"):
		payload = join_url(payload_base, payload)
	return {
		"id": id,
		"title": title,
		"author": author,
		"category": category,
		"description": str(raw.get("description", "")).strip_edges(),
		"tags": tags,
		"likes": maxi(0, int(raw.get("likes", 0))),
		"size_kb": maxi(1, int(raw.get("size_kb", 1))),
		"updated": str(raw.get("updated", "")).strip_edges(),
		"version": str(raw.get("version", "1.0")).strip_edges(),
		"payload": payload,
	}


static func payload_exists(level: Dictionary) -> bool:
	return FileAccess.file_exists(String(level.get("payload", "")))


# --------------------------------------------------------------------------
# Search / filter / sort
# --------------------------------------------------------------------------

static func filter_levels(levels: Array, query: String, category := ALL_CATEGORIES) -> Array:
	var terms := query.to_lower().strip_edges().split(" ", false)
	var out: Array = []
	for level in levels:
		if not level is Dictionary:
			continue
		if category != "" and category != ALL_CATEGORIES and String(level.get("category", "")) != category:
			continue
		if matches(level, terms):
			out.append(level)
	return out


static func matches(level: Dictionary, terms: PackedStringArray) -> bool:
	if terms.is_empty():
		return true
	var hay := "%s %s %s %s %s %s" % [
		str(level.get("id", "")), str(level.get("title", "")),
		str(level.get("author", "")), str(level.get("category", "")),
		" ".join(PackedStringArray(level.get("tags", []))),
		str(level.get("description", "")),
	]
	hay = hay.to_lower()
	for term in terms:
		if not hay.contains(term):
			return false
	return true


## Returns a sorted copy. [param extra_likes] maps id -> locally added likes
## so the Popular order follows a like the user just gave.
static func sort_levels(levels: Array, sort_key: String, extra_likes := {}) -> Array:
	var out := levels.duplicate()
	match sort_key:
		"new":
			out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
				var ua := str(a.get("updated", ""))
				var ub := str(b.get("updated", ""))
				if ua != ub:
					return ua > ub
				return str(a.get("title", "")) < str(b.get("title", "")))
		"small":
			out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
				var sa := int(a.get("size_kb", 0))
				var sb := int(b.get("size_kb", 0))
				if sa != sb:
					return sa < sb
				return str(a.get("title", "")) < str(b.get("title", "")))
		_:
			out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
				var la := int(a.get("likes", 0)) + int(extra_likes.get(str(a.get("id", "")), 0))
				var lb := int(b.get("likes", 0)) + int(extra_likes.get(str(b.get("id", "")), 0))
				if la != lb:
					return la > lb
				return str(a.get("title", "")) < str(b.get("title", "")))
	return out


static func apply(levels: Array, query: String, category: String, sort_key: String,
		extra_likes := {}) -> Array:
	return sort_levels(filter_levels(levels, query, category), sort_key, extra_likes)


## Unique categories in catalog order, with All first.
static func categories(levels: Array) -> Array:
	var out: Array = [ALL_CATEGORIES]
	for level in levels:
		if not level is Dictionary:
			continue
		var category := str(level.get("category", "Misc"))
		if not out.has(category):
			out.append(category)
	return out


# --------------------------------------------------------------------------
# Formatting
# --------------------------------------------------------------------------

static func fmt_size(kb: int) -> String:
	if kb >= 1024:
		return "%.1f MB" % (kb / 1024.0)
	return "%d KB" % maxi(0, kb)


static func fmt_date(iso: String) -> String:
	var parts := iso.split("-")
	if parts.size() != 3:
		return iso if iso != "" else "unknown"
	var year := int(parts[0])
	var month := int(parts[1])
	var day := int(parts[2])
	if month < 1 or month > 12:
		return iso
	return "%s %d, %d" % [MONTHS[month - 1], day, year]


static func fmt_tags(tags: Array, limit := 0) -> String:
	var shown := tags if limit <= 0 else tags.slice(0, limit)
	return " · ".join(PackedStringArray(shown))


# --------------------------------------------------------------------------
# Share codes (Mario Maker style)
# --------------------------------------------------------------------------

const CODE_ALPHABET := "23456789ABCDEFGHJKLMNPQRSTUVWXYZ"


## Deterministic short code for a level id: EZ-XXXX-XXXX. Not reversible - a
## client looks the code up on the level's server.
static func share_code(id: String) -> String:
	var clean := id.strip_edges()
	if clean == "":
		clean = "level"
	var a := _fnv1a(clean)
	var b := _fnv1a(clean + "#ezcode")
	return "EZ-%s-%s" % [_code_group(a), _code_group(b)]


## Accepts "ez 4f7k 2m9q", "EZ-4F7K-2M9Q", ... and returns the canonical code,
## or "" when it is not eight usable characters.
static func normalize_share_code(text: String) -> String:
	var raw := ""
	for ch in text.to_upper():
		if (ch >= "A" and ch <= "Z") or (ch >= "0" and ch <= "9"):
			raw += ch
	if raw.begins_with("EZ") and raw.length() > 8:
		raw = raw.substr(2)
	if raw.length() != 8:
		return ""
	return "EZ-%s-%s" % [raw.substr(0, 4), raw.substr(4, 4)]


static func _fnv1a(text: String) -> int:
	var h := 2166136261
	for i in text.length():
		h = (h ^ text.unicode_at(i)) & 0xFFFFFFFF
		h = (h * 16777619) & 0xFFFFFFFF
	return h


static func _code_group(value: int) -> String:
	var out := ""
	var v := value
	for i in 4:
		out += CODE_ALPHABET[v & 31]
		v = v >> 5
	return out


## Deterministic readout for the clearly-labelled simulated download.
static func download_text(progress: float, size_kb: int, speed_kbps := SIMULATED_SPEED_KBPS) -> Dictionary:
	var p := clampf(progress, 0.0, 1.0)
	var percent := int(round(p * 100.0))
	var total := maxi(1, size_kb)
	var done_kb := int(round(total * p))
	var remaining := maxf(0.0, float(total - done_kb))
	var eta := int(ceil(remaining / maxf(1.0, speed_kbps)))
	return {
		"percent": percent,
		"eta": eta,
		"done_kb": done_kb,
		"text": "%d%%  ·  %s / %s  ·  ETA %ds" % [percent, fmt_size(done_kb), fmt_size(total), eta],
	}
