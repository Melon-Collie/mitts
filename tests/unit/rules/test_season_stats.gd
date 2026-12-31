extends GutTest

# A season's league stats: a simulated game's box adds up to its score, every
# club's games are all counted, and the leaders are ranked the way each column
# reads.

const _CLUBS: Array[int] = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11]
const _PLAYER_CLUB: int = 4


func _season(length: int = 11, team_size: int = 5) -> SeasonState:
	var state := SeasonState.new()
	state.rng_seed = 9
	state.length = length
	state.cup.player_club = _PLAYER_CLUB
	state.cup.team_size = team_size
	state.clubs = SeasonRules.draw(9, _PLAYER_CLUB, _CLUBS)
	state.clear_results()
	return state


# The player's game: they score all their club's goals, over the other side's bots.
func _own_lines(goals_for: int, goals_against: int, opponent: int) -> Array[SeasonStatLine]:
	var me: SeasonStatLine = SeasonStatLine.for_skater(SeasonStatLine.OWNER_KEY, _PLAYER_CLUB,
			"Me", 9, 0)
	me.is_human = true
	me.goals = goals_for
	me.shots = goals_for + 2
	return [me, SeasonStatLine.for_goalie(_PLAYER_CLUB, "Ours", 1, goals_for + 2, 5, goals_for,
			goals_against, false), SeasonStatLine.for_goalie(opponent, "Theirs", 30, 5,
			goals_for + 2, goals_against, goals_for, false)]


func _play(state: SeasonState, win: bool) -> void:
	var game: int = SeasonRules.player_game(state)
	var at_home: bool = SeasonRules.home_club(state, game) == _PLAYER_CLUB
	var opponent: int = SeasonRules.away_club(state, game) if at_home \
			else SeasonRules.home_club(state, game)
	var mine: int = 3 if win else 0
	assert_true(SeasonRules.record(state, mine if at_home else 3 - mine,
			3 - mine if at_home else mine, false, _own_lines(mine, 3 - mine, opponent)))


func test_a_simulated_box_adds_up_to_its_score() -> void:
	for team_size: int in [3, 5]:
		var settings: TournamentState = _season(11, team_size).cup
		for game: int in 40:
			var score := Vector2i(game % 7, (game + 3) % 5)
			var box: Array[SeasonStatLine] = SimulatedBox.lines(game, 9, settings, 0, 1, score,
					false)
			assert_eq(box.size(), team_size * 2 + 2)
			for club: int in 2:
				var own: Array = box.filter(func(l: SeasonStatLine) -> bool: return l.club == club)
				var goals: int = 0
				var assists: int = 0
				var shots: int = 0
				for line: SeasonStatLine in own:
					goals += line.goals
					assists += line.assists
					shots += line.shots
					assert_gte(line.shots, line.goals)
				assert_eq(goals, score[club])
				assert_lte(assists, goals * 2)
				var keeper: SeasonStatLine = own.back()
				var other_keeper: SeasonStatLine = box[-1] if club == 0 else box[-2]
				assert_true(keeper.is_goalie())
				assert_eq(keeper.goals_against, score[1 - club])
				assert_eq(other_keeper.club, 1 - club)
				assert_eq(other_keeper.shots_against, shots)


func test_a_box_repeats_for_its_seed() -> void:
	var settings: TournamentState = _season().cup
	var once: Array[SeasonStatLine] = SimulatedBox.lines(3, 9, settings, 0, 1, Vector2i(4, 2), true)
	var again: Array[SeasonStatLine] = SimulatedBox.lines(3, 9, settings, 0, 1, Vector2i(4, 2), true)
	for i: int in once.size():
		assert_eq(once[i].to_array(), again[i].to_array())


func test_the_teams_numbers_agree_with_the_table() -> void:
	var state: SeasonState = _season(22)
	for i: int in 22:
		_play(state, i % 3 != 0)
	var teams: Array[SeasonStatLine] = SeasonStatRules.team_lines(state.stats)
	assert_eq(teams.size(), _CLUBS.size())
	var table: Array[SeasonRecord] = SeasonRules.standings(state)
	for team: SeasonStatLine in teams:
		var record: SeasonRecord = table[SeasonRules.place_in(table, team.club)]
		assert_eq(team.games, record.games())
		assert_eq(team.wins, record.wins)
		assert_eq(team.losses, record.losses)
		assert_eq(team.overtime_losses, record.overtime_losses)
		assert_eq(team.goals, record.goals_for)
		assert_eq(team.goals_against, record.goals_against)


