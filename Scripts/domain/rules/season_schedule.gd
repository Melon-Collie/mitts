class_name SeasonSchedule
## A season's games as lists: the player's own from first to last, and the
## league's latest round.


# Every regular-season game of the player's club, then the playoff games it has
# played or is in line to.
static func player_games(season: SeasonState) -> Array[SeasonGame]:
	var club: int = season.cup.player_club
	var games: Array[SeasonGame] = []
	for round_index: int in season.length:
		games.append(SeasonGame.regular(season, SeasonRules.game_of(season, club, round_index)))
	for game: int in TournamentState.GAME_COUNT:
		var playoff: SeasonGame = SeasonGame.playoff(season.cup, game)
		if playoff.has_club(club):
			playoff.game_id = season.playoff_game_id(game)
			games.append(playoff)
	return games


# Null once the player's season is over.
static func next_game(season: SeasonState) -> SeasonGame:
	for game: SeasonGame in player_games(season):
		if not game.is_played:
			return game
	return null


# The last `most` games the player's club has played, newest first.
static func latest_results(season: SeasonState, most: int) -> Array[SeasonGame]:
	var played: Array[SeasonGame] = player_games(season).filter(
			func(game: SeasonGame) -> bool: return game.is_played)
	played.reverse()
	return played.slice(0, most)


# What the other clubs did in the last round anybody played: the playoffs' once
# they have started. Empty before the first game.
static func around_the_league(season: SeasonState) -> Array[SeasonGame]:
	var round_games: Array[SeasonGame] = []
	for game: int in TournamentState.GAME_COUNT:
		if not season.cup.is_played(game):
			continue
		var playoff: SeasonGame = SeasonGame.playoff(season.cup, game)
		if not round_games.is_empty() and round_games[0].round_index != playoff.round_index:
			round_games.clear()
		round_games.append(playoff)
	if round_games.is_empty():
		var first: int = (SeasonRules.rounds_played(season) - 1) * season.games_a_round()
		for game: int in range(maxi(first, 0), first + season.games_a_round()):
			round_games.append(SeasonGame.regular(season, game))
	return round_games.filter(func(game: SeasonGame) -> bool:
		return not game.has_club(season.cup.player_club))
