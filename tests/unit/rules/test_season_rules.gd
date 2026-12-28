extends GutTest

# SeasonRules: the schedule a season is played to, the table its results make,
# and the eight clubs it sends to the playoffs.

const _CLUBS: Array[int] = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11]
const _PLAYER_CLUB: int = 4


func _season(length: int, rng_seed: int = 9) -> SeasonState:
	var state := SeasonState.new()
	state.rng_seed = rng_seed
	state.length = length
	state.cup.player_club = _PLAYER_CLUB
	state.clubs = SeasonRules.draw(rng_seed, _PLAYER_CLUB, _CLUBS)
	state.clear_results()
	return state


# Records the player's next game as a win or a loss, whichever side it is on.
func _play(state: SeasonState, win: bool) -> void:
	var at_home: bool = SeasonRules.home_club(state, SeasonRules.player_game(state)) == _PLAYER_CLUB
	assert_true(SeasonRules.record(state, 9 if at_home == win else 0, 0 if at_home == win else 9,
			false))


func _play_out(state: SeasonState, win: bool) -> void:
	for _i: int in state.length:
		_play(state, win)


# ── The schedule ─────────────────────────────────────────────────────────────

func test_every_club_plays_once_a_round() -> void:
	for length: int in SeasonRules.LENGTHS:
		var state: SeasonState = _season(length)
		for round_index: int in length:
			var seen: Array[int] = []
			for i: int in state.games_a_round():
				var game: int = round_index * state.games_a_round() + i
				seen.append(SeasonRules.home_club(state, game))
				seen.append(SeasonRules.away_club(state, game))
			seen.sort()
			assert_eq(seen, _CLUBS, "round %d of %d" % [round_index, length])


# How often each pair meets, by "home-away".
func _meetings(state: SeasonState) -> Dictionary[Vector2i, int]:
	var met: Dictionary[Vector2i, int] = {}
	for game: int in state.game_count():
		var pair := Vector2i(SeasonRules.home_club(state, game), SeasonRules.away_club(state, game))
		met[pair] = met.get(pair, 0) + 1
	return met


func test_eleven_games_meet_every_club_once() -> void:
	var met: Dictionary[Vector2i, int] = _meetings(_season(11))
	for a: int in _CLUBS:
		for b: int in range(a + 1, _CLUBS.size()):
			assert_eq(met.get(Vector2i(a, b), 0) + met.get(Vector2i(b, a), 0), 1)


func test_twenty_two_games_meet_every_club_home_and_away() -> void:
	var met: Dictionary[Vector2i, int] = _meetings(_season(22))
	for a: int in _CLUBS:
		for b: int in _CLUBS:
			if a != b:
				assert_eq(met.get(Vector2i(a, b), 0), 1)


func test_home_and_away_games_are_shared_out() -> void:
	for length: int in SeasonRules.LENGTHS:
		var state: SeasonState = _season(length)
		for club: int in _CLUBS:
			var at_home: int = 0
			for round_index: int in length:
				var game: int = SeasonRules.game_of(state, club, round_index)
				at_home += 1 if SeasonRules.home_club(state, game) == club else 0
			assert_lte(absi(at_home * 2 - length), 2, "club %d over %d games" % [club, length])


func test_a_draw_repeats_for_its_seed_only() -> void:
	assert_eq(SeasonRules.draw(5, _PLAYER_CLUB, _CLUBS), SeasonRules.draw(5, _PLAYER_CLUB, _CLUBS))
	assert_ne(SeasonRules.draw(5, _PLAYER_CLUB, _CLUBS), SeasonRules.draw(6, _PLAYER_CLUB, _CLUBS))


func test_an_odd_league_leaves_out_a_club_but_never_the_players() -> void:
	for rng_seed: int in 20:
		var league: Array[int] = SeasonRules.draw(rng_seed, _PLAYER_CLUB, _CLUBS.slice(0, 11))
		assert_eq(league.size(), 10)
		assert_has(league, _PLAYER_CLUB)


func test_no_league_without_the_club_or_a_playoff_field() -> void:
	assert_true(SeasonRules.draw(1, 99, _CLUBS).is_empty())
	assert_true(SeasonRules.draw(1, _PLAYER_CLUB, _CLUBS.slice(0, 7)).is_empty())


# ── Results and the table ────────────────────────────────────────────────────

func test_a_result_plays_out_its_round_and_no_further() -> void:
	var state: SeasonState = _season(11)
	_play(state, true)
	assert_eq(SeasonRules.rounds_played(state), 1)
	assert_true(SeasonRules.is_valid(state))
	for record: SeasonRecord in SeasonRules.standings(state):
		assert_eq(record.games(), 1)


func test_a_level_or_negative_score_is_refused() -> void:
	var state: SeasonState = _season(11)
	assert_false(SeasonRules.record(state, 2, 2, false))
	assert_false(SeasonRules.record(state, -1, 2, false))
	assert_eq(SeasonRules.rounds_played(state), 0)


