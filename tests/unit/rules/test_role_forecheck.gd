extends GutTest

# AIRoleForecheck — FORECHECK off-puck roles. F1 reuses AIRolePressure
# (covered in test_role_pressure), so here we cover F3 (high safety at
# the opp blue line) and F2 (mid-lane breakout read). These cover the
# structural contracts:
#   - F3 holds at the opp blue line on the strong side.
#   - F2 reads off a loose puck (doesn't freeze) and stays OZ-side of
#     the opp blue line (doesn't drop deep into F1's area).

const TEAM_ID: int = 0
const OUR_NET_Z: float = GameRules.GOAL_LINE_Z   # Team 0 defends +Z, attacks -Z
const OPP_NET_Z: float = -OUR_NET_Z


func _make_ctx(self_pos: Vector3, carrier_pid: int, skaters: Array,
		strong_x: float = 1.0) -> RoleContext:
	var snap := WorldSnapshot.new()
	for entry: Array in skaters:
		var sk := SkaterNetworkState.new()
		sk.position = entry[2]
		snap.skater_states[entry[0]] = sk
	var puck := PuckNetworkState.new()
	puck.carrier_peer_id = carrier_pid
	if carrier_pid != -1:
		for entry: Array in skaters:
			if entry[0] == carrier_pid:
				puck.position = entry[2]
				break
	snap.puck_state = puck

	var team_map: Dictionary = {}
	for entry: Array in skaters:
		team_map[entry[0]] = entry[1]

	var ctx := RoleContext.new()
	ctx.snapshot = snap
	ctx.self_pos = self_pos
	ctx.team_id = TEAM_ID
	ctx.peer_id = 1
	ctx.attacking_goal_pos = Vector3(0.0, 0.0, OPP_NET_Z)
	ctx.defending_goal_pos = Vector3(0.0, 0.0, OUR_NET_Z)
	ctx.own_goal_dir = 1.0
	ctx.team_id_by_peer = team_map
	ctx.strong_x = strong_x
	# A LIVE transition read, built from this fixture's own snapshot — exactly
	# what the brain hands production dispatch. The offensive stations' pinch read
	# (AILastManDiscipline.may_hold_forward_stand) needs real perception: possession
	# security and who is behind the stand. An unwired read reports "no
	# perception" and the stations then just hold their geometry, so a fixture
	# that wants to exercise the read has to supply it.
	var read := AIRushRead.new()
	read.fill(snap, TEAM_ID, OUR_NET_Z, team_map, {}, {})
	ctx.rush_read = read
	return ctx


# ── F3: high safety ──────────────────────────────────────────────────────────

func test_f3_holds_at_opp_blue_line() -> void:
	var self_pos := Vector3(5, 0, -10)
	var ctx := _make_ctx(self_pos, 200, [
			[1, TEAM_ID, self_pos],
			[200, 1, Vector3(0, 0, -22)],
	], 1.0)
	var d: RoleDecision = AIRoleForecheck.decide_high(ctx)
	# Team 0 attacks -Z, opp blue line at z = -BLUE_LINE_Z.
	assert_almost_eq(d.target_position.z, -GameRules.BLUE_LINE_Z, 0.001,
			"F3 holds at the opp blue line")
	assert_gt(d.target_position.x, 0.0, "F3 holds on the +X strong side")


func test_f3_sags_off_the_line_for_a_stretch_threat() -> void:
	# A cherry-picking opponent already at center ice with speed toward our
	# net: F3 can no longer win the race home from the blue line, so the hold
	# point sags down the wall until the race is winnable again. The fixed
	# blue-line anchor gave this exact setup a breakaway.
	var self_pos := Vector3(5, 0, -8)
	var ctx := _make_ctx(self_pos, 200, [
			[1, TEAM_ID, self_pos],
			[200, 1, Vector3(0, 0, -22)],           # carrier deep (bottled)
			[210, 1, Vector3(2, 0, 0)],             # stretch man at center
	], 1.0)
	ctx.snapshot.skater_states[210].velocity = Vector3(0, 0, 6)   # burning toward our net
	var d: RoleDecision = AIRoleForecheck.decide_high(ctx)
	assert_gt(d.target_position.z, -GameRules.BLUE_LINE_Z + 2.0,
			"a stretch threat sags F3 well off the opp blue line; got z=%f"
			% d.target_position.z)


