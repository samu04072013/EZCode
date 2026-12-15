extends Control
## P2 - Lua code editor: script tabs, syntax-highlighted CodeEdit, inline
## help, autocomplete, find, a controller-first on-screen keyboard and an
## immediate-mode REPL. Loads inside the shell's content area.

const SCRIPT_TEMPLATE := "-- %s\n\n"
const OVERLAY_AC := &"ac"
const OVERLAY_PALETTE := &"palette"
const OVERLAY_SNIPPETS := &"snippets"
const OVERLAY_CONFIRM := &"confirm"

# --- script state ----------------------------------------------------------
var _tabs_row: HBoxContainer
var _tab_group: ButtonGroup
var _tab_buttons: Dictionary = {}
var _active_script := ""
var _dirty: Dictionary = {}
var _loading := false

# --- editor / chrome -------------------------------------------------------
var _editor: CodeEdit
var _file_label: Label
var _dirty_label: Label
var _help_strip: PanelContainer
var _help_sig: Label
var _help_line: Label
var _help_enabled := true
var _find_bar: HBoxContainer
var _find_field: LineEdit
var _find_count: Label

var _overlay: PanelContainer
var _overlay_title: Label
var _overlay_hint: Label
var _overlay_list: VBoxContainer
var _overlay_entries: Array = []
var _overlay_rows: Array = []
var _overlay_index := 0
var _overlay_mode := &"none"

var _prompt: PanelContainer
var _prompt_title: Label
var _prompt_field: LineEdit
var _prompt_submit: Callable

var _vk: VirtualKeyboard
var _vk_target: Control
var _vk_enter: Callable

var _immediate_body: VBoxContainer
var _immediate_input: LineEdit
var _immediate_output: Label
var _immediate_toggle: Button
var _repl := ReplModel.new()

var _status_pos: Label
var _status_sel: Label
var _status_file: Label
var _status_lua: Label


func _ready() -> void:
	theme = App.theme
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_build()
	_connect_app()
	_reload_project()
	_editor.grab_focus.call_deferred()
	var extra := String(App.debug_flags.get("extra", ""))
	match extra:
		"keyboard":
			_open_vk.call_deferred(_editor)
		"keyboard_lua":
			_open_vk.call_deferred(_editor)
			_vk.show_layer.call_deferred(3)
		"palette":
			_open_palette.call_deferred()
		"complete":
			_demo_complete.call_deferred()


# --------------------------------------------------------------------------
# Construction
# --------------------------------------------------------------------------

func _build() -> void:
	var root := VBoxContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 8)
	add_child(root)

	root.add_child(_build_tab_bar())
	root.add_child(_build_editor_card())
	root.add_child(_build_immediate())
	root.add_child(_build_status())

	_build_overlay()
	_build_prompt()
	_build_virtual_keyboard()


func _build_tab_bar() -> Control:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", StyleBoxEmpty.new())

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 8)
	margin.add_theme_constant_override("margin_right", 8)
	margin.add_theme_constant_override("margin_top", 2)
	margin.add_theme_constant_override("margin_bottom", 2)
	panel.add_child(margin)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	margin.add_child(row)

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size = Vector2(0, 36)
	row.add_child(scroll)

	_tabs_row = HBoxContainer.new()
	_tabs_row.add_theme_constant_override("separation", 4)
	scroll.add_child(_tabs_row)

	var new_btn := _ghost_button("+ New", "New script")
	new_btn.pressed.connect(_prompt_new_script)
	row.add_child(new_btn)
	var rename_btn := _ghost_button("Rename", "Rename the active script")
	rename_btn.pressed.connect(_prompt_rename_script)
	row.add_child(rename_btn)
	var del_btn := _ghost_button("Delete", "Delete the active script")
	del_btn.pressed.connect(_prompt_delete_script)
	row.add_child(del_btn)
	return panel


