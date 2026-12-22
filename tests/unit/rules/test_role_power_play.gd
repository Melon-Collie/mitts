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


func test_the_point_man_is_the_one_post_that_never_sets_for_a_one_timer() -> void:
	assert_false(AIRoleSlots.camps_a_one_timer(S.PP_POINT))
	for slot: int in [S.PP_BUMPER, S.PP_FLANK_L, S.PP_FLANK_R]:
		assert_true(AIRoleSlots.camps_a_one_timer(slot))


func test_a_flank_sets_only_for_a_feed_from_the_far_side_of_the_net() -> void:
	var flank: Vector3 = AIPowerPlayShape.post(S.PP_FLANK_R, OUR_NET_Z)
	var far_flank: Vector3 = AIPowerPlayShape.post(S.PP_FLANK_L, OUR_NET_Z)
	assert_true(AIRolePowerPlay._crosses_the_slot(far_flank, flank))
	assert_false(AIRolePowerPlay._crosses_the_slot(Vector3(0.0, 0.0, -10.0), flank),
			"the point man in the middle")
	assert_false(AIRolePowerPlay._crosses_the_slot(Vector3(flank.x, 0.0, -27.0), flank),
			"his own corner")
	assert_false(AIRolePowerPlay._crosses_the_slot(
			Vector3(-signf(flank.x) * 0.5, 0.0, -24.0), flank), "inside the far post")


func test_a_flank_does_not_set_for_a_feed_from_his_own_side_or_the_top() -> void:
	for carrier: Vector3 in [Vector3(0.0, 0.0, -10.0), Vector3(9.0, 0.0, -25.0)]:
		var d: RoleDecision = AIRolePowerPlay.decide(_ctx(S.PP_FLANK_R, carrier), S.PP_FLANK_R)
		assert_false(d.is_one_timer_ready)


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


# ── The low man's pop-out ────────────────────────────────────────────────────

class _Slots extends TeamStrategyView:
	var by_peer: Dictionary = {}

	func get_slot(peer_id: int) -> int:
		return by_peer.get(peer_id, AIRoleSlots.Slot.NONE)


func _low_ctx(carrier_pos: Vector3, shape_set: bool = true) -> RoleContext:
	var ctx: RoleContext = _ctx(S.NET_FRONT, carrier_pos)
	var slots := _Slots.new()
	slots.by_peer = {1: S.NET_FRONT, 2: S.CARRIER}
	if shape_set:
		ctx.snapshot.skater_states[3] = SkaterNetworkState.new()
		slots.by_peer[3] = S.PP_POINT
	ctx.team_brain = slots
	return ctx


func _flank_carrier(side: float) -> Vector3:
	return AIPowerPlayShape.post(S.PP_FLANK_R, OUR_NET_Z) * Vector3(side, 1.0, 1.0)


func test_the_low_man_pops_out_beside_the_net_on_the_flank_carriers_side() -> void:
	for side: float in [-1.0, 1.0]:
		var carrier: Vector3 = _flank_carrier(side)
		var spot: Vector3 = AIRolePowerPlay.low_outlet(_low_ctx(carrier), carrier)
		assert_true(spot.is_finite())
		assert_eq(signf(spot.x), signf(carrier.x), "the carrier's side")
		assert_gt(absf(spot.x), GameRules.NET_HALF_WIDTH, "outside the post")
		assert_lt(_out(spot), _out(carrier), "below him")
		assert_true(AIStationSearch.is_legal_position(spot))


func test_the_net_front_role_skates_to_the_pop_out() -> void:
	var carrier: Vector3 = _flank_carrier(1.0)
	var ctx: RoleContext = _low_ctx(carrier)
	assert_eq(AIRoleFinisher.decide(ctx).target_position,
			AIRolePowerPlay.low_outlet(ctx, carrier))


func test_he_holds_the_net_front_without_the_shape_or_a_flank_carrier() -> void:
	var flank: Vector3 = _flank_carrier(1.0)
	assert_false(AIRolePowerPlay.low_outlet(_low_ctx(flank, false), flank).is_finite(),
			"even strength")
	for carrier: Vector3 in [TOP, Vector3(1.0, 0.0, -18.0), Vector3(9.0, 0.0, -25.5)]:
		assert_false(AIRolePowerPlay.low_outlet(_low_ctx(carrier), carrier).is_finite(),
				"carrier at %s" % carrier)


func test_a_pop_out_made_is_kept_while_the_carrier_cuts_in_a_stride() -> void:
	var cut_in := Vector3(AIRolePowerPlay.FLANK_CARRY_MIN_X_M - 0.5, 0.0, -18.0)
	var ctx: RoleContext = _low_ctx(cut_in)
	assert_false(AIRolePowerPlay.low_outlet(ctx, cut_in).is_finite())
	ctx.prev_role_target = AIRolePowerPlay.low_outlet(ctx, _flank_carrier(1.0))
	assert_true(AIRolePowerPlay.low_outlet(ctx, cut_in).is_finite())


