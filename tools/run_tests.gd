extends Node

## Headless CI entry point (WP-0: "smoke test wired to a runner script").
## Run with:
##   Godot_v4.8 --headless --path <project> --quit res://tools/run_tests.tscn
## Discovers every test_*.gd under res://tests/, runs it through the plugin's
## McpTestRunner, prints failures, and sets a non-zero exit code on failure.

const TESTS_ROOT := "res://tests"


func _ready() -> void:
	var suites: Array[McpTestSuite] = _discover()
	if suites.is_empty():
		push_error("run_tests: no McpTestSuite found under " + TESTS_ROOT)
	get_tree().quit(1)
	var failures := 0
	var tests := 0
	for suite: McpTestSuite in suites:
		# One runner per suite: `McpTestRunner` keeps its registered tests across `run_suite`
		# calls, so a shared runner recounts the first suite in every later report.
		var runner := McpTestRunner.new()
		runner.run_suite(suite)
		var report: Dictionary = runner.get_results(true)
		tests += int(report.total)
		failures += int(report.failed)
		print("suite %-14s passed=%s failed=%s skipped=%s" % [
			suite.suite_name(), report.passed, report.failed, report.skipped
		])
		for failure: Dictionary in report.get("failures", []):
			print("  FAIL %s::%s -> %s" % [failure.suite, failure.test, failure.message])
	print("run_tests: %s test(s), %s failure(s)" % [tests, failures])
	get_tree().quit(1 if failures > 0 else 0)


func _discover() -> Array[McpTestSuite]:
	var out: Array[McpTestSuite] = []
	if not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(TESTS_ROOT)):
		return out
	var queue: Array[String] = [TESTS_ROOT]
	while not queue.is_empty():
		var dir: String = queue.pop_back()
		var dir_access := DirAccess.open(dir)
		if dir_access == null:
			continue
		dir_access.list_dir_begin()
		var entry: String = dir_access.get_next()
		while not entry.is_empty():
			if entry.begins_with("."):
				entry = dir_access.get_next()
				continue
			var child: String = dir.path_join(entry)
			if dir_access.current_is_dir():
				queue.append(child)
			elif entry.begins_with("test_") and entry.ends_with(".gd"):
				var script: Script = ResourceLoader.load(child, "", ResourceLoader.CACHE_MODE_IGNORE)
				if script != null and script.can_instantiate():
					var instance: Object = script.new()
					if instance is McpTestSuite:
						out.append(instance)
					else:
						instance.free()
			entry = dir_access.get_next()
		dir_access.list_dir_end()
	return out
