extends TestCase
## P1 - editor shell UI, theme variations, shared UI kit and command palette.
## Everything here runs headless: no window, no App autoload needed.

const SHELL_PATH := "res://src/ui/editor_shell.gd"
const UIKitScript := preload("res://src/ui/ui_kit.gd")
const PaletteScript := preload("res://src/ui/command_palette.gd")
const ScaffoldScript := preload("res://src/ui/tool_scaffold.gd")
const ContextPanelScript := preload("res://src/ui/context_panel.gd")
const UISettingsScript := preload("res://src/ui/ui_settings.gd")
const InputGlyphScript := preload("res://src/ui/input_glyphs.gd")
const SettingsOverlayScript := preload("res://src/ui/settings_overlay.gd")


func _make_shell():
	var script: Script = load(SHELL_PATH)
	var shell = script.new()
	shell._build()
	return shell


# --------------------------------------------------------------------------
# Theme
# --------------------------------------------------------------------------

func test_theme_has_shell_variations() -> void:
	var t := ThemeFactory.build()
	assert_true(t.has_stylebox("panel", "Toolbar"))
	assert_true(t.has_stylebox("panel", "RailPanel"))
	assert_true(t.has_stylebox("panel", "BottomTabs"))
	assert_true(t.has_stylebox("panel", "StatusBar"))
	assert_true(t.has_stylebox("panel", "PalettePanel"))
	assert_true(t.has_stylebox("panel", "Keycap"))
	assert_true(t.has_stylebox("normal", "PaletteRow"))
	assert_true(t.has_stylebox("focus", "PaletteRow"))
	assert_true(t.has_stylebox("focus", "Button"))


func test_dashboard_density_type_scale() -> void:
	# Compact, information-dense scale matching the shipped progress.html.
	var t := ThemeFactory.build()
	assert_true(t.default_font_size >= 15 and t.default_font_size <= 17, "base body ~15-16px")
	assert_true(t.get_font_size("font_size", "RailButton") >= 15, "rail labels >= 15")
	assert_true(t.get_font_size("font_size", "H1") >= 30, "page title >= 30")
	assert_true(t.get_font_size("font_size", "H2") >= 20, "section headings >= 20")
	assert_true(t.get_font_size("font_size", "SectionLabel") <= 13, "micro labels <= 13")
	assert_true(t.get_font_size("font_size", "Dim") >= 12)
	assert_true(t.get_font_size("font_size", "Faint") >= 11)
	assert_true(t.get_font_size("font_size", "CodeEdit") >= 15 and t.get_font_size("font_size", "CodeEdit") <= 17)
	assert_true(t.get_constant("line_spacing", "CodeEdit") >= 2, "editor line pitch >= 2")


func test_secondary_text_contrast() -> void:
	# WCAG-ish contrast against the darkest and lightest shell surfaces.
	for pair in [[ThemeFactory.TEXT_FAINT, ThemeFactory.BG], [ThemeFactory.TEXT_FAINT, ThemeFactory.PANEL_2],
			[ThemeFactory.TEXT_DIM, ThemeFactory.PANEL_3]]:
		var fg: Color = pair[0]
		var bg: Color = pair[1]
		var lf := _luminance(fg)
		var lb := _luminance(bg)
		var ratio := (maxf(lf, lb) + 0.05) / (minf(lf, lb) + 0.05)
		assert_true(ratio >= 4.5, "secondary text contrast %.2f should be >= 4.5" % ratio)


func _luminance(c: Color) -> float:
	return 0.2126 * _channel(c.r) + 0.7152 * _channel(c.g) + 0.0722 * _channel(c.b)


func _channel(x: float) -> float:
	return x / 12.92 if x <= 0.04045 else pow((x + 0.055) / 1.055, 2.4)


func test_focus_ring_is_prominent() -> void:
	var t := ThemeFactory.build()
	var focus := t.get_stylebox("focus", "Button") as StyleBoxFlat
	assert_not_null(focus)
	assert_true(focus.border_width_left >= 3, "focus ring should be at least 3px")
	assert_eq(focus.border_color, Color.WHITE, "focus ring must contrast with mint accents")
	assert_true(focus.shadow_size > 0, "focus ring should glow")


