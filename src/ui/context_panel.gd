extends Control
## Right-hand utility column shown in the wide layout.
##
## Subordinate to the workspace by design: compact project overview, a few
## oversized quick actions and contextual help. Emits hints while focused so
## the footer keeps describing what the player can do.

signal hints_changed(pairs: Array)
signal action_pressed(id: StringName)

const UiKit := preload("res://src/ui/ui_kit.gd")

const HELP := {
	&"code": "Edit Lua with the on-screen or USB keyboard. A opens files; L/R switches tools.",
	&"graph": "D-pad pans the graph, A selects a node, B goes back. Y runs.",
	&"sprite": "A paints, D-pad moves the cursor, X picks a color. Y runs.",
	&"sound": "A places notes, L/R changes channels. Y plays.",
	&"files": "A opens a project, B goes back. Y runs.",
}

const ACTIONS := [
	["run", "Run"],
	["save", "Save"],
	["commands", "Menu"],
]

var tool_id: StringName = &"code"
var project: ProjectData

var _built := false
var _project_title: Label
var _entry_label: Label
var _stats: GridContainer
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


func set_mode(_handheld: bool) -> void:
	pass


func set_running(running: bool) -> void:
	if _action_buttons.has("run"):
		(_action_buttons["run"] as Button).text = "Stop" if running else "Run"


# --------------------------------------------------------------------------
# Construction
# --------------------------------------------------------------------------

func _build() -> void:
	_built = true
	var column := VBoxContainer.new()
	column.name = "ContextColumn"
	column.set_anchors_preset(Control.PRESET_FULL_RECT)
	column.add_theme_constant_override("separation", 8)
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
	_entry_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	column.add_child(_entry_label)

	_stats = GridContainer.new()
	_stats.name = "ProjectStats"
	_stats.columns = 2
	_stats.add_theme_constant_override("h_separation", 10)
	_stats.add_theme_constant_override("v_separation", 2)
	column.add_child(_stats)

	column.add_child(HSeparator.new())
	column.add_child(UiKit.section_header("Quick actions"))

	var actions := VBoxContainer.new()
	actions.name = "QuickActions"
	actions.add_theme_constant_override("separation", 8)
	column.add_child(actions)
	for entry in ACTIONS:
		var action_id := StringName(entry[0])
		var label := String(entry[1])
		var button := Button.new()
		button.name = "Action_%s" % action_id
		button.text = label
		button.custom_minimum_size = Vector2(0, 36)
		button.focus_mode = Control.FOCUS_ALL
		button.theme_type_variation = "PrimaryButton" if action_id == &"run" else "GhostButton"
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
	column.add_child(UiKit.section_header("Help"))

	_help = Label.new()
	_help.name = "HelpText"
	_help.theme_type_variation = "Dim"
	_help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_help)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(spacer)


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
		var cell := HBoxContainer.new()
		cell.add_theme_constant_override("separation", 6)
		var key := Label.new()
		key.text = String(row[0])
		key.theme_type_variation = "SectionLabel"
		key.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cell.add_child(key)
		var value := Label.new()
		value.text = str(row[1])
		value.theme_type_variation = "Dim"
		cell.add_child(value)
		_stats.add_child(cell)
