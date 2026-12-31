class_name SideMenu
extends EdgeMenu

# The free-play menu: the player's banner and the activities, each of which opens
# its own popup over it.

# For a party to be told where it is going before the connection it hears it on
# closes.
const _SEND_OFF_S: float = 0.5

var _player_card: SideMenuPlayerCard = null
var _callout: Control = null
var _play_row: SideMenuRow = null
var _party_row: SideMenuRow = null
var _tutorial_row: SideMenuRow = null
var _drills_row: SideMenuRow = null
var _player_popup: PlayerSettingsPopup = null
var _play_popup: PlayPopup = null
var _games_popup: OpenGamesPopup = null
var _quick_popup: QuickPlayPopup = null
var _party_popup: PartyPopup = null
var _party_confirm: ConfirmDialog = null
var _party_question: Callable = Callable()
var _practice: PracticePopup = null
var _tournament_setup: TournamentSetupPopup = null
var _season_setup: SeasonSetupPopup = null
# Asked before a new tournament or season replaces the one in progress.
var _replace_confirm: ConfirmDialog = null
# Starts what the setup popup was confirmed with, held while that is asked.
var _pending_start: Callable = Callable()
var _career_screen: CareerStatsScreen = null
var _options_panel: OptionsPanel = null
var _exit_confirm: ConfirmDialog = null
var _loading_screen: LoadingScreen = null


func _ready() -> void:
	_build_panel()
	_build_popups()
	_wire_focus_wall()
	_maybe_offer_reconnect()
	_maybe_reopen_games()


# Controller: while any popup is up, wall focus off from the panel so the D-pad
# can't step out of it and back onto a row behind the scrim. Driven off
# visibility_changed rather than the individual open/close sites so no close path
# — X button, Escape, a launched popup hiding itself — can forget to lift it.
func _wire_focus_wall() -> void:
	for screen: Control in _screens():
		screen.visibility_changed.connect(_sync_nav_focus_wall)
	for dialog: CanvasLayer in _dialogs():
		dialog.visibility_changed.connect(_sync_nav_focus_wall)
	_loading_screen.visibility_changed.connect(_sync_nav_focus_wall)


func _screens() -> Array[Control]:
	return [_options_panel, _player_popup, _tournament_setup, _season_setup, _career_screen]


func _dialogs() -> Array[CanvasLayer]:
	return [_play_popup, _games_popup, _quick_popup, _party_popup, _practice, _replace_confirm, _exit_confirm,
			_party_confirm]


func _is_covered() -> bool:
	for screen: Control in _screens():
		if screen.visible:
			return true
	for dialog: CanvasLayer in _dialogs():
		if dialog.visible:
			return true
	return false


# The loading screen is opaque and sits above everything (layer 100), so it walls
# off the screens as well as the panel.
func _sync_nav_focus_wall() -> void:
	var loading: bool = _loading_screen.visible
	for screen: Control in _screens():
		ControllerNav.set_subtree_focusable(screen, not loading)
	ControllerNav.set_subtree_focusable(_panel, not (loading or _is_covered()))


# A mid-match connection loss returns the player to free play (rebuilding this
# scene) and leaves a lobby id on NetworkManager. Surface a Reconnect prompt
# over the fresh scene so they can rejoin and reclaim their held slot. Consumed
# once — cleared here so a later host/join doesn't re-show it.
func _maybe_offer_reconnect() -> void:
	var lobby_id: int = NetworkManager.pending_reconnect_lobby_id
	if lobby_id == 0:
		return
	NetworkManager.pending_reconnect_lobby_id = 0
	_loading_screen.show_reconnect(tr(&"JOIN_CONNECTION_LOST"),
			func() -> void: _on_join_pressed(lobby_id))


# Back from a replay: the list it was picked from, over the menu.
func _maybe_reopen_games() -> void:
	var watched: String = NetworkManager.pending_watched_replay
	if watched.is_empty():
		return
	NetworkManager.pending_watched_replay = ""
	_career_screen.open(watched)


# Every popup closes itself on ui_cancel.
func _unhandled_input(event: InputEvent) -> void:
	if not visible or not event.is_action_pressed(&"ui_cancel"):
		return
	if _is_covered():
		return
	close()
	get_viewport().set_input_as_handled()