# --------------------------------------------------------------------------
# UI kit
# --------------------------------------------------------------------------

func test_ui_kit_section_header() -> void:
	var header := UIKitScript.section_header("Files")
	assert_true(header is HBoxContainer)
	var label := header.find_child("SectionText", true, false) as Label
	assert_not_null(label)
	assert_eq(label.text, "FILES")
	header.free()


func test_ui_kit_chip() -> void:
	var chip := UIKitScript.chip("Saved", ThemeFactory.MINT)
	assert_true(chip is PanelContainer)
	assert_eq(chip.theme_type_variation, &"Chip")
	var label := chip.find_child("ChipLabel", true, false) as Label
	assert_not_null(label)
	assert_eq(label.text, "Saved")
	chip.free()


func test_ui_kit_empty_state() -> void:
	var state := UIKitScript.empty_state("Nothing here", "Build something first.", ThemeFactory.PINK)
	assert_true(state is CenterContainer)
	var title := state.find_child("TitleLabel", true, false) as Label
	var body := state.find_child("BodyLabel", true, false) as Label
	assert_not_null(title)
	assert_not_null(body)
	assert_eq(title.text, "Nothing here")
	assert_eq(body.text, "Build something first.")
	state.free()


func test_ui_kit_empty_state_with_footer() -> void:
	var footer := UIKitScript.key_hint_bar([["A", "Go"]])
	var state := UIKitScript.empty_state("Title", "Body", ThemeFactory.MINT, footer)
	assert_not_null(state.find_child("KeyHintBar", true, false))
	state.free()


func test_ui_kit_key_hint_bar_accepts_arrays_and_dicts() -> void:
	var bar := UIKitScript.key_hint_bar([
		["A", "Select"],
		{"key": "B", "label": "Back"},
	])
	assert_true(bar is HBoxContainer)
	assert_eq(bar.get_child_count(), 2)
	var first := bar.get_child(0)
	assert_eq(first.get_child_count(), 2)  # keycap + hint label
	bar.free()


func test_ui_kit_panel_card() -> void:
	var card := UIKitScript.panel_card()
	assert_true(card is PanelContainer)
	assert_eq(card.theme_type_variation, &"Card")
	card.free()


func test_ui_kit_accent_dot() -> void:
	var dot := UIKitScript.accent_dot(ThemeFactory.CYAN, 10)
	assert_true(dot is Control)
	assert_eq(dot.custom_minimum_size, Vector2(10, 10))
	var box := dot.get_theme_stylebox("panel") as StyleBoxFlat
	assert_not_null(box)
	assert_eq(box.bg_color, ThemeFactory.CYAN)
	dot.free()


func test_ui_kit_keycap() -> void:
	var cap := UIKitScript.keycap("F10")
	assert_true(cap is PanelContainer)
	var label := cap.find_child("KeycapLabel", true, false) as Label
	assert_eq(label.text, "F10")
	cap.free()


func test_ui_kit_face_button() -> void:
	var button = UIKitScript.face_button("A")
	assert_true(button is PanelContainer)
	assert_eq(button.custom_minimum_size, Vector2(22, 22))
	var label := button.find_child("FaceLabel", true, false) as Label
	assert_not_null(label)
	assert_eq(label.text, "A")
	button.free()


func test_ui_kit_tool_icon() -> void:
	var icon = UIKitScript.tool_icon(&"sprite", ThemeFactory.PINK, 16)
	assert_true(icon is Control)
	assert_eq(icon.custom_minimum_size, Vector2(16, 16))
	assert_eq(icon.kind, &"sprite")
	icon.free()


# --------------------------------------------------------------------------
# Command palette
# --------------------------------------------------------------------------

