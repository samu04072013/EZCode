extends Control
## P3 - visual logic graph editor.
##
## Layout: toolbar (graph selector + canvas actions), GraphEdit canvas,
## inspector + live Lua preview on the right (or the execution trace panel),
## a validation strip, a quick-add palette and controller-friendly dialogs.
##
## Trace mode simulates the graph in GDScript (no Lua runtime): steps are
## revealed one at a time, the current node is highlighted, inline badges show
## last values and a linear list shows what ran / what happens next.
##
## Controller: d-pad navigates controls, A opens the palette on the canvas,
## B closes/deselects, X deletes the selected node (with confirm), L/R cycle
## between canvas / inspector / preview. Mouse and keyboard do the same.

const SIDE_WIDTH := 330
const PALETTE_SIZE := Vector2(600, 460)
const NODE_SIZE_ESTIMATE := Vector2(212, 120)
const TRACE_INTERVAL := 0.35

var _model: GraphModel
var _current_graph_id := ""
var _selected_id := 0
var _node_views := {}
var _syncing := false
var _spawn_counter := 0
var _fitted_graphs := {}
var _ignore_project_changed := false
var _main_root: VBoxContainer

var _graph_edit: GraphEdit
var _graph_selector: OptionButton
var _zoom_label: Label
var _snap_button: Button
var _toolbar_first: Button
var _inspector_body: VBoxContainer
var _inspector_panel: PanelContainer
var _preview: CodeEdit
var _preview_file_label: Label
var _preview_panel: PanelContainer
var _warnings_label: Label

## Trace mode
var _trace_mode := false
var _trace: GraphTrace
var _trace_panel: PanelContainer
var _trace_list: VBoxContainer
var _trace_scroll: ScrollContainer
var _trace_vars: HFlowContainer
var _trace_progress: Label
var _trace_step_button: Button
var _trace_continue_button: Button
var _trace_rows: Array = []
var _trace_playing := false
var _trace_accum := 0.0
var _trace_mode_button: Button

## Validation
var _validation_label: Label
var _validation_issues: Array = []

## Focus trapping for overlays
var _bg_focus_lock := 0
var _focus_restore := {}

var _palette_layer: Control
var _palette_search: LineEdit
var _palette_grid: GridContainer
var _palette_categories: HBoxContainer
var _palette_recent_row: HBoxContainer
var _palette_buttons: Array = []
var _palette_items: Array = []
var _palette_category := ""
var _recent_adds: Array = []
var _palette_target_pos := Vector2.ZERO
var _palette_prev_focus: Control
var _pending_link := {}

var _modal_layer: Control
var _modal_box: VBoxContainer
var _modal_prev_focus: Control

var _link_state := {}


# --------------------------------------------------------------------------
# Lifecycle
# --------------------------------------------------------------------------

func _ready() -> void:
	theme = App.theme
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_build()
	App.project_changed.connect(_on_project_changed)
	if App.project != null:
		_load_project()
	if App.debug_flags.has("extra"):
		_apply_debug_extra(String(App.debug_flags["extra"]))


## Hooks for the screenshot harness (--extra=...), also handy for critics.
func _apply_debug_extra(extra: String) -> void:
	if _model == null or _model.nodes.is_empty():
		return
	match extra:
		"palette":
			_open_palette_center()
		"palette_lua":
			_open_palette_center()
			_palette_search.text = "lua"
			_refill_palette("lua")
		"trace":
			_set_trace_mode(true)
			for i in 5:
				if _trace != null:
					_trace.step()
			_update_trace_ui()
		"trace_end":
			_set_trace_mode(true)
			if _trace != null:
				_trace.run_to_end()
			_update_trace_ui()
		"errors":
			_model.add_node("action_print", Vector2(160, 360), {"text": ""})
			_model.add_node("branch_if", Vector2(420, 380))
			_commit(true, true)
		"inspector", "selected":
			var target := int(_model.nodes[0].id)
			for n in _model.nodes:
				if GraphNodeDefs.family(String(n.type)) == GraphNodeDefs.FAMILY_ACTION:
					target = int(n.id)
					break
			_selected_id = target
			_rebuild_canvas()
			_refresh_inspector()
		"link":
			for n in _model.nodes:
				if GraphNodeDefs.is_event(String(n.type)):
					_selected_id = int(n.id)
					_rebuild_canvas()
					_start_link(int(n.id), 0, GraphNodeDefs.PORT_EXEC)
					break
		"confirm":
			_selected_id = int(_model.nodes[0].id)
			_rebuild_canvas()
			_refresh_inspector()
			_confirm_delete_nodes([_selected_id])


func _process(delta: float) -> void:
	if _zoom_label != null and _graph_edit != null:
		var z := int(round(_graph_edit.zoom * 100.0))
		var text := "%d%%" % z
		if _zoom_label.text != text:
			_zoom_label.text = text
	if _trace_mode and _trace_playing and _trace != null:
		_trace_accum += delta
		if _trace_accum >= TRACE_INTERVAL:
			_trace_accum = 0.0
			if _trace.step():
				_update_trace_ui()
			else:
				_set_trace_playing(false)


# --------------------------------------------------------------------------
# Construction
# --------------------------------------------------------------------------

func _build() -> void:
	var root := VBoxContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 8)
	add_child(root)
	_main_root = root

	root.add_child(_build_toolbar())
	root.add_child(_build_validation_strip())

	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 10)
	root.add_child(body)
	body.add_child(_build_canvas())
	body.add_child(_build_side_panel())

	var hint := Label.new()
	hint.theme_type_variation = "Faint"
	hint.text = "A add node · B deselect · X delete · L/R switch panels · d-pad moves the selected node · Trace steps through logic"
	root.add_child(hint)

	_build_palette()
	_build_modal()


func _build_toolbar() -> Control:
	var bar := PanelContainer.new()
	bar.theme_type_variation = "Toolbar"
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_right", 12)
	margin.add_theme_constant_override("margin_top", 6)
	margin.add_theme_constant_override("margin_bottom", 6)
	bar.add_child(margin)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	margin.add_child(row)

	var tag := Label.new()
	tag.text = "GRAPH"
	tag.theme_type_variation = "Badge"
	tag.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(tag)

	_graph_selector = OptionButton.new()
	_graph_selector.custom_minimum_size = Vector2(112, 0)
	_graph_selector.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_graph_selector.item_selected.connect(_on_graph_selected)
	row.add_child(_graph_selector)

	row.add_child(_tool_button("New", "Start a new graph", _on_new_graph))
	row.add_child(_tool_button("Rename", "Rename this graph", _on_rename_graph))
	row.add_child(_tool_button("Delete", "Delete this graph", _on_delete_graph))
	row.add_child(_vsep())

	_toolbar_first = _tool_button("+ Node", "Add a node (or press A on the canvas)", _open_palette_center)
	_toolbar_first.theme_type_variation = "PrimaryButton"
	_toolbar_first.add_theme_font_size_override("font_size", 14)
	row.add_child(_toolbar_first)

	_trace_mode_button = _tool_button("Trace", "Step through the graph with live values", func() -> void:
		_set_trace_mode(_trace_mode_button.button_pressed))
	_trace_mode_button.toggle_mode = true
	_trace_mode_button.add_theme_font_size_override("font_size", 14)
	row.add_child(_trace_mode_button)

	row.add_child(_tool_button("-", "Zoom out", func() -> void: _set_zoom(_graph_edit.zoom - 0.1)))
	_zoom_label = Label.new()
	_zoom_label.text = "100%"
	_zoom_label.custom_minimum_size = Vector2(46, 0)
	_zoom_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_zoom_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_zoom_label.theme_type_variation = "MonoSmall"
	row.add_child(_zoom_label)
	row.add_child(_tool_button("+", "Zoom in", func() -> void: _set_zoom(_graph_edit.zoom + 0.1)))

	_snap_button = _tool_button("Snap", "Snap nodes to the grid", _toggle_snap)
	_snap_button.toggle_mode = true
	_snap_button.button_pressed = true
	row.add_child(_snap_button)
	row.add_child(_tool_button("Fit", "Auto-arrange and fit the graph", _arrange_nodes))

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)

	row.add_child(_tool_button("Export Lua", "Write this graph to graph_<id>.lua", _export_lua))
	row.add_child(_tool_button("Insert call", "Add graph calls to main.lua", _insert_call))
	return bar


func _build_validation_strip() -> Control:
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 4)
	margin.add_theme_constant_override("margin_right", 4)
	_validation_label = Label.new()
	_validation_label.theme_type_variation = "Faint"
	_validation_label.clip_text = true
	_validation_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_validation_label.text = "No graph"
	margin.add_child(_validation_label)
	return margin


