extends SceneTree
## Headless test runner.
## Usage: godot --headless --path . -s tests/test_runner.gd

var _passed := 0
var _failed := 0


func _initialize() -> void:
	var files := _collect("res://tests/unit")
	files.sort()
	print("EZCode test runner - %d file(s)" % files.size())
	for f in files:
		_run_file(f)
	print("\n%d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


func _collect(dir_path: String) -> Array[String]:
	var out: Array[String] = []
	var d := DirAccess.open(dir_path)
	if d == null:
		return out
	var names := d.get_files()
	for n in names:
		if n.ends_with(".gd"):
			out.append(dir_path.path_join(n))
	return out


func _run_file(path: String) -> void:
	var script: Resource = load(path)
	if script == null or not (script is Script) or not (script as Script).can_instantiate():
		print("SKIP (not instantiable): ", path)
		return
	var inst: Variant = (script as Script).new()
	if not inst is TestCase:
		print("SKIP (not a TestCase): ", path)
		return
	var case := inst as TestCase
	var names: Array[String] = []
	for m in case.get_method_list():
		var mn := String(m.name)
		if mn.begins_with("test_") and not names.has(mn):
			names.append(mn)
	names.sort()
	for mn in names:
		case.current = "%s::%s" % [path.get_file().get_basename(), mn]
		case.failures.clear()
		case.before_each()
		case.call(mn)
		case.after_each()
		if case.failures.is_empty():
			_passed += 1
			print("  ok   ", case.current)
		else:
			_failed += 1
			print("  FAIL ", case.current)
			for msg in case.failures:
				print("       - ", msg)
