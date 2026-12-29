extends GutHookScript

# GUT drops a test script it cannot compile with a warning and runs the rest,
# so the file's tests stop running while the totals stay green. This fails the
# run instead.

# GUT's wording for a collected file it will not run (test_collector.gd). A
# script that fails to compile lands here too: it loads without its base class.
const IGNORED_PREFIX: String = "Ignoring script "
const IGNORED_SUFFIX: String = " because it does not extend GutTest"


func run() -> void:
	var dropped: PackedStringArray = dropped_scripts(
			gut.logger.get_warnings(), gut.get_test_collector().scripts)
	if dropped.is_empty():
		return
	for path: String in dropped:
		gut.logger.error("Test script did not load, none of its tests ran: %s" % path)
	set_exit_code(1)


static func dropped_scripts(warnings: Array, collected: Array) -> PackedStringArray:
	var dropped: PackedStringArray = PackedStringArray()
	for warning: Variant in warnings:
		var text: String = str(warning)
		if text.begins_with(IGNORED_PREFIX) and text.ends_with(IGNORED_SUFFIX):
			dropped.append(text.trim_prefix(IGNORED_PREFIX).trim_suffix(IGNORED_SUFFIX))
	for script: Variant in collected:
		if not script.is_loaded and not dropped.has(script.path):
			dropped.append(script.path)
	return dropped
