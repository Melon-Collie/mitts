class_name ReplayCrowdTrack
extends RefCounted

# Which of a recording's events the crowd reacts to, and which of them are
# still playing out at a clock: what the viewer replays onto the stands after a
# seek, so a frame a second past a goal has the bowl on its feet.

const KINDS: Array[String] = ["goal", "body_check", "period_end"]


static func is_cue(data: Dictionary) -> bool:
	return data.get("kind", "") in KINDS


# The cues of `events` ({host_ts, data} each, sorted) in the `span` seconds up
# to `clock`, oldest first.
static func recent(events: Array[Dictionary], clock: float, span: float) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	for entry: Dictionary in events:
		if entry.host_ts > clock:
			break
		if entry.host_ts >= clock - span and is_cue(entry.data as Dictionary):
			found.append(entry)
	return found
