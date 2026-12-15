class_name PreviewRunner
extends RefCounted
## Drives one preview session: boots the Lua VM, feeds it fixed frames and
## handles pause / step / hot reload. Deliberately UI-free so the whole state
## machine can be exercised headless.
##
## Dependencies are injected (LuaHost + Callables) instead of reaching for
## App, which keeps this class testable and keeps the overlay as the only
## place that knows about autoloads.

signal state_changed(state: StringName)
signal error_reported(message: String, line: int)
signal reloaded(elapsed_ms: int, reason: String)

const STATE_IDLE := &"idle"
const STATE_RUNNING := &"running"
const STATE_PAUSED := &"paused"
const STATE_ERROR := &"error"

## The preview caps the game at 60 fps, matching the console target.
const FRAME_STEP := 1.0 / 60.0

var lua: LuaHost
## () -> Dictionary of Lua global name -> Callable.
var api_provider := Callable()
## () -> Dictionary of script path -> source.
var source_provider := Callable()
## Script that runs last (libraries go first, the entry script goes last).
var entry_name := "main.lua"
## LuaHost.frame() is the contract's "one game frame", and a full runtime
## (see src/lua) runs start() on the first frame itself. Only enable this for
## hosts whose frame() does not manage the lifecycle, or start() runs twice.
var call_start_function := false

var state: StringName = STATE_IDLE
var offline := false
var hot_reload_enabled := true
## Soft reload mode: only restart the VM when the user explicitly asks.
var manual_reload := false

var reload_count := 0
var last_reload_ms := 0
var frame_count := 0
var elapsed := 0.0
var lua_ms := 0.0
var frame_ms := 0.0
var last_error := ""
var last_error_line := 0
var last_hash := 0
var current_script := ""

var _errors_connected := false


func _init(host: LuaHost = null) -> void:
	lua = host


# --------------------------------------------------------------------------
# Queries
# --------------------------------------------------------------------------

func is_running() -> bool:
	return state == STATE_RUNNING


## Running, paused or showing an error: the preview overlay stays useful.
func is_active() -> bool:
	return state == STATE_RUNNING or state == STATE_PAUSED or state == STATE_ERROR


func is_paused() -> bool:
	return state == STATE_PAUSED


func has_error() -> bool:
	return state == STATE_ERROR


# --------------------------------------------------------------------------
# Lifecycle
# --------------------------------------------------------------------------

func start() -> bool:
	last_error = ""
	last_error_line = 0
	offline = lua == null or not lua.is_available()
	if offline:
		_set_state(STATE_IDLE)
		error_reported.emit("Lua runtime offline - the preview starts when the Lua runtime is installed", 0)
		return false

	_connect_errors()
	frame_count = 0
	elapsed = 0.0
	lua_ms = 0.0
	frame_ms = 0.0
	reload_count = 0
	last_reload_ms = 0

	lua.start(_build_api())
	_set_state(STATE_RUNNING)
	# Hash before running: a script error still allows an edit to trigger a reload.
	last_hash = _sources_hash()
	if not _run_sources():
		return false
	_call_start()
	return state == STATE_RUNNING


func stop() -> void:
	if lua != null:
		lua.stop()
	_set_state(STATE_IDLE)


## Drop the runtime_error connection. Call when the owner goes away.
func dispose() -> void:
	if lua != null and _errors_connected and lua.runtime_error.is_connected(_on_runtime_error):
		lua.runtime_error.disconnect(_on_runtime_error)
	_errors_connected = false


func pause() -> void:
	if state == STATE_RUNNING:
		_set_state(STATE_PAUSED)


func resume() -> void:
	if state == STATE_PAUSED:
		_set_state(STATE_RUNNING)


func toggle_pause() -> void:
	if state == STATE_PAUSED:
		resume()
	else:
		pause()


## Advance exactly one frame while paused.
func step(dt: float = FRAME_STEP) -> bool:
	if state != STATE_PAUSED or lua == null:
		return false
	lua.frame(dt)
	frame_count += 1
	elapsed += dt
	return true


## Run one game frame. The overlay calls this at a capped 60 fps.
func tick(dt: float = FRAME_STEP) -> void:
	if state != STATE_RUNNING or lua == null:
		return
	var t0 := Time.get_ticks_usec()
	lua.frame(dt)
	var took := float(Time.get_ticks_usec() - t0) / 1000.0
	lua_ms = took if lua_ms <= 0.0 else lerpf(lua_ms, took, 0.2)
	var total := dt * 1000.0
	frame_ms = total if frame_ms <= 0.0 else lerpf(frame_ms, maxf(total, took), 0.15)
	frame_count += 1
	elapsed += dt


