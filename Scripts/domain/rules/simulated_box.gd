class_name SimulatedBox
## Who did what in a game nobody played: its score, already settled, shared out
## among the two clubs' own rosters as their bots share out a real one.

# What a lineup slot's bot does, C, LW, RW, LD, RD, at Normal under Arcade rules
# (tools/box_rate_report.py). Off 64 minutes a side at 3v3 and 48 at 5v5: good for
# the minute rates of a whole side, thin for telling one slot from another, so
# slots that mirror each other share a rate.
# Its part of its club's goals and of the assists on them.
const _GOAL_SHARE_3V3: Array[float] = [0.34, 0.33, 0.33]
const _GOAL_SHARE_5V5: Array[float] = [0.25, 0.22, 0.22, 0.155, 0.155]
const _ASSIST_SHARE_3V3: Array[float] = [0.32, 0.34, 0.34]
const _ASSIST_SHARE_5V5: Array[float] = [0.24, 0.2, 0.2, 0.18, 0.18]
# A minute of play each: shots on goal that are saved, hits, blocks, takeaways.
const _SAVED_SHOTS_3V3: Array[float] = [0.28, 0.27, 0.27]
const _SAVED_SHOTS_5V5: Array[float] = [0.21, 0.13, 0.13, 0.2, 0.2]
const _HITS_3V3: Array[float] = [0.2, 0.21, 0.21]
const _HITS_5V5: Array[float] = [0.12, 0.11, 0.11, 0.12, 0.12]
const _BLOCKS_3V3: Array[float] = [0.005, 0.005, 0.005]
const _BLOCKS_5V5: Array[float] = [0.02, 0.02, 0.02, 0.06, 0.06]
const _TAKEAWAYS_3V3: Array[float] = [0.33, 0.33, 0.33]
const _TAKEAWAYS_5V5: Array[float] = [0.17, 0.23, 0.23, 0.21, 0.21]
# How often a goal has a first assist, and one with a first has a second.
const _ASSISTED_3V3: float = 0.75
const _ASSISTED_5V5: float = 0.7
const _TWICE_ASSISTED_3V3: float = 0.5
const _TWICE_ASSISTED_5V5: float = 0.5

# How far a player's scoring strays from his slot's over one season, as the
# spread of its logarithm: two men in three within a quarter of it. The bots
# share one skill, so without it a long season's leaders are its centers.
const FORM_SPREAD: float = 0.25


# Both clubs' lines, goalies included, for a game that ended `score` (home, away).
# `settings` has the size and length of the match; `season_seed` draws the form
# everybody is in.
static func lines(game_seed: int, season_seed: int, settings: TournamentState, home: int,
		away: int, score: Vector2i, overtime: bool) -> Array[SeasonStatLine]:
	var rng := RandomNumberGenerator.new()
	rng.seed = game_seed
	var minutes: float = settings.num_periods * settings.period_duration / 60.0
	var both: Array[SeasonStatLine] = _side(rng, season_seed, home, settings.team_size, minutes,
			score.x)
	var visitors: Array[SeasonStatLine] = _side(rng, season_seed, away, settings.team_size,
			minutes, score.y)
	var home_shots: int = _shots(both)
	var away_shots: int = _shots(visitors)
	both.append_array(visitors)
	both.append(_goalie(home, home_shots, away_shots, score.x, score.y, overtime))
	both.append(_goalie(away, away_shots, home_shots, score.y, score.x, overtime))
	return both


static func _side(rng: RandomNumberGenerator, season_seed: int, club: int, team_size: int,
		minutes: float, goals: int) -> Array[SeasonStatLine]:
	var fives: bool = team_size >= 5
	var side: Array[SeasonStatLine] = []
	var scoring: Array[float] = []
	var passing: Array[float] = []
	for slot: int in team_size:
		var man: SeasonStatLine = _skater(club, slot, team_size)
		var form: float = _form(season_seed, man.key)
		scoring.append(form * (_GOAL_SHARE_5V5 if fives else _GOAL_SHARE_3V3)[slot])
		passing.append(form * (_ASSIST_SHARE_5V5 if fives else _ASSIST_SHARE_3V3)[slot])
		man.shots = TournamentRules.poisson(rng,
				minutes * form * (_SAVED_SHOTS_5V5 if fives else _SAVED_SHOTS_3V3)[slot])
		man.hits = TournamentRules.poisson(rng, minutes * (_HITS_5V5 if fives else _HITS_3V3)[slot])
		man.blocks = TournamentRules.poisson(rng,
				minutes * (_BLOCKS_5V5 if fives else _BLOCKS_3V3)[slot])
		man.takeaways = TournamentRules.poisson(rng,
				minutes * (_TAKEAWAYS_5V5 if fives else _TAKEAWAYS_3V3)[slot])
		side.append(man)
	for _goal: int in goals:
		var scorer: int = _pick(rng, scoring, [])
		side[scorer].goals += 1
		side[scorer].shots += 1
		if rng.randf() >= (_ASSISTED_5V5 if fives else _ASSISTED_3V3):
			continue
		var first: int = _pick(rng, passing, [scorer])
		side[first].assists += 1
		if rng.randf() < (_TWICE_ASSISTED_5V5 if fives else _TWICE_ASSISTED_3V3):
			side[_pick(rng, passing, [scorer, first])].assists += 1
	return side


static func _skater(club: int, slot: int, team_size: int) -> SeasonStatLine:
	var man: Dictionary = BotIdentityRegistry.club_player(TeamColorRegistry.get_preset_name(club),
			slot, team_size)
	if man.is_empty():
		man = BotIdentityRegistry.fallback_identity(slot)
	return SeasonStatLine.for_skater(SeasonStatLine.bot_key(club, man.name), club, man.name,
			man.number, slot)


static func _goalie(club: int, taken: int, faced: int, scored: int, conceded: int,
		overtime: bool) -> SeasonStatLine:
	var man: Dictionary = BotIdentityRegistry.club_goalie(TeamColorRegistry.get_preset_name(club))
	return SeasonStatLine.for_goalie(club, man.name, man.number, taken, faced, scored, conceded,
			overtime)


static func _form(season_seed: int, key: String) -> float:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([season_seed, "form", key])
	return exp(rng.randfn(0.0, FORM_SPREAD))


static func _shots(side: Array[SeasonStatLine]) -> int:
	var shots: int = 0
	for man: SeasonStatLine in side:
		shots += man.shots
	return shots


# An index drawn by weight, never one of `out`.
static func _pick(rng: RandomNumberGenerator, weights: Array[float], out: Array[int]) -> int:
	var total: float = 0.0
	for i: int in weights.size():
		total += 0.0 if out.has(i) else weights[i]
	var left: float = rng.randf() * total
	var last: int = 0
	for i: int in weights.size():
		if out.has(i):
			continue
		last = i
		left -= weights[i]
		if left < 0.0:
			break
	return last
