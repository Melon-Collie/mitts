extends GutTest

# AICarrierDumpSearch — the dump-in priced as the race for where it is played.
# Team 0 attacks -Z; their zone is z < -BLUE_LINE_Z. Peer 1 carries.

const TEAM_ID: int = 0
const OUR_NET_Z: float = GameRules.GOAL_LINE_Z


# skaters: [peer, team, position, velocity?]
func _ctx(self_pos: Vector3, self_vel: Vector3, skaters: Array) -> RoleContext:
	var snap := WorldSnapshot.new()
	var team_map: Dictionary = {1: TEAM_ID}
	var me := SkaterNetworkState.new()
	me.position = self_pos
	me.velocity = self_vel
	me.facing = Vector2(0.0, -1.0)
	snap.skater_states[1] = me
	for e: Array in skaters:
		var s := SkaterNetworkState.new()
		s.position = e[2]
		s.velocity = e[3] if e.size() > 3 else Vector3.ZERO
		s.facing = Vector2(0.0, -1.0)
		snap.skater_states[e[0]] = s
		team_map[e[0]] = e[1]
	var puck := PuckNetworkState.new()
	puck.carrier_peer_id = 1
	puck.position = self_pos
	snap.puck_state = puck
	snap.goalie_states[1 - TEAM_ID] = _keeper_on(Vector3(0.0, 0.0, -OUR_NET_Z), self_pos)
	var ctx := RoleContext.new()
	ctx.snapshot = snap
	ctx.self_pos = self_pos
	ctx.self_velocity = self_vel
	ctx.team_id = TEAM_ID
	ctx.peer_id = 1
	ctx.attacking_goal_pos = Vector3(0.0, 0.0, -OUR_NET_Z)
	ctx.defending_goal_pos = Vector3(0.0, 0.0, OUR_NET_Z)
	ctx.own_goal_dir = 1.0
	ctx.team_id_by_peer = team_map
	return ctx


# A keeper where the live one stands for a puck at `puck`: his depth
# (AIGoalieModel.keeper_depth) along the puck's line, facing it. A puck on or
# behind the goal line leaves him at the back of the paint, centred.
func _keeper_on(goal: Vector3, puck: Vector3) -> GoalieNetworkState:
	var g := GoalieNetworkState.new()
	var forward: float = (puck.z - goal.z) * -signf(goal.z)
	var depth: float = AIGoalieModel.keeper_depth(goal, puck)
	var at: Vector3 = goal + (puck - goal) * (depth / forward) if is_finite(depth) \
			else AIGoalieModel.at_depth(goal, goal, KeeperPositioning.DEPTH_FLOOR_M)
	g.position_x = at.x
	g.position_z = at.z
	g.rotation_y = atan2(-(puck.x - at.x), -(puck.z - at.z))
	return g


func _best(ctx: RoleContext) -> float:
	var field := AICarrierField.new()
	field.fill(ctx)
	field.fill_receivers(ctx, ctx.self_pos)
	var dump := AICarrierDumpSearch.new(field)
	dump.search(ctx)
	return dump.best_score


# Carrying up the middle at their line with a winger driving the far lane; their
# D at `d_z` (their pair, inside the dots), their forwards behind the play.
func _rush(d_z: float) -> RoleContext:
	return _rush_on(Vector3(-3.0, 0.0, d_z), Vector3(3.0, 0.0, d_z))


# The same rush with their D standing at `left_d` and `right_d`.
func _rush_on(left_d: Vector3, right_d: Vector3) -> RoleContext:
	return _ctx(Vector3(0.0, 0.0, -4.0), Vector3(0.0, 0.0, -6.0), [
		[2, TEAM_ID, Vector3(9.0, 0.0, -4.0), Vector3(0.0, 0.0, -8.0)],
		[10, 1, left_d],
		[11, 1, right_d],
		[12, 1, Vector3(-2.0, 0.0, 6.0), Vector3(0.0, 0.0, -6.0)],
	])


# The corner on the `side` (±1) of their zone a dump is aimed at
# (AICarrierDumpSearch.AIM_POINTS' first), held on the ice a body stands on.
func _their_corner(side: float) -> Vector3:
	var aim: Vector2 = AICarrierDumpSearch.AIM_POINTS[0]
	var on_ice: Vector2 = GameRules.clamp_to_rink_inner(
			Vector2(side * absf(aim.x) * GameRules.INNER_HALF_WIDTH, -(OUR_NET_Z - aim.y)),
			AIStationSearch.RINK_INSET_M)
	return Vector3(on_ice.x, 0.0, on_ice.y)


