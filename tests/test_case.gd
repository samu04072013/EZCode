class_name TestCase
extends RefCounted
## Minimal assertion base. Every tests/unit/*.gd extends this and
## defines test_* methods. See tests/test_runner.gd.

var failures: Array[String] = []
var current := ""


func before_each() -> void:
	pass


func after_each() -> void:
	pass


func fail(msg: String) -> void:
	failures.append("%s: %s" % [current, msg])


func assert_true(value: bool, msg := "") -> void:
	if not value:
		fail("expected true %s" % msg)


func assert_false(value: bool, msg := "") -> void:
	if value:
		fail("expected false %s" % msg)


func assert_eq(a: Variant, b: Variant, msg := "") -> void:
	if a != b:
		fail("expected %s == %s %s" % [str(a), str(b), msg])


func assert_ne(a: Variant, b: Variant, msg := "") -> void:
	if a == b:
		fail("expected %s != %s %s" % [str(a), str(b), msg])


func assert_not_null(value: Variant, msg := "") -> void:
	if value == null:
		fail("expected not null %s" % msg)


func assert_null(value: Variant, msg := "") -> void:
	if value != null:
		fail("expected null, got %s %s" % [str(value), msg])


func assert_gt(a: float, b: float, msg := "") -> void:
	if not a > b:
		fail("expected %s > %s %s" % [str(a), str(b), msg])
