extends GutTest

# The menu over a match: Escape closes what is on top before the menu, every popup
# walls the pad off the rows, and a seat is offered only when it can be taken.

var _menu: PauseMenu = null


func before_each() -> void:
	_menu = PauseMenu.new()
	add_child_autofree(_menu)
	_menu.open()


func _press_escape() -> void:
	var event := InputEventAction.new()
	event.action = &"ui_cancel"
	event.pressed = true
	get_viewport().push_input(event)


func _is_walled() -> bool:
	return _menu.focus_root().focus_behavior_recursive == Control.FOCUS_BEHAVIOR_DISABLED


func _status() -> String:
	return ((_menu.get("_score") as PauseScoreCard).get("_status") as Label).text


func test_escape_closes_each_popup_before_the_menu() -> void:
	for popup: String in ["_position_popup", "_leave_popup"]:
		var modal: MenuModal = _menu.get(popup) as MenuModal
		modal.call("open", _menu.focus_root())
		assert_true(_is_walled(), "%s leaves the rows reachable" % popup)
		_press_escape()
		assert_false(modal.visible, "%s stayed up" % popup)
		assert_false(_is_walled(), "%s left the rows walled off" % popup)
		assert_true(_menu.visible, "%s took the menu down with it" % popup)
	watch_signals(_menu)
	_press_escape()
	assert_false(_menu.visible)
	assert_signal_emitted(_menu, "closed")


func test_a_question_goes_before_the_popup_that_asked_it() -> void:
	var leave: LeavePopup = _menu.get("_leave_popup") as LeavePopup
	leave.open(_menu.focus_root())
	leave.exit_picked.emit()
	var question: ConfirmDialog = _menu.get("_confirm") as ConfirmDialog
	assert_true(question.visible)
	_press_escape()
	assert_false(question.visible)
	assert_true(leave.visible)


func test_rematch_and_the_lobby_ask_first() -> void:
	var question: ConfirmDialog = _menu.get("_confirm") as ConfirmDialog
	_menu.call("_on_rematch_pressed")
	assert_true(question.visible, "rematch")
	assert_true(_menu.visible, "the menu stays until the answer")
	_press_escape()
	assert_false(question.visible)
	var leave: LeavePopup = _menu.get("_leave_popup") as LeavePopup
	leave.open(_menu.focus_root())
	leave.lobby_picked.emit()
	assert_true(question.visible, "return to lobby")
	_press_escape()
	assert_true(leave.visible)


func test_resume_lifts_the_pause_and_escape_leaves_it() -> void:
	var was_host: bool = NetworkManager.is_host
	NetworkManager.is_host = true
	var pause: MatchPause = GameManager.get("_match_pause") as MatchPause
	pause.pause()
	_press_escape()
	assert_false(_menu.visible)
	assert_true(pause.is_paused(), "Escape only closes the menu")
	_menu.open()
	(_menu.get("_items") as Array[SideMenuItem])[0].pressed.emit()
	assert_false(_menu.visible)
	assert_false(pause.is_paused())
	pause.resume()
	NetworkManager.is_host = was_host


func test_closing_the_menu_takes_its_popups_down() -> void:
	(_menu.get("_leave_popup") as LeavePopup).open(_menu.focus_root())
	_menu.close()
	assert_false(_menu.call("_is_covered"))


func test_options_hides_the_menu_from_its_window_onto_the_game() -> void:
	(_menu.get("_options_panel") as OptionsPanel).open()
	assert_false((_menu.get("_root") as Control).visible)
	_press_escape()
	assert_true((_menu.get("_root") as Control).visible)
	assert_true(_menu.visible)


func test_the_status_says_whether_the_game_goes_on() -> void:
	assert_eq(_status(), tr(&"PAUSE_MENU_LIVE"))
	_menu.close()
	var final_screen := Control.new()
	add_child_autofree(final_screen)
	_menu.open(final_screen)
	assert_eq(_status(), tr(&"FINAL"))
	assert_eq(final_screen.focus_behavior_recursive, Control.FOCUS_BEHAVIOR_DISABLED)
	_menu.close()
	assert_ne(final_screen.focus_behavior_recursive, Control.FOCUS_BEHAVIOR_DISABLED)


func test_a_goal_reaches_the_score_while_the_menu_is_up() -> void:
	GameManager.score_changed.emit(4, 1)
	var scores: Array[Label] = (_menu.get("_score") as PauseScoreCard).get("_scores")
	assert_eq(scores[0].text, "1", "away first")
	assert_eq(scores[1].text, "4")


func test_a_row_that_cannot_be_used_cannot_be_reached() -> void:
	var row := SideMenuRow.new("Spectate", SideMenuRow.Rank.MAIN)
	add_child_autofree(row)
	row.set_usable(false)
	assert_true(row.disabled)
	assert_eq(row.focus_mode, Control.FOCUS_NONE)
	row.set_usable(true)
	assert_false(row.disabled)
	assert_eq(row.focus_mode, Control.FOCUS_ALL)


func test_the_pad_lands_on_a_seat_that_can_be_taken() -> void:
	var roster := LobbyRosterColumn.new(0)
	add_child_autofree(roster)
	var taken := LobbySeat.new()
	taken.kind = LobbySeat.Kind.BOT
	var open := LobbySeat.new()
	open.can_take = true
	roster.show_seats({0: taken, 1: taken, 2: open} as Dictionary[int, LobbySeat], 3)
	assert_eq(roster.open_seat(), (roster.get("_rows") as Dictionary)[2])
	roster.show_seats({0: taken, 1: taken, 2: taken} as Dictionary[int, LobbySeat], 3)
	assert_null(roster.open_seat())


func _row_visible(row: String) -> bool:
	return (_menu.get(row) as SideMenuRow).visible


func test_a_match_offers_no_practice_rows() -> void:
	assert_false(_row_visible("_restart_row"))
	assert_false(_row_visible("_skip_row"))


func test_practice_offers_what_it_was_given() -> void:
	var skipped: Array[bool] = []
	_menu.offer_practice(Callable(), func() -> void: skipped.append(true))
	assert_false((_menu.get("_score") as PauseScoreCard).visible)
	assert_false(_row_visible("_restart_row"))
	assert_true(_row_visible("_skip_row"))
	(_menu.get("_skip_row") as SideMenuRow).pressed.emit()
	assert_eq(skipped.size(), 1)
	assert_false(_menu.visible, "back to playing")


func test_practice_has_none_of_the_match_rows() -> void:
	var rows: Array[SideMenuRow] = _menu.get("_match_rows")
	assert_gt(rows.size(), 1)
	for row: SideMenuRow in rows:
		assert_true(row.visible, "a match offers it")
	_menu.offer_practice(Callable(), Callable())
	_menu.apply_spectator_chrome(false)
	for row: SideMenuRow in rows:
		assert_false(row.visible)
