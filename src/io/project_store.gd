class_name ProjectStore
extends ProjectIO
## project persistence for EZCode projects.
##
## One project is one `.ezp` file: a ZIP archive holding
##   project.json           the ProjectData document (see project_data.gd)
##   meta.json              browser metadata (name, modified, counts, ...)
##   assets/thumbnail.png   small cartridge label drawn from the project
##
## Saves are atomic: the archive is written to `<path>.tmp`, read back and
## verified, then renamed over the target. The previous version is kept as
## `<path>.bak`, so a bad save can never eat the last good one.

const STORE_FORMAT_VERSION := 2
const PROJECT_ENTRY := "project.json"
const META_ENTRY := "meta.json"
const THUMB_ENTRY := "assets/thumbnail.png"
const PROJECT_EXT := ".ezp"
const APP_VERSION := "1.0"
const THUMB_W := 96
const THUMB_H := 54
## Simulated card size used for the free-space indicator (there is no
## portable disk-free API in Godot). Override with EZCODE_PROJECT_QUOTA.
const DEFAULT_SD_CAPACITY := 512 * 1024 * 1024

## Human readable reason for the last failed operation.
var last_error := ""


# --------------------------------------------------------------------------
# ProjectIO contract
# --------------------------------------------------------------------------

func save(p: ProjectData, path: String) -> Error:
	last_error = ""
	if p == null:
		last_error = "Nothing to save."
		return ERR_INVALID_PARAMETER
	var target := _project_path(path)
	if target == "":
		last_error = "Refusing to save outside project storage: %s" % path
		return ERR_INVALID_PARAMETER

	var dir := target.get_base_dir()
	var mk := DirAccess.make_dir_recursive_absolute(dir)
	if mk != OK and not DirAccess.dir_exists_absolute(dir):
		last_error = "Could not create %s (%s)" % [dir, error_string(mk)]
		return mk

	var tmp := target + ".tmp"
	_remove(tmp)
	var project_bytes := JSON.stringify(p.to_dict()).to_utf8_buffer()
	var write_err := _write_archive(tmp, p, target, project_bytes)
	if write_err != OK:
		_remove(tmp)
		if last_error == "":
			last_error = "Could not write archive (%s)" % error_string(write_err)
		return write_err

	var verify_err := _verify_archive(tmp, p, project_bytes)
	if verify_err != OK:
		_remove(tmp)
		if last_error == "":
			last_error = "Saved archive did not verify (%s)" % error_string(verify_err)
		return verify_err

	# Keep the previous save as a backup before replacing the target.
	var backup := target + ".bak"
	if FileAccess.file_exists(target):
		_remove(backup)
		var cerr := DirAccess.copy_absolute(target, backup)
		if cerr != OK:
			print_verbose("ProjectStore: could not write backup %s (%s)" % [backup, error_string(cerr)])

	var rerr := DirAccess.rename_absolute(tmp, target)
	if rerr != OK:
		# Some platforms refuse to rename over an existing file.
		if FileAccess.file_exists(target):
			_remove(target)
			rerr = DirAccess.rename_absolute(tmp, target)
	if rerr != OK:
		_remove(tmp)
		if FileAccess.file_exists(backup) and not FileAccess.file_exists(target):
			DirAccess.copy_absolute(backup, target)
		last_error = "Could not replace %s (%s)" % [target.get_file(), error_string(rerr)]
		return rerr
	return OK


func load_project(path: String) -> ProjectData:
	last_error = ""
	var result := _read_archive(path)
	if not result.get("ok", false):
		return null
	return result["project"]


func list_projects() -> Array:
	var out: Array = []
	var root := ensure_projects_root()
	var da := DirAccess.open(root)
	if da == null:
		return out
	for file_name in da.get_files():
		if not String(file_name).to_lower().ends_with(PROJECT_EXT):
			continue
		out.append(project_info(root.path_join(file_name)))
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.get("modified", 0)) > int(b.get("modified", 0)))
	return out


# --------------------------------------------------------------------------
# Browser helpers (used by files_view and tests)
# --------------------------------------------------------------------------

