class_name SeasonRecord
extends RefCounted
## One club's line in a season's table (SeasonRules.standings).

const _WIN_POINTS: int = 2
const _OVERTIME_LOSS_POINTS: int = 1

var club: int = TournamentRules.NO_CLUB
var wins: int = 0
var losses: int = 0  # in regulation
var overtime_losses: int = 0
var goals_for: int = 0
var goals_against: int = 0


func games() -> int:
	return wins + losses + overtime_losses


func points() -> int:
	return wins * _WIN_POINTS + overtime_losses * _OVERTIME_LOSS_POINTS


func goal_difference() -> int:
	return goals_for - goals_against


func add_game(scored: int, conceded: int, overtime: bool) -> void:
	goals_for += scored
	goals_against += conceded
	if scored > conceded:
		wins += 1
	elif overtime:
		overtime_losses += 1
	else:
		losses += 1
