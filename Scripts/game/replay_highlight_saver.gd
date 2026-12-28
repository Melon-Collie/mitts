class_name ReplayHighlightSaver
extends Node

# Saves a recorded highlight as a GIF from the replay viewer: cuts it out of the
# recording, airs it as its cinematic on the viewer's own actors while
# HighlightClipExporter captures it, then puts the playback back where it was.
#
# The file's playback is paused throughout, and is taken to the clip's start once
# the incoming wipe covers the screen, which stands up the roster as it was at
# that play.

# A play was picked (true) or its airing is over, saved or not (false). The
# viewer's chrome is down between the two.
signal airing_changed(airing: bool)
# The cinematic has the actors, from full cover until its end: the world runs at
# its pace and not the paused playback's.
signal posing_changed(posing: bool)
# The recorded state of the frame the cinematic stepped onto.
signal frame_changed(game_state: Dictionary)
signal body_check(hitter_team_id: int, force: float)
signal boards_check(contact: Vector3, force: float)
# The file is written (or was not); `path` is empty on a failure.
signal export_finished(path: String, ok: bool)

var _playback: FileReplayDriver = null
var _codec: WorldStateCodec = null
var _records: Dictionary = {}
var _puck: Puck = null
var _goalie_controllers: Array[GoalieController] = []
# Per team, { primary, secondary }: what the wipe is painted in.
var _team_colors: Array[Dictionary] = []
var _exporter: HighlightClipExporter = null
var _highlights: Array[Highlight] = []
# Peer id -> name, of everybody who was in the match.
var _names: Dictionary[int, String] = {}
var _clip: Dictionary = {}
var _resume_ts: float = 0.0
var _resume_playing: bool = false
var _airing: bool = false
var _posing: bool = false


func setup(playback: FileReplayDriver, codec: WorldStateCodec, records: Dictionary, puck: Puck,
		goalie_controllers: Array[GoalieController], team_colors: Array[Dictionary],
		highlights: Array[Highlight], names: Dictionary[int, String]) -> void:
	_highlights = highlights
	_names = names
	_playback = playback
	_codec = codec
	_records = records
	_puck = puck
	_goalie_controllers = goalie_controllers
	_team_colors = team_colors
	_exporter = HighlightClipExporter.new()
	add_child(_exporter)
	_exporter.stored_replay_taking_over.connect(_on_taking_over)
	_exporter.stored_replay_stopped.connect(_on_stopped)
	_exporter.stored_replay_frame_changed.connect(
			func(game_state: Dictionary, _carrier_team: int) -> void: frame_changed.emit(game_state))
	_exporter.stored_replay_body_check.connect(body_check.emit)
	_exporter.stored_replay_boards_check.connect(boards_check.emit)
	_exporter.export_finished.connect(export_finished.emit)


# Whether this build and this recording have anything to save at all.
func is_offered() -> bool:
	return GifExporter.is_available() and not _highlights.is_empty()


# The recording's highlights in order, as HighlightGifPicker lists them.
func credits() -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	for h: Highlight in _highlights:
		found.append(_credit(h, _playback.cut_clip(h)))
	return found


# The part of `clip` that says what it is of.
func _credit(h: Highlight, clip: Dictionary) -> Dictionary:
	if h.type == Highlight.Type.GOAL:
		return {
			"highlight": h,
			"period": clip.period,
			"scoring_team_id": clip.scoring_team_id,
			"scorer_name": clip.scorer_name,
			"assist1_name": clip.assist1_name,
			"assist2_name": clip.assist2_name,
		}
	var found: Dictionary = ReplayHighlightTrack.credit(h, _names)
	found.highlight = h
	found.period = _period_of(clip.frames)
	return found


func _period_of(frames: Array[PackedByteArray]) -> int:
	if frames.is_empty():
		return 0
	return int((_codec.decode_for_replay(frames[0]).get("game_state", {}) as Dictionary)
			.get("period", 0))


func can_save() -> bool:
	return not _airing and _exporter.can_save_stored()


func is_posing() -> bool:
	return _posing


# The play being aired, as credits() has it; {} between.
func airing_credit() -> Dictionary:
	return _clip


# The play at `index` in credits(). False when nothing started.
func save(index: int) -> bool:
	if not can_save() or index < 0 or index >= _highlights.size():
		return false
	var play: Highlight = _highlights[index]
	var clip: Dictionary = _playback.cut_clip(play)
	clip.merge(_credit(play, clip))
	var colors: Dictionary = _team_colors[clampi(play.team_id, 0, 1)]
	clip.stinger_primary = colors.primary
	clip.stinger_secondary = colors.secondary
	if not _exporter.save_stored(clip, _codec, _records, _puck, _goalie_controllers):
		return false
	_clip = clip
	_resume_ts = _playback.get_virtual_clock()
	_resume_playing = not _playback.is_paused()
	_playback.pause()
	_airing = true
	airing_changed.emit(true)
	return true


# Ends the airing with nothing saved.
func cancel() -> void:
	_exporter.cancel_stored()


func _on_taking_over() -> void:
	_playback.seek(_clip.start_ts)
	_posing = true
	posing_changed.emit(true)


func _on_stopped() -> void:
	_clip = {}
	if _posing:
		_posing = false
		# ReplayLiveSimHold lets go of the puck for a match's drive to pick up.
		_puck.set_replay_hold(true)
		_playback.seek(_resume_ts)
		posing_changed.emit(false)
	if _resume_playing:
		_playback.play()
	_airing = false
	airing_changed.emit(false)
