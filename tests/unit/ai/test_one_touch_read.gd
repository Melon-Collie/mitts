extends GutTest

# AIOneTouchRead: when a skater reaching a loose puck has no time to catch it,
# and where he strikes it to.

const SELF_ID := 1
const OPP_ID := 11
var _team_map := {1: 0, 11: 1}
# Team 0 defends +z and attacks -z.
const OWN_DIR: float = 1.0
const CONTROL_S: float = 0.05 + AIOneTouchRead.RELEASE_S


func _snap(opp_pos: Vector3, opp_vel: Vector3 = Vector3.ZERO) -> WorldSnapshot:
	var s := WorldSnapshot.new()
	s.puck_state = PuckNetworkState.new()
	s.skater_states[SELF_ID] = SkaterNetworkState.new()
	var opp := SkaterNetworkState.new()
	opp.position = opp_pos
	opp.velocity = opp_vel
	s.skater_states[OPP_ID] = opp
	return s


func test_a_puck_inside_reach_is_met_now() -> void:
	assert_eq(AIOneTouchRead.meet_time(Vector3.ZERO, Vector3.ZERO,
			Vector3(1.0, 0.0, 0.0), Vector3.ZERO, 1.5), 0.0)


func test_a_puck_sliding_in_is_met_when_it_reaches_the_blade() -> void:
	var t: float = AIOneTouchRead.meet_time(Vector3.ZERO, Vector3.ZERO,
			Vector3(4.5, 0.0, 0.0), Vector3(-6.0, 0.0, 0.0), 1.5)
	assert_almost_eq(t, 0.5, 0.001)


func test_skating_onto_a_still_puck_meets_it_too() -> void:
	var t: float = AIOneTouchRead.meet_time(Vector3.ZERO, Vector3(5.0, 0.0, 0.0),
			Vector3(4.0, 0.0, 0.0), Vector3.ZERO, 1.5)
	assert_almost_eq(t, 0.5, 0.001)


func test_a_puck_going_away_or_wide_is_never_met() -> void:
	assert_eq(AIOneTouchRead.meet_time(Vector3.ZERO, Vector3.ZERO,
			Vector3(4.0, 0.0, 0.0), Vector3(3.0, 0.0, 0.0), 1.5), INF)
	assert_eq(AIOneTouchRead.meet_time(Vector3.ZERO, Vector3.ZERO,
			Vector3(4.0, 0.0, 3.0), Vector3(-6.0, 0.0, 0.0), 1.5), INF)


func test_an_opponent_on_top_of_the_puck_leaves_no_time() -> void:
	var meet := Vector3(0.0, 0.0, 15.0)
	assert_true(AIOneTouchRead.no_time_to_catch(_snap(Vector3(1.5, 0.0, 15.0)), 0,
			_team_map, {}, meet, Vector3.ZERO, 0.1, CONTROL_S))


func test_an_opponent_across_the_zone_leaves_time() -> void:
	var meet := Vector3(0.0, 0.0, 15.0)
	assert_false(AIOneTouchRead.no_time_to_catch(_snap(Vector3(10.0, 0.0, 5.0)), 0,
			_team_map, {}, meet, Vector3.ZERO, 0.1, CONTROL_S))


func test_a_trailer_he_is_skating_away_from_leaves_time() -> void:
	# Three metres behind and standing, with the catcher at full stride away.
	var meet := Vector3(0.0, 0.0, 0.0)
	assert_false(AIOneTouchRead.no_time_to_catch(_snap(Vector3(0.0, 0.0, 5.0)), 0,
			_team_map, {}, meet, Vector3(0.0, 0.0, -7.0), 0.05, CONTROL_S))
	# The same man standing where the catch carries the puck is on it.
	assert_true(AIOneTouchRead.no_time_to_catch(_snap(Vector3(0.0, 0.0, -2.5)), 0,
			_team_map, {}, meet, Vector3(0.0, 0.0, -7.0), 0.05, CONTROL_S))