func test_palette_fuzzy_scoring() -> void:
	assert_eq(PaletteScript.fuzzy_score("", "Anything"), 0)
	assert_true(PaletteScript.fuzzy_score("cod", "Code editor") > 0)
	assert_eq(PaletteScript.fuzzy_score("zzz", "Code editor"), -1)
	# Consecutive / word-start matches beat scattered ones.
	assert_true(
		PaletteScript.fuzzy_score("run", "Run project")
		> PaletteScript.fuzzy_score("run", "return unused number"))


func test_palette_filters_commands() -> void:
	var palette = PaletteScript.new()
	palette._build()
	palette.setup([
		{"id": "run", "label": "Run project", "group": "Run"},
		{"id": "save", "label": "Save project", "group": "Project"},
		{"id": "layout", "label": "Toggle layout", "group": "View"},
	])
	palette._refresh("save")
	assert_eq(palette._rows.size(), 1)
	assert_eq(String(palette._rows[0].name), "Row_save")
	palette._refresh("project")
	assert_eq(palette._rows.size(), 2)
	palette._refresh("")
	assert_eq(palette._rows.size(), 3)
	palette._refresh("qqq")
	assert_eq(palette._rows.size(), 0)
	assert_not_null(palette._list.find_child("NoMatches", true, false))
	palette.free()


# --------------------------------------------------------------------------
# Shell
# --------------------------------------------------------------------------

func test_views_registry_contract() -> void:
	var script: Script = load(SHELL_PATH)
	var constants := script.get_script_constant_map()
	var views: Dictionary = constants[&"VIEWS"]
	assert_eq(views.size(), 5)
	assert_eq(String(views[&"code"]["scene"]), "res://src/code/code_view.tscn")
	assert_eq(String(views[&"graph"]["scene"]), "res://src/graph/graph_view.tscn")
	assert_eq(String(views[&"sprite"]["scene"]), "res://src/assets/sprite_view.tscn")
	assert_eq(String(views[&"sound"]["scene"]), "res://src/assets/sound_view.tscn")
	assert_eq(String(views[&"files"]["scene"]), "res://src/io/files_view.tscn")
	var overlays: Array = constants[&"OPTIONAL_OVERLAYS"]
	assert_true(overlays.has("res://src/preview/preview_overlay.tscn"))


func test_shell_mode_switching_updates_layout() -> void:
	var shell = _make_shell()
	assert_true(shell._rail_panel.visible)
	assert_false(shell._tab_panel.visible)

	shell._on_mode_changed(&"handheld")
	assert_false(shell._rail_panel.visible)
	assert_true(shell._tab_panel.visible)
	assert_eq(shell._tab_buttons.size(), 5)
	var tab: Button = shell._tab_buttons[&"code"]
	assert_true(tab.custom_minimum_size.y >= 40, "handheld tabs should stay d-pad sized")

	shell._on_mode_changed(&"tv")
	assert_true(shell._rail_panel.visible)
	assert_false(shell._tab_panel.visible)
	shell.free()


func test_shell_builds_both_navigation_sets() -> void:
	var shell = _make_shell()
	assert_eq(shell._rail_buttons.size(), 5)
	assert_eq(shell._tab_buttons.size(), 5)
	var script: Script = load(SHELL_PATH)
	var order: Array = script.get_script_constant_map()["TOOL_ORDER"]
	for id in order:
		assert_true(shell._rail_buttons.has(id))
		assert_true(shell._tab_buttons.has(id))
	shell.free()


# --------------------------------------------------------------------------
# Tool workspace + contextual chrome
# --------------------------------------------------------------------------

func test_shell_tool_header_echoes_tool() -> void:
	var shell = _make_shell()
	shell._refresh_tool_header(&"sound")
	assert_eq(shell._tool_title.text, "Sound")
	assert_eq(shell._tool_sub.text, "CHIPTUNE")
	assert_eq(shell._tool_icon_slot.get_child_count(), 1)
	shell._refresh_tool_header(&"graph")
	assert_eq(shell._tool_title.text, "Logic")
	shell.free()


