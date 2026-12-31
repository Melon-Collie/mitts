class_name PauseMenu
extends EdgeMenu

# The menu over a match: the score, what can be done about the game, and the ways
# out of it. Opening it stops nothing; only the host's Pause does.

var _score: PauseScoreCard = null
var _pause_row: SideMenuRow = null
var _invite_row: SideMenuRow = null
# A tutorial's or a drill's own, up while offer_practice has given them something
# to do.
var _restart_row: SideMenuRow = null
var _skip_row: SideMenuRow = null
var _restart_step: Callable = Callable()
var _skip_step: Callable = Callable()
var _spectate_row: SideMenuRow = null
# What only a match has: the seats and the rematch.
var _match_rows: Array[SideMenuRow] = []
var _is_practice: bool = false
var _position_popup: PositionPopup = null
var _leave_popup: LeavePopup = null
var _options_panel: OptionsPanel = null
var _confirm: ConfirmDialog = null
var _confirm_callback: Callable = Callable()
# The end-of-game screen when the menu is up over it, else null.
var _final_screen: Control = null
# Latches once a leave/exit teardown starts: the confirm dialog closes before the
# 0.5s announce_match_end() await completes, leaving the leave popup interactive, so
# a second click would start an overlapping teardown (double scene change). One-way.
var _leaving: bool = false


func _ready() -> void:
	# The pause's own row is here, so it runs through one.
	process_mode = Node.PROCESS_MODE_ALWAYS
	_add_dim()
	_build_panel()
	_build_popups()
	GameManager.stats_updated.connect(_on_stats_updated)
	GameManager.score_changed.connect(_score.show_score)
	GameManager.match_pause_changed.connect(func(_paused: bool) -> void: _sync_pause())
	GameManager.match_resume_countdown.connect(func(_s: float) -> void: _sync_pause())


# Every popup closes itself on ui_cancel.
func _unhandled_input(event: InputEvent) -> void:
	if not visible or not event.is_action_pressed(&"ui_cancel") or _is_covered():
		return
	close()
	get_viewport().set_input_as_handled()


func _is_covered() -> bool:
	return _options_panel.visible or _position_popup.visible or _leave_popup.visible \
			or _confirm.visible


# `final_screen` is the end-of-game screen, when that is what this opens over.
func open(final_screen: Control = null) -> void:
	if visible:
		return
	_final_screen = final_screen
	_wear(PlayerDraft.from_prefs().color_slot)
	_score.show_clubs(HudChrome.team_club(0), HudChrome.team_club(1))
	var periods: Array = GameManager.get_period_scores()
	_score.show_score(_goals(periods[0]), _goals(periods[1]))
	_sync_pause()
	ControllerNav.open_modal(_final_screen, self, _items[0])
	_set_open(true)


func close() -> void:
	if not visible:
		return
	_position_popup.close()
	_leave_popup.close()
	_options_panel.close()
	_confirm.visible = false
	ControllerNav.close_modal(_final_screen)
	if _final_screen != null:
		ControllerNav.focus_first(_final_screen)
	_final_screen = null
	_set_open(false)


func apply_spectator_chrome(is_spec: bool) -> void:
	_spectate_row.visible = not is_spec and not _is_practice


# For a tutorial or a drill: takes off the score and the match's rows, which would
# pull its skater or its puck out from under it, and offers to start the step over
# or skip it where the callable given is valid.
func offer_practice(restart: Callable, skip: Callable) -> void:
	_restart_step = restart
	_skip_step = skip
	_is_practice = true
	_score.hide()
	for row: SideMenuRow in _match_rows:
		row.hide()
	_restart_row.visible = restart.is_valid()
	_skip_row.visible = skip.is_valid()


static func _goals(by_period: Array) -> int:
	var total: int = 0
	for goals: int in by_period:
		total += goals
	return total


func _sync_pause() -> void:
	var paused: bool = GameManager.is_match_paused()
	if _final_screen != null:
		_score.show_status(tr(&"FINAL"), true)
	elif paused:
		_score.show_status(tr(&"PAUSE_MENU_PAUSED"), true)
	else:
		_score.show_status(tr(&"PAUSE_MENU_LIVE"), false)
	_pause_row.visible = NetworkManager.is_host and (paused or GameManager.can_pause_match())
	_pause_row.set_title(tr(&"PAUSE_MENU_UNPAUSE") if paused else tr(&"PAUSE_MENU_PAUSE"))
	_pause_row.set_usable(not GameManager.is_match_resuming())
	_invite_row.set_usable(GameManager.party.may_invite())
	# The host refuses a seat change through a pause.
	_spectate_row.set_usable(not paused)
	if _position_popup.visible:
		_position_popup.refresh()


