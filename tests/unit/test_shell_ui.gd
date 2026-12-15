extends TestCase
## P1 - editor shell UI, theme variations, shared UI kit and command palette.
## Everything here runs headless: no window, no App autoload needed.

const SHELL_PATH := "res://src/ui/editor_shell.gd"
const UIKitScript := preload("res://src/ui/ui_kit.gd")
const PaletteScript := preload("res://src/ui/command_palette.gd")
const ScaffoldScript := preload("res://src/ui/tool_scaffold.gd")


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


func test_focus_ring_is_prominent() -> void:
	var t := ThemeFactory.build()
	var focus := t.get_stylebox("focus", "Button") as StyleBoxFlat
	assert_not_null(focus)
	assert_true(focus.border_width_left >= 2, "focus ring should be at least 2px")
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
		{"id": "mode", "label": "Switch mode", "group": "View"},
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
	assert_true(tab.custom_minimum_size.y >= 64, "handheld tabs should be enlarged")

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
