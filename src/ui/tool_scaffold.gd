extends Control
## Shell-owned tool workspace, shown when a tool has no mounted scene yet.
##
## It is a real project browser rather than an empty card: a column-headed list
## of the project's scripts / graphs / sprites / sounds (or a project summary),
## a focus-driven inspector pane and contextual controller hints. The moment a
## tool ships res://src/<tool>/<tool>_view.tscn the shell mounts that instead.

signal hints_changed(pairs: Array)
signal context_changed(text: String)
signal entry_activated(entry: Dictionary)

const UiKit := preload("res://src/ui/ui_kit.gd")

const TITLES := {
	&"code": "Scripts",
	&"graph": "Logic Graphs",
	&"sprite": "Sprite Bank",
	&"sound": "Sound Bank",
	&"files": "Project",
}
const COLUMNS := {
	&"code": ["FILE", "LINES", "TYPE"],
	&"graph": ["GRAPH", "NODES", "LINKS"],
	&"sprite": ["SPRITE", "SIZE", "FRAMES"],
	&"sound": ["SOUND", "BPM", "CH"],
	&"files": ["ITEM", "VALUE", ""],
}

var tool_id: StringName = &"code"
var project: ProjectData

var _entries: Array = []
var _rows: Array[Button] = []
var _list: VBoxContainer
var _detail: VBoxContainer
var _detail_title: Label
var _detail_type: Label
var _count_label: Label
var _selected := 0


func setup(id: StringName, data: ProjectData) -> void:
	tool_id = id
	project = data
	_build()
	_entries = _collect_entries()
	_populate()
	var context := _context_text()
	if context != "":
		context_changed.emit(context)
	hints_changed.emit(_row_hints())


## Re-select an entry programmatically (also used by tests).
func select_entry(index: int) -> void:
	if index < 0 or index >= _entries.size():
		return
	_selected = index
	_show_detail(index)
	hints_changed.emit(_row_hints())


# --------------------------------------------------------------------------
# Construction
# --------------------------------------------------------------------------

func _build() -> void:
	var root := HBoxContainer.new()
	root.name = "ScaffoldRoot"
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 16)
	add_child(root)

	# Main list panel ----------------------------------------------------------
	var main := UiKit.panel_card()
	main.name = "ToolPanel"
	main.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(main)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	main.add_child(col)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	col.add_child(head)
	head.add_child(UiKit.tool_icon(tool_id, _accent(), 20))
	var title := Label.new()
	title.name = "PanelTitle"
	title.theme_type_variation = "H2"
	title.text = String(TITLES.get(tool_id, "Workspace"))
	head.add_child(title)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(spacer)
	var chip := UiKit.chip("0", _accent())
	_count_label = chip.find_child("ChipLabel", true, false) as Label
	head.add_child(chip)

	col.add_child(HSeparator.new())

	var col_head := HBoxContainer.new()
	col_head.name = "ColumnHeader"
	col_head.add_theme_constant_override("separation", 10)
	col.add_child(col_head)
	var column_names: Array = COLUMNS.get(tool_id, ["NAME", "VALUE", ""])
	for i in 3:
		var label := Label.new()
		label.theme_type_variation = "SectionLabel"
		label.text = String(column_names[i])
		if i == 0:
			label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			label.custom_minimum_size = Vector2(140, 0)
		else:
			label.custom_minimum_size = Vector2(_column_width(i), 0)
			label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		col_head.add_child(label)

	var scroll := ScrollContainer.new()
	scroll.name = "EntryScroll"
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	col.add_child(scroll)

	_list = VBoxContainer.new()
	_list.name = "EntryList"
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 4)
	scroll.add_child(_list)

	# Inspector -----------------------------------------------------------------
	var inspector := PanelContainer.new()
	inspector.name = "Inspector"
	inspector.theme_type_variation = "Raised"
	inspector.custom_minimum_size = Vector2(380, 0)
	root.add_child(inspector)

	var detail_col := VBoxContainer.new()
	detail_col.add_theme_constant_override("separation", 10)
	inspector.add_child(detail_col)

	var detail_head := HBoxContainer.new()
	detail_head.add_theme_constant_override("separation", 8)
	detail_col.add_child(detail_head)
	detail_head.add_child(UiKit.accent_dot(_accent(), 6))
	var detail_tag := Label.new()
	detail_tag.text = "INSPECTOR"
	detail_tag.theme_type_variation = "SectionLabel"
	detail_head.add_child(detail_tag)

	_detail_title = Label.new()
	_detail_title.name = "DetailTitle"
	_detail_title.theme_type_variation = "H2"
	_detail_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	detail_col.add_child(_detail_title)

	_detail_type = Label.new()
	_detail_type.name = "DetailType"
	_detail_type.theme_type_variation = "Dim"
	detail_col.add_child(_detail_type)

	detail_col.add_child(HSeparator.new())

	var detail_scroll := ScrollContainer.new()
	detail_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	detail_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	detail_col.add_child(detail_scroll)

	_detail = VBoxContainer.new()
	_detail.name = "DetailBody"
	_detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_detail.add_theme_constant_override("separation", 8)
	detail_scroll.add_child(_detail)

	detail_col.add_child(UiKit.key_hint_bar([["A", "Inspect"], ["B", "Back"]]))


