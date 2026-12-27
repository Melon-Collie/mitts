class_name CrowdReactionRules

## What the building does about a moment, and whose building it is. The crowd
## is the home team's with a pocket of travelling fans: it roars for one side,
## groans for the other, and carries the last few minutes with it as a mood.
##
## Stateless and engine-free: the caller owns the mood and the clock.

enum Reaction { NONE, CHEER, GROAN, OOH, ROAR, BOO, APPLAUSE }

const HOME_TEAM: int = 0

# Where a reaction's takes live, numbered from 1.
const _PATH: String = "res://Sounds/crowd/%s_%02d.wav"
# The most takes of one reaction that are looked for.
const MAX_TAKES: int = 8

# Each reaction's level at full intensity. The files are mastered to one
# loudness (tools/normalize_sfx.py), so these are the mix: a goal's cheer is
# the loudest thing the crowd does.
const _FULL_DB: Dictionary[int, float] = {
	Reaction.CHEER: -2.5,
	Reaction.ROAR: -5.0,
	Reaction.GROAN: -6.0,
	Reaction.BOO: -7.0,
	Reaction.OOH: -7.0,
	Reaction.APPLAUSE: -9.0,
}
# How far under its full level a reaction to the faintest moment that draws
# one sits.
const FAINT_DROP_DB: float = 9.0
# The travelling fans' cheer, against the home crowd's.
const AWAY_POCKET_DB: float = -13.0

# A puck into the goalie slower than this is a touch, not a save; at the
# second speed it is the hardest shot in the league stopped.
const SAVE_MIN_SPEED_M_S: float = 7.0
const SAVE_FULL_SPEED_M_S: float = GameRules.DEFAULT_SLAPPER_POWER_MAX_M_S
# The crowd rises for a hit from this hard up (SkaterVFX.check_intensity).
const BIG_HIT_INTENSITY: float = 0.35
# A penalty kill's clear draws what a routine save does.
const PK_CLEAR_INTENSITY: float = 0.4
# A scramble's second and third touches are one reaction.
const REPEAT_GAP_S: float = 1.5

# ── Mood ─────────────────────────────────────────────────────────────────────
# -1 a building that has gone quiet, +1 one that is rocking. It moves the bed
# under everything by MOOD_SWING_DB either way and drains back to level.
const MOOD_SWING_DB: float = 3.0
const MOOD_TAU_S: float = 25.0
const MOOD_HOME_GOAL: float = 1.0
const MOOD_AWAY_GOAL: float = -1.0
const MOOD_HOME_HIT: float = 0.3
const MOOD_HOME_SAVE: float = 0.2
const MOOD_HOME_PENALTY: float = -0.25
const MOOD_AWAY_PENALTY: float = 0.25

# How much of an away chance's swell the building gives: it watches its own
# end with its breath held, not its voice up.
const AWAY_CHANCE_WEIGHT: float = 0.55


static func path(reaction: Reaction, take: int) -> String:
	return _PATH % [(Reaction.keys()[_voiced_as(reaction)] as String).to_lower(), take + 1]


# Applause is the cheer's recordings at a lower level: a crowd pleased, not
# a crowd on its feet, is the same crowd.
static func _voiced_as(reaction: Reaction) -> Reaction:
	return Reaction.CHEER if reaction == Reaction.APPLAUSE else reaction


static func is_home(team_id: int) -> bool:
	return team_id == HOME_TEAM


# The building's horn is for its own team's goals.
static func sounds_horn(scoring_team: int) -> bool:
	return is_home(scoring_team)


static func goal(scoring_team: int) -> Reaction:
	return Reaction.CHEER if is_home(scoring_team) else Reaction.GROAN


# How each side's fans take a goal by `scoring_team`, the home team's in x and
# the visitors' in y: 1 up, -1 dejected.
static func sides(scoring_team: int) -> Vector2:
	return Vector2(1.0, -1.0) if is_home(scoring_team) else Vector2(-1.0, 1.0)


