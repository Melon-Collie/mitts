class_name HighlightRules

# Which saves and hits are worth showing again, how they rank against each other,
# and which of them are the same play. A goal always is, and outranks both.

# The chance a stopped shot had of going in, from which the save is a highlight.
# A period of all-bot play has about two (.claude/hooks/measure-highlights.sh).
const SAVE_MIN_XG: float = 0.14
# A save on a shot likelier in than not is as good as they come.
const SAVE_TOP_XG: float = 0.5
# The impact force (HitRules' scale) from which a hit he rode out is a highlight:
# an average man at top speed (GameRules.DEFAULT_SKATER_MAX_SPEED_M_S) into one
# standing still.
const HIT_MIN_FORCE: float = 10.0
# As hard as two bodies meet (HitRules: a head-on mutual collision, 12 to 14).
const HIT_TOP_FORCE: float = 14.0

# Seconds shown either side of the moment: the shot's build-up, and the man
# landing, not play going on without him.
const SAVE_BEFORE_S: float = 3.5
const SAVE_AFTER_S: float = 1.5
const HIT_BEFORE_S: float = 2.5
const HIT_AFTER_S: float = 1.0


static func save_counts(xg: float) -> bool:
	return xg >= SAVE_MIN_XG


# He was laid out, or it was as hard as checks come. A stumble to a knee is
# neither: an ordinary timed check does that.
static func hit_counts(force: float, flat: bool) -> bool:
	return flat or force >= HIT_MIN_FORCE


static func counts(h: Highlight) -> bool:
	match h.type:
		Highlight.Type.SAVE:
			return save_counts(h.xg)
		Highlight.Type.HIT:
			return hit_counts(h.force, h.flat)
	return true


# Saves and hits on one scale: 1 at the bar, 3 for the best there is. A hit that
# laid its man out runs 2 to 3 and one that did not 1 to 2, so the first always
# ranks above the second. A goal is above the scale.
static func rank(h: Highlight) -> float:
	match h.type:
		Highlight.Type.SAVE:
			return 1.0 + 2.0 * clampf(inverse_lerp(SAVE_MIN_XG, SAVE_TOP_XG, h.xg), 0.0, 1.0)
		Highlight.Type.HIT:
			var least: float = HitRules.KNOCKDOWN_IMPULSE if h.flat else HIT_MIN_FORCE
			return (2.0 if h.flat else 1.0) + clampf(
					inverse_lerp(least, HIT_TOP_FORCE, h.force), 0.0, 1.0)
	return INF


# Sets the stretch that shows it. A goal's build-up is the play that scored it
# (GoalReplayRules.clip_start_ts), so a caller with that play's events moves
# `from_ts` to its start; this one is a slow possession's.
static func frame(h: Highlight) -> void:
	match h.type:
		Highlight.Type.SAVE:
			h.from_ts = h.ts - SAVE_BEFORE_S
			h.to_ts = h.ts + SAVE_AFTER_S
		Highlight.Type.HIT:
			h.from_ts = h.ts - HIT_BEFORE_S
			h.to_ts = h.ts + HIT_AFTER_S
		Highlight.Type.GOAL:
			h.from_ts = h.ts - GoalReplayRules.STORY_SPAN
			h.to_ts = h.ts + GoalReplayRules.POST_GOAL_TAIL


# Higher ranked first; the earlier of two that rank the same.
static func ranks_above(a: Highlight, b: Highlight) -> bool:
	var rank_a: float = rank(a)
	var rank_b: float = rank(b)
	return rank_a > rank_b if rank_a != rank_b else a.ts < b.ts


# The highlights among `plays`, one to a play, in the order they happened: those
# that clear their bar, less any save or hit that comes inside a goal's stretch,
# and the lower ranked of any two whose stretches overlap.
static func one_a_play(plays: Array[Highlight]) -> Array[Highlight]:
	var best_first: Array[Highlight] = []
	for h: Highlight in plays:
		if counts(h):
			best_first.append(h)
	best_first.sort_custom(ranks_above)
	var kept: Array[Highlight] = []
	for h: Highlight in best_first:
		var is_another_play: bool = true
		for better: Highlight in kept:
			if _is_same_play(h, better):
				is_another_play = false
				break
		if is_another_play:
			kept.append(h)
	kept.sort_custom(func(a: Highlight, b: Highlight) -> bool: return a.ts < b.ts)
	return kept


# `better` is the higher ranked. Every goal is its own play.
static func _is_same_play(h: Highlight, better: Highlight) -> bool:
	if h.type == Highlight.Type.GOAL:
		return false
	if better.type == Highlight.Type.GOAL:
		return h.ts >= better.from_ts and h.ts <= better.to_ts
	return h.from_ts < better.to_ts and better.from_ts < h.to_ts
