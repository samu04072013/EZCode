extends Control
## EZCode editor shell: brand bar, tool rail (TV) or bottom tabs (handheld),
## content area, status bar, toasts. Views plug in by scene path.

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

var _content: MarginContainer
var _rail: VBoxContainer
var _rail_panel: PanelContainer
var _tab_panel: PanelContainer
var _tabs: HBoxContainer
var _brand_box: VBoxContainer
var _brand_title: Label
var _project_label: Label
var _mode_group: ButtonGroup
var _tool_group: ButtonGroup
var _mode_tv: Button
var _mode_handheld: Button
var _run_button: Button
var _save_label: Label
var _status_left: Label
var _status_right: Label
var _fps_label: Label
var _lua_label: Label
var _toast_box: VBoxContainer
var _rail_footer: Label
var _rail_buttons := {}
var _tab_buttons := {}


func _ready() -> void:
	theme = App.theme
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_build()
	App.tool_changed.connect(_on_tool_changed)
	App.mode_changed.connect(_on_mode_changed)
	App.toast_requested.connect(_toast)
	App.project_changed.connect(_refresh_project_labels)
	App.project_saved.connect(func(_p: String) -> void: _refresh_save_label())
	App.preview_state_changed.connect(_on_preview_state)
	App.status_changed.connect(func(s: String) -> void: _status_left.text = s)
	_refresh_project_labels()
	_refresh_save_label()
	_on_tool_changed(App.active_tool)
	_on_mode_changed(App.mode)
	_mount_overlays()


## Optional full-screen overlays owned by other pieces (e.g. the preview runner).
## They connect to App signals themselves; the shell only mounts them.
const OPTIONAL_OVERLAYS := [
	"res://src/preview/preview_overlay.tscn",
]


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


func _process(_delta: float) -> void:
	if _fps_label != null:
		_fps_label.text = "%d FPS" % Engine.get_frames_per_second()


# --------------------------------------------------------------------------
# Construction
# --------------------------------------------------------------------------

func _build() -> void:
	var root := VBoxContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 0)
	add_child(root)

	root.add_child(_build_topbar())

	var mid := HBoxContainer.new()
	mid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	mid.add_theme_constant_override("separation", 0)
	root.add_child(mid)

	_rail_panel = PanelContainer.new()
	_rail_panel.theme_type_variation = "RailPanel"
	_rail_panel.custom_minimum_size = Vector2(196, 0)
	mid.add_child(_rail_panel)
	_build_rail()

	_content = MarginContainer.new()
	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_content.add_theme_constant_override("margin_left", 20)
	_content.add_theme_constant_override("margin_right", 20)
	_content.add_theme_constant_override("margin_top", 16)
	_content.add_theme_constant_override("margin_bottom", 16)
	mid.add_child(_content)

	_tab_panel = PanelContainer.new()
	_tab_panel.theme_type_variation = "BottomTabs"
	_tab_panel.visible = false
	root.add_child(_tab_panel)
	_build_tabs()

	root.add_child(_build_statusbar())
	_build_toasts()


func _build_topbar() -> Control:
	var bar := PanelContainer.new()
	bar.theme_type_variation = "Toolbar"
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_bottom", 8)
	bar.add_child(margin)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	margin.add_child(row)

	# Brand -------------------------------------------------------------------
	var logo := PanelContainer.new()
	logo.theme_type_variation = "Logo"
	logo.custom_minimum_size = Vector2(34, 34)
	logo.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var logo_label := Label.new()
	logo_label.text = "EZ"
	logo_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	logo_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	logo_label.add_theme_color_override("font_color", ThemeFactory.INK)
	logo_label.add_theme_font_size_override("font_size", 15)
	logo.add_child(logo_label)
	row.add_child(logo)

	_brand_box = VBoxContainer.new()
	_brand_box.add_theme_constant_override("separation", -2)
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

	_save_label = Label.new()
	_save_label.theme_type_variation = "Faint"
	_save_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_save_label)

	# Mode segmented ------------------------------------------------------------
	var seg := PanelContainer.new()
	seg.theme_type_variation = "Segmented"
	seg.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var seg_row := HBoxContainer.new()
	seg_row.add_theme_constant_override("separation", 2)
	seg.add_child(seg_row)

	_mode_group = ButtonGroup.new()
	_mode_tv = _mode_button("TV", true)
	_mode_handheld = _mode_button("Handheld", false)
	_mode_tv.button_group = _mode_group
	_mode_handheld.button_group = _mode_group
	_mode_tv.pressed.connect(func() -> void: App.set_mode(App.MODE_TV))
	_mode_handheld.pressed.connect(func() -> void: App.set_mode(App.MODE_HANDHELD))
	seg_row.add_child(_mode_tv)
	seg_row.add_child(_mode_handheld)
	row.add_child(seg)

	# Run -------------------------------------------------------------------------
	_run_button = Button.new()
	_run_button.theme_type_variation = "PrimaryButton"
	_run_button.text = "Run"
	_run_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_run_button.custom_minimum_size = Vector2(96, 0)
	_run_button.pressed.connect(_on_run_pressed)
	row.add_child(_run_button)

	return bar