func test_a_dump_our_winger_wins_is_worth_something() -> void:
	# Their D caught up the ice behind the play, our winger flying wide: he gets
	# to the corner first, and the carrier is in the house before they are.
	assert_gt(_best(_rush(2.0)), 0.0, "a corner we win is ours to play")


func test_a_defence_back_in_time_takes_the_follow_up_feed() -> void:
	# The same won corner, their D standing ever nearer their own house: the feed
	# out of the corner is raced for its reception, so the sooner they can be
	# there, the less winning the corner is worth — never more.
	var caught: float = _best(_rush(2.0))
	var at_red: float = _best(_rush(-4.0))
	var at_line: float = _best(_rush(-9.0))
	assert_gt(caught, at_red, "a D who has further to come back leaves the feed open longer")
	assert_gte(at_red, at_line, "and one standing at his line is back before it arrives")


func test_a_dump_into_their_d_is_worth_less() -> void:
	# The same dump with their D already back in the corners it is aimed at: they
	# win the race.
	assert_gt(_best(_rush(-9.0)), _best(_rush_on(_their_corner(-1.0), _their_corner(1.0))),
			"the race to the spot decides what the dump is worth")


# Per launch, when their collector has the dump away, every skater of theirs on
# a blade taking `ceiling_mult` of the league's load; INF where they do not
# collect it.
func _away_times(ceiling_mult: float) -> Array[float]:
	var ctx: RoleContext = _rush(-24.0)
	# Pulled, so none of them is his to stop behind his net.
	(ctx.snapshot.goalie_states[1 - TEAM_ID] as GoalieNetworkState).position_z = OUR_NET_Z
	for pid: int in [10, 11, 12]:
		var blade := AISkaterCaps.new()
		blade.reception_ceiling_mult = ceiling_mult
		ctx.caps_by_peer[pid] = blade
	var field := AICarrierField.new()
	field.fill(ctx)
	field.fill_receivers(ctx, ctx.self_pos)
	var dump := AICarrierDumpSearch.new(field)
	dump.search(ctx)
	var out: Array[float] = []
	for k: int in dump._count:
		out.append(dump._away[k] if dump._racer[k] != -1 else INF)
	return out


func test_the_dump_is_priced_at_their_collectors_own_blade() -> void:
	# The forecheck a dump starts has until his first play is away, and that
	# waits on his settle: a blade that holds less of a hard dump gives us longer.
	var league: Array[float] = _away_times(1.0)
	var soft: Array[float] = _away_times(0.7)
	assert_eq(soft.size(), league.size())
	var later: int = 0
	var collected: int = 0
	for k: int in league.size():
		if not is_finite(league[k]):
			continue
		collected += 1
		assert_gte(soft[k], league[k] - 1e-6, "launch %d: never away sooner" % k)
		if soft[k] > league[k] + 1e-6:
			later += 1
	assert_gt(collected, 0, "the fixture's D collect some of the dumps")
	assert_gt(later, 0, "and on the hard ones a softer blade has it away later")


func test_no_dump_from_their_zone_or_ours() -> void:
	var inside: RoleContext = _ctx(Vector3(0.0, 0.0, -12.0), Vector3.ZERO,
			[[10, 1, Vector3(0.0, 0.0, -20.0)]])
	assert_eq(_best(inside), -INF, "in their zone it is a carry or a pass")
	var home: RoleContext = _ctx(Vector3(0.0, 0.0, 14.0), Vector3.ZERO,
			[[10, 1, Vector3(0.0, 0.0, -20.0)]])
	assert_eq(_best(home), -INF, "from our zone it would be a clear, which is not one")


func test_no_dump_with_a_teammate_owing_a_tag_up() -> void:
	var ctx: RoleContext = _rush(-9.0)
	ctx.zone_entry_blocked = true
	assert_eq(_best(ctx), -INF)


func test_an_iced_dump_their_side_wins_is_a_loss() -> void:
	# From our half, with their man nearer the end-zone dots than ours: under NHL
	# rules a dump that reaches their goal line untouched is an icing.
	var ctx: RoleContext = _ctx(Vector3(0.0, 0.0, 2.0), Vector3(0.0, 0.0, -6.0), [
		[2, TEAM_ID, Vector3(9.0, 0.0, -2.0), Vector3(0.0, 0.0, -8.0)],
		[10, 1, Vector3(-4.0, 0.0, -14.0)],
		[11, 1, Vector3(4.0, 0.0, -14.0)],
	])
	var free: float = _best(ctx)
	assert_gt(free, -INF, "without icing there is a dump to make")
	ctx.icing_enforced = true
	assert_lt(_best(ctx), free, "icing costs a dump that crosses untouched")


