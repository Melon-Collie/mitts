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
	var mid_rise: float = stands._mood.x
	assert_between(mid_rise, 0.05, 0.95, "the control: caught on its way up")
	stands.set_clock_rate(0.0)
	var clock: float = stands._crowd_clock
	await _frames(20)
	assert_eq(stands._mood.x, mid_rise, "held, the burst neither rises nor settles")
	assert_eq(stands._crowd_clock, clock, "and the sway's clock stands still")
	stands.set_clock_rate(1.0)
	await _frames(20)
	assert_gt(stands._mood.x, mid_rise, "released, it carries on up")
	assert_gt(stands._crowd_clock, clock)


func test_a_reaction_started_under_a_held_clock_waits_for_it() -> void:
	var stands: ArenaCrowdReactions = _stands()
	stands.set_clock_rate(0.0)
	stands.excite(1.0)
	await _frames(20)
	assert_eq(stands._mood.x, 0.0)


func test_played_forward_a_burst_is_as_old_as_it_was() -> void:
	var stands: ArenaCrowdReactions = _stands()
	stands.set_clock_rate(0.0)
	stands.excite(ArenaCrowdReactions.GOAL_EXCITEMENT)
	stands.advance(1.0)
	assert_almost_eq(stands._mood.x, 1.0, 0.001, "a second in, the bowl is up")
	stands.advance(ArenaCrowdReactions.EXCITE_SPAN_S)
	assert_almost_eq(stands._mood.x, 0.0, 0.001, "its whole span on, settled")


func test_playing_forward_ignores_the_playback_speed() -> void:
	var stands: ArenaCrowdReactions = _stands()
	stands.set_clock_rate(4.0)
	stands.excite(1.0)
	stands.advance(0.125)
	assert_almost_eq(stands._mood.x, 0.5, 0.01, "half the rise, not four times it")


func test_a_reset_drops_every_reaction() -> void:
	var stands: ArenaCrowdReactions = _stands()
	stands.excite(1.0)
	stands.boards_hit(Vector3(13.0, 1.35, 0.0), 2000.0)
	stands.watch_fight(true)
	stands.advance(1.0)
	assert_gt(stands._mood.x, 0.5, "the control")
	assert_gt(stands._look_weight, 0.5, "the control")
	stands.reset()
	await _frames(5)
	assert_eq(stands._mood.x, 0.0)
	assert_eq(stands._bang, 0.0)
	assert_eq(stands._look_weight, 0.0)


func test_a_goal_lifts_its_own_fans_and_drops_the_others() -> void:
	var stands: ArenaCrowdReactions = _stands()
	stands.goal(1)
	stands.advance(1.0)
	assert_eq(stands._mood, Vector2(-1.0, 1.0), "the visitors' goal in the home building")
	stands.reset()
	stands.goal(0)
	stands.advance(1.0)
	assert_eq(stands._mood, Vector2(1.0, -1.0))
	stands.advance(ArenaCrowdReactions.EXCITE_SPAN_S)
	assert_eq(stands._mood, Vector2.ZERO, "both sides settle")


func test_a_rumble_does_not_cheer_the_dejected() -> void:
	var stands: ArenaCrowdReactions = _stands()
	stands.goal(1)
	stands.advance(1.0)
	stands.excite(0.4)
	stands.advance(1.0)
	assert_eq(stands._mood, Vector2(-1.0, 1.0))


func test_an_answering_goal_turns_the_building_over() -> void:
	var stands: ArenaCrowdReactions = _stands()
	stands.goal(1)
	stands.advance(1.0)
	stands.goal(0)
	stands.advance(1.0)
	assert_eq(stands._mood, Vector2(1.0, -1.0))


func test_the_final_horn_goes_to_the_winners_fans() -> void:
	var stands: ArenaCrowdReactions = _stands()
	stands.on_score_changed(1, 3)
	stands.on_phase_changed(GamePhase.Phase.GAME_OVER)
	stands.advance(1.0)
	assert_lt(stands._mood.x, 0.0)
	assert_gt(stands._mood.y, 0.0)


func test_a_replayed_goal_is_whoever_the_score_says() -> void:
	var stands: ArenaCrowdReactions = _stands()
	var before: Dictionary = {"phase": GamePhase.Phase.PLAYING, "score0": 2, "score1": 1}
	var away: Dictionary = {"phase": GamePhase.Phase.GOAL_CELEBRATION, "score0": 2, "score1": 2}
	var home: Dictionary = {"phase": GamePhase.Phase.GOAL_CELEBRATION, "score0": 3, "score1": 1}
	for clip: Array in [[away, Vector2(-1.0, 1.0)], [home, Vector2(1.0, -1.0)]]:
		stands.on_replay_frame(before, -1)
		assert_eq(stands._mood, Vector2.ZERO, "each clip starts idle")
		stands.on_replay_frame(clip[0], -1)
		stands.advance(1.0)
		assert_eq(stands._mood, clip[1])
