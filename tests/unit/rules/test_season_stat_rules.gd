extends GutTest

# SeasonStatRules and SeasonStats: that every game's box score adds up to its
# result, that each is counted once, and that a season's totals survive a save.

const Stat := SeasonStatLine.Stat
const Kind := SeasonStatLine.Kind
const _CLUBS: Array[int] = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11]
const _PLAYER_CLUB: int = 4


func _season(length: int = 11) -> SeasonState:
	var state := SeasonState.new()
	state.rng_seed = 9
	state.length = length
	state.cup.player_club = _PLAYER_CLUB
	state.clubs = SeasonRules.draw(9, _PLAYER_CLUB, _CLUBS)
	state.clear_results()
	return state


# Plays the club's next games without a box score of them.
func _play(state: SeasonState, games: int, win: bool) -> void:
	for _i: int in games:
		var at_home: bool = SeasonRules.home_club(state, SeasonRules.player_game(state)) \
				== _PLAYER_CLUB
		assert_true(SeasonRules.record(state, 9 if at_home == win else 1,
				1 if at_home == win else 9, false))


func _sum(box: Array[SeasonStatLine], kind: Kind, club: int, stat: Stat) -> int:
	var total: int = 0
	for line: SeasonStatLine in box:
		if line.kind == kind and line.club == club:
			total += line.count(stat)
	return total


func test_a_simulated_box_adds_up_to_its_score() -> void:
	var state: SeasonState = _season()
	state.cup.rule_set = GameRules.RuleSet.NHL
	for team_size: int in GameRules.TEAM_SIZE_OPTIONS:
		state.cup.team_size = team_size
		for game: int in 40:
			var goals: Array[int] = [game % 7, (game * 3 + 1) % 5]
			if goals[0] == goals[1]:
				goals[0] += 1
			var box: Array[SeasonStatLine] = SeasonStatRules.simulated_box(state, "test", game,
					[1, 2], goals)
			assert_eq(box.size(), team_size * 2 + 4)
			for side: int in 2:
				var club: int = side + 1
				var won: int = 1 if goals[side] > goals[1 - side] else 0
				var shots: int = _sum(box, Kind.SKATER, club, Stat.SHOTS)
				assert_eq(_sum(box, Kind.SKATER, club, Stat.GOALS), goals[side])
				assert_eq(_sum(box, Kind.CLUB, club, Stat.GOALS), goals[side])
				assert_eq(_sum(box, Kind.GOALIE, 3 - club, Stat.GOALS_AGAINST), goals[side])
				assert_eq(_sum(box, Kind.CLUB, club, Stat.SHOTS), shots)
				assert_eq(_sum(box, Kind.GOALIE, 3 - club, Stat.SHOTS_AGAINST), shots)
				assert_eq(_sum(box, Kind.SKATER, club, Stat.GAME_WINNERS), won)
				assert_eq(_sum(box, Kind.GOALIE, club, Stat.WINS), won)
				assert_lte(_sum(box, Kind.SKATER, club, Stat.ASSISTS), goals[side] * 2)
				assert_eq(_sum(box, Kind.SKATER, club, Stat.PP_GOALS),
						_sum(box, Kind.CLUB, club, Stat.PP_GOALS))
				assert_lte(_sum(box, Kind.CLUB, club, Stat.PP_GOALS),
						_sum(box, Kind.CLUB, club, Stat.PP_CHANCES))
			for line: SeasonStatLine in box:
				if line.kind == Kind.SKATER:
					assert_gte(line.count(Stat.SHOTS), line.count(Stat.GOALS))


func test_nobody_assists_his_own_goal() -> void:
	var state: SeasonState = _season()
	for game: int in 60:
		for line: SeasonStatLine in SeasonStatRules.simulated_box(state, "test", game, [1, 2],
				[1, 0]):
			assert_lte(line.points(), 1)


func test_a_box_depends_on_its_game_alone() -> void:
	var one: Array = SeasonStatRules.simulated_box(_season(), "test", 7, [1, 2], [3, 1]) \
			.map(func(line: SeasonStatLine) -> Array: return line.to_array())
	var again: Array = SeasonStatRules.simulated_box(_season(), "test", 7, [1, 2], [3, 1]) \
			.map(func(line: SeasonStatLine) -> Array: return line.to_array())
	assert_eq(one, again)


func test_penalties_are_only_where_fouls_are_called() -> void:
	var state: SeasonState = _season()
	state.cup.rule_set = GameRules.RuleSet.ARCADE
	for game: int in 20:
		var box: Array[SeasonStatLine] = SeasonStatRules.simulated_box(state, "test", game, [1, 2],
				[3, 1])
		assert_eq(_sum(box, Kind.CLUB, 1, Stat.PIM_SECONDS), 0)
		assert_eq(_sum(box, Kind.CLUB, 1, Stat.PP_CHANCES), 0)


