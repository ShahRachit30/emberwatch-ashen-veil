class_name TestContext
extends RefCounted

## Shared assertion counter and reporter for modular headless test suites.

var assertions: int = 0
var failures: int = 0


func check(cond: bool, msg: String) -> void:
	assertions += 1
	if not cond:
		failures += 1
		push_error("ASSERT FAILED: " + msg)
		print("FAIL: " + msg)
