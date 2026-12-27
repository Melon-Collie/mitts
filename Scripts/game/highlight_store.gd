class_name HighlightStore
extends RefCounted

# Every highlight of the match as a clip, for the reels behind the intermission
# and the final score and for saving a goal as a GIF: the recorder ring holds
# only its last seconds. Goals come from the live cinematic
# (GameManager._on_goal_replay_started_capture), saves and hits from
# HighlightCapture. Every peer keeps its own; cleared at each new match.

# A long, busy match has about thirty.
const MAX_CLIPS: int = 36

# Each entry: { highlight: Highlight, frames: Array[PackedByteArray],
#               timestamps: Array[float], start_ts: float, end_ts: float,
#               period: int, … }, the highlight's stretch being the clip's own.
# A save or hit adds by_name and on_name, for its caption. A goal adds
# scoring_team_id, scorer_name, assist1_name and assist2_name, and what
# GoalReplayDriver.replay_clip needs to air it again: events, goal_ts,
# defending_goal_z, stinger_primary and stinger_secondary.
var _clips: Array[Dictionary] = []


func add(clip: Dictionary, highlight: Highlight) -> void:
	var frames: Array[PackedByteArray] = clip.get("frames", [] as Array[PackedByteArray])
	var timestamps: Array[float] = clip.get("timestamps", [] as Array[float])
	# A clip needs at least two frames to interpolate a bracket.
	if frames.size() < 2 or timestamps.size() < 2:
		return
	# The arrays are the caller's to rebind or clear. The packed frames in them are
	# never written after recording, so those are shared.
	var kept: Dictionary = clip.duplicate()
	kept.highlight = highlight
	kept.frames = frames.duplicate()
	kept.timestamps = timestamps.duplicate()
	if clip.has("events"):
		kept.events = (clip.events as Array[Dictionary]).duplicate()
	kept.start_ts = float(clip.get("start_ts", timestamps[0]))
	kept.end_ts = float(clip.get("end_ts", timestamps[-1]))
	kept.period = int(clip.get("period", 0))
	highlight.from_ts = kept.start_ts
	highlight.to_ts = kept.end_ts
	_clips.append(kept)
	if _clips.size() > MAX_CLIPS:
		_drop_one()


func clear() -> void:
	_clips.clear()


func size() -> int:
	return _clips.size()


func is_empty() -> bool:
	return _clips.is_empty()


# The goals, in scoring order. Read-only, as every list here: the frames are
# shared.
func goals() -> Array[Dictionary]:
	return _clips.filter(func(clip: Dictionary) -> bool:
		return (clip.highlight as Highlight).type == Highlight.Type.GOAL)


# The match's highlights, one a play, in the order they happened.
func reel() -> Array[Dictionary]:
	return _clips_of(HighlightRules.one_a_play(_highlights(-1)))


# The clips the break after `period` shows: IntermissionReelRules.pick.
func intermission_reel(period: int) -> Array[Dictionary]:
	return _clips_of(IntermissionReelRules.pick(_highlights(period)))


# This peer's own clips of the plays another names, in its order, without those
# it does not have.
func matching(types: PackedByteArray, times: PackedFloat64Array) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	for i: int in mini(types.size(), times.size()):
		var nearest: Dictionary = {}
		var nearest_s: float = IntermissionReelRules.SAME_PLAY_S
		for clip: Dictionary in _clips:
			var play: Highlight = clip.highlight
			var apart: float = absf(play.ts - times[i])
			if play.type == types[i] and apart < nearest_s:
				nearest = clip
				nearest_s = apart
		if not nearest.is_empty():
			found.append(nearest)
	return found


# Every play of `period`, or of the match for -1.
func _highlights(period: int) -> Array[Highlight]:
	var plays: Array[Highlight] = []
	for clip: Dictionary in _clips:
		if period == -1 or int(clip.period) == period:
			plays.append(clip.highlight)
	return plays


func _clips_of(plays: Array[Highlight]) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	for play: Highlight in plays:
		for clip: Dictionary in _clips:
			if clip.highlight == play:
				found.append(clip)
				break
	return found


# Makes room: the lowest ranked goes, which is a goal only once goals are all
# there is, and the oldest of them.
func _drop_one() -> void:
	var worst: int = 0
	for i: int in range(1, _clips.size()):
		if HighlightRules.rank(_clips[i].highlight) < HighlightRules.rank(_clips[worst].highlight):
			worst = i
	_clips.remove_at(worst)
