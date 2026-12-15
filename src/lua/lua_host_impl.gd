class_name LuaHostImpl
extends LuaHost
## Real Lua 5.4 runtime for EZCode.
##
## Backed by the ezlua GDExtension (addons/ezlua) when it is built and
## loadable; otherwise `is_available()` stays false and the editor keeps
## working with the base LuaHost contract. The VM itself is sandboxed
## (no io/os/package/debug, no file loading) and every call runs under an
## instruction + wall-clock budget so a runaway script cannot freeze the
## editor.
##
## Games may define `start`, `update(dt)` and `draw(dt)`; `frame(dt)` calls
## them. `start` runs once, `update`/`draw` every frame.

const RUNTIME_NAME := "lua5.4-gdextension"

## Interactive calls (run_source / call_function): generous but bounded.
const DEFAULT_INSTRUCTION_BUDGET := 1_000_000
const DEFAULT_TIME_BUDGET_MS := 500.0
## One preview frame at 60 fps: must fit in the frame, with headroom for
## Godot itself. The 10k-particle benchmark uses ~282k instructions per
## frame, so 500k leaves headroom; the 8 ms wall clock is the real guard
## on slower (console-class) hardware.
const DEFAULT_FRAME_INSTRUCTION_BUDGET := 500_000
const DEFAULT_FRAME_TIME_BUDGET_MS := 8.0

## Console-style face/d-pad order used by btn(): left, up, right, down,
## A (accept), B (cancel), X (tools), Y (run), L, R, minus, plus.
const BTN_ACTIONS: Array[StringName] = [
	&"ui_left", &"ui_up", &"ui_right", &"ui_down",
	&"ui_accept", &"btn_cancel", &"btn_tools", &"btn_run",
	&"tab_prev", &"tab_next", &"mode_toggle", &"ui_accept",
]

var _vm: Variant = null
var _api: Dictionary = {}
var _exposed: Dictionary = {}
var _started := false
var _time := 0.0
var _frames := 0
var _instruction_budget := DEFAULT_INSTRUCTION_BUDGET
var _time_budget_ms := DEFAULT_TIME_BUDGET_MS
var _frame_instruction_budget := DEFAULT_FRAME_INSTRUCTION_BUDGET
var _frame_time_budget_ms := DEFAULT_FRAME_TIME_BUDGET_MS
var _last_error: Dictionary = {}
var _lines_emitted := 0
var _crashed := false


func _init() -> void:
	available = ClassDB.class_exists(&"LuaVM")
	if available:
		_vm = ClassDB.instantiate(&"LuaVM")
		if _vm == null:
			available = false


# --------------------------------------------------------------------------
# Lifecycle
# --------------------------------------------------------------------------

func start(api: Dictionary = {}) -> void:
	_api = api.duplicate()
	_exposed = {}
	_boot()


func _boot() -> void:
	if _vm == null:
		return
	_vm.close()
	if not bool(_vm.create()):
		available = false
		return
	_vm.open_sandboxed_libs()
	_vm.set_output_limit(2000)
	_apply_budget()
	_install_defaults()
	for name in _api:
		_set_global(name, _api[name])
	for name in _exposed:
		_set_global(name, _exposed[name])
	_started = true
	_crashed = false
	_frames = 0
	_time = 0.0


## Hot reset: tear the VM down and boot a fresh one with the same API.
func reset(api: Dictionary = {}) -> void:
	stop()
	if not api.is_empty():
		_api = api.duplicate()
	_boot()


func stop() -> void:
	if _vm != null:
		_vm.close()
	_started = false
	_crashed = false
	_frames = 0
	_time = 0.0


# --------------------------------------------------------------------------
# Execution
# --------------------------------------------------------------------------

func run_source(source: String, script_name := "main.lua") -> Dictionary:
	if not _started:
		return _not_started()
	_apply_budget()
	var r: Dictionary = _vm.run_source(source, script_name)
	return _finish(r)


func call_function(function_name: String, args: Array = []) -> Dictionary:
	if not _started:
		return _not_started()
	_apply_budget()
	var r: Dictionary = _vm.call_function(function_name, args)
	return _finish(r)


func has_function(function_name: String) -> bool:
	if not _started:
		return false
	return bool(_vm.has_function(function_name))


## One game frame. `start` runs once, then `update(dt)` and `draw(dt)`.
func frame(dt: float) -> void:
	if not _started or _crashed:
		return
	_time += dt
	_frames += 1
	_vm.set_budget(_frame_instruction_budget, _frame_time_budget_ms)
	if _frames == 1 and has_function("start"):
		if not bool(_invoke("start", []).get("ok", false)):
			_crashed = true
			return
	if has_function("update"):
		var up: Dictionary = _invoke("update", [dt])
		if not bool(up.get("ok", false)):
			_crashed = true
			return
	if has_function("draw"):
		if not bool(_invoke("draw", [dt]).get("ok", false)):
			_crashed = true


