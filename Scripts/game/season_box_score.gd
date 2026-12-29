class_name SeasonBoxScore
## The box score a season keeps of a match somebody played, off the host's settled
## counters.

const _HOST_PEER: int = 1
const _STATS: Dictionary[SeasonStatLine.Stat, StringName] = {
	SeasonStatLine.Stat.GOALS: &"goals",
	SeasonStatLine.Stat.ASSISTS: &"assists",
	SeasonStatLine.Stat.SHOTS: &"shots_on_goal",
	SeasonStatLine.Stat.HITS: &"hits",
	SeasonStatLine.Stat.BLOCKS: &"shots_blocked",
	SeasonStatLine.Stat.TAKEAWAYS: &"takeaways",
	SeasonStatLine.Stat.GAME_WINNERS: &"game_winning_goals",
	SeasonStatLine.Stat.PIM_SECONDS: &"pim_seconds",
	SeasonStatLine.Stat.PP_GOALS: &"pp_goals",
}


# `clubs` and `goalies` are by side; `steam_id_of` takes a peer id. Whoever is on
# the ice at the horn has a line: a player who left took theirs with them.
static func of_match(records: Array[PlayerRecord], final: GameStateMachine, clubs: Array[int],
		goalies: Array[Dictionary], steam_id_of: Callable) -> Array[SeasonStatLine]:
	var skaters: Array[SeasonStatLine] = []
	for record: PlayerRecord in records:
		if record.team == null:
			continue
		var line := SeasonStatLine.new(SeasonStatLine.Kind.SKATER, clubs[record.team.team_id])
		line.person = _person(record, steam_id_of)
		line.player_name = record.display_name()
		line.number = record.jersey_number
		line.slot = record.team_slot
		line.add(SeasonStatLine.Stat.GAMES)
		for stat: SeasonStatLine.Stat in _STATS:
			line.add(stat, record.stats.get(_STATS[stat]))
		skaters.append(line)
	var sides: Array[SeasonGameSide] = []
	for team_id: int in 2:
		var side := SeasonGameSide.new(clubs[team_id], final.scores[team_id])
		side.shots = final.team_shots[team_id]
		side.power_plays = final.power_plays[team_id]
		side.power_play_goals = final.power_play_goals[team_id]
		side.goalie = goalies[team_id]
		sides.append(side)
	return SeasonStatRules.close_box(skaters, sides)


# A guest playing without Steam is told apart by name.
static func _person(record: PlayerRecord, steam_id_of: Callable) -> int:
	if record.is_bot:
		return SeasonStatLine.BOT
	if record.peer_id == _HOST_PEER:
		return SeasonStatLine.HOST
	var steam_id: int = steam_id_of.call(record.peer_id)
	return steam_id if steam_id != 0 else record.display_name().hash() + 1