## Metadata for one project file without loading the whole document.
## Returns {path, name, modified, size, counts, thumbnail, ok, broken}.
func project_info(path: String) -> Dictionary:
	var info := {
		"path": path,
		"name": path.get_file().get_basename().capitalize(),
		"modified": FileAccess.get_modified_time(path),
		"size": _file_size(path),
		"counts": {},
		"thumbnail": null,
		"ok": false,
		"broken": true,
	}
	var peek := _peek(path)
	var meta: Dictionary = peek.get("meta", {})
	if meta.is_empty():
		# Legacy archive with no meta.json: fall back to the document itself.
		var legacy := _read_archive(path)
		if not legacy.get("ok", false):
			return info
		var doc: ProjectData = legacy["project"]
		info["ok"] = true
		info["broken"] = false
		info["name"] = doc.project_name
		info["counts"] = _counts(doc)
		info["summary"] = doc.summary()
		return info
	info["ok"] = true
	info["broken"] = false
	info["name"] = String(meta.get("name", info["name"]))
	info["modified"] = int(meta.get("modified", info["modified"]))
	info["modified_iso"] = String(meta.get("modified_iso", ""))
	info["counts"] = meta.get("counts", {})
	info["summary"] = String(meta.get("summary", ""))
	info["format_version"] = int(meta.get("format_version", 1))
	info["thumbnail"] = peek.get("thumbnail")
	return info


## Deletes a project and its backup. Refuses paths outside the SD root.
func delete_project(path: String) -> Error:
	last_error = ""
	if not is_inside_sd(path):
		last_error = "Refusing to delete outside project storage."
		return ERR_INVALID_PARAMETER
	if not FileAccess.file_exists(path):
		last_error = "Project not found."
		return ERR_FILE_NOT_FOUND
	_remove(path)
	_remove(path + ".bak")
	_remove(path + ".tmp")
	return OK


## Renames a project (file and in-project name). Returns the new path or "".
func rename_project(path: String, new_name: String) -> String:
	last_error = ""
	if not FileAccess.file_exists(path):
		last_error = "Project not found."
		return ""
	var p := load_project(path)
	if p == null:
		return ""
	var clean := sanitize_file_name(new_name)
	if clean == "":
		last_error = "That name has no usable characters."
		return ""
	var target := ensure_projects_root().path_join(clean + PROJECT_EXT)
	p.project_name = new_name.strip_edges()
	if p.project_name == "":
		p.project_name = clean.capitalize()
	if target == path:
		return path if save(p, path) == OK else ""
	if FileAccess.file_exists(target):
		last_error = "A project called \"%s\" already exists." % clean
		return ""
	if save(p, target) != OK:
		return ""
	_remove(path)
	if FileAccess.file_exists(path + ".bak"):
		_remove(target + ".bak")
		DirAccess.rename_absolute(path + ".bak", target + ".bak")
	return target


## Copies a project under a new name. Returns the new path or "".
func duplicate_project(path: String, display_name := "") -> String:
	last_error = ""
	var p := load_project(path)
	if p == null:
		return ""
	var base := display_name.strip_edges()
	if base == "":
		base = p.project_name + " Copy"
	p.project_name = base
	var target := unique_path(base)
	if save(p, target) != OK:
		return ""
	return target


## A free `<name>.ezp` path on project storage, never overwriting.
func unique_path(display_name: String) -> String:
	var root := ensure_projects_root()
	var base := sanitize_file_name(display_name)
	if base == "":
		base = "untitled"
	var candidate := root.path_join(base + PROJECT_EXT)
	var n := 2
	while FileAccess.file_exists(candidate):
		candidate = root.path_join("%s_%d%s" % [base, n, PROJECT_EXT])
		n += 1
	return candidate


## True when `path` (after resolving . and ..) lives on the simulated card.
func is_inside_sd(path: String) -> bool:
	var root := projects_root().simplify_path().trim_suffix("/")
	var p := path.simplify_path()
	return p == root or p.begins_with(root + "/")


static func sanitize_file_name(display_name: String) -> String:
	var base := display_name.strip_edges().to_snake_case()
	while base.contains("__"):
		base = base.replace("__", "_")
	base = base.trim_prefix("_").trim_suffix("_")
	if base.length() > 48:
		base = base.substr(0, 48).trim_suffix("_")
	return base