func test_the_launch_scratch_holds_every_launch() -> void:
	assert_eq(AICarrierDumpSearch._MAX_LAUNCHES,
			AICarrierDumpSearch.AIM_POINTS.size() * AICarrierDumpSearch.PACE_FRACS.size())


# Five across their line a stride in front of a carrier at speed, a winger
# flying wide and a trailer: `with_support` false leaves the carrier alone.
# Wall to wall, so no cut takes him round the end of it.
func _stand_up_line(with_support: bool) -> RoleContext:
	var skaters: Array = [
		[10, 1, Vector3(-9.0, 0.0, -7.0), Vector3(0.0, 0.0, -2.0)],
		[11, 1, Vector3(-4.5, 0.0, -6.8), Vector3(0.0, 0.0, -2.0)],
		[12, 1, Vector3(0.0, 0.0, -6.5), Vector3(0.0, 0.0, -2.0)],
		[13, 1, Vector3(4.5, 0.0, -6.8), Vector3(0.0, 0.0, -2.0)],
		[14, 1, Vector3(9.0, 0.0, -7.0), Vector3(0.0, 0.0, -2.0)],
	]
	if with_support:
		skaters.append([2, TEAM_ID, Vector3(9.5, 0.0, -2.0), Vector3(0.0, 0.0, -8.5)])
		skaters.append([3, TEAM_ID, Vector3(-6.0, 0.0, 2.0), Vector3(0.0, 0.0, -7.0)])
	return _ctx(Vector3(0.0, 0.0, -3.5), Vector3(0.0, 0.0, -7.0), skaters)


func test_a_won_dump_is_worth_the_support_that_arrives_with_it() -> void:
	# A corner won with their D caught up the ice: what the puck is worth there is
	# the feed to the winger coming in with it.
	var alone: RoleContext = _rush(2.0)
	alone.snapshot.skater_states.erase(2)
	alone.team_id_by_peer.erase(2)
	assert_gt(_best(_rush(2.0)), _best(alone))


func test_against_a_stand_up_line_the_carrier_dumps_it_in() -> void:
	var alone := AIRoleCarrier.new()
	alone.decide(_stand_up_line(false))
	assert_eq(alone.intended_action, AIRoleCarrier.INTENT_DUMP, "walled off at the line, he dumps it")
	assert_eq(alone.pass_target_peer_id, -1, "to the ice, not to a receiver")
	assert_true(alone.dump_target.is_finite())
	# With a trailer behind him the drop pass is a play too, and the two are
	# close: either moves the puck, neither carries it into the wall.
	var supported := AIRoleCarrier.new()
	supported.decide(_stand_up_line(true))
	assert_true(supported.intended_action in [AIRoleCarrier.INTENT_DUMP, AIRoleCarrier.INTENT_PASS],
			"with support he still moves the puck")


func test_a_dump_in_is_chipped_and_a_rim_is_not() -> void:
	var c := AIRoleCarrier.new()
	c.decide(_stand_up_line(false))
	assert_eq(c.intended_action, AIRoleCarrier.INTENT_DUMP)
	assert_true(c.dump_lofted, "the dump-in goes in over the sticks")
	assert_false(AIRoleCarrier.new().dump_lofted, "nothing is chipped by default")


func test_a_dump_their_keeper_covers_is_a_faceoff_in_his_zone() -> void:
	# Their keeper plays no puck out: one slowing at his feet he covers, and where
	# a cover is whistled the faceoff in his zone is what losing it to him is
	# worth, priced as an icing's. One he saves stays live, whistle or not.
	# Placed off their goal line, so the dump's trip to him is the fixture's.
	var their_line: float = -GameRules.GOAL_LINE_Z
	var ctx: RoleContext = _ctx(Vector3(-1.0, 0.0, their_line + 31.0), Vector3(0.0, 0.0, -7.5), [
		[201, 1, Vector3(-1.0, 0.0, their_line + 23.5), Vector3(0.0, 0.0, -2.0)]])
	var field := AICarrierField.new()
	field.fill(ctx)
	field.fill_receivers(ctx, ctx.self_pos)
	var dump := AICarrierDumpSearch.new(field)
	dump.search(ctx)
	var covered: int = 0
	for k: int in dump._count:
		if dump._skip[k]:
			continue
		ctx.covers_whistled = false
		var play_on: float = dump._value(ctx, k)
		ctx.covers_whistled = true
		var whistled: float = dump._value(ctx, k)
		if dump._keeper_covers[k]:
			covered += 1
			assert_ne(whistled, play_on, "launch %d: his cover is a faceoff" % k)
		else:
			assert_eq(whistled, play_on, "launch %d: a puck he does not cover plays on" % k)
	assert_gt(covered, 0, "the fixture has a dump that dies at his feet")


