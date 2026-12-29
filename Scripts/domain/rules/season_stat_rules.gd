class_name SeasonStatRules
## The statistics of a season's games: a box score for every game nobody played,
## to the score SeasonRules or TournamentRules gave it, and the orders its tables
## and leaders are read in.
##
## A club's own bots play its simulated games (BotIdentityRegistry). Its share of
## the goals falls by position and by each player's form, drawn once a season, so
## some players have better years than others without any club being stronger.

const Stat := SeasonStatLine.Stat

# What each lineup slot does a minute of play, measured over 36 minutes a slot of
# bots against each other at Normal under Arcade rules, with the two wings (and the
# two defensemen) taken together. SHOTS are the ones saved; GOALS and ASSISTS are
# only shares of the team's.
const _RATES_3V3: Dictionary[Stat, Array] = {
	Stat.GOALS: [1.0, 1.0, 1.0],
	Stat.ASSISTS: [0.8, 1.0, 0.8],
	Stat.SHOTS: [0.27, 0.42, 0.27],
	Stat.HITS: [0.24, 0.1, 0.24],
	Stat.BLOCKS: [0.05, 0.05, 0.05],
	Stat.TAKEAWAYS: [0.34, 0.34, 0.34],
}
const _RATES_5V5: Dictionary[Stat, Array] = {
	Stat.GOALS: [1.0, 1.0, 1.0, 0.55, 0.55],
	Stat.ASSISTS: [1.0, 1.0, 1.0, 0.45, 0.45],
	Stat.SHOTS: [0.25, 0.25, 0.25, 0.11, 0.11],
	Stat.HITS: [0.07, 0.07, 0.07, 0.04, 0.04],
	Stat.BLOCKS: [0.03, 0.03, 0.03, 0.03, 0.03],
	Stat.TAKEAWAYS: [0.22, 0.22, 0.22, 0.22, 0.22],
}
# How often a goal has a first assist, and one that has a first a second: 0.8
# assists a goal between them.
const _ASSIST_CHANCES: Array[float] = [0.6, 0.35]
# Under NHL rules: minors a skater a minute, from the one that bots took in 180, and
# how often a power play scores, which is an estimate.
const _MINORS: float = 0.006
const _POWER_PLAY_SCORES: float = 0.2

# A club's own of these are its skaters' added up.
const _SUMMED: Array[Stat] = [Stat.HITS, Stat.BLOCKS, Stat.TAKEAWAYS, Stat.PIM_SECONDS]

# How far apart players' forms are: the spread of the logarithm.
const _FORM_SPREAD: float = 0.35


# Counts every game played but not counted yet, but for the player's own, which
# only a match can have the statistics of.
static func catch_up(state: SeasonState) -> void:
	for game: int in state.game_count():
		if state.is_played(game) and not state.stats.is_counted(game):
			state.stats.count_game(game, _box_unless_players(state, "season", game,
					[SeasonRules.home_club(state, game), SeasonRules.away_club(state, game)],
					[state.home_score(game), state.away_score(game)]))
	for game: int in TournamentState.GAME_COUNT:
		if state.cup.is_played(game) and not state.playoff_stats.is_counted(game):
			state.playoff_stats.count_game(game, _box_unless_players(state, "playoffs", game,
					[TournamentRules.home_club(state.cup, game),
							TournamentRules.away_club(state.cup, game)],
					[state.cup.home_score(game), state.cup.away_score(game)]))