func sd_capacity() -> int:
	var env := OS.get_environment("EZCODE_PROJECT_QUOTA")
	if env.is_valid_int() and int(env) > 0:
		return int(env)
	return DEFAULT_SD_CAPACITY


func used_space() -> int:
	return _dir_size(projects_root())


func free_space() -> int:
	return maxi(0, sd_capacity() - used_space())


# --------------------------------------------------------------------------
# Archive writing
# --------------------------------------------------------------------------

func _write_archive(tmp: String, p: ProjectData, target: String, project_bytes: PackedByteArray) -> Error:
	var zip := ZIPPacker.new()
	var err := zip.open(tmp)
	if err != OK:
		return err
	# Fast deflate: a 1 MB project should save in a few hundred ms.
	zip.set_compression_level(ZIPPacker.COMPRESSION_FAST)
	err = _zip_add(zip, PROJECT_ENTRY, project_bytes)
	if err == OK:
		var meta := _build_meta(p, target)
		err = _zip_add(zip, META_ENTRY, JSON.stringify(meta, "\t").to_utf8_buffer())
	if err == OK:
		var thumb := _make_thumbnail(p)
		if not thumb.is_empty():
			err = _zip_add(zip, THUMB_ENTRY, thumb)
	var close_err := zip.close()
	return err if err != OK else close_err


func _zip_add(zip: ZIPPacker, entry: String, bytes: PackedByteArray) -> Error:
	var err := zip.start_file(entry)
	if err != OK:
		return err
	err = zip.write_file(bytes)
	var close_err := zip.close_file()
	return err if err != OK else close_err


func _build_meta(p: ProjectData, target: String) -> Dictionary:
	var now := int(Time.get_unix_time_from_system())
	var created := now
	var previous: Variant = _peek(target).get("meta", {})
	if previous is Dictionary and not (previous as Dictionary).is_empty():
		created = int((previous as Dictionary).get("created", now))
	return {
		"format_version": STORE_FORMAT_VERSION,
		"name": p.project_name,
		"app_version": APP_VERSION,
		"engine": "Godot %s" % Engine.get_version_info().get("string", ""),
		"created": created,
		"modified": now,
		"modified_iso": Time.get_datetime_string_from_unix_time(now, true),
		"entry_script": p.entry_script,
		"counts": _counts(p),
		"summary": p.summary(),
		"thumbnail": THUMB_ENTRY,
	}


func _counts(p: ProjectData) -> Dictionary:
	return {
		"scripts": p.scripts.size(),
		"sprites": p.sprites.size(),
		"sounds": p.sounds.size(),
		"graphs": p.graphs.size(),
	}


## Reads the fresh archive back and checks it byte-for-byte against what we
## meant to save (no second JSON parse / project rebuild on the save path).
func _verify_archive(tmp: String, p: ProjectData, expected: PackedByteArray) -> Error:
	var zip := ZIPReader.new()
	var err := zip.open(tmp)
	if err != OK:
		last_error = "Verification failed: the new archive cannot be reopened."
		return ERR_FILE_CORRUPT
	if not zip.file_exists(PROJECT_ENTRY):
		zip.close()
		last_error = "Verification failed: project.json is missing."
		return ERR_FILE_CORRUPT
	var got := zip.read_file(PROJECT_ENTRY)
	var meta: Dictionary = {}
	if zip.file_exists(META_ENTRY):
		var parsed: Variant = _parse_json(zip.read_file(META_ENTRY).get_string_from_utf8())
		if parsed is Dictionary:
			meta = parsed
	zip.close()
	if got != expected:
		last_error = "Verification failed: project.json changed on disk."
		return ERR_FILE_CORRUPT
	if String(meta.get("name", "")) != p.project_name:
		last_error = "Verification failed: project name changed on disk."
		return ERR_FILE_CORRUPT
	return OK


# --------------------------------------------------------------------------
# Archive reading
# --------------------------------------------------------------------------