func test_shell_context_hints_replace_legend() -> void:
	var shell = _make_shell()
	shell._set_hints([["A", "Inspect"], ["B", "Back"]])
	assert_eq(shell._hint_slot.get_child_count(), 1)
	var bar = shell._hint_slot.get_child(0)
	assert_eq(bar.get_child_count(), 2)
	shell._set_hints(shell._default_hints())
	assert_eq(shell._hint_slot.get_child_count(), 1)
	shell.free()


func test_scaffold_lists_project_content() -> void:
	var scaffold = ScaffoldScript.new()
	scaffold.setup(&"code", ProjectData.new_demo())
	assert_eq(scaffold._entries.size(), 2)
	assert_eq(scaffold._rows.size(), 2)
	var names := scaffold.find_children("Name", "Label", true, false)
	assert_eq(names.size(), 2)
	# script_names() is sorted: lib/util.lua comes first.
	scaffold.select_entry(0)
	assert_eq(scaffold._detail_title.text, "lib/util.lua")
	assert_true(scaffold._detail.get_child_count() > 0)
	assert_true(scaffold.find_child("Preview", true, false) != null)
	scaffold.free()


func test_scaffold_populates_every_tool() -> void:
	var demo := ProjectData.new_demo()
	for tool_id in [&"code", &"graph", &"sprite", &"sound", &"files"]:
		var scaffold = ScaffoldScript.new()
		scaffold.setup(tool_id, demo)
		assert_true(scaffold._entries.size() >= 1, "no entries for %s" % tool_id)
		assert_true(scaffold.find_child("PanelTitle", true, false) != null)
		scaffold.free()


# --------------------------------------------------------------------------
# Right-hand context panel
# --------------------------------------------------------------------------

func test_context_panel_populates_project() -> void:
	var panel = ContextPanelScript.new()
	panel.setup(&"code", ProjectData.new_demo())
	assert_eq(panel.get_child_count(), 1)
	var column = panel.get_child(0)
	assert_true(column.get_child_count() >= 6, "context column should have all sections")
	assert_not_null(panel.find_child("ProjectTitle", true, false))
	assert_eq(panel.find_child("ProjectStats", true, false).get_child_count(), 4)
	assert_not_null(panel.find_child("HelpText", true, false))
	panel.set_tool(&"sprite")
	assert_true(panel.find_child("HelpText", true, false).text.contains("paints"))
	panel.free()


# --------------------------------------------------------------------------
# Settings, bindings and input glyphs
# --------------------------------------------------------------------------

func _temp_settings_path() -> String:
	return "user://test_settings_%d.cfg" % Time.get_ticks_usec()


