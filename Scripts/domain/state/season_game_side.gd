class_name SeasonGameSide
extends RefCounted
## One team's totals in a season's game, for SeasonStatRules.close_box.

var club: int = -1
var goals: int = 0
var shots: int = 0  # on goal, the goals among them
var power_plays: int = 0
var power_play_goals: int = 0
var goalie: Dictionary = {}  # BotIdentityRegistry.club_goalie


func _init(of_club: int, scored: int) -> void:
	club = of_club
	goals = scored
	goalie = BotIdentityRegistry.club_goalie(TeamColorRegistry.get_preset_name(of_club))
