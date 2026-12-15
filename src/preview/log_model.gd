class_name PreviewLogModel
extends RefCounted
## Severity-aware log for the preview console, plus the source-context
## window used by the jump-to-error pane. Pure data so it stays headless.

const INFO := "info"
const OUT := "out"
const WARN := "warn"
const ERROR := "error"

const TAG_INFO := "i"
const TAG_OUT := ">"
const TAG_WARN := "!"
const TAG_ERROR := "x"

## Newest last; oldest entries are dropped past this cap.
var entries: Array[Dictionary] = []
var max_entries := 200


func add(severity: String, text: String, detail := "", script_name := "", line := 0) -> Dictionary:
	var entry := {
		"severity": severity,
		"text": text,
		"detail": detail,
		"script": script_name,
		"line": line,
	}
	entries.append(entry)
	while entries.size() > max_entries:
		entries.pop_front()
	return entry


func clear() -> void:
	entries.clear()


func count() -> int:
	return entries.size()


func count_of(severity: String) -> int:
	var n := 0
	for e in entries:
		if String(e.severity) == severity:
			n += 1
	return n


func entry_at(index: int) -> Dictionary:
	if index < 0 or index >= entries.size():
		return {}
	return entries[index]


## Most recent error entry, or {} when the log is clean.
func last_error() -> Dictionary:
	for i in range(entries.size() - 1, -1, -1):
		if String(entries[i].severity) == ERROR:
			return entries[i]
	return {}


func has_error() -> bool:
	return not last_error().is_empty()


# --------------------------------------------------------------------------
# Presentation helpers
# --------------------------------------------------------------------------

## High-contrast severity colors for the log list at TV distance.
static func severity_color(severity: String) -> Color:
	match severity:
		ERROR:
			return ThemeFactory.RED
		WARN:
			return ThemeFactory.AMBER
		OUT:
			return ThemeFactory.TEXT
		_:
			return Color("#aab6cf")


static func severity_tag(severity: String) -> String:
	match severity:
		ERROR:
			return TAG_ERROR
		WARN:
			return TAG_WARN
		OUT:
			return TAG_OUT
		_:
			return TAG_INFO


static func severity_label(severity: String) -> String:
	match severity:
		ERROR:
			return "ERROR"
		WARN:
			return "WARN"
		OUT:
			return "OUTPUT"
		_:
			return "INFO"


# --------------------------------------------------------------------------
# Source context
# --------------------------------------------------------------------------

## Lines around `line` (1-based) from a script, clamped to the file.
## Returns [{number, text, is_error, is_blank}].
static func source_context(scripts: Dictionary, script_name: String, line: int,
		radius := 8) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var source := String(scripts.get(script_name, ""))
	if source == "":
		return out
	var lines := source.split("\n")
	if lines.is_empty():
		return out
	var target := clampi(line, 1, lines.size()) if line > 0 else 1
	var first := maxi(1, target - radius)
	var last := mini(lines.size(), target + radius)
	for n in range(first, last + 1):
		var text := String(lines[n - 1])
		out.append({
			"number": n,
			"text": text,
			"is_error": line > 0 and n == line,
			"is_blank": text.strip_edges() == "",
		})
	return out
