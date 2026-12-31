extends GutTest

# StandardGame: a party's game against bots.


func test_it_is_played_by_nhl_rules_at_one_difficulty() -> void:
	var hard: int = BotSkillProfile.Difficulty.HARD
	var c: MatchConfig = StandardGame.config(5, hard, 2, 3, "abc")
	assert_eq(c.rule_set, GameRules.RuleSet.NHL)
	assert_eq(c.team_size, 5)
	assert_eq(c.bot_difficulty, hard)
	assert_eq(c.goalie_difficulty, hard)
	assert_eq(c.num_periods, GameRules.NUM_PERIODS)
	assert_eq(c.to_game_start().game_id, "abc")
	assert_eq(c.to_game_start().home_color_slot, 2)


func test_the_party_shares_a_side_and_bots_take_the_rest() -> void:
	for team_size: int in GameRules.TEAM_SIZE_OPTIONS:
		for players: int in range(1, team_size + 1):
			var peers: Array[int] = []
			for i: int in players:
				peers.append(i + 1)
			var seats: Dictionary[int, Vector2i] = PartySeats.seat(peers, {}, team_size,
					StandardGame.PARTY_SIDES)
			var taken: Array[Vector2i] = []
			for spot: Vector2i in seats.values():
				assert_eq(spot.x, 0, "everyone on the home side")
				taken.append(spot)
			var bots: Array[int] = StandardGame.bot_seats(taken, team_size)
			assert_eq(bots.size() + players, team_size * 2, "every seat is filled")
			for spot: Vector2i in taken:
				assert_does_not_have(bots, LobbySlotKey.encode(spot.x, spot.y))


func test_everyone_plays_his_own_position_when_they_differ() -> void:
	var seats: Dictionary[int, Vector2i] = PartySeats.seat([1, 2, 3], {1: 4, 2: 0, 3: 1}, 5,
			StandardGame.PARTY_SIDES)
	assert_eq(seats[1], Vector2i(0, 4))
	assert_eq(seats[2], Vector2i(0, 0))
	assert_eq(seats[3], Vector2i(0, 1))


func test_a_party_too_big_for_one_side_does_not_fit() -> void:
	assert_true(StandardGame.fits(3, 3))
	assert_false(StandardGame.fits(4, 3))
	assert_true(StandardGame.fits(5, 5))
	assert_false(StandardGame.fits(6, 5))
