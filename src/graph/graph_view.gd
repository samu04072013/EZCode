extends Control
## P3 - visual logic graph editor.
##
## Layout: toolbar (graph selector + canvas actions), GraphEdit canvas,
## inspector + live Lua preview on the right, a searchable node palette and
## controller-friendly dialogs on top.
##
## Controller: d-pad navigates controls, A opens the palette on the canvas,
## B closes/deselects, X deletes the selected node (with confirm), L/R cycle
## between canvas / inspector / preview. Mouse and keyboard do the same.

const SIDE_WIDTH := 330
const PALETTE_SIZE := Vector2(560, 440)
const NODE_SIZE_ESTIMATE := Vector2(212, 120)

var _model: GraphModel
var _current_graph_id := ""
var _selected_id := 0
var _node_views := {}
var _syncing := false
var _spawn_counter := 0
var _fitted_graphs := {}
var _ignore_project_changed := false

var _graph_edit: GraphEdit
var _graph_selector: OptionButton
var _zoom_label: Label
var _snap_button: Button
var _toolbar_first: Button
var _inspector_body: VBoxContainer
var _preview: CodeEdit
var _preview_file_label: Label
var _warnings_label: Label

var _palette_layer: Control
var _palette_search: LineEdit
var _palette_list: ItemList
var _palette_items: Array = []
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


func _process(_delta: float) -> void:
	if _zoom_label != null and _graph_edit != null:
		var z := int(round(_graph_edit.zoom * 100.0))
		var text := "%d%%" % z
		if _zoom_label.text != text:
			_zoom_label.text = text


# --------------------------------------------------------------------------
# Construction
# --------------------------------------------------------------------------

func _build() -> void:
	var root := VBoxContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 8)
	add_child(root)

	root.add_child(_build_toolbar())

	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 10)
	root.add_child(body)
	body.add_child(_build_canvas())
	body.add_child(_build_side_panel())

	var hint := Label.new()
	hint.theme_type_variation = "Faint"
	hint.text = "A add node · B deselect · X delete · L/R switch panels · d-pad moves the selected node · right-click canvas for the palette"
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
	_graph_selector.custom_minimum_size = Vector2(128, 0)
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
	row.add_child(_tool_button("Arrange", "Auto-arrange and fit the graph", _arrange_nodes))

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)

	row.add_child(_tool_button("Export Lua", "Write this graph to graph_<id>.lua", _export_lua))
	row.add_child(_tool_button("Insert call", "Add graph calls to main.lua", _insert_call))
	return bar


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
	return side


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
	_refresh_graph_selector()
	if not _fitted_graphs.has(id):
		_fitted_graphs[id] = true
		call_deferred("_fit_content")


func _flush_model() -> void:
	if _model != null and App.project != null:
		App.project.graphs[_model.graph_id] = _model.to_dict()


func _commit(rebuild_canvas := false, rebuild_inspector := false) -> void:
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
	_commit(false, false)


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
	_commit(false, false)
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
		var picked := _palette_selected_type()
		if picked != "":
			_add_node_from_palette(picked))
	v.add_child(_palette_search)

	_palette_list = ItemList.new()
	_palette_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_palette_list.custom_minimum_size = Vector2(0, 280)
	_palette_list.item_activated.connect(_on_palette_item_activated)
	_style_item_list(_palette_list)
	v.add_child(_palette_list)


func _open_palette(at: Vector2, pending := {}) -> void:
	if _model == null:
		return
	_palette_target_pos = at
	_pending_link = pending
	_palette_prev_focus = get_viewport().gui_get_focus_owner()
	_palette_search.text = ""
	_refill_palette("")
	_palette_layer.visible = true
	_palette_search.grab_focus()
	_trap_focus([_palette_search, _palette_list])


func _open_palette_center() -> void:
	_open_palette(_canvas_center_pos())


func _close_palette() -> void:
	_palette_layer.visible = false
	_pending_link = {}
	if _palette_prev_focus != null and is_instance_valid(_palette_prev_focus):
		_palette_prev_focus.grab_focus()
	else:
		_graph_edit.grab_focus()


func _refill_palette(query: String) -> void:
	_palette_items = GraphNodeDefs.filter(query)
	_palette_list.clear()
	for t in _palette_items:
		var idx := _palette_list.add_item("%s  ·  %s" % [GraphNodeDefs.title(t),
			GraphNodeDefs.family_label(t)])
		_palette_list.set_item_tooltip(idx, GraphNodeDefs.description(t))
		_palette_list.set_item_custom_fg_color(idx, GraphNodeDefs.family_color(t))
	if _palette_list.item_count > 0:
		_palette_list.select(0)


func _palette_selected_type() -> String:
	if _palette_items.is_empty():
		return ""
	var sel := _palette_list.get_selected_items()
	var idx := int(sel[0]) if sel.size() > 0 else 0
	if idx < 0 or idx >= _palette_items.size():
		idx = 0
	return String(_palette_items[idx])


func _on_palette_item_activated(index: int) -> void:
	if index < 0 or index >= _palette_items.size():
		return
	_add_node_from_palette(String(_palette_items[index]))


func _add_node_from_palette(type_name: String) -> void:
	if _model == null:
		return
	var pending := _pending_link.duplicate()
	var node := _model.add_node(type_name, _palette_target_pos)
	if node.is_empty():
		return
	var nid := int(node.id)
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
	_trap_focus(controls)
	if not controls.is_empty():
		(controls[0] as Control).grab_focus()


func _close_modal() -> void:
	_modal_layer.visible = false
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
	_commit(false, false)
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
			_palette_list.grab_focus()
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
		if t != _graph_edit and t != _preview and t != _palette_search \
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
