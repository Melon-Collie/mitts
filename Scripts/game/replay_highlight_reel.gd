class_name ReplayHighlightReel
extends Node

# Plays a recording's highlights and nothing between them: holds the switch,
# hands FileReplayDriver the stretches, and wipes from one to the next in the
# colors of the club whose play is coming.

signal switched(on: bool)

var _driver: FileReplayDriver = null
var _highlights: Array[Highlight] = []
# Peer id -> name, of everybody who was in the match.
var _names: Dictionary[int, String] = {}
# Per team, { primary, secondary }.
var _team_colors: Array[Dictionary] = []
var _stinger: ReplayStinger = null
var _is_on: bool = false


func setup(driver: FileReplayDriver, plays: Array[Highlight],
		names: Dictionary[int, String], team_colors: Array[Dictionary]) -> void:
	_driver = driver
	_highlights = plays
	_names = names
	_team_colors = team_colors
	_stinger = ReplayStinger.new()
	add_child(_stinger)
	_stinger.covered.connect(_driver.go_to_next_stretch)
	_driver.stretch_awaited.connect(_on_stretch_awaited)


func is_offered() -> bool:
	return not _highlights.is_empty()


func is_on() -> bool:
	return _is_on


func highlights() -> Array[Highlight]:
	return _highlights


# Playback carries on from the clock either way, or turned on past the last
# highlight, from the first.
func set_on(on: bool) -> void:
	if on == _is_on or not is_offered():
		return
	_is_on = on
	var none: Array[Highlight] = []
	_driver.play_only(_highlights if on else none)
	if on and _driver.get_virtual_clock() >= _highlights[-1].to_ts:
		_driver.seek(_highlights[0].from_ts)
	switched.emit(on)


# On, from the first highlight. False when the recording has none.
func open() -> bool:
	if not is_offered():
		return false
	set_on(true)
	_driver.seek(_highlights[0].from_ts)
	return true


# Where each highlight starts, in order.
func starts() -> Array[float]:
	var found: Array[float] = []
	for h: Highlight in _highlights:
		found.append(h.from_ts)
	return found


# The start of the highlight on at `ts`, or `otherwise`.
func start_of(ts: float, otherwise: float) -> float:
	var h: Highlight = _at(ts)
	return h.from_ts if h != null else otherwise


# The highlight on now, for the camera; null with the whole game playing.
func playing() -> Highlight:
	return _at(_driver.get_virtual_clock()) if _is_on else null


func _at(ts: float) -> Highlight:
	for h: Highlight in _highlights:
		if ts >= h.from_ts and ts <= h.to_ts:
			return h
	return null


# A line on each save and hit: what it was, by whom and on whom. Empty for a goal,
# whose own event says who scored it.
func credits() -> Array[String]:
	var lines: Array[String] = []
	for h: Highlight in _highlights:
		if h.type == Highlight.Type.GOAL:
			lines.append("")
			continue
		var who: Dictionary = ReplayHighlightTrack.credit(h, _names)
		var what: String = tr(&"REPLAY_SAVE" if h.type == Highlight.Type.SAVE else &"REPLAY_HIT")
		lines.append(what if who.by_name.is_empty() or who.on_name.is_empty()
				else tr(&"REPLAY_PLAY_ON") % [what, who.by_name, who.on_name])
	return lines


func _on_stretch_awaited(next: Highlight) -> void:
	var colors: Dictionary = _team_colors[clampi(next.team_id, 0, 1)]
	_stinger.play(colors.primary, colors.secondary)