func _column_width(index: int) -> int:
	return 96 if index == 1 else 116


func _accent() -> Color:
	match tool_id:
		&"code":
			return ThemeFactory.MINT
		&"graph":
			return ThemeFactory.VIOLET
		&"sprite":
			return ThemeFactory.PINK
		&"sound":
			return ThemeFactory.AMBER
		&"files":
			return ThemeFactory.CYAN
	return ThemeFactory.MINT


# --------------------------------------------------------------------------
# Data collection
# --------------------------------------------------------------------------

func _collect_entries() -> Array:
	if project == null:
		return []
	match tool_id:
		&"code":
			return _script_entries()
		&"graph":
			return _graph_entries()
		&"sprite":
			return _sprite_entries()
		&"sound":
			return _sound_entries()
		&"files":
			return _project_entries()
	return []


func _script_entries() -> Array:
	var out: Array = []
	for raw_name in project.script_names():
		var file := String(raw_name)
		var source := String(project.scripts[raw_name])
		var lines := _line_count(source)
		var is_entry := file == project.entry_script
		out.append({
			"name": file,
			"col2": "%d L" % lines,
			"col3": "ENTRY" if is_entry else ("LUA" if file.ends_with(".lua") else "TEXT"),
			"type": "Lua script" if file.ends_with(".lua") else "Text file",
			"meta": [
				["Lines", str(lines)],
				["Characters", str(source.length())],
				["Entry point", "Yes" if is_entry else "No"],
			],
			"preview": _first_lines(source, 9),
		})
	return out


func _graph_entries() -> Array:
	var out: Array = []
	for raw_id in project.graph_ids():
		var graph: Dictionary = project.graphs[raw_id]
		var nodes: Array = graph.get("nodes", [])
		var links: Array = graph.get("connections", [])
		var preview: Array[String] = []
		for i in mini(nodes.size(), 6):
			var node: Dictionary = nodes[i]
			preview.append("%s  #%s" % [String(node.get("type", "node")), str(node.get("id", i + 1))])
		out.append({
			"name": String(raw_id),
			"col2": str(nodes.size()),
			"col3": str(links.size()),
			"type": "Logic graph",
			"meta": [
				["Nodes", str(nodes.size())],
				["Connections", str(links.size())],
			],
			"preview": "\n".join(PackedStringArray(preview)),
		})
	return out


func _sprite_entries() -> Array:
	var out: Array = []
	for raw_id in project.sprite_ids():
		var sprite: Dictionary = project.sprites[raw_id]
		var w := int(sprite.get("w", 8))
		var h := int(sprite.get("h", 8))
		var frames: Array = sprite.get("frames", [])
		var frame: Dictionary = frames[0] if not frames.is_empty() else {}
		out.append({
			"name": String(raw_id),
			"col2": "%dx%d" % [w, h],
			"col3": "%d F" % frames.size(),
			"type": "Sprite",
			"meta": [
				["Size", "%d x %d" % [w, h]],
				["Frames", str(frames.size())],
				["Frame time", "%d ms" % int(frame.get("duration_ms", 0))],
			],
			"w": w,
			"h": h,
			"pixels": frame.get("pixels", PackedByteArray()),
			"palette": sprite.get("palette", PackedColorArray()),
		})
	return out


func _sound_entries() -> Array:
	var out: Array = []
	for raw_id in project.sound_ids():
		var sound: Dictionary = project.sounds[raw_id]
		var channels: Array = sound.get("channels", [])
		var notes := 0
		for channel in channels:
			notes += (channel.get("notes", []) as Array).size()
		out.append({
			"name": String(raw_id),
			"col2": str(int(sound.get("bpm", 120))),
			"col3": str(channels.size()),
			"type": "Sound effect",
			"meta": [
				["BPM", str(int(sound.get("bpm", 120)))],
				["Steps", str(int(sound.get("steps", 16)))],
				["Channels", str(channels.size())],
				["Notes", str(notes)],
			],
			"sound": sound,
		})
	return out


