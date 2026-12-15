extends Control
## Project browser for the SD card - the "files" tool.
##
## Lists every .ezp on the card, opens / creates / duplicates / renames /
## deletes projects, shows the current project's details and a big Save
## action, and keeps an eye on free space.
##
## Controller first: every action is a focusable control, the list follows
## focus, and B cancels whatever dialog is open.

const AUTOSAVE_SCRIPT := preload("res://src/io/autosave.gd")
const SD_CAPACITY_FALLBACK := 512 * 1024 * 1024
const ACCENT := Color("#5ed4ff")
const MONTHS: Array[String] = ["Jan", "Feb", "Mar", "Apr", "May", "Jun",
	"Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

var _store: ProjectIO
var _entries: Array = []
var _rows := {}
var _sel_path := ""

# Left column
var _list: VBoxContainer
var _list_scroll: ScrollContainer
var _count_label: Label
var _free_label: Label
var _root_label: Label
var _open_btn: Button
var _dup_btn: Button
var _rename_btn: Button
var _delete_btn: Button

# Right column
var _thumb_big: TextureRect
var _det_name: Label
var _det_path: Label
var _det_counts: GridContainer
var _det_state: Label
var _det_autosave: Label
var _save_btn: Button
var _restore_btn: Button
var _space_bar: ProgressBar
var _space_label: Label

# Modal
var _modal: Control
var _modal_title: Label
var _modal_body: Label
var _modal_input: LineEdit
var _modal_confirm: Button
var _modal_cancel: Button
var _modal_action := Callable()
var _modal_return_focus: Control

static var _autosave_spawned := false


func _ready() -> void:
	theme = App.theme
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_store = App.io
	_build()
	App.project_changed.connect(_refresh_all)
	App.project_saved.connect(_on_saved)
	App.project_loaded.connect(_on_saved)
	_ensure_autosave()
	_refresh_all()
	_focus_first.call_deferred()


func _ensure_autosave() -> void:
	if _autosave_spawned:
		return
	_autosave_spawned = true
	var root := get_tree().root
	if root.get_node_or_null("EZAutosave") != null:
		return
	var service: Node = AUTOSAVE_SCRIPT.new()
	service.name = "EZAutosave"
	root.add_child.call_deferred(service)


# --------------------------------------------------------------------------
# Layout
# --------------------------------------------------------------------------

func _build() -> void:
	var root := HBoxContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 18)
	add_child(root)
	root.add_child(_build_left())
	root.add_child(_build_right())
	_build_modal()


func _build_left() -> Control:
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 10)

	# Breadcrumb ------------------------------------------------------------
	var crumb := HBoxContainer.new()
	crumb.add_theme_constant_override("separation", 8)
	var sd := Label.new()
	sd.text = "◈ SD CARD"
	sd.add_theme_color_override("font_color", ACCENT)
	sd.add_theme_font_size_override("font_size", 13)
	crumb.add_child(sd)
	var sep := Label.new()
	sep.text = "›"
	sep.theme_type_variation = "Faint"
	crumb.add_child(sep)
	_root_label = Label.new()
	_root_label.text = "EZCODE"
	_root_label.theme_type_variation = "Mono"
	crumb.add_child(_root_label)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	crumb.add_child(spacer)
	_free_label = Label.new()
	_free_label.theme_type_variation = "Faint"
	crumb.add_child(_free_label)
	col.add_child(crumb)

	# Toolbar ----------------------------------------------------------------
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 8)
	_count_label = Label.new()
	_count_label.theme_type_variation = "Badge"
	bar.add_child(_count_label)
	var bar_spacer := Control.new()
	bar_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(bar_spacer)
	var new_btn := Button.new()
	new_btn.text = "+ New"
	new_btn.theme_type_variation = "GhostButton"
	new_btn.pressed.connect(_new_project)
	bar.add_child(new_btn)
	var save_btn := Button.new()
	save_btn.text = "Save now"
	save_btn.theme_type_variation = "PrimaryButton"
	save_btn.pressed.connect(_save_now)
	bar.add_child(save_btn)
	col.add_child(bar)

	# Project list -------------------------------------------------------------
	var card := PanelContainer.new()
	card.theme_type_variation = "Raised"
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(card)
	_list_scroll = ScrollContainer.new()
	_list_scroll.follow_focus = true
	_list_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_list_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_child(_list_scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 6)
	_list_scroll.add_child(_list)

	# Selection actions ----------------------------------------------------------
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 8)
	_open_btn = _action_button("Open", "PrimaryButton", _open_selected)
	_dup_btn = _action_button("Duplicate", "GhostButton", _duplicate_selected)
	_rename_btn = _action_button("Rename", "GhostButton", _rename_selected)
	_delete_btn = _action_button("Delete", "GhostButton", _delete_selected)
	_delete_btn.add_theme_color_override("font_color", ThemeFactory.RED)
	actions.add_child(_open_btn)
	actions.add_child(_dup_btn)
	actions.add_child(_rename_btn)
	actions.add_child(_delete_btn)
	col.add_child(actions)

	var hint := Label.new()
	hint.text = "A Open  ·  B Back  ·  D-pad Navigate  ·  Ctrl+S Save"
	hint.theme_type_variation = "Faint"
	col.add_child(hint)
	return col


