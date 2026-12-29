class_name SeasonRules
## A season's rules over a SeasonState: a round-robin schedule, its table, and
## the top eight into a TournamentState's bracket, seeded by where they finished.
##
## Every club plays once a round, so a club's nth game is round n - 1. Games are
## numbered through the season, a round at a time.

enum Status { REGULAR, PLAYOFFS, MISSED, ELIMINATED, CHAMPION }

# Games a club can be asked to play: half the league, everyone once, everyone
# home and away, and that twice over (of twelve clubs).
const LENGTHS: Array[int] = [6, 11, 22, 44]
const DEFAULT_LENGTH: int = 11
const NO_GAME: int = -1


# The league in schedule order: every club, shuffled. A round pairs everybody,
# so an odd club out (a player's own team file can make one) sits the season
# out. Empty without the player's club or a playoff field's worth of clubs.
static func draw(rng_seed: int, player_club: int, all_clubs: Array[int]) -> Array[int]:
	var league: Array[int] = []
	if not all_clubs.has(player_club):
		return league
	var rng := RandomNumberGenerator.new()
	rng.seed = rng_seed
	league = all_clubs.duplicate()
	league.erase(player_club)
	TournamentRules.shuffle(league, rng)
	if league.size() % 2 == 0:
		league.pop_back()
	league.append(player_club)
	TournamentRules.shuffle(league, rng)
	if league.size() < TournamentState.CLUB_COUNT:
		league.clear()
	return league


static func round_of(state: SeasonState, game: int) -> int:
	return floori(game / float(state.games_a_round()))


static func home_club(state: SeasonState, game: int) -> int:
	return _club_at(state, game, true)


static func away_club(state: SeasonState, game: int) -> int:
	return _club_at(state, game, false)


# The game `club` plays in `round_index`, or NO_GAME outside the season.
static func game_of(state: SeasonState, club: int, round_index: int) -> int:
	if round_index < 0 or round_index >= state.length:
		return NO_GAME
	var first: int = round_index * state.games_a_round()
	for game: int in range(first, first + state.games_a_round()):
		if home_club(state, game) == club or away_club(state, game) == club:
			return game
	return NO_GAME


# Rounds are recorded whole, so the first game of each says whether it is played.
static func rounds_played(state: SeasonState) -> int:
	var played: int = 0
	while played < state.length and state.is_played(played * state.games_a_round()):
		played += 1
	return played


# The player's next regular-season game, or NO_GAME once they are all played.
static func player_game(state: SeasonState) -> int:
	return game_of(state, state.cup.player_club, rounds_played(state))


static func last_player_game(state: SeasonState) -> int:
	return game_of(state, state.cup.player_club, rounds_played(state) - 1)


static func status(state: SeasonState) -> Status:
	if rounds_played(state) < state.length:
		return Status.REGULAR
	if TournamentRules.seed_of(state.cup, state.cup.player_club) == -1:
		return Status.MISSED
	match TournamentRules.status(state.cup):
		TournamentRules.Status.CHAMPION:
			return Status.CHAMPION
		TournamentRules.Status.ELIMINATED:
			return Status.ELIMINATED
	return Status.PLAYOFFS


static func is_over(state: SeasonState) -> bool:
	return status(state) not in [Status.REGULAR, Status.PLAYOFFS]


# Records the player's next regular-season game and plays out the rest of its
# round. The last round's results fill the playoff field, and a player who
# missed it has the playoffs played out too. Refused, changing nothing, when the
# regular season is over or the score is level or negative: overtime runs until
# somebody scores. `lines` is what everybody in the player's game did.
static func record(state: SeasonState, home_score: int, away_score: int, overtime: bool,
		lines: Array[SeasonStatLine] = []) -> bool:
	var game: int = player_game(state)
	if game == NO_GAME or home_score < 0 or away_score < 0 or home_score == away_score:
		return false
	state.set_result(game, home_score, away_score, overtime)
	state.stats.add_game(lines)
	var first: int = round_of(state, game) * state.games_a_round()
	for other: int in range(first, first + state.games_a_round()):
		if other != game:
			_simulate_game(state, other)
			state.stats.add_game(_simulated_lines(state, other))
	if rounds_played(state) == state.length:
		_fill_playoffs(state)
	return true


# Records the player's next playoff game and plays out what it decides: the rest
# of its round, and the rest of the bracket once their club is out. Refused as
# TournamentRules.record refuses.
static func record_playoff(state: SeasonState, home_score: int, away_score: int, overtime: bool,
		lines: Array[SeasonStatLine] = []) -> bool:
	var played: Array[bool] = _cup_games_played(state)
	var game: int = TournamentRules.player_game(state.cup)
	if not TournamentRules.record_and_play_on(state.cup, home_score, away_score, overtime):
		return false
	state.playoff_stats.add_game(lines)
	played[game] = true
	_add_cup_lines(state, played)
	return true


# Fills the books of a season stored before it kept any: every game but the
# player's own is simulated, and its numbers with it. Nobody kept what was done in
# those.
static func rebuild_stats(state: SeasonState) -> void:
	state.stats = SeasonStatBook.new()
	state.playoff_stats = SeasonStatBook.new()
	for game: int in rounds_played(state) * state.games_a_round():
		if state.cup.player_club not in [home_club(state, game), away_club(state, game)]:
			state.stats.add_game(_simulated_lines(state, game))
	var players_own: Array[bool] = []
	for game: int in TournamentState.GAME_COUNT:
		players_own.append(state.cup.player_club in [TournamentRules.home_club(state.cup, game),
				TournamentRules.away_club(state.cup, game)])
	_add_cup_lines(state, players_own)


