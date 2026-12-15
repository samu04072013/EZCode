extends Control
## EZCode editor shell - the editor frame every tool lives in.
##
## Layout (wide):    top bar / left tool rail + content / status bar / toasts
## Layout (compact): top bar / content / bottom tool tabs / status bar / toasts
##
## The shell owns navigation (explicit focus neighbors, shoulder-button tool
## cycling), the command palette overlay and the shared chrome. Views plug in
## purely by scene path: see [constant VIEWS]. Optional full-screen overlays
## (preview runner, ...) mount themselves on top via [constant OPTIONAL_OVERLAYS].
##
## Resolution-independent by design: everything is anchored/container-driven on
## the 1280x720 logical grid and scales with the project's canvas_items stretch.
## That covers 720p, 1080p and 4K output.
## Wide vs compact is a UI layout preference (rail vs bottom tabs), never about
## resolution or hardware.

const VIEWS := {
	&"code": {"label": "Code", "hint": "Lua editor", "accent": ThemeFactory.MINT,
		"scene": "res://src/code/code_view.tscn"},
	&"graph": {"label": "Logic", "hint": "Node graphs", "accent": ThemeFactory.VIOLET,
		"scene": "res://src/graph/graph_view.tscn"},
	&"sprite": {"label": "Sprites", "hint": "Pixel art", "accent": ThemeFactory.PINK,
		"scene": "res://src/assets/sprite_view.tscn"},
	&"sound": {"label": "Sound", "hint": "Chiptune", "accent": ThemeFactory.AMBER,
		"scene": "res://src/assets/sound_view.tscn"},
	&"files": {"label": "Project", "hint": "Save & load", "accent": ThemeFactory.CYAN,
		"scene": "res://src/io/files_view.tscn"},
}

const TOOL_ORDER: Array[StringName] = [&"code", &"graph", &"sprite", &"sound", &"files"]

## Preloaded so the shell works even before the editor refreshes the global
## class cache (headless test runs, fresh checkouts).
const UiKit := preload("res://src/ui/ui_kit.gd")
const CommandPaletteScript := preload("res://src/ui/command_palette.gd")
const ToolScaffoldScript := preload("res://src/ui/tool_scaffold.gd")
const ContextPanelScript := preload("res://src/ui/context_panel.gd")
const UISettingsScript := preload("res://src/ui/ui_settings.gd")
const SettingsOverlayScript := preload("res://src/ui/settings_overlay.gd")

## Optional full-screen overlays owned by other pieces (e.g. the preview runner).
## They connect to App signals themselves; the shell only mounts them.
const OPTIONAL_OVERLAYS := [
	"res://src/preview/preview_overlay.tscn",
]

const RAIL_WIDTH := 168
const GAP := 8

var _root: VBoxContainer
var _topbar: PanelContainer
var _status_bar: PanelContainer
var _content: MarginContainer
var _content_col: VBoxContainer
var _content_body: HBoxContainer
var _workspace_panel: PanelContainer
var _tool_header: HBoxContainer
var _tool_icon_slot: HBoxContainer
var _tool_title: Label
var _tool_sub: Label
var _tool_context: Label
var _focus_label: Label
var _view_slot: MarginContainer
var _context_panel: Control
var _rail_panel: PanelContainer
var _rail: VBoxContainer
var _rail_menu: Button
var _tab_panel: PanelContainer
var _tabs: HBoxContainer
var _logo: Control
var _brand_box: VBoxContainer
var _brand_title: Label
var _project_label: Label
var _save_chip: PanelContainer
var _save_label: Label
var _tool_group: ButtonGroup
var _menu_button: Button
var _run_button: Button
var _help_button: Button
var _status_right: Label
var _status_msg: Label
var _status_seq := 0
var _hint_slot: HBoxContainer
var _hint_bar: Control
var _fps_label: Label
var _lua_label: Label
var _toast_margin: MarginContainer
var _toast_box: VBoxContainer
var _palette: Control
var _settings = null
var _settings_overlay = null
var _hint_pairs: Array = []
var _last_focus: Control
var _rail_buttons := {}
var _rail_accents := {}
var _rail_titles := {}
var _rail_counts := {}
var _tab_buttons := {}
var _tab_accents := {}
var _tab_labels := {}


func _ready() -> void:
	_settings = UISettingsScript.new()
	_settings.load()
	_apply_device_flags()
	theme = ThemeFactory.scaled(App.theme, _settings.scale) if App.theme != null else ThemeFactory.build()
	# The persisted layout is a preference; a capture --mode flag wins.
	if not App.debug_flags.has("mode"):
		App.set_mode(App.MODE_HANDHELD if _settings.layout == "compact" else App.MODE_TV)
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_ensure_actions()
	# Applied after the shell's own actions exist so remaps stick.
	_settings.apply_bindings()
	_build()
	# Devices plug in and out while the shell runs: glyphs follow live.
	if not Input.joy_connection_changed.is_connected(_on_joy_connection_changed):
		Input.joy_connection_changed.connect(_on_joy_connection_changed)
	_settings.devices_changed.connect(_on_devices_changed)
	App.tool_changed.connect(_on_tool_changed)
	App.mode_changed.connect(_on_mode_changed)
	App.toast_requested.connect(_toast)
	App.project_changed.connect(_refresh_project_labels)
	App.project_changed.connect(_refresh_context_panel)
	App.project_saved.connect(func(_p: String) -> void: _refresh_save_label())
	App.preview_state_changed.connect(_on_preview_state)
	App.status_changed.connect(_on_status)
	_refresh_project_labels()
	_refresh_save_label()
	_on_tool_changed(App.active_tool)
	_on_mode_changed(App.mode)
	_mount_overlays()
	# Capture hooks: `--extra=palette` / `--extra=settings` photograph overlays.
	var extra := String(App.debug_flags.get("extra", ""))
	if extra == "palette":
		_open_palette.call_deferred()
	elif extra == "settings":
		_open_settings.call_deferred()
	if is_inside_tree():
		_focus_active_tool.call_deferred()


