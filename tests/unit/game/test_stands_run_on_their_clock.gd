extends GutTest

# The bowl's reactions and sway run on a clock its owner can slow, hold and
# play forward: a paused replay holds the crowd mid-reaction, and a seek lands
# it part-way through one that began before the new clock.


func _stands() -> ArenaCrowdReactions:
	var stands := ArenaStands.new()
	stands.num_terraces = 2
	stands.upper_terraces = 0
	add_child_autofree(stands)
	return stands.reactions()


func _frames(n: int) -> void:
	for i: int in n:
		await get_tree().process_frame


func test_a_held_clock_holds_a_reaction_where_it_is() -> void:
	var stands: ArenaCrowdReactions = _stands()
	stands.excite(1.0)
	stands.advance(0.1)
	var mid_rise: float = stands._feelings[0].x
	assert_between(mid_rise, 0.05, 0.95, "the control: caught on its way up")
	stands.set_clock_rate(0.0)
	var clock: float = stands._crowd_clock
	await _frames(20)
	assert_eq(stands._feelings[0].x, mid_rise, "held, the burst neither rises nor settles")
	assert_eq(stands._crowd_clock, clock, "and the sway's clock stands still")
	stands.set_clock_rate(1.0)
	await _frames(20)
	assert_gt(stands._feelings[0].x, mid_rise, "released, it carries on up")
	assert_gt(stands._crowd_clock, clock)


func test_a_reaction_started_under_a_held_clock_waits_for_it() -> void:
	var stands: ArenaCrowdReactions = _stands()
	stands.set_clock_rate(0.0)
	stands.excite(1.0)
	await _frames(20)
	assert_eq(stands._feelings[0].x, 0.0)


func test_played_forward_a_burst_is_as_old_as_it_was() -> void:
	var stands: ArenaCrowdReactions = _stands()
	stands.set_clock_rate(0.0)
	stands.excite(1.0)
	stands.advance(1.0)
	assert_almost_eq(stands._feelings[0].x, 1.0, 0.001, "a second in, the bowl is up")
	stands.advance(ArenaCrowdReactions.EXCITE_SPAN_S)
	assert_almost_eq(stands._feelings[0].x, 0.0, 0.001, "its whole span on, settled")


func test_playing_forward_ignores_the_playback_speed() -> void:
	var stands: ArenaCrowdReactions = _stands()
	stands.set_clock_rate(4.0)
	stands.excite(1.0)
	stands.advance(0.125)
	assert_almost_eq(stands._feelings[0].x, 0.5, 0.01, "half the rise, not four times it")


func test_a_reset_drops_every_reaction() -> void:
	var stands: ArenaCrowdReactions = _stands()
	stands.excite(1.0)
	stands.boards_hit(Vector3(13.0, 1.35, 0.0), 2000.0)
	stands.watch_fight(true)
	stands.advance(1.0)
	assert_gt(stands._feelings[0].x, 0.5, "the control")
	assert_gt(stands._look_weight, 0.5, "the control")
	stands.reset()
	await _frames(5)
	assert_eq(stands._feelings[0].x, 0.0)
	assert_eq(stands._bang, 0.0)
	assert_eq(stands._look_weight, 0.0)


# ── Taking sides ─────────────────────────────────────────────────────────────
# Every moment the crowd's sound reacts to, as each side's fans show it.

const Reaction := CrowdReactionRules.Reaction
const HARD_SHOT: float = GameRules.DEFAULT_SLAPPER_POWER_MAX_M_S
const HARD_HIT: float = 5000.0


func _assert_feel(stands: ArenaCrowdReactions, home: CrowdReactionRules.Reaction,
		visitors: CrowdReactionRules.Reaction, why: String) -> void:
	stands.advance(0.3)
	assert_eq(stands._feelings[0].sign(), ArenaCrowd.feeling(home, 1.0), "home fans: " + why)
	assert_eq(stands._feelings[1].sign(), ArenaCrowd.feeling(visitors, 1.0), "visitors: " + why)
	stands.advance(ArenaCrowdReactions.EXCITE_SPAN_S)
	assert_eq(stands._feelings[0], Vector4.ZERO, "settled: " + why)


func test_every_reaction_has_a_pose_of_its_own() -> void:
	for reaction: int in Reaction.values():
		if reaction != Reaction.NONE:
			assert_ne(ArenaCrowd.feeling(reaction as CrowdReactionRules.Reaction, 1.0),
					Vector4.ZERO, Reaction.keys()[reaction])


