class_name ReplayTransport
extends PanelContainer

# The bar across the foot of the replay viewer: the timeline over the playback
# buttons, with the camera on the left and the speed on the right. It fades off
# while the replay plays and nobody touches the mouse. Nothing on it takes
# focus: the keys and the pad belong to playback.

signal menu_pressed
signal box_score_pressed
signal save_goal_pressed
signal hide_pressed

const SPEEDS: Array[float] = [0.25, 0.5, 1.0, 2.0, 4.0]
const STEP_S: float = 1.0
const LONG_STEP_S: float = 5.0

const _SPEED_LABELS: Array[String] = ["¼×", "½×", "1×", "2×", "4×"]
const _NORMAL_SPEED: int = 2
# A goal is watched from this long before it.
const _GOAL_LEAD_S: float = 6.0
# Going back just after landing on a play goes to the one before it.
const _GOAL_GRACE_S: float = 2.0
const _MARGIN_PX: int = 40
const _BUTTON_PX: float = 46.0
const _PLAY_PX: float = 58.0
const _CAMERA_PX: float = 400.0
const _SPEED_PX: float = 270.0
const _HIGHLIGHTS := Vector2(118.0, 38.0)
const _IDLE_S: float = 3.0
const _FADE_S: float = 0.3
const _CAMERA_KEYS: Array[StringName] = [&"REPLAY_CAMERA_BROADCAST", &"REPLAY_CAMERA_CHASE",
	&"REPLAY_CAMERA_POV", &"REPLAY_CAMERA_FREE"]

var _driver: FileReplayDriver = null
var _director: CameraDirector = null
# Skater -> display name.
var _name_of: Callable = Callable()
var _timeline: ReplayTimeline = null
var _play: ReplayTransportButton = null
var _time: Label = null
var _speed: PickStrip = null
var _speed_index: int = _NORMAL_SPEED
var _camera: PickStrip = null
var _followed: Label = null
var _follow_row: Control = null
var _hints: Label = null
var _shown_mode: int = -1
var _idle_s: float = 0.0
var _fade: Tween = null
var _faded: bool = false
var _offers_goals: bool = false
# Null when the recording has no highlights.
var _reel: ReplayHighlightReel = null
var _highlights: Button = null


# `offers_goals`: there are goals here to save as GIFs.
func _init(driver: FileReplayDriver, director: CameraDirector, name_of: Callable,
		offers_goals: bool = false, reel: ReplayHighlightReel = null) -> void:
	_reel = reel
	_offers_goals = offers_goals
	_driver = driver
	_director = director
	_name_of = name_of
	var ground := StyleBoxFlat.new()
	ground.bg_color = Color(MenuStyle.BROADCAST_BG, 0.94)
	ground.border_color = MenuStyle.BROADCAST_BORDER_T
	ground.border_width_top = 1
	ground.content_margin_left = _MARGIN_PX
	ground.content_margin_right = _MARGIN_PX
	ground.content_margin_top = 14.0
	ground.content_margin_bottom = 12.0
	add_theme_stylebox_override(&"panel", ground)
	theme = MenuStyle.ui_theme()
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override(&"separation", 8)
	add_child(rows)
	_timeline = ReplayTimeline.new()
	_timeline.scrubbed.connect(_driver.seek_drag)
	_timeline.scrub_ended.connect(_driver.commit_drag)
	_timeline.goal_pressed.connect(func(ts: float) -> void: _driver.seek(_goal_lead_in(ts)))
	_timeline.highlight_pressed.connect(func(h: Highlight) -> void: _driver.seek(h.from_ts))
	rows.add_child(_timeline)
	if _reel != null:
		_timeline.show_highlights(_reel.highlights(), _reel.credits())

	# Three equal thirds, so the play button stays on the screen's middle.
	var controls := HBoxContainer.new()
	controls.add_theme_constant_override(&"separation", 0)
	rows.add_child(controls)
	controls.add_child(_third(_build_camera(), BoxContainer.ALIGNMENT_BEGIN))
	controls.add_child(_third(_build_playback(), BoxContainer.ALIGNMENT_CENTER))
	controls.add_child(_third(_build_right(), BoxContainer.ALIGNMENT_END))
	_hints = LobbyRosterRow.label(13, MenuStyle.TEXT_MUTED, MenuStyle.UI_FONT)
	_hints.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rows.add_child(_hints)
	_refresh_hints(InputDeviceTracker.is_gamepad_active())
	InputDeviceTracker.device_changed.connect(_refresh_hints)


func timeline() -> ReplayTimeline:
	return _timeline


func step_speed(direction: int) -> void:
	var index: int = clampi(_speed_index + direction, 0, SPEEDS.size() - 1)
	_speed.select(index)
	_set_speed(index)