# A whole box score from its skaters' lines and each team's totals (side 0 home):
# adds the goalies' lines and the clubs'.
static func close_box(skaters: Array[SeasonStatLine], sides: Array[SeasonGameSide]) -> Array[SeasonStatLine]:
	var box: Array[SeasonStatLine] = skaters.duplicate()
	for i: int in 2:
		var us: SeasonGameSide = sides[i]
		var them: SeasonGameSide = sides[1 - i]
		var goalie := SeasonStatLine.new(SeasonStatLine.Kind.GOALIE, us.club)
		goalie.player_name = us.goalie.name
		goalie.number = us.goalie.number
		var team := SeasonStatLine.new(SeasonStatLine.Kind.CLUB, us.club)
		for line: SeasonStatLine in [goalie, team]:
			line.add(Stat.GAMES)
			line.add(Stat.WINS, 1 if us.goals > them.goals else 0)
			line.add(Stat.GOALS_AGAINST, them.goals)
			line.add(Stat.SHOTS_AGAINST, maxi(them.shots, them.goals))
			line.add(Stat.SHUTOUTS, 1 if them.goals == 0 else 0)
		team.add(Stat.GOALS, us.goals)
		team.add(Stat.SHOTS, maxi(us.shots, us.goals))
		team.add(Stat.PP_CHANCES, us.power_plays)
		team.add(Stat.PP_GOALS, us.power_play_goals)
		team.add(Stat.KILLS_FACED, them.power_plays)
		team.add(Stat.PP_GOALS_AGAINST, them.power_play_goals)
		for line: SeasonStatLine in skaters:
			if line.club == us.club:
				for stat: Stat in _SUMMED:
					team.add(stat, line.count(stat))
		box.append(goalie)
		box.append(team)
	return box


# The box score of a game nobody played, to its score. Seeded from the season's
# seed and the game alone, so it does not depend on when it is counted.
static func simulated_box(state: SeasonState, stage: String, game: int, clubs: Array[int],
		goals: Array[int]) -> Array[SeasonStatLine]:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([state.rng_seed, "box", stage, game])
	var settings: TournamentState = state.cup
	var rates: Dictionary[Stat, Array] = _RATES_5V5 if settings.team_size >= 5 else _RATES_3V3
	var minutes: float = settings.num_periods * settings.period_duration / 60.0
	var skaters: Array[SeasonStatLine] = []
	var sides: Array[SeasonGameSide] = []
	for i: int in 2:
		var line: Array[SeasonStatLine] = _dressed(clubs[i], settings.team_size)
		var scoring: Array[float] = []
		for skater: SeasonStatLine in line:
			scoring.append(_form(state, skater, "scoring"))
			var grit: float = _form(state, skater, "grit")
			for stat: Stat in [Stat.HITS, Stat.BLOCKS, Stat.TAKEAWAYS]:
				skater.add(stat, _poisson(rng, rates[stat][skater.slot] * grit * minutes))
		var side := SeasonGameSide.new(clubs[i], goals[i])
		side.shots = goals[i]
		_score_goals(rng, line, scoring, rates, goals[i], goals[1 - i])
		for i_skater: int in line.size():
			var saved: int = _poisson(rng, rates[Stat.SHOTS][line[i_skater].slot] \
					* scoring[i_skater] * minutes)
			line[i_skater].add(Stat.SHOTS, saved)
			side.shots += saved
		sides.append(side)
		skaters.append_array(line)
	if PenaltyRules.calls_fouls(settings.rule_set, false):
		_call_penalties(rng, skaters, sides, settings)
	return close_box(skaters, sides)


# Leaders and tables: most (or, for goals against, fewest) of a number first, and
# level rows by the fewer games, then the name.
static func ranked(lines: Array[SeasonStatLine], value: Callable,
		fewest_first: bool = false) -> Array[SeasonStatLine]:
	var order: Array[SeasonStatLine] = lines.duplicate()
	order.sort_custom(func(a: SeasonStatLine, b: SeasonStatLine) -> bool:
		var of_a: float = value.call(a)
		var of_b: float = value.call(b)
		if not is_equal_approx(of_a, of_b):
			return (of_a < of_b) == fewest_first
		if a.count(Stat.GAMES) != b.count(Stat.GAMES):
			return a.count(Stat.GAMES) < b.count(Stat.GAMES)
		if a.player_name != b.player_name:
			return a.player_name < b.player_name
		return a.club < b.club)
	return order


