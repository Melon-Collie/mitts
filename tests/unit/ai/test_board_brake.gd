extends GutTest

# A bot never skates into the boards past his brace (AIBoardBrakeRead,
# SkaterAgentStateMachine.apply_board_brake): it stops in time to meet them at
# AIBoardBrakeRead.ARRIVAL_SPEED_M_S, under his brace, and only for a wall it is heading at
# fast enough to crash into.

const R: float = AISkaterCaps.LEAGUE_BODY_RADIUS_M
const A: float = GameRules.DEFAULT_SKATER_STOP_DECEL_M_S2
const M: float = AIBoardBrakeRead.ENGAGE_MARGIN_M
const BRACE: float = BoardWallRules.SLAM_BRACE_M_S
const ARRIVE: float = AIBoardBrakeRead.ARRIVAL_SPEED_M_S
var _wall_x: float = GameRules.INNER_HALF_WIDTH - R   # his centre with his edge on the +X boards


func _crashes(room: float, vel: Vector2, margin: float = M) -> bool:
	return AIBoardBrakeRead.crashes(Vector3(_wall_x - room, 0.0, 0.0), vel, R, margin)


# Room (m) the stop takes, square in at `speed`, to come down to the speed he
# stops to.
func _stop_room(speed: float) -> float:
	return (speed * speed - ARRIVE * ARRIVE) / (2.0 * A)


func test_square_at_the_boards_it_brakes_exactly_when_the_stop_last_fits() -> void:
	for speed: float in [5.0, 7.0, 10.0]:
		var room: float = _stop_room(speed) + M
		assert_false(_crashes(room + 0.05, Vector2(speed, 0.0)), "still room at %.0f m/s" % speed)
		assert_true(_crashes(room - 0.05, Vector2(speed, 0.0)), "no more at %.0f m/s" % speed)


# His own stop: a build that stops slower brakes further out.
func test_a_slower_stopper_brakes_further_out() -> void:
	var room: float = _stop_room(9.0) + M + 0.3
	var vel := Vector2(9.0, 0.0)
	var at := Vector3(_wall_x - room, 0.0, 0.0)
	assert_false(AIBoardBrakeRead.crashes(at, vel, R, M, A), "the league stop still fits")
	assert_true(AIBoardBrakeRead.crashes(at, vel, R, M, A * 0.8), "his does not")


func test_under_his_brace_nothing_to_brake_for() -> void:
	assert_lt(ARRIVE, BRACE, "he stops to under his brace")
	assert_false(_crashes(0.0, Vector2(ARRIVE, 0.0)), "meeting them at it is free")
	assert_false(_crashes(0.1, Vector2(ARRIVE - 0.5, 0.0)))


func test_along_the_glass_is_not_into_it() -> void:
	assert_false(_crashes(0.05, Vector2(0.5, 9.0)), "fast along the wall, gently into it")
	assert_false(_crashes(0.5, Vector2(-8.0, 0.0)), "skating off it")


# Braked from where it engages, he meets the boards at his brace or under it,
# at any angle that would crash: the stop sheds speed along his travel, so his
# speed into them falls with it.
func test_braked_from_where_it_engages_he_meets_them_braced() -> void:
	for deg: float in [0.0, 30.0, 50.0]:
		var dir := Vector2(cos(deg_to_rad(deg)), sin(deg_to_rad(deg)))
		var vel: Vector2 = dir * 9.0
		var room_x: float = 20.0
		while not _crashes(room_x, vel) and room_x > 0.0:
			room_x -= 0.01
		# Along his travel to the wall, then the stop over it.
		var travel: float = (room_x) / dir.x
		var v2: float = maxf(81.0 - 2.0 * A * travel, 0.0)
		assert_lte(sqrt(v2) * dir.x, ARRIVE + 0.05, "at %.0f° off square" % deg)


func test_a_corner_is_the_arc_he_is_heading_at() -> void:
	var c := Vector2(GameRules.CORNER_CENTER_X, GameRules.CORNER_CENTER_Z)
	var out := Vector2(1.0, 1.0).normalized()
	var at: Vector2 = c + out * (GameRules.INNER_CORNER_RADIUS - R - 1.0)
	assert_true(AIBoardBrakeRead.crashes(Vector3(at.x, 0.0, at.y), out * 9.0, R, M),
			"a metre off the arc, square into it at 9 m/s")


# Holding Ctrl into a man is a check, and the man is what he meets: only one
# on his path short of the boards counts.
func test_a_man_on_his_path_short_of_the_boards_is_in_the_way() -> void:
	var me := Vector3(_wall_x - 3.0, 0.0, 0.0)
	var vel := Vector2(8.0, 0.0)
	for case: Array in [
			[Vector3(_wall_x - 1.0, 0.0, 0.0), true, "between him and the boards"],
			[Vector3(_wall_x - 1.0, 0.0, 0.4), true, "off his line by less than two bodies"],
			[Vector3(_wall_x - 1.0, 0.0, 2.0), false, "well off his line"],
			[Vector3(_wall_x - 5.0, 0.0, 0.0), false, "behind him"]]:
		var man := SkaterNetworkState.new()
		man.position = case[0]
		var me_state := SkaterNetworkState.new()
		me_state.position = me
		var states := {1: me_state, 2: man}
		assert_eq(AIBoardBrakeRead.man_in_the_way(me, vel, R, states, 1), case[1], case[2])


# ── Through the agent's tick ──────────────────────────────────────────────────

const SELF_ID := 1
const OPP_ID := 11
var _team_map := {SELF_ID: 0, OPP_ID: 1}


func _snapshot(pos: Vector3, vel: Vector3) -> WorldSnapshot:
	var s := WorldSnapshot.new()
	for pair: Array in [[SELF_ID, pos, vel], [OPP_ID, Vector3(-8.0, 0.0, 20.0), Vector3.ZERO]]:
		var st := SkaterNetworkState.new()
		st.position = pair[1]
		st.velocity = pair[2]
		st.facing = Vector2(1.0, 0.0)
		st.blade_contact_world = st.position + Vector3(1.0, 0.0, 0.0)
		s.skater_states[pair[0]] = st
	s.puck_state = PuckNetworkState.new()
	s.puck_state.position = Vector3(GameRules.INNER_HALF_WIDTH - 0.3, 0.0, 0.0)
	s.puck_state.carrier_peer_id = -1
	s.real_puck_carrier_peer_id = -1
	return s


func _agent() -> SkaterAgent:
	var agent := SkaterAgent.new()
	agent.setup(SELF_ID, 0, TeamBrain.new(0, _team_map), _team_map, false)
	return agent


func test_a_bot_going_for_a_puck_on_the_boards_stops_before_them() -> void:
	var agent: SkaterAgent = _agent()
	var near := Vector3(_wall_x - 2.0, 0.0, 0.0)
	var input: InputState = agent.tick(_snapshot(near, Vector3(9.0, 0.0, 0.0)), 1.0 / 90.0, 0.0)
	assert_true(input.brake, "two metres off them at 9 m/s")
	assert_false(input.stance_held)