# The next goal, or the next highlight while only those play; back one with
# `direction` -1.
func go_to_play(direction: int) -> void:
	var starts: Array[float] = []
	if _is_on_highlights():
		starts = _reel.starts()
	else:
		for ts: float in _timeline.goal_times():
			starts.append(_goal_lead_in(ts))
	var target: float = step(starts, _driver.get_virtual_clock(), direction)
	if target >= 0.0:
		_driver.seek(target)


func _is_on_highlights() -> bool:
	return _reel != null and _reel.is_on()


func _goal_lead_in(ts: float) -> float:
	var start: float = maxf(ts - _GOAL_LEAD_S, 0.0)
	return _reel.start_of(ts, start) if _is_on_highlights() else start


# The first of `starts` after `clock`, or with `direction` -1 the last before it;
# -1.0 when there is none that way.
static func step(starts: Array[float], clock: float, direction: int) -> float:
	var found: float = -1.0
	for start: float in starts:
		if direction > 0 and start > clock + 0.1:
			return start
		if direction < 0 and start < clock - _GOAL_GRACE_S:
			found = start
	return found


# Brings the bar back and starts its idle count again.
func wake() -> void:
	_idle_s = 0.0
	_set_faded(false)


func _process(delta: float) -> void:
	_timeline.show_clock(_driver.get_virtual_clock())
	_play.set_mark(ReplayTransportButton.Mark.PLAY if _driver.is_paused()
			else ReplayTransportButton.Mark.PAUSE)
	_time.text = tr(&"REPLAY_TIME") % [
			HudChrome.format_clock(floorf(_driver.get_virtual_clock() - _driver.get_start_ts())),
			HudChrome.format_clock(floorf(_driver.get_duration()))]
	_refresh_camera()
	var in_use: bool = _driver.is_paused() or _timeline.is_scrubbing() \
			or (not _faded and get_global_rect().has_point(get_global_mouse_position()))
	_idle_s = 0.0 if in_use else _idle_s + delta
	_set_faded(_idle_s >= _IDLE_S)


func _set_faded(faded: bool) -> void:
	if faded == _faded:
		return
	_faded = faded
	if _fade != null:
		_fade.kill()
	_fade = create_tween()
	_fade.tween_property(self, "modulate:a", 0.0 if faded else 1.0, _FADE_S)


func _refresh_camera() -> void:
	var mode: int = _director.mode()
	if mode != _shown_mode:
		_shown_mode = mode
		_camera.select(mode)
	_follow_row.modulate.a = 1.0 if _director.is_following() else 0.0
	var target: Skater = _director.current_target()
	_followed.text = str(_name_of.call(target)) if target != null else ""


func _build_camera() -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 12)
	var titles: Array[String] = []
	for key: StringName in _CAMERA_KEYS:
		titles.append(tr(key))
	_camera = _strip(titles, _CAMERA_PX)
	_camera.picked.connect(func(index: int) -> void:
		_director.show_mode(index as CameraDirector.Mode)
		# A mode with nobody to follow leaves the camera where it was.
		_shown_mode = -1)
	row.add_child(_camera)
	var follow := HBoxContainer.new()
	follow.add_theme_constant_override(&"separation", 4)
	_follow_row = follow
	row.add_child(follow)
	follow.add_child(_follow_button("‹", -1))
	_followed = LobbyRosterRow.label(17, MenuStyle.BROADCAST_CREAM, MenuStyle.NAME_FONT)
	_followed.custom_minimum_size.x = 100.0
	_followed.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_followed.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	follow.add_child(_followed)
	follow.add_child(_follow_button("›", 1))
	return row


func _follow_button(text: String, direction: int) -> Button:
	var btn: Button = _text_button(text)
	btn.custom_minimum_size.x = 32.0
	btn.pressed.connect(func() -> void: _director.cycle_chase_target(direction))
	return btn