func _build_canvas() -> Control:
	_graph_edit = GraphEdit.new()
	_graph_edit.name = "GraphEdit"
	_graph_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_graph_edit.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_graph_edit.custom_minimum_size = Vector2(400, 0)
	_graph_edit.focus_mode = Control.FOCUS_ALL
	_graph_edit.show_grid = true
	_graph_edit.snapping_enabled = true
	_graph_edit.snapping_distance = 20
	_graph_edit.zoom_min = 0.5
	_graph_edit.zoom_max = 1.6
	_graph_edit.right_disconnects = true
	_graph_edit.show_menu = false
	_graph_edit.show_zoom_buttons = false
	_graph_edit.show_grid_buttons = false
	_graph_edit.show_minimap_button = false
	_graph_edit.show_arrange_button = false
	_graph_edit.show_zoom_label = false
	_graph_edit.minimap_enabled = false
	_graph_edit.connection_lines_curvature = 0.4
	_graph_edit.connection_lines_thickness = 3.0
	_graph_edit.add_valid_connection_type(GraphNodeDefs.PORT_EXEC, GraphNodeDefs.PORT_EXEC)
	_graph_edit.add_valid_connection_type(GraphNodeDefs.PORT_VALUE, GraphNodeDefs.PORT_VALUE)
	_style_graph_edit()

	_graph_edit.connection_request.connect(_on_connection_request)
	_graph_edit.disconnection_request.connect(_on_disconnection_request)
	_graph_edit.delete_nodes_request.connect(_on_delete_nodes_request)
	_graph_edit.node_selected.connect(_on_node_selected)
	_graph_edit.node_deselected.connect(_on_node_deselected)
	_graph_edit.end_node_move.connect(_on_end_node_move)
	_graph_edit.popup_request.connect(_on_popup_request)
	_graph_edit.connection_to_empty.connect(_on_connection_to_empty)
	_graph_edit.connection_from_empty.connect(_on_connection_from_empty)
	return _graph_edit


func _style_graph_edit() -> void:
	var panel := StyleBoxFlat.new()
	panel.bg_color = ThemeFactory.BG_DEEP
	panel.border_color = ThemeFactory.LINE
	panel.set_border_width_all(1)
	panel.set_corner_radius_all(12)
	panel.content_margin_left = 4
	panel.content_margin_right = 4
	panel.content_margin_top = 4
	panel.content_margin_bottom = 4
	_graph_edit.add_theme_stylebox_override("panel", panel)
	var focus := panel.duplicate() as StyleBoxFlat
	focus.border_color = ThemeFactory.VIOLET
	_graph_edit.add_theme_stylebox_override("panel_focus", focus)
	_graph_edit.add_theme_color_override("grid_major", Color(ThemeFactory.LINE, 0.85))
	_graph_edit.add_theme_color_override("grid_minor", Color(ThemeFactory.LINE_SOFT, 0.6))
	_graph_edit.add_theme_color_override("selection_fill", Color(ThemeFactory.VIOLET, 0.12))
	_graph_edit.add_theme_color_override("selection_stroke", Color(ThemeFactory.VIOLET, 0.8))


func _build_side_panel() -> Control:
	var side := VBoxContainer.new()
	side.custom_minimum_size = Vector2(SIDE_WIDTH, 0)
	side.add_theme_constant_override("separation", 8)

	var insp := PanelContainer.new()
	insp.theme_type_variation = "Raised"
	insp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	side.add_child(insp)
	_inspector_panel = insp
	var insp_v := VBoxContainer.new()
	insp_v.add_theme_constant_override("separation", 8)
	insp.add_child(insp_v)

	var head := HBoxContainer.new()
	var title := Label.new()
	title.text = "INSPECTOR"
	title.theme_type_variation = "Badge"
	head.add_child(title)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)
	var sel := Label.new()
	sel.text = "node"
	sel.theme_type_variation = "Faint"
	head.add_child(sel)
	insp_v.add_child(head)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	insp_v.add_child(scroll)
	_inspector_body = VBoxContainer.new()
	_inspector_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_inspector_body.add_theme_constant_override("separation", 6)
	scroll.add_child(_inspector_body)

	var prev := PanelContainer.new()
	prev.theme_type_variation = "Raised"
	prev.custom_minimum_size = Vector2(0, 232)
	side.add_child(prev)
	_preview_panel = prev
	var prev_v := VBoxContainer.new()
	prev_v.add_theme_constant_override("separation", 6)
	prev.add_child(prev_v)
	var phead := HBoxContainer.new()
	var ptitle := Label.new()
	ptitle.text = "LUA PREVIEW"
	ptitle.theme_type_variation = "Badge"
	phead.add_child(ptitle)
	var psp := Control.new()
	psp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	phead.add_child(psp)
	_preview_file_label = Label.new()
	_preview_file_label.theme_type_variation = "Faint"
	phead.add_child(_preview_file_label)
	prev_v.add_child(phead)

	_preview = CodeEdit.new()
	_preview.editable = false
	_preview.caret_blink = false
	_preview.highlight_current_line = false
	_preview.gutters_draw_line_numbers = true
	_preview.wrap_mode = TextEdit.LINE_WRAPPING_NONE
	_preview.size_flags_vertical = Control.SIZE_EXPAND_FILL
	prev_v.add_child(_preview)

	_warnings_label = Label.new()
	_warnings_label.theme_type_variation = "Faint"
	_warnings_label.add_theme_color_override("font_color", ThemeFactory.AMBER)
	_warnings_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_warnings_label.visible = false
	prev_v.add_child(_warnings_label)

	_trace_panel = _build_trace_panel()
	side.add_child(_trace_panel)
	return side


# --------------------------------------------------------------------------
# Trace panel
# --------------------------------------------------------------------------

func _build_trace_panel() -> PanelContainer:
	var panel := PanelContainer.new()
	panel.theme_type_variation = "Raised"
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.visible = false
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	panel.add_child(v)

	var head := HBoxContainer.new()
	var title := Label.new()
	title.text = "EXECUTION"
	title.theme_type_variation = "Badge"
	head.add_child(title)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)
	_trace_progress = Label.new()
	_trace_progress.theme_type_variation = "Faint"
	_trace_progress.text = "ready"
	head.add_child(_trace_progress)
	v.add_child(head)

	var controls := HBoxContainer.new()
	controls.add_theme_constant_override("separation", 6)
	_trace_step_button = Button.new()
	_trace_step_button.text = "Step"
	_trace_step_button.theme_type_variation = "PrimaryButton"
	_trace_step_button.add_theme_font_size_override("font_size", 14)
	_trace_step_button.pressed.connect(_on_trace_step)
	controls.add_child(_trace_step_button)
	_trace_continue_button = Button.new()
	_trace_continue_button.text = "Continue"
	_trace_continue_button.theme_type_variation = "GhostButton"
	_trace_continue_button.add_theme_font_size_override("font_size", 14)
	_trace_continue_button.pressed.connect(_on_trace_continue)
	controls.add_child(_trace_continue_button)
	var reset := Button.new()
	reset.text = "Reset"
	reset.theme_type_variation = "GhostButton"
	reset.add_theme_font_size_override("font_size", 14)
	reset.pressed.connect(_on_trace_reset)
	controls.add_child(reset)
	v.add_child(controls)

	var vcap := Label.new()
	vcap.text = "VARIABLES"
	vcap.theme_type_variation = "Badge"
	v.add_child(vcap)
	_trace_vars = HFlowContainer.new()
	_trace_vars.add_theme_constant_override("h_separation", 6)
	_trace_vars.add_theme_constant_override("v_separation", 4)
	v.add_child(_trace_vars)

	var sep := HSeparator.new()
	v.add_child(sep)

	_trace_scroll = ScrollContainer.new()
	_trace_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_trace_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(_trace_scroll)
	_trace_list = VBoxContainer.new()
	_trace_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_trace_list.add_theme_constant_override("separation", 2)
	_trace_scroll.add_child(_trace_list)
	return panel


# --------------------------------------------------------------------------
# Trace mode
# --------------------------------------------------------------------------

func _set_trace_mode(on: bool) -> void:
	_trace_mode = on
	if _trace_mode_button != null:
		_trace_mode_button.set_pressed_no_signal(on)
	_inspector_panel.visible = not on
	_preview_panel.visible = not on
	_trace_panel.visible = on
	if on:
		_rebuild_trace()
	else:
		_set_trace_playing(false)
		for id in _node_views:
			(_node_views[id] as GraphNodeView).clear_trace()


func _rebuild_trace() -> void:
	if _model == null:
		return
	_trace = GraphTrace.new()
	_trace.build(_model)
	_set_trace_playing(false)
	_build_trace_rows()
	_update_trace_ui()


func _build_trace_rows() -> void:
	_clear_children(_trace_list)
	_trace_rows.clear()
	if _trace == null:
		return
	for i in _trace.steps.size():
		var row := _make_trace_row(i, _trace.steps[i])
		_trace_list.add_child(row)
		_trace_rows.append(row)