## Track the last used device so Auto glyph mode follows it.
func _input(event: InputEvent) -> void:
	if _settings == null:
		return
	if event is InputEventJoypadButton and event.pressed:
		_settings.note_device("controller")
	elif event is InputEventKey and event.pressed:
		_settings.note_device("keyboard")
		_settings.note_key_event()
	elif event is InputEventMouseButton and event.pressed:
		_settings.note_device("keyboard")


## Debug/capture hook: `--devices=both|controller|keyboard|none` simulates
## hardware so glyph states can be photographed without a pad plugged in.
func _apply_device_flags() -> void:
	var flag := String(App.debug_flags.get("devices", ""))
	match flag:
		"both":
			_settings.gamepad_override = "connected"
			_settings.keyboard_override = "connected"
		"controller", "pad":
			_settings.gamepad_override = "connected"
			_settings.keyboard_override = "none"
		"keyboard":
			_settings.gamepad_override = "none"
			_settings.keyboard_override = "connected"
		"none":
			_settings.gamepad_override = "none"
			_settings.keyboard_override = "none"
		_:
			return
	_settings.refresh_devices()


func _on_joy_connection_changed(_device: int, _connected: bool) -> void:
	if _settings != null:
		_settings.handle_joy_connection_changed()


## A device appeared or vanished: rebuild the footer so neutral hints can be
## replaced by real glyphs (and vice versa).
func _on_devices_changed(_gamepad: bool, _keyboard: bool) -> void:
	if not _hint_pairs.is_empty():
		_set_hints(_hint_pairs)


func _process(_delta: float) -> void:
	if _fps_label != null:
		_fps_label.text = "%d FPS" % Engine.get_frames_per_second()
	_update_focus_label()


func _mount_overlays() -> void:
	for path in OPTIONAL_OVERLAYS:
		if not ResourceLoader.exists(path):
			continue
		var packed: Resource = load(path)
		if packed is PackedScene:
			var inst: Node = (packed as PackedScene).instantiate()
			add_child(inst)
			if inst is CanvasItem:
				(inst as CanvasItem).z_index = 50


# --------------------------------------------------------------------------
# Construction
# --------------------------------------------------------------------------

func _build() -> void:
	add_child(_build_backdrop())

	_root = VBoxContainer.new()
	_root.name = "ShellRoot"
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_theme_constant_override("separation", 0)
	add_child(_root)

	_topbar = _build_topbar()
	_root.add_child(_topbar)

	var mid := HBoxContainer.new()
	mid.name = "Middle"
	mid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	mid.add_theme_constant_override("separation", 0)
	_root.add_child(mid)

	_rail_panel = PanelContainer.new()
	_rail_panel.name = "RailPanel"
	_rail_panel.theme_type_variation = "RailPanel"
	_rail_panel.custom_minimum_size = Vector2(RAIL_WIDTH, 0)
	mid.add_child(_rail_panel)
	_build_rail()

	_content = MarginContainer.new()
	_content.name = "Content"
	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	mid.add_child(_content)

	_content_col = VBoxContainer.new()
	_content_col.name = "ContentColumn"
	_content_col.add_theme_constant_override("separation", 8)
	_content.add_child(_content_col)
	_content_col.add_child(_build_tool_header())

	_content_body = HBoxContainer.new()
	_content_body.name = "ContentBody"
	_content_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_content_body.add_theme_constant_override("separation", 12)
	_content_col.add_child(_content_body)

	_view_slot = MarginContainer.new()
	_view_slot.name = "ViewSlot"
	_view_slot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_view_slot.size_flags_vertical = Control.SIZE_EXPAND_FILL

	# The workspace is the hero: one bounded, bordered region that dominates
	# the frame. Tool header, context panel and footer stay subordinate.
	_workspace_panel = PanelContainer.new()
	_workspace_panel.name = "WorkspacePanel"
	_workspace_panel.theme_type_variation = "Workspace"
	_workspace_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_workspace_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# Keep tool canvases inside the hero region: several views draw beyond
	# their own rect (graph edges, tracker grid), which otherwise bleeds
	# under the context panel and hides the workspace border.
	_workspace_panel.clip_contents = true
	_workspace_panel.add_child(_view_slot)
	_content_body.add_child(_workspace_panel)

	_context_panel = ContextPanelScript.new()
	_context_panel.name = "ContextPanel"
	_context_panel.custom_minimum_size = Vector2(220, 0)
	_context_panel.hints_changed.connect(_set_hints)
	_context_panel.action_pressed.connect(_on_context_action)
	_content_body.add_child(_context_panel)

	_tab_panel = PanelContainer.new()
	_tab_panel.name = "TabPanel"
	_tab_panel.theme_type_variation = "BottomTabs"
	_tab_panel.visible = false
	_root.add_child(_tab_panel)
	_build_tabs()

	_status_bar = _build_statusbar()
	_root.add_child(_status_bar)
	_build_toasts()
	_build_palette()


## Subtle vertical gradient behind the chrome so the content region has depth.
func _build_backdrop() -> Control:
	var rect := TextureRect.new()
	rect.name = "Backdrop"
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.stretch_mode = TextureRect.STRETCH_SCALE
	var gradient := Gradient.new()
	gradient.set_color(0, ThemeFactory.BG)
	gradient.set_color(1, ThemeFactory.BG_DEEP)
	var tex := GradientTexture2D.new()
	tex.gradient = gradient
	tex.width = 64
	tex.height = 720
	tex.fill_from = Vector2(0.5, 0.0)
	tex.fill_to = Vector2(0.5, 1.0)
	rect.texture = tex
	return rect


