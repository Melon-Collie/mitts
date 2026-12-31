extends GutTest

# Who a server waits for, and when it stops waiting.

const LEADER: int = 101
const FRIEND: int = 102

var _attendance: ServerAttendance = null


func before_each() -> void:
	var config: MatchConfig = MatchConfig.from_dict({"team_size": 3, "seats": [
			{"team": 0, "slot": 0, "steam_id": str(LEADER)},
			{"team": 0, "slot": 2, "steam_id": str(FRIEND)}]})
	_attendance = ServerAttendance.new(config, 0.0)


func test_it_knows_whose_seat_is_whose() -> void:
	assert_eq(_attendance.seat_of(FRIEND).team_slot, 2)
	assert_null(_attendance.seat_of(999), "the match is not for him")


func test_it_starts_when_everyone_is_there() -> void:
	_attendance.arrive(LEADER, 11, 5.0)
	assert_eq(_attendance.step(6.0), ServerAttendance.Step.WAIT)
	_attendance.arrive(FRIEND, 12, 7.0)
	assert_eq(_attendance.step(7.0), ServerAttendance.Step.START)


func test_it_does_not_wait_for_a_straggler_for_ever() -> void:
	_attendance.arrive(LEADER, 11, 5.0)
	assert_eq(_attendance.step(5.0 + ServerAttendance.STRAGGLER_S - 0.1), ServerAttendance.Step.WAIT)
	assert_eq(_attendance.step(5.0 + ServerAttendance.STRAGGLER_S), ServerAttendance.Step.START)


func test_it_gives_up_when_nobody_comes() -> void:
	assert_eq(_attendance.step(ServerAttendance.NOBODY_S - 0.1), ServerAttendance.Step.WAIT)
	assert_eq(_attendance.step(ServerAttendance.NOBODY_S), ServerAttendance.Step.GIVE_UP)


func test_one_who_came_and_went_starts_the_wait_over() -> void:
	_attendance.arrive(LEADER, 11, 100.0)
	_attendance.leave(11, 110.0)
	assert_true(_attendance.is_empty())
	assert_eq(_attendance.step(ServerAttendance.NOBODY_S + 1.0), ServerAttendance.Step.WAIT)


func test_a_new_connection_takes_over_from_the_old_one() -> void:
	assert_eq(_attendance.arrive(LEADER, 11, 1.0), 0)
	assert_eq(_attendance.arrive(LEADER, 12, 2.0), 11)
	_attendance.leave(11, 3.0)
	assert_eq(_attendance.present(), {LEADER: 12} as Dictionary[int, int],
			"the old one timing out does not take him off")


func test_a_match_of_bots_waits_for_nobody() -> void:
	assert_eq(ServerAttendance.new(MatchConfig.new(), 0.0).step(0.0), ServerAttendance.Step.START)


func test_it_waits_for_those_who_came_to_watch() -> void:
	var config: MatchConfig = MatchConfig.from_dict({"team_size": 3,
			"seats": [{"team": 0, "slot": 0, "steam_id": str(LEADER)}], "watchers": [str(FRIEND)]})
	_attendance = ServerAttendance.new(config, 0.0)
	_attendance.arrive(LEADER, 11, 1.0)
	assert_eq(_attendance.step(2.0), ServerAttendance.Step.WAIT)
	_attendance.arrive(FRIEND, 12, 2.0)
	assert_eq(_attendance.step(2.0), ServerAttendance.Step.START)
	assert_true(_attendance.is_named(FRIEND))
	assert_null(_attendance.seat_of(FRIEND), "he has no seat")


func test_a_guest_keeps_the_match_up_without_being_one_of_the_party() -> void:
	_attendance.arrive(LEADER, 11, 1.0)
	_attendance.arrive(FRIEND, 12, 1.0)
	_attendance.arrive(999, 13, 50.0)
	assert_eq(_attendance.guest_peers(), [13] as Array[int])
	assert_eq(_attendance.named_peers(), [11, 12] as Array[int])
	_attendance.leave(11, 60.0)
	_attendance.leave(12, 60.0)
	assert_false(_attendance.is_empty())
