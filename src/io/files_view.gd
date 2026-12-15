extends Control
## Dedicated project surface for project storage - the "files" tool.
##
## List-first: a full-width project list with a single New project entry,
## metadata columns, search, row verbs (open / rename / duplicate / delete
## with confirmation), a current-project strip with a live dirty/saved
## indicator, and a controller glyph legend. Every action is reachable
## with the D-pad; A opens, X duplicates, Y deletes, B goes back.

const AUTOSAVE_SCRIPT := preload("res://src/io/autosave.gd")
const Model := preload("res://src/io/project_browser_model.gd")

const SD_CAPACITY_FALLBACK := 512 * 1024 * 1024
const ACCENT := Color("#5ed4ff")

const ROW_HEIGHT := 64
const ROW_MARGIN := 12
const ACCENT_W := 3
const GAP := 12
const THUMB_SIZE := Vector2(84, 50)
const COL_SIZE := 72
const COL_MODIFIED := 104
const DIRTY_CHECK_SECONDS := 2.0

var _store: ProjectIO
var _model: Variant
var _entries: Array = []
var _filtered: Array = []
var _rows := {}
var _new_row: Button
var _sel_path := ""
var _sel_broken := false

# Header / current strip
var _free_label: Label
var _count_label: Label
var _current_name: Label
var _current_path: Label
var _dirty_label: Label
var _save_btn: Button

# List
var _search: LineEdit
var _list: VBoxContainer
var _list_scroll: ScrollContainer

# Row verbs
var _verb_open: Button
var _verb_rename: Button
var _verb_duplicate: Button
var _verb_delete: Button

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
	_model = Model.new()
	_build()
	App.project_changed.connect(_on_project_changed)
	App.project_saved.connect(_on_project_saved)
	App.project_loaded.connect(_on_project_loaded)
	_ensure_autosave()
	if App.current_path != "" and _store != null:
		var disk := _store.load_project(App.current_path)
		_model.reset(App.current_path, Model.fingerprint(disk))
	_refresh_all()
	_start_dirty_timer()
	_apply_debug_extra()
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


func _start_dirty_timer() -> void:
	var timer := Timer.new()
	timer.wait_time = DIRTY_CHECK_SECONDS
	timer.timeout.connect(_update_dirty)
	add_child(timer)
	timer.start()


# --------------------------------------------------------------------------
# Layout
# --------------------------------------------------------------------------

func _build() -> void:
	var root := VBoxContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 10)
	add_child(root)
	root.add_child(_build_header())
	root.add_child(_build_current_strip())
	root.add_child(_build_toolbar())
	root.add_child(_build_list())
	root.add_child(_build_footer())
	_build_modal()


func _build_header() -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)

	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 10)
	var accent := ColorRect.new()
	accent.color = ThemeFactory.MINT
	accent.custom_minimum_size = Vector2(4, 28)
	accent.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	title_row.add_child(accent)
	var title := Label.new()
	title.text = "PROJECTS"
	title.theme_type_variation = "H1"
	title_row.add_child(title)
	var crumb := Label.new()
	crumb.text = "PROJECTS  ›  EZCODE"
	crumb.theme_type_variation = "MonoSmall"
	crumb.add_theme_font_size_override("font_size", 14)
	crumb.size_flags_vertical = Control.SIZE_SHRINK_END
	title_row.add_child(crumb)
	row.add_child(title_row)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)

	var right := VBoxContainer.new()
	right.add_theme_constant_override("separation", 0)
	right.alignment = BoxContainer.ALIGNMENT_CENTER
	_free_label = Label.new()
	_free_label.theme_type_variation = "Dim"
	_free_label.add_theme_font_size_override("font_size", 14)
	_free_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	right.add_child(_free_label)
	var where := Label.new()
	where.text = "project storage · .ezp"
	where.theme_type_variation = "Dim"
	where.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	right.add_child(where)
	row.add_child(right)
	return row