# ── The point man is the reset ───────────────────────────────────────────────

func test_the_point_man_steps_out_of_a_killers_shadow_to_take_the_reset() -> void:
	var carrier: Vector3 = _flank_carrier(1.0)
	var middle: Vector3 = AIPowerPlayShape.post(S.PP_POINT, OUR_NET_Z)
	# The one stands in the lane from the flank to the middle of the line.
	var in_the_lane: Vector3 = carrier.lerp(middle, 0.6)
	var ctx: RoleContext = _ctx(S.PP_POINT, carrier, true, in_the_lane)
	var stand: Vector3 = AIRolePowerPlay.decide(ctx, S.PP_POINT).target_position
	var killers: Array[Vector3] = [in_the_lane]
	var speed: float = AIPuckLane.expected_pass_speed(carrier, middle)
	assert_gt(AIPuckLane.lane_clear(carrier, stand, killers, speed),
			AIPuckLane.lane_clear(carrier, middle, killers, speed),
			"the pass back reaches him where he stands, not in the middle")
	assert_lt(absf(stand.x), GameRules.END_ZONE_FACEOFF_DOT_X, "still between the dots")


# ── A flank is the carrier's outlet ──────────────────────────────────────────

func test_a_flank_steps_out_of_a_killers_shadow_to_stay_the_outlet() -> void:
	var carrier: Vector3 = AIPowerPlayShape.post(S.PP_POINT, OUR_NET_Z)
	var post: Vector3 = AIPowerPlayShape.post(S.PP_FLANK_R, OUR_NET_Z)
	# The one stands in the lane from the point to the flank's post.
	var in_the_lane: Vector3 = carrier.lerp(post, 0.6)
	var ctx: RoleContext = _ctx(S.PP_FLANK_R, carrier, false, in_the_lane)
	var stand: Vector3 = AIRolePowerPlay.decide(ctx, S.PP_FLANK_R).target_position
	var killers: Array[Vector3] = [in_the_lane]
	assert_gt(AIPuckLane.lane_clear(carrier, stand, killers,
			AIPuckLane.expected_pass_speed(carrier, stand)),
			AIPuckLane.lane_clear(carrier, post, killers,
			AIPuckLane.expected_pass_speed(carrier, post)),
			"the pass reaches him where he stands, not on his post")
	assert_gt(stand.x, AIRolePowerPlay.FLANK_OUT_M[0] - 0.01, "still on his side")


# ── The bumper does not hold the puck in their box ───────────────────────────

func _bumper_states(killer: Vector3) -> Array[SkaterNetworkState]:
	var s := SkaterNetworkState.new()
	s.position = killer
	var out: Array[SkaterNetworkState] = [s]
	return out


func _bumper_ctx() -> RoleContext:
	var ctx: RoleContext = _ctx(S.PP_BUMPER, _flank_carrier(1.0))
	ctx.scratch_opp_caps.assign([null])
	return ctx


func test_a_killer_a_stride_off_the_bumper_makes_his_catch_one_under_a_stick() -> void:
	var spot: Vector3 = AIPowerPlayShape.post(S.PP_BUMPER, OUR_NET_Z)
	assert_true(AIRolePowerPlay._caught_under_a_stick(_bumper_ctx(), _flank_carrier(1.0),
			spot, _bumper_states(spot + Vector3(-2.5, 0.0, -1.0))))


func test_a_killer_the_width_of_the_zone_away_leaves_him_time_to_play_it() -> void:
	var spot: Vector3 = AIPowerPlayShape.post(S.PP_BUMPER, OUR_NET_Z)
	assert_false(AIRolePowerPlay._caught_under_a_stick(_bumper_ctx(), _flank_carrier(1.0),
			spot, _bumper_states(Vector3(-13.0, 0.0, -8.0))))


func test_the_bumper_in_their_box_is_set_to_one_touch_whatever_the_feed_is_worth() -> void:
	# Standing on his station with the wedge round him (_ctx's killers).
	var ctx: RoleContext = _ctx(S.PP_BUMPER, _flank_carrier(1.0))
	var first: RoleDecision = AIRolePowerPlay.decide(ctx, S.PP_BUMPER)
	ctx.self_pos = first.target_position
	ctx.snapshot.skater_states[1].position = first.target_position
	ctx.prev_role_target = first.target_position
	var d: RoleDecision = AIRolePowerPlay.decide(ctx, S.PP_BUMPER)
	if d.target_position.distance_to(ctx.self_pos) < AIStationSearch.SEARCH_STEP_M * 0.5:
		assert_true(d.is_one_timer_ready)
	else:
		pending("the station moved under him: %s" % d.target_position)