func _read_archive(path: String) -> Dictionary:
	if path == "" or not FileAccess.file_exists(path):
		last_error = "Project file not found: %s" % path
		return {"ok": false}
	var zip := ZIPReader.new()
	var err := zip.open(path)
	if err != OK:
		last_error = "Not a readable .ezp archive (%s)" % error_string(err)
		return {"ok": false}
	var files := zip.get_files()
	for entry in files:
		if not is_safe_entry(entry):
			zip.close()
			last_error = "Refusing archive with an unsafe entry: %s" % entry
			return {"ok": false}
	var meta := {}
	if zip.file_exists(META_ENTRY):
		var parsed: Variant = _parse_json(zip.read_file(META_ENTRY).get_string_from_utf8())
		if parsed is Dictionary:
			meta = _migrate_meta(parsed)
		else:
			zip.close()
			last_error = "meta.json is corrupt."
			return {"ok": false}
	if not zip.file_exists(PROJECT_ENTRY):
		zip.close()
		last_error = "Archive has no project.json."
		return {"ok": false}
	var project_bytes := zip.read_file(PROJECT_ENTRY)
	zip.close()
	if project_bytes.is_empty():
		last_error = "project.json is empty or unreadable."
		return {"ok": false}
	var doc: Variant = _parse_json(project_bytes.get_string_from_utf8())
	if not doc is Dictionary:
		last_error = "project.json is not valid JSON."
		return {"ok": false}
	var shape_error := _validate_document(doc)
	if shape_error != "":
		last_error = "project.json is malformed: %s" % shape_error
		return {"ok": false}
	var migrated := _migrate_project_dict(doc, meta)
	var project := ProjectData.new()
	var ferr := project.from_dict(migrated)
	if ferr != OK:
		last_error = "Project data rejected (%s)." % error_string(ferr)
		return {"ok": false}
	return {"ok": true, "project": project, "meta": meta}


## Opens an archive just far enough to read meta + thumbnail (for the list).
func _peek(path: String) -> Dictionary:
	var out := {"meta": {}, "thumbnail": null}
	if path == "" or not FileAccess.file_exists(path):
		return out
	var zip := ZIPReader.new()
	if zip.open(path) != OK:
		return out
	if zip.file_exists(META_ENTRY):
		var parsed: Variant = _parse_json(zip.read_file(META_ENTRY).get_string_from_utf8())
		if parsed is Dictionary:
			out["meta"] = _migrate_meta(parsed)
	if zip.file_exists(THUMB_ENTRY):
		var img := Image.new()
		if img.load_png_from_buffer(zip.read_file(THUMB_ENTRY)) == OK:
			out["thumbnail"] = img
	zip.close()
	return out


## A zip entry we are willing to look at: relative, no `..`, no drive/absolute.
static func is_safe_entry(entry: String) -> bool:
	var name := entry.replace("\\", "/")
	if name == "" or name.begins_with("/") or name.contains(":"):
		return false
	for part in name.split("/", false):
		if part == ".." or part == ".":
			return false
	return true


## JSON.parse_string prints an engine error on bad input; this stays quiet.
static func _parse_json(text: String) -> Variant:
	var json := JSON.new()
	if json.parse(text) != OK:
		return null
	return json.data


## Checks the top-level shapes ProjectData.from_dict assigns to typed fields,
## so a hand-mangled project.json fails with a message instead of a crash.
static func _validate_document(doc: Dictionary) -> String:
	for key in ["scripts", "sprites", "sounds", "graphs", "settings"]:
		if doc.has(key) and not doc[key] is Dictionary:
			return "'%s' is not an object." % key
	for key in ["project_name", "entry_script"]:
		if doc.has(key) and not doc[key] is String:
			return "'%s' is not text." % key
	return ""


# --------------------------------------------------------------------------
# Format migration hooks
# --------------------------------------------------------------------------

## meta.json migration. v1 had only {name, version, modified}; v2 adds the
## browser fields. Newer files are read forward-compatibly.
func _migrate_meta(raw: Dictionary) -> Dictionary:
	var meta := raw.duplicate(true)
	var version := int(meta.get("format_version", 1))
	if version < 2:
		meta["format_version"] = 2
		if not meta.has("name"):
			meta["name"] = "Untitled"
		if not meta.has("modified"):
			meta["modified"] = 0
		if not meta.has("counts"):
			meta["counts"] = {}
		if not meta.has("app_version"):
			meta["app_version"] = String(meta.get("version", APP_VERSION))
		meta["migrated_from"] = version
	return meta