func _make_trace_row(index: int, step: Dictionary) -> Control:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel",
		_stylebox(Color(0, 0, 0, 0), 6, Color(0, 0, 0, 0), 0, 6, 3))
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var step_id := int(step.get("node_id", 0))
	panel.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed \
				and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			_trace_focus_node(step_id))

	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 6)
	panel.add_child(h)

	var indent := Control.new()
	indent.custom_minimum_size = Vector2(mini(int(step.get("depth", 0)), 6) * 10, 0)
	h.add_child(indent)

	var glyph := Label.new()
	glyph.text = _trace_glyph(step)
	glyph.add_theme_font_size_override("font_size", 12)
	glyph.add_theme_color_override("font_color", _trace_step_color(step))
	glyph.custom_minimum_size = Vector2(18, 0)
	h.add_child(glyph)

	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", -1)
	h.add_child(box)

	var title := Label.new()
	title.text = String(step.get("title", "?"))
	title.add_theme_font_size_override("font_size", 13)
	box.add_child(title)

	var detail_text := String(step.get("detail", ""))
	if detail_text != "":
		var detail := Label.new()
		detail.text = detail_text
		detail.add_theme_font_size_override("font_size", 12)
		detail.add_theme_color_override("font_color", ThemeFactory.TEXT_DIM)
		detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(detail)

	var reason_text := String(step.get("reason", ""))
	if reason_text != "":
		var reason := Label.new()
		reason.text = "↳ " + reason_text
		reason.add_theme_font_size_override("font_size", 12)
		reason.add_theme_color_override("font_color", ThemeFactory.AMBER)
		reason.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(reason)

	var value := String(step.get("value", ""))
	if value != "":
		var chip := Label.new()
		chip.text = value
		chip.add_theme_font_size_override("font_size", 12)
		chip.add_theme_color_override("font_color", _trace_step_color(step))
		h.add_child(chip)

	panel.set_meta("trace_index", index)
	return panel


func _trace_glyph(step: Dictionary) -> String:
	match String(step.get("kind", "")):
		"event":
			return "▶"
		"branch":
			return "◇"
		"action":
			return "●"
		"lua":
			return "{ }"
		"error":
			return "✕"
		"warning":
			return "⚠"
	return "·"


func _trace_step_color(step: Dictionary) -> Color:
	match String(step.get("state", "")):
		"branch_true":
			return ThemeFactory.MINT
		"branch_false":
			return ThemeFactory.AMBER
		"error":
			return ThemeFactory.RED
		"warning":
			return ThemeFactory.AMBER
	match String(step.get("kind", "")):
		"event":
			return ThemeFactory.MINT
		"branch", "logic":
			return ThemeFactory.VIOLET
		"lua":
			return ThemeFactory.AMBER
		"action":
			return ThemeFactory.CYAN
	return ThemeFactory.TEXT_DIM


func _update_trace_ui() -> void:
	if _trace == null:
		return
	_trace_progress.text = _trace.progress_text()

	for i in _trace_rows.size():
		var row: Control = _trace_rows[i]
		var is_current := i == _trace.cursor
		var is_done := i < _trace.cursor
		row.modulate = Color(1, 1, 1, 1.0 if (is_current or is_done) else 0.42)
		if is_current:
			row.add_theme_stylebox_override("panel",
				_stylebox(Color(ThemeFactory.VIOLET, 0.20), 6,
					Color(ThemeFactory.VIOLET, 0.7), 1, 6, 3))
		else:
			row.add_theme_stylebox_override("panel",
				_stylebox(Color(0, 0, 0, 0), 6, Color(0, 0, 0, 0), 0, 6, 3))

	_clear_children(_trace_vars)
	if _trace.variables.is_empty():
		var none := Label.new()
		none.text = "none yet"
		none.theme_type_variation = "Faint"
		none.add_theme_font_size_override("font_size", 12)
		_trace_vars.add_child(none)
	else:
		for key in _trace.variables:
			_trace_vars.add_child(_chip("%s = %s" % [String(key), str(_trace.variables[key])],
				ThemeFactory.MINT))

	for id in _node_views:
		var view := _node_views[id] as GraphNodeView
		if _trace.node_values.has(id):
			view.set_trace(String(_trace.node_values[id]),
				String(_trace.node_states.get(id, "done")))
		else:
			view.clear_trace()

	var current := _trace.current_node_id()
	if current != 0 and _node_views.has(current):
		var cv := _node_views[current] as GraphNodeView
		cv.set_trace(String(_trace.node_values.get(current, "")), "current")
		_graph_edit.set_selected(cv)
		_ensure_node_visible(cv)

	if _trace.cursor >= 0 and _trace.cursor < _trace_rows.size():
		_trace_scroll.ensure_control_visible(_trace_rows[_trace.cursor])


func _on_trace_step() -> void:
	if _trace == null:
		_rebuild_trace()
	_set_trace_playing(false)
	if not _trace.step():
		App.toast("Trace finished")
	_update_trace_ui()


func _on_trace_continue() -> void:
	if _trace == null:
		_rebuild_trace()
	if _trace.is_finished():
		_trace.reset()
		_update_trace_ui()
	_set_trace_playing(not _trace_playing)


func _on_trace_reset() -> void:
	_set_trace_playing(false)
	if _trace != null:
		_trace.reset()
	_update_trace_ui()


func _set_trace_playing(on: bool) -> void:
	_trace_playing = on
	_trace_accum = 0.0
	if _trace_continue_button != null:
		_trace_continue_button.text = "Pause" if on else "Continue"


func _trace_focus_node(id: int) -> void:
	if id <= 0 or not _node_views.has(id):
		return
	var view := _node_views[id] as GraphNodeView
	_graph_edit.set_selected(view)
	_ensure_node_visible(view)


func _ensure_node_visible(view: GraphNode) -> void:
	if view == null or _graph_edit == null:
		return
	var z := maxf(_graph_edit.zoom, 0.01)
	var pos := view.position_offset * z
	var size := view.size * z
	var visible_rect := Rect2(_graph_edit.scroll_offset, _graph_edit.size)
	if visible_rect.encloses(Rect2(pos, size)):
		return
	_graph_edit.scroll_offset = (pos - (_graph_edit.size - size) * 0.5).max(Vector2.ZERO)


# --------------------------------------------------------------------------
# Validation
# --------------------------------------------------------------------------

func _sync_validation() -> void:
	if _validation_label == null:
		return
	if _model == null:
		_validation_issues = []
		_validation_label.text = "No graph"
		return
	_validation_issues = GraphValidation.validate(_model)
	var summary := GraphValidation.summarize(_validation_issues)
	var errors := GraphValidation.has_errors(_validation_issues)
	if _validation_issues.is_empty():
		_validation_label.text = "✓ " + summary
		_validation_label.add_theme_color_override("font_color", ThemeFactory.MINT)
	else:
		_validation_label.text = ("✕ " if errors else "⚠ ") + summary
		_validation_label.add_theme_color_override("font_color",
			ThemeFactory.RED if errors else ThemeFactory.AMBER)
	for id in _node_views:
		var view := _node_views[id] as GraphNodeView
		view.set_issues(GraphValidation.node_issues(_validation_issues, int(id)))


# --------------------------------------------------------------------------
# Focus trapping for overlays
# --------------------------------------------------------------------------

func _lock_background_focus() -> void:
	if _bg_focus_lock == 0:
		_focus_restore.clear()
		for c in _all_controls(_main_root):
			if c.focus_mode != Control.FOCUS_NONE:
				_focus_restore[c] = c.focus_mode
				c.focus_mode = Control.FOCUS_NONE
	_bg_focus_lock += 1


func _unlock_background_focus() -> void:
	if _bg_focus_lock == 0:
		return
	_bg_focus_lock -= 1
	if _bg_focus_lock == 0:
		for c in _focus_restore:
			if is_instance_valid(c):
				c.focus_mode = _focus_restore[c]
		_focus_restore.clear()


func _all_controls(root: Node) -> Array:
	var out: Array = []
	if root == null:
		return out
	for child in root.get_children():
		if child is Control:
			out.append(child)
		out.append_array(_all_controls(child))
	return out


# --------------------------------------------------------------------------
# Project / model plumbing
# --------------------------------------------------------------------------

func _load_project() -> void:
	if App.project == null:
		return
	var ids: Array = App.project.graph_ids()
	if ids.is_empty():
		var starter := GraphModel.create("logic")
		starter.add_node("event_on_start", Vector2(80, 80))
		App.project.graphs[starter.graph_id] = starter.to_dict()
		ids = [starter.graph_id]
	_model = null
	_refresh_graph_selector()
	var wanted := _current_graph_id if ids.has(_current_graph_id) else String(ids[0])
	_open_graph(wanted)