func test_f3_sag_deepens_with_the_threat() -> void:
	# The faster/closer the recovery threat, the deeper the hold — the read is
	# a race, not a switch.
	var self_pos := Vector3(5, 0, -8)
	var mild := _make_ctx(self_pos, 200, [
			[1, TEAM_ID, self_pos],
			[200, 1, Vector3(0, 0, -22)],
			[210, 1, Vector3(2, 0, -5)],            # high but still zone-side
	], 1.0)
	var mild_z: float = AIRoleForecheck.decide_high(mild).target_position.z
	var hot := _make_ctx(self_pos, 200, [
			[1, TEAM_ID, self_pos],
			[200, 1, Vector3(0, 0, -22)],
			[210, 1, Vector3(2, 0, 4)],             # past center
	], 1.0)
	hot.snapshot.skater_states[210].velocity = Vector3(0, 0, 7)
	var hot_z: float = AIRoleForecheck.decide_high(hot).target_position.z
	assert_gt(hot_z, mild_z,
			"a hotter recovery threat holds a deeper line; mild=%f hot=%f" % [mild_z, hot_z])


# F3 at their line, nobody home behind him, their carrier coming out at him at
# `pace` from `carrier_z`.
func _high_man_against(carrier_z: float, pace: float) -> RoleDecision:
	var self_pos := Vector3(5, 0, -8)
	var ctx := _make_ctx(self_pos, 200, [
			[1, TEAM_ID, self_pos],
			[200, 1, Vector3(0, 0, carrier_z)],
	], 1.0)
	ctx.snapshot.skater_states[200].velocity = Vector3(0, 0, pace)
	ctx.rush_read.fill(ctx.snapshot, TEAM_ID, OUR_NET_Z, ctx.team_id_by_peer, {}, {})
	ctx.prev_held_forward_stand = true
	return AIRoleForecheck.decide_high(ctx)


func test_f3_left_the_last_man_rides_their_carrier_back() -> void:
	# A place to back off to carries no pace: against a carrier at speed the
	# last man publishes a stand that rides him, as the carrier's D does.
	var d: RoleDecision = _high_man_against(-12.0, 8.0)
	assert_gt(d.target_velocity.z, 0.0,
			"the stand rides the carrier toward our net; got %s" % d.target_velocity)
	assert_false(d.held_forward_stand)


func test_f3_holds_the_line_against_a_carrier_deep_in_his_zone() -> void:
	var d: RoleDecision = _high_man_against(-26.0, 0.0)
	assert_almost_eq(d.target_position.z, -GameRules.BLUE_LINE_Z, 0.001,
			"a bottled carrier does not move him; got %s" % d.target_position)


func test_f3_follows_strong_x_flip() -> void:
	var self_pos := Vector3(-5, 0, -10)
	var ctx := _make_ctx(self_pos, 200, [
			[1, TEAM_ID, self_pos],
			[200, 1, Vector3(0, 0, -22)],
	], -1.0)
	var d: RoleDecision = AIRoleForecheck.decide_high(ctx)
	assert_lt(d.target_position.x, 0.0, "F3 holds on the -X side when strong side flips")


# ── F2: the read in front of their net ─────────────────────────────────────────────────────

func test_f2_reads_off_loose_puck_instead_of_freezing() -> void:
	# Loose puck deep in the opp zone — a prime forecheck moment. F2 must
	# set up a read, not freeze at self_pos.
	var self_pos := Vector3(0, 0, -2)
	var skaters: Array = [
			[1, TEAM_ID, self_pos],
			[200, 1, Vector3(3, 0, -22)],   # opp near loose puck
			[210, 1, Vector3(-4, 0, -18)],  # opp outlet receiver
	]
	var ctx := _make_ctx(self_pos, -1, skaters, 1.0)
	ctx.snapshot.puck_state.position = Vector3(3, 0, -22)  # loose, deep in opp zone
	var d: RoleDecision = AIRoleForecheck.decide_net(ctx)
	assert_ne(d.target_position, self_pos, "F2 reads off the loose puck, doesn't freeze")


