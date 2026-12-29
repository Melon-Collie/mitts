class_name SeasonGame
extends RefCounted
## One game of a season, the regular season's or the playoffs', as a schedule or
## a list of results shows it.

var home: int = TournamentRules.NO_CLUB
var away: int = TournamentRules.NO_CLUB
var is_played: bool = false
var home_score: int = 0
var away_score: int = 0
var overtime: bool = false
# The round, from 0: a club's nth game, or the playoffs' (TournamentRules).
var round_index: int = 0
var in_playoffs: bool = false
# Names the game's replay; empty when nobody played it or nobody kept its id.
var game_id: String = ""


static func regular(season: SeasonState, game: int) -> SeasonGame:
	var made := SeasonGame.new()
	made.home = SeasonRules.home_club(season, game)
	made.away = SeasonRules.away_club(season, game)
	made.round_index = SeasonRules.round_of(season, game)
	made.is_played = season.is_played(game)
	if made.is_played:
		made.home_score = season.home_score(game)
		made.away_score = season.away_score(game)
		made.overtime = season.went_to_overtime(game)
		made.game_id = season.game_id(game)
	return made


static func playoff(cup: TournamentState, game: int) -> SeasonGame:
	var made := SeasonGame.new()
	made.in_playoffs = true
	made.home = TournamentRules.home_club(cup, game)
	made.away = TournamentRules.away_club(cup, game)
	made.round_index = TournamentRules.round_of(game)
	made.is_played = cup.is_played(game)
	if made.is_played:
		made.home_score = cup.home_score(game)
		made.away_score = cup.away_score(game)
		made.overtime = cup.went_to_overtime(game)
	return made


func has_club(club: int) -> bool:
	return club == home or club == away


func opponent_of(club: int) -> int:
	return away if club == home else home


func score_of(club: int) -> int:
	return home_score if club == home else away_score


func is_won_by(club: int) -> bool:
	return is_played and score_of(club) > score_of(opponent_of(club))