func _refresh_graph_selector() -> void:
	_graph_selector.clear()
	if App.project == null:
		return
	var ids: Array = App.project.graph_ids()
	for id in ids:
		var idx := _graph_selector.item_count
		_graph_selector.add_item(String(id))
		_graph_selector.set_item_metadata(idx, String(id))
		if String(id) == _current_graph_id:
			_graph_selector.select(idx)


func _open_graph(id: String) -> void:
	_flush_model()
	_current_graph_id = id
	_selected_id = 0
	_link_state = {}
	_pending_link = {}
	var data: Dictionary = {}
	if App.project != null and App.project.graphs.has(id):
		data = App.project.graphs[id]
	_model = GraphModel.from_dict(id, data)
	_syncing = true
	_rebuild_canvas()
	_syncing = false
	_refresh_inspector()
	_refresh_preview()
	_sync_validation()
	if _trace_mode:
		_rebuild_trace()
	_refresh_graph_selector()
	if not _fitted_graphs.has(id):
		_fitted_graphs[id] = true
		call_deferred("_fit_content")


func _flush_model() -> void:
	if _model != null and App.project != null:
		App.project.graphs[_model.graph_id] = _model.to_dict()


func _commit(rebuild_canvas := false, rebuild_inspector := false,
		logic_changed := true) -> void:
	if _model == null or App.project == null:
		return
	App.project.graphs[_model.graph_id] = _model.to_dict()
	if rebuild_canvas:
		_syncing = true
		_rebuild_canvas()
		_syncing = false
	if rebuild_inspector:
		_refresh_inspector()
	_refresh_preview()
	if logic_changed:
		_sync_validation()
		if _trace_mode:
			_rebuild_trace()


func _on_project_changed() -> void:
	if _ignore_project_changed:
		return
	_model = null
	_load_project()


func _notify_project_changed() -> void:
	_ignore_project_changed = true
	App.project_changed.emit()
	_ignore_project_changed = false


# --------------------------------------------------------------------------
# Canvas
# --------------------------------------------------------------------------

func _rebuild_canvas() -> void:
	if _graph_edit == null:
		return
	_graph_edit.clear_connections()
	for child in _graph_edit.get_children():
		if child is GraphElement:
			_graph_edit.remove_child(child)
			child.queue_free()
	_node_views.clear()
	if _model == null:
		return
	for n in _model.nodes:
		var view := GraphNodeView.new()
		view.setup(n)
		view.position_offset = GraphModel.to_pos(n.pos)
		_graph_edit.add_child(view)
		_node_views[int(n.id)] = view
	for c in _model.connections:
		var err := _graph_edit.connect_node(
			_view_name(int(c.from)), int(c.from_port),
			_view_name(int(c.to)), int(c.to_port))
		if err != OK:
			push_warning("GraphEdit refused connection %s" % str(c))
	if _selected_id != 0 and _node_views.has(_selected_id):
		_graph_edit.set_selected(_node_views[_selected_id])


func _view_name(id: int) -> StringName:
	return StringName("node_%d" % id)


func _view_by_name(n: StringName) -> GraphNodeView:
	return _graph_edit.get_node_or_null(NodePath(String(n))) as GraphNodeView


func _id_of(node: Node) -> int:
	if node is GraphNodeView:
		return (node as GraphNodeView).node_id
	return 0


func _on_connection_request(from_node: StringName, from_port: int, to_node: StringName, to_port: int) -> void:
	if _model == null:
		return
	var from_id := _id_of(_view_by_name(from_node))
	var to_id := _id_of(_view_by_name(to_node))
	var reason := _model.validate_connection(from_id, from_port, to_id, to_port)
	if reason != "":
		App.toast("Can't connect: %s" % reason)
		return
	if _model.connect_nodes(from_id, from_port, to_id, to_port):
		_graph_edit.connect_node(from_node, from_port, to_node, to_port)
		_commit(false, true)


func _on_disconnection_request(from_node: StringName, from_port: int, to_node: StringName, to_port: int) -> void:
	if _model == null:
		return
	var from_id := _id_of(_view_by_name(from_node))
	var to_id := _id_of(_view_by_name(to_node))
	if _model.disconnect_nodes(from_id, from_port, to_id, to_port):
		_graph_edit.disconnect_node(from_node, from_port, to_node, to_port)
		_commit(false, true)
		_graph_edit.grab_focus()


func _on_delete_nodes_request(nodes: Array) -> void:
	var ids := []
	for n in nodes:
		var id := _id_of(_view_by_name(StringName(String(n))))
		if id != 0 and not ids.has(id):
			ids.append(id)
	if ids.is_empty() and _selected_id != 0:
		ids.append(_selected_id)
	if ids.is_empty():
		return
	_confirm_delete_nodes(ids)


func _on_node_selected(node: Node) -> void:
	if _syncing:
		return
	_selected_id = _id_of(node)
	_link_state = {}
	_refresh_inspector()


func _on_node_deselected(node: Node) -> void:
	if _syncing:
		return
	if _selected_id == _id_of(node):
		_selected_id = 0
		_refresh_inspector()


func _on_end_node_move() -> void:
	if _model == null:
		return
	for id in _node_views:
		var v: GraphNode = _node_views[id]
		_model.set_node_pos(int(id), v.position_offset)
	_commit(false, false, false)


func _on_popup_request(at_position: Vector2) -> void:
	_open_palette(_graph_pos_for(at_position))


func _on_connection_to_empty(from_node: StringName, from_port: int, release_position: Vector2) -> void:
	var id := _id_of(_view_by_name(from_node))
	_open_palette(_graph_pos_for(release_position), {"kind": "out", "node": id, "port": from_port})


func _on_connection_from_empty(to_node: StringName, to_port: int, release_position: Vector2) -> void:
	var id := _id_of(_view_by_name(to_node))
	_open_palette(_graph_pos_for(release_position), {"kind": "in", "node": id, "port": to_port})


func _graph_pos_for(local_pos: Vector2) -> Vector2:
	return _graph_edit.scroll_offset + local_pos / maxf(_graph_edit.zoom, 0.01)


func _canvas_center_pos() -> Vector2:
	var z := maxf(_graph_edit.zoom, 0.01)
	var p := _graph_edit.scroll_offset + _graph_edit.size * 0.5 / z - NODE_SIZE_ESTIMATE * 0.5
	p += Vector2(18, 18) * _spawn_counter
	_spawn_counter = (_spawn_counter + 1) % 6
	return p


func _fit_content() -> void:
	if _model == null or _model.nodes.is_empty() or _graph_edit == null:
		return
	if _graph_edit.size.x <= 4 or _graph_edit.size.y <= 4:
		return
	var bbox := Rect2()
	var first := true
	for n in _model.nodes:
		var r := Rect2(GraphModel.to_pos(n.pos), NODE_SIZE_ESTIMATE)
		bbox = r if first else bbox.merge(r)
		first = false
	bbox = bbox.grow(48)
	var z := clampf(minf(_graph_edit.size.x / maxf(bbox.size.x, 1.0),
		_graph_edit.size.y / maxf(bbox.size.y, 1.0)),
		_graph_edit.zoom_min, 1.0)
	_graph_edit.zoom = z
	_graph_edit.scroll_offset = bbox.position - Vector2(8, 8)


func _set_zoom(z: float) -> void:
	_graph_edit.zoom = clampf(z, _graph_edit.zoom_min, _graph_edit.zoom_max)


func _toggle_snap() -> void:
	_graph_edit.snapping_enabled = _snap_button.button_pressed


func _arrange_nodes() -> void:
	_graph_edit.arrange_nodes()
	for id in _node_views:
		var v: GraphNode = _node_views[id]
		_model.set_node_pos(int(id), v.position_offset)
	_commit(false, false, false)
	_fit_content()


func _deselect_all() -> void:
	for id in _node_views:
		(_node_views[id] as GraphNode).selected = false
	_selected_id = 0
	_link_state = {}
	_refresh_inspector()


func _focus_first_toolbar() -> void:
	if _toolbar_first != null:
		_toolbar_first.grab_focus()


# --------------------------------------------------------------------------
# Inspector
# --------------------------------------------------------------------------