func test_the_clubs_totals_agree_with_the_table() -> void:
	var state: SeasonState = _season()
	_play(state, 5, true)
	SeasonStatRules.catch_up(state)
	var ours: Array[int] = [_PLAYER_CLUB]
	for round_index: int in 5:
		var game: int = SeasonRules.game_of(state, _PLAYER_CLUB, round_index)
		ours.append(SeasonRules.home_club(state, game))
		ours.append(SeasonRules.away_club(state, game))
	for record: SeasonRecord in SeasonRules.standings(state):
		if ours.has(record.club):
			continue  # the player's own games are not made up
		assert_eq(_sum(state.stats.lines, Kind.CLUB, record.club, Stat.GOALS), record.goals_for)
		assert_eq(_sum(state.stats.lines, Kind.GOALIE, record.club, Stat.WINS), record.wins)
		assert_eq(_sum(state.stats.lines, Kind.CLUB, record.club, Stat.GAMES), 5)
	assert_eq(_sum(state.stats.lines, Kind.CLUB, _PLAYER_CLUB, Stat.GAMES), 0)


func test_every_game_is_counted_once() -> void:
	var state: SeasonState = _season()
	_play(state, 3, true)
	SeasonStatRules.catch_up(state)
	var before: Dictionary = state.stats.to_dict()
	SeasonStatRules.catch_up(state)
	assert_eq(state.stats.to_dict(), before)


func test_missing_the_playoffs_still_fills_in_their_statistics() -> void:
	var state: SeasonState = _season()
	_play(state, 11, false)
	SeasonStatRules.catch_up(state)
	var games: int = 0
	for line: SeasonStatLine in state.playoff_stats.of_kind(Kind.CLUB):
		games += line.count(Stat.GAMES)
	assert_eq(games, TournamentState.GAME_COUNT * 2)


func test_totals_survive_a_save() -> void:
	var state: SeasonState = _season()
	_play(state, 11, false)
	SeasonStatRules.catch_up(state)
	var read: SeasonState = SeasonState.from_variant(
			str_to_var(var_to_str(state.to_dict())))
	assert_eq(read.to_dict(), state.to_dict())
	assert_true(read.stats.is_counted(0))


func test_a_save_without_statistics_still_loads() -> void:
	var state: SeasonState = _season()
	_play(state, 4, true)
	var old: Dictionary = state.to_dict()
	old.erase("stats")
	old.erase("playoff_stats")
	var read: SeasonState = SeasonState.from_variant(old)
	assert_true(SeasonRules.is_valid(read))
	SeasonStatRules.catch_up(read)
	assert_eq(read.stats.of_kind(Kind.GOALIE).size(), 11, "every club's but the player's")


func test_rows_that_make_no_sense_are_dropped() -> void:
	var state: SeasonState = _season()
	var good := SeasonStatLine.new(Kind.SKATER, 1)
	var elsewhere := SeasonStatLine.new(Kind.SKATER, 99)
	var raw: Dictionary = state.stats.to_dict()
	raw["lines"] = [good.to_array(), elsewhere.to_array(), [], "x", [9, 1, 0, "", 1, 1,
			PackedInt32Array()]]
	assert_eq(SeasonStats.from_variant(raw, state.game_count(), state.clubs).lines.size(), 1)
	assert_eq(SeasonStats.from_variant("x", 5, state.clubs).lines.size(), 0)


func test_a_person_keeps_their_row_through_a_new_name() -> void:
	var stats := SeasonStats.new(2)
	for game: int in 2:
		var line := SeasonStatLine.new(Kind.SKATER, 1)
		line.person = SeasonStatLine.HOST
		line.player_name = ["Old", "New"][game]
		line.add(Stat.GOALS, 2)
		var bot := SeasonStatLine.new(Kind.SKATER, 1)
		bot.player_name = ["Old", "New"][game]
		stats.count_game(game, [line, bot])
	assert_eq(stats.lines.size(), 3, "two bots are two bots")
	assert_eq(stats.lines[0].player_name, "New")
	assert_eq(stats.lines[0].count(Stat.GOALS), 4)


func test_ranking_breaks_ties_by_fewer_games() -> void:
	var lines: Array[SeasonStatLine] = []
	for games: int in [3, 2]:
		var line := SeasonStatLine.new(Kind.SKATER, 1)
		line.add(Stat.GAMES, games)
		line.add(Stat.GOALS, 5)
		lines.append(line)
	var order: Array[SeasonStatLine] = SeasonStatRules.ranked(lines,
			func(line: SeasonStatLine) -> float: return line.count(Stat.GOALS))
	assert_eq(order[0].count(Stat.GAMES), 2)