## Persistent identity strip above the mounted view: tool icon, name, one-line
## hint and a live context string. This is what makes the tool model readable
## at a glance no matter which view is plugged in.
func _build_tool_header() -> Control:
	_tool_header = HBoxContainer.new()
	_tool_header.name = "ToolHeader"
	_tool_header.add_theme_constant_override("separation", 8)
	_tool_header.custom_minimum_size = Vector2(0, 36)

	_tool_icon_slot = HBoxContainer.new()
	_tool_icon_slot.name = "ToolIconSlot"
	_tool_icon_slot.add_theme_constant_override("separation", 0)
	_tool_icon_slot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_tool_header.add_child(_tool_icon_slot)

	_tool_title = Label.new()
	_tool_title.name = "ToolTitle"
	_tool_title.theme_type_variation = "H2"
	_tool_title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_tool_header.add_child(_tool_title)

	_tool_sub = Label.new()
	_tool_sub.name = "ToolSubtitle"
	_tool_sub.theme_type_variation = "SectionLabel"
	_tool_sub.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_tool_header.add_child(_tool_sub)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tool_header.add_child(spacer)

	_tool_context = Label.new()
	_tool_context.name = "ToolContext"
	_tool_context.theme_type_variation = "Faint"
	_tool_context.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_tool_header.add_child(_tool_context)

	var divider := VSeparator.new()
	divider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	divider.custom_minimum_size = Vector2(1, 20)
	divider.modulate = Color(1, 1, 1, 0.6)
	_tool_header.add_child(divider)

	# Live mode + focus-region label so a controller user always knows where
	# focus is (LAYOUT, TOOLS, CODE, PROJECT, STATUS...).
	_focus_label = Label.new()
	_focus_label.name = "FocusLabel"
	_focus_label.theme_type_variation = "SectionLabel"
	_focus_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_focus_label.text = "WIDE · FOCUS EDITOR"
	_tool_header.add_child(_focus_label)
	return _tool_header


## Refresh the header for [param id] without touching the mounted view.
func _refresh_tool_header(id: StringName) -> void:
	if _tool_header == null:
		return
	var def: Dictionary = VIEWS.get(id, VIEWS[&"code"])
	for child in _tool_icon_slot.get_children():
		_tool_icon_slot.remove_child(child)
		child.queue_free()
	_tool_icon_slot.add_child(UiKit.tool_icon(id, def.accent, 18))
	_tool_title.text = String(def.label)
	_tool_sub.text = String(def.hint).to_upper()
	_tool_context.text = _context_for_tool(id)


## Short right-aligned context string, e.g. "2 SCRIPTS" or the save location.
func _context_for_tool(id: StringName) -> String:
	var project: ProjectData = App.project if App != null else null
	if id == &"files":
		if App != null and App.current_path != "":
			return App.current_path.get_file().to_upper()
		return "PROJECTS"
	if project == null:
		return ""
	match id:
		&"code":
			return "%d SCRIPTS" % project.scripts.size()
		&"graph":
			return "%d GRAPHS" % project.graphs.size()
		&"sprite":
			return "%d SPRITES" % project.sprites.size()
		&"sound":
			return "%d SOUNDS" % project.sounds.size()
	return ""


func _build_topbar() -> Control:
	var bar := PanelContainer.new()
	bar.name = "TopBar"
	bar.theme_type_variation = "Toolbar"

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_right", 12)
	margin.add_theme_constant_override("margin_top", 6)
	margin.add_theme_constant_override("margin_bottom", 6)
	bar.add_child(margin)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", GAP + 4)
	margin.add_child(row)

	# Brand -------------------------------------------------------------------
	_logo = PanelContainer.new()
	_logo.name = "BrandLogo"
	_logo.theme_type_variation = "Logo"
	_logo.custom_minimum_size = Vector2(28, 28)
	_logo.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var logo_label := Label.new()
	logo_label.text = "EZ"
	logo_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	logo_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	logo_label.add_theme_color_override("font_color", ThemeFactory.INK)
	logo_label.add_theme_font_size_override("font_size", 12)
	_logo.add_child(logo_label)
	row.add_child(_logo)

	_brand_box = VBoxContainer.new()
	_brand_box.add_theme_constant_override("separation", -4)
	_brand_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_brand_title = Label.new()
	_brand_title.text = "EZCode"
	_brand_title.theme_type_variation = "Brand"
	_brand_box.add_child(_brand_title)
	_project_label = Label.new()
	_project_label.text = "Neon Pong"
	_project_label.theme_type_variation = "Faint"
	_brand_box.add_child(_project_label)
	row.add_child(_brand_box)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)

	# Save state --------------------------------------------------------------
	_save_chip = PanelContainer.new()
	_save_chip.theme_type_variation = "Chip"
	_save_chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_save_label = Label.new()
	_save_label.theme_type_variation = "Faint"
	_save_label.add_theme_font_size_override("font_size", 12)
	_save_chip.add_child(_save_label)
	row.add_child(_save_chip)

	# Menu (command palette) ----------------------------------------------------
	_menu_button = Button.new()
	_menu_button.name = "MenuButton"
	_menu_button.theme_type_variation = "GhostButton"
	_menu_button.text = "Menu"
	_menu_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_menu_button.tooltip_text = "Settings"
	_menu_button.pressed.connect(_open_settings)
	row.add_child(_menu_button)
	_bind_hints(_menu_button, [["A", "Settings"]])

	# Run -----------------------------------------------------------------------
	_run_button = Button.new()
	_run_button.name = "RunButton"
	_run_button.theme_type_variation = "PrimaryButton"
	_run_button.text = "Run"
	_run_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_run_button.custom_minimum_size = Vector2(92, 0)
	_run_button.tooltip_text = "Run the project (Y / F5)"
	_run_button.pressed.connect(_on_run_pressed)
	row.add_child(_run_button)
	_bind_hints(_run_button, [["A", "Run / stop"], ["Y", "Run"], ["F5", "Run"]])
	return bar