func _refresh_inspector() -> void:
	if _inspector_body == null:
		return
	_clear_children(_inspector_body)
	if _model == null:
		_inspector_body.add_child(_hint("No graph loaded."))
		return
	var node := _model.node_by_id(_selected_id)
	if node.is_empty():
		_inspector_body.add_child(_hint("Select a node on the canvas to edit it."))
		var chips := HFlowContainer.new()
		chips.add_theme_constant_override("h_separation", 6)
		chips.add_theme_constant_override("v_separation", 6)
		var events := 0
		for n in _model.nodes:
			if GraphNodeDefs.is_event(String(n.type)):
				events += 1
		chips.add_child(_chip("%d node%s" % [_model.nodes.size(),
			"" if _model.nodes.size() == 1 else "s"]))
		chips.add_child(_chip("%d link%s" % [_model.connections.size(),
			"" if _model.connections.size() == 1 else "s"]))
		chips.add_child(_chip("%d event%s" % [events, "" if events == 1 else "s"],
			ThemeFactory.MINT if events > 0 else ThemeFactory.AMBER))
		if events == 0:
			chips.add_child(_chip("no entry point", ThemeFactory.AMBER))
		_inspector_body.add_child(chips)
		var add := Button.new()
		add.text = "+ Add node"
		add.theme_type_variation = "PrimaryButton"
		add.pressed.connect(_open_palette_center)
		_inspector_body.add_child(add)
		_inspector_body.add_child(_hint("A opens the palette on the canvas.\nX deletes the selected node.\nL/R switch panels."))
		return
	var id := int(node.id)
	var type_name := String(node.type)
	var def := GraphNodeDefs.definition(type_name)

	var fam := HBoxContainer.new()
	var chip := Label.new()
	chip.text = GraphNodeDefs.family_label(type_name).to_upper()
	chip.add_theme_color_override("font_color", GraphNodeDefs.family_color(type_name))
	chip.add_theme_font_size_override("font_size", 12)
	fam.add_child(chip)
	var fsp := Control.new()
	fsp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fam.add_child(fsp)
	var idl := Label.new()
	idl.text = "node %d" % id
	idl.theme_type_variation = "Faint"
	fam.add_child(idl)
	_inspector_body.add_child(fam)

	var title_caption := Label.new()
	title_caption.text = "Title"
	title_caption.theme_type_variation = "Faint"
	title_caption.add_theme_font_size_override("font_size", 12)
	_inspector_body.add_child(title_caption)
	var title_edit := LineEdit.new()
	title_edit.text = _model.node_title(id)
	title_edit.placeholder_text = GraphNodeDefs.title(type_name)
	title_edit.text_changed.connect(func(t: String) -> void: _on_title_changed(id, t))
	_inspector_body.add_child(title_edit)

	var prop_defs: Array = def.get("props", [])
	if not prop_defs.is_empty():
		_inspector_body.add_child(_section("PROPERTIES"))
		for p in prop_defs:
			_inspector_body.add_child(_prop_editor(id, node, p))

	_inspector_body.add_child(_section("CONNECTIONS"))
	if not _link_state.is_empty() and int(_link_state.get("node", 0)) == id:
		_build_link_wizard()
	else:
		_build_port_lists(id, node)

	var del := Button.new()
	del.text = "Delete node"
	del.theme_type_variation = "GhostButton"
	del.add_theme_color_override("font_color", ThemeFactory.RED)
	del.pressed.connect(func() -> void: _confirm_delete_nodes([id]))
	_inspector_body.add_child(del)


func _on_title_changed(id: int, text: String) -> void:
	if _model == null:
		return
	_model.set_node_prop(id, "_title", text.strip_edges())
	var view: GraphNodeView = _node_views.get(id)
	if view != null:
		view.refresh_from(_model.node_by_id(id))
	_commit(false, false)


func _prop_editor(id: int, node: Dictionary, p: Dictionary) -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	var label := Label.new()
	label.text = String(p.get("label", p.get("key", "")))
	label.theme_type_variation = "Faint"
	label.add_theme_font_size_override("font_size", 12)
	box.add_child(label)
	var key := String(p.get("key", ""))
	var value: Variant = node.props.get(key, p.get("default", ""))
	match String(p.get("kind", "text")):
		"choice", "choice_project_sound":
			var options := _options_for(p, value)
			var opt := OptionButton.new()
			for o in options:
				opt.add_item(String(o))
			var idx := options.find(String(value))
			if idx >= 0:
				opt.select(idx)
			opt.item_selected.connect(func(i: int) -> void:
				_on_prop_changed(id, key, options[i]))
			box.add_child(opt)
		"multiline":
			var te := TextEdit.new()
			te.text = String(value)
			te.custom_minimum_size = Vector2(0, 78)
			te.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
			te.add_theme_font_size_override("font_size", 14)
			te.text_changed.connect(func() -> void:
				_on_prop_changed(id, key, te.text))
			box.add_child(te)
		_:
			var le := LineEdit.new()
			le.text = String(value)
			le.text_changed.connect(func(t: String) -> void:
				_on_prop_changed(id, key, t))
			box.add_child(le)
	return box


func _options_for(p: Dictionary, current: Variant) -> Array:
	var options: Array = []
	if String(p.get("kind", "")) == "choice_project_sound":
		if App.project != null:
			options = App.project.sound_ids()
	else:
		options = (p.get("options", []) as Array).duplicate()
	if not options.has(String(current)) and String(current) != "":
		options.push_front(String(current))
	return options


func _on_prop_changed(id: int, key: String, value: Variant) -> void:
	if _model == null:
		return
	_model.set_node_prop(id, key, value)
	var view: GraphNodeView = _node_views.get(id)
	if view != null:
		view.refresh_from(_model.node_by_id(id))
	_commit(false, false)


func _build_port_lists(id: int, node: Dictionary) -> void:
	var type_name := String(node.type)
	var ins: Array = GraphNodeDefs.inputs(type_name)
	var outs: Array = GraphNodeDefs.outputs(type_name)

	for i in ins.size():
		var port: Dictionary = ins[i]
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 2)
		var row := HBoxContainer.new()
		var l := Label.new()
		l.text = "◀ %s · %s" % [String(port.get("name", "?")), _port_type_label(int(port.get("type", 0)))]
		l.add_theme_color_override("font_color", GraphNodeDefs.port_color(int(port.get("type", 0))))
		l.add_theme_font_size_override("font_size", 13)
		row.add_child(l)
		var sp := Control.new()
		sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(sp)
		if _model.input_connections(id, i).is_empty():
			var none := Label.new()
			none.text = "unconnected"
			none.theme_type_variation = "Faint"
			row.add_child(none)
		box.add_child(row)
		for c in _model.input_connections(id, i):
			box.add_child(_connection_chip(int(c.from), int(c.from_port), id, i,
				"from %s" % _model.node_title(int(c.from))))
		_inspector_body.add_child(box)

	for o in outs.size():
		var port: Dictionary = outs[o]
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 2)
		var row := HBoxContainer.new()
		var l := Label.new()
		l.text = "%s · %s ▶" % [String(port.get("name", "?")), _port_type_label(int(port.get("type", 0)))]
		l.add_theme_color_override("font_color", GraphNodeDefs.port_color(int(port.get("type", 0))))
		l.add_theme_font_size_override("font_size", 13)
		row.add_child(l)
		var sp := Control.new()
		sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(sp)
		var link := Button.new()
		link.text = "Link"
		link.theme_type_variation = "GhostButton"
		link.add_theme_font_size_override("font_size", 12)
		link.pressed.connect(func() -> void: _start_link(id, o, int(port.get("type", 0))))
		row.add_child(link)
		box.add_child(row)
		for c in _model.output_connections(id, o):
			box.add_child(_connection_chip(id, o, int(c.to), int(c.to_port),
				"to %s" % _model.node_title(int(c.to))))
		_inspector_body.add_child(box)


func _connection_chip(from_id: int, from_port: int, to_id: int, to_port: int, text: String) -> Control:
	var row := HBoxContainer.new()
	var l := Label.new()
	l.text = "   %s" % text
	l.theme_type_variation = "Faint"
	l.add_theme_font_size_override("font_size", 12)
	row.add_child(l)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(sp)
	var x := Button.new()
	x.text = "✕"
	x.tooltip_text = "Disconnect"
	x.theme_type_variation = "GhostButton"
	x.add_theme_font_size_override("font_size", 12)
	x.pressed.connect(func() -> void:
		if _model != null and _model.disconnect_nodes(from_id, from_port, to_id, to_port):
			_commit(true, true)
			_graph_edit.grab_focus())
	row.add_child(x)
	return row


func _port_type_label(t: int) -> String:
	return "value" if t == GraphNodeDefs.PORT_VALUE else "exec"


# --------------------------------------------------------------------------
# Controller link wizard
# --------------------------------------------------------------------------

func _start_link(id: int, port: int, port_type: int) -> void:
	_link_state = {"node": id, "port": port, "type": port_type, "target": 0}
	_refresh_inspector()


