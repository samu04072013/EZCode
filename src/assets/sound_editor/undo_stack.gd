extends RefCounted
## Tiny bounded undo/redo history for the sound editor.
## Commands are opaque Dictionaries; the editor stores pattern snapshots.

const LIMIT := 64

var _undo: Array = []
var _redo: Array = []


func push(cmd: Dictionary) -> void:
	_undo.append(cmd)
	if _undo.size() > LIMIT:
		_undo.pop_front()
	_redo.clear()


func can_undo() -> bool:
	return not _undo.is_empty()


func can_redo() -> bool:
	return not _redo.is_empty()


## Returns the command to apply (its "before" state) or null.
func undo() -> Variant:
	if _undo.is_empty():
		return null
	var cmd: Dictionary = _undo.pop_back()
	_redo.append(cmd)
	return cmd


## Returns the command to re-apply (its "after" state) or null.
func redo() -> Variant:
	if _redo.is_empty():
		return null
	var cmd: Dictionary = _redo.pop_back()
	_undo.append(cmd)
	return cmd


func clear() -> void:
	_undo.clear()
	_redo.clear()


func undo_size() -> int:
	return _undo.size()


func redo_size() -> int:
	return _redo.size()