func _build_rail() -> void:
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 10)
	margin.add_theme_constant_override("margin_right", 10)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_bottom", 8)
	_rail_panel.add_child(margin)

	_rail = VBoxContainer.new()
	_rail.name = "ToolRail"
	_rail.add_theme_constant_override("separation", 4)
	margin.add_child(_rail)

	_rail.add_child(UiKit.section_header("Tools"))

	_tool_group = ButtonGroup.new()
	for id in TOOL_ORDER:
		var b := _rail_item(id)
		_rail.add_child(b)
		_rail_buttons[id] = b

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_rail.add_child(spacer)

	_rail_menu = Button.new()
	_rail_menu.name = "RailMenu"
	_rail_menu.theme_type_variation = "GhostButton"
	_rail_menu.text = "Commands"
	_rail_menu.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_rail_menu.tooltip_text = "Command palette (Start / F10)"
	_rail_menu.pressed.connect(_toggle_palette)
	_rail.add_child(_rail_menu)
	_bind_hints(_rail_menu, [["A", "Open commands"]])



func _rail_item(id: StringName) -> Button:
	var def: Dictionary = VIEWS[id]
	var tool_id: StringName = id
	var b := Button.new()
	b.name = "Rail_%s" % id
	b.theme_type_variation = "RailButton"
	b.toggle_mode = true
	b.button_group = _tool_group
	b.focus_mode = Control.FOCUS_ALL
	b.custom_minimum_size = Vector2(0, 44)
	b.tooltip_text = String(def.hint)
	b.pressed.connect(func() -> void: App.set_tool(tool_id))
	_apply_selected_style(b, def.accent)
	_bind_hints(b, [["A", "Open %s" % def.label], ["L/R", "Switch"], ["Y", "Run"], ["Start", "Menu"]])

	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 10)
	margin.add_theme_constant_override("margin_right", 8)
	b.add_child(margin)

	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 8)
	margin.add_child(row)

	var accent := ColorRect.new()
	accent.color = def.accent
	accent.modulate = Color(1, 1, 1, 0.35)
	accent.custom_minimum_size = Vector2(3, 0)
	accent.size_flags_vertical = Control.SIZE_EXPAND_FILL
	accent.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(accent)
	_rail_accents[id] = accent

	var icon := UiKit.tool_icon(id, def.accent, 18)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(icon)

	var v := VBoxContainer.new()
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	v.add_theme_constant_override("separation", -1)
	row.add_child(v)

	var title := Label.new()
	title.text = String(def.label)
	title.add_theme_font_size_override("font_size", 16)
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(title)
	_rail_titles[id] = title

	var grow := Control.new()
	grow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(grow)

	var count := Label.new()
	count.text = ""
	count.theme_type_variation = "Faint"
	count.add_theme_font_size_override("font_size", 12)
	count.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	count.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(count)
	_rail_counts[id] = count
	return b


## Per-instance selected style so each tool's active state uses its own accent
## instead of one shared mint outline.
func _apply_selected_style(button: Button, accent: Color) -> void:
	var selected := StyleBoxFlat.new()
	selected.bg_color = Color(accent, 0.16)
	selected.border_color = Color(accent, 0.8)
	selected.set_border_width_all(1)
	selected.set_corner_radius_all(10)
	selected.content_margin_left = 10
	selected.content_margin_right = 10
	selected.content_margin_top = 8
	selected.content_margin_bottom = 8
	button.add_theme_stylebox_override("pressed", selected)

	var hover := StyleBoxFlat.new()
	hover.bg_color = ThemeFactory.PANEL_2
	hover.border_color = Color(accent, 0.35)
	hover.set_border_width_all(1)
	hover.set_corner_radius_all(10)
	hover.content_margin_left = 10
	hover.content_margin_right = 10
	hover.content_margin_top = 8
	hover.content_margin_bottom = 8
	button.add_theme_stylebox_override("hover", hover)


func _build_tabs() -> void:
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 10)
	margin.add_theme_constant_override("margin_right", 10)
	margin.add_theme_constant_override("margin_top", 6)
	margin.add_theme_constant_override("margin_bottom", 6)
	_tab_panel.add_child(margin)

	_tabs = HBoxContainer.new()
	_tabs.name = "ToolTabs"
	_tabs.add_theme_constant_override("separation", 4)
	margin.add_child(_tabs)

	for id in TOOL_ORDER:
		var def: Dictionary = VIEWS[id]
		var tool_id: StringName = id
		var b := Button.new()
		b.name = "Tab_%s" % id
		b.theme_type_variation = "TabButton"
		b.toggle_mode = true
		b.button_group = _tool_group
		b.focus_mode = Control.FOCUS_ALL
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(0, 40)
		b.tooltip_text = String(def.hint)
		b.pressed.connect(func() -> void: App.set_tool(tool_id))
		_apply_selected_style(b, def.accent)
		_bind_hints(b, [["A", "Open %s" % def.label], ["L/R", "Switch"], ["Y", "Run"], ["Start", "Menu"]])

		var inner := MarginContainer.new()
		inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
		inner.set_anchors_preset(Control.PRESET_FULL_RECT)
		b.add_child(inner)
		var row := HBoxContainer.new()
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		row.add_theme_constant_override("separation", GAP)
		inner.add_child(row)
		var icon := UiKit.tool_icon(id, def.accent, 16)
		icon.modulate = Color(1, 1, 1, 0.5)
		icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(icon)
		_tab_accents[id] = icon
		var label := Label.new()
		label.text = String(def.label)
		label.add_theme_font_size_override("font_size", 15)
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(label)
		_tab_labels[id] = label

		_tabs.add_child(b)
		_tab_buttons[id] = b


