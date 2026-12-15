class_name VirtualKeyboard
extends Control
## Controller-first on-screen keyboard for the Lua editor (P2).
##
## D-pad/stick move between keys, A types, B closes, L/R switch layers
## (letters / numbers / symbols / Lua keywords+operators / snippets).
## Shift, Space, Backspace, Enter and Tab are regular keys on the grid.
## A suggestion row above the keys predicts words from the current buffer
## or the prefix being typed. Physical keyboards keep working while it is
## open: printable keys and editing keys are forwarded.

signal typed(text: String)
signal action_pressed(action: StringName)
signal snippet_picked(code: String)
signal closed

const KEY_HEIGHT := 44

var model := VKModel.new()

var _title: Label
var _layer_button: Button
var _hint: Label
var _suggest_row: HBoxContainer
var _suggestions: Array[String] = []
var _suggest_context := ""
var _grid: VBoxContainer
var _panel: PanelContainer
var _key_buttons: Array = []


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	z_index = 40

	var backdrop := ColorRect.new()
	backdrop.color = Color(0.02, 0.03, 0.06, 0.62)
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(backdrop)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_right", 12)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_bottom", 12)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(margin)

	var outer := VBoxContainer.new()
	outer.alignment = BoxContainer.ALIGNMENT_END
	outer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(outer)

	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	outer.add_child(center)

	_panel = PanelContainer.new()
	_panel.custom_minimum_size = Vector2(860, 0)
	_panel.add_theme_stylebox_override("panel", _panel_style())
	center.add_child(_panel)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	_panel.add_child(v)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	v.add_child(head)
	_title = Label.new()
	_title.text = "ON-SCREEN KEYS"
	_title.theme_type_variation = "Accent"
	_title.add_theme_font_size_override("font_size", 15)
	head.add_child(_title)
	_layer_button = Button.new()
	_layer_button.theme_type_variation = "GhostButton"
	_layer_button.focus_mode = Control.FOCUS_NONE
	_layer_button.tooltip_text = "Next layer (L/R, click)"
	_layer_button.pressed.connect(func() -> void: _switch_layer(1))
	head.add_child(_layer_button)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(spacer)
	_hint = Label.new()
	_hint.text = "D-pad move · A type · B close · L/R layer"
	_hint.theme_type_variation = "Faint"
	_hint.add_theme_font_size_override("font_size", 13)
	head.add_child(_hint)

	_suggest_row = HBoxContainer.new()
	_suggest_row.add_theme_constant_override("separation", 6)
	v.add_child(_suggest_row)

	_grid = VBoxContainer.new()
	_grid.add_theme_constant_override("separation", 6)
	v.add_child(_grid)

	_rebuild()
	_apply_suggestions()


## Show the keyboard. `context` is a short label such as the script name.
func open(context := "") -> void:
	model.reset()
	_title.text = "ON-SCREEN KEYS" + (" · " + context.to_upper() if context != "" else "")
	visible = true
	_rebuild()
	_focus_current()


func close() -> void:
	if not visible:
		return
	visible = false
	closed.emit()


## Jump to a specific layer (used by the capture harness and tests).
func show_layer(index: int) -> void:
	model.set_layer(index)
	_rebuild()
	_focus_current()


func set_suggestions(words: Array, context := "") -> void:
	_suggestions.clear()
	_suggest_context = context
	for w in words:
		_suggestions.append(String(w))
	if is_inside_tree():
		_apply_suggestions()


func _panel_style() -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = ThemeFactory.PANEL_2
	s.set_corner_radius_all(14)
	s.set_border_width_all(1)
	s.border_color = ThemeFactory.LINE
	s.content_margin_left = 16
	s.content_margin_right = 16
	s.content_margin_top = 12
	s.content_margin_bottom = 12
	s.shadow_color = Color(0, 0, 0, 0.5)
	s.shadow_size = 12
	return s


func _predicted_style() -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = ThemeFactory.PANEL_3
	s.set_corner_radius_all(8)
	s.set_border_width_all(1)
	s.border_color = ThemeFactory.MINT
	s.content_margin_left = 10
	s.content_margin_right = 10
	s.content_margin_top = 4
	s.content_margin_bottom = 4
	return s


func _key_focus_style() -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.draw_center = false
	s.set_corner_radius_all(8)
	s.set_border_width_all(2)
	s.border_color = ThemeFactory.CYAN
	s.expand_margin_left = 1
	s.expand_margin_right = 1
	s.expand_margin_top = 1
	s.expand_margin_bottom = 1
	return s


# --------------------------------------------------------------------------
# Input
# --------------------------------------------------------------------------

func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed(&"tab_next"):
		_switch_layer(1)
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed(&"tab_prev"):
		_switch_layer(-1)
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed(&"ui_cancel"):
		close()
		get_viewport().set_input_as_handled()
		return
	# Physical keyboard typing is forwarded to the editor target.
	if event is InputEventKey and event.pressed and not event.echo:
		var k := event as InputEventKey
		if k.ctrl_pressed or k.alt_pressed or k.meta_pressed:
			return
		match k.keycode:
			KEY_ENTER, KEY_KP_ENTER:
				action_pressed.emit(&"enter")
				get_viewport().set_input_as_handled()
			KEY_BACKSPACE:
				action_pressed.emit(&"backspace")
				get_viewport().set_input_as_handled()
			KEY_TAB:
				action_pressed.emit(&"tab")
				get_viewport().set_input_as_handled()
			KEY_ESCAPE:
				close()
				get_viewport().set_input_as_handled()
			_:
				if k.unicode >= 32:
					typed.emit(String.chr(k.unicode))
					get_viewport().set_input_as_handled()