func _build_editor_card() -> Control:
	var card := PanelContainer.new()
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	card.add_theme_stylebox_override("panel", _surface_style(ThemeFactory.BG_DEEP, ThemeFactory.LINE_SOFT))

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	card.add_child(v)

	# Header: breadcrumb + quick actions --------------------------------------
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	v.add_child(header)

	_file_label = Label.new()
	_file_label.theme_type_variation = "Mono"
	_file_label.add_theme_color_override("font_color", ThemeFactory.MINT)
	_file_label.add_theme_font_size_override("font_size", 16)
	_file_label.text = "main.lua"
	header.add_child(_file_label)

	_dirty_label = Label.new()
	_dirty_label.text = "●"
	_dirty_label.add_theme_color_override("font_color", ThemeFactory.AMBER)
	_dirty_label.tooltip_text = "Unsaved changes"
	header.add_child(_dirty_label)

	var lang := Label.new()
	lang.text = "LUA 5.4"
	lang.theme_type_variation = "Badge"
	lang.add_theme_color_override("font_color", ThemeFactory.VIOLET)
	header.add_child(lang)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(spacer)

	var keys_btn := _ghost_button("Keys", "On-screen keyboard (Ctrl+K)")
	keys_btn.pressed.connect(func() -> void: _open_vk(_current_text_target()))
	header.add_child(keys_btn)
	var find_btn := _ghost_button("Find", "Find in script (Ctrl+F)")
	find_btn.pressed.connect(_toggle_find)
	header.add_child(find_btn)
	var help_btn := _ghost_button("Help", "Toggle inline help (F1)")
	help_btn.pressed.connect(_toggle_help)
	header.add_child(help_btn)

	var run_btn := Button.new()
	run_btn.theme_type_variation = "PrimaryButton"
	run_btn.text = "▶ Run"
	run_btn.tooltip_text = "Run the project (Y)"
	run_btn.pressed.connect(func() -> void: App.request_run())
	_apply_focus(run_btn)
	header.add_child(run_btn)

	# Find bar ---------------------------------------------------------------
	_find_bar = HBoxContainer.new()
	_find_bar.add_theme_constant_override("separation", 6)
	_find_bar.visible = false
	v.add_child(_find_bar)

	_find_field = LineEdit.new()
	_find_field.placeholder_text = "Find in script"
	_find_field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_find_field.custom_minimum_size = Vector2(180, 0)
	_find_field.text_submitted.connect(func(_t: String) -> void: _find_step(true))
	_find_bar.add_child(_find_field)

	_find_count = Label.new()
	_find_count.theme_type_variation = "Faint"
	_find_count.custom_minimum_size = Vector2(84, 0)
	_find_bar.add_child(_find_count)

	var prev_btn := _ghost_button("Prev", "Previous match")
	prev_btn.pressed.connect(func() -> void: _find_step(false))
	_find_bar.add_child(prev_btn)
	var next_btn := _ghost_button("Next", "Next match")
	next_btn.pressed.connect(func() -> void: _find_step(true))
	_find_bar.add_child(next_btn)
	var close_btn := _ghost_button("X", "Close find")
	close_btn.pressed.connect(func() -> void: _toggle_find())
	_find_bar.add_child(close_btn)

	# The editor -------------------------------------------------------------
	_editor = CodeEdit.new()
	_editor.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_editor.gutters_draw_line_numbers = true
	_editor.highlight_current_line = true
	_editor.auto_brace_completion_enabled = true
	_editor.auto_brace_completion_highlight_matching = true
	_editor.indent_size = 2
	_editor.indent_use_spaces = true
	_editor.indent_automatic = true
	_editor.wrap_mode = TextEdit.LINE_WRAPPING_NONE
	_editor.syntax_highlighter = LuaHighlighter.new()
	_editor.placeholder_text = "-- Write Lua here"
	_editor.use_custom_word_separators = true
	# Keep dots inside words so `math.abs` can be looked up as one token.
	_editor.custom_word_separators = " \t()[]{},;:+-*/%=<>~!&|^#@$\\\"'`"
	_editor.text_changed.connect(_on_editor_text_changed)
	_editor.caret_changed.connect(_on_caret_changed)
	# Readable at TV distance: 20 px mono with a little breathing room.
	_editor.add_theme_font_size_override("font_size", 20)
	_editor.add_theme_constant_override("line_spacing", 4)
	_editor.add_theme_stylebox_override("focus", _editor_focus_style())
	v.add_child(_editor)

	# Inline help strip ------------------------------------------------------
	_help_strip = PanelContainer.new()
	_help_strip.theme_type_variation = "Chip"
	_help_strip.visible = false
	v.add_child(_help_strip)
	var hh := HBoxContainer.new()
	hh.add_theme_constant_override("separation", 10)
	_help_strip.add_child(hh)
	_help_sig = Label.new()
	_help_sig.theme_type_variation = "Mono"
	_help_sig.add_theme_font_size_override("font_size", 15)
	_help_sig.add_theme_color_override("font_color", ThemeFactory.AMBER)
	hh.add_child(_help_sig)
	_help_line = Label.new()
	_help_line.theme_type_variation = "Dim"
	_help_line.add_theme_font_size_override("font_size", 14)
	_help_line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_help_line.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	hh.add_child(_help_line)
	var help_key := Label.new()
	help_key.text = "F1"
	help_key.theme_type_variation = "Badge"
	hh.add_child(help_key)
	return card


func _build_immediate() -> Control:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _footer_style())
	panel.size_flags_vertical = Control.SIZE_SHRINK_END

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	panel.add_child(v)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	v.add_child(head)

	_immediate_toggle = Button.new()
	_immediate_toggle.theme_type_variation = "GhostButton"
	_immediate_toggle.text = "▾ Immediate"
	_immediate_toggle.tooltip_text = "Collapse / expand the immediate REPL (Ctrl+I)"
	_immediate_toggle.pressed.connect(_toggle_immediate)
	head.add_child(_immediate_toggle)

	var hint := Label.new()
	hint.text = "runs in the same Lua VM as the game"
	hint.theme_type_variation = "Faint"
	hint.add_theme_font_size_override("font_size", 13)
	head.add_child(hint)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(spacer)

	_immediate_output = Label.new()
	_immediate_output.theme_type_variation = "Faint"
	_immediate_output.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_immediate_output.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_immediate_output.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	head.add_child(_immediate_output)

	_immediate_body = VBoxContainer.new()
	v.add_child(_immediate_body)

	var input_row := HBoxContainer.new()
	input_row.add_theme_constant_override("separation", 8)
	_immediate_body.add_child(input_row)

	var caret := Label.new()
	caret.text = ">"
	caret.theme_type_variation = "Mono"
	caret.add_theme_color_override("font_color", ThemeFactory.MINT)
	input_row.add_child(caret)

	_immediate_input = LineEdit.new()
	_immediate_input.placeholder_text = "print(\"hello\")"
	_immediate_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_immediate_input.add_theme_font_size_override("font_size", 16)
	_immediate_input.text_submitted.connect(func(t: String) -> void: _run_immediate(t))
	_immediate_input.gui_input.connect(_on_immediate_gui_input)
	input_row.add_child(_immediate_input)

	var run := Button.new()
	run.theme_type_variation = "GhostButton"
	run.text = "Run"
	run.tooltip_text = "Run the snippet"
	run.pressed.connect(_submit_immediate)
	_apply_focus(run)
	input_row.add_child(run)
	return panel


func _build_status() -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)

	_status_pos = _status_label("Ln 1, Col 1")
	row.add_child(_status_pos)
	_status_sel = _status_label("No selection")
	row.add_child(_status_sel)
	_status_file = _status_label("main.lua")
	row.add_child(_status_file)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)

	_status_lua = _status_label("Lua ready")
	row.add_child(_status_lua)

	var hint := _status_label("A Keys · X Menu · Y Run · F1 Help")
	row.add_child(hint)
	return row


