class_name OrganCueRules

## Which riff the arena organist reaches for. He starts one in dead air only — a
## stoppage, a break, the teams coming out — and plays it out over the drop.
##
## Stateless and engine-free: the caller reads the match and owns what played
## last.

enum Cue {
	STAB,          # a bare countdown: one figure
	STOPPAGE,      # a whistle and a skate-in
	GOAL,          # the scoring team's song, one a team
	PENALTY,
	POWER_PLAY,
	RALLY,         # a close game, late
	PREGAME,
	PERIOD,
	INTERMISSION,
	FINAL,
	BOX_EXIT,      # a home man's penalty is served: played over live play
}

# Takes a cue, numbered from 1 in its file name. GOAL's are its songs.
const TAKES: Dictionary[int, int] = {
	Cue.STAB: 4,
	Cue.STOPPAGE: 8,
	Cue.GOAL: 12,
	Cue.PENALTY: 3,
	Cue.POWER_PLAY: 3,
	Cue.RALLY: 3,
	Cue.PREGAME: 1,
	Cue.PERIOD: 3,
	Cue.INTERMISSION: 2,
	Cue.FINAL: 1,
	Cue.BOX_EXIT: 2,
}

const _PATH: String = "res://Sounds/organ/organ_%s_%02d.ogg"

# A stoppage shorter than this is the countdown alone, with room for a stab
# and no more.
const SHORT_WINDOW_S: float = 3.0
# Regulation's last stretch, where a one-goal game has the building standing.
const CRUNCH_TIME_S: float = 60.0
const CRUNCH_MARGIN: int = 1


static func path(cue: Cue, take: int) -> String:
	return _PATH % [(Cue.keys()[cue] as String).to_lower(), take + 1]


# The riff for the faceoff coming, `window_s` away. A goal or a penalty just
# whistled is answered whatever the window; the rest need room to be played.
static func stoppage_cue(after_goal: bool, after_penalty: bool, crunch: bool,
		uneven_strength: bool, window_s: float) -> Cue:
	if after_goal:
		return Cue.GOAL
	if after_penalty:
		return Cue.PENALTY
	if window_s < SHORT_WINDOW_S:
		return Cue.STAB
	if crunch:
		return Cue.RALLY
	if uneven_strength:
		return Cue.POWER_PLAY
	return Cue.STOPPAGE


# Overtime throughout, or the end of the last regulation period with a goal in
# it.
static func is_crunch_time(period: int, num_periods: int, time_remaining_s: float,
		score_margin: int) -> bool:
	if period > num_periods:
		return true
	return period == num_periods and time_remaining_s <= CRUNCH_TIME_S \
			and absi(score_margin) <= CRUNCH_MARGIN


# A team's song by its kit: a league larger than the songbook shares.
static func goal_take(color_slot: int) -> int:
	return posmod(color_slot, TAKES[Cue.GOAL])


# A take of `count` other than `last` (-1 for none yet), from `roll` in [0, 1).
static func next_take(count: int, last: int, roll: float) -> int:
	if count <= 1:
		return 0
	if last < 0 or last >= count:
		return mini(int(roll * count), count - 1)
	return (last + 1 + mini(int(roll * (count - 1)), count - 2)) % count
