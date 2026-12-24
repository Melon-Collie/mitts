extends GutTest

# The lobby's rosters, bar and popups: what a seat offers whom, that the host's
# button on a row only shows when it is pointed at, and that the popups close on
# Escape without taking the lobby with them.

const _ROW_SIZE := Vector2(420.0, LobbyRosterRow.HEIGHT)


func _seat(kind: LobbySeat.Kind, action := LobbySeat.Action.NONE) -> LobbySeat:
	var seat := LobbySeat.new()
	seat.kind = kind
	seat.action = action
	seat.player_name = "Bouchard"
	seat.number = 12
	seat.can_take = kind != LobbySeat.Kind.HUMAN
	return seat


func _row(seat: LobbySeat, mirrored: bool = false) -> LobbyRosterRow:
	var row := LobbyRosterRow.new(mirrored)
	add_child_autofree(row)
	# Clear of the origin, where a display-less run keeps the pointer.
	row.position = Vector2(200.0, 200.0)
	row.size = _ROW_SIZE
	row.show_seat(seat, "C", Color.RED)
	return row


func _action_of(row: LobbyRosterRow) -> Button:
	return row.get("_action") as Button


func _name_of(row: LobbyRosterRow) -> String:
	return (row.get("_name") as Label).text


func _escape() -> InputEventAction:
	var event := InputEventAction.new()
	event.action = &"ui_cancel"
	event.pressed = true
	return event


# ── Rows ─────────────────────────────────────────────────────────────────────

func test_a_row_shows_the_hosts_button_only_while_pointed_at() -> void:
	var row: LobbyRosterRow = _row(_seat(LobbySeat.Kind.BOT, LobbySeat.Action.REMOVE_BOT))
	assert_false(_action_of(row).visible)
	row.mouse_entered.emit()
	await wait_process_frames(2)
	assert_true(_action_of(row).visible)
	row.mouse_exited.emit()
	await wait_process_frames(2)
	assert_false(_action_of(row).visible)


func test_moving_from_the_row_onto_its_button_keeps_the_button() -> void:
	var row: LobbyRosterRow = _row(_seat(LobbySeat.Kind.BOT, LobbySeat.Action.REMOVE_BOT))
	row.mouse_entered.emit()
	await wait_process_frames(2)
	row.mouse_exited.emit()
	_action_of(row).mouse_entered.emit()
	assert_true(_action_of(row).visible, "never hidden on the way across")
	await wait_process_frames(2)
	assert_true(_action_of(row).visible)


func test_a_guests_row_never_grows_a_button() -> void:
	var row: LobbyRosterRow = _row(_seat(LobbySeat.Kind.BOT))
	row.mouse_entered.emit()
	await wait_process_frames(2)
	assert_false(_action_of(row).visible)


func test_an_open_seat_offers_itself_when_pointed_at() -> void:
	var row: LobbyRosterRow = _row(_seat(LobbySeat.Kind.OPEN))
	assert_eq(_name_of(row), tr(&"SLOT_OPEN"))
	row.mouse_entered.emit()
	await wait_process_frames(2)
	assert_eq(_name_of(row), tr(&"LOBBY_TAKE_SPOT"))


func test_the_pads_x_presses_the_focused_rows_button() -> void:
	var row: LobbyRosterRow = _row(_seat(LobbySeat.Kind.BOT, LobbySeat.Action.REMOVE_BOT))
	watch_signals(row)
	var press := InputEventJoypadButton.new()
	press.button_index = JOY_BUTTON_X
	press.pressed = true
	row._input(press)
	assert_signal_not_emitted(row, "acted", "another row has the focus")
	row.grab_focus()
	row._input(press)
	assert_signal_emitted(row, "acted")


func test_the_away_rows_are_the_home_rows_mirrored() -> void:
	for mirrored: bool in [false, true]:
		var row: LobbyRosterRow = _row(_seat(LobbySeat.Kind.HUMAN), mirrored)
		await wait_process_frames(2)
		var stripe: Rect2 = (row.get("_stripe") as Control).get_global_rect()
		var lettering: Rect2 = (row.get("_name") as Control).get_global_rect()
		var bounds: Rect2 = row.get_global_rect()
		assert_eq(stripe.get_center().x > lettering.get_center().x, mirrored)
		assert_true(bounds.encloses(stripe), "the stripe stays on the row")
		assert_true(bounds.encloses(lettering), "the name stays on the row")