## project.json migration. A missing stamp means a pre-versioned document.
## JSON turns every number into a float, so the schema's integer fields are
## restored here as well (graph ids, sound steps, frame durations, ...).
func _migrate_project_dict(raw: Dictionary, meta: Dictionary) -> Dictionary:
	var doc := raw.duplicate(true)
	var version := int(doc.get("format_version", 0))
	if version <= 0:
		doc["format_version"] = 1
		doc["migrated_from"] = 0
	if not doc.has("project_name") and meta.has("name"):
		doc["project_name"] = meta["name"]
	_restore_integer_fields(doc)
	return doc


func _restore_integer_fields(doc: Dictionary) -> void:
	var sprites: Dictionary = doc.get("sprites", {}) if doc.get("sprites") is Dictionary else {}
	for id in sprites:
		var s: Variant = sprites[id]
		if not s is Dictionary:
			continue
		s["w"] = int(s.get("w", 0))
		s["h"] = int(s.get("h", 0))
		if s.get("frames") is Array:
			for frame in s["frames"]:
				if frame is Dictionary:
					frame["duration_ms"] = int(frame.get("duration_ms", 100))
	var sounds: Dictionary = doc.get("sounds", {}) if doc.get("sounds") is Dictionary else {}
	for id in sounds:
		var snd: Variant = sounds[id]
		if not snd is Dictionary:
			continue
		snd["bpm"] = int(snd.get("bpm", 120))
		snd["steps"] = int(snd.get("steps", 16))
		if not snd.get("channels") is Array:
			continue
		for channel in snd["channels"]:
			if not channel is Dictionary or not channel.get("notes") is Array:
				continue
			for note in channel["notes"]:
				if note is Dictionary:
					note["step"] = int(note.get("step", 0))
					note["note"] = int(note.get("note", 0))
					note["len"] = int(note.get("len", 1))
	var graphs: Dictionary = doc.get("graphs", {}) if doc.get("graphs") is Dictionary else {}
	for id in graphs:
		var g: Variant = graphs[id]
		if not g is Dictionary:
			continue
		if g.get("nodes") is Array:
			for node in g["nodes"]:
				if node is Dictionary:
					node["id"] = int(node.get("id", 0))
		if not g.get("connections") is Array:
			continue
		for c in g["connections"]:
			if c is Dictionary:
				c["from"] = int(c.get("from", 0))
				c["from_port"] = int(c.get("from_port", 0))
				c["to"] = int(c.get("to", 0))
				c["to_port"] = int(c.get("to_port", 0))
	if doc.get("settings") is Dictionary:
		doc["settings"]["autosave_seconds"] = int(doc["settings"].get("autosave_seconds", 60))


# --------------------------------------------------------------------------
# Thumbnail (cartridge label)
# --------------------------------------------------------------------------

func _make_thumbnail(p: ProjectData) -> PackedByteArray:
	var img := Image.create_empty(THUMB_W, THUMB_H, false, Image.FORMAT_RGBA8)
	img.fill(Color("#0a0d16"))
	_draw_rect(img, Rect2i(1, 1, THUMB_W - 2, THUMB_H - 2), Color("#121826"))
	_draw_rect(img, Rect2i(0, 0, THUMB_W, 1), Color("#20e3b2"))
	_draw_rect(img, Rect2i(0, THUMB_H - 1, THUMB_W, 1), Color("#20e3b2"))
	_draw_rect(img, Rect2i(0, 0, 1, THUMB_H), Color("#20e3b2"))
	_draw_rect(img, Rect2i(THUMB_W - 1, 0, 1, THUMB_H), Color("#20e3b2"))

	var preview := Rect2i(6, 6, 52, 42)
	_draw_rect(img, preview, Color("#06080f"))
	var palette := PackedColorArray(ProjectData.DEFAULT_PALETTE)
	if p.sprites.is_empty():
		_draw_palette_preview(img, palette, preview)
	else:
		var first: Variant = p.sprites[p.sprites.keys()[0]]
		if first is Dictionary:
			if first.get("palette") is PackedColorArray:
				palette = first["palette"]
			_draw_sprite_preview(img, first, preview)

	for i in mini(palette.size(), 16):
		var c: Color = palette[i]
		if c.a <= 0.0:
			c = Color("#26314b")
		_draw_rect(img, Rect2i(64 + (i & 3) * 8, 7 + (i >> 2) * 6, 6, 5), c)

	var lines := clampi(p.scripts.size() * 2, 1, 4)
	for i in lines:
		var width := 14 + int(absf(sin(float(i) * 3.7)) * 14.0)
		var color := Color("#5ed4ff") if i == 0 else Color("#26314b")
		_draw_rect(img, Rect2i(64, 34 + i * 4, width, 2), color)
	return img.save_png_to_buffer()


