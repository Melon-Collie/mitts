class_name HighlightCinematicRules

# How a save or a hit airs again by itself: where its slow motion lies and what
# the cameras are on. A goal's is GoalReplayRules'. Seconds are game time.

# The shot's last few metres, and the puck coming off him.
const SAVE_SLOWMO_BEFORE_S: float = 0.5
const SAVE_SLOWMO_AFTER_S: float = 0.5
# The last stride in, and the man landing.
const HIT_SLOWMO_BEFORE_S: float = 0.35
const HIT_SLOWMO_AFTER_S: float = 0.8
# The hard cam leaves the puck for the man about to be hit this long before it:
# the puck can be yards away by the time a check lands.
const HIT_FOLLOW_BEFORE_S: float = 1.0
# Metres of ice the frame is tall on him by the contact: two men and the fall.
const HIT_FRAME_M: float = 6.0


# [from, to].
static func slowmo_span(h: Highlight) -> Array[float]:
	if h.type == Highlight.Type.SAVE:
		return [h.ts - SAVE_SLOWMO_BEFORE_S, h.ts + SAVE_SLOWMO_AFTER_S]
	return [h.ts - HIT_SLOWMO_BEFORE_S, h.ts + HIT_SLOWMO_AFTER_S]


# How far the hard cam has closed in on the man hit, 0 to 1, at `clock`.
static func hit_zoom(hit_ts: float, clock: float) -> float:
	return smoothstep(hit_ts - HIT_FOLLOW_BEFORE_S, hit_ts, clock)


# The goal line of the net a save was made at; 0 for a hit, which has none. Team 0
# defends the positive end.
static func net_z(h: Highlight) -> float:
	if h.type != Highlight.Type.SAVE:
		return 0.0
	return GameRules.GOAL_LINE_Z * (1.0 if h.team_id == 0 else -1.0)