func _action_button(text: String, variation: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.theme_type_variation = variation
	b.disabled = true
	b.pressed.connect(action)
	return b


func _build_right() -> Control:
	var col := VBoxContainer.new()
	col.custom_minimum_size = Vector2(332, 0)
	col.add_theme_constant_override("separation", 12)

	# Details scroll so the column can never push the view past 720p.
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(scroll)
	var stack := VBoxContainer.new()
	stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stack.add_theme_constant_override("separation", 12)
	scroll.add_child(stack)

	# Current project card ---------------------------------------------------
	var card := PanelContainer.new()
	card.theme_type_variation = "Card"
	stack.add_child(card)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	card.add_child(v)

	var tag := Label.new()
	tag.text = "CURRENT PROJECT"
	tag.theme_type_variation = "Badge"
	tag.add_theme_color_override("font_color", ThemeFactory.MINT)
	v.add_child(tag)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	_thumb_big = TextureRect.new()
	_thumb_big.custom_minimum_size = Vector2(84, 48)
	_thumb_big.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_thumb_big.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	head.add_child(_thumb_big)
	var hv := VBoxContainer.new()
	hv.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hv.add_theme_constant_override("separation", 0)
	_det_name = Label.new()
	_det_name.theme_type_variation = "H2"
	_det_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_det_name.custom_minimum_size = Vector2(170, 0)
	hv.add_child(_det_name)
	_det_path = Label.new()
	_det_path.theme_type_variation = "MonoSmall"
	_det_path.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_det_path.custom_minimum_size = Vector2(170, 0)
	hv.add_child(_det_path)
	head.add_child(hv)
	v.add_child(head)

	v.add_child(HSeparator.new())

	_det_counts = GridContainer.new()
	_det_counts.columns = 2
	_det_counts.add_theme_constant_override("h_separation", 12)
	_det_counts.add_theme_constant_override("v_separation", 3)
	v.add_child(_det_counts)

	_det_state = Label.new()
	_det_state.theme_type_variation = "Faint"
	v.add_child(_det_state)
	_det_autosave = Label.new()
	_det_autosave.theme_type_variation = "Faint"
	v.add_child(_det_autosave)
	_restore_btn = Button.new()
	_restore_btn.text = "Restore previous save (.bak)"
	_restore_btn.theme_type_variation = "GhostButton"
	_restore_btn.visible = false
	_restore_btn.pressed.connect(_restore_backup)
	v.add_child(_restore_btn)

	# SD card card -------------------------------------------------------------
	var card2 := PanelContainer.new()
	card2.theme_type_variation = "Raised"
	stack.add_child(card2)
	var v2 := VBoxContainer.new()
	v2.add_theme_constant_override("separation", 8)
	card2.add_child(v2)
	var t2 := Label.new()
	t2.text = "SD CARD"
	t2.theme_type_variation = "Badge"
	v2.add_child(t2)
	_space_bar = ProgressBar.new()
	_space_bar.max_value = 100.0
	_space_bar.show_percentage = false
	_space_bar.custom_minimum_size = Vector2(0, 10)
	v2.add_child(_space_bar)
	_space_label = Label.new()
	_space_label.theme_type_variation = "Faint"
	v2.add_child(_space_label)
	var note := Label.new()
	note.text = "Atomic saves · previous version kept as .bak"
	note.theme_type_variation = "Faint"
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v2.add_child(note)

	# Big save action pinned at the bottom: always reachable on a controller.
	_save_btn = Button.new()
	_save_btn.text = "SAVE PROJECT"
	_save_btn.theme_type_variation = "PrimaryButton"
	_save_btn.custom_minimum_size = Vector2(0, 54)
	_save_btn.pressed.connect(_save_now)
	col.add_child(_save_btn)
	return col


func _build_modal() -> void:
	_modal = MarginContainer.new()
	_modal.set_anchors_preset(Control.PRESET_FULL_RECT)
	_modal.visible = false
	_modal.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_modal)

	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.02, 0.03, 0.05, 0.74)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_modal.add_child(dim)

	var center := CenterContainer.new()
	_modal.add_child(center)
	var card := PanelContainer.new()
	card.theme_type_variation = "Card"
	card.custom_minimum_size = Vector2(470, 0)
	center.add_child(card)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	card.add_child(v)
	_modal_title = Label.new()
	_modal_title.theme_type_variation = "H2"
	v.add_child(_modal_title)
	_modal_body = Label.new()
	_modal_body.theme_type_variation = "Dim"
	_modal_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_modal_body)
	_modal_input = LineEdit.new()
	_modal_input.visible = false
	_modal_input.max_length = 40
	_modal_input.placeholder_text = "Project name"
	v.add_child(_modal_input)
	_modal_input.text_submitted.connect(func(_t: String) -> void: _on_modal_confirm())
	_modal_input.gui_input.connect(_on_modal_input)

	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_END
	row.add_theme_constant_override("separation", 8)
	v.add_child(row)
	_modal_cancel = Button.new()
	_modal_cancel.text = "Cancel"
	_modal_cancel.theme_type_variation = "GhostButton"
	_modal_cancel.pressed.connect(_hide_modal)
	row.add_child(_modal_cancel)
	_modal_confirm = Button.new()
	_modal_confirm.text = "OK"
	_modal_confirm.theme_type_variation = "PrimaryButton"
	_modal_confirm.pressed.connect(_on_modal_confirm)
	row.add_child(_modal_confirm)


