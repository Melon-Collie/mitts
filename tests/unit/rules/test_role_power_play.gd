extends GutTest

# AIRolePowerPlay: the 1-3-1's point, flanks and bumper each stand in their own
# ice. Team 0 defends +Z and attacks -Z; peer 1 is the bot under test, peer 2
# our carrier, peers 11-14 the killers in their wedge and one.

const TEAM_ID: int = 0
const OUR_NET_Z: float = GameRules.GOAL_LINE_Z
const S := AIRoleSlots.Slot


func _out(pos: Vector3) -> float:
	return pos.z + GameRules.GOAL_LINE_Z


# `the_one` is where the killer on the puck stands (by default a stride and a
# half below our carrier); `extra_killer`, a fifth of theirs when finite.
func _ctx(slot: int, carrier_pos: Vector3, self_is_defense: bool = false,
		the_one: Vector3 = Vector3.INF, extra_killer: Vector3 = Vector3.INF) -> RoleContext:
	var snap := WorldSnapshot.new()
	var team_map: Dictionary = {}
	var bodies: Dictionary = {
		1: AIPowerPlayShape.post(slot, OUR_NET_Z) + Vector3(0.5, 0.0, 0.5),
		2: carrier_pos,
		11: Vector3(-1.5, 0.0, -24.0), 12: Vector3(1.5, 0.0, -24.0),
		13: Vector3(0.0, 0.0, -21.0),
		14: the_one if the_one.is_finite() else carrier_pos + Vector3(0.0, 0.0, -3.0),
	}
	if extra_killer.is_finite():
		bodies[15] = extra_killer
	for pid: int in bodies:
		var s := SkaterNetworkState.new()
		s.position = bodies[pid]
		snap.skater_states[pid] = s
		team_map[pid] = TEAM_ID if pid < 10 else 1
	var puck := PuckNetworkState.new()
	puck.carrier_peer_id = 2
	puck.position = carrier_pos
	snap.puck_state = puck
	var ctx := RoleContext.new()
	ctx.snapshot = snap
	ctx.self_pos = bodies[1]
	ctx.team_id = TEAM_ID
	ctx.peer_id = 1
	ctx.attacking_goal_pos = Vector3(0.0, 0.0, -OUR_NET_Z)
	ctx.defending_goal_pos = Vector3(0.0, 0.0, OUR_NET_Z)
	ctx.own_goal_dir = 1.0
	ctx.team_id_by_peer = team_map
	ctx.team_size = 5
	ctx.self_is_defense = self_is_defense
	var read := AIRushRead.new()
	read.fill(snap, TEAM_ID, OUR_NET_Z, team_map, {}, {})
	ctx.rush_read = read
	return ctx


func test_the_point_man_holds_their_line_between_the_dots() -> void:
	var d: RoleDecision = AIRolePowerPlay.decide(
			_ctx(S.PP_POINT, Vector3(-8.5, 0.0, -18.0), true), S.PP_POINT)
	assert_lt(absf(d.target_position.x), GameRules.END_ZONE_FACEOFF_DOT_X)
	assert_almost_eq(d.target_position.z,
			AIPowerPlayShape.post(S.PP_POINT, OUR_NET_Z).z, 0.01)
	assert_false(d.is_one_timer_ready)


func test_each_flank_stands_on_his_own_side_from_the_dot_lane_out() -> void:
	for slot: int in [S.PP_FLANK_L, S.PP_FLANK_R]:
		var side: float = -1.0 if slot == S.PP_FLANK_L else 1.0
		# Our carrier low in the far corner, the one on him: nobody of theirs
		# is behind the flank's stand, so the station read leaves it alone.
		var d: RoleDecision = AIRolePowerPlay.decide(
				_ctx(slot, Vector3(-side * 10.5, 0.0, -25.0)), slot)
		var out_m: float = side * d.target_position.x
		assert_between(out_m, AIRolePowerPlay.FLANK_OUT_M[0] - 0.01,
				AIRolePowerPlay.FLANK_OUT_M[-1] + 0.01, "%s lateral" % S.keys()[slot])
		assert_between(_out(d.target_position), AIRolePowerPlay.FLANK_DEPTHS_M[0] - 0.01,
				AIRolePowerPlay.FLANK_DEPTHS_M[-1] + 0.01, "%s depth" % S.keys()[slot])
		assert_false(d.is_one_timer_ready, "a flank takes the feed and plays it")