## Reboot the VM and rerun every script. Returns false when the rerun failed.
func reload(reason := "manual") -> bool:
	if not is_active() or lua == null:
		return false
	var t0 := Time.get_ticks_msec()
	lua.reset(_build_api())
	_set_state(STATE_RUNNING)
	last_hash = _sources_hash()
	var ok := _run_sources()
	if ok:
		_call_start()
	ok = ok and state == STATE_RUNNING
	last_reload_ms = int(Time.get_ticks_msec() - t0)
	reload_count += 1
	if ok:
		reloaded.emit(last_reload_ms, reason)
	return ok


## Compare the scripts against the last loaded hash and hot-reload on change.
## In soft-reload mode nothing happens unless `force` is set (the Reload button).
func check_hot_reload(sources: Dictionary, force := false) -> bool:
	if not is_active():
		return false
	if not force and (manual_reload or not hot_reload_enabled):
		return false
	var h := scripts_hash(sources)
	if h == last_hash:
		return false
	return reload("manual" if force else "hot")


# --------------------------------------------------------------------------
# Stats
# --------------------------------------------------------------------------

func stats() -> Dictionary:
	var mem_kb := float(OS.get_static_memory_usage()) / 1024.0
	var fps := 0.0
	if frame_ms > 0.001:
		fps = 1000.0 / frame_ms
	var out := {
		"state": state,
		"offline": offline,
		"fps": fps,
		"frame_ms": frame_ms,
		"lua_ms": lua_ms,
		"memory_kb": mem_kb,
		"frames": frame_count,
		"elapsed": elapsed,
		"reloads": reload_count,
		"last_reload_ms": last_reload_ms,
	}
	if lua != null and lua.is_available():
		var extra := lua.stats()
		for key in extra:
			var value: Variant = extra[key]
			var kind := typeof(value)
			if kind == TYPE_FLOAT or kind == TYPE_INT:
				# Real runtime metrics win when they are meaningful.
				if float(value) > 0.0:
					out[key] = value
			elif not out.has(key):
				out[key] = value
	return out


# --------------------------------------------------------------------------
# Hashing
# --------------------------------------------------------------------------

## Stable content hash of a scripts dictionary (order independent).
static func scripts_hash(scripts: Dictionary) -> int:
	var keys: Array = scripts.keys()
	keys.sort()
	var acc := ""
	for k in keys:
		acc += "%s\u0001%s\u0002" % [str(k), str(scripts[k])]
	return acc.hash()


## Best-effort line number from a Lua error string ("main.lua:12: ...").
static func line_from_error(message: String) -> int:
	var parts := message.split(":")
	for i in range(1, parts.size()):
		var p := parts[i].strip_edges()
		if p.is_valid_int():
			return int(p)
	return 0


# --------------------------------------------------------------------------
# Internals
# --------------------------------------------------------------------------

func _sources() -> Dictionary:
	if not source_provider.is_valid():
		return {}
	var value: Variant = source_provider.call()
	return value if value is Dictionary else {}


func _sources_hash() -> int:
	return scripts_hash(_sources())


func _build_api() -> Dictionary:
	if not api_provider.is_valid():
		return {}
	var value: Variant = api_provider.call()
	return value if value is Dictionary else {}


func _run_sources() -> bool:
	var sources := _sources()
	var names: Array = sources.keys()
	names.sort()
	if sources.has(entry_name):
		names.erase(entry_name)
		names.append(entry_name)
	for name in names:
		var script_name := String(name)
		current_script = script_name
		var res: Dictionary = lua.run_source(String(sources[name]), script_name)
		if not bool(res.get("ok", false)):
			var message := String(res.get("error", "Lua error"))
			var line := int(res.get("line", 0))
			if line <= 0:
				line = line_from_error(message)
			_fail(message, line)
			return false
	return true


func _call_start() -> void:
	if not call_start_function or lua == null or state != STATE_RUNNING:
		return
	if not lua.has_function("start"):
		return
	var res: Dictionary = lua.call_function("start", [])
	if not bool(res.get("ok", true)):
		var message := String(res.get("error", "start() failed"))
		var line := int(res.get("line", 0))
		if line <= 0:
			line = line_from_error(message)
		_fail(message, line)


func _connect_errors() -> void:
	if lua == null or _errors_connected:
		return
	if not lua.runtime_error.is_connected(_on_runtime_error):
		lua.runtime_error.connect(_on_runtime_error)
	_errors_connected = true


func _on_runtime_error(message: String, line: int) -> void:
	if state == STATE_IDLE:
		return
	_fail(message, line)


func _fail(message: String, line: int) -> void:
	# A runtime error surfaces both through run_source()'s result and the
	# LuaHost.runtime_error signal - report it once.
	if state == STATE_ERROR and last_error == message and last_error_line == line:
		return
	last_error = message
	last_error_line = line
	_set_state(STATE_ERROR)
	error_reported.emit(message, line)


func _set_state(next: StringName) -> void:
	if state == next:
		return
	state = next
	state_changed.emit(state)
