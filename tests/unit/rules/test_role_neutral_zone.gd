extends GutTest

# AIRoleNeutralZone — the set neutral-zone shape's high "1", middle "1" and weak
# back lane. Team 0 defends +Z; peer 1 is the bot under test, peer 10 the
# opposing carrier.

const TEAM_ID: int = 0
const OUR_NET_Z: float = GameRules.GOAL_LINE_Z


func _ctx(self_pos: Vector3, skaters: Array, carrier_pid: int) -> RoleContext:
	var snap := WorldSnapshot.new()
	var s := SkaterNetworkState.new()
	s.position = self_pos
	snap.skater_states[1] = s
	var team_map: Dictionary = {1: TEAM_ID}
	for e: Array in skaters:
		var sk := SkaterNetworkState.new()
		sk.position = e[2]
		sk.velocity = e[3] if e.size() > 3 else Vector3.ZERO
		snap.skater_states[e[0]] = sk
		team_map[e[0]] = e[1]
	var puck := PuckNetworkState.new()
	puck.carrier_peer_id = carrier_pid
	puck.position = snap.skater_states[carrier_pid].position
	snap.puck_state = puck
	var ctx := RoleContext.new()
	ctx.snapshot = snap
	ctx.self_pos = self_pos
	ctx.team_id = TEAM_ID
	ctx.peer_id = 1
	ctx.attacking_goal_pos = Vector3(0.0, 0.0, -OUR_NET_Z)
	ctx.defending_goal_pos = Vector3(0.0, 0.0, OUR_NET_Z)
	ctx.own_goal_dir = 1.0
	ctx.team_id_by_peer = team_map
	ctx.team_size = 5
	ctx.strong_x = 1.0
	var read := AIRushRead.new()
	read.fill(snap, TEAM_ID, OUR_NET_Z, team_map, {}, {})
	ctx.rush_read = read
	return ctx


func _depth(p: Vector3) -> float:
	return OUR_NET_Z - p.z


# ── NZ_F1 ────────────────────────────────────────────────────────────────────

func test_f1_steers_from_in_front_of_a_carrier_in_their_half() -> void:
	var carrier := Vector3(4.0, 0.0, -14.0)
	var ctx: RoleContext = _ctx(Vector3(0.0, 0.0, -6.0),
			[[10, 1, carrier, Vector3(0.0, 0.0, 3.0)]], 10)
	var d: RoleDecision = AIRoleNeutralZone.decide(ctx, AIRoleSlots.Slot.NZ_F1)
	assert_gt(d.target_position.z, carrier.z, "he stands goal-side of him")
	assert_lt(d.target_position.x, carrier.x, "angled to the inside, giving him the wall")
	assert_true(d.has_aim_override, "stick on the puck")


# F1 a stride inside a carrier coming up the wall, skating out at him.
func _wall_ctx(carrier: Vector3) -> RoleContext:
	var ctx: RoleContext = _ctx(Vector3(carrier.x - 3.5, 0.0, carrier.z + 6.0),
			[[10, 1, carrier, Vector3(0.0, 0.0, 6.0)]], 10)
	ctx.self_velocity = Vector3(4.0, 0.0, 3.0)
	return ctx


func test_f1_meets_a_carrier_on_the_boards_at_the_wall() -> void:
	var carrier := Vector3(12.0, 0.0, -14.0)
	var ctx: RoleContext = _wall_ctx(carrier)
	assert_true(AIWallSqueeze.is_on_high(ctx, ctx.scratch_carrier_approach))
	var d: RoleDecision = AIRoleNeutralZone.decide(ctx, AIRoleSlots.Slot.NZ_F1)
	assert_gt(d.target_position.x, carrier.x - AIRoleRushD.stick_m(ctx),
			"in his lane, not a steer's shade inside it")
	assert_gt(d.target_position.z, carrier.z, "ahead of him")
	assert_lt(d.target_position.z, 0.0, "in their half")


func test_f1_still_steers_a_carrier_with_room_outside_him() -> void:
	var carrier := Vector3(9.0, 0.0, -14.0)
	var ctx: RoleContext = _wall_ctx(carrier)
	assert_false(AIWallSqueeze.is_on_high(ctx, ctx.scratch_carrier_approach))
	var d: RoleDecision = AIRoleNeutralZone.decide(ctx, AIRoleSlots.Slot.NZ_F1)
	assert_lt(d.target_position.x, carrier.x - AIRoleRushD.stick_m(ctx), "the angled stand")