func _build_current_strip() -> Control:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _flat_box(ThemeFactory.PANEL_2, 12, ThemeFactory.LINE, 1))
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_right", 10)
	margin.add_theme_constant_override("margin_top", 6)
	margin.add_theme_constant_override("margin_bottom", 6)
	panel.add_child(margin)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	margin.add_child(row)

	var tag := Label.new()
	tag.text = "CURRENT"
	tag.theme_type_variation = "Badge"
	tag.add_theme_color_override("font_color", ThemeFactory.MINT)
	tag.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(tag)

	_current_name = Label.new()
	_current_name.theme_type_variation = "Title"
	_current_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_current_name.custom_minimum_size = Vector2(120, 0)
	_current_name.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_current_name)

	_current_path = Label.new()
	_current_path.theme_type_variation = "MonoSmall"
	_current_path.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_current_path.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_current_path.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_current_path)

	_dirty_label = Label.new()
	_dirty_label.add_theme_font_size_override("font_size", 15)
	_dirty_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_dirty_label)

	_save_btn = Button.new()
	_save_btn.text = "SAVE"
	_save_btn.theme_type_variation = "PrimaryButton"
	_save_btn.custom_minimum_size = Vector2(104, 38)
	_save_btn.tooltip_text = "Write the current project to project storage (Ctrl+S)"
	_save_btn.pressed.connect(_save_now)
	row.add_child(_save_btn)
	return panel


func _build_toolbar() -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)

	_search = LineEdit.new()
	_search.placeholder_text = "Search projects"
	_search.custom_minimum_size = Vector2(320, 40)
	_search.max_length = 48
	_search.add_theme_color_override("font_placeholder_color", ThemeFactory.TEXT_DIM)
	_search.text_changed.connect(_on_search_changed)
	_search.text_submitted.connect(func(_t: String) -> void: _focus_list_first())
	_search.gui_input.connect(_on_search_input)
	row.add_child(_search)

	_count_label = Label.new()
	_count_label.theme_type_variation = "Badge"
	_count_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_count_label)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)

	var order := Label.new()
	order.text = "NEWEST FIRST"
	order.theme_type_variation = "Dim"
	order.add_theme_font_size_override("font_size", 12)
	order.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(order)
	return row


func _build_list() -> Control:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _flat_box(ThemeFactory.PANEL, 12, ThemeFactory.LINE, 1))
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	panel.add_child(v)
	v.add_child(_build_column_header())

	_list_scroll = ScrollContainer.new()
	_list_scroll.follow_focus = true
	_list_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_list_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(_list_scroll)

	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 4)
	_list_scroll.add_child(_list)
	return panel


func _build_column_header() -> Control:
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", ROW_MARGIN + ACCENT_W + GAP)
	margin.add_theme_constant_override("margin_right", ROW_MARGIN)
	margin.add_theme_constant_override("margin_top", 6)
	margin.add_theme_constant_override("margin_bottom", 4)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", GAP)
	margin.add_child(row)

	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(THUMB_SIZE.x, 0)
	row.add_child(spacer)

	var name_label := _column_label("PROJECT")
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(name_label)
	row.add_child(_column_label("SIZE", COL_SIZE, HORIZONTAL_ALIGNMENT_RIGHT))
	row.add_child(_column_label("MODIFIED", COL_MODIFIED, HORIZONTAL_ALIGNMENT_RIGHT))
	var chevron := Control.new()
	chevron.custom_minimum_size = Vector2(16, 0)
	row.add_child(chevron)
	return margin


