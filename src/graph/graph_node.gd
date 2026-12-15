class_name GraphNodeView
extends GraphNode
## One node on the GraphEdit canvas: family-tinted title bar, editable title,
## port rows with colored sockets and a one-line property summary.

var node_id := 0
var node_type := ""
var props: Dictionary = {}
## Port index (as stored in connections) -> slot row on this GraphNode.
var input_slots: Array = []
var output_slots: Array = []
var _summary: Label
var _title_override := ""


func setup(data: Dictionary) -> void:
	node_id = int(data.get("id", 0))
	node_type = GraphNodeDefs.normalize_type(String(data.get("type", "")))
	props = data.get("props", {}).duplicate(true)
	name = "node_%d" % node_id
	_title_override = String(props.get("_title", ""))
	_rebuild()


func refresh_from(data: Dictionary) -> void:
	props = data.get("props", {}).duplicate(true)
	_title_override = String(props.get("_title", ""))
	_apply_title()
	_apply_summary()


func get_title_text() -> String:
	if _title_override.strip_edges() != "":
		return _title_override
	return GraphNodeDefs.title(node_type)


# --------------------------------------------------------------------------
# Construction
# --------------------------------------------------------------------------

func _rebuild() -> void:
	clear_all_slots()
	for child in get_children():
		remove_child(child)
		child.queue_free()
	input_slots.clear()
	output_slots.clear()

	var def := GraphNodeDefs.definition(node_type)
	title = get_title_text()
	custom_minimum_size = Vector2(212, 0)
	add_theme_constant_override("separation", 4)
	_apply_styles()

	var ins: Array = def.get("inputs", [])
	var outs: Array = def.get("outputs", [])
	var rows := maxi(ins.size(), outs.size())
	for i in rows:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE

		var has_in := i < ins.size()
		var has_out := i < outs.size()
		var in_type := int(ins[i].get("type", GraphNodeDefs.PORT_EXEC)) if has_in else -1
		var out_type := int(outs[i].get("type", GraphNodeDefs.PORT_EXEC)) if has_out else -1

		var in_label := Label.new()
		in_label.text = String(ins[i].get("name", "")) if has_in else ""
		in_label.add_theme_font_size_override("font_size", 13)
		in_label.add_theme_color_override("font_color",
			GraphNodeDefs.port_color(in_type) if has_in else ThemeFactory.TEXT_FAINT)
		in_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(in_label)

		var spacer := Control.new()
		spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(spacer)

		var out_label := Label.new()
		out_label.text = String(outs[i].get("name", "")) if has_out else ""
		out_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		out_label.add_theme_font_size_override("font_size", 13)
		out_label.add_theme_color_override("font_color",
			GraphNodeDefs.port_color(out_type) if has_out else ThemeFactory.TEXT_FAINT)
		out_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(out_label)

		add_child(row)
		if has_in:
			input_slots.append(i)
		if has_out:
			output_slots.append(i)
		set_slot(i,
			has_in, in_type,
			GraphNodeDefs.port_color(in_type) if has_in else Color.TRANSPARENT,
			has_out, out_type,
			GraphNodeDefs.port_color(out_type) if has_out else Color.TRANSPARENT)

	_summary = Label.new()
	_summary.add_theme_font_size_override("font_size", 12)
	_summary.add_theme_color_override("font_color", ThemeFactory.TEXT_FAINT)
	_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_summary.custom_minimum_size = Vector2(0, 0)
	_summary.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_summary)
	_apply_summary()


func _apply_title() -> void:
	title = get_title_text()


func _apply_summary() -> void:
	if _summary == null:
		return
	var t := node_type
	var text := ""
	match t:
		"event_on_start":
			text = "once at game start"
		"event_on_update":
			text = "every frame (dt)"
		"event_on_input":
			text = "while btn(\"%s\") is held" % String(props.get("key", "a"))
		"action_print":
			text = "print(\"%s\")" % _short(String(props.get("text", props.get("message", ""))), 24)
		"action_set_var":
			text = "%s = %s" % [_short(String(props.get("name", "?")), 12),
				_short(String(props.get("value", "?")), 18)]
		"action_play_sound":
			text = "sfx(\"%s\")" % _short(String(props.get("sound", "?")), 20)
		"branch_if":
			text = "if %s" % _short(String(props.get("condition", "true")), 26)
		"math_op":
			text = "%s %s %s" % [_short(String(props.get("a", "0")), 8),
				String(props.get("op", "+")), _short(String(props.get("b", "0")), 8)]
		"call_lua":
			var code := String(props.get("code", ""))
			text = _short(code.split("\n")[0] if code != "" else "empty", 28)
		_:
			text = t
	_summary.text = text


func _short(s: String, n: int) -> String:
	var clean := s.replace("\n", " ")
	if clean.length() <= n:
		return clean
	return clean.substr(0, n - 1) + "…"


# --------------------------------------------------------------------------
# Styling
# --------------------------------------------------------------------------

func _apply_styles() -> void:
	var family := GraphNodeDefs.family_color(node_type)
	var panel := StyleBoxFlat.new()
	panel.bg_color = ThemeFactory.PANEL
	panel.border_color = Color(family, 0.45)
	panel.set_border_width_all(1)
	panel.set_corner_radius_all(10)
	panel.content_margin_left = 10
	panel.content_margin_right = 10
	panel.content_margin_top = 6
	panel.content_margin_bottom = 8
	add_theme_stylebox_override("panel", panel)

	var selected := panel.duplicate() as StyleBoxFlat
	selected.border_color = family
	selected.set_border_width_all(2)
	selected.expand_margin_left = 1
	selected.expand_margin_right = 1
	selected.expand_margin_top = 1
	selected.expand_margin_bottom = 1
	add_theme_stylebox_override("panel_selected", selected)

	var titlebar := StyleBoxFlat.new()
	titlebar.bg_color = Color(family, 0.16)
	titlebar.border_color = Color(family, 0.5)
	titlebar.border_width_bottom = 1
	titlebar.corner_radius_top_left = 9
	titlebar.corner_radius_top_right = 9
	titlebar.content_margin_left = 8
	titlebar.content_margin_right = 8
	titlebar.content_margin_top = 4
	titlebar.content_margin_bottom = 4
	add_theme_stylebox_override("titlebar", titlebar)

	var titlebar_sel := titlebar.duplicate() as StyleBoxFlat
	titlebar_sel.bg_color = Color(family, 0.28)
	titlebar_sel.border_color = family
	add_theme_stylebox_override("titlebar_selected", titlebar_sel)

	var slot := StyleBoxEmpty.new()
	add_theme_stylebox_override("slot", slot)
	add_theme_stylebox_override("slot_selected", slot)
