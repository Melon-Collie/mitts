class_name ReplayMenu
extends EdgeMenu

# The pause menu of the replay viewer: the score where the replay stands, and the
# ways back out of it.

signal start_over_pressed
signal box_score_pressed
signal save_gif_pressed
# Between the highlights alone and the full game.
signal highlights_pressed
signal replays_pressed
signal free_play_pressed

var _score: PauseScoreCard = null
var _options_panel: OptionsPanel = null
var _exit_confirm: ConfirmDialog = null
var _offers_gifs: bool = false
var _offers_highlights: bool = false
var _back_key: StringName = &""
var _highlights: SideMenuRow = null


# `offers_gifs`: there are plays here to save as GIFs. `offers_highlights`: there
# are highlights to play. `back_key` names where the replay was opened from.
func _init(offers_gifs: bool = false, offers_highlights: bool = false,
		back_key: StringName = &"REPLAY_BACK_TO_REPLAYS") -> void:
	super()
	_offers_gifs = offers_gifs
	_offers_highlights = offers_highlights
	_back_key = back_key


func _ready() -> void:
	_add_dim()
	_score = PauseScoreCard.new()
	_column.add_child(_score)
	_add_gap(22.0)
	_add_row(tr(&"PAUSE_MENU_RESUME"), SideMenuRow.Rank.LEAD, close)
	_add_gap(6.0)
	_add_row(tr(&"REPLAY_START_OVER"), SideMenuRow.Rank.MAIN, _leave_for.bind(start_over_pressed))
	_add_row(tr(&"REPLAY_BOX_SCORE"), SideMenuRow.Rank.MAIN, _leave_for.bind(box_score_pressed))
	if _offers_highlights:
		_highlights = _add_row(tr(&"REPLAY_HIGHLIGHTS"), SideMenuRow.Rank.MAIN,
				_leave_for.bind(highlights_pressed))
	if _offers_gifs:
		_add_row(tr(&"GAME_OVER_SAVE_GIF"), SideMenuRow.Rank.MAIN,
				_leave_for.bind(save_gif_pressed))
	_add_row(tr(_back_key), SideMenuRow.Rank.MAIN, replays_pressed.emit)
	_add_spacer()
	_options_panel = _add_options()
	_add_row(tr(&"MENU_OPTIONS"), SideMenuRow.Rank.SMALL, func() -> void: _options_panel.open())
	_add_row(tr(&"GAME_OVER_RETURN_FREE_PLAY"), SideMenuRow.Rank.SMALL, free_play_pressed.emit)
	_add_row(tr(&"GAME_OVER_EXIT"), SideMenuRow.Rank.SMALL, func() -> void:
		_exit_confirm.open(tr(&"CONFIRM_EXIT_GAME"), tr(&"GAME_OVER_EXIT"), _panel))
	_add_gap(14.0)
	_add_footer()
	_exit_confirm = ConfirmDialog.new()
	_exit_confirm.confirmed.connect(func() -> void: get_tree().quit())
	add_child(_exit_confirm)


# Options and the question close themselves on ui_cancel.
func _unhandled_input(event: InputEvent) -> void:
	if not visible or not event.is_action_pressed(&"ui_cancel") \
			or _options_panel.visible or _exit_confirm.visible:
		return
	close()
	get_viewport().set_input_as_handled()


# `at` is the game clock the replay stands on.
func open(clubs: Array[int], home: int, away: int, at: String,
		on_highlights: bool = false) -> void:
	if visible:
		return
	_wear(PlayerDraft.from_prefs().color_slot)
	if _highlights != null:
		_highlights.set_title(tr(&"REPLAY_FULL_GAME" if on_highlights else &"REPLAY_HIGHLIGHTS"))
	_score.show_clubs(clubs[0], clubs[1])
	_score.show_score(home, away)
	_score.show_status(at, false)
	_set_open(true)
	ControllerNav.grab_focus(_items[0])


func close() -> void:
	if not visible:
		return
	_options_panel.close()
	_exit_confirm.visible = false
	_set_open(false)


func _leave_for(pressed: Signal) -> void:
	close()
	pressed.emit()