func test_f2_stays_in_the_zone() -> void:
	# F2 must hold inside the attacking zone (z <= -BLUE_LINE_Z for team
	# 0) — sagging back across the blue line would concede the forecheck.
	# Not an offside concern: the team is onside until the puck leaves;
	# keeping it in is the point.
	var self_pos := Vector3(0, 0, -12)
	var skaters: Array = [
			[1, TEAM_ID, self_pos],
			[200, 1, Vector3(2, 0, -20)],   # opp carrier deep
			[210, 1, Vector3(-3, 0, -16)],  # outlet receiver
	]
	var ctx := _make_ctx(self_pos, 200, skaters, 1.0)
	var d: RoleDecision = AIRoleForecheck.decide_net(ctx)
	assert_lte(d.target_position.z, -GameRules.BLUE_LINE_Z + 0.001,
			"F2 holds in the attacking zone rather than sagging out across the blue line")


func test_f2_reads_in_front_of_their_net() -> void:
	# The 1-2-2's F2 reacts in front of the net: with the carrier behind it, his
	# read sits in the slot, not up at the circle tops.
	var self_pos := Vector3(0, 0, -12)
	var skaters: Array = [
			[1, TEAM_ID, self_pos],
			[200, 1, Vector3(1, 0, -27.5)],   # carrier behind the net
			[210, 1, Vector3(-9, 0, -16)],    # wall outlet
	]
	var ctx := _make_ctx(self_pos, 200, skaters, 1.0)
	var d: RoleDecision = AIRoleForecheck.decide_net(ctx)
	var depth: float = GameRules.GOAL_LINE_Z + d.target_position.z
	assert_lt(depth, AIZoneCoverage.HOUSE_TOP_DEPTH_M,
			"F2 reads below the circle tops, in front of the net; got %s" % d.target_position)
	assert_lt(absf(d.target_position.x), AIZoneCoverage.SLOT_HALF_WIDTH_M + 3.0,
			"...and in the middle of the ice; got %s" % d.target_position)


func test_f3_wall_supports_on_the_near_wall() -> void:
	var self_pos := Vector3(6, 0, -12)
	var skaters: Array = [
			[1, TEAM_ID, self_pos],
			[200, 1, Vector3(9, 0, -24)],     # carrier in the strong corner
			[210, 1, Vector3(11, 0, -14)],    # half-wall outlet
	]
	var ctx := _make_ctx(self_pos, 200, skaters, 1.0)
	var d: RoleDecision = AIRoleForecheck.decide_wall(ctx)
	assert_gt(d.target_position.x, GameRules.END_ZONE_FACEOFF_DOT_X,
			"F3 stands out on the strong wall; got %s" % d.target_position)
	assert_lte(d.target_position.z, -GameRules.BLUE_LINE_Z + 0.001,
			"...inside their zone; got %s" % d.target_position)


# A carrier on the strong wall just inside their line, our F1 on him: the ice
# at their net front and half-wall is behind the puck.
func _carrier_at_their_line(self_pos: Vector3) -> RoleContext:
	var carrier := Vector3(12, 0, -9)
	var skaters: Array = [
			[1, TEAM_ID, self_pos],
			[2, TEAM_ID, carrier + Vector3(-1.0, 0, 0.5)],
			[200, 1, carrier],
			[210, 1, Vector3(0, 0, -18)],
	]
	return _make_ctx(self_pos, 200, skaters, 1.0)


func test_f2_is_not_sent_behind_a_puck_at_their_line() -> void:
	var d: RoleDecision = AIRoleForecheck.decide_net(_carrier_at_their_line(Vector3(3.5, 0, 0)))
	assert_gt(d.target_position.z, -9.0 - AIStationSearch.SEARCH_STEP_M - 0.001,
			"no deeper in their zone than a search step past the puck; got %s" % d.target_position)
	assert_lte(d.target_position.z, -GameRules.BLUE_LINE_Z + 0.001, "and inside their line")


func test_f3_wall_is_not_sent_behind_a_puck_at_their_line() -> void:
	var d: RoleDecision = AIRoleForecheck.decide_wall(_carrier_at_their_line(Vector3(-5, 0, 7)))
	assert_gt(d.target_position.z, -9.0 - AIStationSearch.SEARCH_STEP_M - 0.001,
			"no deeper in their zone than a search step past the puck; got %s" % d.target_position)
	assert_lte(d.target_position.z, -GameRules.BLUE_LINE_Z + 0.001, "and inside their line")


# ── The second layer's read: the ice the breakout has on offer ───────────────

