extends GutTest

# The free-play menu: one item lit at a time, every popup over it walls the pad
# off the rows, and Escape closes what is on top before it closes the menu.

var _menu: SideMenu = null


func before_each() -> void:
	_menu = SideMenu.new()
	add_child_autofree(_menu)
	_menu.open()


func _items() -> Array[SideMenuItem]:
	return _menu.get("_items")


func _lit() -> SideMenuItem:
	return _menu.get("_lit") as SideMenuItem


func _is_walled() -> bool:
	return _menu.focus_root().focus_behavior_recursive == Control.FOCUS_BEHAVIOR_DISABLED


func _press_escape() -> void:
	var event := InputEventAction.new()
	event.action = &"ui_cancel"
	event.pressed = true
	get_viewport().push_input(event)


func _plates(popup: CanvasLayer) -> Array[Node]:
	return (popup.get("_rows") as VBoxContainer).get_children()


func test_lighting_an_item_puts_out_the_one_before_it() -> void:
	_items()[1].mouse_entered.emit()
	assert_eq(_lit(), _items()[1])
	_items()[3].focus_entered.emit()
	assert_eq(_lit(), _items()[3])
	_items()[1].mouse_exited.emit()
	assert_eq(_lit(), _items()[3], "leaving an item that is already out changes nothing")
	_items()[3].mouse_exited.emit()
	assert_null(_lit())


func test_a_lit_row_fills_and_an_unlit_one_empties() -> void:
	var bar: ColorRect = _items()[1].get("_bar") as ColorRect
	_items()[1].mouse_entered.emit()
	await wait_seconds(0.3)
	assert_almost_eq(bar.anchor_right, 1.0, 0.001)
	_items()[1].mouse_exited.emit()
	await wait_seconds(0.3)
	assert_almost_eq(bar.anchor_right, 0.0, 0.001)


func test_the_panel_ends_its_slide_at_the_edge() -> void:
	await wait_seconds(0.4)
	assert_almost_eq(_menu.focus_root().offset_right, 0.0, 0.01)


func test_escape_closes_each_popup_before_the_menu() -> void:
	for handler: String in ["_on_play_pressed", "_on_tutorial_pressed", "_on_drills_pressed",
			"_on_career_pressed", "_on_trophy_case_pressed", "_on_options_pressed",
			"_on_exit_pressed", "_on_tournament_new_pressed"]:
		_menu.call(handler)
		assert_true(_is_walled(), "%s leaves the rows reachable" % handler)
		_press_escape()
		assert_false(_menu.call("_is_covered"), "%s's popup stayed up" % handler)
		assert_false(_is_walled(), "%s left the rows walled off" % handler)
		assert_true(_menu.visible, "%s took the menu down with it" % handler)
	_press_escape()
	assert_false(_menu.visible)


func test_closing_the_menu_takes_its_popups_down() -> void:
	_menu.call("_on_drills_pressed")
	_menu.close()
	assert_false(_menu.call("_is_covered"))


func test_practice_lists_every_tutorial_and_drill() -> void:
	var popup: PracticePopup = _menu.get("_practice") as PracticePopup
	popup.open_tutorials(null)
	assert_eq(_plates(popup).size(), TutorialRegistry.ALL_IDS.size())
	popup.close()
	popup.open_drills(null)
	assert_eq(_plates(popup).size(), DrillRegistry.ALL_IDS.size())


func test_picking_a_drill_closes_the_list_and_names_it() -> void:
	var popup := PracticePopup.new()
	add_child_autofree(popup)
	watch_signals(popup)
	popup.open_drills(null)
	(_plates(popup)[1] as Button).pressed.emit()
	assert_false(popup.visible)
	assert_signal_emitted_with_parameters(popup, "drill_picked", [DrillRegistry.ALL_IDS[1]])


func test_the_card_shows_the_player() -> void:
	var card := SideMenuPlayerCard.new()
	add_child_autofree(card)
	var draft := PlayerDraft.new()
	draft.player_name = "Bouchard"
	draft.jersey_number = 12
	card.show_player(draft)
	assert_eq((card.get("_name") as Label).text, "BOUCHARD")
	assert_eq((card.get("_number") as Label).text, "12")


func test_joining_an_open_game_closes_the_popup_and_says_which() -> void:
	var popup: PlayPopup = PlayPopup.new()
	add_child_autofree(popup)
	watch_signals(popup)
	popup.open(null)
	popup.call("_on_lobby_list", [{"name": "Rink", "members": 2, "max": 6, "lobby_id": 77}])
	((popup.get("_list_box") as VBoxContainer).get_child(0) as Button).pressed.emit()
	assert_false(popup.visible)
	assert_signal_emitted_with_parameters(popup, "join_pressed", [77])
