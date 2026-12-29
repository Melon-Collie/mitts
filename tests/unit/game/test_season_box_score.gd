extends GutTest

# SeasonBoxScore: a finished match's counters as a season keeps them.

const Stat := SeasonStatLine.Stat


func _record(peer_id: int, team: Team, slot: int, goals: int, is_bot: bool) -> PlayerRecord:
	var record := PlayerRecord.new(peer_id, slot, false, team)
	record.player_name = "P%d" % peer_id
	record.is_bot = is_bot
	record.stats.goals = goals
	record.stats.shots_on_goal = goals + 1
	return record


func test_a_match_is_kept_by_person_and_club() -> void:
	var teams: Array[Team] = [Team.new(), Team.new()]
	teams[1].team_id = 1
	var records: Array[PlayerRecord] = [
		_record(1, teams[0], 0, 2, false), _record(77, teams[0], 1, 1, false),
		_record(78, teams[0], 2, 0, false), _record(10_005, teams[1], 0, 1, true)]
	var final := GameStateMachine.new()
	final.scores[0] = 3
	final.scores[1] = 1
	final.team_shots[0] = 6
	final.team_shots[1] = 2
	var goalies: Array[Dictionary] = [{"name": "A", "number": 1}, {"name": "B", "number": 2}]
	var box: Array[SeasonStatLine] = SeasonBoxScore.of_match(records, final, [4, 7], goalies,
			func(peer_id: int) -> int: return 5000 if peer_id == 77 else 0)
	assert_eq(box.size(), 8, "four skaters, two goalies, two clubs")
	assert_eq(box[0].person, SeasonStatLine.HOST)
	assert_eq(box[0].club, 4)
	assert_eq(box[0].count(Stat.GOALS), 2)
	assert_eq(box[0].count(Stat.SHOTS), 3)
	assert_eq(box[1].person, 5000)
	assert_ne(box[2].person, SeasonStatLine.BOT, "a guest without Steam is still a person")
	assert_eq(box[3].person, SeasonStatLine.BOT)
	var home_goalie: SeasonStatLine = box[4]
	assert_eq(home_goalie.player_name, "A")
	assert_eq(home_goalie.count(Stat.SHOTS_AGAINST), 2)
	assert_eq(home_goalie.count(Stat.GOALS_AGAINST), 1)
	assert_eq(home_goalie.count(Stat.WINS), 1)


func test_every_stat_read_is_one_a_player_has() -> void:
	var stats := PlayerStats.new()
	for property: StringName in SeasonBoxScore._STATS.values():
		assert_true(property in stats, String(property))
