extends SceneTree

## Modular test runner: discovers all tests/test_*.gd modules, runs them, prints PASSED x/y, and exits non-zero on failure.


func _init() -> void:
	var data := GameData.new()
	data.load_all("res://data")

	var ctx := TestContext.new()
	var dir := DirAccess.open("res://tests")
	var modules: Array[String] = []
	if dir != null:
		dir.list_dir_begin()
		var fname: String = dir.get_next()
		while not fname.is_empty():
			if fname.begins_with("test_") and fname.ends_with(".gd") and fname != "test_base.gd":
				modules.append(fname)
			fname = dir.get_next()
		dir.list_dir_end()
	modules.sort()

	for mod_name in modules:
		var script_res: GDScript = load("res://tests/" + mod_name)
		if script_res == null or not script_res.can_instantiate():
			ctx.check(false, "Failed to load/compile test module: " + mod_name)
			continue
		var suite: Variant = script_res.new()
		suite.call("run", data, ctx)

	var passed: int = ctx.assertions - ctx.failures
	print("PASSED %d/%d" % [passed, ctx.assertions])
	quit(1 if ctx.failures > 0 else 0)