# The same for the final horn on `home_margin` goals; level, both sides are up.
static func final_sides(home_margin: int) -> Vector2:
	if home_margin == 0:
		return Vector2.ONE
	return sides(HOME_TEAM if home_margin > 0 else 1 - HOME_TEAM)


# Whose goal took the score (home, away) from `before` to `after`.
static func scorer_between(before: Vector2i, after: Vector2i) -> int:
	return 1 - HOME_TEAM if after.y > before.y else HOME_TEAM


# The shot's speed as a share of a save's range; 0 for a touch nobody rises for.
static func save_intensity(speed_m_s: float) -> float:
	if speed_m_s < SAVE_MIN_SPEED_M_S:
		return 0.0
	return clampf(inverse_lerp(SAVE_MIN_SPEED_M_S, SAVE_FULL_SPEED_M_S, speed_m_s), 0.0, 1.0)


# A goalie stopping `shooting_team`'s shot: applause for the home goalie, the
# building's "ohh" when its own shot is turned away.
static func save(shooting_team: int, speed_m_s: float) -> Reaction:
	if save_intensity(speed_m_s) <= 0.0:
		return Reaction.NONE
	return Reaction.OOH if is_home(shooting_team) else Reaction.APPLAUSE


# Iron draws the same gasp at either end.
static func post(speed_m_s: float) -> Reaction:
	return Reaction.OOH if save_intensity(speed_m_s) > 0.0 else Reaction.NONE


# A roar for a home hit; a wince when a home player takes one.
static func hit(hitter_team: int, intensity: float) -> Reaction:
	if intensity < BIG_HIT_INTENSITY:
		return Reaction.NONE
	return Reaction.ROAR if is_home(hitter_team) else Reaction.OOH


static func penalty(penalized_team: int) -> Reaction:
	return Reaction.BOO if is_home(penalized_team) else Reaction.APPLAUSE


# The building is behind its own penalty kill; the visitors' clear is nothing
# to it.
static func pk_clear(clearing_team: int) -> Reaction:
	return Reaction.APPLAUSE if is_home(clearing_team) else Reaction.NONE


# The horn at the end of a period or the game, on `home_margin` goals.
static func horn(game_over: bool, home_margin: int) -> Reaction:
	if game_over and home_margin > 0:
		return Reaction.CHEER
	return Reaction.APPLAUSE


static func level_db(reaction: Reaction, intensity: float) -> float:
	return _FULL_DB[reaction] - FAINT_DROP_DB * (1.0 - clampf(intensity, 0.0, 1.0))


static func may_repeat(seconds_since_last: float) -> bool:
	return seconds_since_last >= REPEAT_GAP_S


# What a moment does to the mood. `intensity` scales the smaller ones.
static func mood_after_goal(mood: float, scoring_team: int) -> float:
	return _bounded(mood + (MOOD_HOME_GOAL if is_home(scoring_team) else MOOD_AWAY_GOAL))


static func mood_after_hit(mood: float, hitter_team: int, intensity: float) -> float:
	if not is_home(hitter_team) or intensity < BIG_HIT_INTENSITY:
		return mood
	return _bounded(mood + MOOD_HOME_HIT * intensity)


static func mood_after_save(mood: float, shooting_team: int, speed_m_s: float) -> float:
	if is_home(shooting_team):
		return mood
	return _bounded(mood + MOOD_HOME_SAVE * save_intensity(speed_m_s))


static func mood_after_penalty(mood: float, penalized_team: int) -> float:
	return _bounded(mood + (MOOD_HOME_PENALTY if is_home(penalized_team) else MOOD_AWAY_PENALTY))


static func advance_mood(mood: float, dt: float) -> float:
	return mood * exp(-dt / MOOD_TAU_S)


static func mood_db(mood: float) -> float:
	return mood * MOOD_SWING_DB


# The share of a chance's swell the building gives the team threatening.
static func chance_weight(attacking_team: int) -> float:
	return 1.0 if is_home(attacking_team) else AWAY_CHANCE_WEIGHT


static func _bounded(mood: float) -> float:
	return clampf(mood, -1.0, 1.0)
