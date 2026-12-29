class_name StandingsOverlay
extends ClubScreenOverlay
## A season's table, on a full screen.

var _standings: StandingsPanel = null


func open(season: SeasonState, background: Control = null) -> void:
	_standings.show_season(season)
	_show_for(season.cup.player_club, tr(&"SEASON_STANDINGS"), background)


func _build_content() -> Control:
	_standings = StandingsPanel.new()
	return _standings
