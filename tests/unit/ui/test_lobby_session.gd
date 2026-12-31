extends GutTest

# The lobby scene itself, hosted offline: what pressing its rosters and bar does
# to the seats, the clubs and the bots.

var _lobby: LobbyManager = null
var _team_size: int = PlayerPrefs.preferred_team_size
var _on_server: bool = PlayerPrefs.custom_on_server
var _cup_on_server: Array[bool] = [PlayerPrefs.cup_on_server, PlayerPrefs.cup_on_server_alone]


func before_each() -> void:
	NetworkManager.reset()
	NetworkManager.start_offline()
	_lobby = (load(Constants.SCENE_LOBBY) as PackedScene).instantiate() as LobbyManager
	add_child_autofree(_lobby)
	_lobby._apply_team_size(3)
	await wait_process_frames(2)


func after_each() -> void:
	SteamManager.is_lobby_public = false
	NetworkManager.reset()
	PlayerPrefs.preferred_team_size = _team_size
	PlayerPrefs.custom_on_server = _on_server
	PlayerPrefs.cup_on_server = _cup_on_server[0]
	PlayerPrefs.cup_on_server_alone = _cup_on_server[1]
	OS.unset_environment(MatchServers.VERSION_ENV)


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


# What a game is started from on a server: everyone by SteamID.
func test_a_servers_match_is_the_lobbys() -> void:
	var was: int = SteamManager.steam_id
	SteamManager.steam_id = 76561198012345679
	NetworkManager._peer_steam_ids[77] = 76561198012345680
	_lobby._assign_slot(77, GameRules.SPECTATOR_TEAM_ID, 0, "Watcher", true, 7)
	var slot: int = _open_slot(1)
	_roster(1).seat_acted.emit(slot)
	_lobby.set("_drop_in", false)
	var sent: MatchConfig = _lobby.call("_server_config")
	SteamManager.steam_id = was
	var config: MatchConfig = MatchConfig.from_json(JSON.stringify(sent.to_dict()))
	assert_eq(config.problem(), "")
	assert_false(config.open)
	assert_false(config.invite_code.is_empty(), "friends can follow")
	assert_false(config.late_joiners)
	assert_eq(config.leader, 76561198012345679)
	assert_eq(config.watchers, [76561198012345680] as Array[int])
	assert_eq(config.human_seats().size(), 1)
	assert_eq(Vector2i(config.human_seats()[0].team_id, config.human_seats()[0].team_slot),
			_my_seat())
	assert_eq(config.bot_seats().size(), 1, "an empty seat stays empty")
	assert_eq(config.bot_seats()[0].slot_key(), LobbySlotKey.encode(1, slot))
	assert_eq(config.to_game_start(), _with_id(_lobby.call("_match_settings"), config.game_id))


# Each start mints its own.
func _with_id(settings: Dictionary, game_id: String) -> Dictionary:
	settings["game_id"] = game_id
	return settings


# As with a Steam lobby attached.
func _go_online(public: bool) -> void:
	NetworkManager.is_offline_mode = false
	SteamManager.is_lobby_public = public
	_bar().visibility_picker.changed.emit()


func test_a_public_lobby_keeps_a_bot_in_every_empty_seat() -> void:
	_go_online(true)
	assert_eq([_open_slot(0), _open_slot(1)], [-1, -1])
	var from: Vector2i = _my_seat()
	_roster(1 - from.x).seat_pressed.emit(0)
	assert_eq(_my_seat(), Vector2i(1 - from.x, 0))
	assert_eq(_seat(from.x, from.y).kind, LobbySeat.Kind.BOT, "the seat he left too")
	assert_eq(_seat(from.x, from.y).action, LobbySeat.Action.NONE, "and it stays")
	_lobby._apply_team_size(5)
	assert_false(_lobby.call("_has_open_seat"))
	var config: MatchConfig = _lobby.call("_server_config")
	assert_true(config.open)
	assert_eq(config.invite_code, "")


func test_a_friends_lobby_leaves_its_seats_to_the_host() -> void:
	_go_online(false)
	assert_ne(_open_slot(1), -1)
	assert_eq(_seat(1, _open_slot(1)).action, LobbySeat.Action.ADD_BOT)


func test_the_host_picks_where_it_is_played() -> void:
	OS.set_environment(MatchServers.VERSION_ENV, "0.1.1")
	PlayerPrefs.custom_on_server = true
	var picker: LobbyHostPicker = _bar().host_picker
	picker.refresh()
	assert_true(picker.disabled, "alone and offline, it is his own")
	assert_false(_lobby.call("_goes_to_a_server"))
	for public: bool in [false, true]:
		_go_online(public)
		assert_true(_lobby.call("_goes_to_a_server"))
	picker.select(LobbyHostPicker.Where.MINE)
	picker.item_selected.emit(LobbyHostPicker.Where.MINE)
	_go_online(true)
	assert_false(_lobby.call("_goes_to_a_server"), "and it is kept")


func test_a_build_with_no_server_plays_on_the_hosts_machine() -> void:
	_go_online(true)
	assert_true(_bar().host_picker.disabled)
	assert_eq(_bar().host_picker.selected, LobbyHostPicker.Where.MINE)


func test_a_cup_is_played_on_a_server_with_friends_and_at_home_alone() -> void:
	OS.set_environment(MatchServers.VERSION_ENV, "0.1.1")
	PlayerPrefs.cup_on_server = true
	PlayerPrefs.cup_on_server_alone = false
	_go_online(false)
	var picker := LobbyHostPicker.new(false)
	add_child_autofree(picker)
	assert_false(picker.wants_server())
	NetworkManager.multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	NetworkManager.set("_peer_ids_cache", PackedInt32Array([77]))
	NetworkManager.set("_peer_ids_cache_valid", true)
	picker.refresh()
	assert_true(picker.wants_server())


func test_the_lobby_says_why_a_server_came_to_nothing() -> void:
	NetworkManager.pending_error = "Gone"
	var lobby: LobbyManager = (load(Constants.SCENE_LOBBY) as PackedScene).instantiate() as LobbyManager
	add_child_autofree(lobby)
	assert_eq(NetworkManager.pending_error, "")
	assert_eq(lobby.find_children("*", "ToastStack", true, false).size(), 1)


func test_a_match_on_a_server_is_not_the_lobbys_to_load() -> void:
	var trip: PartyTrip = GameManager.party.trip
	trip.stage = PartyTrip.Stage.PLAYING
	_lobby.call("_on_game_started", {})
	trip.stage = PartyTrip.Stage.HOME
	assert_true(NetworkManager.pending_lobby_slots.is_empty())
	assert_false(_lobby.get("_leaving"))
