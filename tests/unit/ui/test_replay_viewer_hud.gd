extends GutTest

# The replay viewer's screen: which goal the goal keys go to, what Escape takes
# down first, and that leaving goes back to the list the replay came from.

const _GOALS: Array[float] = [30.0, 60.0, 200.0]

var _hud: ReplayViewerHUD = null
var _driver: FileReplayDriver = null


func before_each() -> void:
	_driver = FileReplayDriver.new()
	add_child_autofree(_driver)
	var director := CameraDirector.new()
	add_child_autofree(director)
	director.setup(func() -> Vector3: return Vector3.ZERO, func() -> Array[Skater]: return [])
	_hud = ReplayViewerHUD.new()
	add_child_autofree(_hud)
	_hud.setup(_driver, director, [0, 1] as Array[int], 3, func() -> Dictionary: return {},
			func() -> Array: return [[0, 0, 0], [0, 0, 0]])


func _press_escape() -> void:
	var event := InputEventAction.new()
	event.action = &"ui_cancel"
	event.pressed = true
	get_viewport().push_input(event)


func _menu() -> ReplayMenu:
	return _hud.get("_menu") as ReplayMenu


func test_the_goal_keys_walk_the_goals_in_order() -> void:
	var first: float = ReplayTransport.goal_start(_GOALS, 0.0, 1)
	assert_lt(first, _GOALS[0], "it starts before the goal")
	var second: float = ReplayTransport.goal_start(_GOALS, first, 1)
	assert_gt(second, first)
	assert_lt(second, _GOALS[1])
	assert_eq(ReplayTransport.goal_start(_GOALS, second, -1), first)
	assert_eq(ReplayTransport.goal_start(_GOALS, 250.0, 1), -1.0, "none after the last")
	assert_eq(ReplayTransport.goal_start(_GOALS, first, -1), -1.0, "none before the first")


func test_escape_steps_back_one_thing_at_a_time() -> void:
	var board: Scoreboard = _hud.get("_scoreboard") as Scoreboard
	var chrome: Control = _hud.get("_chrome") as Control
	board.show_board()
	chrome.hide()
	_press_escape()
	assert_false(board.visible)
	assert_false(chrome.visible)
	_press_escape()
	assert_true(chrome.visible, "what was hidden comes back")
	assert_false(_menu().visible)
	_press_escape()
	assert_true(_menu().visible)
	_press_escape()
	assert_false(_menu().visible)


func test_the_menu_leads_back_to_the_replays() -> void:
	watch_signals(_hud)
	_press_escape()
	_menu().replays_pressed.emit()
	assert_signal_emitted(_hud, "replays_requested")


func test_the_way_back_opens_the_games_and_only_once() -> void:
	NetworkManager.pending_watched_replay = "user://replays/none.mreplay"
	var side := SideMenu.new()
	add_child_autofree(side)
	var career: CareerStatsScreen = side.get("_career_screen") as CareerStatsScreen
	assert_true(career.visible)
	assert_eq(career.get("_active"), CareerStatsScreen.Tab.GAMES)
	assert_eq(NetworkManager.pending_watched_replay, "")


func _hud_saving(goals: int) -> ReplayViewerHUD:
	var entries: Array = []
	for i: int in goals:
		entries.append({"kind": ReplayFileWriter.KIND_EVENT, "host_ts": float(i),
				"payload": JSON.stringify({"kind": "goal", "scorer": "Cobb"}).to_utf8_buffer()})
	var driver := FileReplayDriver.new()
	add_child_autofree(driver)
	driver.setup(WorldStateCodec.new(), {}, null, [], entries)
	var saver := ReplayGoalSaver.new()
	add_child_autofree(saver)
	saver.setup(driver, WorldStateCodec.new(), {}, null, [], [{}, {}])
	var director := CameraDirector.new()
	add_child_autofree(director)
	director.setup(func() -> Vector3: return Vector3.ZERO, func() -> Array[Skater]: return [])
	var hud := ReplayViewerHUD.new()
	add_child_autofree(hud)
	hud.setup(driver, director, [0, 1] as Array[int], 3, func() -> Dictionary: return {},
			func() -> Array: return [[0, 0, 0], [0, 0, 0]], saver)
	return hud


func test_a_replay_with_no_goals_offers_none_to_save() -> void:
	assert_null(_hud_saving(0).get("_goal_picker"))


func test_escape_closes_the_goals_and_not_the_viewer_under_them() -> void:
	if not GifExporter.is_available():
		pending("the GIF encoder is not built here")
		return
	_hud.queue_free()
	await wait_process_frames(1)
	var hud: ReplayViewerHUD = _hud_saving(2)
	hud.call("_open_goal_picker")
	var picker: GoalGifPicker = hud.get("_goal_picker") as GoalGifPicker
	assert_true(picker.visible)
	_press_escape()
	assert_false(picker.visible)
	assert_false((hud.get("_menu") as ReplayMenu).visible)