func open() -> void:
	if visible:
		return
	_refresh_player_card()
	_refresh_notes()
	_refresh_party()
	# The menu can be reopened with a launched popup still up (it owns its own
	# dismissal), and the rows must stay unreachable until it closes.
	_sync_nav_focus_wall()
	ControllerNav.grab_focus(_items[0])
	_set_open(true)


func close() -> void:
	if not visible:
		return
	_options_panel.close()
	_quick_popup.close()
	_games_popup.close()
	_play_popup.close()
	_party_popup.close()
	_party_confirm.visible = false
	_practice.close()
	_exit_confirm.visible = false
	_set_open(false)


# When a launched popup hides, pull focus back to the menu list. Fires on show
# too — guarded on the popup being hidden.
func _on_child_popup_hidden(popup: CanvasItem) -> void:
	if visible and not popup.visible:
		_return_focus_to_menu()


# ── Panel ────────────────────────────────────────────────────────────────────

func _build_panel() -> void:
	_player_card = SideMenuPlayerCard.new()
	_add_item(_player_card, _on_player_card_pressed)
	if not PlayerPrefs.has_opened_player_settings:
		_callout = _build_callout()
		_column.add_child(_callout)

	_add_gap(22.0)
	_play_row = _add_row(tr(&"MENU_PLAY"), SideMenuRow.Rank.LEAD, _on_play_pressed)
	_add_gap(6.0)
	_party_row = _add_row(tr(&"MENU_PARTY"), SideMenuRow.Rank.MAIN, _on_party_pressed)
	_tutorial_row = _add_row(tr(&"MENU_TUTORIAL"), SideMenuRow.Rank.MAIN,
			_on_tutorial_pressed)
	_drills_row = _add_row(tr(&"MENU_DRILLS"), SideMenuRow.Rank.MAIN, _on_drills_pressed)
	# Never gated: the totals carry their own stat-sharing notice, while replays
	# and the trophy case always work.
	_add_row(tr(&"MENU_CAREER"), SideMenuRow.Rank.MAIN, _on_career_pressed)

	_add_spacer()
	_add_row(tr(&"MENU_OPTIONS"), SideMenuRow.Rank.SMALL, _on_options_pressed)
	_add_row(tr(&"GAME_OVER_EXIT"), SideMenuRow.Rank.SMALL, _on_exit_pressed)
	_add_gap(14.0)
	_add_footer()
	_refresh_player_card()


# First run: points a new player at the card above it, until they open it.
func _build_callout() -> Control:
	var strip := PanelContainer.new()
	var fill := StyleBoxFlat.new()
	fill.bg_color = MenuStyle.TEAL
	fill.content_margin_left = SideMenuRow.LEFT_PX
	fill.content_margin_top = 8.0
	fill.content_margin_bottom = 8.0
	strip.add_theme_stylebox_override(&"panel", fill)
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var label: Label = LobbyRosterRow.label(15, MenuStyle.ON_TEAL, MenuStyle.NAME_FONT)
	label.text = "↑  " + tr(&"MENU_FIRST_RUN")
	strip.add_child(label)
	MenuStyle.pulse(label)
	return strip


func _dismiss_callout() -> void:
	if _callout == null:
		return
	PlayerPrefs.mark_player_settings_opened()
	_callout.queue_free()
	_callout = null


func _refresh_player_card() -> void:
	var draft: PlayerDraft = PlayerDraft.from_prefs()
	_player_card.show_player(draft)
	_wear(draft.color_slot)


# What there is to pick up again: the next game of the season, or else of the
# tournament, and the course's parts.
func _refresh_notes() -> void:
	var season: SeasonState = GameManager.tournament.saved_season()
	var saved: TournamentState = GameManager.tournament.saved()
	var playing: bool = saved != null \
			and TournamentRules.status(saved) == TournamentRules.Status.IN_PROGRESS
	if season != null and not SeasonRules.is_over(season):
		_play_row.set_note(SeasonCopy.status_line(season))
	else:
		_play_row.set_note(TournamentCopy.status_line(saved) if playing else "")
	var done: int = 0
	for id: String in TutorialRegistry.ALL_IDS:
		if PlayerPrefs.is_tutorial_complete(id):
			done += 1
	_tutorial_row.set_note("%d / %d" % [done, TutorialRegistry.ALL_IDS.size()])


