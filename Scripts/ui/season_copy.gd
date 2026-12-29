class_name SeasonCopy
## The words for a season, shared by the Play popup, the lobby, the standings and
## the game-over screen. Its playoffs are a tournament's bracket, so what is said
## about one of those games is mostly TournamentCopy's.

const _STAT_KEYS: Dictionary[SeasonStatRules.Column, StringName] = {
	SeasonStatRules.Column.GAMES: &"SEASON_STAT_GAMES",
	SeasonStatRules.Column.GOALS: &"SEASON_STAT_GOALS",
	SeasonStatRules.Column.ASSISTS: &"SEASON_STAT_ASSISTS",
	SeasonStatRules.Column.POINTS: &"SEASON_STAT_POINTS",
	SeasonStatRules.Column.SHOTS: &"SEASON_STAT_SHOTS",
	SeasonStatRules.Column.SHOOTING: &"SEASON_STAT_SHOOTING",
	SeasonStatRules.Column.HITS: &"SEASON_STAT_HITS",
	SeasonStatRules.Column.BLOCKS: &"SEASON_STAT_BLOCKS",
	SeasonStatRules.Column.TAKEAWAYS: &"SEASON_STAT_TAKEAWAYS",
	SeasonStatRules.Column.WINS: &"SEASON_STAT_WINS",
	SeasonStatRules.Column.LOSSES: &"SEASON_STAT_LOSSES",
	SeasonStatRules.Column.OVERTIME_LOSSES: &"SEASON_STAT_OVERTIME_LOSSES",
	SeasonStatRules.Column.SHOTS_AGAINST: &"SEASON_STAT_SHOTS_AGAINST",
	SeasonStatRules.Column.SAVES: &"SEASON_STAT_SAVES",
	SeasonStatRules.Column.SAVE_SHARE: &"SEASON_STAT_SAVE_SHARE",
	SeasonStatRules.Column.GOALS_AGAINST_AVERAGE: &"SEASON_STAT_GOALS_AGAINST_AVERAGE",
	SeasonStatRules.Column.SHUTOUTS: &"SEASON_STAT_SHUTOUTS",
	SeasonStatRules.Column.GOALS_A_GAME: &"SEASON_STAT_GOALS_A_GAME",
	SeasonStatRules.Column.GOALS_AGAINST_A_GAME: &"SEASON_STAT_GOALS_AGAINST_A_GAME",
	SeasonStatRules.Column.SHOTS_A_GAME: &"SEASON_STAT_SHOTS_A_GAME",
	SeasonStatRules.Column.SHOTS_AGAINST_A_GAME: &"SEASON_STAT_SHOTS_AGAINST_A_GAME",
	SeasonStatRules.Column.HITS_A_GAME: &"SEASON_STAT_HITS_A_GAME",
	SeasonStatRules.Column.BLOCKS_A_GAME: &"SEASON_STAT_BLOCKS_A_GAME",
}


# A club's results so far, in the order hockey gives them: wins, losses,
# overtime losses.
static func record_text(line: SeasonRecord) -> String:
	return "%d-%d-%d" % [line.wins, line.losses, line.overtime_losses]


# The same for a club, with its place once there is a table. Its regular
# season's, in the playoffs too.
static func record_of(season: SeasonState, club: int) -> String:
	var table: Array[SeasonRecord] = SeasonRules.standings(season)
	var place: int = SeasonRules.place_in(table, club)
	if SeasonRules.rounds_played(season) == 0:
		return record_text(table[place])
	return TournamentCopy.t(&"SEASON_STANDING") % [record_text(table[place]), place + 1,
			table.size()]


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


# "Next: Game 7 of 22", or the playoffs' round.
static func next_game_title(season: SeasonState, next: SeasonGame) -> String:
	return TournamentCopy.t(&"SEASON_NEXT_GAME") % (TournamentCopy.round_name(next.round_index) \
			if next.in_playoffs else TournamentCopy.t(&"SEASON_GAME_OF")
			% [next.round_index + 1, season.length])


# What the button that starts it says.
static func play_text(next: SeasonGame) -> String:
	if next.in_playoffs:
		return TournamentCopy.t(&"SEASON_PLAY_ROUND") % TournamentCopy.round_name(next.round_index)
	return TournamentCopy.t(&"SEASON_PLAY_GAME") % (next.round_index + 1)


# Whom `club` played in `game`, and in whose building.
static func opponent_line(game: SeasonGame, club: int) -> String:
	return TournamentCopy.t(&"SEASON_HOSTED" if game.home == club else &"SEASON_VISITED") \
			% TournamentCopy.club_name(game.opponent_of(club))


static func result_text(game: SeasonGame, club: int) -> String:
	var score: String = TournamentCopy.t(
			&"SEASON_WON_SCORE" if game.is_won_by(club) else &"SEASON_LOST_SCORE") \
			% [game.score_of(club), game.score_of(game.opponent_of(club))]
	return TournamentCopy.t(&"SEASON_SCORE_OT") % score if game.overtime else score


static func stat_name(column: SeasonStatRules.Column) -> String:
	return TournamentCopy.t(_STAT_KEYS[column])


# A save percentage as hockey writes one, .913; a dash for a rate of nothing.
static func stat_text(line: SeasonStatLine, column: SeasonStatRules.Column) -> String:
	var value: float = SeasonStatRules.value(line, column)
	if value == SeasonStatRules.NO_VALUE:
		return "—"
	match column:
		SeasonStatRules.Column.SHOOTING:
			return StatValue.percent(value * 100.0)
		SeasonStatRules.Column.SAVE_SHARE:
			return ("%.3f" % value).trim_prefix("0")
		SeasonStatRules.Column.GOALS_AGAINST_AVERAGE:
			return "%.2f" % value
		SeasonStatRules.Column.GOALS_A_GAME, SeasonStatRules.Column.GOALS_AGAINST_A_GAME, \
				SeasonStatRules.Column.SHOTS_A_GAME, SeasonStatRules.Column.SHOTS_AGAINST_A_GAME, \
				SeasonStatRules.Column.HITS_A_GAME, SeasonStatRules.Column.BLOCKS_A_GAME:
			return "%.1f" % value
	return str(int(value))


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