func _mode_button(text: String, pressed: bool) -> Button:
	var b := Button.new()
	b.theme_type_variation = "ModeButton"
	b.text = text
	b.toggle_mode = true
	b.button_pressed = pressed
	b.focus_mode = Control.FOCUS_ALL
	return b


func _build_rail() -> void:
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_right", 12)
	margin.add_theme_constant_override("margin_top", 16)
	margin.add_theme_constant_override("margin_bottom", 12)
	_rail_panel.add_child(margin)

	_rail = VBoxContainer.new()
	_rail.add_theme_constant_override("separation", 6)
	margin.add_child(_rail)

	var header := Label.new()
	header.text = "TOOLS"
	header.theme_type_variation = "Badge"
	_rail.add_child(header)

	_tool_group = ButtonGroup.new()
	for id in TOOL_ORDER:
		var b := _rail_item(id)
		_rail.add_child(b)
		_rail_buttons[id] = b

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_rail.add_child(spacer)

	_rail_footer = Label.new()
	_rail_footer.text = "Godot 4.7 · Lua 5.4"
	_rail_footer.theme_type_variation = "Faint"
	_rail_footer.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_rail.add_child(_rail_footer)


func _rail_item(id: StringName) -> Button:
	var def: Dictionary = VIEWS[id]
	var b := Button.new()
	b.theme_type_variation = "RailButton"
	b.toggle_mode = true
	b.button_group = _tool_group
	b.focus_mode = Control.FOCUS_ALL
	b.custom_minimum_size = Vector2(0, 52)
	b.tooltip_text = String(def.hint)
	b.pressed.connect(func() -> void: App.set_tool(id))

	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_right", 8)
	b.add_child(margin)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 10)
	margin.add_child(row)
	var accent := ColorRect.new()
	accent.color = def.accent
	accent.custom_minimum_size = Vector2(4, 0)
	accent.size_flags_vertical = Control.SIZE_EXPAND_FILL
	accent.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(accent)
	var v := VBoxContainer.new()
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	v.add_theme_constant_override("separation", -2)
	row.add_child(v)
	var title := Label.new()
	title.text = String(def.label)
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(title)
	var hint := Label.new()
	hint.text = String(def.hint)
	hint.theme_type_variation = "Faint"
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(hint)
	return b


func _build_tabs() -> void:
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 10)
	margin.add_theme_constant_override("margin_right", 10)
	margin.add_theme_constant_override("margin_top", 6)
	margin.add_theme_constant_override("margin_bottom", 6)
	_tab_panel.add_child(margin)

	_tabs = HBoxContainer.new()
	_tabs.add_theme_constant_override("separation", 6)
	margin.add_child(_tabs)

	for id in TOOL_ORDER:
		var def: Dictionary = VIEWS[id]
		var b := Button.new()
		b.theme_type_variation = "TabButton"
		b.toggle_mode = true
		b.button_group = _tool_group
		b.text = String(def.label)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(0, 52)
		b.pressed.connect(func() -> void: App.set_tool(id))
		_tabs.add_child(b)
		_tab_buttons[id] = b


func _build_statusbar() -> Control:
	var bar := PanelContainer.new()
	bar.theme_type_variation = "StatusBar"
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_right", 14)
	bar.add_child(margin)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	margin.add_child(row)

	_status_left = Label.new()
	_status_left.theme_type_variation = "Faint"
	_status_left.text = "A Select · B Back · Y Run · X Tools · L/R Tabs · Tab Mode"
	row.add_child(_status_left)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)

	_status_right = Label.new()
	_status_right.theme_type_variation = "Faint"
	row.add_child(_status_right)

	_lua_label = Label.new()
	_lua_label.theme_type_variation = "Faint"
	_lua_label.text = "Lua ready" if App.lua != null and App.lua.is_available() else "Lua offline"
	if App.lua == null or not App.lua.is_available():
		_lua_label.add_theme_color_override("font_color", ThemeFactory.AMBER)
	row.add_child(_lua_label)

	_fps_label = Label.new()
	_fps_label.theme_type_variation = "Faint"
	_fps_label.custom_minimum_size = Vector2(64, 0)
	_fps_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(_fps_label)
	return bar


