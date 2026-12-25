class_name ReplayTimeline
extends Control

# The recording from end to end: a bar cut at each period's end, the scoring
# club's crest over every goal, and the power plays along its foot. Pressing the
# bar scrubs; pressing a crest goes to that goal. Times are the recording's own.

signal scrubbed(ts: float)
signal scrub_ended
signal goal_pressed(ts: float)

const _HEIGHT_PX: float = 72.0
const _BAR_TOP: float = 36.0
const _BAR_PX: float = 12.0
const _CUT_PX: float = 4.0
const _POWER_PLAY_PX: float = 4.0
const _CREST_PX: float = 28.0
const _HEAD := Vector2(6.0, 26.0)
const _PERIOD_FONT_PX: int = 13
const _BUBBLE_GAP: float = 10.0
const _AHEAD := Color(1.0, 1.0, 1.0, 0.18)

var _start: float = 0.0
var _duration: float = 1.0
var _clock: float = 0.0
var _goals: Array[Dictionary] = []
# Where each period ends, the last one's end being the recording's.
var _period_ends: Array[float] = []
var _power_plays: Array[Dictionary] = []
var _clubs: Array[int] = [-1, -1]
var _inks: Array[Color] = [Color.WHITE, Color.WHITE]
var _crests: Array[ClubCrest] = []
var _scrubbing: bool = false
var _hover_x: float = -1.0
var _bubble: PanelContainer = null
var _bubble_label: Label = null


func _init() -> void:
	custom_minimum_size.y = _HEIGHT_PX
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_bubble = PanelContainer.new()
	_bubble.add_theme_stylebox_override(&"panel", MenuStyle.broadcast_panel(12, 6))
	_bubble.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bubble.visible = false
	_bubble_label = LobbyRosterRow.label(15, MenuStyle.BROADCAST_CREAM, MenuStyle.NAME_FONT)
	_bubble.add_child(_bubble_label)
	add_child(_bubble)
	mouse_exited.connect(func() -> void: _hover_x = -1.0)


# `events` is the driver's list, { host_ts, data } in order.
func show_recording(start: float, duration: float, events: Array[Dictionary],
		clubs: Array[int], inks: Array[Color]) -> void:
	_start = start
	_duration = maxf(duration, 0.001)
	_clubs = clubs
	_inks = inks
	for event: Dictionary in events:
		var data: Dictionary = event.data
		match str(data.get("kind", "")):
			"goal":
				_goals.append(event)
			ReplayCrowdTrack.PERIOD_END:
				_period_ends.append(event.host_ts)
	# The whistle that ends the last period leaves nothing after it to label.
	if _period_ends.is_empty() or _start + _duration - _period_ends[-1] > 1.0:
		_period_ends.append(_start + _duration)
	for goal: Dictionary in _goals:
		var crest := ClubCrest.new(_CREST_PX, _clubs[_team_of(goal)])
		_crests.append(crest)
		add_child(crest)
	_bubble.move_to_front()
	_place_crests()


# ReplayPenaltyTrack.spans.
func show_power_plays(spans: Array[Dictionary]) -> void:
	_power_plays = spans
	queue_redraw()


func goal_times() -> Array[float]:
	var times: Array[float] = []
	for goal: Dictionary in _goals:
		times.append(goal.host_ts)
	return times


func show_clock(ts: float) -> void:
	_clock = ts
	_refresh_bubble()
	queue_redraw()


func is_scrubbing() -> bool:
	return _scrubbing


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		_place_crests()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		_hover_x = (event as InputEventMouseMotion).position.x
		if _scrubbing:
			scrubbed.emit(_time_at(_hover_x))
		accept_event()
		return
	var button: InputEventMouseButton = event as InputEventMouseButton
	if button == null or button.button_index != MOUSE_BUTTON_LEFT:
		return
	accept_event()
	if not button.pressed:
		if _scrubbing:
			_scrubbing = false
			scrub_ended.emit()
		return
	var goal: int = _goal_at(button.position)
	if goal >= 0:
		goal_pressed.emit(float(_goals[goal].host_ts))
		return
	_scrubbing = true
	scrubbed.emit(_time_at(button.position.x))