func test_a_dump_round_behind_their_net_is_their_keepers() -> void:
	# Nobody of ours near it: he is out to stop it, and with him pulled he is not.
	var ctx: RoleContext = _ctx(Vector3(0.0, 0.0, -4.0), Vector3(0.0, 0.0, -6.0), [[10, 1, Vector3(3.0, 0.0, 6.0)]])
	var field := AICarrierField.new()
	field.fill(ctx)
	field.fill_receivers(ctx, ctx.self_pos)
	var goal: Vector3 = ctx.attacking_goal_pos
	var rim: Array[Vector3] = []
	var p := Vector3(12.0, 0.0, goal.z + 6.0)
	var v := Vector3(0.6, 0.0, -20.0)
	for _i: int in AICarrierDumpSearch.STEPS:
		var stepped: Transform3D = AITrajectory.step_puck_3d(p, v, AICarrierDumpSearch.STEP_DT)
		p = stepped.origin
		v = stepped.basis.x
		rim.append(p)
	var home := Vector3(0.0, 0.0, goal.z + 0.8)
	var at: float = AIGoalieModel.stops_behind_net_s(rim, Vector3(12.0, 0.0, goal.z + 6.0),
			AICarrierDumpSearch.STEP_DT, home, goal, field.rushers)
	assert_true(is_finite(at), "his to stop")
	assert_eq(AIGoalieModel.stops_behind_net_s(rim, Vector3(12.0, 0.0, goal.z + 6.0),
			AICarrierDumpSearch.STEP_DT, Vector3.ZERO, goal, field.rushers), INF, "not from up the ice")
	field.rushers.at.append(Vector2(5.0, 1.0))
	field.rushers.going.append(Vector2.ZERO)
	assert_eq(AIGoalieModel.stops_behind_net_s(rim, Vector3(12.0, 0.0, goal.z + 6.0),
			AICarrierDumpSearch.STEP_DT, home, goal, field.rushers), INF, "nor with a man waiting on it")


func test_the_chip_flies_over_a_stick_and_into_a_body() -> void:
	# Fired at their corner at 20 m/s: a man standing 3 m along it and a metre to
	# the side has it over his stick, one standing on its line stops it.
	var dump := AICarrierDumpSearch.new(AICarrierField.new())
	var origin := Vector3(0.0, 0.0, -2.0)
	var dir := Vector3(0.4, 0.0, -1.0).normalized()
	var side := Vector3(-dir.z, 0.0, dir.x)
	var vel: Vector3 = AICarrierDumpSearch.launch_vel(dir, 20.0)
	var from: Vector3 = AICarrierDumpSearch.launch_pos(origin)
	assert_true(dump._walk(origin, vel), "a path clear of the nets")
	var t_air: float = AILoosePuckChase.race_playable_time(from, vel)
	assert_gt(t_air, 0.2, "the chip is in the air for a stretch")
	var beside: float = dump._meet_time(from, vel, origin + dir * 3.0 + side, Vector3.ZERO, null,
			0.0, true)
	assert_gt(beside, t_air, "a stick beside its path plays it only once it is down")
	var on_line: float = dump._meet_time(from, vel, origin + dir * 3.0, Vector3.ZERO, null,
			0.0, true)
	assert_lt(on_line, t_air, "a body on its line stops it in the air")


# A 2-on-1 a few strides short of their line: the carrier up the left lane with
# a backchecker on his hip, his mate level in the right lane, their lone D
# backing in ahead at `gap` and `d_x`, their keeper home and facing the puck.
func _two_on_one(body_z: float, gap: float, d_x: float) -> RoleContext:
	var v := Vector3(0.0, 0.0, -7.0)
	var ctx: RoleContext = _ctx(Vector3(-5.0, 0.0, body_z), v, [
		[2, TEAM_ID, Vector3(4.0, 0.0, body_z), v],
		[10, 1, Vector3(d_x, 0.0, body_z - gap), Vector3(0.0, 0.0, -3.0)],
		[11, 1, Vector3(-2.0, 0.0, body_z + 6.0), Vector3(0.0, 0.0, -7.5)],
	])
	ctx.snapshot.puck_state.position = ctx.self_pos + Vector3(0.0, 0.0, -1.1)
	var keeper := GoalieNetworkState.new()
	keeper.position_z = ctx.attacking_goal_pos.z + 1.0
	keeper.rotation_y = atan2(-(ctx.self_pos.x - keeper.position_x),
			-(ctx.self_pos.z - keeper.position_z))
	ctx.snapshot.goalie_states[1 - TEAM_ID] = keeper
	return ctx


