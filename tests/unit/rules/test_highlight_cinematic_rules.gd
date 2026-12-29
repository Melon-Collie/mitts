extends GutTest

# HighlightCinematicRules — how a save or a hit airs again by itself.

const _TS: float = 50.0


func test_the_slow_motion_is_round_the_moment_and_inside_the_clip() -> void:
	for h: Highlight in [Highlight.save(_TS, 0, 7, 0.5), Highlight.hit(_TS, 0, 1, 2, 6.0, true)]:
		var span: Array[float] = HighlightCinematicRules.slowmo_span(h)
		assert_between(_TS, span[0] + GoalReplayRules.SLOWMO_RAMP, span[1],
				"the ramp is over by the moment")
		assert_gt(span[0], h.from_ts)
		assert_lt(span[1] + GoalReplayRules.SLOWMO_RAMP, h.to_ts, "it comes back out")


func test_a_save_is_at_the_net_its_goalies_team_defends() -> void:
	assert_eq(HighlightCinematicRules.net_z(Highlight.save(_TS, 0, 7, 0.5)), GameRules.GOAL_LINE_Z)
	assert_eq(HighlightCinematicRules.net_z(Highlight.save(_TS, 1, 7, 0.5)), -GameRules.GOAL_LINE_Z)


func test_the_hard_cam_has_closed_in_by_the_contact() -> void:
	assert_eq(HighlightCinematicRules.hit_zoom(_TS, _TS - 2.0), 0.0)
	assert_eq(HighlightCinematicRules.hit_zoom(_TS, _TS), 1.0)


func test_a_hit_has_no_net() -> void:
	assert_eq(HighlightCinematicRules.net_z(Highlight.hit(_TS, 1, 1, 2, 6.0, false)), 0.0)