func _build_link_wizard() -> void:
	if _model == null:
		return
	var st := _link_state
	var source := _model.node_by_id(int(st.get("node", 0)))
	if source.is_empty():
		_link_state = {}
		return
	var port_name := GraphNodeDefs.port_name(String(source.type), false, int(st.get("port", 0)))
	var info := Label.new()
	info.text = "Linking \"%s\" output. Pick a target:" % port_name
	info.theme_type_variation = "Dim"
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_inspector_body.add_child(info)

	var target_id := int(st.get("target", 0))
	if target_id == 0:
		var list := ItemList.new()
		list.custom_minimum_size = Vector2(0, 150)
		_style_item_list(list)
		for n in _model.nodes:
			var nid := int(n.id)
			if nid == int(st.get("node", 0)):
				continue
			if not _has_compatible_input(nid, int(st.get("type", 0))):
				continue
			var idx := list.add_item("%s  (#%d)" % [_model.node_title(nid), nid])
			list.set_item_metadata(idx, nid)
		list.item_activated.connect(func(i: int) -> void:
			_link_state["target"] = int(list.get_item_metadata(i))
			_refresh_inspector())
		_inspector_body.add_child(list)
		if list.item_count > 0:
			list.select(0)
			list.grab_focus()
	else:
		var target := _model.node_by_id(target_id)
		var caption := Label.new()
		caption.text = "Connect to %s:" % _model.node_title(target_id)
		caption.theme_type_variation = "Dim"
		_inspector_body.add_child(caption)
		var list := ItemList.new()
		list.custom_minimum_size = Vector2(0, 120)
		_style_item_list(list)
		for i in GraphNodeDefs.inputs(String(target.type)).size():
			var port: Dictionary = GraphNodeDefs.inputs(String(target.type))[i]
			if int(port.get("type", 0)) != int(st.get("type", 0)):
				continue
			if _model.validate_connection(int(st.get("node", 0)), int(st.get("port", 0)),
					target_id, i) != "":
				continue
			var idx := list.add_item("%s · %s" % [String(port.get("name", "?")),
				_port_type_label(int(port.get("type", 0)))])
			list.set_item_metadata(idx, i)
		list.item_activated.connect(func(i: int) -> void:
			_finish_link(target_id, int(list.get_item_metadata(i))))
		_inspector_body.add_child(list)
		if list.item_count > 0:
			list.select(0)
			list.grab_focus()
		var back := Button.new()
		back.text = "Back"
		back.theme_type_variation = "GhostButton"
		back.pressed.connect(func() -> void:
			_link_state["target"] = 0
			_refresh_inspector())
		_inspector_body.add_child(back)

	var cancel := Button.new()
	cancel.text = "Cancel linking"
	cancel.theme_type_variation = "GhostButton"
	cancel.pressed.connect(func() -> void:
		_link_state = {}
		_refresh_inspector()
		_graph_edit.grab_focus())
	_inspector_body.add_child(cancel)


func _has_compatible_input(node_id: int, port_type: int) -> bool:
	var node := _model.node_by_id(node_id)
	if node.is_empty():
		return false
	for p in GraphNodeDefs.inputs(String(node.type)):
		if int(p.get("type", 0)) == port_type:
			return true
	return false


func _finish_link(target_id: int, target_port: int) -> void:
	if _model == null:
		return
	var st := _link_state
	_model.connect_nodes(int(st.get("node", 0)), int(st.get("port", 0)), target_id, target_port)
	_link_state = {}
	_commit(true, true)
	_graph_edit.grab_focus()


# --------------------------------------------------------------------------
# Palette
# --------------------------------------------------------------------------

func _build_palette() -> void:
	_palette_layer = Control.new()
	_palette_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_palette_layer.visible = false
	_palette_layer.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_palette_layer)

	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.03, 0.06, 0.72)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_palette_layer.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_palette_layer.add_child(center)

	var panel := PanelContainer.new()
	panel.theme_type_variation = "Card"
	panel.custom_minimum_size = PALETTE_SIZE
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(panel)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	panel.add_child(v)

	var head := HBoxContainer.new()
	var t := Label.new()
	t.text = "ADD NODE"
	t.theme_type_variation = "H2"
	head.add_child(t)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)
	var hint := Label.new()
	hint.text = "A add · B close"
	hint.theme_type_variation = "Faint"
	head.add_child(hint)
	v.add_child(head)

	_palette_search = LineEdit.new()
	_palette_search.placeholder_text = "Search nodes (print, sound, if, lua…)"
	_palette_search.clear_button_enabled = true
	_palette_search.text_changed.connect(_refill_palette)
	_palette_search.text_submitted.connect(func(_t: String) -> void:
		var picked := _palette_first_type()
		if picked != "":
			_add_node_from_palette(picked))
	v.add_child(_palette_search)

	_palette_recent_row = HBoxContainer.new()
	_palette_recent_row.add_theme_constant_override("separation", 4)
	v.add_child(_palette_recent_row)

	_palette_categories = HBoxContainer.new()
	_palette_categories.add_theme_constant_override("separation", 4)
	v.add_child(_palette_categories)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(scroll)

	_palette_grid = GridContainer.new()
	_palette_grid.columns = 2
	_palette_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_palette_grid.add_theme_constant_override("h_separation", 6)
	_palette_grid.add_theme_constant_override("v_separation", 6)
	scroll.add_child(_palette_grid)


func _open_palette(at: Vector2, pending := {}) -> void:
	if _model == null:
		return
	_palette_target_pos = at
	_pending_link = pending
	_palette_prev_focus = get_viewport().gui_get_focus_owner()
	_lock_background_focus()
	_palette_search.text = ""
	_palette_category = ""
	_rebuild_palette_categories()
	_refill_palette("")
	_palette_layer.visible = true
	_palette_search.grab_focus()


func _open_palette_center() -> void:
	_open_palette(_canvas_center_pos())


func _close_palette() -> void:
	_palette_layer.visible = false
	_pending_link = {}
	_unlock_background_focus()
	if _palette_prev_focus != null and is_instance_valid(_palette_prev_focus):
		_palette_prev_focus.grab_focus()
	elif _graph_edit != null:
		_graph_edit.grab_focus()


func _rebuild_palette_categories() -> void:
	_clear_children(_palette_categories)
	var group := ButtonGroup.new()
	var categories := [
		["All", ""],
		["Events", GraphNodeDefs.FAMILY_EVENT],
		["Actions", GraphNodeDefs.FAMILY_ACTION],
		["Logic", GraphNodeDefs.FAMILY_LOGIC],
		["Lua", GraphNodeDefs.FAMILY_LUA],
	]
	for pair in categories:
		var category := String(pair[1])
		var b := Button.new()
		b.text = String(pair[0])
		b.theme_type_variation = "ModeButton"
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = category == _palette_category
		b.add_theme_font_size_override("font_size", 13)
		b.pressed.connect(func() -> void:
			_palette_category = category
			_refill_palette(_palette_search.text))
		_palette_categories.add_child(b)


func _refill_palette(query: String) -> void:
	_palette_items = GraphNodeDefs.filter(query, _palette_category)
	_clear_children(_palette_grid)
	_palette_buttons.clear()
	for t in _palette_items:
		var b := _palette_node_button(String(t))
		_palette_grid.add_child(b)
		_palette_buttons.append(b)
	if _palette_items.is_empty():
		var none := Label.new()
		none.text = "No nodes match."
		none.theme_type_variation = "Faint"
		_palette_grid.add_child(none)
	_build_recent_row(query)


func _palette_node_button(type_name: String) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(0, 44)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.theme_type_variation = "GhostButton"
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.add_theme_font_size_override("font_size", 14)
	b.text = "%s  %s" % [_family_glyph(type_name), GraphNodeDefs.title(type_name)]
	b.tooltip_text = GraphNodeDefs.description(type_name)
	b.add_theme_color_override("font_color", GraphNodeDefs.family_color(type_name))
	var t := type_name
	b.pressed.connect(func() -> void: _add_node_from_palette(t))
	return b


func _family_glyph(type_name: String) -> String:
	match GraphNodeDefs.family(type_name):
		GraphNodeDefs.FAMILY_EVENT:
			return "▶"
		GraphNodeDefs.FAMILY_ACTION:
			return "●"
		GraphNodeDefs.FAMILY_LOGIC:
			return "◆"
		GraphNodeDefs.FAMILY_LUA:
			return "{ }"
	return "·"


func _build_recent_row(query: String) -> void:
	_clear_children(_palette_recent_row)
	var recents := _recent_types()
	_palette_recent_row.visible = query.strip_edges() == "" and not recents.is_empty()
	if not _palette_recent_row.visible:
		return
	var caption := Label.new()
	caption.text = "RECENT"
	caption.theme_type_variation = "Badge"
	caption.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_palette_recent_row.add_child(caption)
	for t in recents.slice(0, 5):
		var type_name := String(t)
		var b := Button.new()
		b.text = GraphNodeDefs.title(type_name)
		b.theme_type_variation = "GhostButton"
		b.add_theme_font_size_override("font_size", 13)
		b.add_theme_color_override("font_color", GraphNodeDefs.family_color(type_name))
		b.pressed.connect(func() -> void: _add_node_from_palette(type_name))
		_palette_recent_row.add_child(b)