func _project_entries() -> Array:
	var out: Array = [
		{
			"name": "Project name", "col2": project.project_name, "col3": "",
			"type": "Project", "meta": [["Name", project.project_name]],
		},
		{
			"name": "Entry script", "col2": project.entry_script, "col3": "",
			"type": "Project", "meta": [["Path", "res://" + project.entry_script]],
		},
		{
			"name": "Scripts", "col2": str(project.scripts.size()), "col3": "FILES",
			"type": "Content", "meta": [["Count", str(project.scripts.size())]],
		},
		{
			"name": "Sprites", "col2": str(project.sprites.size()), "col3": "IMAGES",
			"type": "Content", "meta": [["Count", str(project.sprites.size())]],
		},
		{
			"name": "Sounds", "col2": str(project.sounds.size()), "col3": "SFX",
			"type": "Content", "meta": [["Count", str(project.sounds.size())]],
		},
		{
			"name": "Graphs", "col2": str(project.graphs.size()), "col3": "LOGIC",
			"type": "Content", "meta": [["Count", str(project.graphs.size())]],
		},
		{
			"name": "Format version", "col2": "v%d" % project.format_version, "col3": "",
			"type": "Project", "meta": [["Version", str(project.format_version)]],
		},
	]
	return out


func _context_text() -> String:
	if project == null:
		return "NO PROJECT"
	var count := _entries.size()
	match tool_id:
		&"code":
			return "%d SCRIPTS · ENTRY %s" % [count, project.entry_script.to_upper()]
		&"graph":
			return "%d GRAPHS" % count
		&"sprite":
			return "%d SPRITES" % count
		&"sound":
			return "%d SOUNDS" % count
		&"files":
			return "PROJECT SUMMARY"
	return "%d ITEMS" % count


# --------------------------------------------------------------------------
# List + inspector
# --------------------------------------------------------------------------

func _populate() -> void:
	for child in _list.get_children():
		_list.remove_child(child)
		child.queue_free()
	_rows.clear()

	for i in _entries.size():
		var row := _make_row(i)
		_list.add_child(row)
		_rows.append(row)

	_count_label.text = "%d %s" % [_entries.size(), "ITEM" if _entries.size() == 1 else "ITEMS"]

	if _entries.is_empty():
		_detail_title.text = "Nothing yet"
		_detail_type.text = "Create something in this tool to see it here."
		return
	_show_detail(0)


func _make_row(index: int) -> Button:
	var entry: Dictionary = _entries[index]
	var button := Button.new()
	button.name = "Row_%s" % String(entry.name).validate_node_name()
	button.theme_type_variation = "ListItem"
	button.custom_minimum_size = Vector2(0, 72)
	button.focus_mode = Control.FOCUS_ALL
	button.tooltip_text = String(entry.get("type", ""))
	button.focus_entered.connect(_on_row_focus.bind(index))
	button.pressed.connect(_on_row_pressed.bind(index))

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_right", 12)
	button.add_child(margin)

	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 10)
	margin.add_child(row)

	row.add_child(UiKit.tool_icon(tool_id, _accent(), 18))

	var name_label := Label.new()
	name_label.name = "Name"
	name_label.text = String(entry.name)
	name_label.add_theme_font_size_override("font_size", 25)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row.add_child(name_label)

	for key in ["col2", "col3"]:
		var value := Label.new()
		value.text = String(entry.get(key, ""))
		value.theme_type_variation = "Faint"
		value.add_theme_font_size_override("font_size", 22)
		value.custom_minimum_size = Vector2(_column_width(1 if key == "col2" else 2), 0)
		value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		value.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		value.mouse_filter = Control.MOUSE_FILTER_IGNORE
		value.clip_text = true
		row.add_child(value)
	return button


func _on_row_focus(index: int) -> void:
	select_entry(index)


func _on_row_pressed(index: int) -> void:
	select_entry(index)
	entry_activated.emit(_entries[index])


func _row_hints() -> Array:
	return [
		["A", "Inspect"],
		["B", "Back"],
		["L/R", "Tool"],
		["Y", "Run"],
		["Start", "Menu"],
	]


