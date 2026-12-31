class_name ReplayViewerHUD
extends CanvasLayer

# The replay viewer's screen: the broadcast scorebug and goal banner as a match
# shows them, fed from the recording, over the ReplayTransport. It owns the
# playback keys, the ReplayMenu, the box score and the plays to save as GIFs.

# Back to the career screen's games, where the replay was opened from.
signal replays_requested

# Under the scorebug, clear of it.
const _PENALTY_CARD_AT := Vector2(8.0, 96.0)
const _GOAL_BANNER_S: float = 4.0
const _AIRING_MARGIN_PX: float = 32.0

var _driver: FileReplayDriver = null
var _director: CameraDirector = null
var _clubs: Array[int] = [-1, -1]
var _inks: Array[Color] = [Color.WHITE, Color.WHITE]
var _players_provider: Callable = Callable()
# Everything the Hide button takes off.
var _chrome: Control = null
var _scorebug: HudScorebug = null
var _chyron: HudGoalChyron = null
var _goal_hold: Tween = null
var _penalty_card: ReplayPenaltyCard = null
# The viewer's ledger as of the playback clock; it refills this same object.
var _penalty_ledger: PenaltyLedger = null
var _penalty_team_size: int = GameRules.DEFAULT_TEAM_SIZE
var _peer_name: Callable = Callable()
var _transport: ReplayTransport = null
var _scoreboard: Scoreboard = null
var _menu: ReplayMenu = null
var _bug_dialog: BugReportDialog = null
var _saver: ReplayHighlightSaver = null
var _reel: ReplayHighlightReel = null
var _gif_picker: HighlightGifPicker = null
# Up while a play airs for its GIF, when everything else is down.
var _airing_note: PanelContainer = null
var _airing_label: Label = null
var _toasts: ToastStack = null
var _score: Array[int] = [0, 0]
var _period: int = 1
var _clock: float = 0.0
# Closing the menu leaves a replay that was already paused paused.
var _was_paused_before_menu: bool = false
# The same for the plays to save.
var _was_paused_before_picker: bool = false
# Whether the chrome was up as a play started airing.
var _chrome_before_airing: bool = true


# `players_provider` and `period_scores_provider` feed the box score, in the
# shapes GameManager's getters have. `reel` plays the highlights and `saver` saves
# them as GIFs, if there are any.
func setup(driver: FileReplayDriver, director: CameraDirector, clubs: Array[int],
		num_periods: int, players_provider: Callable, period_scores_provider: Callable,
		saver: ReplayHighlightSaver = null, reel: ReplayHighlightReel = null) -> void:
	_reel = reel if reel != null and reel.is_offered() else null
	_saver = saver if saver != null and saver.is_offered() else null
	_driver = driver
	_director = director
	_clubs = clubs
	_players_provider = players_provider
	var pair: Dictionary = TeamColorRegistry.get_score_ink_pair(clubs[0], clubs[1],
			MenuStyle.BROADCAST_BG)
	_inks = [pair.home, pair.away]
	layer = 10
	_build_chrome()
	# Its own layer, above this one and below the menu.
	_scoreboard = Scoreboard.new()
	_scoreboard.configure(clubs[0], clubs[1], num_periods, players_provider, period_scores_provider)
	add_child(_scoreboard)
	_build_menu()
	_toasts = ToastStack.new()
	add_child(_toasts)
	if _saver != null:
		_build_gif_saving()
	_driver.game_state_changed.connect(_on_game_state_changed)
	_driver.event_emitted.connect(_on_event)
	_driver.seeked.connect(_drop_goal)
	_driver.playback_ended.connect(_transport.wake)


# `peer_name` is peer id -> display name; `spans` is ReplayPenaltyTrack.spans.
func show_penalties(ledger: PenaltyLedger, team_size: int, peer_name: Callable,
		spans: Array[Dictionary]) -> void:
	_penalty_ledger = ledger
	_penalty_team_size = team_size
	_peer_name = peer_name
	_transport.timeline().show_power_plays(spans)