func _recent_types() -> Array:
	var out: Array = _recent_adds.duplicate()
	if _model != null:
		var sorted_nodes := _model.nodes.duplicate()
		sorted_nodes.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return int(a.id) > int(b.id))
		for n in sorted_nodes:
			var t := String(n.type)
			if not out.has(t):
				out.append(t)
	return out


func _palette_first_button() -> Control:
	return _palette_buttons[0] if not _palette_buttons.is_empty() else null


func _palette_first_type() -> String:
	return String(_palette_items[0]) if not _palette_items.is_empty() else ""


func _add_node_from_palette(type_name: String) -> void:
	if _model == null:
		return
	var pending := _pending_link.duplicate()
	var node := _model.add_node(type_name, _palette_target_pos)
	if node.is_empty():
		return
	var nid := int(node.id)
	_recent_adds.erase(type_name)
	_recent_adds.push_front(type_name)
	if _recent_adds.size() > 6:
		_recent_adds.resize(6)
	if not pending.is_empty():
		_try_pending_link(nid, pending)
	_pending_link = {}
	_close_palette()
	_selected_id = nid
	_commit(true, true)
	_graph_edit.grab_focus()


func _try_pending_link(new_id: int, pending: Dictionary) -> void:
	var kind := String(pending.get("kind", ""))
	var other := int(pending.get("node", 0))
	var port := int(pending.get("port", 0))
	var new_node := _model.node_by_id(new_id)
	if new_node.is_empty():
		return
	if kind == "out":
		for i in GraphNodeDefs.inputs(String(new_node.type)).size():
			if _model.connect_nodes(other, port, new_id, i):
				return
	elif kind == "in":
		for o in GraphNodeDefs.outputs(String(new_node.type)).size():
			if _model.connect_nodes(new_id, o, other, port):
				return


# --------------------------------------------------------------------------
# Dialogs
# --------------------------------------------------------------------------

func _build_modal() -> void:
	_modal_layer = Control.new()
	_modal_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_modal_layer.visible = false
	_modal_layer.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_modal_layer)

	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.03, 0.06, 0.78)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_modal_layer.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_modal_layer.add_child(center)

	var panel := PanelContainer.new()
	panel.theme_type_variation = "Card"
	panel.custom_minimum_size = Vector2(440, 0)
	center.add_child(panel)
	_modal_box = VBoxContainer.new()
	_modal_box.add_theme_constant_override("separation", 10)
	panel.add_child(_modal_box)


func _show_confirm(title: String, body: String, on_yes: Callable) -> void:
	_prepare_modal()
	var t := Label.new()
	t.text = title
	t.theme_type_variation = "H2"
	_modal_box.add_child(t)
	var b := Label.new()
	b.text = body
	b.theme_type_variation = "Dim"
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_modal_box.add_child(b)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_END
	row.add_theme_constant_override("separation", 8)
	var cancel := Button.new()
	cancel.text = "Cancel"
	cancel.pressed.connect(_close_modal)
	var yes := Button.new()
	yes.text = "Delete"
	yes.theme_type_variation = "PrimaryButton"
	yes.pressed.connect(func() -> void:
		_close_modal()
		on_yes.call())
	row.add_child(cancel)
	row.add_child(yes)
	_modal_box.add_child(row)
	_open_modal([cancel, yes])


func _show_prompt(title: String, initial: String, on_ok: Callable) -> void:
	_prepare_modal()
	var t := Label.new()
	t.text = title
	t.theme_type_variation = "H2"
	_modal_box.add_child(t)
	var edit := LineEdit.new()
	edit.text = initial
	edit.placeholder_text = "name"
	_modal_box.add_child(edit)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_END
	row.add_theme_constant_override("separation", 8)
	var cancel := Button.new()
	cancel.text = "Cancel"
	cancel.pressed.connect(_close_modal)
	var ok := Button.new()
	ok.text = "OK"
	ok.theme_type_variation = "PrimaryButton"
	var submit := func() -> void:
		var text := edit.text
		_close_modal()
		on_ok.call(text)
	ok.pressed.connect(submit)
	edit.text_submitted.connect(func(_t: String) -> void: submit.call())
	row.add_child(cancel)
	row.add_child(ok)
	_modal_box.add_child(row)
	_open_modal([edit, cancel, ok])
	edit.grab_focus()
	edit.select_all()


func _prepare_modal() -> void:
	_clear_children(_modal_box)
	_modal_prev_focus = get_viewport().gui_get_focus_owner()


func _open_modal(controls: Array) -> void:
	_modal_layer.visible = true
	_lock_background_focus()
	_trap_focus(controls)
	if not controls.is_empty():
		(controls[0] as Control).grab_focus()


func _close_modal() -> void:
	_modal_layer.visible = false
	_unlock_background_focus()
	if _modal_prev_focus != null and is_instance_valid(_modal_prev_focus):
		_modal_prev_focus.grab_focus()


## Keeps d-pad focus inside an overlay by wiring every direction of every
## control to another control of the same overlay.
func _trap_focus(controls: Array) -> void:
	for i in controls.size():
		var c: Control = controls[i]
		var target: Control = null
		for j in controls.size():
			if j != i:
				target = controls[j]
				break
		if target == null:
			continue
		var path := c.get_path_to(target)
		c.focus_neighbor_top = path
		c.focus_neighbor_bottom = path
		c.focus_neighbor_left = path
		c.focus_neighbor_right = path
		c.focus_next = path
		c.focus_previous = path


# --------------------------------------------------------------------------
# Graph CRUD
# --------------------------------------------------------------------------

func _on_graph_selected(index: int) -> void:
	var id := String(_graph_selector.get_item_metadata(index))
	if id == _current_graph_id or id == "":
		return
	# Deferred: _open_graph rebuilds the selector, which must not happen
	# inside the OptionButton's own item_selected signal.
	call_deferred("_open_graph", id)


func _on_new_graph() -> void:
	_show_prompt("New graph", "", func(text: String) -> void:
		var id := _unique_graph_id(GraphModel.sanitize_id(text))
		var g := GraphModel.create(id)
		g.add_node("event_on_start", Vector2(80, 80))
		App.project.graphs[id] = g.to_dict()
		_current_graph_id = id
		_model = null
		_refresh_graph_selector()
		_open_graph(id)
		App.toast("Created graph %s" % id))


func _on_rename_graph() -> void:
	if _model == null:
		return
	_show_prompt("Rename graph", _current_graph_id, func(text: String) -> void:
		var new_id := _unique_graph_id(GraphModel.sanitize_id(text))
		if new_id == _current_graph_id:
			return
		_flush_model()
		App.project.graphs.erase(_current_graph_id)
		_fitted_graphs.erase(_current_graph_id)
		_model.graph_id = new_id
		App.project.graphs[new_id] = _model.to_dict()
		_current_graph_id = new_id
		_refresh_graph_selector()
		_refresh_preview())


func _on_delete_graph() -> void:
	if _model == null:
		return
	var id := _current_graph_id
	_show_confirm("Delete graph", "Delete \"%s\" and its nodes? This cannot be undone." % id,
		func() -> void:
			App.project.graphs.erase(id)
			_model = null
			_current_graph_id = ""
			_load_project())


func _unique_graph_id(base: String) -> String:
	var id := base
	var n := 2
	while App.project.graphs.has(id):
		id = "%s_%d" % [base, n]
		n += 1
	return id


# --------------------------------------------------------------------------
# Delete
# --------------------------------------------------------------------------

func _confirm_delete_nodes(ids: Array) -> void:
	if _model == null or ids.is_empty():
		return
	var names := []
	for id in ids:
		names.append(_model.node_title(int(id)))
	var plural := "s" if ids.size() > 1 else ""
	_show_confirm("Delete node%s?" % plural,
		"Remove %s and its connections? This cannot be undone." % ", ".join(PackedStringArray(names)),
		func() -> void: _delete_nodes(ids))


func _delete_nodes(ids: Array) -> void:
	if _model == null:
		return
	for id in ids:
		_model.remove_node(int(id))
		if _selected_id == int(id):
			_selected_id = 0
	_link_state = {}
	_commit(true, true)
	_graph_edit.grab_focus()


# --------------------------------------------------------------------------
# Export
# --------------------------------------------------------------------------

func _export_lua() -> void:
	if _model == null:
		return
	_flush_model()
	var report := _model.compile_report()
	var filename := GraphCodegen.export_filename(_model.graph_id)
	App.project.scripts[filename] = String(report.code)
	_notify_project_changed()
	App.toast("Exported %s" % filename)