# --------------------------------------------------------------------------
# Building
# --------------------------------------------------------------------------

func _rebuild() -> void:
	for child in _grid.get_children():
		_grid.remove_child(child)
		child.queue_free()
	_key_buttons.clear()
	_update_layer_button()

	var all_rows := model.rows()
	for r in all_rows.size():
		var row_box := HBoxContainer.new()
		row_box.alignment = BoxContainer.ALIGNMENT_CENTER
		row_box.add_theme_constant_override("separation", 6)
		_grid.add_child(row_box)
		var row_buttons: Array = []
		var keys: Array = all_rows[r]
		for c in keys.size():
			var key := String(keys[c])
			var b := Button.new()
			b.text = model.display_key(key)
			b.custom_minimum_size = Vector2(_key_width(key), KEY_HEIGHT)
			b.focus_mode = Control.FOCUS_ALL
			b.add_theme_font_size_override("font_size", 20 if key.length() == 1 else 15)
			b.add_theme_stylebox_override("focus", _key_focus_style())
			b.pressed.connect(_on_key_pressed.bind(r, c))
			b.focus_entered.connect(_on_key_focused.bind(r, c))
			if key.begins_with("@"):
				b.add_theme_color_override("font_color", ThemeFactory.TEXT_DIM)
			elif model.layer_kind() == "snippets":
				b.add_theme_color_override("font_color", ThemeFactory.MINT)
			row_box.add_child(b)
			row_buttons.append(b)
		_key_buttons.append(row_buttons)
	_refresh_key_labels()


func _update_layer_button() -> void:
	if _layer_button == null:
		return
	var suffix := " · SHIFT" if model.shift else ""
	_layer_button.text = model.layer_name() + suffix + "  ›"
	_layer_button.add_theme_color_override("font_color",
		ThemeFactory.MINT if model.shift else ThemeFactory.AMBER)


func _key_width(key: String) -> float:
	if key.begins_with("@"):
		match key.substr(1):
			"space":
				return 200.0
			"shift":
				return 96.0
			"enter":
				return 104.0
			"tab":
				return 76.0
			"back":
				return 82.0
			_:
				return 72.0
	if model.layer_kind() == "snippets":
		return maxf(104.0, 16.0 + key.length() * 9.0)
	return maxf(46.0, 12.0 + key.length() * 9.0)


func _apply_suggestions() -> void:
	for child in _suggest_row.get_children():
		_suggest_row.remove_child(child)
		child.queue_free()
	if _suggestions.is_empty():
		_suggest_row.visible = false
		return
	_suggest_row.visible = true
	var tag := Label.new()
	tag.text = "WORDS" if _suggest_context == "" else _suggest_context.to_upper() + " ▸"
	tag.theme_type_variation = "Badge"
	tag.add_theme_font_size_override("font_size", 12)
	tag.add_theme_color_override("font_color", ThemeFactory.CYAN)
	_suggest_row.add_child(tag)
	var first := true
	for word in _suggestions:
		var b := Button.new()
		b.theme_type_variation = "GhostButton"
		b.text = word
		b.add_theme_font_size_override("font_size", 15)
		b.add_theme_stylebox_override("focus", _key_focus_style())
		if first and _suggest_context != "":
			b.add_theme_stylebox_override("normal", _predicted_style())
			b.add_theme_stylebox_override("hover", _predicted_style())
		b.pressed.connect(func() -> void: typed.emit(word))
		_suggest_row.add_child(b)
		first = false


func _focus_current() -> void:
	if _key_buttons.is_empty():
		return
	var r := clampi(model.row, 0, _key_buttons.size() - 1)
	var row_buttons: Array = _key_buttons[r]
	if row_buttons.is_empty():
		return
	var c := clampi(model.col, 0, row_buttons.size() - 1)
	(row_buttons[c] as Button).grab_focus()


func _on_key_focused(r: int, c: int) -> void:
	model.set_cursor(r, c)


func _on_key_pressed(r: int, c: int) -> void:
	model.set_cursor(r, c)
	var res := model.activate()
	match String(res["type"]):
		"text":
			typed.emit(String(res["text"]))
		"action":
			var action := String(res["action"])
			if action != "shift":
				action_pressed.emit(StringName(action))
		"snippet":
			snippet_picked.emit(String(res["text"]))
	_refresh_key_labels()


func _refresh_key_labels() -> void:
	var all_rows := model.rows()
	for r in _key_buttons.size():
		var row_buttons: Array = _key_buttons[r]
		var keys: Array = all_rows[r]
		for c in row_buttons.size():
			var key := String(keys[c])
			var b := row_buttons[c] as Button
			b.text = model.display_key(key)
			if key == "@shift":
				b.text = "SHIFT" if model.shift else "Shift"
				b.add_theme_color_override("font_color",
					ThemeFactory.MINT if model.shift else ThemeFactory.TEXT_DIM)
	_update_layer_button()


func _switch_layer(delta: int) -> void:
	model.switch_layer(delta)
	_rebuild()
	_focus_current()
