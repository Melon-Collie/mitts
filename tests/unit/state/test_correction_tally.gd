extends GutTest


func test_contact_outranks_everything_and_the_puck_comes_last() -> void:
	assert_eq(CorrectionTally.classify(true, true, true, true), CorrectionTally.Situation.CONTACT)
	assert_eq(CorrectionTally.classify(false, true, true, true), CorrectionTally.Situation.BOUNDARY)
	assert_eq(CorrectionTally.classify(false, false, true, true), CorrectionTally.Situation.SHOT)
	assert_eq(CorrectionTally.classify(false, false, false, true), CorrectionTally.Situation.CARRY)
	assert_eq(CorrectionTally.classify(false, false, false, false), CorrectionTally.Situation.SKATE)


func test_a_situation_keeps_its_own_counts() -> void:
	var tally := CorrectionTally.new()
	for _i: int in 3:
		tally.record_check(CorrectionTally.Situation.CARRY)
	tally.record_check(CorrectionTally.Situation.CONTACT)
	tally.record_correction(CorrectionTally.Situation.CARRY, true, false, true, false, true)
	tally.record_correction(CorrectionTally.Situation.CARRY, false, false, false, true, false)
	var out: Dictionary = tally.to_dict()
	assert_eq(out.keys(), ["contact", "carry"], "a situation never checked is left out")
	assert_eq(out["carry"], {"checked": 3, "corrected": 2, "fresh": 1, "position": 0,
			"velocity": 1, "twist": 1, "stick_jumps": 1})
	assert_eq(out["contact"]["corrected"], 0)


func test_the_session_report_carries_the_tally() -> void:
	var summary := NetworkSessionSummary.new()
	summary.corrections.record_check(CorrectionTally.Situation.SKATE)
	assert_eq(summary.to_dict_bounded()["corrections"]["skate"]["checked"], 1)
