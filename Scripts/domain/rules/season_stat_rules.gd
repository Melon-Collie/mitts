class_name SeasonStatRules
## A season's league stats, read off its books and its table: what each column
## is, and who leads it.

enum Column {
	GAMES, GOALS, ASSISTS, POINTS, SHOTS, SHOOTING, HITS, BLOCKS, TAKEAWAYS,
	WINS, LOSSES, OVERTIME_LOSSES, SHOTS_AGAINST, SAVES, SAVE_SHARE, GOALS_AGAINST_AVERAGE, SHUTOUTS,
	GOALS_A_GAME, GOALS_AGAINST_A_GAME, SHOTS_A_GAME, SHOTS_AGAINST_A_GAME, HITS_A_GAME,
	BLOCKS_A_GAME,
}

const SKATER_COLUMNS: Array[Column] = [
	Column.GAMES, Column.GOALS, Column.ASSISTS, Column.POINTS, Column.SHOTS, Column.SHOOTING,
	Column.HITS, Column.BLOCKS, Column.TAKEAWAYS,
]
const GOALIE_COLUMNS: Array[Column] = [
	Column.GAMES, Column.WINS, Column.LOSSES, Column.OVERTIME_LOSSES, Column.SHOTS_AGAINST,
	Column.SAVES, Column.SAVE_SHARE, Column.GOALS_AGAINST_AVERAGE, Column.SHUTOUTS,
]
const TEAM_COLUMNS: Array[Column] = [
	Column.GAMES, Column.GOALS_A_GAME, Column.GOALS_AGAINST_A_GAME, Column.SHOTS_A_GAME,
	Column.SHOTS_AGAINST_A_GAME, Column.SHOOTING, Column.SAVE_SHARE, Column.HITS_A_GAME,
	Column.BLOCKS_A_GAME,
]
# Where the leader has the fewest.
const _FEWEST_FIRST: Array[Column] = [
	Column.GOALS_AGAINST_AVERAGE, Column.GOALS_AGAINST_A_GAME, Column.SHOTS_AGAINST_A_GAME,
	Column.LOSSES, Column.OVERTIME_LOSSES,
]
# What a rate with nothing under it reads as: behind everybody, and never shown.
const NO_VALUE: float = -1.0


# A player's number in `column`, or a club's when `line` is one of team_lines'.
static func value(line: SeasonStatLine, column: Column) -> float:
	var played: int = line.games
	match column:
		Column.GAMES:
			return played
		Column.GOALS:
			return line.goals
		Column.ASSISTS:
			return line.assists
		Column.POINTS:
			return line.points()
		Column.SHOTS:
			return line.shots
		Column.SHOOTING:
			return _rate(line.goals, line.shots)
		Column.HITS:
			return line.hits
		Column.BLOCKS:
			return line.blocks
		Column.TAKEAWAYS:
			return line.takeaways
		Column.WINS:
			return line.wins
		Column.LOSSES:
			return line.losses
		Column.OVERTIME_LOSSES:
			return line.overtime_losses
		Column.SHOTS_AGAINST:
			return line.shots_against
		Column.SAVES:
			return line.saves()
		Column.SAVE_SHARE:
			return _rate(line.saves(), line.shots_against)
		Column.GOALS_AGAINST_AVERAGE, Column.GOALS_AGAINST_A_GAME:
			return _rate(line.goals_against, played)
		Column.SHUTOUTS:
			return line.shutouts
		Column.GOALS_A_GAME:
			return _rate(line.goals, played)
		Column.SHOTS_A_GAME:
			return _rate(line.shots, played)
		Column.SHOTS_AGAINST_A_GAME:
			return _rate(line.shots_against, played)
		Column.HITS_A_GAME:
			return _rate(line.hits, played)
		Column.BLOCKS_A_GAME:
			return _rate(line.blocks, played)
	return NO_VALUE


# `lines` with the leader in `column` first. Level players go by points, then
# goals, wins, and last the key, so the order never depends on the sort.
static func ranked(lines: Array[SeasonStatLine], column: Column) -> Array[SeasonStatLine]:
	var order: Array[SeasonStatLine] = lines.duplicate()
	var fewest: bool = _FEWEST_FIRST.has(column)
	order.sort_custom(func(a: SeasonStatLine, b: SeasonStatLine) -> bool:
		var of_a: float = value(a, column)
		var of_b: float = value(b, column)
		if of_a != of_b:
			if of_a == NO_VALUE or of_b == NO_VALUE:
				return of_b == NO_VALUE
			return of_a < of_b if fewest else of_a > of_b
		if a.points() != b.points():
			return a.points() > b.points()
		if a.goals != b.goals:
			return a.goals > b.goals
		if a.wins != b.wins:
			return a.wins > b.wins
		return a.key < b.key)
	return order


# A line a club that has played in `book`: its skaters' numbers added up over its
# goalie's. The goals and shots are the goalie's count of his club's, which has
# those of a player who left in the middle of a game.
static func team_lines(book: SeasonStatBook) -> Array[SeasonStatLine]:
	var by_club: Dictionary[int, SeasonStatLine] = {}
	for goalie: SeasonStatLine in book.goalies():
		var team: SeasonStatLine = SeasonStatLine.from_variant(goalie.to_array())
		team.key = str(goalie.club)
		team.goals = goalie.team_goals
		team.shots = goalie.team_shots
		by_club[goalie.club] = team
	for skater: SeasonStatLine in book.skaters():
		if not by_club.has(skater.club):
			continue
		var team: SeasonStatLine = by_club[skater.club]
		team.assists += skater.assists
		team.hits += skater.hits
		team.blocks += skater.blocks
		team.takeaways += skater.takeaways
	var lines: Array[SeasonStatLine] = []
	lines.assign(by_club.values())
	return lines


static func _rate(of: int, over: int) -> float:
	return of / float(over) if over > 0 else NO_VALUE
