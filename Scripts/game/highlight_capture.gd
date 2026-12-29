class_name HighlightCapture
extends RefCounted

# Cuts each recorded save and hit out of this peer's recorder into the store once
# its tail has played out. Play stopping cuts it there and then, with the tail it
# has.

var _recorder: ReplayRecorder = null
var _store: HighlightStore = null
# { highlight: Highlight, period, by_name, on_name }
var _waiting: Array[Dictionary] = []


func setup(recorder: ReplayRecorder, store: HighlightStore) -> void:
	_recorder = recorder
	_store = store
	_waiting.clear()


# `caption` is what the reel says of it: period, by_name and on_name, read now
# because the player may be gone by the time it is shown.
func watch(highlight: Highlight, caption: Dictionary) -> void:
	var entry: Dictionary = caption.duplicate()
	entry.highlight = highlight
	_waiting.append(entry)


func clear() -> void:
	_waiting.clear()


# `phase` is the game's now.
func tick(phase: int) -> void:
	if _waiting.is_empty():
		return
	var stopped: bool = not _is_play(phase)
	var newest: float = _recorder.newest_ts()
	for i: int in range(_waiting.size() - 1, -1, -1):
		var h: Highlight = _waiting[i].highlight
		if stopped or newest >= h.to_ts:
			_cut(_waiting[i])
			_waiting.remove_at(i)


func _cut(entry: Dictionary) -> void:
	var h: Highlight = entry.highlight
	var recorded: Dictionary = _recorder.extract_clip(_recorder.newest_ts() - h.from_ts)
	var frames: Array[PackedByteArray] = recorded.frames
	var timestamps: Array[float] = recorded.timestamps
	var at: int = timestamps.bsearch(h.ts, false) - 1
	if at < 0 or not _is_play(WorldStateCodec.phase_of(frames[at])):
		return
	# Outward from the moment, so a faceoff before it or a whistle after it bounds
	# the clip.
	var first: int = at
	while first > 0 and _plays_on(frames, timestamps, first - 1, first):
		first -= 1
	var last: int = at
	while last + 1 < frames.size() and timestamps[last + 1] <= h.to_ts \
			and _plays_on(frames, timestamps, last + 1, last):
		last += 1
	entry.frames = frames.slice(first, last + 1)
	entry.timestamps = timestamps.slice(first, last + 1)
	entry.events = _recorder.extract_events(timestamps[first], timestamps[last])
	_store.add(entry, h)


# Whether frame `i` is live play running straight on to or from its neighbour.
static func _plays_on(frames: Array[PackedByteArray], timestamps: Array[float],
		i: int, neighbour: int) -> bool:
	return absf(timestamps[i] - timestamps[neighbour]) <= FileReplayDriver.GAP_THRESHOLD_S \
			and _is_play(WorldStateCodec.phase_of(frames[i]))


static func _is_play(phase: int) -> bool:
	return phase >= 0 and PhaseRules.is_puck_live_phase(phase as GamePhase.Phase)