# ── Popups ───────────────────────────────────────────────────────────────────

func _build_popups() -> void:
	_player_popup = PlayerSettingsPopup.new()
	_player_popup.visibility_changed.connect(_refresh_player_card)
	add_child(_player_popup)

	_play_popup = PlayPopup.new()
	_play_popup.quick_play_pressed.connect(_on_quick_play_pressed)
	_play_popup.start_pressed.connect(_on_start_game_pressed)
	_play_popup.games_pressed.connect(_on_games_pressed)
	_play_popup.tournament_continue_pressed.connect(_on_tournament_continue_pressed)
	_play_popup.tournament_new_pressed.connect(_on_tournament_new_pressed)
	_play_popup.season_continue_pressed.connect(_on_season_continue_pressed)
	_play_popup.season_new_pressed.connect(_on_season_new_pressed)
	add_child(_play_popup)
	_games_popup = OpenGamesPopup.new()
	_games_popup.join_pressed.connect(func(game: OpenGame) -> void:
		_play_popup.close()
		_join_open_game(game))
	add_child(_games_popup)
	_quick_popup = QuickPlayPopup.new()
	_quick_popup.start_pressed.connect(_on_quick_play_start_pressed)
	add_child(_quick_popup)

	_party_popup = PartyPopup.new()
	_party_popup.invite_pressed.connect(_on_party_invite_pressed)
	_party_popup.kick_picked.connect(_on_party_kick_picked)
	_party_popup.leave_pressed.connect(_on_party_leave_pressed)
	add_child(_party_popup)
	_party_confirm = ConfirmDialog.new()
	_party_confirm.confirmed.connect(func() -> void: _party_question.call())
	add_child(_party_confirm)
	GameManager.party.changed.connect(_refresh_party)

	_practice = PracticePopup.new()
	_practice.tutorial_picked.connect(_launch_tutorial)
	_practice.drill_picked.connect(_launch_drill)
	add_child(_practice)

	_tournament_setup = TournamentSetupPopup.new()
	_tournament_setup.start_pressed.connect(_on_tournament_setup_confirmed)
	add_child(_tournament_setup)
	_season_setup = SeasonSetupPopup.new()
	_season_setup.start_pressed.connect(_on_season_setup_confirmed)
	add_child(_season_setup)
	_replace_confirm = ConfirmDialog.new()
	_replace_confirm.confirmed.connect(func() -> void: _pending_start.call())
	add_child(_replace_confirm)
	_exit_confirm = ConfirmDialog.new()
	_exit_confirm.confirmed.connect(func() -> void: get_tree().quit())
	add_child(_exit_confirm)

	# Steam overlay "Join Game" / accepted invite (and `+connect_lobby` launch)
	# routes straight into the join flow.
	SteamManager.lobby_invite_accepted.connect(_on_invite_accepted)
	NetworkManager.sent_to_lobby.connect(_on_join_pressed)

	_career_screen = CareerStatsScreen.new()
	add_child(_career_screen)
	_build_options()

	# The dialogs hand focus back themselves.
	for screen: Control in _screens():
		screen.visibility_changed.connect(_on_child_popup_hidden.bind(screen))

	_loading_screen = LoadingScreen.new()
	_loading_screen.cancel_pressed.connect(_on_join_cancelled)
	add_child(_loading_screen)

	# An invite accepted while no SideMenu was alive to hear the signal —
	# cold launch via `+connect_lobby` (Boot title card) or an overlay accept
	# in the Lobby scene — was stashed by SteamManager. Deferred so the join
	# teardown doesn't run inside this scene's _ready.
	var stashed_invite: int = SteamManager.consume_pending_invite()
	if stashed_invite != 0:
		_on_join_pressed.call_deferred(stashed_invite)


# Live overlay accept: consume the stash SteamManager set alongside the emit
# so a later SideMenu rebuild can't replay this invite.
func _on_invite_accepted(lobby_id: int) -> void:
	SteamManager.consume_pending_invite()
	_on_join_pressed(lobby_id)


func _build_options() -> void:
	_options_panel = OptionsPanel.new()
	# Its window onto the game would otherwise show this menu.
	_options_panel.visibility_changed.connect(func() -> void:
		_root.visible = not _options_panel.visible)
	add_child(_options_panel)


