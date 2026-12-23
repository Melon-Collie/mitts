class_name AIGameSituation
extends RefCounted

# What the scoreboard and the clock change about a goal's worth: how much a goal
# against costs a side next to what a goal for gains it, and how much of a
# possession still pays out before the period's horn.

# The scoring rate the match's own is blended with: goals a second, both sides,
# and the seconds of play it stands for.
const PRIOR_GOALS_PER_S: float = 1.0 / 90.0
const PRIOR_PLAY_S: float = 240.0
# The mean time a possession in hand takes to get its shot away.
const POSSESSION_PAYOUT_TAU_S: float = 3.0
# Expected goals a side past which the rest of the match reads as open-ended.
const _OPEN_ENDED_GOALS: float = 12.0
# Each side's goals are summed to this many deviations past the mean.
const _TAIL_SIGMAS: float = 6.0

# By team id: AIGameSituation.concede_weight as the last update read it.
var concede_weight_by_team: Array[float] = [1.0, 1.0]

var _read_diff: int = 0
var _read_second: int = -1
var _read_goals: int = -1

static var _pmf: PackedFloat64Array = PackedFloat64Array()


# Re-reads both sides' weights when the score or the whole second has changed.
# `game_left_s` is regulation's remaining play (INF: no clock, or overtime);
# `played_s` the play behind it.
func update(score_0: int, score_1: int, game_left_s: float, played_s: float) -> void:
	var second: int = -1 if is_inf(game_left_s) else int(game_left_s)
	var diff: int = score_0 - score_1
	var goals: int = score_0 + score_1
	if second == _read_second and diff == _read_diff and goals == _read_goals:
		return
	_read_second = second
	_read_diff = diff
	_read_goals = goals
	var each_side: float = 0.5 * scoring_rate(goals, played_s) * game_left_s
	concede_weight_by_team[0] = concede_weight(diff, each_side)
	concede_weight_by_team[1] = concede_weight(-diff, each_side)


# Goals a second, both sides: the match's own so far, blended with the prior.
static func scoring_rate(goals: int, played_s: float) -> float:
	return (PRIOR_GOALS_PER_S * PRIOR_PLAY_S + float(goals)) \
			/ (PRIOR_PLAY_S + maxf(played_s, 0.0))


# What a goal against costs a side `diff` goals up (negative: behind), in the
# win odds a goal for gains it, with each side expected `each_side` more goals
# before the end. 1 level or ahead: only a side behind is read as freed by it.
static func concede_weight(diff: int, each_side: float) -> float:
	if diff >= 0 or is_inf(each_side) or is_nan(each_side) or each_side > _OPEN_ENDED_GOALS:
		return 1.0
	if each_side <= 0.0:
		return 0.0
	_fill_pmf(each_side)
	var here: float = _win_odds(diff)
	var gain: float = _win_odds(diff + 1) - here
	if gain <= 0.0:
		return 0.0
	return clampf((here - _win_odds(diff - 1)) / gain, 0.0, 1.0)


# The share of a possession's worth that pays out with `left_s` on the period's
# clock: the odds its shot, coming at a steady rate, is away before the horn.
static func payout_share(left_s: float) -> float:
	if is_inf(left_s):
		return 1.0
	return 1.0 - exp(-maxf(left_s, 0.0) / POSSESSION_PAYOUT_TAU_S)


static func _fill_pmf(mean: float) -> void:
	var n: int = int(ceilf(mean + _TAIL_SIGMAS * sqrt(mean))) + 2
	_pmf.resize(n)
	var p: float = exp(-mean)
	for i: int in n:
		_pmf[i] = p
		p *= mean / float(i + 1)


# The odds of finishing ahead from `diff` up, a level finish counted half, over
# the goals _fill_pmf last spread for each side.
static func _win_odds(diff: int) -> float:
	var n: int = _pmf.size()
	var odds: float = 0.0
	for ours: int in n:
		# Their goals that leave us ahead: fewer than diff + ours.
		var level: int = diff + ours
		if level < 0:
			continue
		var below: float = 0.0
		for theirs: int in mini(level, n):
			below += _pmf[theirs]
		odds += _pmf[ours] * (below + (0.5 * _pmf[level] if level < n else 0.0))
	return odds
