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
	var mid_rise: float = stands._excitement
	assert_between(mid_rise, 0.05, 0.95, "the control: caught on its way up")
	stands.set_clock_rate(0.0)
	var clock: float = stands._crowd_clock
	await _frames(20)
	assert_eq(stands._excitement, mid_rise, "held, the burst neither rises nor settles")
	assert_eq(stands._crowd_clock, clock, "and the sway's clock stands still")
	stands.set_clock_rate(1.0)
	await _frames(20)
	assert_gt(stands._excitement, mid_rise, "released, it carries on up")
	assert_gt(stands._crowd_clock, clock)


func test_a_reaction_started_under_a_held_clock_waits_for_it() -> void:
	var stands: ArenaCrowdReactions = _stands()
	stands.set_clock_rate(0.0)
	stands.excite(1.0)
	await _frames(20)
	assert_eq(stands._excitement, 0.0)


func test_played_forward_a_burst_is_as_old_as_it_was() -> void:
	var stands: ArenaCrowdReactions = _stands()
	stands.set_clock_rate(0.0)
	stands.excite(ArenaCrowdReactions.GOAL_EXCITEMENT)
	stands.advance(1.0)
	assert_almost_eq(stands._excitement, 1.0, 0.001, "a second in, the bowl is up")
	stands.advance(ArenaCrowdReactions.EXCITE_SPAN_S)
	assert_almost_eq(stands._excitement, 0.0, 0.001, "its whole span on, settled")


func test_playing_forward_ignores_the_playback_speed() -> void:
	var stands: ArenaCrowdReactions = _stands()
	stands.set_clock_rate(4.0)
	stands.excite(1.0)
	stands.advance(0.125)
	assert_almost_eq(stands._excitement, 0.5, 0.01, "half the rise, not four times it")


func test_a_reset_drops_every_reaction() -> void:
	var stands: ArenaCrowdReactions = _stands()
	stands.excite(1.0)
	stands.boards_hit(Vector3(13.0, 1.35, 0.0), 2000.0)
	stands.watch_fight(true)
	stands.advance(1.0)
	assert_gt(stands._excitement, 0.5, "the control")
	assert_gt(stands._look_weight, 0.5, "the control")
	stands.reset()
	await _frames(5)
	assert_eq(stands._excitement, 0.0)
	assert_eq(stands._bang, 0.0)
	assert_eq(stands._look_weight, 0.0)