func test_f1_leaves_a_wall_carrier_at_the_red_line_to_the_back_line() -> void:
	var ctx: RoleContext = _wall_ctx(Vector3(12.0, 0.0, -1.0))
	assert_false(AIWallSqueeze.is_on_high(ctx, ctx.scratch_carrier_approach),
			"no meeting him short of the red line")


func test_f1_does_not_dive_into_a_forecheck_we_declined() -> void:
	# Carrier behind his own net: F1 waits at their circle tops, not on him.
	var ctx: RoleContext = _ctx(Vector3(0.0, 0.0, -12.0),
			[[10, 1, Vector3(0.0, 0.0, -28.0)]], 10)
	var d: RoleDecision = AIRoleNeutralZone.decide(ctx, AIRoleSlots.Slot.NZ_F1)
	var their_depth: float = OUR_NET_Z + d.target_position.z
	assert_almost_eq(their_depth, AIZoneCoverage.HOUSE_TOP_DEPTH_M, 0.05,
			"held at their circle tops; got %s" % d.target_position)


class ManDownView extends TeamStrategyView:
	func man_down() -> bool:
		return true


func test_a_man_down_the_high_man_waits_at_their_blue_line() -> void:
	# The same carrier behind his own net. A man short there is no one to spare
	# for their zone: he holds the neutral-zone side of their line.
	var ctx: RoleContext = _ctx(Vector3(0.0, 0.0, -6.0),
			[[10, 1, Vector3(0.0, 0.0, -28.0)]], 10)
	ctx.team_brain = ManDownView.new()
	var d: RoleDecision = AIRoleNeutralZone.decide(ctx, AIRoleSlots.Slot.NZ_F1)
	var their_depth: float = OUR_NET_Z + d.target_position.z
	assert_almost_eq(their_depth, AIRoleNeutralZone.their_line_depth_m(), 0.05,
			"held at their blue line; got %s" % d.target_position)
	assert_gt(AIRoleNeutralZone.their_line_depth_m(),
			GameRules.GOAL_LINE_Z - GameRules.BLUE_LINE_Z, "outside their zone")


func test_a_man_down_the_high_man_still_steers_a_carrier_in_the_neutral_zone() -> void:
	var carrier := Vector3(4.0, 0.0, -6.0)
	var ctx: RoleContext = _ctx(Vector3(0.0, 0.0, -2.0),
			[[10, 1, carrier, Vector3(0.0, 0.0, 3.0)]], 10)
	ctx.team_brain = ManDownView.new()
	var d: RoleDecision = AIRoleNeutralZone.decide(ctx, AIRoleSlots.Slot.NZ_F1)
	assert_gt(d.target_position.z, carrier.z, "he stands goal-side of him")
	assert_lt(d.target_position.x, carrier.x, "angled to the inside, giving him the wall")


func test_f1_runs_him_down_once_he_is_past() -> void:
	var carrier := Vector3(0.0, 0.0, -4.0)
	var ctx: RoleContext = _ctx(Vector3(0.0, 0.0, -10.0),
			[[10, 1, carrier, Vector3(0.0, 0.0, 7.0)]], 10)
	var d: RoleDecision = AIRoleNeutralZone.decide(ctx, AIRoleSlots.Slot.NZ_F1)
	assert_almost_eq(d.target_position.distance_to(carrier),
			AIRoleTrack.HIP_GOAL_SIDE_M, 0.1, "the backcheck's hip")


# ── NZ_MID ───────────────────────────────────────────────────────────────────

func test_mid_holds_the_middle_up_the_ice_from_our_line() -> void:
	var ctx: RoleContext = _ctx(Vector3(0.0, 0.0, 2.0),
			[[10, 1, Vector3(8.0, 0.0, -20.0)]], 10)
	var d: RoleDecision = AIRoleNeutralZone.decide(ctx, AIRoleSlots.Slot.NZ_MID)
	assert_lte(absf(d.target_position.x), AIRoleNeutralZone.NZ_MID_HALF_WIDTH_M + 0.01,
			"in the middle lane; got %s" % d.target_position)
	assert_gte(_depth(d.target_position),
			AIRoleNeutralZone.line_depth_m() + AIRoleNeutralZone.NZ_MID_LAYER_M - 0.01,
			"a layer up from our line, not on it; got %s" % d.target_position)


func test_mid_comes_back_through_the_middle_once_he_is_past() -> void:
	var ctx: RoleContext = _ctx(Vector3(-6.0, 0.0, -8.0),
			[[10, 1, Vector3(0.0, 0.0, 2.0), Vector3(0.0, 0.0, 7.0)]], 10)
	var d: RoleDecision = AIRoleNeutralZone.decide(ctx, AIRoleSlots.Slot.NZ_MID)
	assert_true(d.arrive_at_speed, "a recovery, at pace")
	assert_lt(absf(d.target_position.x), 2.0, "through the middle; got %s" % d.target_position)