func _show_detail(index: int) -> void:
	for child in _detail.get_children():
		_detail.remove_child(child)
		child.queue_free()
	if index < 0 or index >= _entries.size():
		return
	var entry: Dictionary = _entries[index]
	_detail_title.text = String(entry.get("name", ""))
	_detail_type.text = String(entry.get("type", ""))

	for raw in entry.get("meta", []):
		var pair: Array = raw
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		var key := Label.new()
		key.text = String(pair[0]).to_upper()
		key.theme_type_variation = "SectionLabel"
		key.custom_minimum_size = Vector2(132, 0)
		row.add_child(key)
		var value := Label.new()
		value.text = String(pair[1])
		value.theme_type_variation = "Dim"
		value.add_theme_font_size_override("font_size", 22)
		value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		value.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		row.add_child(value)
		_detail.add_child(row)

	if entry.has("pixels"):
		_detail.add_child(_sprite_preview(entry))
	if entry.has("sound"):
		_detail.add_child(_sound_preview(entry.get("sound")))

	var preview := String(entry.get("preview", ""))
	if preview != "":
		_detail.add_child(_preview_block(preview))


func _sprite_preview(entry: Dictionary) -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)

	var w := int(entry.w)
	var h := int(entry.h)
	var pixels: PackedByteArray = entry.pixels
	var palette: PackedColorArray = entry.palette

	var image := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
	for y in h:
		for x in w:
			var at := y * w + x
			var index := int(pixels[at]) if at < pixels.size() else 0
			var color := palette[index] if index >= 0 and index < palette.size() else Color.TRANSPARENT
			image.set_pixel(x, y, color)
	var texture := ImageTexture.create_from_image(image)

	var frame := PanelContainer.new()
	var frame_style := StyleBoxFlat.new()
	frame_style.bg_color = ThemeFactory.BG_DEEP
	frame_style.set_corner_radius_all(8)
	frame_style.border_color = ThemeFactory.LINE_SOFT
	frame_style.set_border_width_all(1)
	frame_style.content_margin_left = 10
	frame_style.content_margin_right = 10
	frame_style.content_margin_top = 10
	frame_style.content_margin_bottom = 10
	frame.add_theme_stylebox_override("panel", frame_style)
	box.add_child(frame)

	var texture_rect := TextureRect.new()
	texture_rect.texture = texture
	texture_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	texture_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	texture_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	texture_rect.custom_minimum_size = Vector2(96, 96)
	frame.add_child(texture_rect)

	var palette_row := HBoxContainer.new()
	palette_row.add_theme_constant_override("separation", 2)
	for i in mini(palette.size(), 16):
		var swatch := ColorRect.new()
		swatch.color = palette[i]
		swatch.custom_minimum_size = Vector2(18, 18)
		palette_row.add_child(swatch)
	box.add_child(palette_row)
	return box


func _sound_preview(sound: Dictionary) -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	var steps := int(sound.get("steps", 16))
	var channels: Array = sound.get("channels", [])
	for ci in channels.size():
		var channel: Dictionary = channels[ci]
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 4)
		var tag := Label.new()
		tag.text = "CH%d %s" % [ci + 1, String(channel.get("wave", "square")).to_upper()]
		tag.theme_type_variation = "SectionLabel"
		tag.custom_minimum_size = Vector2(120, 0)
		row.add_child(tag)
		var starts := {}
		for note in channel.get("notes", []):
			starts[int(note.get("step", 0))] = true
		for step in mini(steps, 16):
			var cell := ColorRect.new()
			cell.custom_minimum_size = Vector2(14, 14)
			cell.color = _accent() if starts.has(step) else ThemeFactory.PANEL_2
			row.add_child(cell)
		box.add_child(row)
	return box


func _preview_block(text: String) -> Control:
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = ThemeFactory.BG_DEEP
	style.set_corner_radius_all(8)
	style.border_color = ThemeFactory.LINE_SOFT
	style.set_border_width_all(1)
	style.content_margin_left = 10
	style.content_margin_right = 10
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	panel.add_theme_stylebox_override("panel", style)
	var label := Label.new()
	label.name = "Preview"
	label.text = text
	label.theme_type_variation = "MonoSmall"
	label.clip_text = true
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	panel.add_child(label)
	return panel


# --------------------------------------------------------------------------
# Helpers
# --------------------------------------------------------------------------

func _line_count(text: String) -> int:
	if text.is_empty():
		return 0
	var count := text.count("\n") + 1
	if text.ends_with("\n"):
		count -= 1
	return count


func _first_lines(text: String, limit: int) -> String:
	var lines := text.split("\n")
	var out: Array[String] = []
	for i in mini(lines.size(), limit):
		out.append(String(lines[i]))
	return "\n".join(PackedStringArray(out))