func _build_statusbar() -> Control:
	var bar := PanelContainer.new()
	bar.name = "StatusBar"
	bar.theme_type_variation = "StatusBar"
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_right", 12)
	margin.add_theme_constant_override("margin_top", 2)
	margin.add_theme_constant_override("margin_bottom", 4)
	bar.add_child(margin)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	margin.add_child(row)

	_hint_slot = HBoxContainer.new()
	_hint_slot.name = "HintSlot"
	_hint_slot.add_theme_constant_override("separation", 0)
	row.add_child(_hint_slot)

	_status_msg = Label.new()
	_status_msg.name = "StatusMessage"
	_status_msg.theme_type_variation = "Dim"
	_status_msg.add_theme_font_size_override("font_size", 11)
	_status_msg.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status_msg.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row.add_child(_status_msg)

	_status_right = Label.new()
	_status_right.theme_type_variation = "Faint"
	row.add_child(_status_right)

	_lua_label = Label.new()
	_lua_label.theme_type_variation = "Faint"
	_lua_label.text = "● Lua ready" if App.lua != null and App.lua.is_available() else "● Lua offline"
	if App.lua == null or not App.lua.is_available():
		_lua_label.add_theme_color_override("font_color", ThemeFactory.AMBER)
	else:
		_lua_label.add_theme_color_override("font_color", ThemeFactory.MINT)
	row.add_child(_lua_label)

	_help_button = Button.new()
	_help_button.name = "HelpButton"
	_help_button.theme_type_variation = "GhostButton"
	_help_button.text = "?"
	_help_button.custom_minimum_size = Vector2(40, 40)
	_help_button.tooltip_text = "Settings"
	_help_button.pressed.connect(_open_settings)
	row.add_child(_help_button)
	_bind_hints(_help_button, [["A", "Settings"]])

	_fps_label = Label.new()
	_fps_label.theme_type_variation = "Faint"
	_fps_label.custom_minimum_size = Vector2(56, 0)
	_fps_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(_fps_label)
	return bar


func _build_toasts() -> void:
	_toast_margin = MarginContainer.new()
	_toast_margin.name = "ToastLayer"
	_toast_margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	_toast_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_margin.add_theme_constant_override("margin_bottom", 36)
	add_child(_toast_margin)

	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_margin.add_child(center)

	_toast_box = VBoxContainer.new()
	_toast_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_box.add_theme_constant_override("separation", 4)
	center.add_child(_toast_box)


func _build_palette() -> void:
	_palette = CommandPaletteScript.new()
	_palette.settings = _settings
	_palette.name = "CommandPalette"
	_palette.z_index = 100
	_palette.visible = false
	_palette.closed.connect(_on_palette_closed)
	add_child(_palette)


# --------------------------------------------------------------------------
# State
# --------------------------------------------------------------------------

func _on_tool_changed(id: StringName) -> void:
	if _view_slot == null:
		return
	for child in _view_slot.get_children():
		_view_slot.remove_child(child)
		child.queue_free()
	var def: Dictionary = VIEWS.get(id, VIEWS[&"code"])
	_refresh_tool_header(id)
	if _context_panel != null:
		var project: ProjectData = App.project if App != null else null
		_context_panel.setup(id, project)
	_set_hints(_default_hints())

	var view: Control = null
	var scene_path := String(def.scene)
	if ResourceLoader.exists(scene_path):
		var packed: Resource = load(scene_path)
		if packed is PackedScene:
			var inst: Node = (packed as PackedScene).instantiate()
			if inst is Control:
				view = inst
	if view == null:
		view = _workspace(id)
	_view_slot.add_child(view)

	for tool_id in _rail_buttons:
		(_rail_buttons[tool_id] as Button).set_pressed_no_signal(tool_id == id)
		if _rail_accents.has(tool_id):
			(_rail_accents[tool_id] as ColorRect).modulate = Color(1, 1, 1, 1.0 if tool_id == id else 0.35)
		if _rail_titles.has(tool_id):
			(_rail_titles[tool_id] as Label).add_theme_color_override(
				"font_color", ThemeFactory.TEXT if tool_id == id else ThemeFactory.TEXT_DIM)
	for tool_id in _tab_buttons:
		(_tab_buttons[tool_id] as Button).set_pressed_no_signal(tool_id == id)
		if _tab_accents.has(tool_id):
			(_tab_accents[tool_id] as Control).modulate = Color(1, 1, 1, 1.0 if tool_id == id else 0.5)
		if _tab_labels.has(tool_id):
			(_tab_labels[tool_id] as Label).add_theme_color_override(
				"font_color", ThemeFactory.TEXT if tool_id == id else ThemeFactory.TEXT_DIM)
	_wire_focus()


## Shell-owned workspace used until a tool ships its own view scene. It is a
## real browser over the project document (list + inspector + hints), never an
## empty card.
func _workspace(id: StringName) -> Control:
	var scaffold: Control = ToolScaffoldScript.new()
	scaffold.name = "ToolWorkspace"
	scaffold.hints_changed.connect(_set_hints)
	scaffold.context_changed.connect(func(text: String) -> void: _tool_context.text = text)
	scaffold.entry_activated.connect(func(entry: Dictionary) -> void:
		if _status_msg != null:
			_status_msg.text = "%s · %s" % [String(entry.get("name", "")), String(entry.get("type", ""))]
	)
	var project: ProjectData = App.project if App != null else null
	scaffold.setup(id, project)
	return scaffold


func _on_mode_changed(mode: StringName) -> void:
	var handheld := mode == &"handheld"
	if _rail_panel != null:
		_rail_panel.visible = not handheld
	if _tab_panel != null:
		_tab_panel.visible = handheld
	if _content != null:
		_content.add_theme_constant_override("margin_left", 12 if handheld else 16)
		_content.add_theme_constant_override("margin_right", 12 if handheld else 16)
		_content.add_theme_constant_override("margin_top", 8 if handheld else 8)
		_content.add_theme_constant_override("margin_bottom", 8 if handheld else 8)
	if _toast_margin != null:
		_toast_margin.add_theme_constant_override("margin_bottom", 64 if handheld else 36)
	_apply_mode_layout(handheld)
	if _context_panel != null:
		_context_panel.visible = not handheld
		_context_panel.set_mode(handheld)
	if _status_right != null:
		# The layout is a UI preference, not hardware: no resolution claim here.
		_status_right.text = "COMPACT" if handheld else "WIDE"
	_set_hints(_default_hints())
	_wire_focus()