static func _box_unless_players(state: SeasonState, stage: String, game: int,
		clubs: Array[int], goals: Array[int]) -> Array[SeasonStatLine]:
	if clubs.has(state.cup.player_club):
		return []
	return simulated_box(state, stage, game, clubs, goals)


# The bots a club puts out, one a lineup slot, each with a game played.
static func _dressed(club: int, team_size: int) -> Array[SeasonStatLine]:
	var line: Array[SeasonStatLine] = []
	var club_name: String = TeamColorRegistry.get_preset_name(club)
	for slot: int in team_size:
		var card: Dictionary = BotIdentityRegistry.club_player(club_name, slot, team_size)
		if card.is_empty():
			card = BotIdentityRegistry.fallback_identity(slot)
		var skater := SeasonStatLine.new(SeasonStatLine.Kind.SKATER, club)
		skater.player_name = card.name
		skater.number = card.number
		skater.slot = slot
		skater.add(Stat.GAMES)
		line.append(skater)
	return line


static func _form(state: SeasonState, skater: SeasonStatLine, part: String) -> float:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([state.rng_seed, "form", part, skater.club, skater.player_name])
	return exp(rng.randfn(0.0, _FORM_SPREAD))


# Every goal is somebody's, and a shot of his, with up to two others' assists. The
# goal that put the winners past the losers' last is the game winner.
static func _score_goals(rng: RandomNumberGenerator, line: Array[SeasonStatLine],
		scoring: Array[float], rates: Dictionary[Stat, Array], goals: int, conceded: int) -> void:
	for goal: int in goals:
		var on_it: Array[int] = []
		var scorer: int = _pick(rng, line, scoring, rates[Stat.GOALS], on_it)
		line[scorer].add(Stat.GOALS)
		line[scorer].add(Stat.SHOTS)
		if goal == conceded:
			line[scorer].add(Stat.GAME_WINNERS)
		for chance: float in _ASSIST_CHANCES:
			on_it.append(scorer)
			if rng.randf() >= chance:
				break
			scorer = _pick(rng, line, scoring, rates[Stat.ASSISTS], on_it)
			line[scorer].add(Stat.ASSISTS)


# One of the line by position and form, but none of `taken`.
static func _pick(rng: RandomNumberGenerator, line: Array[SeasonStatLine], scoring: Array[float],
		weights: Array, taken: Array[int]) -> int:
	var odds := PackedFloat32Array()
	for i: int in line.size():
		odds.append(0.0 if taken.has(i) else weights[line[i].slot] * scoring[i])
	return rng.rand_weighted(odds)


static func _call_penalties(rng: RandomNumberGenerator, skaters: Array[SeasonStatLine],
		sides: Array[SeasonGameSide], settings: TournamentState) -> void:
	var minor: int = roundi(PenaltyRules.minor_seconds(settings.period_duration))
	var minutes: float = settings.num_periods * settings.period_duration / 60.0
	var puts_a_man_up: bool = not PenaltyRules.awards_penalty_shot(settings.team_size)
	for skater: SeasonStatLine in skaters:
		var called: int = _poisson(rng, _MINORS * minutes)
		skater.add(Stat.PIM_SECONDS, called * minor)
		if puts_a_man_up:
			sides[1 if skater.club == sides[0].club else 0].power_plays += called
	for side: SeasonGameSide in sides:
		for _chance: int in side.power_plays:
			if side.power_play_goals < side.goals and rng.randf() < _POWER_PLAY_SCORES:
				side.power_play_goals += 1
		var left: int = side.power_play_goals
		for skater: SeasonStatLine in skaters:
			if skater.club == side.club:
				var his: int = mini(left, skater.count(Stat.GOALS))
				skater.add(Stat.PP_GOALS, his)
				left -= his


# Knuth's, as TournamentRules draws goals.
static func _poisson(rng: RandomNumberGenerator, expected: float) -> int:
	var none: float = exp(-expected)
	var count: int = 0
	var chance: float = rng.randf()
	while chance > none:
		count += 1
		chance *= rng.randf()
	return count