# Their centre has won the draw back into the strong corner: a D behind the net,
# a winger up the strong wall and a man in the middle. Our F1 is behind the
# carrier.
const MIDDLE_OUTLET := Vector3(1, 0, -12)

func _corner_breakout(self_pos: Vector3, carrier: Vector3) -> RoleContext:
	var skaters: Array = [
			[1, TEAM_ID, self_pos],
			[2, TEAM_ID, carrier + Vector3(0.5, 0, -3.5)],  # F1, chasing
			[200, 1, carrier],
			[210, 1, Vector3(5, 0, -27.8)],                 # D behind the net
			[211, 1, Vector3(-11.5, 0, -12)],               # wall outlet
			[212, 1, MIDDLE_OUTLET],
	]
	return _make_ctx(self_pos, 200, skaters, -1.0)


func _lane_with(body: Vector3, from: Vector3, to: Vector3) -> float:
	var bodies: Array[Vector3] = [body]
	return AIPuckLane.lane_clear(from, to, bodies, AIPuckLane.expected_pass_speed(from, to))


func test_f2_closes_the_middle_outlet_from_his_faceoff_spot() -> void:
	# A feed out of their corner threatens nothing at our net, so read by that
	# threat every spot scored alike and F2 stood where the draw left him.
	var corner := Vector3(-10.2, 0, -25.4)
	var faceoff_spot := Vector3(-2.0, 0, -20.1)
	var ctx := _corner_breakout(faceoff_spot, corner)
	var d: RoleDecision = AIRoleForecheck.decide_net(ctx)
	assert_ne(d.target_position, faceoff_spot, "F2 leaves the spot the draw left him on")
	assert_lt(_lane_with(d.target_position, corner, MIDDLE_OUTLET),
			_lane_with(faceoff_spot, corner, MIDDLE_OUTLET),
			"his stand closes more of the feed to the middle; got %s" % d.target_position)


func _on_offer(ctx: RoleContext, body: Vector3) -> float:
	var outlets: Array[Vector3] = []
	AIRoleReads.collect_opp_team_excluding_carrier(ctx, outlets)
	AIRoleReads.collect_teammates_excluding_self(ctx, ctx.scratch_teammates)
	return AIRoleForecheck._breakout_on_offer(ctx, body,
			ctx.snapshot.puck_state.position, outlets)


func test_a_body_on_the_carriers_way_out_takes_his_skate_off_the_breakout() -> void:
	# The carrier skating it out up the wall is the breakout too.
	var coming := Vector3(-10.5, 0, -19.0)
	var ctx := _corner_breakout(Vector3(-9.0, 0, -15.1), coming)
	var his_way_out: Vector3 = coming.lerp(ctx.defending_goal_pos, 0.1)
	var far_side := Vector3(9.0, 0, his_way_out.z)
	assert_lt(_on_offer(ctx, his_way_out), _on_offer(ctx, far_side),
			"a body in front of him leaves less than one across the ice")


func test_a_body_in_an_outlets_lane_takes_that_feed_off_the_breakout() -> void:
	var corner := Vector3(-10.2, 0, -25.4)
	var ctx := _corner_breakout(Vector3(-2.0, 0, -20.1), corner)
	var in_lane: Vector3 = corner.lerp(MIDDLE_OUTLET, 0.5)
	var off_lane := Vector3(6.0, 0, in_lane.z)
	assert_lt(_on_offer(ctx, in_lane), _on_offer(ctx, off_lane),
			"a body in the lane to the middle leaves less than one off it")


func test_a_feed_that_gains_no_ice_is_not_on_offer() -> void:
	# The D-to-D behind their net moves the puck no nearer our end: with it the
	# only outlet, what is on offer is the carrier's own skate out, wherever the
	# D stands.
	var corner := Vector3(-10.2, 0, -25.4)
	var body := Vector3(8.0, 0, -15.0)
	var skaters: Array = [[1, TEAM_ID, body], [200, 1, corner], [210, 1, Vector3(5, 0, -27.8)]]
	var with_partner: float = _on_offer(_make_ctx(body, 200, skaters, -1.0), body)
	skaters[2] = [210, 1, Vector3(9, 0, -27.8)]
	assert_almost_eq(_on_offer(_make_ctx(body, 200, skaters, -1.0), body), with_partner, 0.001)
