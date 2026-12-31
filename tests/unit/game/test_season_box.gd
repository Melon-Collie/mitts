extends GutTest

# A match just played as a season keeps it: whose line each skater's stats go to,
# and what the two goalies' lines say of the game.

const _HOME: int = 3
const _AWAY: int = 8


func _team(team_id: int, club: int) -> Team:
	var team := Team.new()
	team.team_id = team_id
	team.color_slot = club
	return team


func _record(peer_id: int, slot: int, team: Team, player_name: String) -> PlayerRecord:
	var record := PlayerRecord.new(peer_id, slot, false, team)
	record.player_name = player_name
	return record


func _box(overtime: bool = false) -> Array[SeasonStatLine]:
	var teams: Array[Team] = [_team(0, _HOME), _team(1, _AWAY)]
	var host: PlayerRecord = _record(1, 0, teams[0], "Host")
	host.is_local = true
	host.stats.goals = 2
	host.stats.shots_on_goal = 5
	host.stats.takeaways = 4
	var friend: PlayerRecord = _record(77, 1, teams[0], "Friend")
	friend.stats.assists = 1
	friend.stats.hits = 3
	var bot: PlayerRecord = _record(1000, 0, teams[1], "Burke")
	bot.is_bot = true
	bot.stats.goals = 1
	bot.stats.shots_blocked = 2
	var watcher: PlayerRecord = _record(78, 0, null, "Watching")
	var goalies: Array[Dictionary] = [{"name": "Wall", "number": 31}, {"name": "Doyle", "number": 30}]
	return SeasonBox.lines([host, friend, bot, watcher], teams, goalies, [2, 1], [9, 6], overtime)


func test_every_skater_has_a_line_under_their_own_key() -> void:
	var box: Array[SeasonStatLine] = _box()
	assert_eq(box.size(), 5, "three skaters and two goalies; nobody for the watcher")
	assert_eq(box[0].key, SeasonStatLine.OWNER_KEY)
	assert_eq(box[1].key, "name:Friend", "no Steam account in this session")
	assert_eq(box[2].key, SeasonStatLine.bot_key(_AWAY, "Burke"),
			"the key the same bot has in a simulated game")
	assert_true(box[1].is_human)
	assert_false(box[2].is_human)


func test_the_counts_come_across() -> void:
	var box: Array[SeasonStatLine] = _box()
	assert_eq([box[0].goals, box[0].shots, box[0].takeaways], [2, 5, 4])
	assert_eq([box[1].assists, box[1].hits], [1, 3])
	assert_eq([box[2].goals, box[2].blocks, box[2].club], [1, 2, _AWAY])


func test_each_goalie_faces_the_other_sides_shots() -> void:
	var box: Array[SeasonStatLine] = _box()
	var home: SeasonStatLine = box[3]
	var away: SeasonStatLine = box[4]
	assert_eq([home.club, home.shots_against, home.goals_against, home.wins], [_HOME, 6, 1, 1])
	assert_eq([away.club, away.shots_against, away.goals_against, away.losses], [_AWAY, 9, 2, 1])
	assert_eq([home.team_shots, away.team_shots], [9, 6])


func test_a_loss_in_overtime_is_its_own_column() -> void:
	var away: SeasonStatLine = _box(true)[4]
	assert_eq([away.losses, away.overtime_losses], [0, 1])


func test_on_a_server_the_leaders_line_is_the_owners() -> void:
	NetworkManager.start_server()
	NetworkManager.match_config = MatchConfig.new()
	NetworkManager.match_config.leader = 501
	NetworkManager._peer_steam_ids[21] = 501
	NetworkManager._peer_steam_ids[22] = 502
	var teams: Array[Team] = [_team(0, _HOME), _team(1, _AWAY)]
	var goalies: Array[Dictionary] = [{"name": "Wall", "number": 31}, {"name": "Doyle", "number": 30}]
	var box: Array[SeasonStatLine] = SeasonBox.lines([_record(21, 0, teams[0], "Leader"),
			_record(22, 1, teams[0], "Friend")], teams, goalies, [2, 1], [9, 6], false)
	NetworkManager.reset()
	assert_eq([box[0].key, box[1].key], [SeasonStatLine.OWNER_KEY, "steam:502"])
