class_name SeasonBox
## What everybody did in the match just played, as a season keeps it.


# The skaters' lines, then the goalies'. `goalies`, `scores` and `shots` are by
# team id. Only the host has every steam id, and only the host records.
static func lines(records: Array[PlayerRecord], teams: Array[Team], goalies: Array[Dictionary],
		scores: Array[int], shots: Array[int], overtime: bool) -> Array[SeasonStatLine]:
	var all: Array[SeasonStatLine] = []
	for record: PlayerRecord in records:
		if record.team == null:
			continue
		var line: SeasonStatLine = SeasonStatLine.for_skater(_key(record), record.team.color_slot,
				record.display_name(), record.jersey_number, record.team_slot)
		line.is_human = not record.is_bot
		line.goals = record.stats.goals
		line.assists = record.stats.assists
		line.shots = record.stats.shots_on_goal
		line.hits = record.stats.hits
		line.blocks = record.stats.shots_blocked
		line.takeaways = record.stats.takeaways
		all.append(line)
	for team_id: int in 2:
		all.append(SeasonStatLine.for_goalie(teams[team_id].color_slot, goalies[team_id].name,
				goalies[team_id].number, shots[team_id], shots[1 - team_id], scores[team_id],
				scores[1 - team_id], overtime))
	return all


# Whose line the player at this machine has in the season on screen.
static func local_key() -> String:
	if GameManager.tournament.is_ours():
		return SeasonStatLine.OWNER_KEY
	return _guest_key(SteamManager.steam_id, NetworkManager.local_player_name)


static func _key(record: PlayerRecord) -> String:
	if record.is_bot:
		return SeasonStatLine.bot_key(record.team.color_slot, record.player_name)
	var steam_id: int = NetworkManager.get_peer_steam_id(record.peer_id)
	if record.is_local or (NetworkManager.is_dedicated_server and steam_id != 0
			and steam_id == NetworkManager.match_config.leader):
		return SeasonStatLine.OWNER_KEY
	return _guest_key(steam_id, record.player_name)


# A friend goes by their Steam account, or by name in a session without Steam.
static func _guest_key(steam_id: int, player_name: String) -> String:
	return "steam:%d" % steam_id if steam_id != 0 else "name:%s" % player_name
