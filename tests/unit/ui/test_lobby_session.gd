extends GutTest

# The lobby scene itself, hosted offline: what pressing its rosters and bar does
# to the seats, the clubs and the bots.

var _lobby: LobbyManager = null
var _team_size: int = PlayerPrefs.preferred_team_size


func before_each() -> void:
	NetworkManager.reset()
	NetworkManager.start_offline()
	_lobby = (load(Constants.SCENE_LOBBY) as PackedScene).instantiate() as LobbyManager
	add_child_autofree(_lobby)
	_lobby._apply_team_size(3)
	await wait_process_frames(2)


func after_each() -> void:
	NetworkManager.reset()
	PlayerPrefs.preferred_team_size = _team_size


func _roster(team_id: int) -> LobbyRosterColumn:
	return (_lobby.get("_rosters") as Array)[team_id]


func _bar() -> LobbyBar:
	return _lobby.get("_bar") as LobbyBar


func _seat(team_id: int, slot: int) -> LobbySeat:
	return ((_roster(team_id).get("_rows") as Dictionary)[slot] as LobbyRosterRow).get("_seat")


func _my_seat() -> Vector2i:
	for team_id: int in 2:
		for slot: int in 3:
			if _seat(team_id, slot).is_local:
				return Vector2i(team_id, slot)
	return Vector2i(-1, -1)


func _open_slot(team_id: int) -> int:
	for slot: int in 3:
		if _seat(team_id, slot).kind == LobbySeat.Kind.OPEN:
			return slot
	return -1


func test_pressing_an_open_seat_moves_the_player_there() -> void:
	var side: int = 1 - _my_seat().x
	var slot: int = _open_slot(side)
	_roster(side).seat_pressed.emit(slot)
	assert_eq(_my_seat(), Vector2i(side, slot))


func test_the_host_adds_and_removes_a_bot_on_its_row() -> void:
	var slot: int = _open_slot(1)
	_roster(1).seat_acted.emit(slot)
	assert_eq(_seat(1, slot).kind, LobbySeat.Kind.BOT)
	assert_eq(_seat(1, slot).action, LobbySeat.Action.REMOVE_BOT)
	_roster(1).seat_acted.emit(slot)
	assert_eq(_seat(1, slot).kind, LobbySeat.Kind.OPEN)


func test_filling_with_bots_leaves_no_seat_open() -> void:
	_bar().fill_pressed.emit()
	assert_eq([_open_slot(0), _open_slot(1)], [-1, -1])
	assert_true((_bar().get("_fill_btn") as Button).disabled)


func test_the_player_votes_for_their_club_and_the_host_picks_an_empty_sides() -> void:
	var mine: int = _my_seat().x
	for side: int in [mine, 1 - mine]:
		var shown: Array[int] = [_lobby.get("_home_color_slot"), _lobby.get("_away_color_slot")]
		var club: int = 0
		while club in shown:
			club += 1
		_roster(side).club_pressed.emit()
		var picker: ClubPickerPopup = _lobby.get("_club_picker") as ClubPickerPopup
		assert_true(picker.visible)
		(picker.get("_grid") as ClubGrid).button(club).pressed.emit()
		assert_false(picker.visible)
		assert_eq(_lobby.get("_home_color_slot" if side == 0 else "_away_color_slot"), club)


func test_a_spectator_leaves_the_roster_and_gets_back_on_the_ice() -> void:
	var spectate: Button = _bar().get("_spectate_btn") as Button
	assert_true(spectate.visible)
	_bar().spectate_pressed.emit()
	assert_eq(_my_seat(), Vector2i(-1, -1))
	assert_false(spectate.visible)
	assert_ne((_bar().get("_watching") as Label).text, "")
	_roster(0).seat_pressed.emit(0)
	assert_eq(_my_seat(), Vector2i(0, 0))
	assert_true(spectate.visible)


func test_escape_shuts_the_settings_and_not_the_lobby() -> void:
	_bar().settings_pressed.emit()
	var popup: LobbySettingsPopup = _lobby.get("_settings_popup") as LobbySettingsPopup
	assert_true(popup.visible)
	var press := InputEventAction.new()
	press.action = &"ui_cancel"
	press.pressed = true
	get_viewport().push_input(press)
	assert_false(popup.visible)
	assert_true(_lobby.is_inside_tree() and not _lobby.is_queued_for_deletion())


func test_the_open_games_row_counts_a_bots_seat_as_open() -> void:
	_bar().fill_pressed.emit()
	var game: OpenGame = _lobby.call("_listing")
	assert_eq([game.humans, game.open_seats, game.watch_seats], [1, 5, GameRules.MAX_SPECTATORS])
	assert_eq(game.stage, OpenGame.Stage.LOBBY)
	assert_not_null(OpenGame.from_text(game.to_text()), "a reader accepts it")
