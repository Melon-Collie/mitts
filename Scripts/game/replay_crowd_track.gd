class_name ReplayCrowdTrack
extends RefCounted

# What a recording holds for the crowd: the events it reacts to, the phase
# edges written for it, and which of them are still playing out at a clock the
# viewer has just jumped to, so a frame a second past a goal has the bowl on
# its feet.

const FIGHT_START: String = "fight_start"
const FIGHT_END: String = "fight_end"
const GAME_OVER: String = "game_over"
const PERIOD_END: String = "period_end"
# A body_check event's key for where it drove its victim into the boards.
const BOARD_CONTACT: String = "board_contact"
const KINDS: Array[String] = [
	"goal", "body_check", "board_slam", PERIOD_END, GAME_OVER, FIGHT_START, FIGHT_END,
]


# The events a match writes on entering `new_phase`, in order.
static func phase_kinds(new_phase: int, was_fighting: bool) -> Array[String]:
	var kinds: Array[String] = []
	if was_fighting and new_phase != GamePhase.Phase.FIGHT:
		kinds.append(FIGHT_END)
	match new_phase:
		GamePhase.Phase.FIGHT:
			if not was_fighting:
				kinds.append(FIGHT_START)
		GamePhase.Phase.END_OF_PERIOD:
			kinds.append(PERIOD_END)
		GamePhase.Phase.GAME_OVER:
			kinds.append(GAME_OVER)
	return kinds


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


# Whether a fight was on just before `clock`: the last fight edge before it was
# a start.
static func fighting_before(events: Array[Dictionary], clock: float) -> bool:
	var fighting: bool = false
	for entry: Dictionary in events:
		if entry.host_ts >= clock:
			break
		var kind: String = (entry.data as Dictionary).get("kind", "")
		if kind == FIGHT_START:
			fighting = true
		elif kind == FIGHT_END:
			fighting = false
	return fighting


# Whether the recording has fight edges at all; one made before they were
# written shows a fight only through its frames' phase.
static func records_fights(events: Array[Dictionary]) -> bool:
	for entry: Dictionary in events:
		if (entry.data as Dictionary).get("kind", "") == FIGHT_START:
			return true
	return false


# Where the event's body met the boards, from the event alone: a skater's own
# crash, or a check's recorded contact. BoardCheckRules.NONE otherwise.
static func board_contact(data: Dictionary) -> Vector3:
	var at: Variant = data.get("pos") if data.get("kind", "") == "board_slam" \
			else data.get(BOARD_CONTACT) if data.get("kind", "") == "body_check" else null
	if at is Array and (at as Array).size() >= 3:
		var a := at as Array
		return Vector3(float(a[0]), float(a[1]), float(a[2]))
	return BoardCheckRules.NONE