# --------------------------------------------------------------------------
# State
# --------------------------------------------------------------------------

func _refresh_all() -> void:
	_refresh_list()
	_refresh_details()
	_refresh_space()


func _refresh_list() -> void:
	if _list == null:
		return
	var had_focus := _list_has_focus()
	for child in _list.get_children():
		_list.remove_child(child)
		child.queue_free()
	_rows.clear()
	_entries = []
	if _store != null:
		_entries = _store.list_projects()
	if _sel_path != "" and not _rows_path_exists(_sel_path):
		_sel_path = ""
	for entry in _entries:
		if not entry is Dictionary:
			continue
		var row := _project_row(entry)
		_list.add_child(row)
		_rows[String(entry.get("path", ""))] = row
	if _entries.is_empty():
		_list.add_child(_empty_state())
	_count_label.text = "%d PROJECT%s" % [_entries.size(), "" if _entries.size() == 1 else "S"]
	if had_focus and _rows.has(_sel_path):
		(_rows[_sel_path] as Control).grab_focus()
	_update_actions()


func _rows_path_exists(path: String) -> bool:
	for entry in _entries:
		if entry is Dictionary and String(entry.get("path", "")) == path:
			return true
	return false


func _project_row(entry: Dictionary) -> Button:
	var path := String(entry.get("path", ""))
	var b := Button.new()
	b.custom_minimum_size = Vector2(0, 62)
	b.focus_mode = Control.FOCUS_ALL
	b.pressed.connect(func() -> void: _open_path(path))
	b.focus_entered.connect(func() -> void: _select(path))

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", 10)
	margin.add_theme_constant_override("margin_right", 12)
	margin.add_theme_constant_override("margin_top", 7)
	margin.add_theme_constant_override("margin_bottom", 7)
	b.add_child(margin)

	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 12)
	margin.add_child(row)

	var thumb := TextureRect.new()
	thumb.custom_minimum_size = Vector2(72, 40)
	thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	thumb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var image: Variant = entry.get("thumbnail")
	if image is Image:
		thumb.texture = ImageTexture.create_from_image(image)
	row.add_child(thumb)

	var v := VBoxContainer.new()
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", -2)
	row.add_child(v)

	var name_label := Label.new()
	name_label.text = String(entry.get("name", "Untitled"))
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	if bool(entry.get("broken", false)):
		name_label.add_theme_color_override("font_color", ThemeFactory.AMBER)
	v.add_child(name_label)

	var sub := Label.new()
	sub.theme_type_variation = "Faint"
	sub.text = _entry_subtitle(entry)
	sub.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sub.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	v.add_child(sub)

	var size := Label.new()
	size.theme_type_variation = "Faint"
	size.text = _fmt_bytes(int(entry.get("size", 0)))
	size.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(size)
	return b