## The compact layout enlarges the touch-y targets (tabs, help); the wide
## layout keeps the denser dashboard sizing.
func _apply_mode_layout(handheld: bool) -> void:
	for tool_id in _tab_buttons:
		var b: Button = _tab_buttons[tool_id]
		b.custom_minimum_size = Vector2(0, 52 if handheld else 48)
		if _tab_labels.has(tool_id):
			(_tab_labels[tool_id] as Label).add_theme_font_size_override(
				"font_size", 16 if handheld else 15)
	if _menu_button != null:
		_menu_button.custom_minimum_size = Vector2(0, 40)
	if _help_button != null:
		_help_button.custom_minimum_size = Vector2(40, 40)


## Hints shown when nothing more specific is focused.
func _default_hints() -> Array:
	var pairs: Array = [["A", "Select"], ["B", "Back"], ["Y", "Run"]]
	if _tab_panel != null and not _tab_panel.visible:
		pairs.append(["X", "Tools"])
		pairs.append(["L/R", "Switch"])
	pairs.append(["Start", "Menu"])
	return pairs


## Replace the footer legend. Called by focused widgets, the workspace rows and
## mode changes so the bar always describes what the player can do right now.
func _set_hints(pairs: Array) -> void:
	_hint_pairs = pairs
	if _hint_slot == null:
		return
	for child in _hint_slot.get_children():
		_hint_slot.remove_child(child)
		child.queue_free()
	_hint_bar = UiKit.key_hint_bar(pairs, _settings)
	_hint_slot.add_child(_hint_bar)


## Make a focusable widget swap the footer legend while it is focused.
func _bind_hints(control: Control, pairs: Array) -> void:
	if control == null:
		return
	control.focus_entered.connect(func() -> void: _set_hints(pairs))
	control.focus_exited.connect(func() -> void: _set_hints(_default_hints()))


func _on_preview_state(state: Dictionary) -> void:
	var running := bool(state.get("running", false))
	if _context_panel != null:
		_context_panel.set_running(running)
	if _run_button == null:
		return
	_run_button.text = "Stop" if running else "Run"
	_run_button.theme_type_variation = "GhostButton" if running else "PrimaryButton"


func _on_run_pressed() -> void:
	if App.running:
		App.request_stop()
	else:
		App.request_run()


func _on_status(text: String) -> void:
	if _status_msg == null:
		return
	_status_seq += 1
	var seq := _status_seq
	_status_msg.text = text
	var tw := create_tween()
	tw.tween_interval(5.0)
	tw.tween_callback(func() -> void:
		if seq == _status_seq:
			_status_msg.text = ""
	)


func _refresh_project_labels() -> void:
	if App.project == null:
		return
	var blind := bool(App.debug_flags.get("blind", false))
	_project_label.text = App.project.project_name
	# Blind judging strips product-identifying chrome but keeps real content.
	_logo.visible = not blind
	_brand_title.visible = not blind
	_brand_box.visible = true
	# Without the wordmark the project name carries the header on its own.
	_project_label.theme_type_variation = "Title" if blind else "Faint"
	_refresh_rail_counts()


## Per-tool counts on the rail so its width carries information, not just
## one-word labels.
func _refresh_rail_counts() -> void:
	var project: ProjectData = App.project if App != null else null
	var counts := {}
	if project != null:
		counts = {
			&"code": project.scripts.size(),
			&"graph": project.graphs.size(),
			&"sprite": project.sprites.size(),
			&"sound": project.sounds.size(),
		}
	for tool_id in _rail_counts:
		var label := _rail_counts[tool_id] as Label
		var n := int(counts.get(tool_id, 0))
		label.text = str(n) if n > 0 else ""


func _refresh_context_panel() -> void:
	if _context_panel != null:
		_context_panel.refresh(App.project)


func _on_context_action(id: StringName) -> void:
	match id:
		&"run":
			_on_run_pressed()
		&"save":
			App.save_now()
		&"commands":
			_toggle_palette()
		&"mode":
			App.toggle_mode()


func _refresh_save_label() -> void:
	if _save_label == null:
		return
	if App.current_path == "":
		_save_label.text = "● Unsaved"
		_save_label.add_theme_color_override("font_color", ThemeFactory.TEXT_FAINT)
	else:
		_save_label.text = "● Saved"
		_save_label.add_theme_color_override("font_color", ThemeFactory.MINT)


func _toast(text: String) -> void:
	if _toast_box == null:
		return
	var p := PanelContainer.new()
	p.theme_type_variation = "Toast"
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 8)
	p.add_child(row)
	row.add_child(UiKit.accent_dot(ThemeFactory.MINT, 6))
	var label := Label.new()
	label.text = text
	label.theme_type_variation = "Dim"
	row.add_child(label)
	_toast_box.add_child(p)
	p.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(p, "modulate:a", 1.0, 0.12)
	tw.tween_interval(2.2)
	tw.tween_property(p, "modulate:a", 0.0, 0.3)
	tw.tween_callback(p.queue_free)


# --------------------------------------------------------------------------
# Command palette
# --------------------------------------------------------------------------

func _toggle_palette() -> void:
	if _palette == null:
		return
	if _palette.is_open():
		_palette.close()
	else:
		_open_palette()


func _open_palette() -> void:
	if is_inside_tree():
		_last_focus = get_viewport().gui_get_focus_owner()
	_palette.setup(_build_commands())
	_palette.open()


func _on_palette_closed() -> void:
	if is_instance_valid(_last_focus) and _last_focus.is_inside_tree():
		_last_focus.grab_focus()
	_last_focus = null