func _status_label(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.theme_type_variation = "Dim"
	l.add_theme_font_size_override("font_size", 13)
	return l


func _build_overlay() -> void:
	_overlay = PanelContainer.new()
	_overlay.theme_type_variation = "Raised"
	var box := StyleBoxFlat.new()
	box.bg_color = ThemeFactory.PANEL_3
	box.set_corner_radius_all(12)
	box.set_border_width_all(1)
	box.border_color = ThemeFactory.LINE
	box.content_margin_left = 14
	box.content_margin_right = 14
	box.content_margin_top = 10
	box.content_margin_bottom = 10
	box.shadow_color = Color(0, 0, 0, 0.45)
	box.shadow_size = 10
	_overlay.add_theme_stylebox_override("panel", box)
	_overlay.visible = false
	_overlay.z_index = 30
	_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_overlay)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	_overlay.add_child(v)

	var head := HBoxContainer.new()
	v.add_child(head)
	_overlay_title = Label.new()
	_overlay_title.theme_type_variation = "Badge"
	_overlay_title.add_theme_color_override("font_color", ThemeFactory.MINT)
	_overlay_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_overlay_title)
	_overlay_hint = Label.new()
	_overlay_hint.text = "A choose · B close"
	_overlay_hint.theme_type_variation = "Faint"
	_overlay_hint.add_theme_font_size_override("font_size", 12)
	head.add_child(_overlay_hint)

	_overlay_list = VBoxContainer.new()
	_overlay_list.add_theme_constant_override("separation", 2)
	v.add_child(_overlay_list)


func _build_prompt() -> void:
	_prompt = PanelContainer.new()
	_prompt.add_theme_stylebox_override("panel", _surface_style(ThemeFactory.PANEL_3, ThemeFactory.LINE))
	_prompt.visible = false
	_prompt.z_index = 32
	_prompt.custom_minimum_size = Vector2(460, 0)
	add_child(_prompt)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	_prompt.add_child(v)

	_prompt_title = Label.new()
	_prompt_title.theme_type_variation = "H2"
	_prompt_title.add_theme_font_size_override("font_size", 19)
	v.add_child(_prompt_title)

	_prompt_field = LineEdit.new()
	_prompt_field.text_submitted.connect(func(_t: String) -> void: _commit_prompt())
	v.add_child(_prompt_field)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	v.add_child(row)
	var ok := Button.new()
	ok.theme_type_variation = "PrimaryButton"
	ok.text = "OK"
	ok.pressed.connect(_commit_prompt)
	_apply_focus(ok)
	row.add_child(ok)
	var keys := Button.new()
	keys.theme_type_variation = "GhostButton"
	keys.text = "Keys"
	keys.pressed.connect(func() -> void: _open_vk(_prompt_field, _commit_prompt))
	_apply_focus(keys)
	row.add_child(keys)
	var cancel := Button.new()
	cancel.theme_type_variation = "GhostButton"
	cancel.text = "Cancel"
	cancel.pressed.connect(_close_prompt)
	_apply_focus(cancel)
	row.add_child(cancel)


func _build_virtual_keyboard() -> void:
	_vk = VirtualKeyboard.new()
	add_child(_vk)
	_vk.typed.connect(_vk_insert_text)
	_vk.action_pressed.connect(_vk_action)
	_vk.snippet_picked.connect(_vk_insert_snippet)
	_vk.closed.connect(_on_vk_closed)


func _ghost_button(text: String, tooltip := "") -> Button:
	var b := Button.new()
	b.theme_type_variation = "GhostButton"
	b.text = text
	b.tooltip_text = tooltip
	b.focus_mode = Control.FOCUS_ALL
	_apply_focus(b)
	return b


## One focus ring for every interactive control in the view: 2 px cyan.
func _apply_focus(btn: Button) -> void:
	btn.add_theme_stylebox_override("focus", _ring_style(2))