func _empty_state() -> Control:
	var panel := PanelContainer.new()
	panel.theme_type_variation = "Raised"
	panel.custom_minimum_size = Vector2(0, 190)
	var center := CenterContainer.new()
	panel.add_child(center)
	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 4)
	center.add_child(v)
	var glyph := Label.new()
	glyph.text = "◇"
	glyph.add_theme_font_size_override("font_size", 38)
	glyph.add_theme_color_override("font_color", ThemeFactory.TEXT_FAINT)
	glyph.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(glyph)
	var title := Label.new()
	title.text = "No projects on this SD card"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(title)
	var hint := Label.new()
	hint.text = "Press + New to make one, or Save now to put this project on the card."
	hint.theme_type_variation = "Faint"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(hint)
	return panel


func _refresh_details() -> void:
	if App.project == null or _det_name == null:
		return
	var p := App.project
	_det_name.text = p.project_name
	_det_path.text = "unsaved document" if App.current_path == "" else App.current_path.get_file()
	_det_path.tooltip_text = App.current_path

	for child in _det_counts.get_children():
		_det_counts.remove_child(child)
		child.queue_free()
	_count_row("Scripts · Sprites", "%d · %d" % [p.scripts.size(), p.sprites.size()])
	_count_row("Sounds · Graphs", "%d · %d" % [p.sounds.size(), p.graphs.size()])
	_count_row("Entry script", p.entry_script)

	if App.current_path == "":
		_det_state.text = "● Not on the SD card yet - Save to write it"
		_det_state.add_theme_color_override("font_color", ThemeFactory.AMBER)
	else:
		_det_state.text = "● On the SD card"
		_det_state.add_theme_color_override("font_color", ThemeFactory.MINT)
	var autosave := int(p.settings.get("autosave_seconds", 60)) if p.settings is Dictionary else 60
	_det_autosave.text = "Autosave off" if autosave <= 0 else "Autosave every %ds" % maxi(autosave, 15)

	var thumb: Texture2D = null
	if App.current_path != "":
		for entry in _entries:
			if entry is Dictionary and String(entry.get("path", "")) == App.current_path:
				var image: Variant = entry.get("thumbnail")
				if image is Image:
					thumb = ImageTexture.create_from_image(image)
				break
	_thumb_big.texture = thumb
	_restore_btn.visible = App.current_path != "" and FileAccess.file_exists(App.current_path + ".bak")