# --------------------------------------------------------------------------
# Settings overlay
# --------------------------------------------------------------------------

## Open the settings menu (Menu button, help button, palette command).
func _open_settings() -> void:
	if _settings == null:
		return
	if _palette != null and _palette.is_open():
		_palette.close()
	if _settings_overlay == null:
		_settings_overlay = SettingsOverlayScript.new()
		_settings_overlay.name = "SettingsOverlay"
		_settings_overlay.settings = _settings
		_settings_overlay.scale_changed.connect(_on_scale_changed)
		_settings_overlay.layout_changed.connect(_on_layout_changed)
		_settings_overlay.closed.connect(_on_settings_closed)
		add_child(_settings_overlay)
	if is_inside_tree():
		_last_focus = get_viewport().gui_get_focus_owner()
	_set_hints([["cancel", "Back"], ["accept", "Select"], ["Up/Down", "Navigate"]])
	_settings_overlay.open()


func _on_settings_closed() -> void:
	_set_hints(_default_hints())
	if is_instance_valid(_last_focus) and _last_focus.is_inside_tree():
		_last_focus.grab_focus()
	_last_focus = null


func _on_scale_changed(value: float) -> void:
	var base: Theme = App.theme if App != null and App.theme != null else ThemeFactory.build()
	theme = ThemeFactory.scaled(base, value)


func _on_layout_changed(value: String) -> void:
	if App == null:
		return
	App.set_mode(App.MODE_HANDHELD if value == "compact" else App.MODE_TV)
	_on_mode_changed(App.mode)


func _toggle_layout() -> void:
	if _settings == null:
		return
	_settings.set_layout("compact" if _settings.layout == "wide" else "wide")
	_settings.save()
	_on_layout_changed(_settings.layout)


func _build_commands() -> Array:
	var out: Array = []
	for id in TOOL_ORDER:
		var tool_id: StringName = id
		var def: Dictionary = VIEWS[id]
		out.append({
			"id": "tool_%s" % id,
			"label": "Open %s" % def.label,
			"hint": def.hint,
			"shortcut": "",
			"accent": def.accent,
			"group": "Tools",
			"keywords": "%s tool" % id,
			"icon": id,
			"action": func() -> void: App.set_tool(tool_id),
		})

	out.append({
		"id": "settings",
		"label": "Settings",
		"hint": "Scale, layout, controllers and keys",
		"shortcut": "",
		"accent": ThemeFactory.CYAN,
		"group": "View",
		"keywords": "settings preferences scale layout controller keyboard bindings",
		"action": func() -> void: _open_settings(),
	})
	var handheld := App.mode == App.MODE_HANDHELD
	out.append({
		"id": "layout",
		"label": "Toggle layout",
		"hint": "Switch between wide and compact layouts",
		"shortcut": "F7",
		"accent": ThemeFactory.CYAN,
		"group": "View",
		"keywords": "layout wide compact rail tabs",
		"action": func() -> void: _toggle_layout(),
	})

	if App.running:
		out.append({
			"id": "stop",
			"label": "Stop preview",
			"hint": "Halt the running project",
			"shortcut": "F6",
			"accent": ThemeFactory.RED,
			"group": "Run",
			"keywords": "stop halt game",
			"action": func() -> void: App.request_stop(),
		})
	else:
		out.append({
			"id": "run",
			"label": "Run project",
			"hint": "Launch the preview",
			"shortcut": "F5",
			"accent": ThemeFactory.MINT,
			"group": "Run",
			"keywords": "run play launch game",
			"action": func() -> void: App.request_run(),
		})

	out.append({
		"id": "save",
		"label": "Save project",
		"hint": "Save the project",
		"shortcut": "Ctrl+S",
		"accent": ThemeFactory.AMBER,
		"group": "Project",
		"keywords": "save write disk store",
		"action": func() -> void: App.save_now(),
	})
	out.append({
		"id": "new",
		"label": "New project",
		"hint": "Start again from the demo template",
		"shortcut": "",
		"accent": ThemeFactory.PINK,
		"group": "Project",
		"keywords": "new reset create",
		"action": func() -> void: App.new_project(),
	})
	return out


# --------------------------------------------------------------------------
# Focus graph
# --------------------------------------------------------------------------

