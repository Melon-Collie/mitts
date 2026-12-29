class_name SeasonCopy
## The words for a season, shared by the Play popup, the lobby, the standings and
## the game-over screen. Its playoffs are a tournament's bracket, so what is said
## about one of those games is mostly TournamentCopy's.


# A club's results so far, in the order hockey gives them: wins, losses,
# overtime losses.
static func record_text(line: SeasonRecord) -> String:
	return "%d-%d-%d" % [line.wins, line.losses, line.overtime_losses]


# A club with its place in the table, as a lobby and the matchup intro name it.
# Nobody has one before the first game.
static func placed_club(season: SeasonState, club: int) -> String:
	var club_name: String = TournamentCopy.club_name(club).to_upper()
	if SeasonRules.rounds_played(season) == 0:
		return club_name
	return "#%d %s" % [SeasonRules.place_in(SeasonRules.standings(season), club) + 1, club_name]


# "Game 7 of 22", for one of the regular season's games.
static func game_number(season: SeasonState, game: int) -> String:
	return TournamentCopy.t(&"SEASON_GAME_OF") % [SeasonRules.round_of(season, game) + 1,
			season.length]


static func intro_title(season: SeasonState, game: int) -> String:
	return TournamentCopy.t(&"SEASON_INTRO_TITLE") % game_number(season, game).to_upper()


static func playoff_intro_title(cup_game: int) -> String:
	return TournamentCopy.t(&"PLAYOFFS_INTRO_TITLE") \
			% TournamentCopy.round_name(TournamentRules.round_of(cup_game)).to_upper()


# Where the player's season stands: the game they play next, or how it ended.
static func status_line(season: SeasonState) -> String:
	match SeasonRules.status(season):
		SeasonRules.Status.REGULAR:
			var game: int = SeasonRules.player_game(season)
			var home: int = SeasonRules.home_club(season, game)
			var opponent: int = SeasonRules.away_club(season, game) \
					if home == season.cup.player_club else home
			return TournamentCopy.t(&"TOURNAMENT_NEXT_GAME") % [game_number(season, game),
					TournamentCopy.club_name(opponent)]
		SeasonRules.Status.MISSED:
			return TournamentCopy.t(&"SEASON_MISSED") \
					% TournamentCopy.club_name(season.cup.player_club)
	return TournamentCopy.status_line(season.cup)


# What `game`'s result did to the player's season. Empty until that result is in,
# which on a client is when the host's copy arrives.
static func outcome_line(season: SeasonState, game: int) -> String:
	if not season.is_played(game):
		return ""
	var table: Array[SeasonRecord] = SeasonRules.standings(season)
	var place: int = SeasonRules.place_in(table, season.cup.player_club)
	match SeasonRules.status(season):
		SeasonRules.Status.REGULAR:
			return TournamentCopy.t(&"SEASON_STANDING") % [record_text(table[place]), place + 1,
					table.size()]
		SeasonRules.Status.MISSED:
			return TournamentCopy.t(&"SEASON_OUTCOME_MISSED") % (place + 1)
	return TournamentCopy.t(&"SEASON_OUTCOME_THROUGH") % (place + 1)


# What the public game browser is told about a season's lobby, and how it reads
# there: the round of the playoffs by its index, or the regular season's game
# as "7/22".
static func browser_tag(season: SeasonState, game: int) -> String:
	return "%d/%d" % [SeasonRules.round_of(season, game) + 1, season.length]


static func browser_note(tag: String) -> String:
	if tag.is_valid_int():
		return TournamentCopy.t(&"PLAYOFFS_LOBBY_TITLE") % TournamentCopy.round_name(tag.to_int())
	var parts: PackedStringArray = tag.split("/")
	if parts.size() != 2 or not parts[0].is_valid_int() or not parts[1].is_valid_int():
		return ""
	return TournamentCopy.t(&"SEASON_LOBBY_TITLE") % (TournamentCopy.t(&"SEASON_GAME_OF")
			% [parts[0].to_int(), parts[1].to_int()])