func test_with_the_numbers_there_is_no_dump_in() -> void:
	# The stand-up line he dumps against, read as ours on numbers: the dump-in
	# leaves the compete (a tactical rule, ctx.numbers_up).
	var ctx: RoleContext = _stand_up_line(true)
	ctx.numbers_up = true
	var c := AIRoleCarrier.new()
	c.decide(ctx)
	assert_eq(c._phase_dump_score, -INF, "not searched")
	assert_false(c.intended_action == AIRoleCarrier.INTENT_DUMP and c._dumping_in,
			"nor fired")


func test_a_two_on_one_is_not_dumped_away() -> void:
	# The lone D gets back to his house long before a dump's feed out of the
	# corner reaches either of us, so the numbers are not given up for a race.
	for body_z: float in [0.0, -2.0, -4.0]:
		for gap: float in [5.0, 8.0]:
			for d_x: float in [-2.0, 0.0]:
				var c := AIRoleCarrier.new()
				c.decide(_two_on_one(body_z, gap, d_x))
				assert_ne(c.intended_action, AIRoleCarrier.INTENT_DUMP,
						"2-on-1 from z %.0f, D %.0f m ahead at x %.0f: no dump" % [body_z, gap, d_x])


# ── The clear (search_clear) ─────────────────────────────────────────────────

func _clear(ctx: RoleContext) -> AICarrierDumpSearch:
	var field := AICarrierField.new()
	field.fill(ctx)
	field.fill_receivers(ctx, ctx.self_pos)
	var dump := AICarrierDumpSearch.new(field)
	dump.search_clear(ctx)
	return dump


func test_a_clear_from_our_zone_goes_up_the_ice() -> void:
	var dump: AICarrierDumpSearch = _clear(_ctx(Vector3(8.0, 0.0, 22.0), Vector3.ZERO, [
		[10, 1, Vector3(-6.0, 0.0, 12.0)],
	]))
	assert_ne(dump.clear_dir, Vector3.ZERO, "an open sheet has a clear")
	assert_lt(dump.clear_dir.z, 0.0, "toward their end")
	assert_gt(dump.clear_pace, 0.0)
	assert_false(dump.clear_pressured, "nobody is on him")


func test_a_body_in_every_lane_leaves_no_clear() -> void:
	# A wall of bodies a stride up the ice of the carrier, across the rink.
	var wall: Array = []
	for i: int in 34:
		wall.append([10 + i, 1, Vector3(-13.2 + 0.8 * i, 0.0, 19.5)])
	var dump: AICarrierDumpSearch = _clear(_ctx(Vector3(0.0, 0.0, 21.0), Vector3.ZERO, wall))
	assert_eq(dump.clear_dir, Vector3.ZERO, "every chip is knocked down inside our line")


func test_a_stick_a_stride_off_is_pressure() -> void:
	var dump: AICarrierDumpSearch = _clear(_ctx(Vector3(8.0, 0.0, 22.0), Vector3.ZERO, [
		[10, 1, Vector3(8.0, 0.0, 19.5)],
	]))
	assert_true(dump.clear_pressured)


func test_no_clear_from_inside_their_zone() -> void:
	var dump: AICarrierDumpSearch = _clear(_ctx(Vector3(0.0, 0.0, -15.0), Vector3.ZERO, []))
	assert_eq(dump.clear_dir, Vector3.ZERO)


# ── Told to by a ping ────────────────────────────────────────────────────────

func _intent(ctx: RoleContext) -> int:
	var carrier := AIRoleCarrier.new()
	carrier.decide(ctx)
	return carrier.intended_action


func test_a_dump_call_sends_it_down_the_ice_with_nobody_on_him() -> void:
	# Free in his own zone, then through the middle: neither is a puck he would
	# give up himself.
	for at: Vector3 in [Vector3(6.0, 0.0, 14.0), Vector3(6.0, 0.0, 1.0)]:
		var ctx: RoleContext = _ctx(at, Vector3(0.0, 0.0, -4.0), [
				[2, 0, Vector3(-6.0, 0.0, at.z)], [3, 1, Vector3(0.0, 0.0, -14.0)],
				[4, 1, Vector3(-5.0, 0.0, -16.0)]])
		assert_ne(_intent(ctx), AIRoleCarrier.INTENT_DUMP, "fixture sanity: he keeps it")
		ctx.ping_dump_active = true
		assert_eq(_intent(ctx), AIRoleCarrier.INTENT_DUMP, "from %s" % at)
