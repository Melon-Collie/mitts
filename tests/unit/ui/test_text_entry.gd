extends GutTest

# Typing with a pad: the on-screen keyboard, and the bug report that needs whole
# sentences from it. Nothing here presses Send, which would post a report.

var _dialog: BugReportDialog = null
var _keyboard: ControllerKeyboard = null


func before_each() -> void:
	_dialog = BugReportDialog.new()
	add_child_autofree(_dialog)
	_keyboard = _dialog.get("_keyboard") as ControllerKeyboard


func _press(lettering: String) -> void:
	for key: Button in _keyboard.get("_keys") as Array[Button]:
		if key.text == lettering and key.visible:
			key.pressed.emit()
			return
	fail_test("no %s key" % lettering)


func _send_button() -> Button:
	return _dialog.get("_send_btn") as Button


func test_a_sentence_can_be_typed() -> void:
	_dialog.open()
	_keyboard.open("", "", 500, _dialog.focus_root(), true)
	for lettering: String in ["N", "O", tr(&"KEYBOARD_SPACE"), "I", "C", "E", "X",
			tr(&"KEYBOARD_DELETE"), "."]:
		_press(lettering)
	_press(tr(&"KEYBOARD_DONE"))
	assert_eq((_dialog.get("_description") as TextEdit).text, "NO ICE.")
	assert_false(_keyboard.visible)
	assert_false(_send_button().disabled)


func test_a_name_takes_no_spaces_and_stops_at_its_limit() -> void:
	_keyboard.open("", "", 2, null)
	for key: Button in _keyboard.get("_sentence_keys") as Array[Button]:
		assert_false(key.visible)
	watch_signals(_keyboard)
	for lettering: String in ["A", "B", "C", tr(&"KEYBOARD_DONE")]:
		_press(lettering)
	assert_signal_emitted_with_parameters(_keyboard, "submitted", ["AB"])


func test_closing_the_keyboard_drops_what_was_typed() -> void:
	_dialog.open()
	_keyboard.open("", "", 500, _dialog.focus_root(), true)
	_press("A")
	_keyboard.close()
	assert_eq((_dialog.get("_description") as TextEdit).text, "")


func test_only_a_report_that_fits_can_be_sent() -> void:
	_dialog.open()
	assert_true(_send_button().disabled, "empty")
	var field: TextEdit = _dialog.get("_description") as TextEdit
	field.text = "x".repeat(BugReporter.MAX_DESCRIPTION_CHARS + 1)
	_dialog.call("_refresh")
	assert_true(_send_button().disabled, "too long")
	field.text = "x".repeat(BugReporter.MAX_DESCRIPTION_CHARS)
	_dialog.call("_refresh")
	assert_false(_send_button().disabled)


func test_a_failed_report_can_be_sent_again() -> void:
	_dialog.open()
	(_dialog.get("_description") as TextEdit).text = "x"
	_dialog.call("_on_submit_completed", BugReporter.Result.FAILED, 500)
	assert_false(_send_button().disabled)


func test_the_thanks_close_only_the_report_they_are_for() -> void:
	_dialog.open()
	_dialog.call("_on_submit_completed", BugReporter.Result.SUCCESS, 201)
	assert_true(_send_button().disabled, "sent once")
	_dialog.open()
	_dialog.call("_close_after_thanks")
	assert_true(_dialog.visible)