func _ring_style(width: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.draw_center = false
	s.set_corner_radius_all(9)
	s.set_border_width_all(width)
	s.border_color = ThemeFactory.CYAN
	s.expand_margin_left = 1
	s.expand_margin_right = 1
	s.expand_margin_top = 1
	s.expand_margin_bottom = 1
	return s


func _editor_focus_style() -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = ThemeFactory.BG_DEEP
	s.set_corner_radius_all(10)
	s.set_border_width_all(1)
	s.border_color = ThemeFactory.CYAN
	return s


func _surface_style(bg: Color, border: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(12)
	s.set_border_width_all(1)
	s.border_color = border
	s.content_margin_left = 14
	s.content_margin_right = 14
	s.content_margin_top = 10
	s.content_margin_bottom = 10
	return s


## Footer layer for the immediate REPL: one tone above the code surface,
## separated by a single top rule instead of another full panel.
func _footer_style() -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = ThemeFactory.PANEL
	s.set_corner_radius_all(10)
	s.border_width_top = 1
	s.border_color = ThemeFactory.LINE_SOFT
	s.content_margin_left = 12
	s.content_margin_right = 12
	s.content_margin_top = 8
	s.content_margin_bottom = 8
	return s


# --------------------------------------------------------------------------
# App wiring
# --------------------------------------------------------------------------

func _connect_app() -> void:
	App.project_changed.connect(_reload_project)
	App.project_loaded.connect(func(_p: String) -> void: _reload_project())
	App.project_saved.connect(func(_p: String) -> void:
		_dirty.clear()
		_refresh_tab_labels()
		_update_file_header())
	App.toast_requested.connect(func(_t: String) -> void: pass)


func _reload_project() -> void:
	if App.project == null:
		return
	if App.project.scripts.is_empty():
		App.project.scripts["main.lua"] = "-- main.lua\n"
	_refresh_tabs()
	var names: Array = App.project.script_names()
	var keep := _active_script
	if not names.has(keep):
		keep = String(names[0])
		if names.has(App.project.entry_script):
			keep = App.project.entry_script
	_open_script(String(keep), true)


# --------------------------------------------------------------------------
# Scripts
# --------------------------------------------------------------------------

func _refresh_tabs() -> void:
	for child in _tabs_row.get_children():
		_tabs_row.remove_child(child)
		child.queue_free()
	_tab_buttons.clear()
	_tab_group = ButtonGroup.new()
	var names: Array = App.project.script_names()
	# Entry script first, then the rest alphabetically.
	if names.has(App.project.entry_script):
		names.erase(App.project.entry_script)
		names.insert(0, App.project.entry_script)
	for name in names:
		var b := Button.new()
		b.theme_type_variation = "TabButton"
		b.toggle_mode = true
		b.button_group = _tab_group
		b.focus_mode = Control.FOCUS_ALL
		b.text = _tab_text(String(name))
		b.tooltip_text = String(name)
		b.custom_minimum_size = Vector2(110, 0)
		b.add_theme_font_size_override("font_size", 15)
		b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		_apply_focus(b)
		b.pressed.connect(func() -> void: _open_script(String(name)))
		_tabs_row.add_child(b)
		_tab_buttons[name] = b
	_refresh_tab_labels()


func _tab_text(name: String) -> String:
	var dot := " ●" if _dirty.get(name, false) else ""
	return name.get_file() + dot


func _refresh_tab_labels() -> void:
	for name in _tab_buttons:
		var b: Button = _tab_buttons[name]
		b.text = _tab_text(String(name))
		b.set_pressed_no_signal(String(name) == _active_script)


func _open_script(name: String, force := false) -> void:
	if not force and name == _active_script:
		return
	if not App.project.scripts.has(name):
		return
	_active_script = name
	_loading = true
	_editor.text = String(App.project.scripts[name])
	_editor.clear_undo_history()
	_editor.set_caret_line(0)
	_editor.set_caret_column(0)
	_editor.scroll_vertical = 0
	_loading = false
	_update_file_header()
	_refresh_tab_labels()
	_update_status()
	_update_help()
	_close_overlay()
	_editor.grab_focus()


func _update_file_header() -> void:
	if _file_label == null:
		return
	_file_label.text = _active_script if _active_script != "" else "no script"
	_dirty_label.visible = bool(_dirty.get(_active_script, false))


func _on_editor_text_changed() -> void:
	if _loading or _active_script == "":
		return
	App.project.scripts[_active_script] = _editor.text
	_dirty[_active_script] = true
	_refresh_tab_labels()
	_update_file_header()
	_update_status()
	_update_help()
	_refresh_autocomplete()


func _prompt_new_script() -> void:
	var n := 1
	while App.project.scripts.has("script_%d.lua" % n):
		n += 1
	_open_prompt("New script", "script_%d.lua" % n, _create_script, false)


func _create_script(name: String) -> void:
	var clean := _clean_script_name(name)
	if clean == "":
		App.toast("Script name cannot be empty")
		return
	if App.project.scripts.has(clean):
		App.toast("%s already exists" % clean)
		return
	App.project.scripts[clean] = SCRIPT_TEMPLATE % clean
	_refresh_tabs()
	_open_script(clean, true)
	App.toast("Created %s" % clean)


func _prompt_rename_script() -> void:
	if _active_script == "":
		return
	_open_prompt("Rename script", _active_script, _rename_script, false)


func _rename_script(name: String) -> void:
	var clean := _clean_script_name(name)
	if clean == "" or clean == _active_script:
		return
	if App.project.scripts.has(clean):
		App.toast("%s already exists" % clean)
		return
	var old := _active_script
	App.project.scripts[clean] = App.project.scripts[old]
	App.project.scripts.erase(old)
	if App.project.entry_script == old:
		App.project.entry_script = clean
	if _dirty.has(old):
		_dirty[clean] = _dirty[old]
		_dirty.erase(old)
	_active_script = clean
	_refresh_tabs()
	_open_script(clean, true)
	App.toast("Renamed to %s" % clean)


func _prompt_delete_script() -> void:
	if _active_script == "":
		return
	if App.project.scripts.size() <= 1:
		App.toast("Keep at least one script")
		return
	var target := _active_script
	var entries := [
		{"label": "Delete %s" % target, "kind": "danger", "detail": "This cannot be undone",
			"action": func() -> void: _delete_script(target)},
		{"label": "Cancel", "kind": "cmd", "detail": "", "action": func() -> void: pass},
	]
	_show_overlay(OVERLAY_CONFIRM, "DELETE SCRIPT?", entries, Vector2(32, 64))


func _delete_script(name: String) -> void:
	if not App.project.scripts.has(name):
		return
	App.project.scripts.erase(name)
	_dirty.erase(name)
	if App.project.entry_script == name:
		var names: Array = App.project.script_names()
		App.project.entry_script = String(names[0]) if not names.is_empty() else "main.lua"
	if _active_script == name:
		_active_script = ""
	_refresh_tabs()
	var names2: Array = App.project.script_names()
	if not names2.is_empty():
		_open_script(String(names2[0]), true)
	App.toast("Deleted %s" % name)


func _clean_script_name(name: String) -> String:
	var clean := name.strip_edges().replace(" ", "_")
	if clean == "":
		return ""
	if not clean.ends_with(".lua"):
		clean += ".lua"
	return clean


func _cycle_script(delta: int) -> void:
	var names: Array = App.project.script_names()
	if names.size() <= 1:
		return
	var idx := names.find(_active_script)
	_open_script(String(names[wrapi(idx + delta, 0, names.size())]))


# --------------------------------------------------------------------------
# Editor state
# --------------------------------------------------------------------------

func _on_caret_changed() -> void:
	_update_status()
	_update_help()
	_refresh_autocomplete()


func _update_status() -> void:
	if _status_pos == null:
		return
	_status_pos.text = "Ln %d, Col %d" % [_editor.get_caret_line() + 1, _editor.get_caret_column() + 1]
	var selected := _editor.get_selected_text().length() if _editor.has_selection() else 0
	_status_sel.text = "%d selected" % selected if selected > 0 else "No selection"
	_status_file.text = _active_script
	_update_lua_status()


func _update_lua_status() -> void:
	if _status_lua == null:
		return
	var ready := App.lua != null and App.lua.is_available()
	_status_lua.text = "Lua ready" if ready else "Lua offline"
	_status_lua.add_theme_color_override("font_color", ThemeFactory.MINT if ready else ThemeFactory.AMBER)
	if _immediate_output != null and _immediate_output.text == "":
		_immediate_output.text = "ready" if ready else "Lua runtime not installed"
		_immediate_output.add_theme_color_override("font_color", ThemeFactory.TEXT_FAINT)


func _update_help() -> void:
	if _help_strip == null:
		return
	var word := LuaHelp.word_at(_editor.get_line(_editor.get_caret_line()), _editor.get_caret_column())
	var entry := LuaHelp.lookup(word)
	if not _help_enabled or entry.is_empty():
		_help_strip.visible = false
		return
	_help_strip.visible = true
	_help_sig.text = String(entry.get("sig", word))
	_help_line.text = String(entry.get("line", ""))


func _toggle_help() -> void:
	_help_enabled = not _help_enabled
	_update_help()
	App.toast("Inline help %s" % ("on" if _help_enabled else "off"))


# --------------------------------------------------------------------------
# Autocomplete / overlay
# --------------------------------------------------------------------------

func _refresh_autocomplete() -> void:
	if _overlay_mode != &"none" and _overlay_mode != OVERLAY_AC:
		return
	if _vk != null and _vk.visible:
		return
	if not _editor.has_focus():
		return
	var line := _editor.get_line(_editor.get_caret_line())
	var prefix := LuaSuggestions.prefix_at(line, _editor.get_caret_column())
	if prefix.length() < 1:
		_close_overlay()
		return
	var entries := LuaSuggestions.build(prefix, App.project.scripts, [], 8)
	if entries.is_empty():
		_close_overlay()
		return
	_show_overlay(OVERLAY_AC, "COMPLETE · " + prefix.to_upper(), entries, _caret_overlay_pos(), 380)


func _force_autocomplete() -> void:
	if not _editor.has_focus():
		return
	var line := _editor.get_line(_editor.get_caret_line())
	var prefix := LuaSuggestions.prefix_at(line, _editor.get_caret_column())
	var entries := LuaSuggestions.build(prefix, App.project.scripts, [], 14)
	if entries.is_empty():
		return
	_show_overlay(OVERLAY_AC, "COMPLETE" if prefix == "" else "COMPLETE · " + prefix.to_upper(),
		entries, _caret_overlay_pos(), 380)


func _caret_overlay_pos() -> Vector2:
	var p := _editor.global_position + _editor.get_caret_draw_pos() - global_position
	return Vector2(p.x, p.y + 24)


## Screenshot hook (--extra=complete): park the caret after the first
## letter of the first print call and open the completion popup.
func _demo_complete() -> void:
	var idx := _editor.text.find("print")
	if idx < 0:
		return
	var before := _editor.text.substr(0, idx + 1)
	var line := before.count("\n")
	var col := before.length() - before.rfind("\n") - 1
	_editor.set_caret_line(line)
	_editor.set_caret_column(col)
	_editor.grab_focus()
	_force_autocomplete()


func _show_overlay(mode: StringName, title: String, entries: Array, pos: Vector2, width := 470) -> void:
	_overlay_mode = mode
	_overlay_entries = entries
	_overlay_index = 0
	_overlay_title.text = title
	_overlay_hint.text = "↑↓ select · A choose · B close" if mode != OVERLAY_AC else "↑↓ select · A accept · B close"
	_overlay.custom_minimum_size = Vector2(width, 0)
	_rebuild_overlay_rows()
	_overlay.visible = true
	_overlay.reset_size()
	var x := clampf(pos.x, 8.0, maxf(8.0, size.x - _overlay.size.x - 8.0))
	var y := clampf(pos.y, 8.0, maxf(8.0, size.y - _overlay.size.y - 8.0))
	_overlay.position = Vector2(x, y)
	if mode != OVERLAY_AC:
		_editor.editable = false


func _rebuild_overlay_rows() -> void:
	for child in _overlay_list.get_children():
		_overlay_list.remove_child(child)
		child.queue_free()
	_overlay_rows.clear()
	for i in _overlay_entries.size():
		var entry: Dictionary = _overlay_entries[i]
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(0, 29)
		b.pressed.connect(_activate_overlay_entry.bind(i))
		b.add_theme_stylebox_override("normal", _row_style(false))
		b.add_theme_stylebox_override("hover", _row_style(true))
		b.add_theme_stylebox_override("pressed", _row_style(true))
		_overlay_list.add_child(b)

		var margin := MarginContainer.new()
		margin.set_anchors_preset(Control.PRESET_FULL_RECT)
		margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
		margin.add_theme_constant_override("margin_left", 10)
		margin.add_theme_constant_override("margin_right", 10)
		b.add_child(margin)

		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 8)
		h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		margin.add_child(h)

		var meta := _kind_meta(String(entry.get("kind", "")))
		var chip := Label.new()
		chip.text = String(meta["tag"])
		chip.add_theme_color_override("font_color", meta["color"])
		chip.add_theme_font_size_override("font_size", 12)
		chip.custom_minimum_size = Vector2(40, 0)
		chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		h.add_child(chip)

		var label := Label.new()
		label.text = String(entry.get("label", ""))
		label.add_theme_font_size_override("font_size", 16)
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		h.add_child(label)

		var detail := Label.new()
		detail.text = String(entry.get("detail", ""))
		detail.theme_type_variation = "Dim"
		detail.add_theme_font_size_override("font_size", 13)
		detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		detail.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		detail.mouse_filter = Control.MOUSE_FILTER_IGNORE
		h.add_child(detail)
		_overlay_rows.append(b)
	_update_overlay_selection()


func _row_style(selected: bool) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = Color(0.14, 0.19, 0.29, 1.0) if selected else Color(0, 0, 0, 0)
	s.set_corner_radius_all(6)
	if selected:
		s.border_width_left = 3
		s.border_color = ThemeFactory.MINT
	return s


func _kind_meta(kind: String) -> Dictionary:
	match kind:
		"api":
			return {"tag": "API", "color": ThemeFactory.AMBER}
		"function":
			return {"tag": "FN", "color": ThemeFactory.MINT}
		"keyword":
			return {"tag": "KW", "color": ThemeFactory.VIOLET}
		"builtin":
			return {"tag": "LIB", "color": ThemeFactory.CYAN}
		"snippet":
			return {"tag": "SNIP", "color": ThemeFactory.PINK}
		"cmd":
			return {"tag": "CMD", "color": ThemeFactory.MINT}
		"file":
			return {"tag": "FILE", "color": ThemeFactory.CYAN}
		"danger":
			return {"tag": "DEL", "color": ThemeFactory.RED}
	return {"tag": "·", "color": ThemeFactory.TEXT_FAINT}


func _update_overlay_selection() -> void:
	for i in _overlay_rows.size():
		var b: Button = _overlay_rows[i]
		b.add_theme_stylebox_override("normal", _row_style(i == _overlay_index))


func _move_overlay(delta: int) -> void:
	if _overlay_entries.is_empty():
		return
	_overlay_index = wrapi(_overlay_index + delta, 0, _overlay_entries.size())
	_update_overlay_selection()


func _activate_overlay() -> void:
	_activate_overlay_entry(_overlay_index)


func _activate_overlay_entry(index: int) -> void:
	if index < 0 or index >= _overlay_entries.size():
		return
	var entry: Dictionary = _overlay_entries[index]
	var mode := _overlay_mode
	_close_overlay()
	if mode == OVERLAY_AC:
		_accept_completion(entry)
	else:
		var action: Variant = entry.get("action")
		if action is Callable and (action as Callable).is_valid():
			(action as Callable).call()


func _close_overlay() -> void:
	if _overlay == null:
		return
	_overlay.visible = false
	_overlay_mode = &"none"
	_overlay_entries = []
	_editor.editable = true


func _accept_completion(entry: Dictionary) -> void:
	var line := _editor.get_line(_editor.get_caret_line())
	var col := _editor.get_caret_column()
	var range := LuaSuggestions.word_range(line, col)
	var label := String(entry.get("label", ""))
	if label == "":
		return
	var after := line.substr(range.y)
	var insert := label
	var back := 0
	if bool(entry.get("callable", false)) and not after.begins_with("("):
		insert += "()"
		back = 1
	var line_idx := _editor.get_caret_line()
	_editor.begin_complex_operation()
	_editor.remove_text(line_idx, range.x, line_idx, range.y)
	_editor.insert_text(insert, line_idx, range.x)
	_editor.set_caret_column(range.x + insert.length() - back)
	_editor.end_complex_operation()
	_editor.grab_focus()


func _open_palette() -> void:
	var entries := [
		{"label": "Complete word", "kind": "cmd", "detail": "Ctrl+Space",
			"action": _force_autocomplete},
		{"label": "Find in script", "kind": "cmd", "detail": "Ctrl+F",
			"action": _toggle_find},
		{"label": "On-screen keyboard", "kind": "cmd", "detail": "Ctrl+K",
			"action": func() -> void: _open_vk(_current_text_target())},
		{"label": "Insert snippet", "kind": "cmd", "detail": "",
			"action": _open_snippet_menu},
		{"label": "Toggle inline help", "kind": "cmd", "detail": "F1",
			"action": _toggle_help},
		{"label": "Toggle immediate", "kind": "cmd", "detail": "Ctrl+I",
			"action": _toggle_immediate},
		{"label": "Next script", "kind": "file", "detail": "Ctrl+Tab",
			"action": func() -> void: _cycle_script(1)},
		{"label": "Previous script", "kind": "file", "detail": "Ctrl+Shift+Tab",
			"action": func() -> void: _cycle_script(-1)},
		{"label": "New script", "kind": "file", "detail": "",
			"action": _prompt_new_script},
		{"label": "Rename script", "kind": "file", "detail": "",
			"action": _prompt_rename_script},
		{"label": "Delete script", "kind": "file", "detail": "",
			"action": _prompt_delete_script},
		{"label": "Run project", "kind": "cmd", "detail": "Y",
			"action": func() -> void: App.request_run()},
	]
	_show_overlay(OVERLAY_PALETTE, "COMMAND MENU", entries, Vector2(32, 64))


func _open_snippet_menu() -> void:
	var names := ["function", "if", "for", "while", "local", "print", "return"]
	var entries := []
	for name in names:
		var code := String(LuaSuggestions.SNIPPETS.get(name, ""))
		entries.append({
			"label": name, "kind": "snippet", "detail": code.replace("\n", "  "),
			"action": func() -> void: _insert_snippet(code),
		})
	_show_overlay(OVERLAY_SNIPPETS, "INSERT SNIPPET", entries, Vector2(32, 64))


func _insert_snippet(code: String) -> void:
	var marker := code.find("$")
	var text := code.replace("$", "")
	_editor.insert_text_at_caret(text)
	if marker >= 0:
		_editor.set_caret_column(_editor.get_caret_column() - (text.length() - marker))
	_editor.grab_focus()


# --------------------------------------------------------------------------
# Find
# --------------------------------------------------------------------------

func _toggle_find() -> void:
	var show := not _find_bar.visible
	_find_bar.visible = show
	if show:
		_find_field.grab_focus()
		_find_field.select_all()
		_update_find_count()
	else:
		_editor.grab_focus()


func _update_find_count() -> void:
	var needle := _find_field.text
	if needle == "":
		_find_count.text = ""
		return
	var total := _editor.text.count(needle)
	_find_count.text = "%d match%s" % [total, "" if total == 1 else "es"]


func _find_step(forward: bool) -> void:
	var needle := _find_field.text
	if needle == "":
		return
	var from_line := _editor.get_caret_line()
	var from_col := _editor.get_caret_column()
	var flags := 0
	if forward:
		from_col += 1
	else:
		flags |= TextEdit.SEARCH_BACKWARDS
		if _editor.has_selection():
			from_line = _editor.get_selection_from_line()
			from_col = _editor.get_selection_from_column() - 1
		else:
			from_col -= 1
		if from_col < 0:
			from_line -= 1
			if from_line >= 0:
				from_col = _editor.get_line(from_line).length()
	var res := _editor.search(needle, flags, from_line, maxi(from_col, 0))
	if res == Vector2i(-1, -1):
		if forward:
			res = _editor.search(needle, flags, 0, 0)
		else:
			var last := _editor.get_line_count() - 1
			res = _editor.search(needle, flags, last, _editor.get_line(last).length())
	if res == Vector2i(-1, -1):
		_find_count.text = "no match"
		return
	_editor.deselect()
	_editor.set_caret_line(res.x)
	_editor.set_caret_column(res.y)
	_editor.select(res.x, res.y, res.x, res.y + needle.length())
	_editor.center_viewport_to_caret()
	_update_find_count()


# --------------------------------------------------------------------------
# Immediate mode
# --------------------------------------------------------------------------

func _toggle_immediate() -> void:
	var show := not _immediate_body.visible
	_immediate_body.visible = show
	_immediate_toggle.text = "▾ Immediate" if show else "▸ Immediate"


func _submit_immediate() -> void:
	_run_immediate(_immediate_input.text)


func _run_immediate(src: String) -> void:
	if src.strip_edges() == "":
		return
	_repl.remember(src)
	var result: Dictionary
	if App.lua == null:
		result = {"ok": false, "error": "Lua runtime not installed", "output": []}
	else:
		result = App.lua.run_source(src, "immediate.lua")
	var fmt := ReplModel.format_result(result)
	_immediate_output.text = "▶ " + String(fmt["text"])
	_immediate_output.add_theme_color_override("font_color",
		ThemeFactory.MINT if bool(fmt["ok"]) else ThemeFactory.RED)
	_immediate_input.clear()
	_repl.reset_cursor()


func _on_immediate_gui_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_up"):
		var t := _repl.prev()
		if t != "":
			_immediate_input.text = t
			_immediate_input.set_caret_column(t.length())
		_immediate_input.accept_event()
	elif event.is_action_pressed("ui_down"):
		_immediate_input.text = _repl.next()
		_immediate_input.set_caret_column(_immediate_input.text.length())
		_immediate_input.accept_event()


# --------------------------------------------------------------------------
# Prompt
# --------------------------------------------------------------------------

func _open_prompt(title: String, initial: String, submit: Callable, open_keys := true) -> void:
	_prompt_title.text = title
	_prompt_field.text = initial
	_prompt_submit = submit
	_prompt.visible = true
	_prompt.reset_size()
	_prompt.position = Vector2(maxf(8.0, (size.x - _prompt.size.x) * 0.5), 90)
	_prompt_field.grab_focus()
	_prompt_field.select_all()
	if open_keys:
		_open_vk(_prompt_field, _commit_prompt)


func _close_prompt() -> void:
	_prompt.visible = false
	_prompt_submit = Callable()
	if _vk != null and _vk.visible and _vk_target == _prompt_field:
		_vk.close()
	_editor.grab_focus()


func _commit_prompt() -> void:
	if not _prompt.visible:
		return
	var text := _prompt_field.text
	var submit := _prompt_submit
	_close_prompt()
	if submit.is_valid():
		submit.call(text)


# --------------------------------------------------------------------------
# Virtual keyboard
# --------------------------------------------------------------------------

func _current_text_target() -> Control:
	if _prompt.visible and _prompt_field.has_focus():
		return _prompt_field
	if _find_bar.visible and _find_field.has_focus():
		return _find_field
	if _immediate_input != null and _immediate_input.has_focus():
		return _immediate_input
	return _editor


func _open_vk(target: Control, on_enter: Callable = Callable()) -> void:
	_vk_target = target
	_vk_enter = on_enter
	if not _vk_enter.is_valid():
		if target == _prompt_field:
			_vk_enter = _commit_prompt
		elif target == _find_field:
			_vk_enter = func() -> void: _find_step(true)
		elif target == _immediate_input:
			_vk_enter = _submit_immediate
	_vk.open(_active_script if target == _editor else "text")
	_update_vk_suggestions()


func _on_vk_closed() -> void:
	if _vk_target != null and is_instance_valid(_vk_target):
		_vk_target.grab_focus()
	_vk_target = null
	_vk_enter = Callable()
	_refresh_autocomplete()


func _update_vk_suggestions() -> void:
	if _vk == null or _vk_target == null:
		return
	var words: Array = []
	var context := ""
	if _vk_target is CodeEdit:
		var ce := _vk_target as CodeEdit
		var line := ce.get_line(ce.get_caret_line())
		var prefix := LuaSuggestions.prefix_at(line, ce.get_caret_column())
		if prefix != "":
			context = prefix
			for e in LuaSuggestions.build(prefix, App.project.scripts, [], 8):
				words.append(String(e["label"]))
		else:
			words = LuaSuggestions.buffer_words(ce.text, 7)
	elif _vk_target is LineEdit:
		var le := _vk_target as LineEdit
		var prefix2 := LuaSuggestions.prefix_at(le.text, le.caret_column)
		if prefix2 != "":
			context = prefix2
			for e in LuaSuggestions.build(prefix2, App.project.scripts, [], 8):
				words.append(String(e["label"]))
	_vk.set_suggestions(words, context)


func _vk_insert_text(text: String) -> void:
	if _vk_target is CodeEdit:
		(_vk_target as CodeEdit).insert_text_at_caret(text)
	elif _vk_target is LineEdit:
		(_vk_target as LineEdit).insert_text_at_caret(text)
	_update_vk_suggestions()


func _vk_action(action: StringName) -> void:
	match action:
		&"space":
			_vk_insert_text(" ")
		&"backspace":
			if _vk_target is CodeEdit:
				(_vk_target as CodeEdit).backspace()
			elif _vk_target is LineEdit:
				var le := _vk_target as LineEdit
				if le.caret_column > 0:
					le.delete_text(le.caret_column - 1, le.caret_column)
			_update_vk_suggestions()
		&"enter":
			if _vk_enter.is_valid():
				_vk_enter.call()
			elif _vk_target is CodeEdit:
				_insert_newline()
			_update_vk_suggestions()
		&"tab":
			if _vk_target is CodeEdit:
				_vk_insert_text("  ")


func _vk_insert_snippet(code: String) -> void:
	var text := code.replace("$", "")
	var marker := code.find("$")
	if _vk_target is CodeEdit:
		var ce := _vk_target as CodeEdit
		var indent := _line_indent(ce.get_line(ce.get_caret_line()))
		var out := ""
		var marker_pos := -1
		for i in text.length():
			var ch := text[i]
			if ch == "$":
				continue
			if ch == "\n":
				out += "\n" + indent
			else:
				out += ch
		# Recompute the marker in the indented output.
		if marker >= 0:
			var before := text.substr(0, marker)
			var lines := before.split("\n")
			marker_pos = before.length() + (lines.size() - 1) * indent.length()
		ce.insert_text_at_caret(out)
		if marker_pos >= 0:
			ce.set_caret_column(ce.get_caret_column() - (out.length() - marker_pos))
	elif _vk_target is LineEdit:
		(_vk_target as LineEdit).insert_text_at_caret(text)


func _insert_newline() -> void:
	var line := _editor.get_line(_editor.get_caret_line())
	var indent := _line_indent(line)
	var before := line.substr(0, _editor.get_caret_column()).strip_edges()
	if before.ends_with("then") or before.ends_with("do") or before.ends_with("function") \
			or before.ends_with("else") or before.ends_with("repeat"):
		indent += "  "
	_editor.insert_text_at_caret("\n" + indent)


func _line_indent(line: String) -> String:
	var i := 0
	while i < line.length() and (line[i] == " " or line[i] == "\t"):
		i += 1
	return line.substr(0, i)


# --------------------------------------------------------------------------
# Input
# --------------------------------------------------------------------------

func _input(event: InputEvent) -> void:
	if _vk != null and _vk.visible:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if _handle_shortcut(event as InputEventKey):
			get_viewport().set_input_as_handled()
		return
	if _overlay_mode != &"none":
		if event.is_action_pressed("ui_down") or event.is_action_pressed("ui_right"):
			_move_overlay(1)
			get_viewport().set_input_as_handled()
		elif event.is_action_pressed("ui_up") or event.is_action_pressed("ui_left"):
			_move_overlay(-1)
			get_viewport().set_input_as_handled()
		elif event.is_action_pressed("ui_accept"):
			_activate_overlay()
			get_viewport().set_input_as_handled()
		elif event.is_action_pressed("ui_cancel"):
			_close_overlay()
			get_viewport().set_input_as_handled()
		return
	if _prompt.visible:
		if event.is_action_pressed("ui_cancel"):
			_close_prompt()
			get_viewport().set_input_as_handled()
		return
	if not _editor.has_focus() or not _is_joypad(event):
		return
	if event.is_action_pressed("ui_accept"):
		_open_vk(_editor)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("btn_tools"):
		_open_palette()
		get_viewport().set_input_as_handled()


func _handle_shortcut(k: InputEventKey) -> bool:
	var code := k.keycode
	var ctrl := k.ctrl_pressed
	if code == KEY_F1:
		_toggle_help()
		return true
	if ctrl and code == KEY_F:
		_toggle_find()
		return true
	if ctrl and code == KEY_SPACE:
		_force_autocomplete()
		return true
	if ctrl and code == KEY_K:
		_open_vk(_current_text_target())
		return true
	if ctrl and code == KEY_I:
		_toggle_immediate()
		return true
	if ctrl and code == KEY_P:
		_open_palette()
		return true
	if ctrl and code == KEY_TAB:
		_cycle_script(-1 if k.shift_pressed else 1)
		return true
	if code == KEY_ESCAPE:
		if _overlay_mode != &"none":
			_close_overlay()
			return true
		if _find_bar.visible:
			_toggle_find()
			return true
		if _prompt.visible:
			_close_prompt()
			return true
	return false


func _is_joypad(event: InputEvent) -> bool:
	return event is InputEventJoypadButton or event is InputEventJoypadMotion