func _count_row(key: String, value: Variant) -> void:
	var k := Label.new()
	k.text = key
	k.theme_type_variation = "Dim"
	_det_counts.add_child(k)
	var v := Label.new()
	v.text = str(value)
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_det_counts.add_child(v)


func _refresh_space() -> void:
	if _space_bar == null:
		return
	var capacity := SD_CAPACITY_FALLBACK
	var used := 0
	if _store != null:
		if _store.has_method("sd_capacity"):
			capacity = int(_store.call("sd_capacity"))
		if _store.has_method("free_space"):
			used = capacity - int(_store.call("free_space"))
		else:
			used = _dir_size(_store.sd_root())
	var free := maxi(0, capacity - used)
	_space_bar.value = 0.0 if capacity <= 0 else 100.0 * float(used) / float(capacity)
	_space_label.text = "%s free of %s" % [_fmt_bytes(free), _fmt_bytes(capacity)]
	_free_label.text = "%s free" % _fmt_bytes(free)


func _on_saved(_path: String) -> void:
	_refresh_all()


# --------------------------------------------------------------------------
# Actions
# --------------------------------------------------------------------------

func _select(path: String) -> void:
	_sel_path = path
	_update_actions()


func _update_actions() -> void:
	var has := _sel_path != ""
	for b in [_open_btn, _dup_btn, _rename_btn, _delete_btn]:
		if b != null:
			(b as Button).disabled = not has


func _open_selected() -> void:
	_open_path(_sel_path)


func _open_path(path: String) -> void:
	if path == "":
		return
	App.load_path(path)
	if App.current_path == path:
		App.set_tool(&"code")


func _save_now() -> void:
	if App.project == null:
		return
	App.save_now()
	_refresh_all()


func _new_project() -> void:
	var p := ProjectData.new()
	p.project_name = "Untitled"
	p.scripts["main.lua"] = "-- New project\nfunction start()\n  print(\"Hello, EZCode!\")\nend\n"
	App.project = p
	App.current_path = ""
	App.project_changed.emit()
	var path := _unique_path(p.project_name)
	if _store == null:
		return
	var err := _store.save(p, path)
	if err != OK:
		App.toast(_error_text("Could not create project", err))
		return
	App.current_path = path
	App.project_saved.emit(path)
	App.toast("New project: %s" % path.get_file())
	_refresh_all()
	_focus_row(path)


func _duplicate_selected() -> void:
	if _sel_path == "" or _store == null:
		return
	var p := _store.load_project(_sel_path)
	if p == null:
		App.toast("Could not read that project.")
		return
	p.project_name = p.project_name + " Copy"
	var target := _unique_path(p.project_name)
	var err := _store.save(p, target)
	if err != OK:
		App.toast(_error_text("Duplicate failed", err))
		return
	App.toast("Duplicated to %s" % target.get_file())
	_sel_path = target
	_refresh_all()
	_focus_row(target)


func _rename_selected() -> void:
	if _sel_path == "":
		return
	var entry := _entry_for(_sel_path)
	var old_name := String(entry.get("name", _sel_path.get_file().get_basename()))
	_show_modal("Rename project", "The file on the SD card and the project name both change.",
		"Rename", func(text: String) -> void: _do_rename(text),
		{"input": old_name})