func _build_playback() -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 8)
	if _reel != null:
		# As wide as the switch at the other end, for the play button's sake.
		var balance := Control.new()
		balance.custom_minimum_size.x = _HIGHLIGHTS.x
		row.add_child(balance)
	row.add_child(_mark_button(ReplayTransportButton.Mark.LAST_GOAL, &"REPLAY_LAST_GOAL",
			go_to_play.bind(-1)))
	row.add_child(_mark_button(ReplayTransportButton.Mark.BACK, &"REPLAY_BACK",
			func() -> void: _driver.step_seconds(-LONG_STEP_S)))
	_play = ReplayTransportButton.new(ReplayTransportButton.Mark.PLAY, _PLAY_PX, true)
	_play.pressed.connect(func() -> void: _driver.toggle_pause())
	row.add_child(_play)
	row.add_child(_mark_button(ReplayTransportButton.Mark.FORWARD, &"REPLAY_FORWARD",
			func() -> void: _driver.step_seconds(LONG_STEP_S)))
	row.add_child(_mark_button(ReplayTransportButton.Mark.NEXT_GOAL, &"REPLAY_NEXT_GOAL",
			go_to_play.bind(1)))
	if _reel != null:
		_highlights = Button.new()
		_highlights.text = tr(&"REPLAY_HIGHLIGHTS")
		_highlights.tooltip_text = tr(&"REPLAY_HIGHLIGHTS_TIP")
		_highlights.custom_minimum_size = _HIGHLIGHTS
		_highlights.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_highlights.focus_mode = Control.FOCUS_NONE
		_highlights.add_theme_font_override(&"font", MenuStyle.name_font_spaced())
		_highlights.add_theme_font_size_override(&"font_size", 15)
		_highlights.pressed.connect(func() -> void: _reel.set_on(not _reel.is_on()))
		SoundManager.wire_button(_highlights)
		row.add_child(_highlights)
		_reel.switched.connect(_show_reel)
		_show_reel(_reel.is_on())
	return row


func _show_reel(on: bool) -> void:
	PickStrip.dress(_highlights, on)
	_timeline.light_highlights(on)


func _mark_button(mark: ReplayTransportButton.Mark, tip: StringName,
		handler: Callable) -> ReplayTransportButton:
	var btn := ReplayTransportButton.new(mark, _BUTTON_PX)
	btn.tooltip_text = tr(tip)
	btn.pressed.connect(handler)
	return btn


func _build_right() -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 12)
	_time = LobbyRosterRow.label(20, MenuStyle.BROADCAST_CREAM, MenuStyle.DISPLAY_FONT)
	_time.custom_minimum_size.x = 116.0
	_time.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(_time)
	_speed = _strip(_SPEED_LABELS, _SPEED_PX)
	_speed.select(_NORMAL_SPEED)
	_speed.picked.connect(_set_speed)
	row.add_child(_speed)
	var more := HBoxContainer.new()
	more.add_theme_constant_override(&"separation", 2)
	row.add_child(more)
	if _offers_goals:
		var save: Button = _text_button(tr(&"REPLAY_GIF"))
		save.tooltip_text = tr(&"GAME_OVER_SAVE_GOAL")
		save.pressed.connect(save_goal_pressed.emit)
		more.add_child(save)
	for entry: Array in [[&"REPLAY_STATS", box_score_pressed], [&"REPLAY_HIDE", hide_pressed],
			[&"REPLAY_MENU", menu_pressed]]:
		var btn: Button = _text_button(tr(entry[0] as StringName))
		btn.pressed.connect((entry[1] as Signal).emit)
		more.add_child(btn)
	return row


func _set_speed(index: int) -> void:
	_speed_index = index
	_driver.playback_speed = SPEEDS[index]


func _refresh_hints(is_gamepad: bool) -> void:
	if not is_gamepad:
		_hints.text = tr(&"REPLAY_KEY_HINTS")
		if _offers_goals:
			_hints.text += tr(&"REPLAY_KEY_HINT_GIF")
		if _reel != null:
			_hints.text += tr(&"REPLAY_KEY_HINT_HIGHLIGHTS")
		return
	_hints.text = tr(&"REPLAY_PAD_HINTS") % [ControllerGlyphs.joy_label(JOY_BUTTON_A),
			ControllerGlyphs.joy_label(JOY_BUTTON_LEFT_SHOULDER),
			ControllerGlyphs.joy_label(JOY_BUTTON_RIGHT_SHOULDER),
			ControllerGlyphs.joy_label(JOY_BUTTON_Y), ControllerGlyphs.joy_label(JOY_BUTTON_X),
			ControllerGlyphs.joy_label(JOY_BUTTON_BACK), ControllerGlyphs.joy_label(JOY_BUTTON_START)]


static func _strip(titles: Array[String], width_px: float) -> PickStrip:
	var strip := PickStrip.new(titles, width_px)
	for i: int in titles.size():
		strip.segment(i).focus_mode = Control.FOCUS_NONE
	return strip


static func _text_button(text: String) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.flat = true
	btn.focus_mode = Control.FOCUS_NONE
	btn.add_theme_font_override(&"font", MenuStyle.name_font_spaced())
	btn.add_theme_font_size_override(&"font_size", 16)
	btn.add_theme_color_override(&"font_color", MenuStyle.TEXT_DIM)
	btn.add_theme_color_override(&"font_hover_color", MenuStyle.TEAL_HOVER)
	SoundManager.wire_button(btn)
	return btn


static func _third(content: Control, side: BoxContainer.AlignmentMode) -> HBoxContainer:
	var third := HBoxContainer.new()
	third.alignment = side
	third.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	third.size_flags_stretch_ratio = 1.0
	content.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	third.add_child(content)
	return third