func say_no_highlights() -> void:
	_toasts.push(tr(&"REPLAY_NO_HIGHLIGHTS"), MenuStyle.BROADCAST_CREAM)


func _build_chrome() -> void:
	_chrome = Control.new()
	_chrome.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_chrome.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_chrome)
	_scorebug = HudScorebug.new()
	add_child(_scorebug)
	_scorebug.build(_chrome)
	_scorebug.show_clubs(_clubs[0], _clubs[1])
	# The recording holds no shot count.
	_scorebug.hide_shots()
	_penalty_card = ReplayPenaltyCard.new()
	_penalty_card.position = _PENALTY_CARD_AT
	_chrome.add_child(_penalty_card)

	var over_transport := Control.new()
	over_transport.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	over_transport.clip_contents = true
	over_transport.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_chrome.add_child(over_transport)
	_chyron = HudGoalChyron.new()
	add_child(_chyron)
	_chyron.build(over_transport)

	_transport = ReplayTransport.new(_driver, _director, _name_of, _saver != null, _reel)
	_transport.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_transport.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_transport.timeline().show_recording(_driver.get_start_ts(), _driver.get_duration(),
			_driver.get_events(), _clubs, _inks)
	_transport.resized.connect(func() -> void:
		over_transport.offset_bottom = -_transport.size.y)
	_transport.menu_pressed.connect(_open_menu)
	_transport.box_score_pressed.connect(_toggle_box_score)
	_transport.save_gif_pressed.connect(_open_gif_picker)
	_transport.hide_pressed.connect(_set_chrome_shown.bind(false))
	_chrome.add_child(_transport)


func _build_menu() -> void:
	_menu = ReplayMenu.new(_saver != null, _reel != null, &"REPLAY_BACK_TO_REPLAYS"
			if GameManager.tournament.season == null else &"REPLAY_BACK_TO_SEASON")
	_menu.closed.connect(_on_menu_closed)
	_menu.start_over_pressed.connect(func() -> void:
		_driver.seek(_driver.get_start_ts())
		_driver.play())
	_menu.box_score_pressed.connect(_toggle_box_score)
	_menu.save_gif_pressed.connect(_open_gif_picker)
	_menu.highlights_pressed.connect(func() -> void: _reel.set_on(not _reel.is_on()))
	_menu.replays_pressed.connect(replays_requested.emit)
	_menu.free_play_pressed.connect(GameManager.return_to_free_play)
	_menu.bug_report_requested.connect(func() -> void: _bug_dialog.open(_menu.focus_root()))
	add_child(_menu)
	_bug_dialog = BugReportDialog.new()
	add_child(_bug_dialog)


func _build_gif_saving() -> void:
	_gif_picker = HighlightGifPicker.new()
	_gif_picker.picked.connect(_on_gif_picked)
	_gif_picker.closed.connect(_on_gif_picker_closed)
	add_child(_gif_picker)
	_gif_picker.layer = layer + 1
	_airing_note = PanelContainer.new()
	_airing_note.add_theme_stylebox_override(&"panel", MenuStyle.broadcast_panel(16, 8))
	_airing_note.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_airing_note.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_airing_note.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_airing_note.offset_right = -_AIRING_MARGIN_PX
	_airing_note.offset_bottom = -_AIRING_MARGIN_PX
	_airing_note.hide()
	add_child(_airing_note)
	_airing_label = HudChrome.lbl("", 18, MenuStyle.BROADCAST_CREAM)
	_airing_label.add_theme_font_override(&"font", MenuStyle.UI_FONT)
	_airing_note.add_child(_airing_label)
	_saver.airing_changed.connect(_on_airing_changed)
	_saver.export_finished.connect(_on_export_finished)