func _do_rename(new_name: String) -> void:
	var name := new_name.strip_edges()
	if name == "" or _sel_path == "" or _store == null:
		return
	var p := _store.load_project(_sel_path)
	if p == null:
		App.toast("Could not read that project.")
		return
	p.project_name = name
	var base := _sanitize(name)
	if base == "":
		App.toast("That name has no usable characters.")
		return
	var same := base == _sel_path.get_file().get_basename()
	var target := _sel_path if same else _unique_path(name)
	var err := _store.save(p, target)
	if err != OK:
		App.toast(_error_text("Rename failed", err))
		return
	if target != _sel_path:
		DirAccess.remove_absolute(_sel_path)
		if FileAccess.file_exists(_sel_path + ".bak"):
			DirAccess.remove_absolute(target + ".bak")
			DirAccess.rename_absolute(_sel_path + ".bak", target + ".bak")
		if App.current_path == _sel_path:
			App.load_path(target)
		_sel_path = target
	App.toast("Renamed to %s" % target.get_file())
	_refresh_all()
	_focus_row(target)


func _delete_selected() -> void:
	if _sel_path == "":
		return
	var entry := _entry_for(_sel_path)
	var name := String(entry.get("name", _sel_path.get_file()))
	_show_modal("Delete project?", "Delete \"%s\" from the SD card? Its .bak backup is removed too. This cannot be undone." % name,
		"Delete", func(_text: String) -> void: _do_delete())


func _do_delete() -> void:
	if _sel_path == "":
		return
	var path := _sel_path
	var err := OK
	if _store != null and _store.has_method("delete_project"):
		err = _store.call("delete_project", path)
	else:
		err = DirAccess.remove_absolute(path)
		if FileAccess.file_exists(path + ".bak"):
			DirAccess.remove_absolute(path + ".bak")
	if err != OK:
		App.toast(_error_text("Delete failed", err))
		return
	if App.current_path == path:
		App.current_path = ""
		App.set_status("Current project is no longer on the SD card")
	_sel_path = ""
	App.toast("Deleted %s" % path.get_file())
	_refresh_all()


func _restore_backup() -> void:
	var path := App.current_path
	if path == "" or not FileAccess.file_exists(path + ".bak"):
		return
	_show_modal("Restore previous save?", "The current version of %s is replaced by its .bak backup." % path.get_file(),
		"Restore", func(_text: String) -> void: _do_restore(path))


func _do_restore(path: String) -> void:
	if _store == null:
		return
	var p := _store.load_project(path + ".bak")
	if p == null:
		App.toast("The backup is not readable.")
		return
	var err := _store.save(p, path)
	if err != OK:
		App.toast(_error_text("Restore failed", err))
		return
	App.load_path(path)
	_refresh_all()


# --------------------------------------------------------------------------
# Modal
# --------------------------------------------------------------------------

func _show_modal(title: String, body: String, confirm_text: String,
		action: Callable, opts := {}) -> void:
	_modal_return_focus = get_viewport().gui_get_focus_owner()
	_modal_title.text = title
	_modal_body.text = body
	_modal_body.visible = body != ""
	_modal_confirm.text = confirm_text
	_modal_action = action
	_modal_input.visible = opts.has("input")
	if _modal_input.visible:
		_modal_input.text = String(opts.get("input", ""))
	_modal.visible = true
	if _modal_input.visible:
		_modal_input.grab_focus()
		_modal_input.select_all()
	else:
		_modal_cancel.grab_focus()


func _hide_modal() -> void:
	_modal.visible = false
	_modal_action = Callable()
	if _modal_return_focus != null and is_instance_valid(_modal_return_focus):
		_modal_return_focus.grab_focus()


func _on_modal_confirm() -> void:
	var action := _modal_action
	var text := _modal_input.text
	_hide_modal()
	if action.is_valid():
		action.call(text)


func _on_modal_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel"):
		_hide_modal()
		accept_event()


func _unhandled_input(event: InputEvent) -> void:
	if _modal != null and _modal.visible:
		if event.is_action_pressed(&"ui_cancel"):
			_hide_modal()
			get_viewport().set_input_as_handled()
			return


# --------------------------------------------------------------------------
# Helpers
# --------------------------------------------------------------------------

