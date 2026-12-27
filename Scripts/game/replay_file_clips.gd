class_name ReplayFileClips
extends RefCounted

# Cuts plays out of a recorded match in the shape HighlightStore keeps them in,
# so GoalReplayDriver airs one from a file as it does one from the match's own
# recorder.

# How far from the goal event's stamp the goal's first frame is looked for. A
# client stamps the event off its estimate of the host's clock.
const _GOAL_FRAME_SEARCH_S: float = 1.0


# The goals of a recording's event list ({ host_ts, data } each), in order.
static func goals(events: Array[Dictionary]) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	for event: Dictionary in events:
		if (event.data as Dictionary).get("kind", "") == "goal":
			found.append(event)
	return found


# Who scored it and when, under the keys a HighlightStore entry has.
static func credit(goal_event: Dictionary) -> Dictionary:
	var data: Dictionary = goal_event.data
	return {
		"period": int(data.get("period", 0)),
		"scoring_team_id": clampi(int(data.get("scoring_team_id", 0)), 0, 1),
		"scorer_name": str(data.get("scorer", "")),
		"assist1_name": str(data.get("assist1", "")),
		"assist2_name": str(data.get("assist2", "")),
	}


# The goal as a clip: as much of the play before it as a live replay extracts,
# back to the last cut in the recording at most, and the tail after it. The
# stinger's colors are the caller's to add. Fewer than two frames cannot be aired.
static func goal(frames: Array[PackedByteArray], timestamps: Array[float],
		events: Array[Dictionary], goal_event: Dictionary) -> Dictionary:
	var clip: Dictionary = credit(goal_event)
	var goal_ts: float = _goal_moment(frames, timestamps, goal_event.host_ts)
	var end_ts: float = goal_ts + GoalReplayRules.POST_GOAL_TAIL
	var last: int = timestamps.bsearch(end_ts, false) - 1
	# From the goal back, so a cut in the tail does not end the clip there.
	var first: int = maxi(timestamps.bsearch(goal_ts, false) - 1, 0)
	while first > 0 and timestamps[first - 1] >= end_ts - GoalReplayDriver.CLIP_DURATION \
			and not is_cut(frames, timestamps, first):
		first -= 1
	var clip_frames: Array[PackedByteArray] = frames.slice(first, last + 1)
	var clip_timestamps: Array[float] = timestamps.slice(first, last + 1)
	clip.frames = clip_frames
	clip.timestamps = clip_timestamps
	clip.goal_ts = goal_ts
	# Team 0 defends the positive end; the scoring team put it in the other net.
	clip.defending_goal_z = GameRules.GOAL_LINE_Z * (-1.0 if clip.scoring_team_id == 0 else 1.0)
	clip.events = [] as Array[Dictionary]
	if not clip_timestamps.is_empty():
		clip.start_ts = clip_timestamps[0]
		clip.end_ts = clip_timestamps[-1]
		clip.events = _events_between(events, clip.start_ts, clip.end_ts)
	return clip


# A save or a hit as a clip: the stretch ReplayHighlightTrack gave it.
static func play(frames: Array[PackedByteArray], timestamps: Array[float],
		events: Array[Dictionary], highlight: Highlight) -> Dictionary:
	var first: int = timestamps.bsearch(highlight.from_ts)
	var last: int = timestamps.bsearch(highlight.to_ts, false)
	return {
		"frames": frames.slice(first, last),
		"timestamps": timestamps.slice(first, last),
		"start_ts": highlight.from_ts,
		"end_ts": highlight.to_ts,
		"events": _events_between(events, highlight.from_ts, highlight.to_ts),
	}


# The recorded goal a goal's highlight is of, as an entry of `events`; {} for none.
static func goal_of(events: Array[Dictionary], highlight: Highlight) -> Dictionary:
	var nearest: Dictionary = {}
	for event: Dictionary in goals(events):
		if nearest.is_empty() or absf(event.host_ts - highlight.ts) \
				< absf(nearest.host_ts - highlight.ts):
			nearest = event
	return nearest


# The first celebration frame, which is the puck in the net; the event's own
# stamp where the recording has none near it.
static func _goal_moment(frames: Array[PackedByteArray], timestamps: Array[float],
		event_ts: float) -> float:
	var i: int = timestamps.bsearch(event_ts - _GOAL_FRAME_SEARCH_S)
	while i < timestamps.size() and timestamps[i] <= event_ts + _GOAL_FRAME_SEARCH_S:
		if WorldStateCodec.phase_of(frames[i]) == GamePhase.Phase.GOAL_CELEBRATION:
			return timestamps[i]
		i += 1
	return event_ts


# Whether the world jumps between frame `i` and the one before it: a gap in the
# recording, or a faceoff's reset.
static func is_cut(frames: Array[PackedByteArray], timestamps: Array[float], i: int) -> bool:
	if timestamps[i] - timestamps[i - 1] > FileReplayDriver.GAP_THRESHOLD_S:
		return true
	return WorldStateCodec.phase_of(frames[i]) == GamePhase.Phase.FACEOFF_PREP \
			and WorldStateCodec.phase_of(frames[i - 1]) != GamePhase.Phase.FACEOFF_PREP


# The contacts and cues of the window, which are the events with a place on the
# ice, as the match's recorder holds them. The rest are the viewer's own: the
# goal would sound its horn again.
static func _events_between(events: Array[Dictionary], from_ts: float,
		to_ts: float) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	for entry: Dictionary in events:
		if entry.host_ts > to_ts:
			break
		if entry.host_ts >= from_ts and (entry.data as Dictionary).has("pos"):
			found.append({"event": entry.data, "host_ts": entry.host_ts})
	return found
