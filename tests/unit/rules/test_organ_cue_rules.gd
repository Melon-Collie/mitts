extends GutTest

const Cue := OrganCueRules.Cue
const LONG: float = 5.0
const SHORT: float = 2.0


func test_every_take_of_every_cue_is_on_disk() -> void:
	for cue: int in Cue.values():
		assert_true(OrganCueRules.TAKES.has(cue), "%s has a take count" % Cue.keys()[cue])
		for take: int in OrganCueRules.TAKES[cue]:
			var path: String = OrganCueRules.path(cue as OrganCueRules.Cue, take)
			var stream := load(path) as AudioStreamOggVorbis
			assert_not_null(stream, path)
			if stream != null:
				assert_false(stream.loop, "%s is a one-shot" % path)


func test_the_final_riff_is_over_as_the_end_of_game_screen_comes_up() -> void:
	for take: int in OrganCueRules.TAKES[Cue.FINAL]:
		var stream := load(OrganCueRules.path(Cue.FINAL, take)) as AudioStream
		assert_lte(stream.get_length(), GameRules.FINAL_CELEBRATION_S + 0.05)


func test_every_team_in_the_league_has_its_own_song() -> void:
	var seen: Dictionary[int, int] = {}
	for slot: int in TeamColorRegistry.get_all_slots():
		var take: int = OrganCueRules.goal_take(slot)
		assert_false(seen.has(take), "%s shares a song with %s" % [
				TeamColorRegistry.get_preset_name(slot),
				TeamColorRegistry.get_preset_name(seen.get(take, slot))])
		seen[take] = slot


func test_a_goal_is_answered_with_its_song_whatever_else_is_true() -> void:
	assert_eq(OrganCueRules.stoppage_cue(true, true, true, true, SHORT), Cue.GOAL)


func test_a_penalty_outranks_the_game_situation() -> void:
	assert_eq(OrganCueRules.stoppage_cue(false, true, true, true, SHORT), Cue.PENALTY)


func test_a_bare_countdown_gets_a_stab() -> void:
	assert_eq(OrganCueRules.stoppage_cue(false, false, true, true, SHORT), Cue.STAB)
	assert_eq(OrganCueRules.stoppage_cue(false, false, false, false, SHORT), Cue.STAB)


func test_a_long_stoppage_reads_the_game() -> void:
	assert_eq(OrganCueRules.stoppage_cue(false, false, true, true, LONG), Cue.RALLY,
			"a late one-goal game outranks the man advantage")
	assert_eq(OrganCueRules.stoppage_cue(false, false, false, true, LONG), Cue.POWER_PLAY)
	assert_eq(OrganCueRules.stoppage_cue(false, false, false, false, LONG), Cue.STOPPAGE)


func test_crunch_time_is_the_end_of_a_close_last_period() -> void:
	assert_true(OrganCueRules.is_crunch_time(3, 3, 45.0, 1))
	assert_true(OrganCueRules.is_crunch_time(3, 3, 45.0, -1))
	assert_true(OrganCueRules.is_crunch_time(3, 3, 45.0, 0))
	assert_false(OrganCueRules.is_crunch_time(3, 3, 45.0, 2), "a two-goal game is decided")
	assert_false(OrganCueRules.is_crunch_time(3, 3, 120.0, 0), "too early")
	assert_false(OrganCueRules.is_crunch_time(2, 3, 10.0, 0), "not the last period")
	assert_true(OrganCueRules.is_crunch_time(1, 1, 30.0, 0), "a one-period game ends in its first")


func test_overtime_is_crunch_time_throughout() -> void:
	assert_true(OrganCueRules.is_crunch_time(4, 3, 240.0, 0))


func test_a_take_never_follows_itself() -> void:
	for count: int in [2, 3, 8]:
		for last: int in count:
			for step: int in 20:
				var take: int = OrganCueRules.next_take(count, last, step / 20.0)
				assert_between(take, 0, count - 1)
				assert_ne(take, last, "%d takes, after %d" % [count, last])


func test_every_take_can_follow_any_other() -> void:
	var reached: Dictionary[int, bool] = {}
	for step: int in 100:
		reached[OrganCueRules.next_take(4, 1, step / 100.0)] = true
	assert_eq(reached.size(), 3)


func test_a_first_draw_can_land_on_any_take() -> void:
	var reached: Dictionary[int, bool] = {}
	for step: int in 100:
		reached[OrganCueRules.next_take(4, -1, step / 100.0)] = true
	assert_eq(reached.size(), 4)


func test_a_cue_with_one_take_plays_it() -> void:
	assert_eq(OrganCueRules.next_take(1, 0, 0.9), 0)
