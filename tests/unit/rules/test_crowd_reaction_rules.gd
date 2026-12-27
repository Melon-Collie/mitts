extends GutTest

const Reaction := CrowdReactionRules.Reaction
const HOME: int = CrowdReactionRules.HOME_TEAM
const AWAY: int = 1
const HARD: float = GameRules.DEFAULT_SLAPPER_POWER_MAX_M_S


func test_the_building_cheers_its_own_goals_and_groans_at_the_others() -> void:
	assert_eq(CrowdReactionRules.goal(HOME), Reaction.CHEER)
	assert_eq(CrowdReactionRules.goal(AWAY), Reaction.GROAN)


func test_the_fans_take_sides_as_the_building_does() -> void:
	assert_eq(CrowdReactionRules.sides(HOME), Vector2(1.0, -1.0))
	assert_eq(CrowdReactionRules.sides(AWAY), Vector2(-1.0, 1.0))
	assert_eq(CrowdReactionRules.final_sides(2), CrowdReactionRules.sides(HOME))
	assert_eq(CrowdReactionRules.final_sides(-1), CrowdReactionRules.sides(AWAY))
	assert_eq(CrowdReactionRules.final_sides(0), Vector2.ONE)


func test_the_horn_sounds_for_home_goals_only() -> void:
	assert_true(CrowdReactionRules.sounds_horn(HOME))
	assert_false(CrowdReactionRules.sounds_horn(AWAY))


func test_a_save_is_applauded_at_the_home_end_and_rued_at_the_other() -> void:
	assert_eq(CrowdReactionRules.save(AWAY, HARD), Reaction.APPLAUSE, "the home goalie's save")
	assert_eq(CrowdReactionRules.save(HOME, HARD), Reaction.OOH, "the home team's shot stopped")


func test_a_touch_is_not_a_save() -> void:
	var slow: float = CrowdReactionRules.SAVE_MIN_SPEED_M_S - 0.1
	assert_eq(CrowdReactionRules.save(HOME, slow), Reaction.NONE)
	assert_eq(CrowdReactionRules.save(AWAY, slow), Reaction.NONE)
	assert_eq(CrowdReactionRules.post(slow), Reaction.NONE)


func test_save_intensity_runs_from_a_touch_to_the_hardest_shot() -> void:
	assert_eq(CrowdReactionRules.save_intensity(CrowdReactionRules.SAVE_MIN_SPEED_M_S - 1.0), 0.0)
	assert_almost_eq(CrowdReactionRules.save_intensity(HARD), 1.0, 1e-5)
	assert_eq(CrowdReactionRules.save_intensity(HARD * 2.0), 1.0)
	var last: float = -1.0
	for speed: float in [8.0, 12.0, 18.0, 25.0, 33.0]:
		var now: float = CrowdReactionRules.save_intensity(speed)
		assert_gt(now, last, "%.0f m/s" % speed)
		last = now


func test_iron_draws_a_gasp() -> void:
	assert_eq(CrowdReactionRules.post(HARD), Reaction.OOH)


func test_only_a_big_hit_brings_the_crowd_up() -> void:
	var big: float = CrowdReactionRules.BIG_HIT_INTENSITY
	assert_eq(CrowdReactionRules.hit(HOME, big - 0.01), Reaction.NONE)
	assert_eq(CrowdReactionRules.hit(HOME, big), Reaction.ROAR)
	assert_eq(CrowdReactionRules.hit(AWAY, 1.0), Reaction.OOH, "a home player on the wrong end of it")


func test_the_home_kill_clearing_is_applauded_and_the_visitors_is_not() -> void:
	assert_eq(CrowdReactionRules.pk_clear(HOME), Reaction.APPLAUSE)
	assert_eq(CrowdReactionRules.pk_clear(AWAY), Reaction.NONE)


func test_a_penalty_is_booed_against_the_home_side_and_welcomed_against_the_other() -> void:
	assert_eq(CrowdReactionRules.penalty(HOME), Reaction.BOO)
	assert_eq(CrowdReactionRules.penalty(AWAY), Reaction.APPLAUSE)


func test_only_a_home_win_is_cheered_at_the_final_horn() -> void:
	assert_eq(CrowdReactionRules.horn(true, 1), Reaction.CHEER)
	assert_eq(CrowdReactionRules.horn(true, 0), Reaction.APPLAUSE)
	assert_eq(CrowdReactionRules.horn(true, -2), Reaction.APPLAUSE)
	assert_eq(CrowdReactionRules.horn(false, 3), Reaction.APPLAUSE, "a period's end")