func _build_toasts() -> void:
	var layer := MarginContainer.new()
	layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_theme_constant_override("margin_bottom", 54)
	add_child(layer)

	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(center)

	_toast_box = VBoxContainer.new()
	_toast_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_box.add_theme_constant_override("separation", 6)
	center.add_child(_toast_box)


# --------------------------------------------------------------------------
# State
# --------------------------------------------------------------------------

func _on_tool_changed(id: StringName) -> void:
	for child in _content.get_children():
		child.queue_free()
	var def: Dictionary = VIEWS.get(id, VIEWS[&"code"])
	var view: Control = null
	var scene_path := String(def.scene)
	if ResourceLoader.exists(scene_path):
		var packed: Resource = load(scene_path)
		if packed is PackedScene:
			var inst: Node = (packed as PackedScene).instantiate()
			if inst is Control:
				view = inst
	if view == null:
		view = _placeholder(id, def)
	_content.add_child(view)

	for tool_id in _rail_buttons:
		(_rail_buttons[tool_id] as Button).set_pressed_no_signal(tool_id == id)
	for tool_id in _tab_buttons:
		(_tab_buttons[tool_id] as Button).set_pressed_no_signal(tool_id == id)


func _placeholder(id: StringName, def: Dictionary) -> Control:
	var center := CenterContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var card := PanelContainer.new()
	card.theme_type_variation = "Card"
	card.custom_minimum_size = Vector2(560, 0)
	center.add_child(card)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	card.add_child(v)

	var tag := Label.new()
	tag.text = String(def.hint).to_upper()
	tag.add_theme_color_override("font_color", def.accent)
	tag.add_theme_font_size_override("font_size", 13)
	v.add_child(tag)

	var title := Label.new()
	title.text = "%s module" % def.label
	title.theme_type_variation = "H1"
	v.add_child(title)

	var body := Label.new()
	body.text = "This piece is being built. It will plug in here without touching the shell."
	body.theme_type_variation = "Dim"
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(body)

	var path := Label.new()
	path.text = String(def.scene)
	path.theme_type_variation = "MonoSmall"
	v.add_child(path)
	return center


func _on_mode_changed(mode: StringName) -> void:
	var handheld := mode == App.MODE_HANDHELD
	if _rail_panel != null:
		_rail_panel.visible = not handheld
	if _tab_panel != null:
		_tab_panel.visible = handheld
	if _mode_tv != null:
		_mode_tv.set_pressed_no_signal(not handheld)
	if _mode_handheld != null:
		_mode_handheld.set_pressed_no_signal(handheld)
	if _content != null:
		var m := 26 if handheld else 20
		_content.add_theme_constant_override("margin_left", m)
		_content.add_theme_constant_override("margin_right", m)
		_content.add_theme_constant_override("margin_top", 20 if handheld else 16)
	_status_right.text = "HANDHELD · 720p" if handheld else "TV · 1080p upscale"


func _on_preview_state(state: Dictionary) -> void:
	var running := bool(state.get("running", false))
	if _run_button == null:
		return
	_run_button.text = "Stop" if running else "Run"
	_run_button.theme_type_variation = "GhostButton" if running else "PrimaryButton"


func _on_run_pressed() -> void:
	if App.running:
		App.request_stop()
	else:
		App.request_run()


func _refresh_project_labels() -> void:
	if App.project == null:
		return
	if not App.debug_flags.get("blind", false):
		_project_label.text = App.project.project_name
		_brand_title.text = "EZCode"
	elif _rail_footer != null:
		# Blind judging: no product-identifying chrome.
		_rail_footer.visible = false
		_project_label.visible = false


func _refresh_save_label() -> void:
	if _save_label == null:
		return
	if App.current_path == "":
		_save_label.text = "● unsaved"
		_save_label.add_theme_color_override("font_color", ThemeFactory.TEXT_FAINT)
	else:
		_save_label.text = "● saved"
		_save_label.add_theme_color_override("font_color", ThemeFactory.MINT)


func _toast(text: String) -> void:
	if _toast_box == null:
		return
	var p := PanelContainer.new()
	p.theme_type_variation = "Toast"
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var l := Label.new()
	l.text = text
	l.theme_type_variation = "Dim"
	p.add_child(l)
	_toast_box.add_child(p)
	p.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(p, "modulate:a", 1.0, 0.12)
	tw.tween_interval(2.2)
	tw.tween_property(p, "modulate:a", 0.0, 0.3)
	tw.tween_callback(p.queue_free)


# --------------------------------------------------------------------------
# Global controller/keyboard shortcuts
# --------------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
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
		App.toggle_mode()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed(&"save"):
		App.save_now()
		get_viewport().set_input_as_handled()