func _focus_first() -> void:
	if not is_inside_tree():
		return
	for entry in _entries:
		if entry is Dictionary:
			var path := String((entry as Dictionary).get("path", ""))
			if _rows.has(path):
				(_rows[path] as Control).grab_focus()
				return
	if _save_btn != null:
		_save_btn.grab_focus()


func _focus_row(path: String) -> void:
	if _rows.has(path):
		(_rows[path] as Control).grab_focus()


func _list_has_focus() -> bool:
	if _list == null:
		return false
	var owner := get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	return owner != null and _list.is_ancestor_of(owner)


func _entry_for(path: String) -> Dictionary:
	for entry in _entries:
		if entry is Dictionary and String(entry.get("path", "")) == path:
			return entry
	return {"path": path, "name": path.get_file().get_basename().capitalize()}


func _entry_subtitle(entry: Dictionary) -> String:
	var parts: Array[String] = []
	parts.append(_fmt_modified(int(entry.get("modified", 0))))
	var counts: Dictionary = entry.get("counts", {}) if entry.get("counts") is Dictionary else {}
	var bits: Array[String] = []
	for key in ["scripts", "sprites", "sounds", "graphs"]:
		var n := int(counts.get(key, 0))
		if n > 0:
			bits.append("%d %s" % [n, key if n != 1 else key.trim_suffix("s")])
	if not bits.is_empty():
		parts.append(" · ".join(bits))
	if bool(entry.get("broken", false)):
		parts.append("unreadable")
	return "  ·  ".join(parts)


func _unique_path(display_name: String) -> String:
	if _store != null and _store.has_method("unique_path"):
		return String(_store.call("unique_path", display_name))
	var root := _store.ensure_sd_root() if _store != null else "user://sd_card/ezcode"
	var base := _sanitize(display_name)
	if base == "":
		base = "untitled"
	var candidate := root.path_join(base + ".ezp")
	var n := 2
	while FileAccess.file_exists(candidate):
		candidate = root.path_join("%s_%d.ezp" % [base, n])
		n += 1
	return candidate


static func _sanitize(display_name: String) -> String:
	var base := display_name.strip_edges().to_snake_case()
	while base.contains("__"):
		base = base.replace("__", "_")
	return base.trim_prefix("_").trim_suffix("_")


func _error_text(prefix: String, err: Error) -> String:
	var detail := ""
	if _store != null:
		for prop in _store.get_property_list():
			if String(prop.get("name", "")) == "last_error":
				detail = String(_store.get("last_error"))
				break
	if detail == "":
		detail = error_string(err)
	return "%s: %s" % [prefix, detail]


func _dir_size(path: String) -> int:
	var total := 0
	var da := DirAccess.open(path)
	if da == null:
		return total
	for file_name in da.get_files():
		var f := FileAccess.open(path.path_join(file_name), FileAccess.READ)
		if f != null:
			total += f.get_length()
	for sub in da.get_directories():
		total += _dir_size(path.path_join(sub))
	return total


static func _fmt_bytes(n: int) -> String:
	if n < 1024:
		return "%d B" % n
	if n < 1024 * 1024:
		return "%.1f KB" % (n / 1024.0)
	if n < 1024 * 1024 * 1024:
		return "%.1f MB" % (n / 1048576.0)
	return "%.2f GB" % (n / 1073741824.0)


static func _fmt_modified(unix: int) -> String:
	if unix <= 0:
		return "unknown"
	var now := int(Time.get_unix_time_from_system())
	var diff := maxi(0, now - unix)
	if diff < 60:
		return "just now"
	if diff < 3600:
		return "%d min ago" % int(diff / 60.0)
	if diff < 86400:
		return "%d h ago" % int(diff / 3600.0)
	var bias := int(Time.get_time_zone_from_system().get("bias", 0)) * 60
	var d := Time.get_datetime_dict_from_unix_time(unix + bias)
	return "%s %d, %02d:%02d" % [MONTHS[clampi(int(d.month) - 1, 0, 11)], int(d.day), int(d.hour), int(d.minute)]