func test_every_reaction_has_a_level_and_a_goal_cheer_is_the_loudest() -> void:
	var cheer: float = CrowdReactionRules.level_db(Reaction.CHEER, 1.0)
	for reaction: int in Reaction.values():
		if reaction == Reaction.NONE or reaction == Reaction.CHEER:
			continue
		assert_true(CrowdReactionRules._FULL_DB.has(reaction), Reaction.keys()[reaction])
		assert_lt(CrowdReactionRules.level_db(reaction as CrowdReactionRules.Reaction, 1.0), cheer,
				Reaction.keys()[reaction])
	assert_lt(CrowdReactionRules.AWAY_POCKET_DB, CrowdReactionRules.level_db(Reaction.GROAN, 1.0),
			"the travelling fans are heard under the groan")


func test_a_fainter_moment_is_a_quieter_reaction() -> void:
	var full: float = CrowdReactionRules.level_db(Reaction.OOH, 1.0)
	assert_almost_eq(CrowdReactionRules.level_db(Reaction.OOH, 0.0),
			full - CrowdReactionRules.FAINT_DROP_DB, 1e-5)
	assert_gt(CrowdReactionRules.level_db(Reaction.OOH, 0.6), CrowdReactionRules.level_db(Reaction.OOH, 0.3))
	assert_eq(CrowdReactionRules.level_db(Reaction.OOH, 4.0), full)


func test_a_reaction_waits_out_a_scramble() -> void:
	assert_false(CrowdReactionRules.may_repeat(CrowdReactionRules.REPEAT_GAP_S - 0.1))
	assert_true(CrowdReactionRules.may_repeat(CrowdReactionRules.REPEAT_GAP_S))


func test_goals_swing_the_mood_and_it_stays_bounded() -> void:
	var mood: float = CrowdReactionRules.mood_after_goal(0.0, HOME)
	assert_gt(mood, 0.0)
	assert_eq(CrowdReactionRules.mood_after_goal(mood, HOME), 1.0)
	assert_lt(CrowdReactionRules.mood_after_goal(0.0, AWAY), 0.0)
	assert_eq(CrowdReactionRules.mood_after_goal(-0.8, AWAY), -1.0)


func test_only_the_home_sides_work_lifts_the_mood() -> void:
	assert_gt(CrowdReactionRules.mood_after_hit(0.0, HOME, 1.0), 0.0)
	assert_eq(CrowdReactionRules.mood_after_hit(0.0, AWAY, 1.0), 0.0)
	assert_eq(CrowdReactionRules.mood_after_hit(0.0, HOME, 0.1), 0.0, "a bump")
	assert_gt(CrowdReactionRules.mood_after_save(0.0, AWAY, HARD), 0.0, "the home goalie's save")
	assert_eq(CrowdReactionRules.mood_after_save(0.0, HOME, HARD), 0.0)
	assert_lt(CrowdReactionRules.mood_after_penalty(0.0, HOME), 0.0)
	assert_gt(CrowdReactionRules.mood_after_penalty(0.0, AWAY), 0.0)


func test_the_mood_drains_to_level_from_either_side() -> void:
	for start: float in [1.0, -1.0]:
		var mood: float = start
		for i: int in 60:
			mood = CrowdReactionRules.advance_mood(mood, 1.0)
		assert_almost_eq(mood, start * exp(-60.0 / CrowdReactionRules.MOOD_TAU_S), 1e-4)
		assert_lt(absf(mood), 0.1)


func test_the_mood_moves_the_bed_by_its_swing() -> void:
	assert_eq(CrowdReactionRules.mood_db(0.0), 0.0)
	assert_eq(CrowdReactionRules.mood_db(1.0), CrowdReactionRules.MOOD_SWING_DB)
	assert_eq(CrowdReactionRules.mood_db(-1.0), -CrowdReactionRules.MOOD_SWING_DB)


func test_an_away_chance_swells_the_building_less() -> void:
	assert_eq(CrowdReactionRules.chance_weight(HOME), 1.0)
	assert_lt(CrowdReactionRules.chance_weight(AWAY), 1.0)
	assert_gt(CrowdReactionRules.chance_weight(AWAY), 0.0)


func test_applause_is_the_cheers_recordings_played_under_a_cheer() -> void:
	assert_eq(CrowdReactionRules.path(Reaction.APPLAUSE, 0), CrowdReactionRules.path(Reaction.CHEER, 0))
	assert_lt(CrowdReactionRules.level_db(Reaction.APPLAUSE, 1.0), CrowdReactionRules.level_db(Reaction.CHEER, 1.0))