func _on_player_card_pressed() -> void:
	_dismiss_callout()
	_player_popup.open()


func _on_play_pressed() -> void:
	_play_popup.open(_panel)


func _on_games_pressed() -> void:
	_games_popup.open(_play_popup.focus_root())


func _on_quick_play_pressed() -> void:
	_quick_popup.open(_play_popup.focus_root(),
			NetworkManager.connected_peer_ids().size() + 1)


func _on_quick_play_start_pressed(team_size: int, difficulty: int) -> void:
	PlayerPrefs.quick_play_size = team_size
	PlayerPrefs.quick_play_difficulty = difficulty
	PlayerPrefs.save()
	if GameManager.party.trip.stage != PartyTrip.Stage.HOME:
		return
	var search := QuickPlaySearch.new()
	if not await GameManager.party.trip.look_for_a_game(search, team_size):
		return
	if search.found != null:
		_join_open_game(search.found)
		return
	var players: int = NetworkManager.connected_peer_ids().size() + 1
	GameManager.party.start_standard(StandardGame.size_for(players)
			if team_size == QuickPlayRules.ANY_SIZE else team_size, difficulty)


func _on_start_game_pressed() -> void:
	_enter_lobby()


# A party goes to the lobby together. Otherwise the session ends and a fresh one
# starts offline (instant, no Steam needed), and the lobby's visibility selector
# is what opens it. `begin` starts the tournament or season it is for, which a
# session's end would end.
func _enter_lobby(begin: Callable = Callable()) -> void:
	if GameManager.party.is_leader():
		GameManager.party.take_to_lobby(begin)
		return
	GameManager.on_scene_exit()
	NetworkSimManager.clear_pending()
	NetworkManager.reset()
	NetworkManager.start_offline()
	if begin.is_valid():
		begin.call()
	get_tree().change_scene_to_file(Constants.SCENE_LOBBY)


# ── Party ────────────────────────────────────────────────────────────────────

# With others here the leader picks what everyone plays, so a guest's Play and
# anything played alone are off.
func _refresh_party() -> void:
	var party: PartySession = GameManager.party
	var together: bool = party.has_others()
	_party_row.set_note(tr(&"PARTY_COUNT") % party.members().size() if party.is_open() else "")
	_play_row.set_usable(not party.is_member())
	if party.is_member():
		_play_row.set_note(tr(&"PARTY_LEADER_PICKS"))
	_tutorial_row.set_usable(not together)
	_drills_row.set_usable(not together)
	_party_popup.refresh()


func _on_party_pressed() -> void:
	_party_popup.open(_panel)


# The first invite opens the party; the overlay needs its lobby to exist.
func _on_party_invite_pressed() -> void:
	if GameManager.party.is_open():
		SteamManager.open_invite_overlay()
		return
	if NetworkManager.host_lobby_ready.is_connected(_on_party_opened):
		return
	_party_popup.say(tr(&"LOBBY_HINT_CREATING"))
	NetworkManager.host_lobby_ready.connect(_on_party_opened, CONNECT_ONE_SHOT)
	NetworkManager.host_lobby_failed.connect(_on_party_failed, CONNECT_ONE_SHOT)
	GameManager.party.open()


func _on_party_opened() -> void:
	NetworkManager.host_lobby_failed.disconnect(_on_party_failed)
	_party_popup.say("")
	_refresh_party()
	SteamManager.open_invite_overlay()


func _on_party_failed(reason: String) -> void:
	NetworkManager.host_lobby_ready.disconnect(_on_party_opened)
	_party_popup.say(reason)


func _on_party_kick_picked(peer_id: int, player_name: String) -> void:
	_party_question = func() -> void:
		NetworkManager.kick_peer(peer_id, tr(&"PARTY_REMOVED"))
	_party_confirm.open(tr(&"PARTY_REMOVE_CONFIRM") % player_name, tr(&"LOBBY_REMOVE"),
			_party_popup.focus_root())


func _on_party_leave_pressed() -> void:
	if not GameManager.party.has_others():
		GameManager.return_to_free_play()
		return
	_party_question = GameManager.return_to_free_play
	_party_confirm.open(tr(&"PARTY_LEAVE_CONFIRM"), tr(&"PARTY_LEAVE"), _party_popup.focus_root(),
			tr(&"PARTY_LEAVE_LEADER_LINE") if GameManager.party.is_leader() else "")


