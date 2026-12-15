extends Node
## Background autosave service.
##
## The project browser spawns one under the scene root, so autosave keeps
## working while other tools are open. It saves only when the project is
## dirty and already lives on project storage, on the interval from
## `App.project.settings.autosave_seconds` (0 disables it).

const NODE_NAME := "EZAutosave"
const MIN_SECONDS := 15

var _timer: Timer
var _dirty := false


func _ready() -> void:
	name = NODE_NAME
	process_mode = Node.PROCESS_MODE_ALWAYS
	_timer = Timer.new()
	_timer.one_shot = false
	add_child(_timer)
	_timer.timeout.connect(_on_timeout)
	App.project_changed.connect(_on_project_changed)
	App.project_saved.connect(_on_saved)
	App.project_loaded.connect(_on_saved)
	_apply_interval()
	_timer.start()


func _apply_interval() -> void:
	if _timer == null:
		return
	var seconds := _interval()
	if seconds <= 0:
		_timer.stop()
		return
	_timer.wait_time = float(seconds)
	if _timer.is_stopped():
		_timer.start()


func _interval() -> int:
	if App.project == null:
		return 0
	var raw := int(App.project.settings.get("autosave_seconds", 60))
	if raw <= 0:
		return 0
	return maxi(raw, MIN_SECONDS)


func _on_project_changed() -> void:
	_dirty = true
	_apply_interval()


func _on_saved(_path: String) -> void:
	_dirty = false


func _on_timeout() -> void:
	if not _dirty or App.current_path == "" or App.project == null or App.io == null:
		return
	var err := App.io.save(App.project, App.current_path)
	if err == OK:
		_dirty = false
		App.project_saved.emit(App.current_path)
		App.set_status("Autosaved %s" % Time.get_time_string_from_system())
	else:
		App.set_status("Autosave failed: %s" % error_string(err))