func test_the_bumper_stands_between_the_dots_below_the_flanks_top() -> void:
	var d: RoleDecision = AIRolePowerPlay.decide(
			_ctx(S.PP_BUMPER, Vector3(-8.5, 0.0, -18.0)), S.PP_BUMPER)
	assert_lt(absf(d.target_position.x), GameRules.END_ZONE_FACEOFF_DOT_X)
	assert_between(_out(d.target_position), AIRolePowerPlay.BUMPER_DEPTHS_M[0] - 0.01,
			AIRolePowerPlay.BUMPER_DEPTHS_M[-1] + 0.01)


func test_with_the_puck_loose_a_station_holds_rather_than_targets_nothing() -> void:
	var ctx: RoleContext = _ctx(S.PP_FLANK_R, Vector3(-10.5, 0.0, -25.0))
	ctx.snapshot.puck_state.carrier_peer_id = -1
	var d: RoleDecision = AIRolePowerPlay.decide(ctx, S.PP_FLANK_R)
	assert_true(d.target_position.is_finite())
	assert_gt(d.target_position.x, 0.0)


func test_only_the_bumper_of_the_shape_camps_a_one_timer() -> void:
	assert_true(AIRoleSlots.camps_a_one_timer(S.PP_BUMPER))
	for slot: int in [S.PP_POINT, S.PP_FLANK_L, S.PP_FLANK_R]:
		assert_false(AIRoleSlots.camps_a_one_timer(slot))


# ── The low three hold while the point man carries ───────────────────────────

const TOP := Vector3(0.0, 0.0, -10.0)


func _flank_depth(ctx: RoleContext) -> float:
	return _out(AIRolePowerPlay.decide(ctx, S.PP_FLANK_R).target_position)


func test_the_one_on_our_point_man_backs_off_any_other_station() -> void:
	# The setting the next tests change: the shared read alone sends a station
	# at the flank's post back up the ice for the killer below our carrier.
	var ctx: RoleContext = _ctx(S.PP_FLANK_R, TOP)
	var stand: Vector3 = AIPowerPlayShape.post(S.PP_FLANK_R, OUR_NET_Z)
	assert_false(AILastManDiscipline.may_hold_forward_stand(ctx, false, stand))


func test_a_flank_holds_while_the_point_man_carries_with_the_one_on_him() -> void:
	assert_lt(_flank_depth(_ctx(S.PP_FLANK_R, TOP)),
			AIRolePowerPlay.FLANK_DEPTHS_M[-1] + 0.01, "the flank stays in his ice")


func test_the_bumper_holds_too() -> void:
	var d: RoleDecision = AIRolePowerPlay.decide(_ctx(S.PP_BUMPER, TOP), S.PP_BUMPER)
	assert_lt(_out(d.target_position), AIRolePowerPlay.BUMPER_DEPTHS_M[-1] + 0.01)


func test_a_killer_behind_our_puck_backs_the_flank_off() -> void:
	# The one has got past the point man: nearer our net than the puck.
	var behind_the_puck := Vector3(2.0, 0.0, -6.0)
	assert_gt(_flank_depth(_ctx(S.PP_FLANK_R, TOP, false, behind_the_puck)),
			AIRolePowerPlay.FLANK_DEPTHS_M[-1], "the flank gives up his stand")


func test_a_second_killer_behind_the_flank_backs_him_off() -> void:
	assert_gt(_flank_depth(_ctx(S.PP_FLANK_R, TOP, false, Vector3.INF,
			Vector3(4.0, 0.0, -14.0))), AIRolePowerPlay.FLANK_DEPTHS_M[-1])
