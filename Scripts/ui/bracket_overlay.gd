class_name BracketOverlay
extends ClubScreenOverlay
## A tournament's bracket, on a full screen.

var _bracket: BracketPanel = null


func open(state: TournamentState, background: Control = null) -> void:
	_bracket.show_state(state)
	_show_for(state.player_club, tr(&"TOURNAMENT_BRACKET"), background)
	_bracket.play_in()


func _build_content() -> Control:
	_bracket = BracketPanel.new()
	return _bracket