func test_a_row_says_when_it_is_pointed_at_once_each_way() -> void:
	var row: LobbyRosterRow = _row(_seat(LobbySeat.Kind.BOT, LobbySeat.Action.REMOVE_BOT))
	watch_signals(row)
	row.mouse_entered.emit()
	await wait_process_frames(2)
	row.mouse_exited.emit()
	_action_of(row).mouse_entered.emit()
	await wait_process_frames(2)
	assert_signal_emit_count(row, "pointed_changed", 1, "its own button is still the row")
	_action_of(row).mouse_exited.emit()
	await wait_process_frames(2)
	assert_signal_emit_count(row, "pointed_changed", 2)


# ── Columns ──────────────────────────────────────────────────────────────────

func _column(team_size: int) -> LobbyRosterColumn:
	var column := LobbyRosterColumn.new(0)
	add_child_autofree(column)
	var seats: Dictionary[int, LobbySeat] = {}
	for slot: int in team_size:
		seats[slot] = _seat(LobbySeat.Kind.BOT)
	column.show_club(0, "Club", "")
	column.show_seats(seats, team_size)
	return column


func test_a_column_shows_a_row_a_fielded_seat() -> void:
	for team_size: int in [3, 5]:
		var shown: int = 0
		for row: LobbyRosterRow in (_column(team_size).get("_rows") as Dictionary).values():
			shown += int(row.visible)
		assert_eq(shown, team_size)


func test_a_club_is_a_button_only_when_there_is_something_to_offer() -> void:
	var column: LobbyRosterColumn = _column(3)
	var club: Button = column.get("_club_btn") as Button
	assert_true(club.disabled)
	column.show_club(0, "Club", "Vote")
	assert_false(club.disabled)
	assert_eq(club.focus_mode, Control.FOCUS_ALL)


# ── The bar ──────────────────────────────────────────────────────────────────

func test_the_bar_offers_no_seat_in_full_stands() -> void:
	var bar := LobbyBar.new(false, false)
	add_child_autofree(bar)
	var spectate: Button = bar.get("_spectate_btn") as Button
	bar.show_spectators([] as Array[String], true, true)
	assert_true(spectate.visible and not spectate.disabled)
	bar.show_spectators(["Ana"] as Array[String], true, false)
	assert_true(spectate.disabled)
	bar.show_spectators(["Ana"] as Array[String], false, true)
	assert_false(spectate.visible)


func test_only_a_host_gets_the_visibility_picker() -> void:
	for is_host: bool in [false, true]:
		var bar := LobbyBar.new(is_host, is_host)
		add_child_autofree(bar)
		assert_eq(bar.visibility_picker != null, is_host)


# ── Popups ───────────────────────────────────────────────────────────────────

func test_escape_closes_the_settings_and_reaches_nothing_behind() -> void:
	var panel := LobbySettingsPanel.new(3, 240.0, true, GameRules.DEFAULT_RULE_SET, false)
	var popup := LobbySettingsPopup.new(panel, "note")
	add_child_autofree(popup)
	var background := Control.new()
	add_child_autofree(background)
	assert_false(popup.visible)
	popup.open(background)
	assert_true(popup.visible)
	popup._unhandled_input(_escape())
	assert_false(popup.visible)
	assert_true(get_viewport().is_input_handled())


func test_a_guest_sees_the_settings_and_cannot_change_them() -> void:
	var panel := LobbySettingsPanel.new(2, 600.0, true, GameRules.RuleSet.NHL, false)
	add_child_autofree(panel)
	for node: Node in panel.find_children("*", "Button", true, false):
		assert_true((node as Button).disabled)
	panel.apply_settings(1, 300.0, false, GameRules.RuleSet.OFF)
	for node: Node in panel.find_children("*", "Button", true, false):
		assert_true((node as Button).disabled, "still, after the host changed them")


func test_the_period_length_stops_at_both_ends() -> void:
	var panel := LobbySettingsPanel.new(3, 540.0, true, GameRules.DEFAULT_RULE_SET, true)
	add_child_autofree(panel)
	watch_signals(panel)
	var longer := panel.get("_longer") as Button
	longer.pressed.emit()
	assert_eq(get_signal_parameters(panel, "settings_changed")[1], 600.0)
	assert_true(longer.disabled)
	assert_false((panel.get("_shorter") as Button).disabled)


func test_picking_a_club_closes_the_picker_and_reports_it() -> void:
	var popup := ClubPickerPopup.new()
	add_child_autofree(popup)
	watch_signals(popup)
	popup.open("Vote", "", 0, null)
	(popup.get("_grid") as ClubGrid).button(3).pressed.emit()
	assert_signal_emitted_with_parameters(popup, "picked", [3])
	assert_false(popup.visible)
