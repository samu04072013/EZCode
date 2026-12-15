class_name SettingsOverlay
extends Control
## Modal settings menu: UI scale, layout, input mode and the controller /
## keyboard bindings for the shell actions.
##
## Fully controller navigable (d-pad focus, accept selects, cancel backs out)
## and equally usable with mouse and keyboard. Binding rows enter a capture
## state: the next joypad button or key is assigned live to the InputMap.

signal closed
signal scale_changed(value: float)
signal layout_changed(value: String)

const UiKit := preload("res://src/ui/ui_kit.gd")
const InputGlyphScript := preload("res://src/ui/input_glyphs.gd")
const UiSettingsScript := preload("res://src/ui/ui_settings.gd")

const SCALE_LABELS := {0.75: "75%", 1.0: "100%", 1.25: "125%", 1.5: "150%"}

var settings

var _panel: PanelContainer
var _column: VBoxContainer
var _scroll: ScrollContainer
var _body: VBoxContainer
var _scale_buttons := {}
var _layout_buttons := {}
var _mode_buttons := {}
var _gamepad_buttons := {}
var _keyboard_buttons := {}
var _gamepad_status: Label
var _keyboard_status: Label
var _remap_buttons := {}
var _reset_button: Button
var _done_button: Button
var _header_hint: Label

var _capture := ""
var _capturing := false


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	z_index = 130
	visible = false
	_build()


# --------------------------------------------------------------------------
# Public API
# --------------------------------------------------------------------------

func open() -> void:
	visible = true
	_stop_capture()
	_sync_controls()
	if is_inside_tree():
		# Cap the scrollable body so the panel fits the window at every UI
		# scale; the header and the action buttons stay pinned.
		var available := get_viewport_rect().size.y - 180.0
		_scroll.custom_minimum_size.y = clampf(available, 160.0, 900.0)
		_wire_focus()
		(_scale_buttons.get(1.0) as Button).grab_focus()
	queue_redraw()


func close() -> void:
	if not visible:
		return
	_stop_capture()
	if settings != null:
		settings.save()
	visible = false
	closed.emit()


func is_open() -> bool:
	return visible


# --------------------------------------------------------------------------
# Construction
# --------------------------------------------------------------------------