# ── BACK_WEAK ────────────────────────────────────────────────────────────────

func test_back_weak_holds_the_weak_lane_on_our_line() -> void:
	var ctx: RoleContext = _ctx(Vector3(-5.0, 0.0, 8.0),
			[[10, 1, Vector3(6.0, 0.0, -12.0)]], 10)
	var d: RoleDecision = AIRoleNeutralZone.decide(ctx, AIRoleSlots.Slot.BACK_WEAK)
	assert_almost_eq(_depth(d.target_position), AIRoleNeutralZone.line_depth_m(), 0.05,
			"on our line; got %s" % d.target_position)
	assert_lt(d.target_position.x, 0.0, "on the weak side; got %s" % d.target_position)


# A rush with a man driving the middle (11) ahead of a winger wide on the weak
# side (12), our weak back man in his lane and our middle D (3) home on his.
class MiddleHeldView extends TeamStrategyView:
	func get_slot(peer_id: int) -> int:
		return AIRoleSlots.Slot.BACK_MID if peer_id == 3 else AIRoleSlots.Slot.NONE


const DRIVER_VEL := Vector3(0.0, 0.0, 7.0)
const WINGER_VEL := Vector3(0.0, 0.0, 6.0)


func _driver_and_winger_ctx(middle_d: Vector3) -> RoleContext:
	var ctx: RoleContext = _ctx(Vector3(-6.7, 0.0, 18.0), [
		[10, 1, Vector3(9.0, 0.0, 9.0), Vector3(0.0, 0.0, 6.5)],
		[11, 1, Vector3(-1.5, 0.0, 14.5), DRIVER_VEL],
		[12, 1, Vector3(-9.0, 0.0, 15.0), WINGER_VEL],
		[3, TEAM_ID, middle_d],
	], 10)
	ctx.team_brain = MiddleHeldView.new()
	return ctx


func test_back_weak_leaves_the_man_driving_the_middle_to_the_middle() -> void:
	# The driver is on the weak half and nearer our net than the winger: taken
	# by the nearest in his half, both back men cover him and the winger is
	# nobody's.
	var d: RoleDecision = AIRoleNeutralZone.decide(
			_driver_and_winger_ctx(Vector3(-1.5, 0.0, 18.5)), AIRoleSlots.Slot.BACK_WEAK)
	assert_eq(d.target_velocity, WINGER_VEL, "he rides the wide man")


func test_back_weak_takes_the_middle_man_while_nobody_home_holds_the_middle() -> void:
	# Our middle D is still up the ice, behind the rush.
	var d: RoleDecision = AIRoleNeutralZone.decide(
			_driver_and_winger_ctx(Vector3(-1.5, 0.0, 2.0)), AIRoleSlots.Slot.BACK_WEAK)
	assert_eq(d.target_velocity, DRIVER_VEL, "he rides the nearest man in his half")


func test_the_back_line_sags_only_as_far_as_the_house_gate() -> void:
	var ctx: RoleContext = _ctx(Vector3(-5.0, 0.0, 14.0),
			[[10, 1, Vector3(6.0, 0.0, 20.0), Vector3(0.0, 0.0, 3.0)]], 10)
	var ap: AICarrierApproach = AICarrierApproach.new()
	AIDefensiveVerbs.read_carrier_approach(ctx, ap)
	assert_almost_eq(AIRoleNeutralZone.back_line_depth_m(ctx, ap),
			AIZoneCoverage.HOUSE_TOP_DEPTH_M, 0.01, "never deeper than the circle tops")


func test_back_weak_picks_up_a_man_arriving_in_his_lane() -> void:
	var man := Vector3(-7.0, 0.0, 12.5)
	var ctx: RoleContext = _ctx(Vector3(-5.0, 0.0, 12.0), [
		[10, 1, Vector3(6.0, 0.0, 6.0), Vector3(0.0, 0.0, 6.0)],
		[11, 1, man, Vector3(0.0, 0.0, 6.0)],
	], 10)
	var d: RoleDecision = AIRoleNeutralZone.decide(ctx, AIRoleSlots.Slot.BACK_WEAK)
	assert_lt(d.target_position.distance_to(man), 4.0,
			"covers the man in his lane; got %s" % d.target_position)
	assert_gt(d.target_position.z, man.z, "goal-side of him")
