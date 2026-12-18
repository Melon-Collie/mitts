extends GutTest

# The end-to-end proof is .claude/hooks/check-dropped-script-gate.sh, which CI
# runs: it needs a script that does not compile, which this suite cannot hold.

const DroppedScriptHook: GDScript = preload("res://tests/dropped_script_hook.gd")
const CollectedScript: GDScript = preload("res://addons/gut/collected_script.gd")


func test_the_run_is_configured_with_the_hook() -> void:
	assert_eq(gut.post_run_script, "res://tests/dropped_script_hook.gd")


func test_a_script_gut_ignored_is_dropped() -> void:
	var warnings: Array = [
		"Ignoring script res://tests/unit/test_a.gd because it does not extend GutTest",
		"some other warning",
	]
	var dropped: PackedStringArray = DroppedScriptHook.dropped_scripts(warnings, [])
	assert_eq(Array(dropped), ["res://tests/unit/test_a.gd"])


func test_a_collected_script_that_never_loaded_is_dropped() -> void:
	var loaded: RefCounted = CollectedScript.new()
	loaded.path = "res://tests/unit/test_loaded.gd"
	loaded.is_loaded = true
	var unloaded: RefCounted = CollectedScript.new()
	unloaded.path = "res://tests/unit/test_unloaded.gd"
	var dropped: PackedStringArray = DroppedScriptHook.dropped_scripts([], [loaded, unloaded])
	assert_eq(Array(dropped), ["res://tests/unit/test_unloaded.gd"])


func test_this_run_dropped_nothing() -> void:
	var dropped: PackedStringArray = DroppedScriptHook.dropped_scripts(
			gut.logger.get_warnings(), gut.get_test_collector().scripts)
	assert_eq(Array(dropped), [])
