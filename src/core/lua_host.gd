class_name LuaHost
extends RefCounted
## Contract for the embedded Lua runtime.
## LuaHostImpl (owned by the Lua runtime piece) provides the real one
## on top of this, backed by the native extension when available.

signal output_line(text: String)
signal runtime_error(message: String, line: int)

var available := false


func is_available() -> bool:
	return available


## Boot a sandboxed VM. `api` maps Lua global names to Godot Callables.
func start(_api: Dictionary = {}) -> void:
	pass


func stop() -> void:
	pass


func reset(api: Dictionary = {}) -> void:
	stop()
	start(api)


## Run a chunk of Lua. Returns {ok: bool, error: String, output: Array}.
func run_source(_source: String, _script_name := "main.lua") -> Dictionary:
	return {"ok": false, "error": "Lua runtime not installed", "output": []}


## Call a Lua function defined by the running game.
func call_function(_function_name: String, _args: Array = []) -> Dictionary:
	return {"ok": false, "error": "Lua runtime not installed"}


func has_function(_function_name: String) -> bool:
	return false


## Advance one game frame inside Lua (called by the preview runner).
func frame(_dt: float) -> void:
	pass


## Make an extra value visible to Lua.
func expose(_name: String, _value: Variant) -> void:
	pass


## Runtime metrics for the performance HUD.
func stats() -> Dictionary:
	return {}
