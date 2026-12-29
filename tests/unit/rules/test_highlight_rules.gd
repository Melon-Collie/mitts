extends GutTest

# HighlightRules — which saves and hits are highlights, how they rank, and that
# one play is shown once.

const _JUST_UNDER: float = 0.001


func _save(at: float, xg: float) -> Highlight:
	return Highlight.save(at, 0, 5, xg)


func _hit(at: float, force: float, flat: bool = false) -> Highlight:
	return Highlight.hit(at, 0, 3, 5, force, flat)


func _picked(plays: Array[Highlight]) -> Array[Highlight]:
	return HighlightRules.one_a_play(plays)


func test_a_save_counts_from_its_bar() -> void:
	assert_true(HighlightRules.save_counts(HighlightRules.SAVE_MIN_XG))
	assert_false(HighlightRules.save_counts(HighlightRules.SAVE_MIN_XG - _JUST_UNDER))


func test_a_hit_counts_from_its_bar_or_for_laying_him_out() -> void:
	assert_true(HighlightRules.hit_counts(HighlightRules.HIT_MIN_FORCE, false))
	assert_false(HighlightRules.hit_counts(HighlightRules.HIT_MIN_FORCE - _JUST_UNDER, false))
	assert_true(HighlightRules.hit_counts(HitRules.MIN_HIT_IMPULSE, true))


func test_the_likelier_goal_and_the_harder_hit_rank_higher() -> void:
	assert_gt(HighlightRules.rank(_save(0.0, 0.4)), HighlightRules.rank(_save(0.0, 0.2)))
	assert_gt(HighlightRules.rank(_hit(0.0, 13.0)), HighlightRules.rank(_hit(0.0, 11.0)))


func test_a_hit_that_laid_him_out_outranks_any_that_did_not() -> void:
	var softest_flat: float = HighlightRules.rank(_hit(0.0, HitRules.MIN_HIT_IMPULSE, true))
	assert_gte(softest_flat, HighlightRules.rank(_hit(0.0, 100.0)))


func test_the_best_save_and_the_best_hit_rank_level_and_a_goal_above_both() -> void:
	var best_save: float = HighlightRules.rank(_save(0.0, 1.0))
	assert_eq(best_save, HighlightRules.rank(_hit(0.0, 100.0, true)))
	assert_eq(HighlightRules.rank(_save(0.0, HighlightRules.SAVE_MIN_XG)),
			HighlightRules.rank(_hit(0.0, HighlightRules.HIT_MIN_FORCE)), "and so do the barely in")
	assert_gt(HighlightRules.rank(Highlight.goal(0.0, 0)), best_save)


func test_what_misses_its_bar_is_not_shown() -> void:
	assert_eq(_picked([_save(10.0, 0.01), _hit(40.0, 3.5)]).size(), 0)


func test_a_save_or_hit_inside_a_goals_stretch_is_the_goals_play() -> void:
	var goal: Highlight = Highlight.goal(100.0, 1)
	var kept: Array[Highlight] = _picked([_save(99.0, 0.9), _hit(goal.from_ts, 12.0, true), goal])
	assert_eq(kept, [goal] as Array[Highlight])


func test_a_goals_stretch_moved_to_its_play_takes_in_what_that_covers() -> void:
	var goal: Highlight = Highlight.goal(100.0, 1)
	var early: Highlight = _save(goal.from_ts - 2.0, 0.9)
	assert_eq(_picked([early, goal]).size(), 2)
	goal.from_ts -= 3.0
	assert_eq(_picked([early, goal]), [goal] as Array[Highlight])


func test_goals_close_together_are_all_shown() -> void:
	assert_eq(_picked([Highlight.goal(100.0, 0), Highlight.goal(101.0, 1)]).size(), 2)


func test_of_two_that_overlap_the_higher_ranked_is_shown() -> void:
	var good: Highlight = _save(50.0, 0.4)
	assert_eq(_picked([_save(48.0, 0.2), good, _hit(51.0, HighlightRules.HIT_MIN_FORCE)]), [good] as Array[Highlight])


func test_a_play_is_not_dropped_for_one_that_is_itself_dropped() -> void:
	var first: Highlight = _save(50.0, 0.45)
	var middle: Highlight = _save(54.0, 0.3)
	var last: Highlight = _save(58.0, 0.2)
	assert_eq(_picked([first, middle, last]), [first, last] as Array[Highlight])


func test_what_is_shown_is_in_the_order_it_happened() -> void:
	var late: Highlight = _save(90.0, 0.5)
	var early: Highlight = _hit(20.0, 11.0)
	var goal: Highlight = Highlight.goal(60.0, 0)
	assert_eq(_picked([late, goal, early]), [early, goal, late] as Array[Highlight])