func _on_tournament_continue_pressed() -> void:
	# With nothing to resume this opens an ordinary lobby.
	_enter_lobby(GameManager.tournament.resume)


func _on_tournament_new_pressed() -> void:
	_tournament_setup.open()


# A new tournament replaces the save, so one in progress is asked about first.
func _on_tournament_setup_confirmed(draft: TournamentState) -> void:
	var saved: TournamentState = GameManager.tournament.saved()
	if saved != null and TournamentRules.status(saved) == TournamentRules.Status.IN_PROGRESS:
		_pending_start = _start_tournament.bind(draft)
		_replace_confirm.open(tr(&"TOURNAMENT_REPLACE_CONFIRM"),
				tr(&"TOURNAMENT_REPLACE_YES"), _tournament_setup, tr(&"TOURNAMENT_REPLACE_NOTE"))
		return
	_start_tournament(draft)


func _start_tournament(draft: TournamentState) -> void:
	_enter_lobby(func() -> void: GameManager.tournament.begin_new(draft, randi(),
			TeamColorRegistry.get_all_slots()))


func _on_season_continue_pressed() -> void:
	_enter_lobby(GameManager.tournament.resume_season)


func _on_season_new_pressed() -> void:
	_season_setup.open()


# As for a tournament: only one season is saved.
func _on_season_setup_confirmed(draft: TournamentState) -> void:
	var length: int = _season_setup.length
	var saved: SeasonState = GameManager.tournament.saved_season()
	if saved != null and not SeasonRules.is_over(saved):
		_pending_start = _start_season.bind(draft, length)
		_replace_confirm.open(tr(&"SEASON_REPLACE_CONFIRM"), tr(&"TOURNAMENT_REPLACE_YES"),
				_season_setup, tr(&"TOURNAMENT_REPLACE_NOTE"))
		return
	_start_season(draft, length)


func _start_season(draft: TournamentState, length: int) -> void:
	_enter_lobby(func() -> void: GameManager.tournament.begin_new_season(draft, length, randi(),
			TeamColorRegistry.get_all_slots()))


func _on_tutorial_pressed() -> void:
	_practice.open_tutorials(_panel)


func _on_drills_pressed() -> void:
	_practice.open_drills(_panel)


func _launch_tutorial(id: String) -> void:
	GameManager.on_scene_exit()
	NetworkSimManager.clear_pending()
	NetworkManager.reset()
	NetworkManager.start_tutorial(id)
	get_tree().change_scene_to_file(Constants.SCENE_HOCKEY)


func _launch_drill(id: String) -> void:
	# Offline "score X of N" practice drill (see DrillRegistry). Same
	# teardown-then-launch shape as the tutorial; the drill's registered
	# manager takes over once Hockey.tscn loads.
	GameManager.on_scene_exit()
	NetworkSimManager.clear_pending()
	NetworkManager.reset()
	NetworkManager.start_drill(id)
	get_tree().change_scene_to_file(Constants.SCENE_HOCKEY)


func _on_career_pressed() -> void:
	_career_screen.open()


func _on_options_pressed() -> void:
	_options_panel.open()


func _on_exit_pressed() -> void:
	_exit_confirm.open(tr(&"CONFIRM_EXIT_GAME"), tr(&"GAME_OVER_EXIT"), _panel)


func _join_open_game(game: OpenGame) -> void:
	if game.server.is_empty():
		if GameManager.party.has_others():
			NetworkManager.send_party_to_lobby(game.lobby_id)
			await get_tree().create_timer(_SEND_OFF_S).timeout
		_on_join_pressed(game.lobby_id)
		return
	GameManager.party.trip.visit(game.server.get_slice(":", 0),
			game.server.get_slice(":", 1).to_int())