func _build() -> void:
	if settings != null and not settings.devices_changed.is_connected(_on_devices_changed):
		settings.devices_changed.connect(_on_devices_changed)
	var scrim := ColorRect.new()
	scrim.name = "Scrim"
	scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	scrim.color = Color(ThemeFactory.BG_DEEP, 0.78)
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	scrim.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed:
			close())
	add_child(scrim)

	var center := CenterContainer.new()
	center.name = "Center"
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	_panel = PanelContainer.new()
	_panel.name = "SettingsPanel"
	_panel.theme_type_variation = "PalettePanel"
	_panel.custom_minimum_size = Vector2(560, 0)
	center.add_child(_panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 18)
	margin.add_theme_constant_override("margin_right", 18)
	margin.add_theme_constant_override("margin_top", 16)
	margin.add_theme_constant_override("margin_bottom", 16)
	_panel.add_child(margin)

	_column = VBoxContainer.new()
	_column.name = "SettingsColumn"
	_column.add_theme_constant_override("separation", 6)
	margin.add_child(_column)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	_column.add_child(header)
	var title := Label.new()
	title.text = "Settings"
	title.theme_type_variation = "H2"
	header.add_child(title)
	var grow := Control.new()
	grow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(grow)
	_header_hint = Label.new()
	_header_hint.name = "HeaderHint"
	_header_hint.theme_type_variation = "Faint"
	_header_hint.text = "B · Back"
	header.add_child(_header_hint)

	_column.add_child(HSeparator.new())

	# The settings body scrolls when the UI scale makes it taller than the
	# window; the title and the action row stay visible.
	_scroll = ScrollContainer.new()
	_scroll.name = "SettingsScroll"
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_scroll.follow_focus = true
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_column.add_child(_scroll)

	_body = VBoxContainer.new()
	_body.name = "SettingsBody"
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", 8)
	_scroll.add_child(_body)
	_body.add_child(_section("Display"))

	_scale_buttons = _option_row("UI scale", UiSettingsScript.SCALES.map(func(s: float) -> Array: return [s, String(SCALE_LABELS.get(s, "%d%%" % int(s * 100)))]),
		func(value: Variant) -> void:
			settings.set_scale(float(value))
			settings.save()
			scale_changed.emit(settings.scale))

	_layout_buttons = _option_row("Layout", [["wide", "Wide"], ["compact", "Compact"]],
		func(value: Variant) -> void:
			settings.set_layout(String(value))
			settings.save()
			layout_changed.emit(settings.layout))

	_body.add_child(HSeparator.new())
	_body.add_child(_section("Controls"))

	_mode_buttons = _option_row("Input mode", [["auto", "Auto"], ["controller", "Controller"], ["keyboard", "Keyboard"]],
		func(value: Variant) -> void:
			settings.set_input_mode(String(value))
			settings.save())

	_body.add_child(HSeparator.new())
	_body.add_child(_section("Devices"))
	var gamepad_row := _device_row("Gamepad", "gamepad")
	_gamepad_buttons = gamepad_row["buttons"]
	_gamepad_status = gamepad_row["status"]
	var keyboard_row := _device_row("Keyboard", "keyboard")
	_keyboard_buttons = keyboard_row["buttons"]
	_keyboard_status = keyboard_row["status"]

	var list := VBoxContainer.new()
	list.name = "RemapList"
	list.add_theme_constant_override("separation", 1)
	_body.add_child(list)
	for action in UiSettingsScript.ACTIONS:
		var row := _remap_row(action)
		list.add_child(row)
		_remap_buttons[action] = row

	var actions := HBoxContainer.new()
	actions.name = "SettingsActions"
	actions.add_theme_constant_override("separation", 8)
	_column.add_child(actions)

	_reset_button = Button.new()
	_reset_button.name = "ResetButton"
	_reset_button.theme_type_variation = "GhostButton"
	_reset_button.text = "Reset to defaults"
	_reset_button.focus_mode = Control.FOCUS_ALL
	_reset_button.pressed.connect(_on_reset)
	actions.add_child(_reset_button)

	var grow2 := Control.new()
	grow2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	actions.add_child(grow2)

	_done_button = Button.new()
	_done_button.name = "DoneButton"
	_done_button.text = "Done"
	_done_button.focus_mode = Control.FOCUS_ALL
	_done_button.pressed.connect(close)
	actions.add_child(_done_button)


func _section(text: String) -> Label:
	var label := Label.new()
	label.text = text.to_upper()
	label.theme_type_variation = "SectionLabel"
	return label


func _option_row(title: String, options: Array, on_pick: Callable) -> Dictionary:
	var row := HBoxContainer.new()
	row.name = "%sRow" % title.replace(" ", "")
	row.add_theme_constant_override("separation", 10)
	_body.add_child(row)

	var label := Label.new()
	label.text = title
	label.theme_type_variation = "Dim"
	label.custom_minimum_size = Vector2(112, 0)
	row.add_child(label)

	var group := ButtonGroup.new()
	var buttons := {}
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	row.add_child(box)
	for option in options:
		var value: Variant = option[0]
		var text := String(option[1])
		var button := Button.new()
		button.name = "Option_%s" % text.replace(" ", "")
		button.theme_type_variation = "ModeButton"
		button.text = text
		button.toggle_mode = true
		button.button_group = group
		button.focus_mode = Control.FOCUS_ALL
		button.custom_minimum_size = Vector2(0, 32)
		button.pressed.connect(func() -> void: on_pick.call(value))
		box.add_child(button)
		buttons[value] = button
	return buttons