## Explicit focus neighbors for every shell region, rebuilt whenever the mode
## or the mounted view changes. Also installs a next/previous ring so Tab and
## D-pad wrap predictably.
func _wire_focus() -> void:
	if not is_inside_tree():
		return
	var ring: Array[Control] = []
	var top: Array[Control] = []
	for c in [_menu_button, _run_button]:
		if c != null and c.visible:
			top.append(c)

	var tools: Array[Control] = []
	if _rail_panel != null and _rail_panel.visible:
		for id in TOOL_ORDER:
			tools.append(_rail_buttons[id])
		if _rail_menu != null and _rail_menu.visible:
			tools.append(_rail_menu)
	elif _tab_panel != null and _tab_panel.visible:
		for id in TOOL_ORDER:
			tools.append(_tab_buttons[id])

	var content := _content_focus_target()
	var utility: Control = null
	if _context_panel != null and _context_panel.visible:
		utility = _first_focusable(_context_panel)
	var help: Control = _help_button if _help_button != null and _help_button.visible else null

	ring.append_array(top)
	ring.append_array(tools)
	if content != null:
		ring.append(content)
	if utility != null:
		ring.append(utility)
	if help != null:
		ring.append(help)

	# Directional wiring ---------------------------------------------------
	for i in top.size():
		var c := top[i]
		c.focus_neighbor_left = c.get_path_to(top[(i - 1 + top.size()) % top.size()])
		c.focus_neighbor_right = c.get_path_to(top[(i + 1) % top.size()])
		c.focus_neighbor_top = c.get_path_to(ring[ring.size() - 1])
		c.focus_neighbor_bottom = c.get_path_to(tools[0] if not tools.is_empty() else ring[0])

	for i in tools.size():
		var t := tools[i]
		t.focus_neighbor_top = t.get_path_to(tools[i - 1] if i > 0 else top[top.size() - 1])
		t.focus_neighbor_bottom = t.get_path_to(tools[i + 1] if i < tools.size() - 1 else (help if help != null else ring[0]))
		t.focus_neighbor_right = t.get_path_to(content if content != null else ring[0])
		t.focus_neighbor_left = t.get_path_to(top[0] if not top.is_empty() else ring[0])
	if content != null:
		var selected: Control = _rail_buttons[App.active_tool] if _rail_panel != null and _rail_panel.visible else _tab_buttons[App.active_tool]
		content.focus_neighbor_left = content.get_path_to(selected)
		content.focus_neighbor_top = content.get_path_to(top[top.size() - 1] if not top.is_empty() else ring[0])
		content.focus_neighbor_bottom = content.get_path_to(help if help != null else ring[0])
		content.focus_neighbor_right = content.get_path_to(utility if utility != null else (help if help != null else ring[0]))
	if utility != null:
		utility.focus_neighbor_left = utility.get_path_to(content if content != null else ring[0])
		utility.focus_neighbor_top = utility.get_path_to(top[top.size() - 1] if not top.is_empty() else ring[0])
		utility.focus_neighbor_bottom = utility.get_path_to(help if help != null else ring[0])
		utility.focus_neighbor_right = utility.get_path_to(help if help != null else ring[0])
	if help != null:
		help.focus_neighbor_top = help.get_path_to(utility if utility != null else (content if content != null else (tools[tools.size() - 1] if not tools.is_empty() else ring[0])))
		help.focus_neighbor_left = help.get_path_to(ring[0])
		help.focus_neighbor_right = help.get_path_to(ring[0])
		help.focus_neighbor_bottom = help.get_path_to(ring[0])

	for i in ring.size():
		var c := ring[i]
		c.focus_next = c.get_path_to(ring[(i + 1) % ring.size()])
		c.focus_previous = c.get_path_to(ring[(i - 1 + ring.size()) % ring.size()])


func _content_focus_target() -> Control:
	if _view_slot == null:
		return null
	for child in _view_slot.get_children():
		var found := _first_focusable(child)
		if found != null:
			return found
	return null


func _first_focusable(node: Node) -> Control:
	if node is Control:
		var c := node as Control
		if c.focus_mode != Control.FOCUS_NONE and c.visible and not c.is_queued_for_deletion():
			return c
	for child in node.get_children():
		var found := _first_focusable(child)
		if found != null:
			return found
	return null


## Live "MODE · FOCUS region" label in the tool header, so a controller user
## always knows where the D-pad will act.
func _update_focus_label() -> void:
	if _focus_label == null or not is_inside_tree():
		return
	var region := "EDITOR"
	var owner := get_viewport().gui_get_focus_owner()
	if _palette != null and _palette.is_open():
		region = "COMMANDS"
	elif owner != null:
		if _is_in(owner, _view_slot):
			region = String(VIEWS.get(App.active_tool, {}).get("label", "TOOL")).to_upper()
		elif _is_in(owner, _context_panel):
			region = "PROJECT"
		elif _is_in(owner, _rail_panel) or _is_in(owner, _tab_panel):
			region = "TOOLS"
		elif _is_in(owner, _topbar):
			region = "TOP BAR"
		elif _is_in(owner, _status_bar):
			region = "STATUS"
	var mode := "COMPACT" if App.mode == App.MODE_HANDHELD else "WIDE"
	var text := "%s · FOCUS %s" % [mode, region]
	if _focus_label.text != text:
		_focus_label.text = text


func _is_in(node: Node, parent: Node) -> bool:
	if node == null or parent == null:
		return false
	return node == parent or parent.is_ancestor_of(node)


func _focus_active_tool(force := false) -> void:
	if not is_inside_tree():
		return
	if _palette != null and _palette.is_open():
		return
	if not force and get_viewport().gui_get_focus_owner() != null:
		return
	var btn: Button = null
	if _rail_panel != null and _rail_panel.visible:
		btn = _rail_buttons.get(App.active_tool)
	elif _tab_panel != null:
		btn = _tab_buttons.get(App.active_tool)
	if btn != null:
		btn.grab_focus()


# --------------------------------------------------------------------------
# Input map + global shortcuts
# --------------------------------------------------------------------------

## The palette action is shell-owned; core's input map does not define it.
func _ensure_actions() -> void:
	if InputMap.has_action(&"palette_open"):
		return
	InputMap.add_action(&"palette_open")
	var key := InputEventKey.new()
	key.physical_keycode = KEY_F10
	InputMap.action_add_event(&"palette_open", key)
	var start := InputEventJoypadButton.new()
	start.button_index = JOY_BUTTON_START
	InputMap.action_add_event(&"palette_open", start)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"palette_open"):
		_toggle_palette()
		get_viewport().set_input_as_handled()
		return
	if _palette != null and _palette.is_open():
		return
	if _settings_overlay != null and _settings_overlay.is_open():
		return
	if event.is_action_pressed(&"ui_cancel"):
		var owner := get_viewport().gui_get_focus_owner()
		if owner != null and _view_slot != null and _view_slot.is_ancestor_of(owner):
			# B backs out of the workspace to the tool rail / tabs.
			_focus_active_tool(true)
			get_viewport().set_input_as_handled()
			return
	if event.is_action_pressed(&"tab_next"):
		App.cycle_tool(1)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed(&"tab_prev"):
		App.cycle_tool(-1)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed(&"btn_tools"):
		App.cycle_tool(1)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed(&"btn_run"):
		App.request_run()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed(&"mode_toggle"):
		_toggle_layout()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed(&"save"):
		App.save_now()
		get_viewport().set_input_as_handled()
