extends GutTest

# A client sees no rink until there is a game on it: not the empty scene while
# the host loads, nor his skater stood on the dot before the opening intro
# places him at his bench.

var _saved_machine: GameStateMachine = null
var _screen: ArrivalScreen = null


func before_each() -> void:
	_saved_machine = GameManager.get("_state_machine")
	GameManager.set("_state_machine", null)
	_screen = ArrivalScreen.new()
	add_child(_screen)
	_screen.set_process(false)


func after_each() -> void:
	GameManager.set("_state_machine", _saved_machine)
	if is_instance_valid(_screen):
		_screen.free()


func _seat_him(phase: GamePhase.Phase) -> void:
	var machine := GameStateMachine.new()
	machine.current_phase = phase
	GameManager.set("_state_machine", machine)


# As GameManager's handler leaves things: the phase is read out of the snapshot
# before this screen hears of it.
func _snapshot() -> void:
	_screen.call("_on_snapshot", PackedByteArray())


func test_it_waits_for_the_host_however_long_he_takes() -> void:
	for _i: int in 600:
		_screen._process(0.05)
	assert_true(_screen.visible, "nobody seated: there is only an empty rink to see")


func test_the_opening_faceoff_lifts_it_and_the_snapshot_before_it_does_not() -> void:
	_seat_him(GamePhase.Phase.FACEOFF_PREP)
	_snapshot()
	assert_true(_screen.visible, "his skater has not been sent to the bench yet")
	GameManager.faceoff_prep_announced.emit()
	assert_false(_screen.visible)


func test_a_game_under_way_is_shown_at_once() -> void:
	_seat_him(GamePhase.Phase.PLAYING)
	_snapshot()
	assert_false(_screen.visible)


func test_a_paused_game_is_shown() -> void:
	_seat_him(GamePhase.Phase.PLAYING)
	GameManager.match_pause_changed.emit(true)
	assert_false(_screen.visible)


func test_a_host_who_says_nothing_is_not_waited_on_for_ever() -> void:
	_seat_him(GamePhase.Phase.PLAYING)
	_screen._process(20.0)
	assert_true(_screen.visible, "the long frame that built the world is not waiting")
	for _i: int in ceili(ArrivalScreen.LONGEST_S / 0.05) + 1:
		_screen._process(0.05)
	assert_false(_screen.visible)


func test_losing_the_host_clears_the_way_for_what_says_so() -> void:
	NetworkManager.disconnected_from_server.disconnect(GameManager.on_scene_exit)
	NetworkManager.disconnected_from_server.emit()
	NetworkManager.disconnected_from_server.connect(GameManager.on_scene_exit)
	assert_false(_screen.visible)