## Device row: name, simulation options (auto / connected / none) and the
## live detected state. Simulation is persisted like any other preference so
## a test rig can keep a fake pad plugged in.
func _device_row(title: String, device: String) -> Dictionary:
	var row := HBoxContainer.new()
	row.name = "%sRow" % title
	row.add_theme_constant_override("separation", 10)
	_body.add_child(row)

	var label := Label.new()
	label.text = title
	label.theme_type_variation = "Dim"
	label.custom_minimum_size = Vector2(112, 0)
	row.add_child(label)

	var group := ButtonGroup.new()
	var buttons := {}
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	row.add_child(box)
	for option in [["auto", "Auto"], ["connected", "Connected"], ["none", "None"]]:
		var value: String = option[0]
		var button := Button.new()
		button.name = "%s_%s" % [title, option[1]]
		button.theme_type_variation = "ModeButton"
		button.text = option[1]
		button.toggle_mode = true
		button.button_group = group
		button.focus_mode = Control.FOCUS_ALL
		button.custom_minimum_size = Vector2(0, 30)
		button.pressed.connect(func() -> void:
			settings.set_device_override(device, value)
			settings.save())
		box.add_child(button)
		buttons[value] = button

	var status := Label.new()
	status.name = "%sStatus" % title
	status.theme_type_variation = "Faint"
	row.add_child(status)
	return {"buttons": buttons, "status": status}


func _remap_row(action: String) -> Button:
	var button := Button.new()
	button.name = "Remap_%s" % action
	button.theme_type_variation = "ListItem"
	button.focus_mode = Control.FOCUS_ALL
	button.custom_minimum_size = Vector2(0, 28)
	button.pressed.connect(func() -> void: _start_capture(action))
	var row := HBoxContainer.new()
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 6)
	button.add_child(row)

	var label := Label.new()
	label.text = String(UiSettingsScript.ACTION_LABELS.get(action, action))
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(label)

	var controller := InputGlyphScript.new()
	controller.name = "ControllerGlyph"
	controller.style = "controller"
	controller.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(controller)

	var keyboard := InputGlyphScript.new()
	keyboard.name = "KeyboardGlyph"
	keyboard.style = "keyboard"
	keyboard.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(keyboard)

	var neutral := Label.new()
	neutral.name = "NeutralGlyphHint"
	neutral.text = "Press any button"
	neutral.theme_type_variation = "Faint"
	neutral.visible = false
	neutral.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(neutral)
	button.set_meta("glyphs", [controller, keyboard])
	button.set_meta("neutral", neutral)
	return button


# --------------------------------------------------------------------------
# State sync
# --------------------------------------------------------------------------

func _sync_controls() -> void:
	if settings == null:
		return
	for value in _scale_buttons:
		(_scale_buttons[value] as Button).set_pressed_no_signal(is_equal_approx(float(value), settings.scale))
	for value in _layout_buttons:
		(_layout_buttons[value] as Button).set_pressed_no_signal(String(value) == settings.layout)
	for value in _mode_buttons:
		(_mode_buttons[value] as Button).set_pressed_no_signal(String(value) == settings.input_mode)
	for value in _gamepad_buttons:
		(_gamepad_buttons[value] as Button).set_pressed_no_signal(String(value) == settings.gamepad_override)
	for value in _keyboard_buttons:
		(_keyboard_buttons[value] as Button).set_pressed_no_signal(String(value) == settings.keyboard_override)
	_sync_devices()
	var neutral: bool = settings.primary_style() == ""
	for action in _remap_buttons:
		var button: Button = _remap_buttons[action]
		for glyph in button.get_meta("glyphs"):
			glyph.configure(settings, action)
		(button.get_meta("neutral") as Label).visible = neutral
		button.text = ""
		button.tooltip_text = "Rebind %s" % UiSettingsScript.ACTION_LABELS.get(action, action)
	if _capturing:
		_header_hint.text = "Esc · Cancel capture"
	else:
		_header_hint.text = "B · Back"


