class_name LeavePopup
extends MenuModal

# The ways out of a match.

signal lobby_picked
signal free_play_picked
signal exit_picked

const _WIDTH: float = 560.0

var _plates: MenuPlateList = null


func _init() -> void:
	super()
	layer = 21
	_close_on_outside_click()
	_plates = MenuPlateList.new()
	_plates.custom_minimum_size.x = _WIDTH
	_body.add_child(_plates)


func open(background: Control) -> void:
	_title.text = tr(&"PAUSE_MENU_LEAVE")
	_plates.clear()
	# The host's alone: it moves the whole group, which anyone else does by the
	# vote at the end of the game (RematchVoteRules). Free play, the tutorial, the
	# drills and a standard game have no lobby to go back to.
	if NetworkManager.is_host and not NetworkManager.is_free_play_mode \
			and not NetworkManager.is_drill_mode() and not NetworkManager.is_standard_game:
		_add(&"GAME_OVER_RETURN_LOBBY", &"LEAVE_LOBBY_LINE", lobby_picked)
	var line: StringName = &"LEAVE_FREE_PLAY_LINE"
	if GameManager.party.leads_others():
		line = &"CONFIRM_PARTY_LEAVES" if GameManager.party.trip.is_open_game() \
				else &"LEAVE_FREE_PLAY_TOGETHER_LINE"
	_add(&"GAME_OVER_RETURN_FREE_PLAY", line, free_play_picked)
	_add(&"GAME_OVER_EXIT", &"LEAVE_EXIT_LINE", exit_picked)
	_show_over(background, _plates.get_child(0) as Control)


func _add(title: StringName, line: StringName, picked: Signal) -> void:
	var plate := MenuPlate.new("", tr(title), tr(line))
	plate.pressed.connect(picked.emit)
	_plates.add_plate(plate)
