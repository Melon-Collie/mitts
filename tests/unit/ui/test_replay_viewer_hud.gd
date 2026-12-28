extends GutTest

# The replay viewer's screen: which play the G key goes to, what Escape takes
# down first, and that leaving goes back to the list the replay came from.

const _STARTS: Array[float] = [24.0, 54.0, 194.0]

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


func test_the_play_keys_walk_the_plays_in_order() -> void:
	assert_eq(ReplayTransport.step(_STARTS, 0.0, 1), 24.0)
	assert_eq(ReplayTransport.step(_STARTS, 24.0, 1), 54.0)
	assert_eq(ReplayTransport.step(_STARTS, 54.0, -1), 24.0, "just landed on one, the one before")
	assert_eq(ReplayTransport.step(_STARTS, 60.0, -1), 54.0, "well into one, its own start")
	assert_eq(ReplayTransport.step(_STARTS, 250.0, 1), -1.0, "none after the last")
	assert_eq(ReplayTransport.step(_STARTS, 24.0, -1), -1.0, "none before the first")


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
	var saver := ReplayHighlightSaver.new()
	add_child_autofree(saver)
	saver.setup(driver, WorldStateCodec.new(), {}, null, [], [{}, {}],
			driver.find_highlights([]), {} as Dictionary[int, String])
	var director := CameraDirector.new()
	add_child_autofree(director)
	director.setup(func() -> Vector3: return Vector3.ZERO, func() -> Array[Skater]: return [])
	var hud := ReplayViewerHUD.new()
	add_child_autofree(hud)
	hud.setup(driver, director, [0, 1] as Array[int], 3, func() -> Dictionary: return {},
			func() -> Array: return [[0, 0, 0], [0, 0, 0]], saver)
	return hud


func test_a_replay_with_no_highlights_offers_none_to_save() -> void:
	assert_null(_hud_saving(0).get("_gif_picker"))


func test_escape_closes_the_gif_list_and_not_the_viewer_under_them() -> void:
	if not GifExporter.is_available():
		pending("the GIF encoder is not built here")
		return
	_hud.queue_free()
	await wait_process_frames(1)
	var hud: ReplayViewerHUD = _hud_saving(2)
	hud.call("_open_gif_picker")
	var picker: HighlightGifPicker = hud.get("_gif_picker") as HighlightGifPicker
	assert_true(picker.visible)
	_press_escape()
	assert_false(picker.visible)
	assert_false((hud.get("_menu") as ReplayMenu).visible)


# A viewer over a save at 10 s and a hit at 40 s.
func _hud_with_highlights() -> ReplayViewerHUD:
	var reel := ReplayHighlightReel.new()
	add_child_autofree(reel)
	var plays: Array[Highlight] = [Highlight.save(10.0, 0, 2, 0.5),
			Highlight.hit(40.0, 1, 3, 2, 8.0, true)]
	reel.setup(_driver, plays, {2: "Cobb", 3: "Dahl"}, [{}, {}])
	var director := CameraDirector.new()
	add_child_autofree(director)
	director.setup(func() -> Vector3: return Vector3.ZERO, func() -> Array[Skater]: return [])
	var hud := ReplayViewerHUD.new()
	add_child_autofree(hud)
	hud.setup(_driver, director, [0, 1] as Array[int], 3, func() -> Dictionary: return {},
			func() -> Array: return [[0, 0, 0], [0, 0, 0]], null, reel)
	return hud


func test_the_highlights_switch_from_the_bar_the_key_and_the_menu() -> void:
	_hud.queue_free()
	await wait_process_frames(1)
	var hud: ReplayViewerHUD = _hud_with_highlights()
	var reel: ReplayHighlightReel = hud.get("_reel") as ReplayHighlightReel
	var transport: ReplayTransport = hud.get("_transport") as ReplayTransport
	(transport.get("_highlights") as Button).pressed.emit()
	assert_true(reel.is_on())
	var key := InputEventKey.new()
	key.keycode = KEY_L
	key.pressed = true
	get_viewport().push_input(key)
	assert_false(reel.is_on())
	(hud.get("_menu") as ReplayMenu).highlights_pressed.emit()
	assert_true(reel.is_on())


func test_a_highlight_says_who_did_it_to_whom() -> void:
	var reel: ReplayHighlightReel = _hud_with_highlights().get("_reel") as ReplayHighlightReel
	var lines: Array[String] = reel.credits()
	assert_string_contains(lines[0], GameManager.GOALIE_NAMES[0])
	assert_string_contains(lines[0], "Cobb")
	assert_string_contains(lines[1], "Dahl")


func test_a_replay_with_no_highlights_has_no_switch() -> void:
	assert_null((_hud.get("_transport") as ReplayTransport).get("_highlights"))
	assert_null(_hud.get("_reel"))