func test_a_man_down_or_a_teammate_is_no_pressure() -> void:
	var meet := Vector3(0.0, 0.0, 15.0)
	var down: WorldSnapshot = _snap(Vector3(1.5, 0.0, 15.0))
	down.skater_states[OPP_ID].knockdown_timer = 1.0
	assert_false(AIOneTouchRead.no_time_to_catch(down, 0, _team_map, {}, meet,
			Vector3.ZERO, 0.1, CONTROL_S))
	assert_false(AIOneTouchRead.no_time_to_catch(_snap(Vector3(1.5, 0.0, 15.0)), 1,
			_team_map, {}, meet, Vector3.ZERO, 0.1, CONTROL_S))


func test_in_the_slot_the_strike_goes_at_their_net() -> void:
	var meet := Vector3(1.0, 0.0, -22.0)
	var to: Vector3 = AIOneTouchRead.strike_target(_snap(Vector3(2.0, 0.0, -22.0)), 0,
			_team_map, meet, OWN_DIR)
	assert_eq(to, Vector3(0.0, 0.0, -GameRules.GOAL_LINE_Z))


func test_behind_their_line_there_is_nowhere_to_send_it() -> void:
	var meet := Vector3(-1.3, 0.0, -GameRules.GOAL_LINE_Z - 0.3)
	assert_false(AIOneTouchRead.strike_target(_snap(Vector3(-2.0, 0.0, -27.0)), 0,
			_team_map, meet, OWN_DIR).is_finite())


func test_in_our_end_it_goes_up_the_nearer_wall() -> void:
	var meet := Vector3(4.0, 0.0, 20.0)
	var to: Vector3 = AIOneTouchRead.strike_target(_snap(Vector3(4.0, 0.0, 22.0)), 0,
			_team_map, meet, OWN_DIR)
	assert_gt(to.x, 10.0, "the wall on his side")
	assert_lt(to.z, meet.z, "up the ice, away from our net")


func test_a_forechecker_on_that_wall_sends_it_up_the_other() -> void:
	var meet := Vector3(4.0, 0.0, 20.0)
	# Standing on the line from the puck to the near wall's point.
	var on_line: Vector3 = meet.lerp(Vector3(GameRules.INNER_HALF_WIDTH, 0.0,
			20.0 - AIOneTouchRead.CLEAR_UP_ICE_M), 0.3)
	var to: Vector3 = AIOneTouchRead.strike_target(_snap(on_line), 0, _team_map, meet,
			OWN_DIR)
	assert_lt(to.x, -10.0)
	assert_lt(to.z, meet.z)


func test_our_end_is_never_cleared_up_the_middle() -> void:
	# Both walls' lines have a man on them and the middle is empty.
	var meet := Vector3(0.0, 0.0, 20.0)
	var s: WorldSnapshot = _snap(meet.lerp(Vector3(GameRules.INNER_HALF_WIDTH, 0.0,
			20.0 - AIOneTouchRead.CLEAR_UP_ICE_M), 0.3))
	var other := SkaterNetworkState.new()
	other.position = meet.lerp(Vector3(-GameRules.INNER_HALF_WIDTH, 0.0,
			20.0 - AIOneTouchRead.CLEAR_UP_ICE_M), 0.3)
	s.skater_states[12] = other
	var to: Vector3 = AIOneTouchRead.strike_target(s, 0, {1: 0, 11: 1, 12: 1}, meet, OWN_DIR)
	assert_gt(absf(to.x), 10.0)


func test_in_the_neutral_zone_an_open_middle_is_taken() -> void:
	var meet := Vector3(0.0, 0.0, 2.0)
	var s: WorldSnapshot = _snap(meet.lerp(Vector3(GameRules.INNER_HALF_WIDTH, 0.0,
			2.0 - AIOneTouchRead.CLEAR_UP_ICE_M), 0.3))
	var other := SkaterNetworkState.new()
	other.position = meet.lerp(Vector3(-GameRules.INNER_HALF_WIDTH, 0.0,
			2.0 - AIOneTouchRead.CLEAR_UP_ICE_M), 0.3)
	s.skater_states[12] = other
	var to: Vector3 = AIOneTouchRead.strike_target(s, 0, {1: 0, 11: 1, 12: 1}, meet, OWN_DIR)
	assert_almost_eq(to.x, 0.0, 0.001)
	assert_lt(to.z, meet.z)
