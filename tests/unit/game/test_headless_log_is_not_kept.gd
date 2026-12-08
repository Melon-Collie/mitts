extends GutTest

# With no display GUT's GUI printer still keeps every log line in a
# RichTextLabel, which over the default tier is more memory than a CI runner
# has. `.gutconfig.json`'s pre_run_script (tests/headless_log_hook.gd) turns it
# off; without that line the suite still passes, until the runner dies.


func test_a_headless_run_does_not_keep_its_log_in_the_gui() -> void:
	if not GutUtils.is_headless():
		pass_test("a windowed run shows its log")
		return
	assert_true(gut.logger.get_printer("gui")._disabled, "the GUI printer is off")