func test_each_side_shows_what_the_building_sounds() -> void:
	var stands: ArenaCrowdReactions = _stands()
	stands.goal(0)
	_assert_feel(stands, Reaction.CHEER, Reaction.GROAN, "a home goal")
	stands.goal(1)
	_assert_feel(stands, Reaction.GROAN, Reaction.CHEER, "an away goal")
	stands.penalty(0)
	_assert_feel(stands, Reaction.BOO, Reaction.APPLAUSE, "a home penalty")
	stands.check_landed(1, HARD_HIT)
	_assert_feel(stands, Reaction.OOH, Reaction.ROAR, "an away hit")
	var at := Vector3(0.0, 0.5, 26.0)
	var shooters: int = CrowdEnergyRules.threatening_team(at.z)
	stands.on_goalie_stopped_puck(at, HARD_SHOT)
	_assert_feel(stands, CrowdReactionRules.save(shooters, HARD_SHOT),
			CrowdReactionRules.save(1 - shooters, HARD_SHOT), "a save")
	stands.on_post_struck(at, HARD_SHOT)
	_assert_feel(stands, Reaction.OOH, Reaction.OOH, "iron")
	stands.penalty_kill_cleared(1)
	_assert_feel(stands, Reaction.NONE, Reaction.APPLAUSE, "the visitors' kill clears")


func test_a_touch_or_a_soft_hit_moves_nobody() -> void:
	var stands: ArenaCrowdReactions = _stands()
	stands.on_goalie_stopped_puck(Vector3(0.0, 0.5, 26.0), 2.0)
	stands.check_landed(0, 1.0)
	stands.check_landed(-1, HARD_HIT)
	_assert_feel(stands, Reaction.NONE, Reaction.NONE, "nothing to rise for")


func test_the_horn_is_applauded_and_the_win_cheered() -> void:
	var stands: ArenaCrowdReactions = _stands()
	stands.on_score_changed(1, 3)
	stands.on_phase_changed(GamePhase.Phase.END_OF_PERIOD)
	_assert_feel(stands, Reaction.APPLAUSE, Reaction.APPLAUSE, "a period's end")
	stands.on_phase_changed(GamePhase.Phase.GAME_OVER)
	_assert_feel(stands, Reaction.APPLAUSE, Reaction.CHEER, "a home loss")
	stands.on_score_changed(4, 3)
	stands.on_phase_changed(GamePhase.Phase.GAME_OVER)
	_assert_feel(stands, Reaction.CHEER, Reaction.APPLAUSE, "a home win")


func test_a_smaller_moment_does_not_break_a_goal() -> void:
	var stands: ArenaCrowdReactions = _stands()
	stands.goal(1)
	stands.advance(1.0)
	stands.penalty_kill_cleared(0)
	_assert_feel(stands, Reaction.GROAN, Reaction.CHEER, "still the goal")


func test_an_answering_goal_turns_the_building_over() -> void:
	var stands: ArenaCrowdReactions = _stands()
	stands.goal(1)
	stands.advance(1.0)
	stands.goal(0)
	_assert_feel(stands, Reaction.CHEER, Reaction.GROAN, "the answer")


func test_a_call_does_not_end_the_watch_on_a_fight() -> void:
	var stands: ArenaCrowdReactions = _stands()
	stands.watch_fight(true)
	stands.advance(1.0)
	stands.penalty(0)
	stands.advance(ArenaCrowdReactions.EXCITE_SPAN_S)
	assert_gt(stands._feelings[0].x, 0.5)


func test_a_replayed_goal_is_whoever_the_score_says() -> void:
	var stands: ArenaCrowdReactions = _stands()
	var before: Dictionary = {"phase": GamePhase.Phase.PLAYING, "score0": 2, "score1": 1}
	var away: Dictionary = {"phase": GamePhase.Phase.GOAL_CELEBRATION, "score0": 2, "score1": 2}
	var home: Dictionary = {"phase": GamePhase.Phase.GOAL_CELEBRATION, "score0": 3, "score1": 1}
	for clip: Array in [[away, -1.0], [home, 1.0]]:
		stands.on_replay_frame(before, -1)
		assert_eq(stands._feelings[0], Vector4.ZERO, "each clip starts idle")
		stands.on_replay_frame(clip[0], -1)
		stands.advance(1.0)
		assert_eq(stands._feelings[0].x, clip[1])
		assert_eq(stands._feelings[1].x, -float(clip[1]))