func _invoke(function_name: String, args: Array) -> Dictionary:
	var r: Dictionary = _vm.call_function(function_name, args)
	return _finish(r)


# --------------------------------------------------------------------------
# Globals
# --------------------------------------------------------------------------

func expose(name: String, value: Variant) -> void:
	_exposed[name] = value
	if _started and _vm != null:
		_set_global(name, value)


func _set_global(name: String, value: Variant) -> void:
	if value is Callable:
		_vm.set_global_callable(name, value)
	else:
		_vm.set_global(name, value)


func _install_defaults() -> void:
	_set_global("time", func() -> float: return _time)
	_set_global("btn", Callable(self, "_default_btn"))
	_set_global("key", Callable(self, "_default_key"))
	# Drawing/audio defaults are no-ops; the preview runner passes real
	# renderers through start()'s api dictionary (P6 owns the renderer).
	_set_global("cls", func(_color: Variant = null) -> void: pass)
	_set_global("rectfill", func(_x: Variant = 0, _y: Variant = 0, _w: Variant = 0, _h: Variant = 0, _color: Variant = null) -> void: pass)
	_set_global("circfill", func(_x: Variant = 0, _y: Variant = 0, _r: Variant = 0, _color: Variant = null) -> void: pass)
	_set_global("sprite", func(_index: Variant = 0, _x: Variant = 0, _y: Variant = 0) -> void: pass)
	_set_global("spr", func(_index: Variant = 0, _x: Variant = 0, _y: Variant = 0) -> void: pass)
	_set_global("sfx", func(_index: Variant = 0) -> void: pass)


func _default_btn(index: int) -> bool:
	if index < 0 or index >= BTN_ACTIONS.size():
		return false
	var action := BTN_ACTIONS[index]
	if not InputMap.has_action(action):
		return false
	return Input.is_action_pressed(action)


func _default_key(physical_keycode: int) -> bool:
	return Input.is_physical_key_pressed(physical_keycode)


# --------------------------------------------------------------------------
# Budget / output / metrics
# --------------------------------------------------------------------------

func set_budget(instructions: int, time_ms := DEFAULT_TIME_BUDGET_MS) -> void:
	_instruction_budget = maxi(instructions, 0)
	_time_budget_ms = maxf(time_ms, 0.0)
	_apply_budget()


func set_frame_budget(instructions: int, time_ms := DEFAULT_FRAME_TIME_BUDGET_MS) -> void:
	_frame_instruction_budget = maxi(instructions, 0)
	_frame_time_budget_ms = maxf(time_ms, 0.0)


func get_budget() -> Dictionary:
	return {
		"instructions": _instruction_budget,
		"time_ms": _time_budget_ms,
		"frame_instructions": _frame_instruction_budget,
		"frame_time_ms": _frame_time_budget_ms,
	}


func _apply_budget() -> void:
	if _vm != null:
		_vm.set_budget(_instruction_budget, _time_budget_ms)


## Cap the VM heap (0 = no cap). On console, 64-128 MB per game is plenty;
## exceeding it raises a normal Lua "not enough memory" error.
func set_memory_limit_kb(kb: int) -> void:
	if _vm != null:
		_vm.set_memory_limit_kb(kb)


func _drain_output() -> Array:
	var out: Array = []
	if _vm == null:
		return out
	var lines: PackedStringArray = _vm.drain_output()
	for line in lines:
		out.append(line)
		_lines_emitted += 1
		output_line.emit(line)
	return out


func _finish(r: Dictionary) -> Dictionary:
	var out := _drain_output()
	var res := {
		"ok": bool(r.get("ok", false)),
		"error": String(r.get("error", "")),
		"line": int(r.get("line", 0)),
		"output": out,
	}
	if r.has("result"):
		res["result"] = r["result"]
	if bool(r.get("budget_exceeded", false)):
		res["budget_exceeded"] = true
	if not bool(res["ok"]):
		_last_error = res
		runtime_error.emit(String(res["error"]), int(res["line"]))
	return res


func _not_started() -> Dictionary:
	return {"ok": false, "error": "Lua runtime not started", "line": 0, "output": []}


func last_error() -> Dictionary:
	return _last_error.duplicate()


func stats() -> Dictionary:
	var s := {
		"runtime": RUNTIME_NAME,
		"available": available,
		"started": _started,
		"frames": _frames,
		"crashed": _crashed,
		"time": _time,
		"lines": _lines_emitted,
		"instruction_budget": _instruction_budget,
		"frame_instruction_budget": _frame_instruction_budget,
	}
	if _vm != null:
		s.merge(_vm.stats(), true)
	return s