func _process(_delta: float) -> void:
	if _penalty_ledger != null:
		_penalty_card.show_ledger(_penalty_ledger, _penalty_team_size, _inks, _peer_name)


# ── The recording ────────────────────────────────────────────────────────────

func _on_game_state_changed(state: Dictionary) -> void:
	_score = [int(state.get("score0", 0)), int(state.get("score1", 0))]
	_period = int(state.get("period", 1))
	_clock = float(state.get("time_remaining", 0.0))
	_scorebug.set_score(_score[0], _score[1])
	_scorebug.set_period(_period)
	_scorebug.show_clock(_clock)


func _on_event(event: Dictionary) -> void:
	if event.get("kind", "") != "goal":
		return
	var team: int = clampi(StatValue.whole(event.get("scoring_team_id")), 0, 1)
	var colors: Dictionary = TeamColorRegistry.get_ui_colors(_clubs[team], 0)
	_chyron.preload_goal(str(event.get("scorer", "")), str(event.get("assist1", "")),
			str(event.get("assist2", "")), colors["base"], colors["text"])
	_chyron.on_replay_started()
	_scorebug.celebrate_goal(team, _inks[team])
	if _goal_hold != null:
		_goal_hold.kill()
	_goal_hold = create_tween()
	_goal_hold.tween_interval(_GOAL_BANNER_S)
	_goal_hold.tween_callback(_chyron.hide_banner)


func _drop_goal() -> void:
	if _goal_hold != null:
		_goal_hold.kill()
	_chyron.hide_banner()


func _name_of(skater: Skater) -> String:
	for record: PlayerRecord in (_players_provider.call() as Dictionary).values():
		if record.skater == skater:
			return record.display_name()
	return ""


# ── Input ────────────────────────────────────────────────────────────────────

func _input(event: InputEvent) -> void:
	# Turning the free camera moves a captured mouse.
	if event is InputEventMouseMotion and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		_transport.wake()


func _unhandled_input(event: InputEvent) -> void:
	if _menu.visible or (_gif_picker != null and _gif_picker.visible):
		return
	if _airing_note != null and _airing_note.visible:
		if event.is_action_pressed(&"ui_cancel"):
			_saver.cancel()
			get_viewport().set_input_as_handled()
		return
	var handled: bool = false
	if event.is_action_pressed(&"ui_cancel"):
		_step_back()
		handled = true
	elif event is InputEventKey and event.is_pressed():
		handled = _on_key(event as InputEventKey)
	elif event is InputEventJoypadButton and event.is_pressed():
		handled = _on_pad((event as InputEventJoypadButton).button_index)
	if handled:
		_transport.wake()
		get_viewport().set_input_as_handled()


# Escape: the box score down, then what was hidden back, then the menu.
func _step_back() -> void:
	if _scoreboard.visible:
		_scoreboard.hide_board()
	elif not _chrome.visible:
		_set_chrome_shown(true)
	else:
		_open_menu()


func _on_key(key: InputEventKey) -> bool:
	# The arrows repeat while held, which scrubs; one tap of anything else is one.
	if key.echo and key.keycode != KEY_LEFT and key.keycode != KEY_RIGHT:
		return false
	var step: float = ReplayTransport.LONG_STEP_S if key.shift_pressed else ReplayTransport.STEP_S
	match key.keycode:
		KEY_TAB:
			_toggle_box_score()
		KEY_SPACE:
			_driver.toggle_pause()
		KEY_BRACKETLEFT:
			_transport.step_speed(-1)
		KEY_BRACKETRIGHT:
			_transport.step_speed(1)
		KEY_LEFT:
			_driver.step_seconds(-step)
		KEY_RIGHT:
			_driver.step_seconds(step)
		KEY_G:
			_transport.go_to_play(-1 if key.shift_pressed else 1)
		KEY_L:
			if _reel == null:
				return false
			_reel.set_on(not _reel.is_on())
		KEY_F:
			if _saver == null:
				return false
			_open_gif_picker()
		KEY_H:
			_set_chrome_shown(not _chrome.visible)
		KEY_COMMA, KEY_PERIOD:
			if not _driver.is_paused():
				return false
			_driver.step_frame(-1 if key.keycode == KEY_COMMA else 1)
		_:
			return false
	return true