## Live device status labels ("connected" / "none").
func _sync_devices() -> void:
	if settings == null:
		return
	if _gamepad_status != null:
		var pad: bool = settings.is_gamepad_connected()
		_gamepad_status.text = "connected" if pad else "none"
		_gamepad_status.add_theme_color_override("font_color",
			ThemeFactory.MINT if pad else ThemeFactory.TEXT_FAINT)
	if _keyboard_status != null:
		var kb: bool = settings.is_keyboard_connected()
		_keyboard_status.text = "connected" if kb else "none"
		_keyboard_status.add_theme_color_override("font_color",
			ThemeFactory.MINT if kb else ThemeFactory.TEXT_FAINT)


func _on_devices_changed(_gamepad: bool, _keyboard: bool) -> void:
	_sync_devices()
	for action in _remap_buttons:
		var button: Button = _remap_buttons[action]
		(button.get_meta("neutral") as Label).visible = settings.primary_style() == ""


# --------------------------------------------------------------------------
# Capture
# --------------------------------------------------------------------------

func _start_capture(action: String) -> void:
	_capture = action
	_capturing = true
	var button: Button = _remap_buttons[action]
	_header_hint.text = "Esc · Cancel capture"
	button.tooltip_text = "Press a button or key…"
	button.grab_focus()


func _stop_capture() -> void:
	_capture = ""
	_capturing = false
	if settings != null:
		_sync_controls()
	queue_redraw()


func _assign(joy: int, key: int) -> void:
	var action := _capture
	settings.set_binding(action, joy, key)
	settings.save()
	_stop_capture()


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if _capturing:
		if event is InputEventJoypadButton and event.pressed:
			_assign(event.button_index, -1)
			get_viewport().set_input_as_handled()
		elif event is InputEventKey and event.pressed and not event.echo:
			if event.physical_keycode == KEY_ESCAPE:
				_stop_capture()
			else:
				_assign(-1, event.physical_keycode)
			get_viewport().set_input_as_handled()
		return
	var cancel_pressed: bool = event is InputEventKey and event.pressed \
		and not event.echo and event.physical_keycode == KEY_ESCAPE
	if not cancel_pressed and event is InputEventJoypadButton and event.pressed:
		cancel_pressed = event.button_index == settings.joy_for("cancel")
	if cancel_pressed:
		close()
		get_viewport().set_input_as_handled()


func _on_reset() -> void:
	settings.reset_bindings()
	settings.save()
	_sync_controls()


# --------------------------------------------------------------------------
# Focus trap
# --------------------------------------------------------------------------

func _wire_focus() -> void:
	var ring: Array[Control] = []
	for group in [_scale_buttons, _layout_buttons, _mode_buttons, _gamepad_buttons, _keyboard_buttons]:
		var buttons: Array = []
		for value in group:
			buttons.append(group[value])
		ring.append_array(buttons)
		for i in buttons.size():
			var b: Button = buttons[i]
			b.focus_neighbor_left = b.get_path_to(buttons[maxi(0, i - 1)])
			b.focus_neighbor_right = b.get_path_to(buttons[mini(buttons.size() - 1, i + 1)])
	for action in UiSettingsScript.ACTIONS:
		ring.append(_remap_buttons[action])
	ring.append(_reset_button)
	ring.append(_done_button)

	var count := ring.size()
	for i in count:
		var control := ring[i]
		control.focus_neighbor_top = control.get_path_to(ring[(i - 1 + count) % count])
		control.focus_neighbor_bottom = control.get_path_to(ring[(i + 1) % count])
		if not (control is Button and control.theme_type_variation == "ModeButton"):
			control.focus_neighbor_left = control.get_path_to(control)
			control.focus_neighbor_right = control.get_path_to(control)