# `lobby_id` comes from the public lobby browser or a Steam friend invite.
func _on_join_pressed(lobby_id: int) -> void:
	if not SteamManager.is_available:
		_loading_screen.show_error(tr(&"JOIN_NEEDS_STEAM"))
		return
	GameManager.on_scene_exit()
	NetworkSimManager.clear_pending()
	_disconnect_join_signals()
	NetworkManager.reset()
	NetworkManager.start_client_lobby(lobby_id)
	_loading_screen.show_joining_lobby()
	# Lobby-join phase failure (Steam couldn't enter the lobby) surfaces here;
	# the four signals after it are the unchanged post-connect handshake waits.
	NetworkManager.client_lobby_failed.connect(_on_join_lobby_failed, CONNECT_ONE_SHOT)
	NetworkManager.invited_to_server.connect(_on_invited_to_server, CONNECT_ONE_SHOT)
	NetworkManager.join_rejected.connect(_on_join_rejected, CONNECT_ONE_SHOT)
	NetworkManager.client_connected.connect(_on_loading_connected, CONNECT_ONE_SHOT)
	NetworkManager.clock_ready.connect(_on_loading_clock_ready, CONNECT_ONE_SHOT)
	NetworkManager.lobby_roster_synced.connect(_on_join_got_lobby, CONNECT_ONE_SHOT)
	NetworkManager.join_in_progress.connect(_on_join_got_game, CONNECT_ONE_SHOT)


# The party's trip takes it from here, on a screen of its own.
func _on_invited_to_server(_host: String, _port: int) -> void:
	_disconnect_join_signals()
	_loading_screen.visible = false


func _on_join_lobby_failed(reason: String) -> void:
	_disconnect_join_signals()
	NetworkManager.reset()
	_loading_screen.show_error(reason)


# Host refused our request_join (version mismatch, match full). Reset
# immediately — closing our peer now means the host's follow-up disconnect
# can't fire _on_server_disconnected and yank the error screen away.
func _on_join_rejected(reason: String) -> void:
	_disconnect_join_signals()
	NetworkManager.reset()
	_loading_screen.show_error(reason)


func _on_join_cancelled() -> void:
	# The join flow tears down the live world (GameManager.on_scene_exit in
	# _on_join_pressed) before the async lobby op, so the scene behind the
	# loading screen is half-dead — no phase coordinator, no host-side puck
	# logic. Rebuild free play instead of just hiding the spinner; the
	# spinner-only version stranded the player in that world.
	_disconnect_join_signals()
	_loading_screen.visible = false
	GameManager.return_to_free_play()


func _disconnect_join_signals() -> void:
	if NetworkManager.client_lobby_failed.is_connected(_on_join_lobby_failed):
		NetworkManager.client_lobby_failed.disconnect(_on_join_lobby_failed)
	if NetworkManager.invited_to_server.is_connected(_on_invited_to_server):
		NetworkManager.invited_to_server.disconnect(_on_invited_to_server)
	if NetworkManager.join_rejected.is_connected(_on_join_rejected):
		NetworkManager.join_rejected.disconnect(_on_join_rejected)
	if NetworkManager.client_connected.is_connected(_on_loading_connected):
		NetworkManager.client_connected.disconnect(_on_loading_connected)
	if NetworkManager.clock_ready.is_connected(_on_loading_clock_ready):
		NetworkManager.clock_ready.disconnect(_on_loading_clock_ready)
	if NetworkManager.lobby_roster_synced.is_connected(_on_join_got_lobby):
		NetworkManager.lobby_roster_synced.disconnect(_on_join_got_lobby)
	if NetworkManager.join_in_progress.is_connected(_on_join_got_game):
		NetworkManager.join_in_progress.disconnect(_on_join_got_game)


func _on_loading_connected() -> void:
	_loading_screen.set_status(tr(&"JOIN_SYNCING_CLOCK"))


func _on_loading_clock_ready() -> void:
	_loading_screen.set_status(tr(&"JOIN_LOADING"))


func _on_join_got_lobby(_roster: Array) -> void:
	if NetworkManager.join_in_progress.is_connected(_on_join_got_game):
		NetworkManager.join_in_progress.disconnect(_on_join_got_game)
	_loading_screen.close_when_ready(func() -> void:
		get_tree().change_scene_to_file(Constants.SCENE_LOBBY))


func _on_join_got_game(config: Dictionary) -> void:
	if NetworkManager.lobby_roster_synced.is_connected(_on_join_got_lobby):
		NetworkManager.lobby_roster_synced.disconnect(_on_join_got_lobby)
	NetworkManager.pending_game_config = config
	_loading_screen.close_when_ready(func() -> void:
		get_tree().change_scene_to_file(Constants.SCENE_HOCKEY))
