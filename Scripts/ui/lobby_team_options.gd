class_name LobbyTeamOptions
extends Node

# Each side's options (TeamOptions) in the lobby: who may change them, how long a
# change lasts, and the popup they are changed in. The host's are the match's;
# guests see them. In a tournament the host changes its own club's, which hold
# for the rest of the cup or the season.

# The host changed something, or a guest was told it had.
signal changed

var _tournament: LobbyTournamentMode = null
var _popup: TeamOptionsPopup = null
var _open_for: int = -1
# Home then away, as last settled.
var _options: Array[TeamOptions] = []
var _team_size: int = GameRules.DEFAULT_TEAM_SIZE


# `tournament` is null outside one.
func _init(tournament: LobbyTournamentMode) -> void:
	_tournament = tournament


func _ready() -> void:
	_popup = TeamOptionsPopup.new()
	_popup.tactics_picked.connect(func(tactics: AITeamTactics) -> void:
		_change(tactics.to_dict()))
	_popup.reset_pressed.connect(func() -> void: _change({}))
	add_child(_popup)
	NetworkManager.team_options_changed.connect(changed.emit)
	# Whoever joined during the last match has not been told them.
	if NetworkManager.is_host:
		NetworkManager.send_team_options(NetworkManager.pending_team_options)


# Brings the options in line with the clubs the two sides have now.
func settle(home_club: int, away_club: int, team_size: int) -> void:
	_team_size = team_size
	_options = [_of(0, home_club), _of(1, away_club)]
	if NetworkManager.is_host and _wire(_options) != _wire(NetworkManager.pending_team_options):
		NetworkManager.send_team_options(_options)
	if _popup.visible:
		_show(_open_for)


func is_changed(team_id: int) -> bool:
	return _options[team_id].is_changed


func open(team_id: int, background: Control) -> void:
	_open_for = team_id
	_show(team_id)
	_popup.open(background)


func _of(team_id: int, club: int) -> TeamOptions:
	if _tournament == null or not NetworkManager.is_host:
		return NetworkManager.team_options_of(team_id, club)
	var state: TournamentState = _tournament.state()
	return TeamOptions.of_club(club, state.tactics if club == state.player_club else {})


func _show(team_id: int) -> void:
	var note: String = _why_not(team_id)
	var may_edit: bool = note.is_empty()
	if may_edit:
		note = _tournament.options_note() if _tournament != null else tr(&"TEAM_OPTIONS_LAST_LOBBY")
	_popup.show_options(_options[team_id], TournamentCopy.club_name(_options[team_id].club),
			may_edit, note)


# Empty when the local player may change this side's options.
func _why_not(team_id: int) -> String:
	if _team_size < 5:
		return tr(&"TEAM_OPTIONS_5V5_ONLY")
	if not NetworkManager.is_host:
		return tr(&"LOBBY_SETTINGS_HOST_ONLY")
	if _tournament != null and team_id != _tournament.club_side():
		return tr(&"TEAM_OPTIONS_OPPONENT")
	return ""


# `chosen` as AITeamTactics.to_dict, or empty for the club's own.
func _change(chosen: Dictionary) -> void:
	if not _why_not(_open_for).is_empty():
		return
	var made: TeamOptions = TeamOptions.of_club(_options[_open_for].club, chosen)
	if _tournament != null:
		GameManager.tournament.set_tactics(made.tactics.to_dict() if made.is_changed else {})
	else:
		var both: Array[TeamOptions] = _options.duplicate()
		both[_open_for] = made
		NetworkManager.send_team_options(both)
	changed.emit()


static func _wire(options: Array[TeamOptions]) -> Array:
	return options.map(func(side: TeamOptions) -> Dictionary: return side.to_dict())
