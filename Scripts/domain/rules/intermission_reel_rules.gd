class_name IntermissionReelRules

# Which of a period's highlights the break after it shows, and how long that
# makes the break.

# Seconds a reel holds a clip's last frame before the next (PostGameReplayDriver).
const CLIP_GAP_S: float = 0.6
# A goalless period with fewer than this has no reel, and the ice crew comes out.
const MIN_WITHOUT_A_GOAL: int = 2
# How far apart two peers' stamps of one play can be: a client reads its goal
# moment off its estimate of the host's clock.
const SAME_PLAY_S: float = 1.0


# Every goal, then the saves and hits best first while they fit under
# GameRules.INTERMISSION_MAX, in the order they happened. Empty for a break
# without a reel. `plays` are the period's.
static func pick(plays: Array[Highlight]) -> Array[Highlight]:
	var shown: Array[Highlight] = []
	var others: Array[Highlight] = []
	for h: Highlight in HighlightRules.one_a_play(plays):
		if h.type == Highlight.Type.GOAL:
			shown.append(h)
		else:
			others.append(h)
	if shown.is_empty() and others.size() < MIN_WITHOUT_A_GOAL:
		return shown
	others.sort_custom(HighlightRules.ranks_above)
	var room: float = GameRules.INTERMISSION_MAX - GameRules.INTERMISSION_SETTLE - reel_s(shown)
	for h: Highlight in others:
		var takes: float = _clip_s(h)
		if takes <= room:
			room -= takes
			shown.append(h)
	shown.sort_custom(func(a: Highlight, b: Highlight) -> bool: return a.ts < b.ts)
	return shown


# Seconds one pass of `reel` takes, the hold on its last frame included.
static func reel_s(reel: Array[Highlight]) -> float:
	var total: float = 0.0
	for h: Highlight in reel:
		total += _clip_s(h)
	return total


# Seconds the band is up over `reel`: one pass of it, or the shortest break's
# worth, which a short reel loops through and an empty one leaves to the crew.
static func window_s(reel: Array[Highlight]) -> float:
	return maxf(reel_s(reel), GameRules.INTERMISSION_DURATION - GameRules.INTERMISSION_SETTLE)


static func _clip_s(h: Highlight) -> float:
	return h.to_ts - h.from_ts + CLIP_GAP_S