# The table, best first: points, then wins, goal difference, goals scored, and
# last the order the league was drawn in, so it never depends on the sort.
static func standings(state: SeasonState) -> Array[SeasonRecord]:
	var table: Array[SeasonRecord] = []
	var by_club: Dictionary[int, SeasonRecord] = {}
	for club: int in state.clubs:
		var record_of_club := SeasonRecord.new()
		record_of_club.club = club
		by_club[club] = record_of_club
		table.append(record_of_club)
	for game: int in range(rounds_played(state) * state.games_a_round()):
		var home: int = state.home_score(game)
		var away: int = state.away_score(game)
		var overtime: bool = state.went_to_overtime(game)
		by_club[home_club(state, game)].add_game(home, away, overtime)
		by_club[away_club(state, game)].add_game(away, home, overtime)
	table.sort_custom(func(a: SeasonRecord, b: SeasonRecord) -> bool:
		if a.points() != b.points():
			return a.points() > b.points()
		if a.wins != b.wins:
			return a.wins > b.wins
		if a.goal_difference() != b.goal_difference():
			return a.goal_difference() > b.goal_difference()
		if a.goals_for != b.goals_for:
			return a.goals_for > b.goals_for
		return state.clubs.find(a.club) < state.clubs.find(b.club))
	return table


# A club's place in `table`, 0 for first.
static func place_in(table: Array[SeasonRecord], club: int) -> int:
	for place: int in table.size():
		if table[place].club == club:
			return place
	return -1


# Whether the season `state` describes is a possible one: whole rounds of legal
# results over a league holding the player's club, and a playoff bracket drawn
# exactly when the regular season is over.
static func is_valid(state: SeasonState) -> bool:
	if state == null or not LENGTHS.has(state.length):
		return false
	if state.clubs.size() < TournamentState.CLUB_COUNT or state.clubs.size() % 2 != 0:
		return false
	for i: int in state.clubs.size():
		if state.clubs.find(state.clubs[i]) != i:
			return false
	if not state.clubs.has(state.cup.player_club):
		return false
	var played: int = rounds_played(state) * state.games_a_round()
	for game: int in state.game_count():
		if state.is_played(game) != (game < played):
			return false
		if state.is_played(game) and state.home_score(game) == state.away_score(game):
			return false
	if rounds_played(state) < state.length:
		return state.cup.clubs_by_seed.is_empty()
	return TournamentRules.is_bracket(state.cup) \
			and state.cup.clubs_by_seed == _playoff_field(state)


static func _playoff_field(state: SeasonState) -> Array[int]:
	var field: Array[int] = []
	for line: SeasonRecord in standings(state).slice(0, TournamentState.CLUB_COUNT):
		field.append(line.club)
	return field


static func _fill_playoffs(state: SeasonState) -> void:
	state.cup.rng_seed = state.rng_seed
	state.cup.clubs_by_seed = _playoff_field(state)
	if status(state) == Status.MISSED:
		var played: Array[bool] = _cup_games_played(state)
		TournamentRules.simulate_to_end(state.cup)
		_add_cup_lines(state, played)


# The circle method: one club stands still and the rest turn round it, a place a
# round, the pairs closing in on the one who meets it. Which of a pair is home
# goes by turns along the circle, so a club's games go home, away, home. The
# whole table repeats with home and away swapped.
static func _club_at(state: SeasonState, game: int, home: bool) -> int:
	if game < 0 or game >= state.game_count():
		return TournamentRules.NO_CLUB
	var circle: int = state.clubs.size() - 1
	var round_index: int = round_of(state, game)
	var turn: int = round_index % circle
	var pair: int = game % state.games_a_round()
	var first: int = (turn + pair) % circle
	var second: int = circle if pair == 0 else posmod(turn - pair, circle)
	var first_is_home: bool = (turn % 2 == 0) if pair == 0 else (pair % 2 == 1)
	if floori(round_index / float(circle)) % 2 == 1:
		first_is_home = not first_is_home
	return state.clubs[first if first_is_home == home else second]


# An even game: the clubs' bots all play at one difficulty. Seeded from the
# season's seed and the game's number alone.
static func _simulate_game(state: SeasonState, game: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([state.rng_seed, "season", game])
	var home_wins: bool = rng.randf() < 0.5
	var score: Vector3i = TournamentRules.simulated_score(rng, state.cup)
	state.set_result(game, score.x if home_wins else score.y, score.y if home_wins else score.x,
			score.z == 1)


static func _simulated_lines(state: SeasonState, game: int) -> Array[SeasonStatLine]:
	return SimulatedBox.lines(hash([state.rng_seed, "season box", game]), state.rng_seed, state.cup,
			home_club(state, game), away_club(state, game),
			Vector2i(state.home_score(game), state.away_score(game)), state.went_to_overtime(game))


static func _cup_games_played(state: SeasonState) -> Array[bool]:
	var played: Array[bool] = []
	for game: int in TournamentState.GAME_COUNT:
		played.append(state.cup.is_played(game))
	return played


# The numbers of every playoff game played and not `counted` already.
static func _add_cup_lines(state: SeasonState, counted: Array[bool]) -> void:
	for game: int in TournamentState.GAME_COUNT:
		if counted[game] or not state.cup.is_played(game):
			continue
		state.playoff_stats.add_game(SimulatedBox.lines(hash([state.rng_seed, "cup box", game]),
				state.rng_seed, state.cup, TournamentRules.home_club(state.cup, game),
				TournamentRules.away_club(state.cup, game),
				Vector2i(state.cup.home_score(game), state.cup.away_score(game)),
				state.cup.went_to_overtime(game)))
