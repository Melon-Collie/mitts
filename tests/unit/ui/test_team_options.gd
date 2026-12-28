extends GutTest

# Changing how a side plays from the lobby: what reaches the match, who may do
# it, and how long it lasts.

const _MAN: int = AITeamTactics.DZone.MAN_TO_MAN
const _ALL_CLUBS: Array[int] = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11]
# Clubs whose own zone play is the hybrid (data/team_tactics.json).
const _HYBRID_CLUB: int = 3
const _OTHER_CLUB: int = 5

var _lobby: LobbyManager = null
var _team_size: int = PlayerPrefs.preferred_team_size
var _save: Dictionary = PlayerPrefs.tournament_save


func before_each() -> void:
	NetworkManager.reset()
	NetworkManager.start_offline()


func after_each() -> void:
	GameManager.tournament.end_session()
	NetworkManager.reset()
	PlayerPrefs.preferred_team_size = _team_size
	PlayerPrefs.tournament_save = _save


func _open_lobby(team_size: int = 5) -> void:
	_lobby = (load(Constants.SCENE_LOBBY) as PackedScene).instantiate() as LobbyManager
	add_child_autofree(_lobby)
	if GameManager.tournament.active == null:
		_lobby._apply_team_size(team_size)
	await wait_process_frames(2)


# The host's pick for the away side, which nobody sits on.
func _give_away(club: int) -> void:
	_lobby.set("_picking_for", 1)
	_lobby.call("_on_club_picked", club)


func _column(team_id: int) -> LobbyRosterColumn:
	return (_lobby.get("_rosters") as Array)[team_id]


func _popup() -> TeamOptionsPopup:
	return (_lobby.get("_team_options") as LobbyTeamOptions).get("_popup") as TeamOptionsPopup


func _zone_button(system: int) -> Button:
	var tactics: TacticsPanel = _popup().get("_tactics") as TacticsPanel
	return ((tactics.get("_strips") as Dictionary)["defensive_zone"] as PickStrip).segment(system)


func _zone_of(team_id: int, club: int) -> int:
	return NetworkManager.team_options_of(team_id, club).tactics.d_zone


func test_a_pick_is_what_the_side_plays_and_leaves_the_club_its_own() -> void:
	await _open_lobby()
	_give_away(_HYBRID_CLUB)
	_column(1).options_pressed.emit()
	assert_true(_popup().visible)
	_zone_button(_MAN).pressed.emit()
	assert_eq(_zone_of(1, _HYBRID_CLUB), _MAN)
	assert_eq(_zone_of(0, _HYBRID_CLUB), AITeamTactics.DZone.HYBRID, "that side alone")
	assert_eq(TeamTacticsRegistry.for_club(_HYBRID_CLUB).d_zone, AITeamTactics.DZone.HYBRID)
	assert_eq((_column(1).get("_options_btn") as Button).text, tr(&"TEAM_OPTIONS_CHANGED"))
	_popup().reset_pressed.emit()
	assert_eq(_zone_of(1, _HYBRID_CLUB), AITeamTactics.DZone.HYBRID)
	assert_eq((_column(1).get("_options_btn") as Button).text, tr(&"TEAM_OPTIONS"))


func test_a_change_lasts_the_lobby_and_goes_with_the_club() -> void:
	await _open_lobby()
	_give_away(_HYBRID_CLUB)
	_column(1).options_pressed.emit()
	_zone_button(_MAN).pressed.emit()
	_popup().close()
	_lobby.free()
	await _open_lobby()
	assert_eq(_zone_of(1, _HYBRID_CLUB), _MAN, "back from the match")
	_give_away(_OTHER_CLUB)
	_give_away(_HYBRID_CLUB)
	assert_eq(_zone_of(1, _HYBRID_CLUB), AITeamTactics.DZone.HYBRID, "a new club starts afresh")


func test_a_guest_sees_the_hosts_and_cannot_change_them() -> void:
	await _open_lobby()
	var clubs: Array[int] = [_lobby.get("_home_color_slot"), _lobby.get("_away_color_slot")]
	var sent: Dictionary = TeamOptions.of_club(clubs[1], {"defensive_zone": "man"}).to_dict()
	NetworkManager.is_host = false
	NetworkManager.notify_team_options([TeamOptions.of_club(clubs[0]).to_dict(), sent])
	_column(1).options_pressed.emit()
	assert_eq(_zone_of(1, clubs[1]), _MAN)
	assert_true(_zone_button(_MAN).disabled)


func test_three_on_three_has_no_tactics_to_change() -> void:
	await _open_lobby(3)
	_column(1).options_pressed.emit()
	assert_true(_zone_button(_MAN).disabled)


func test_a_cup_keeps_its_clubs_tactics_on_either_side_and_not_the_opponents() -> void:
	var draft := TournamentState.new()
	draft.player_club = _HYBRID_CLUB
	draft.team_size = 5
	assert_true(GameManager.tournament.begin_new(draft, 9, _ALL_CLUBS))
	await _open_lobby()
	var ours: int = (_lobby.get("_tournament") as LobbyTournamentMode).club_side()
	_column(1 - ours).options_pressed.emit()
	assert_true(_zone_button(_MAN).disabled, "the opponent's")
	_popup().close()
	_column(ours).options_pressed.emit()
	_zone_button(_MAN).pressed.emit()
	assert_eq(_zone_of(ours, _HYBRID_CLUB), _MAN)
	var saved: TournamentState = GameManager.tournament.saved()
	assert_eq(saved.tactics.get("defensive_zone"), "man", "kept with the bracket")
	# The next game's lobby, the club on the other side.
	var options: LobbyTeamOptions = _lobby.get("_team_options") as LobbyTeamOptions
	var clubs: Array[int] = [_OTHER_CLUB, _OTHER_CLUB]
	clubs[1 - ours] = _HYBRID_CLUB
	options.settle(clubs[0], clubs[1], 5)
	assert_eq(_zone_of(1 - ours, _HYBRID_CLUB), _MAN)
	assert_false(options.is_changed(ours))


func test_every_system_says_what_it_does() -> void:
	for phase: String in AITeamTactics.NAMES:
		var keys: Array[StringName] = [TacticsPanel.phase_key(phase)]
		for system: int in AITeamTactics.NAMES[phase].size():
			keys.append(TacticsPanel.about_key(phase, system))
		for key: StringName in keys:
			assert_ne(tr(key), String(key), "%s has a row" % key)