func _on_pad(button: JoyButton) -> bool:
	match button:
		JOY_BUTTON_START:
			_open_menu()
		JOY_BUTTON_A:
			_driver.toggle_pause()
		JOY_BUTTON_X:
			_toggle_box_score()
		JOY_BUTTON_Y:
			_director.cycle_mode()
		JOY_BUTTON_BACK:
			_set_chrome_shown(not _chrome.visible)
		JOY_BUTTON_LEFT_SHOULDER:
			_transport.go_to_play(-1)
		JOY_BUTTON_RIGHT_SHOULDER:
			_transport.go_to_play(1)
		JOY_BUTTON_DPAD_LEFT:
			_driver.step_seconds(-ReplayTransport.LONG_STEP_S)
		JOY_BUTTON_DPAD_RIGHT:
			_driver.step_seconds(ReplayTransport.LONG_STEP_S)
		JOY_BUTTON_DPAD_UP:
			_director.cycle_chase_target(1)
		JOY_BUTTON_DPAD_DOWN:
			_director.cycle_chase_target(-1)
		_:
			return false
	return true


func _toggle_box_score() -> void:
	_scoreboard.toggle_board()


func _set_chrome_shown(shown: bool) -> void:
	_chrome.visible = shown


func _open_menu() -> void:
	_scoreboard.hide_board()
	_set_chrome_shown(true)
	_was_paused_before_menu = _driver.is_paused()
	_driver.pause()
	# The camera's keys are the arrows the menu is walked with.
	_director.set_process_unhandled_input(false)
	_menu.open(_clubs, _score[0], _score[1], tr(&"REPLAY_AT") % [
			HudChrome.period_ordinal(_period), HudChrome.format_clock(_clock)],
			_reel != null and _reel.is_on())


func _on_menu_closed() -> void:
	_director.set_process_unhandled_input(true)
	if not _was_paused_before_menu:
		_driver.play()


# ── Saving a GIF ────────────────────────────────────────────────────────────

func _open_gif_picker() -> void:
	_scoreboard.hide_board()
	_was_paused_before_picker = _driver.is_paused()
	_driver.pause()
	_director.set_process_unhandled_input(false)
	_gif_picker.present(_saver.credits(), _saver.can_save(), _clubs,
			tr(&"REPLAY_GIF_HINT"), _chrome)


func _on_gif_picker_closed() -> void:
	_director.set_process_unhandled_input(true)
	if not _was_paused_before_picker:
		_driver.play()


func _on_gif_picked(index: int) -> void:
	_gif_picker.close()
	if not _saver.save(index):
		_on_export_finished("", false)


# The cinematic has the screen and its own cameras.
func _on_airing_changed(airing: bool) -> void:
	if airing:
		_chrome_before_airing = _chrome.visible
	_set_chrome_shown(_chrome_before_airing and not airing)
	_director.process_mode = Node.PROCESS_MODE_DISABLED if airing else Node.PROCESS_MODE_INHERIT
	_airing_note.visible = airing
	_airing_label.text = tr(&"REPLAY_GIF_AIRING") % ControllerGlyphs.prompt(
			tr(&"KEY_ESC"), "[%s]" % ControllerGlyphs.joy_label(JOY_BUTTON_B))


func _on_export_finished(path: String, ok: bool) -> void:
	if ok:
		_toasts.push("%s  %s" % [tr(&"CLIP_SAVED"), path.get_file()], MenuStyle.BROADCAST_CREAM)
	else:
		_toasts.push(tr(&"CLIP_SAVE_FAILED"), HudChrome.WARN_AMBER)