func _column_label(text: String, width := 0, align := HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l := Label.new()
	l.text = text
	l.theme_type_variation = "Badge"
	l.horizontal_alignment = align
	if width > 0:
		l.custom_minimum_size = Vector2(width, 0)
	return l


func _build_footer() -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)

	var legend := HBoxContainer.new()
	legend.add_theme_constant_override("separation", 14)
	legend.add_child(_legend_item("A", "Open", ThemeFactory.MINT))
	legend.add_child(_legend_item("X", "Duplicate", ThemeFactory.CYAN))
	legend.add_child(_legend_item("Y", "Delete", ThemeFactory.PINK))
	legend.add_child(_legend_item("B", "Back", ThemeFactory.TEXT_DIM))
	row.add_child(legend)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)

	_verb_open = _verb_button("Open", _open_selected)
	_verb_rename = _verb_button("Rename", _rename_selected)
	_verb_duplicate = _verb_button("Duplicate", _duplicate_selected)
	_verb_delete = _verb_button("Delete", _delete_selected)
	_verb_delete.add_theme_color_override("font_color", ThemeFactory.RED)
	for b in [_verb_open, _verb_rename, _verb_duplicate, _verb_delete]:
		row.add_child(b)
	return row


func _legend_item(letter: String, what: String, color: Color) -> Control:
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	var chip := PanelContainer.new()
	chip.theme_type_variation = "Chip"
	chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var key := Label.new()
	key.text = letter
	key.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	key.add_theme_font_size_override("font_size", 12)
	key.add_theme_color_override("font_color", color)
	key.custom_minimum_size = Vector2(14, 0)
	chip.add_child(key)
	box.add_child(chip)
	var label := Label.new()
	label.text = what
	label.theme_type_variation = "Dim"
	label.add_theme_font_size_override("font_size", 14)
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	box.add_child(label)
	return box


