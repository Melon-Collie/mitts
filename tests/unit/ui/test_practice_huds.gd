extends GutTest

# The tutorial's and the drills' screens: the marks tell the attempts apart, the
# card's buttons leave the keys alone, and the end leads somewhere.


func _drill() -> DrillHUD:
	var hud := DrillHUD.new(DrillRegistry.PASSING_ID)
	add_child_autofree(hud)
	return hud


func _tutorial(id: String) -> TutorialHUD:
	var hud := TutorialHUD.new(id)
	add_child_autofree(hud)
	return hud


func _marks(hud: CanvasLayer) -> Array[PracticeMarks.Mark]:
	return (hud.get("_card") as PracticeCard).marks.marks()


func _results(hud: CanvasLayer) -> PracticeResults:
	return hud.get("_results") as PracticeResults


func test_a_skipped_attempt_is_marked_missed() -> void:
	var hud: DrillHUD = _drill()
	hud.set_progress(1, 4, 0)
	hud.flash_result(true, 1, 4)
	hud.set_progress(2, 4, 1)
	hud.set_progress(3, 4, 1)
	assert_eq(_marks(hud), [PracticeMarks.Mark.MADE, PracticeMarks.Mark.MISSED,
			PracticeMarks.Mark.NOW, PracticeMarks.Mark.AHEAD] as Array[PracticeMarks.Mark])


func test_another_go_starts_with_no_marks() -> void:
	var hud: DrillHUD = _drill()
	hud.set_progress(1, 2, 0)
	hud.flash_result(true, 1, 2)
	hud.show_results(1, 2)
	hud.set_progress(1, 2, 0)
	assert_eq(_marks(hud), [PracticeMarks.Mark.NOW, PracticeMarks.Mark.AHEAD]
			as Array[PracticeMarks.Mark])


func test_the_verdict_follows_the_score() -> void:
	assert_eq(DrillHUD.verdict(10, 10), &"_ALL")
	assert_eq(DrillHUD.verdict(5, 10), &"_MOST")
	assert_eq(DrillHUD.verdict(4, 10), &"_SOME")
	assert_eq(DrillHUD.verdict(0, 10), &"_NONE")


func test_closing_the_results_leaves_and_trying_again_does_not() -> void:
	var hud: DrillHUD = _drill()
	watch_signals(hud)
	hud.show_results(1, 2)
	var again: Button = (_results(hud).get("_choices") as MenuPlateList).get_child(0) as Button
	again.pressed.emit()
	assert_signal_emitted(hud, "retry_pressed")
	assert_signal_not_emitted(hud, "exit_pressed")
	assert_false(_results(hud).visible)
	hud.show_results(1, 2)
	_results(hud).close()
	assert_signal_emit_count(hud, "exit_pressed", 1)


func test_the_card_buttons_never_take_focus() -> void:
	for button: Node in _tutorial(TutorialRegistry.MOVEMENT_ID).get("_card") \
			.find_children("*", "Button", true, false):
		assert_eq((button as Button).focus_mode, Control.FOCUS_NONE)


func test_only_the_last_part_has_no_next_one() -> void:
	for id: String in [TutorialRegistry.MOVEMENT_ID, TutorialRegistry.RULES_ID]:
		var choices: MenuPlateList = _results(_tutorial(id)).get("_choices") as MenuPlateList
		assert_eq(choices.get_child_count(),
				1 if TutorialRegistry.get_next_id(id).is_empty() else 2)


func test_a_bracket_key_is_lettered_as_itself() -> void:
	var label: RichTextLabel = autofree(PracticeCard.prose(16, Color.WHITE))
	label.text = "Tap %s." % PracticeCard.key_name("[")
	assert_eq(label.get_parsed_text(), "Tap [.")