func _draw_sprite_preview(img: Image, sprite: Dictionary, area: Rect2i) -> void:
	var frames: Array = sprite.get("frames", [])
	if frames.is_empty():
		return
	var frame: Dictionary = frames[0]
	var bytes: PackedByteArray = frame.get("pixels", PackedByteArray())
	var w := int(sprite.get("w", 0))
	var h := int(sprite.get("h", 0))
	var palette: PackedColorArray = sprite.get("palette", PackedColorArray(ProjectData.DEFAULT_PALETTE))
	if w <= 0 or h <= 0 or bytes.size() < w * h:
		return
	if w <= area.size.x and h <= area.size.y:
		# Small sprite: crisp integer upscale.
		var scale := maxi(1, mini(int(area.size.x / float(w)), int(area.size.y / float(h))))
		var ox := area.position.x + (area.size.x - w * scale) / 2
		var oy := area.position.y + (area.size.y - h * scale) / 2
		for y in h:
			for x in w:
				var c := _pixel_color(bytes, palette, x, y, w)
				if c.a > 0.0:
					_draw_rect(img, Rect2i(ox + x * scale, oy + y * scale, scale, scale), c)
	else:
		# Big sprite: sample down into the label area (never loop the source).
		var ratio := minf(area.size.x / float(w), area.size.y / float(h))
		var dw := maxi(1, int(w * ratio))
		var dh := maxi(1, int(h * ratio))
		var ox := area.position.x + int((area.size.x - dw) / 2.0)
		var oy := area.position.y + int((area.size.y - dh) / 2.0)
		for dy in dh:
			for dx in dw:
				var sx := int(float(dx) * w / dw)
				var sy := int(float(dy) * h / dh)
				var c := _pixel_color(bytes, palette, sx, sy, w)
				if c.a > 0.0:
					img.set_pixel(ox + dx, oy + dy, c)


func _pixel_color(bytes: PackedByteArray, palette: PackedColorArray, x: int, y: int, w: int) -> Color:
	var index := bytes[y * w + x]
	if index <= 0 or index >= palette.size():
		return Color(0, 0, 0, 0)
	return palette[index]


func _draw_palette_preview(img: Image, palette: PackedColorArray, area: Rect2i) -> void:
	for i in mini(palette.size(), 16):
		var c: Color = palette[i]
		if c.a <= 0.0:
			c = Color("#26314b")
		_draw_rect(img, Rect2i(area.position.x + 4 + (i & 3) * 12, area.position.y + 3 + (i >> 2) * 10, 9, 8), c)


func _draw_rect(img: Image, rect: Rect2i, color: Color) -> void:
	var clipped := rect.intersection(Rect2i(0, 0, img.get_width(), img.get_height()))
	for y in range(clipped.position.y, clipped.end.y):
		for x in range(clipped.position.x, clipped.end.x):
			img.set_pixel(x, y, color)


# --------------------------------------------------------------------------
# Small filesystem helpers
# --------------------------------------------------------------------------

## Normalizes a save path: adds `.ezp`, refuses directories and anything
## that resolves outside the SD root (path traversal).
func _project_path(path: String) -> String:
	var p := path.strip_edges().simplify_path()
	if p == "" or p.ends_with("/"):
		return ""
	if not p.get_file().contains("."):
		p += PROJECT_EXT
	if not is_inside_sd(p):
		return ""
	return p


func _remove(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)


func _file_size(path: String) -> int:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return 0
	return f.get_length()


func _dir_size(path: String) -> int:
	var total := 0
	var da := DirAccess.open(path)
	if da == null:
		return total
	for file_name in da.get_files():
		total += _file_size(path.path_join(file_name))
	for sub in da.get_directories():
		total += _dir_size(path.path_join(sub))
	return total
