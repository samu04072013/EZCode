extends Node
## Global application state. Autoloaded as "App".
## Owned by the orchestrator: subagents must not edit this file,
## only use its public API and signals.

signal project_changed
signal mode_changed(mode: StringName)
signal tool_changed(tool: StringName)
signal toast_requested(text: String)
signal run_requested
signal stop_requested
signal preview_state_changed(state: Dictionary)
signal status_changed(text: String)
signal lua_output(text: String)
signal project_saved(path: String)
signal project_loaded(path: String)

const MODE_TV := &"tv"
const MODE_HANDHELD := &"handheld"
const TOOL_ORDER: Array[StringName] = [&"code", &"graph", &"sprite", &"sound", &"files"]

var project: ProjectData
var mode: StringName = MODE_TV
var active_tool: StringName = &"code"
var theme: Theme
var io: ProjectIO
var lua: LuaHost
## Flags set by the screenshot harness (--blind, --extra=keyboard, ...).
var debug_flags: Dictionary = {}
var current_path := ""
var running := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_install_actions()
	theme = ThemeFactory.build()
	project = ProjectData.new_demo()
	io = _make_io()
	lua = _make_lua()
	if lua != null:
		lua.output_line.connect(func(t: String) -> void: lua_output.emit(t))


func _make_io() -> ProjectIO:
	var path := "res://src/io/project_store.gd"
	if ResourceLoader.exists(path):
		var s: Script = load(path)
		if s != null and s.can_instantiate():
			var inst: Variant = s.new()
			if inst is ProjectIO:
				return inst
	return ProjectIO.new()


func _make_lua() -> LuaHost:
	var path := "res://src/lua/lua_host_impl.gd"
	if ResourceLoader.exists(path):
		var s: Script = load(path)
		if s != null and s.can_instantiate():
			var inst: Variant = s.new()
			if inst is LuaHost:
				return inst
	return LuaHost.new()


# --------------------------------------------------------------------------
# Public API
# --------------------------------------------------------------------------

func set_tool(id: StringName) -> void:
	if active_tool == id:
		return
	active_tool = id
	tool_changed.emit(id)


func cycle_tool(delta: int) -> void:
	var idx := TOOL_ORDER.find(active_tool)
	idx = wrapi(idx + delta, 0, TOOL_ORDER.size())
	set_tool(TOOL_ORDER[idx])


func set_mode(m: StringName) -> void:
	if m != MODE_TV and m != MODE_HANDHELD:
		return
	if mode == m:
		return
	mode = m
	mode_changed.emit(m)


func toggle_mode() -> void:
	set_mode(MODE_HANDHELD if mode == MODE_TV else MODE_TV)


func toast(text: String) -> void:
	toast_requested.emit(text)


func request_run() -> void:
	run_requested.emit()


func request_stop() -> void:
	stop_requested.emit()


func set_preview_state(state: Dictionary) -> void:
	running = bool(state.get("running", false))
	preview_state_changed.emit(state)


func set_status(text: String) -> void:
	status_changed.emit(text)


func save_now() -> void:
	var path := current_path
	if path == "":
		path = io.default_save_path(project)
	var err := io.save(project, path)
	if err == OK:
		current_path = path
		project_saved.emit(path)
		toast("Saved to %s" % path)
	else:
		toast("Save failed (%s)" % error_string(err))


func load_path(path: String) -> void:
	var p := io.load_project(path)
	if p != null:
		project = p
		current_path = path
		project_changed.emit()
		project_loaded.emit(path)
		toast("Loaded %s" % path)
	else:
		toast("Could not load %s" % path)


func new_project() -> void:
	project = ProjectData.new_demo()
	current_path = ""
	project_changed.emit()


# --------------------------------------------------------------------------
# Input map
# --------------------------------------------------------------------------

func _install_actions() -> void:
	# Nintendo-style face buttons: right face (Joy B index) = accept,
	# bottom face (Joy A index) = cancel.
	_extend_builtin(&"ui_accept", [JOY_BUTTON_B])
	_extend_builtin(&"ui_cancel", [JOY_BUTTON_A])

	_add_action(&"btn_accept", [KEY_ENTER, KEY_SPACE], [JOY_BUTTON_B])
	_add_action(&"btn_cancel", [KEY_ESCAPE], [JOY_BUTTON_A])
	_add_action(&"btn_run", [KEY_F5], [JOY_BUTTON_Y])
	_add_action(&"btn_stop", [KEY_F6], [JOY_BUTTON_X])
	_add_action(&"btn_tools", [KEY_TAB], [JOY_BUTTON_X])
	_add_action(&"tab_prev", [KEY_Q], [JOY_BUTTON_LEFT_SHOULDER])
	_add_action(&"tab_next", [KEY_E], [JOY_BUTTON_RIGHT_SHOULDER])
	_add_action(&"mode_toggle", [KEY_F7], [JOY_BUTTON_BACK])
	_add_action(&"save", [KEY_CTRL | KEY_S], [])


func _add_action(name: StringName, keys: Array, buttons: Array) -> void:
	if InputMap.has_action(name):
		InputMap.erase_action(name)
	InputMap.add_action(name)
	for k in keys:
		var ev := InputEventKey.new()
		ev.physical_keycode = k
		InputMap.action_add_event(name, ev)
	for b in buttons:
		var ev := InputEventJoypadButton.new()
		ev.button_index = b
		InputMap.action_add_event(name, ev)


func _extend_builtin(name: StringName, buttons: Array) -> void:
	if not InputMap.has_action(name):
		return
	for b in buttons:
		var ev := InputEventJoypadButton.new()
		ev.button_index = b
		InputMap.action_add_event(name, ev)