func _insert_call() -> void:
	if _model == null:
		return
	_flush_model()
	var report := _model.compile_report()
	var functions: Array = report.functions
	if functions.is_empty():
		App.toast("Add an event node first")
		return
	var entry := App.project.entry_script
	var text := String(App.project.scripts.get(entry, ""))
	if text == "":
		App.toast("%s is missing" % entry)
		return
	App.project.scripts[entry] = GraphCodegen.insert_bridge(text, _model.graph_id, functions)
	_notify_project_changed()
	App.toast("Inserted graph calls into %s" % entry)


# --------------------------------------------------------------------------
# Preview
# --------------------------------------------------------------------------

func _refresh_preview() -> void:
	if _preview == null:
		return
	if _model == null:
		_preview.text = "-- No graph loaded."
		_preview_file_label.text = ""
		_warnings_label.visible = false
		return
	var report := _model.compile_report()
	_preview.text = String(report.code)
	_preview_file_label.text = GraphCodegen.export_filename(_model.graph_id)
	var warnings: Array = report.warnings
	_warnings_label.visible = not warnings.is_empty()
	if not warnings.is_empty():
		_warnings_label.text = "! " + " · ".join(PackedStringArray(warnings.slice(0, 3)))


# --------------------------------------------------------------------------
# Input
# --------------------------------------------------------------------------

## d-pad / left stick nudge the selected node while the canvas has focus.
func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if (_modal_layer != null and _modal_layer.visible) \
			or (_palette_layer != null and _palette_layer.visible):
		return
	if _selected_id == 0 or _model == null:
		return
	if get_viewport().gui_get_focus_owner() != _graph_edit:
		return
	if not (event is InputEventKey or event is InputEventJoypadButton
			or event is InputEventJoypadMotion):
		return
	var dir := Vector2.ZERO
	if event.is_action_pressed(&"ui_left"):
		dir = Vector2.LEFT
	elif event.is_action_pressed(&"ui_right"):
		dir = Vector2.RIGHT
	elif event.is_action_pressed(&"ui_up"):
		dir = Vector2.UP
	elif event.is_action_pressed(&"ui_down"):
		dir = Vector2.DOWN
	if dir == Vector2.ZERO:
		return
	var v: GraphNode = _node_views.get(_selected_id)
	if v == null:
		return
	var step := 20.0 if _graph_edit.snapping_enabled else 8.0
	v.position_offset += dir * step
	_model.set_node_pos(_selected_id, v.position_offset)
	_commit(false, false, false)
	get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if _modal_layer != null and _modal_layer.visible:
		if event.is_action_pressed(&"ui_cancel"):
			_close_modal()
			get_viewport().set_input_as_handled()
		return
	if _palette_layer != null and _palette_layer.visible:
		if event.is_action_pressed(&"ui_cancel"):
			_close_palette()
			get_viewport().set_input_as_handled()
		elif event.is_action_pressed(&"ui_down") and _palette_search.has_focus():
			var first := _palette_first_button()
			if first != null:
				first.grab_focus()
			get_viewport().set_input_as_handled()
		return
	if not _is_focus_inside():
		return

	if event.is_action_pressed(&"tab_next"):
		_cycle_panel(1)
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed(&"tab_prev"):
		_cycle_panel(-1)
		get_viewport().set_input_as_handled()
		return

	var focus := get_viewport().gui_get_focus_owner()
	if focus == _graph_edit:
		if event.is_action_pressed(&"ui_accept"):
			_open_palette_center()
			get_viewport().set_input_as_handled()
			return
		if event.is_action_pressed(&"ui_cancel"):
			if _selected_id != 0:
				_deselect_all()
			else:
				_focus_first_toolbar()
			get_viewport().set_input_as_handled()
			return

	if event.is_action_pressed(&"btn_stop") and not _is_text_input(focus):
		if _selected_id != 0:
			_confirm_delete_nodes([_selected_id])
			get_viewport().set_input_as_handled()
			return
	if event is InputEventKey and event.pressed and not event.echo \
			and (event as InputEventKey).keycode == KEY_DELETE \
			and not _is_text_input(focus):
		if _selected_id != 0:
			_confirm_delete_nodes([_selected_id])
			get_viewport().set_input_as_handled()


func _is_focus_inside() -> bool:
	var f := get_viewport().gui_get_focus_owner()
	return f != null and is_ancestor_of(f)


func _is_text_input(c: Control) -> bool:
	return c is LineEdit or c is TextEdit or c is CodeEdit


func _panel_targets() -> Array:
	var out: Array = []
	if _palette_layer != null and _palette_layer.visible:
		out.append(_palette_search)
	out.append(_graph_edit)
	if _trace_mode:
		if _trace_step_button != null:
			out.append(_trace_step_button)
		if _trace_continue_button != null:
			out.append(_trace_continue_button)
		return out
	var first := _first_focusable(_inspector_body)
	if first != null:
		out.append(first)
	out.append(_preview)
	return out


func _cycle_panel(dir: int) -> void:
	var targets := _panel_targets()
	if targets.is_empty():
		return
	var current := get_viewport().gui_get_focus_owner()
	var idx := -1
	for i in targets.size():
		var t: Control = targets[i]
		if t == current or t.is_ancestor_of(current):
			idx = i
			break
		if not _trace_mode and t != _graph_edit and t != _preview and t != _palette_search \
				and _inspector_body.is_ancestor_of(current) and _inspector_body.is_ancestor_of(t):
			idx = i
			break
	if idx < 0:
		idx = 0
	var next := wrapi(idx + dir, 0, targets.size())
	var target: Control = targets[next]
	if is_instance_valid(target):
		target.grab_focus()


func _first_focusable(root: Node) -> Control:
	if root == null:
		return null
	for child in root.get_children():
		if child is Control:
			var c := child as Control
			if c.visible and c.focus_mode != Control.FOCUS_NONE:
				return c
		var nested := _first_focusable(child)
		if nested != null:
			return nested
	return null


# --------------------------------------------------------------------------
# Small helpers
# --------------------------------------------------------------------------

func _tool_button(text: String, tip: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tip
	b.theme_type_variation = "GhostButton"
	b.focus_mode = Control.FOCUS_ALL
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.add_theme_font_size_override("font_size", 14)
	b.pressed.connect(cb)
	return b


func _vsep() -> Control:
	var sep := VSeparator.new()
	sep.custom_minimum_size = Vector2(1, 0)
	sep.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return sep


func _section(text: String) -> Control:
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_top", 6)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	var l := Label.new()
	l.text = text
	l.theme_type_variation = "Badge"
	h.add_child(l)
	var line := HSeparator.new()
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(line)
	margin.add_child(h)
	return margin


func _hint(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.theme_type_variation = "Dim"
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


func _chip(text: String, color := Color.TRANSPARENT) -> Control:
	var p := PanelContainer.new()
	p.theme_type_variation = "Chip"
	p.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 12)
	if color != Color.TRANSPARENT:
		l.add_theme_color_override("font_color", color)
	p.add_child(l)
	return p


func _clear_children(node: Node) -> void:
	if node == null:
		return
	for child in node.get_children():
		node.remove_child(child)
		child.queue_free()


func _style_item_list(list: ItemList) -> void:
	list.add_theme_stylebox_override("panel",
		_stylebox(ThemeFactory.BG_DEEP, 10, ThemeFactory.LINE, 1, 8, 6))
	list.add_theme_stylebox_override("focus",
		_stylebox(Color(0, 0, 0, 0), 10, ThemeFactory.VIOLET, 1, 8, 6))
	list.add_theme_stylebox_override("selected",
		_stylebox(Color(ThemeFactory.VIOLET, 0.24), 6, Color(0, 0, 0, 0), 0, 8, 4))
	list.add_theme_stylebox_override("selected_focus",
		_stylebox(Color(ThemeFactory.VIOLET, 0.34), 6, ThemeFactory.VIOLET, 1, 8, 4))
	list.add_theme_stylebox_override("hovered",
		_stylebox(Color(1, 1, 1, 0.05), 6, Color(0, 0, 0, 0), 0, 8, 4))
	list.add_theme_color_override("font_color", ThemeFactory.TEXT)
	list.add_theme_color_override("font_selected_color", ThemeFactory.TEXT)
	list.add_theme_color_override("font_hovered_color", Color.WHITE)
	list.add_theme_font_size_override("font_size", 15)
	list.add_theme_constant_override("v_separation", 7)


func _stylebox(bg: Color, radius: int, border: Color, border_w: int,
		pad_h: int, pad_v: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(radius)
	s.set_border_width_all(border_w)
	s.border_color = border
	s.content_margin_left = pad_h
	s.content_margin_right = pad_h
	s.content_margin_top = pad_v
	s.content_margin_bottom = pad_v
	return s