func _erase_user_file(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func test_ui_settings_defaults() -> void:
	var settings = UISettingsScript.new(_temp_settings_path())
	assert_eq(settings.scale, 1.0)
	assert_eq(settings.layout, "wide")
	assert_eq(settings.input_mode, "auto")
	assert_eq(UISettingsScript.ACTIONS.size(), 8)
	assert_eq(settings.joy_for("accept"), JOY_BUTTON_B)
	assert_eq(settings.key_for("accept"), KEY_ENTER)
	assert_eq(settings.joy_for("cancel"), JOY_BUTTON_A)
	assert_eq(settings.key_for("cancel"), KEY_ESCAPE)
	assert_eq(settings.joy_for("menu"), JOY_BUTTON_START)
	assert_eq(settings.gamepad_override, "auto")
	assert_eq(settings.keyboard_override, "auto")
	# Device answers are probed, not assumed: simulate a pad for the
	# controller glyph assertion instead of relying on the test machine.
	settings.set_device_override("gamepad", "connected")
	assert_true(settings.shows_controller())
	assert_true(settings.shows_keyboard())


func test_ui_settings_persistence_roundtrip() -> void:
	var path := _temp_settings_path()
	var settings = UISettingsScript.new(path)
	settings.set_scale(1.25)
	settings.set_layout("compact")
	settings.set_input_mode("keyboard")
	settings.set_binding("accept", JOY_BUTTON_Y, KEY_Q)
	assert_true(settings.save())

	var loaded = UISettingsScript.new(path)
	assert_true(loaded.load())
	assert_eq(loaded.scale, 1.25)
	assert_eq(loaded.layout, "compact")
	assert_eq(loaded.input_mode, "keyboard")
	assert_eq(loaded.joy_for("accept"), JOY_BUTTON_Y)
	assert_eq(loaded.key_for("accept"), KEY_Q)
	# A fresh path loads nothing and keeps defaults.
	var empty = UISettingsScript.new(_temp_settings_path())
	assert_false(empty.load())
	assert_eq(empty.joy_for("accept"), JOY_BUTTON_B)
	settings.reset_bindings()
	_erase_user_file(path)


func test_ui_bindings_apply_to_input_map() -> void:
	var settings = UISettingsScript.new(_temp_settings_path())
	settings.set_binding("accept", JOY_BUTTON_Y, KEY_Q)
	var found_joy := false
	var found_key := false
	for event in InputMap.action_get_events("btn_accept"):
		if event is InputEventJoypadButton and event.button_index == JOY_BUTTON_Y:
			found_joy = true
		elif event is InputEventKey and event.physical_keycode == KEY_Q:
			found_key = true
	assert_true(found_joy, "joypad remap reaches InputMap")
	assert_true(found_key, "key remap reaches InputMap")
	# Menu navigation mirrors the accept binding.
	var mirrored := false
	for event in InputMap.action_get_events("ui_accept"):
		if event is InputEventJoypadButton and event.button_index == JOY_BUTTON_Y:
			mirrored = true
	assert_true(mirrored, "ui_accept mirrors the accept binding")
	settings.reset_bindings()
	assert_eq(settings.joy_for("accept"), JOY_BUTTON_B)


func test_input_glyph_face_letters_follow_bindings() -> void:
	assert_eq(InputGlyphScript.face_label(JOY_BUTTON_B), "B")
	assert_eq(InputGlyphScript.face_slot(JOY_BUTTON_B), "right")
	assert_eq(InputGlyphScript.face_label(JOY_BUTTON_Y), "Y")
	assert_eq(InputGlyphScript.face_slot(JOY_BUTTON_Y), "top")
	assert_eq(InputGlyphScript.face_label(JOY_BUTTON_A), "A")
	assert_eq(InputGlyphScript.face_slot(JOY_BUTTON_A), "bottom")

	var settings = UISettingsScript.new(_temp_settings_path())
	var glyph = InputGlyphScript.resolve(settings, "accept")
	assert_eq(String(glyph["controller"]["label"]), "B")
	assert_eq(String(glyph["controller"]["slot"]), "right")
	settings.set_binding("accept", JOY_BUTTON_Y, -1)
	glyph = InputGlyphScript.resolve(settings, "accept")
	assert_eq(String(glyph["controller"]["label"]), "Y")
	assert_eq(String(glyph["controller"]["slot"]), "top")
	settings.set_binding("accept", JOY_BUTTON_DPAD_LEFT, -1)
	assert_eq(String(InputGlyphScript.controller_glyph(JOY_BUTTON_DPAD_LEFT)["kind"]), "dpad")
	assert_eq(String(InputGlyphScript.controller_glyph(JOY_BUTTON_LEFT_SHOULDER)["kind"]), "shoulder")
	settings.reset_bindings()


func test_input_glyph_resolution_per_input_mode() -> void:
	var settings = UISettingsScript.new(_temp_settings_path())
	# Both devices present so the mode preference alone decides the glyphs.
	settings.set_device_override("gamepad", "connected")
	settings.set_device_override("keyboard", "connected")
	settings.set_input_mode("controller")
	var glyph = InputGlyphScript.resolve(settings, "run")
	assert_true(glyph["show_controller"])
	assert_false(glyph["show_keyboard"])
	settings.set_input_mode("keyboard")
	glyph = InputGlyphScript.resolve(settings, "run")
	assert_false(glyph["show_controller"])
	assert_true(glyph["show_keyboard"])
	settings.set_input_mode("auto")
	settings.note_device("keyboard")
	assert_eq(settings.primary_style(), "keyboard")
	assert_true(settings.shows_controller())
	assert_true(settings.shows_keyboard())
	settings.note_device("controller")
	assert_eq(settings.primary_style(), "controller")
	assert_eq(InputGlyphScript.key_label(KEY_ESCAPE), "Esc")
	assert_eq(InputGlyphScript.key_label(KEY_ENTER), "Enter")
	assert_eq(InputGlyphScript.key_label(KEY_F5), "F5")


## Settings with injectable device probes so connectivity can be switched
## without hardware. [param state] is captured by reference.
func _probe_settings(state: Dictionary):
	var settings = UISettingsScript.new(_temp_settings_path())
	settings.gamepad_probe = func() -> bool: return bool(state.get("pad", false))
	settings.keyboard_probe = func() -> bool: return bool(state.get("kb", false))
	return settings


func test_device_detection_matrix() -> void:
	var state := {"pad": true, "kb": true}
	var settings = _probe_settings(state)
	settings.refresh_devices()
	# Both: controller and keycap glyphs.
	assert_true(settings.is_gamepad_connected())
	assert_true(settings.is_keyboard_connected())
	assert_true(settings.shows_controller())
	assert_true(settings.shows_keyboard())
	assert_eq(settings.primary_style(), "controller")
	assert_false(bool(InputGlyphScript.resolve(settings, "accept")["neutral"]))

	# Pad only.
	state["kb"] = false
	settings.refresh_devices()
	assert_true(settings.shows_controller())
	assert_false(settings.shows_keyboard())
	assert_false(bool(InputGlyphScript.resolve(settings, "accept")["neutral"]))

	# Keyboard only.
	state["pad"] = false
	state["kb"] = true
	settings.refresh_devices()
	assert_false(settings.shows_controller())
	assert_true(settings.shows_keyboard())
	assert_eq(settings.primary_style(), "keyboard")

	# None: neutral hint.
	state["kb"] = false
	settings.refresh_devices()
	assert_false(settings.shows_controller())
	assert_false(settings.shows_keyboard())
	assert_eq(settings.primary_style(), "")
	assert_true(bool(InputGlyphScript.resolve(settings, "accept")["neutral"]))


func test_device_glyph_resolution_explicit_modes() -> void:
	var state := {"pad": false, "kb": true}
	var settings = _probe_settings(state)
	settings.refresh_devices()
	# Controller mode without a pad: no controller glyphs, keyboard falls in.
	settings.set_input_mode("controller")
	assert_false(settings.shows_controller())
	assert_true(settings.shows_keyboard())
	var glyph = InputGlyphScript.resolve(settings, "run")
	assert_false(glyph["show_controller"])
	assert_true(glyph["show_keyboard"])
	assert_false(glyph["neutral"])
	# Keyboard mode without a keyboard: controller falls in.
	state["pad"] = true
	state["kb"] = false
	settings.refresh_devices()
	settings.set_input_mode("keyboard")
	assert_false(settings.shows_keyboard())
	assert_true(settings.shows_controller())
	# Neither device: neutral even in an explicit mode.
	state["pad"] = false
	settings.refresh_devices()
	assert_false(settings.shows_controller())
	assert_false(settings.shows_keyboard())
	assert_true(InputGlyphScript.resolve(settings, "run")["neutral"])


func test_device_live_connect_event() -> void:
	var state := {"pad": false, "kb": true}
	var settings = _probe_settings(state)
	settings.refresh_devices()
	var events: Array = []
	settings.devices_changed.connect(func(pad: bool, kb: bool) -> void: events.append([pad, kb]))
	state["pad"] = true
	settings.handle_joy_connection_changed(0, true)
	assert_eq(events.size(), 1, "plugging a pad emits once")
	assert_true(events[0][0])
	assert_true(events[0][1])
	# Repeating the same event must not spam listeners.
	settings.handle_joy_connection_changed(0, true)
	assert_eq(events.size(), 1)
	state["pad"] = false
	settings.handle_joy_connection_changed(0, false)
	assert_eq(events.size(), 2, "unplugging emits again")
	assert_false(events[1][0])


func test_device_override_persistence() -> void:
	var path := _temp_settings_path()
	var settings = UISettingsScript.new(path)
	assert_eq(settings.gamepad_override, "auto")
	assert_eq(settings.keyboard_override, "auto")
	settings.set_device_override("gamepad", "none")
	settings.set_device_override("keyboard", "connected")
	assert_true(settings.save())

	var loaded = UISettingsScript.new(path)
	assert_true(loaded.load())
	assert_eq(loaded.gamepad_override, "none")
	assert_eq(loaded.keyboard_override, "connected")
	assert_false(loaded.is_gamepad_connected())
	assert_true(loaded.is_keyboard_connected())
	_erase_user_file(path)


func test_hint_bar_neutral_without_devices() -> void:
	var settings = UISettingsScript.new(_temp_settings_path())
	settings.set_device_override("gamepad", "none")
	settings.set_device_override("keyboard", "none")
	var bar = UIKitScript.key_hint_bar([["A", "Select"]], settings)
	assert_not_null(bar.find_child("NeutralHint", true, false))
	assert_null(bar.find_child("Glyph_accept", true, false))
	bar.free()
	# Keyboard-only: the token hint becomes a keycap, never a face chip.
	settings.set_device_override("keyboard", "connected")
	var keys = UIKitScript.key_hint_bar([["A", "Select"]], settings)
	var glyph = keys.find_child("Glyph_accept", true, false)
	assert_not_null(glyph)
	assert_false(glyph._shown_controller())
	assert_true(glyph._shown_keyboard())
	keys.free()


func test_settings_overlay_devices_section() -> void:
	var settings = UISettingsScript.new(_temp_settings_path())
	settings.set_device_override("gamepad", "none")
	var overlay = SettingsOverlayScript.new()
	overlay.settings = settings
	overlay._build()
	overlay._sync_controls()
	assert_eq(overlay._gamepad_buttons.size(), 3)
	assert_eq(overlay._keyboard_buttons.size(), 3)
	assert_eq(overlay._gamepad_status.text, "none")
	assert_true(overlay._keyboard_status.text in ["connected", "none"])
	assert_true((overlay._gamepad_buttons["none"] as Button).button_pressed)
	assert_true((overlay._keyboard_buttons["auto"] as Button).button_pressed)
	overlay.free()


func test_hint_bar_renders_binding_glyphs() -> void:
	var settings = UISettingsScript.new(_temp_settings_path())
	var bar = UIKitScript.key_hint_bar([["A", "Select"], ["B", "Back"]], settings)
	assert_eq(bar.get_child_count(), 2)
	assert_not_null(bar.get_child(0).find_child("Glyph_accept", true, false))
	assert_not_null(bar.get_child(1).find_child("Glyph_cancel", true, false))
	bar.free()
	# Without a settings model the bar keeps plain text keycaps.
	var plain = UIKitScript.key_hint_bar([["A", "Select"]])
	assert_not_null(plain.get_child(0).find_child("FaceButton", true, false))
	plain.free()


func test_settings_overlay_builds() -> void:
	var settings = UISettingsScript.new(_temp_settings_path())
	var overlay = SettingsOverlayScript.new()
	overlay.settings = settings
	overlay._build()
	assert_eq(overlay._remap_buttons.size(), 8)
	assert_eq(overlay._scale_buttons.size(), 4)
	assert_eq(overlay._layout_buttons.size(), 2)
	assert_eq(overlay._mode_buttons.size(), 3)
	assert_not_null(overlay.find_child("ResetButton", true, false))
	assert_not_null(overlay.find_child("DoneButton", true, false))
	overlay.free()
