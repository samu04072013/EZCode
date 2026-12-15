extends Control
## Right-hand utility column shown in TV mode.
##
## Fills the previously empty right side of the canvas with shell-owned content
## that matters: project overview, quick actions, the project's scripts and
## contextual help for the active tool. It emits hints while focused so the
## footer keeps describing what the player can do.

signal hints_changed(pairs: Array)
signal action_pressed(id: StringName)
signal file_opened(name: String)

const UiKit := preload("res://src/ui/ui_kit.gd")

const HELP := {
	&"code": "Edit Lua with the on-screen or USB keyboard. A opens the file list; L/R switches tools.",
	&"graph": "D-pad pans the graph, A selects a node, B goes back. Y runs the project.",
	&"sprite": "A paints, D-pad moves the cursor, X picks a color. Y runs the project.",
	&"sound": "A places notes, L/R changes channels. Y plays the project.",
	&"files": "A opens a project, B goes back. Y runs the project.",
}

const ACTIONS := [
	["run", "Run project"],
	["save", "Save project"],
	["commands", "Command palette"],
	["mode", "Switch mode"],
]

var tool_id: StringName = &"code"
var project: ProjectData

var _built := false
var _project_title: Label
var _entry_label: Label
var _stats: VBoxContainer
var _files: VBoxContainer
var _help: Label
var _action_buttons := {}


func setup(id: StringName, data: ProjectData) -> void:
	tool_id = id
	project = data
	if not _built:
		_build()
	_refresh()


func refresh(data: ProjectData) -> void:
	project = data
	if _built:
		_refresh()


func set_tool(id: StringName) -> void:
	tool_id = id
	if _built:
		_help.text = String(HELP.get(tool_id, "D-pad moves, A selects, B goes back."))


func set_mode(handheld: bool) -> void:
	if _action_buttons.has("mode"):
		(_action_buttons["mode"] as Button).text = "Switch to TV" if handheld else "Switch to Handheld"


func set_running(running: bool) -> void:
	if _action_buttons.has("run"):
		(_action_buttons["run"] as Button).text = "Stop project" if running else "Run project"


# --------------------------------------------------------------------------
# Construction
# --------------------------------------------------------------------------

func _build() -> void:
	_built = true
	var column := VBoxContainer.new()
	column.name = "ContextColumn"
	column.set_anchors_preset(Control.PRESET_FULL_RECT)
	column.add_theme_constant_override("separation", 10)
	add_child(column)

	column.add_child(UiKit.section_header("Project"))

	_project_title = Label.new()
	_project_title.name = "ProjectTitle"
	_project_title.theme_type_variation = "Title"
	_project_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	column.add_child(_project_title)

	_entry_label = Label.new()
	_entry_label.name = "EntryLabel"
	_entry_label.theme_type_variation = "MonoSmall"
	column.add_child(_entry_label)

	_stats = VBoxContainer.new()
	_stats.name = "ProjectStats"
	_stats.add_theme_constant_override("separation", 2)
	column.add_child(_stats)

	column.add_child(HSeparator.new())
	column.add_child(UiKit.section_header("Quick actions"))

	var actions := VBoxContainer.new()
	actions.name = "QuickActions"
	actions.add_theme_constant_override("separation", 6)
	column.add_child(actions)
	for entry in ACTIONS:
		var action_id := StringName(entry[0])
		var label := String(entry[1])
		var button := Button.new()
		button.name = "Action_%s" % action_id
		button.text = label
		button.custom_minimum_size = Vector2(0, 42)
		button.focus_mode = Control.FOCUS_ALL
		if action_id == &"run":
			button.theme_type_variation = "PrimaryButton"
		button.pressed.connect(func() -> void: action_pressed.emit(action_id))
		button.focus_entered.connect(func() -> void:
			hints_changed.emit([["A", label], ["B", "Back"]])
		)
		button.focus_exited.connect(func() -> void:
			hints_changed.emit([["A", "Select"], ["B", "Back"], ["Y", "Run"], ["Start", "Menu"]])
		)
		actions.add_child(button)
		_action_buttons[action_id] = button

	column.add_child(HSeparator.new())
	column.add_child(UiKit.section_header("Scripts"))

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 116)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	column.add_child(scroll)
	_files = VBoxContainer.new()
	_files.name = "ScriptList"
	_files.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_files.add_theme_constant_override("separation", 2)
	scroll.add_child(_files)

	column.add_child(HSeparator.new())
	column.add_child(UiKit.section_header("Help"))

	_help = Label.new()
	_help.name = "HelpText"
	_help.theme_type_variation = "Dim"
	_help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_help)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(spacer)

	column.add_child(UiKit.key_hint_bar([["Y", "Run"], ["Start", "Commands"]]))


func _refresh() -> void:
	if project == null:
		_project_title.text = "No project"
		_entry_label.text = ""
		return
	_project_title.text = project.project_name
	_entry_label.text = project.entry_script
	set_tool(tool_id)

	for child in _stats.get_children():
		_stats.remove_child(child)
		child.queue_free()
	var rows := [
		["SCRIPTS", project.scripts.size()],
		["GRAPHS", project.graphs.size()],
		["SPRITES", project.sprites.size()],
		["SOUNDS", project.sounds.size()],
	]
	for row in rows:
		var line := HBoxContainer.new()
		var key := Label.new()
		key.text = String(row[0])
		key.theme_type_variation = "SectionLabel"
		key.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line.add_child(key)
		var value := Label.new()
		value.text = str(row[1])
		value.theme_type_variation = "Dim"
		line.add_child(value)
		_stats.add_child(line)

	for child in _files.get_children():
		_files.remove_child(child)
		child.queue_free()
	for raw_name in project.script_names():
		var name := String(raw_name)
		var source := String(project.scripts[raw_name])
		var lines := source.count("\n") + (0 if source.ends_with("\n") else 1)
		var button := Button.new()
		button.name = "Script_%s" % name.validate_node_name()
		button.theme_type_variation = "ListItem"
		button.custom_minimum_size = Vector2(0, 44)
		button.focus_mode = Control.FOCUS_ALL
		button.pressed.connect(func() -> void: file_opened.emit(name))
		button.focus_entered.connect(func() -> void:
			hints_changed.emit([["A", "Open"], ["B", "Back"]])
		)
		button.focus_exited.connect(func() -> void:
			hints_changed.emit([["A", "Select"], ["B", "Back"], ["Y", "Run"], ["Start", "Menu"]])
		)
		var margin := MarginContainer.new()
		margin.set_anchors_preset(Control.PRESET_FULL_RECT)
		margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
		margin.add_theme_constant_override("margin_left", 8)
		margin.add_theme_constant_override("margin_right", 8)
		button.add_child(margin)
		var line := HBoxContainer.new()
		line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		line.add_theme_constant_override("separation", 8)
		margin.add_child(line)
		line.add_child(UiKit.tool_icon(&"code", ThemeFactory.MINT, 16))
		var file_label := Label.new()
		file_label.text = name
		file_label.add_theme_font_size_override("font_size", 16)
		file_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		file_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		file_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		file_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		line.add_child(file_label)
		var lines_label := Label.new()
		lines_label.text = "%d L" % lines
		lines_label.theme_type_variation = "Faint"
		lines_label.add_theme_font_size_override("font_size", 14)
		lines_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		lines_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		line.add_child(lines_label)
		_files.add_child(button)