func _verb_button(text: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.theme_type_variation = "GhostButton"
	b.disabled = true
	b.pressed.connect(action)
	return b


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
	card.custom_minimum_size = Vector2(500, 0)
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
	_refresh_current()
	_refresh_space()
	_update_dirty()


func _refresh_list() -> void:
	if _list == null:
		return
	var had_focus := _list_has_focus()
	for child in _list.get_children():
		_list.remove_child(child)
		child.queue_free()
	_rows.clear()
	_new_row = null
	_entries = []
	if _store != null:
		_entries = _store.list_projects()
	var query := _search.text if _search != null else ""
	_filtered = Model.filter_entries(_entries, query)

	if _sel_path != "" and not _exists_in(_filtered, _sel_path):
		_sel_path = ""
		_sel_broken = false

	var searching := query.strip_edges() != ""
	if not searching:
		_new_row = _new_project_row()
		_list.add_child(_new_row)

	for entry in _filtered:
		if not entry is Dictionary:
			continue
		var row := _project_row(entry)
		_list.add_child(row)
		_rows[String(entry.get("path", ""))] = row

	if _entries.is_empty():
		_list.add_child(_empty_state())
	elif _filtered.is_empty():
		_list.add_child(_no_match_state(query))

	if _count_label != null:
		var filtered_note := " · FILTERED" if searching else ""
		_count_label.text = "%d PROJECT%s%s" % [_filtered.size(), "" if _filtered.size() == 1 else "S", filtered_note]

	_update_verbs()
	if had_focus and _rows.has(_sel_path):
		(_rows[_sel_path] as Control).grab_focus()


func _exists_in(entries: Array, path: String) -> bool:
	for entry in entries:
		if entry is Dictionary and String(entry.get("path", "")) == path:
			return true
	return false


func _new_project_row() -> Button:
	var b := _row_button()
	b.custom_minimum_size = Vector2(0, 58)
	b.pressed.connect(_new_project_flow)
	b.focus_entered.connect(func() -> void:
		_sel_path = ""
		_sel_broken = false
		_update_verbs())

	var margin := _row_margin()
	b.add_child(margin)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", GAP)
	margin.add_child(row)

	var plus := Label.new()
	plus.text = "+"
	plus.add_theme_font_size_override("font_size", 24)
	plus.add_theme_color_override("font_color", ThemeFactory.MINT)
	plus.custom_minimum_size = Vector2(THUMB_SIZE.x, 0)
	plus.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	plus.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	plus.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(plus)

	var v := VBoxContainer.new()
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	v.add_theme_constant_override("separation", -2)
	row.add_child(v)
	var name := Label.new()
	name.text = "New project"
	name.add_theme_font_size_override("font_size", 19)
	name.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(name)
	var sub := Label.new()
	sub.text = "Create a blank project on project storage"
	sub.theme_type_variation = "Dim"
	sub.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(sub)
	return b


func _project_row(entry: Dictionary) -> Button:
	var path := String(entry.get("path", ""))
	var broken := bool(entry.get("broken", false))
	var b := _row_button()
	b.custom_minimum_size = Vector2(0, ROW_HEIGHT)
	b.tooltip_text = path
	b.pressed.connect(func() -> void: _open_path(path))

	var margin := _row_margin()
	b.add_child(margin)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", GAP)
	margin.add_child(row)

	var accent := ColorRect.new()
	accent.color = ThemeFactory.LINE
	accent.custom_minimum_size = Vector2(ACCENT_W, 0)
	accent.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(accent)
	b.focus_entered.connect(func() -> void:
		_select(path, broken)
		accent.color = ThemeFactory.MINT)
	b.focus_exited.connect(func() -> void: accent.color = ThemeFactory.LINE)

	row.add_child(_thumb(entry.get("thumbnail")))

	var name_box := VBoxContainer.new()
	name_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	name_box.add_theme_constant_override("separation", -2)
	row.add_child(name_box)
	var name := Label.new()
	name.text = String(entry.get("name", "Untitled"))
	name.add_theme_font_size_override("font_size", 20)
	name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if broken:
		name.add_theme_color_override("font_color", ThemeFactory.AMBER)
	name_box.add_child(name)
	var counts_data: Dictionary = entry.get("counts", {}) if entry.get("counts") is Dictionary else {}
	var subtitle := Label.new()
	if broken:
		subtitle.text = "ezcode/%s  ·  unreadable" % path.get_file()
	else:
		subtitle.text = "ezcode/%s  ·  %s" % [path.get_file(), Model.fmt_counts(counts_data)]
	subtitle.theme_type_variation = "MonoSmall"
	subtitle.add_theme_font_size_override("font_size", 13)
	subtitle.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	subtitle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_box.add_child(subtitle)

	row.add_child(_meta_label(Model.fmt_bytes(int(entry.get("size", 0))), COL_SIZE, HORIZONTAL_ALIGNMENT_RIGHT))
	row.add_child(_meta_label(Model.fmt_modified(int(entry.get("modified", 0))), COL_MODIFIED, HORIZONTAL_ALIGNMENT_RIGHT))

	var chevron := Label.new()
	chevron.text = "›"
	chevron.theme_type_variation = "Faint"
	chevron.add_theme_font_size_override("font_size", 18)
	chevron.custom_minimum_size = Vector2(16, 0)
	chevron.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	chevron.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	chevron.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(chevron)
	return b


func _meta_label(text: String, width: int, align: HorizontalAlignment) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 14)
	l.add_theme_color_override("font_color", ThemeFactory.TEXT_DIM)
	l.horizontal_alignment = align
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.custom_minimum_size = Vector2(width, 0)
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _thumb(image: Variant) -> Control:
	if image is Image:
		var t := TextureRect.new()
		t.texture = ImageTexture.create_from_image(image)
		t.custom_minimum_size = THUMB_SIZE
		t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		t.mouse_filter = Control.MOUSE_FILTER_IGNORE
		return t
	var panel := PanelContainer.new()
	panel.custom_minimum_size = THUMB_SIZE
	panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var glyph := Label.new()
	glyph.text = "EZ"
	glyph.theme_type_variation = "Badge"
	glyph.add_theme_font_size_override("font_size", 13)
	glyph.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	glyph.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	glyph.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(glyph)
	return panel


func _row_margin() -> MarginContainer:
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", ROW_MARGIN)
	margin.add_theme_constant_override("margin_right", ROW_MARGIN)
	margin.add_theme_constant_override("margin_top", 7)
	margin.add_theme_constant_override("margin_bottom", 7)
	return margin