func test_an_overtime_loss_is_worth_a_point() -> void:
	var state: SeasonState = _season(11)
	var game: int = SeasonRules.player_game(state)
	var at_home: bool = SeasonRules.home_club(state, game) == _PLAYER_CLUB
	assert_true(SeasonRules.record(state, 2 if at_home else 3, 3 if at_home else 2, true))
	var table: Array[SeasonRecord] = SeasonRules.standings(state)
	var mine: SeasonRecord = table[SeasonRules.place_in(table, _PLAYER_CLUB)]
	assert_eq(mine.overtime_losses, 1)
	assert_eq(mine.losses, 0)
	assert_eq(mine.points(), 1)


func test_the_table_runs_from_most_points_to_fewest() -> void:
	var state: SeasonState = _season(22)
	_play_out(state, true)
	var table: Array[SeasonRecord] = SeasonRules.standings(state)
	assert_eq(table[0].club, _PLAYER_CLUB, "it won every game")
	var wins: int = 0
	for i: int in table.size():
		wins += table[i].wins
		assert_eq(table[i].games(), 22)
		if i > 0:
			assert_gte(table[i - 1].points(), table[i].points())
	assert_eq(wins, state.game_count(), "every game has one winner")


# ── The playoffs ─────────────────────────────────────────────────────────────

func test_the_top_eight_go_through_in_order() -> void:
	var state: SeasonState = _season(11)
	_play_out(state, true)
	assert_eq(SeasonRules.status(state), SeasonRules.Status.PLAYOFFS)
	assert_eq(SeasonRules.player_game(state), SeasonRules.NO_GAME)
	assert_eq(TournamentRules.seed_of(state.cup, _PLAYER_CLUB), 0)
	var table: Array[SeasonRecord] = SeasonRules.standings(state)
	for place: int in TournamentState.CLUB_COUNT:
		assert_eq(state.cup.clubs_by_seed[place], table[place].club)
	assert_true(SeasonRules.is_valid(state))


func test_missing_the_playoffs_ends_the_season_with_a_champion() -> void:
	var state: SeasonState = _season(11)
	_play_out(state, false)
	assert_eq(SeasonRules.status(state), SeasonRules.Status.MISSED)
	assert_true(SeasonRules.is_over(state))
	assert_ne(TournamentRules.champion(state.cup), TournamentRules.NO_CLUB)
	assert_true(SeasonRules.is_valid(state))


func test_the_playoffs_decide_how_the_season_ends() -> void:
	var state: SeasonState = _season(6)
	_play_out(state, true)
	for round_index: int in TournamentRules.ROUND_COUNT:
		assert_false(SeasonRules.is_over(state))
		# The first seed is at home all the way.
		TournamentRules.record(state.cup, TournamentRules.player_game(state.cup), 2, 1, false)
		TournamentRules.simulate_round(state.cup, round_index)
	assert_eq(SeasonRules.status(state), SeasonRules.Status.CHAMPION)


# ── What is stored ───────────────────────────────────────────────────────────

func test_a_season_survives_the_round_trip() -> void:
	for games: int in [0, 5, 11]:
		var state: SeasonState = _season(11)
		for i: int in games:
			_play(state, i % 2 == 0)
		var read: SeasonState = SeasonState.from_variant(
				bytes_to_var(var_to_bytes(state.to_dict())))
		assert_not_null(read)
		assert_true(SeasonRules.is_valid(read))
		assert_eq(read.to_dict(), state.to_dict())


func test_what_is_not_a_season_is_refused() -> void:
	assert_null(SeasonState.from_variant({}))
	assert_null(SeasonState.from_variant(TournamentState.new().to_dict()))
	var other_version: Dictionary = _season(11).to_dict()
	other_version["season_version"] = SeasonState.VERSION + 1
	assert_null(SeasonState.from_variant(other_version))
	var short: Dictionary = _season(11).to_dict()
	short["length"] = 22
	assert_null(SeasonState.from_variant(short), "results for another length")


func test_an_impossible_season_is_not_valid() -> void:
	assert_false(SeasonRules.is_valid(null))
	assert_false(SeasonRules.is_valid(_season(7)), "not a length on offer")
	var half_a_round: SeasonState = _season(11)
	half_a_round.set_result(0, 2, 1, false)
	assert_false(SeasonRules.is_valid(half_a_round))
	var early_playoffs: SeasonState = _season(11)
	early_playoffs.cup.clubs_by_seed = _CLUBS.slice(0, 8)
	assert_false(SeasonRules.is_valid(early_playoffs))
	var wrong_field: SeasonState = _season(11)
	_play_out(wrong_field, true)
	wrong_field.cup.clubs_by_seed.reverse()
	assert_false(SeasonRules.is_valid(wrong_field))