func _build_panel() -> void:
	_score = PauseScoreCard.new()
	_column.add_child(_score)
	_add_gap(22.0)
	_add_row(tr(&"PAUSE_MENU_RESUME"), SideMenuRow.Rank.LEAD, _on_resume_pressed)
	_add_gap(6.0)
	_restart_row = _add_row(tr(&"TUTORIAL_RESET"), SideMenuRow.Rank.MAIN, func() -> void:
		_on_resume_pressed()
		_restart_step.call())
	_skip_row = _add_row(tr(&"PRACTICE_SKIP"), SideMenuRow.Rank.MAIN, func() -> void:
		_on_resume_pressed()
		_skip_step.call())
	_restart_row.hide()
	_skip_row.hide()
	_pause_row = _add_row(tr(&"PAUSE_MENU_PAUSE"), SideMenuRow.Rank.MAIN, func() -> void:
		GameManager.set_match_paused(not GameManager.is_match_paused()))
	_match_rows.append(_add_row(tr(&"PAUSE_MENU_POSITION"), SideMenuRow.Rank.MAIN,
			func() -> void: _position_popup.open(_panel)))
	_spectate_row = _add_row(tr(&"LOBBY_SPECTATE"), SideMenuRow.Rank.MAIN, _on_spectate_pressed)
	_match_rows.append(_spectate_row)
	_invite_row = _add_row(tr(&"PARTY_INVITE"), SideMenuRow.Rank.MAIN,
			func() -> void: GameManager.party.invite())
	_match_rows.append(_invite_row)
	if NetworkManager.is_host:
		_match_rows.append(_add_row(tr(&"GAME_OVER_REMATCH"), SideMenuRow.Rank.MAIN,
				_on_rematch_pressed))

	_add_spacer()
	_add_row(tr(&"MENU_OPTIONS"), SideMenuRow.Rank.SMALL, func() -> void: _options_panel.open())
	_add_row(tr(&"PAUSE_MENU_LEAVE"), SideMenuRow.Rank.SMALL, func() -> void:
		_leave_popup.open(_panel))
	_add_gap(14.0)
	_add_footer()


func _build_popups() -> void:
	_position_popup = PositionPopup.new()
	_position_popup.seat_picked.connect(_on_seat_picked)
	_position_popup.kick_requested.connect(_on_kick_requested)
	add_child(_position_popup)

	_leave_popup = LeavePopup.new()
	_leave_popup.lobby_picked.connect(_on_lobby_picked)
	_leave_popup.free_play_picked.connect(_on_free_play_picked)
	_leave_popup.exit_picked.connect(_on_exit_picked)
	add_child(_leave_popup)

	_options_panel = _add_options()

	_confirm = ConfirmDialog.new()
	_confirm.confirmed.connect(_on_confirm_confirmed)
	_confirm.cancelled.connect(func() -> void: _confirm_callback = Callable())
	add_child(_confirm)


# ── Action handlers ──────────────────────────────────────────────────────────

# Back to playing, so the host's own pause goes with the menu; Escape leaves it.
func _on_resume_pressed() -> void:
	close()
	GameManager.set_match_paused(false)


func _on_rematch_pressed() -> void:
	# Over the end-of-game screen there is no score left to lose.
	var note: String = "" if _final_screen != null else tr(&"CONFIRM_REMATCH_NOTE")
	_ask(tr(&"CONFIRM_REMATCH"), tr(&"GAME_OVER_REMATCH"), _panel, func() -> void:
		close()
		GameManager.reset_game(), note)


func _on_spectate_pressed() -> void:
	# The host picks the spectator seat; the slot here is a placeholder.
	NetworkManager.send_request_slot_swap(GameRules.SPECTATOR_TEAM_ID, 0)
	close()


func _on_seat_picked(team_id: int, slot: int) -> void:
	var is_empty: bool = not _position_popup.is_bots(team_id, slot)
	NetworkManager.send_request_slot_swap(team_id, slot)
	if is_empty:
		close()


func _on_kick_requested(peer_id: int, player_name: String) -> void:
	_ask(tr(&"PAUSE_KICK_CONFIRM") % player_name, tr(&"LOBBY_REMOVE"),
			_position_popup.focus_root(), func() -> void:
		GameManager.party.remove(peer_id, "You were kicked by the host."))


func _on_lobby_picked() -> void:
	_ask(tr(&"CONFIRM_RETURN_LOBBY"), tr(&"GAME_OVER_RETURN_LOBBY"), _leave_popup.focus_root(),
			func() -> void: GameManager.return_to_lobby(), _ends_for_all_note())


# Whoever leads others takes them along, so the question says so.
func _on_free_play_picked() -> void:
	_ask(tr(&"CONFIRM_RETURN_FREE_PLAY"), tr(&"CONFIRM_LEAVE_MATCH"),
			_leave_popup.focus_root(), func() -> void:
		if _leaving:
			return
		_leaving = true
		GameManager.leave_for_free_play(),
		_party_leaves_note())


func _on_exit_picked() -> void:
	_ask(tr(&"CONFIRM_EXIT_GAME"), tr(&"GAME_OVER_EXIT"), _leave_popup.focus_root(),
			func() -> void:
		if _leaving:
			return
		_leaving = true
		await NetworkManager.announce_match_end()
		GameManager.on_scene_exit()
		NetworkManager.reset()
		get_tree().quit())


func _ends_for_all_note() -> String:
	var ends_for_all: bool = NetworkManager.is_host and not NetworkManager.is_offline_mode
	return tr(&"CONFIRM_ENDS_FOR_ALL") if ends_for_all else ""


func _party_leaves_note() -> String:
	if not GameManager.party.leads_others():
		return ""
	return tr(&"CONFIRM_PARTY_LEAVES" if GameManager.party.trip.is_open_game()
			else &"CONFIRM_ENDS_FOR_ALL")


func _on_stats_updated() -> void:
	if _position_popup.visible:
		_position_popup.refresh()


func _ask(question: String, yes: String, over: Control, callback: Callable,
		note: String = "") -> void:
	_confirm_callback = callback
	_confirm.open(question, yes, over, note)


func _on_confirm_confirmed() -> void:
	var callback: Callable = _confirm_callback
	_confirm_callback = Callable()
	if callback.is_valid():
		callback.call()
