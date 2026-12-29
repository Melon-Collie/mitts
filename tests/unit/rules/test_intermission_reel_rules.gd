extends GutTest

# IntermissionReelRules — what a break shows and how long it lasts.

const _SHORTEST: float = GameRules.INTERMISSION_DURATION - GameRules.INTERMISSION_SETTLE
const _LONGEST: float = GameRules.INTERMISSION_MAX - GameRules.INTERMISSION_SETTLE


func _play(h: Highlight, seconds: float = 0.0) -> Highlight:
	if seconds > 0.0:
		h.from_ts = h.ts - seconds
		h.to_ts = h.ts
	return h


func _save(at: float, xg: float, seconds: float = 0.0) -> Highlight:
	return _play(Highlight.save(at, 0, 5, xg), seconds)


func _goal(at: float, seconds: float) -> Highlight:
	return _play(Highlight.goal(at, 0), seconds)


func test_a_goalless_period_needs_two_highlights() -> void:
	assert_eq(IntermissionReelRules.pick([]).size(), 0)
	assert_eq(IntermissionReelRules.pick([_save(20.0, 0.5)]).size(), 0)
	assert_eq(IntermissionReelRules.pick([_save(20.0, 0.5), _save(40.0, 0.5)]).size(), 2)


func test_two_that_are_one_play_are_one() -> void:
	assert_eq(IntermissionReelRules.pick([_save(20.0, 0.5), _save(21.0, 0.4)]).size(), 0)


func test_one_goal_is_a_reel_with_what_else_there_is() -> void:
	var goal: Highlight = _goal(60.0, 6.0)
	var save: Highlight = _save(20.0, 0.5)
	assert_eq(IntermissionReelRules.pick([goal]), [goal] as Array[Highlight])
	assert_eq(IntermissionReelRules.pick([goal, save]), [save, goal] as Array[Highlight])


func test_the_best_saves_get_the_room_the_goals_leave() -> void:
	var gap: float = IntermissionReelRules.CLIP_GAP_S
	var goal: Highlight = _goal(100.0, _LONGEST - 2.0 * (5.0 + gap) - gap)
	var plays: Array[Highlight] = [goal]
	for i: int in 4:
		plays.append(_save(200.0 + 20.0 * i, 0.2 + 0.05 * i, 5.0))
	var shown: Array[Highlight] = IntermissionReelRules.pick(plays)
	assert_eq(shown, [goal, plays[3], plays[4]] as Array[Highlight], "an exact fit is a fit")
	assert_almost_eq(IntermissionReelRules.window_s(shown), _LONGEST, 0.001)


func test_goals_run_past_the_longest_break_and_leave_no_room() -> void:
	var plays: Array[Highlight] = [_save(5.0, 0.5)]
	for i: int in 8:
		plays.append(_goal(100.0 + 20.0 * i, 9.0))
	var shown: Array[Highlight] = IntermissionReelRules.pick(plays)
	assert_eq(shown.size(), 8)
	assert_false(shown.has(plays[0]))
	assert_gt(IntermissionReelRules.window_s(shown), _LONGEST)


func test_a_short_reel_or_none_leaves_the_shortest_break() -> void:
	assert_eq(IntermissionReelRules.window_s([]), _SHORTEST)
	assert_eq(IntermissionReelRules.window_s([_goal(60.0, 6.0)]), _SHORTEST)