func test_a_players_games_add_up_under_his_latest_name() -> void:
	var state: SeasonState = _season()
	_play(state, true)
	_play(state, true)
	var after_renaming: Array[SeasonStatLine] = _own_lines(1, 0, 0)
	after_renaming[0].player_name = "Someone Else"
	state.stats.add_game(after_renaming)
	var me: SeasonStatLine = state.stats.line_of(SeasonStatLine.OWNER_KEY)
	assert_eq(me.games, 3)
	assert_eq(me.goals, 7)
	assert_true(me.is_human)
	assert_eq(me.player_name, "Someone Else")


func test_the_playoffs_have_a_book_of_their_own() -> void:
	var state: SeasonState = _season()
	for _i: int in state.length:
		_play(state, true)
	assert_true(state.playoff_stats.is_empty())
	var regular: Array = state.stats.to_array()
	var played: int = 0
	while not SeasonRules.is_over(state):
		var opponent: int = TournamentRules.away_club(state.cup,
				TournamentRules.player_game(state.cup))
		assert_true(SeasonRules.record_playoff(state, 2, 1, false, _own_lines(2, 1, opponent)))
		played += 1
	assert_eq(played, TournamentRules.ROUND_COUNT)
	assert_eq(state.stats.to_array(), regular)
	assert_eq(state.playoff_stats.line_of(SeasonStatLine.OWNER_KEY).games, played)
	var games: int = 0
	for team: SeasonStatLine in SeasonStatRules.team_lines(state.playoff_stats):
		games += team.games
	assert_eq(games, TournamentState.GAME_COUNT * 2, "each game once, for both its clubs")


func test_playoffs_played_without_the_player_are_counted_too() -> void:
	var state: SeasonState = _season()
	for _i: int in state.length:
		_play(state, false)
	assert_eq(SeasonRules.status(state), SeasonRules.Status.MISSED)
	var games: int = 0
	for team: SeasonStatLine in SeasonStatRules.team_lines(state.playoff_stats):
		games += team.games
	assert_eq(games, TournamentState.GAME_COUNT * 2)


func test_a_season_stored_without_stats_gets_the_simulated_games_back() -> void:
	var state: SeasonState = _season()
	for _i: int in 5:
		_play(state, true)
	var others: Array = _without_players_games(state)
	SeasonRules.rebuild_stats(state)
	assert_null(state.stats.line_of(SeasonStatLine.OWNER_KEY))
	assert_eq(_without_players_games(state), others)


# Every skater's line but the player's: their opponents field no bots in _play.
func _without_players_games(state: SeasonState) -> Array:
	var kept: Array = []
	for line: SeasonStatLine in SeasonStatRules.ranked(state.stats.skaters(),
			SeasonStatRules.Column.GAMES):
		if not line.is_human:
			kept.append(line.to_array())
	return kept


func test_the_leader_is_first_whichever_way_a_column_reads() -> void:
	var state: SeasonState = _season(22)
	for i: int in 22:
		_play(state, i % 2 == 0)
	var skaters: Array[SeasonStatLine] = SeasonStatRules.ranked(state.stats.skaters(),
			SeasonStatRules.Column.POINTS)
	for i: int in range(1, skaters.size()):
		assert_gte(skaters[i - 1].points(), skaters[i].points())
	var goalies: Array[SeasonStatLine] = SeasonStatRules.ranked(state.stats.goalies(),
			SeasonStatRules.Column.GOALS_AGAINST_AVERAGE)
	assert_eq(goalies.size(), _CLUBS.size())
	for i: int in range(1, goalies.size()):
		assert_lte(goalies[i - 1].goals_against, goalies[i].goals_against, "level on games")


func test_a_rate_of_nothing_comes_last() -> void:
	var shooter: SeasonStatLine = SeasonStatLine.for_skater("a", 0, "A", 1, 0)
	shooter.shots = 4
	var idle: SeasonStatLine = SeasonStatLine.for_skater("b", 0, "B", 2, 1)
	var order: Array[SeasonStatLine] = SeasonStatRules.ranked([idle, shooter] as Array[SeasonStatLine],
			SeasonStatRules.Column.SHOOTING)
	assert_eq(order[0], shooter)
	assert_eq(SeasonStatRules.value(idle, SeasonStatRules.Column.SHOOTING), SeasonStatRules.NO_VALUE)


func test_what_is_not_a_book_is_refused() -> void:
	for wrong: Variant in [7, [7], [["a"]], [["a", 0, "A", 1, "C", false, PackedInt32Array([1])]]]:
		assert_null(SeasonStatBook.from_variant(wrong))
	var state: Dictionary = _season().to_dict()
	state["stats"] = [7]
	assert_null(SeasonState.from_variant(state))