## Row look: list-like flat surface, a mint ring + tint when focused.
func _row_button() -> Button:
	var b := Button.new()
	b.focus_mode = Control.FOCUS_ALL
	b.add_theme_stylebox_override("normal", _flat_box(ThemeFactory.PANEL, 10, Color("#1b2437"), 1))
	b.add_theme_stylebox_override("hover", _flat_box(ThemeFactory.PANEL_2, 10, Color("#33415f"), 1))
	b.add_theme_stylebox_override("pressed", _flat_box(ThemeFactory.PANEL_3, 10, ThemeFactory.MINT, 1))
	var focus := _flat_box(Color(ThemeFactory.MINT, 0.09), 10, ThemeFactory.MINT, 2)
	focus.expand_margin_left = 1
	focus.expand_margin_right = 1
	focus.expand_margin_top = 1
	focus.expand_margin_bottom = 1
	b.add_theme_stylebox_override("focus", focus)
	return b


func _flat_box(bg: Color, radius: int, border: Color, border_w: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(radius)
	s.set_border_width_all(border_w)
	s.border_color = border
	s.content_margin_left = 0
	s.content_margin_right = 0
	s.content_margin_top = 0
	s.content_margin_bottom = 0
	s.anti_aliasing = true
	return s


func _empty_state() -> Control:
	return _hint_state("No projects on project storage yet", "Choose New project to create your first .ezp.")


func _no_match_state(query: String) -> Control:
	return _hint_state("No projects match \"%s\"" % query.strip_edges(), "Press B to clear the search.")


func _hint_state(title_text: String, sub_text: String) -> Control:
	var center := CenterContainer.new()
	center.custom_minimum_size = Vector2(0, 130)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	center.add_child(v)
	var title := Label.new()
	title.text = title_text
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.theme_type_variation = "Dim"
	v.add_child(title)
	var sub := Label.new()
	sub.text = sub_text
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.theme_type_variation = "Dim"
	v.add_child(sub)
	return center


func _refresh_current() -> void:
	if _current_name == null:
		return
	var p := App.project
	_current_name.text = p.project_name if p != null else "-"
	if App.current_path == "":
		_current_path.text = "not saved yet"
	else:
		_current_path.text = App.current_path
	_current_path.tooltip_text = App.current_path


func _refresh_space() -> void:
	if _free_label == null:
		return
	var capacity := SD_CAPACITY_FALLBACK
	var used := 0
	if _store != null:
		if _store.has_method("sd_capacity"):
			capacity = int(_store.call("sd_capacity"))
		if _store.has_method("free_space"):
			used = capacity - int(_store.call("free_space"))
		else:
			used = _dir_size(_store.projects_root())
	var free := maxi(0, capacity - used)
	_free_label.text = "%s free of %s" % [Model.fmt_bytes(free), Model.fmt_bytes(capacity)]


func _update_dirty() -> void:
	if _dirty_label == null:
		return
	var state: Dictionary = _model.dirty_state(App.project, App.current_path)
	var tone := String(state.get("tone", "warn"))
	_dirty_label.text = "● " + String(state.get("text", ""))
	_dirty_label.add_theme_color_override("font_color", ThemeFactory.MINT if tone == "ok" else ThemeFactory.AMBER)


func _on_project_changed() -> void:
	_refresh_all()


func _on_project_saved(path: String) -> void:
	_model.reset(path, Model.fingerprint(App.project))
	_refresh_all()


func _on_project_loaded(path: String) -> void:
	_model.reset(path, Model.fingerprint(App.project))
	_refresh_all()


func _on_search_changed(_text: String) -> void:
	_refresh_list()


func _on_search_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel"):
		_search.text = ""
		_on_search_changed("")
		_focus_list_first()
		accept_event()


# --------------------------------------------------------------------------
# Selection and verbs
# --------------------------------------------------------------------------

func _select(path: String, broken := false) -> void:
	_sel_path = path
	_sel_broken = broken
	_update_verbs()


func _update_verbs() -> void:
	if _verb_open == null:
		return
	var verbs: Dictionary = Model.verbs_for({"path": _sel_path, "broken": _sel_broken})
	_verb_open.disabled = not bool(verbs.get("open", false))
	_verb_rename.disabled = not bool(verbs.get("rename", false))
	_verb_duplicate.disabled = not bool(verbs.get("duplicate", false))
	_verb_delete.disabled = not bool(verbs.get("delete", false))


func _entry_for(path: String) -> Dictionary:
	for entry in _entries:
		if entry is Dictionary and String(entry.get("path", "")) == path:
			return entry
	return {"path": path, "name": path.get_file().get_basename().capitalize()}


# --------------------------------------------------------------------------
# Actions
# --------------------------------------------------------------------------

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


func _new_project_flow() -> void:
	_show_modal("New project", "Name it and it is saved to project storage as <name>.ezp.",
		"Create", func(text: String) -> void: _do_create(text), {"input": "Untitled"})


func _do_create(new_name: String) -> void:
	var name := new_name.strip_edges()
	if name == "":
		App.toast("Give the project a name.")
		return
	var p := ProjectData.new()
	p.project_name = name
	p.scripts["main.lua"] = "-- New project\nfunction start()\n  print(\"Hello, EZCode!\")\nend\n"
	var path := _unique_path(name)
	var err := _store.save(p, path)
	if err != OK:
		App.toast(_error_text("Could not create project", err))
		return
	App.load_path(path)
	if App.current_path == path:
		_sel_path = path
		App.toast("Created %s" % path.get_file())
	_refresh_all()
	_focus_row(path)


func _duplicate_selected() -> void:
	if _sel_path == "":
		return
	var entry := _entry_for(_sel_path)
	_show_modal("Duplicate project", "A copy is written next to the original.",
		"Duplicate", func(text: String) -> void: _do_duplicate(text),
		{"input": String(entry.get("name", "Untitled")) + " Copy"})


func _do_duplicate(new_name: String) -> void:
	if _sel_path == "" or _store == null:
		return
	var p := _store.load_project(_sel_path)
	if p == null:
		App.toast("Could not read that project.")
		return
	var name := new_name.strip_edges()
	if name == "":
		name = p.project_name + " Copy"
	p.project_name = name
	var target := _unique_path(name)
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
	_show_modal("Rename project", "The file on project storage and the project name both change.",
		"Rename", func(text: String) -> void: _do_rename(text),
		{"input": String(entry.get("name", _sel_path.get_file().get_basename()))})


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
	_show_modal("Delete project?",
		"Delete \"%s\" from project storage? Its .bak backup is removed too. This cannot be undone." % name,
		"Delete", func(_text: String) -> void: _do_delete(), {"danger": true})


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
		App.set_status("Current project is no longer on project storage")
	_sel_path = ""
	App.toast("Deleted %s" % path.get_file())
	_refresh_all()
	_focus_list_first()


func _restore_backup() -> void:
	var path := App.current_path
	if path == "" or not FileAccess.file_exists(path + ".bak"):
		return
	_show_modal("Restore previous save?",
		"The current version of %s is replaced by its .bak backup." % path.get_file(),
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


func _unique_path(display_name: String) -> String:
	if _store != null and _store.has_method("unique_path"):
		return String(_store.call("unique_path", display_name))
	var root := _store.ensure_projects_root() if _store != null else "user://projects/ezcode"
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


# --------------------------------------------------------------------------
# Focus
# --------------------------------------------------------------------------

## Capture harness hooks (--extra=...), see docs/CONTRACTS.md.
func _apply_debug_extra() -> void:
	var extra := String(App.debug_flags.get("extra", ""))
	if extra == "" or _entries.is_empty():
		if extra == "new":
			_new_project_flow()
		return
	var entry: Dictionary = _entries[0]
	var path := String(entry.get("path", ""))
	if extra == "open":
		App.load_path(path)
	elif extra == "delete":
		_select(path, bool(entry.get("broken", false)))
		_delete_selected()
	elif extra == "new":
		_new_project_flow()


func _focus_first() -> void:
	if _modal != null and _modal.visible:
		return
	if not is_inside_tree():
		return
	for entry in _entries:
		if entry is Dictionary:
			var path := String((entry as Dictionary).get("path", ""))
			if _rows.has(path):
				(_rows[path] as Control).grab_focus()
				return
	_focus_list_first()


func _focus_list_first() -> void:
	if not is_inside_tree():
		return
	for path in _rows:
		(_rows[path] as Control).grab_focus()
		return
	if _new_row != null:
		_new_row.grab_focus()
	elif _save_btn != null:
		_save_btn.grab_focus()


func _focus_row(path: String) -> void:
	if _rows.has(path):
		(_rows[path] as Control).grab_focus()
	else:
		_focus_list_first()


func _list_has_focus() -> bool:
	if _list == null or not is_inside_tree():
		return false
	var owner := get_viewport().gui_get_focus_owner()
	return owner != null and _list.is_ancestor_of(owner)


# --------------------------------------------------------------------------
# Controller / keyboard shortcuts
# --------------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if _modal != null and _modal.visible:
		if event.is_action_pressed(&"ui_cancel"):
			_hide_modal()
			get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed(&"ui_cancel") or event.is_action_pressed(&"btn_cancel"):
		if _search != null and _search.text != "":
			_search.text = ""
			_on_search_changed("")
			_focus_list_first()
		else:
			App.set_tool(&"code")
		get_viewport().set_input_as_handled()
		return
	if not _list_has_focus():
		return
	if event.is_action_pressed(&"btn_tools"):  # X: duplicate
		if not _verb_duplicate.disabled:
			_duplicate_selected()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed(&"btn_run"):  # Y: delete
		if not _verb_delete.disabled:
			_delete_selected()
		get_viewport().set_input_as_handled()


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
	_set_danger(_modal_confirm, bool(opts.get("danger", false)))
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


func _set_danger(button: Button, danger: bool) -> void:
	if danger:
		button.add_theme_stylebox_override("normal", _button_box(ThemeFactory.RED, ThemeFactory.RED))
		button.add_theme_stylebox_override("hover", _button_box(ThemeFactory.RED.lightened(0.12), ThemeFactory.RED))
		button.add_theme_stylebox_override("pressed", _button_box(ThemeFactory.RED.darkened(0.15), ThemeFactory.RED))
		button.add_theme_stylebox_override("focus", _focus_box(ThemeFactory.CYAN))
		button.add_theme_color_override("font_color", ThemeFactory.INK)
		button.add_theme_color_override("font_hover_color", ThemeFactory.INK)
		button.add_theme_color_override("font_pressed_color", ThemeFactory.INK)
		button.add_theme_color_override("font_focus_color", ThemeFactory.INK)
	else:
		for state in ["normal", "hover", "pressed", "focus"]:
			button.remove_theme_stylebox_override(state)
		for key in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
			button.remove_theme_color_override(key)


func _button_box(bg: Color, border: Color) -> StyleBoxFlat:
	var s := _flat_box(bg, 10, border, 1)
	s.content_margin_left = 14
	s.content_margin_right = 14
	s.content_margin_top = 9
	s.content_margin_bottom = 9
	return s


func _focus_box(color: Color) -> StyleBoxFlat:
	var s := _flat_box(Color(0, 0, 0, 0), 10, color, 2)
	s.expand_margin_left = 1
	s.expand_margin_right = 1
	s.expand_margin_top = 1
	s.expand_margin_bottom = 1
	return s


# --------------------------------------------------------------------------
# Small helpers
# --------------------------------------------------------------------------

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