func _draw() -> void:
	var from: float = _start
	for i: int in _period_ends.size():
		var x0: float = _x_of(from) + (_CUT_PX * 0.5 if i > 0 else 0.0)
		var x1: float = _x_of(_period_ends[i]) - _CUT_PX * 0.5
		draw_rect(Rect2(x0, _BAR_TOP, maxf(x1 - x0, 1.0), _BAR_PX), _AHEAD)
		var played: float = minf(_x_of(_clock), x1)
		if played > x0:
			draw_rect(Rect2(x0, _BAR_TOP, played - x0, _BAR_PX), MenuStyle.BROADCAST_CREAM)
		draw_string(MenuStyle.display_font_spaced(), Vector2(x0, _HEIGHT_PX - 4.0),
				HudChrome.period_ordinal(i + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, _PERIOD_FONT_PX,
				MenuStyle.TEXT_DIM)
		from = _period_ends[i]
	for span: Dictionary in _power_plays:
		var x0: float = _x_of(span.from)
		var team: int = span.team
		draw_rect(Rect2(x0, _BAR_TOP + _BAR_PX + 2.0, maxf(_x_of(span.to) - x0, 1.0), _POWER_PLAY_PX),
				MenuStyle.GOLD if team < 0 else _inks[team])
	for goal: Dictionary in _goals:
		draw_rect(Rect2(_x_of(goal.host_ts) - 1.0, _CREST_PX, 2.0, _BAR_TOP + _BAR_PX - _CREST_PX),
				_inks[_team_of(goal)])
	var head: float = _x_of(_clock)
	draw_rect(Rect2(head - _HEAD.x * 0.5, _BAR_TOP + (_BAR_PX - _HEAD.y) * 0.5, _HEAD.x, _HEAD.y),
			MenuStyle.TEAL)


func _place_crests() -> void:
	for i: int in _crests.size():
		_crests[i].position = Vector2(_x_of(_goals[i].host_ts) - _CREST_PX * 0.5, 0.0)
	queue_redraw()


# What is under the pointer: the goal, or the time a press would go to.
func _refresh_bubble() -> void:
	_bubble.visible = _hover_x >= 0.0
	if not _bubble.visible:
		return
	var goal: int = _goal_at(get_local_mouse_position()) if not _scrubbing else -1
	var at: float = _hover_x
	if goal >= 0:
		at = _x_of(_goals[goal].host_ts)
		var data: Dictionary = _goals[goal].data
		_bubble_label.text = tr(&"REPLAY_GOAL_AT") % [str(data.get("scorer", "")),
				StatValue.whole(data.get("score1")), StatValue.whole(data.get("score0"))]
	else:
		_bubble_label.text = HudChrome.format_clock(floorf(_time_at(at) - _start))
	_bubble.reset_size()
	_bubble.position = Vector2(clampf(at - _bubble.size.x * 0.5, 0.0, size.x - _bubble.size.x),
			-_bubble.size.y - _BUBBLE_GAP)


# The goal whose crest is nearest the point, or -1 off the crests' row.
func _goal_at(point: Vector2) -> int:
	if point.y < 0.0 or point.y > _CREST_PX:
		return -1
	var best: int = -1
	var nearest: float = _CREST_PX * 0.5
	for i: int in _goals.size():
		var off: float = absf(_x_of(_goals[i].host_ts) - point.x)
		if off <= nearest:
			nearest = off
			best = i
	return best


static func _team_of(goal: Dictionary) -> int:
	return clampi(StatValue.whole((goal.data as Dictionary).get("scoring_team_id")), 0, 1)


func _x_of(ts: float) -> float:
	return clampf((ts - _start) / _duration, 0.0, 1.0) * size.x


func _time_at(x: float) -> float:
	return _start + clampf(x / maxf(size.x, 1.0), 0.0, 1.0) * _duration
