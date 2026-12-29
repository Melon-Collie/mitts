extends GutTest

# AIRoleDefenseman — the 5v5 off-puck D (plan §4). Team 0 defends +Z and
# attacks -Z; peer 1 is the bot under test. Where the walk-the-line argmax
# currently stands is the snapshot, test_point_walk_snapshot.

const Snapshot := preload("res://tests/snapshot.gd")
const SNAPSHOT_PATH := "res://tests/unit/rules/snapshots/role_defenseman.txt"
const TEAM_ID: int = 0
const OUR_NET_Z: float = GameRules.GOAL_LINE_Z
const COVERED_STAND := Vector3(6.71, 0.0, -8.29)


# `home_side` is the D's lobby home side (-1 = LD, +1 = RD), which sets his
# defensive home post and therefore the line his station retreats down
# (AILastManDiscipline.station_retreat_floor). Defaults to the right-side D, matching
# the strong-side stations most of these cases exercise. Leaving it at
# RoleContext's 0 default would put the post dead centre — a body no real 5v5
# defenseman has — and make every retreat artificially central.
func _make_ctx(self_pos: Vector3, skaters: Array = [],
		carrier_pid: int = -1, puck_pos: Vector3 = Vector3.ZERO,
		strong_x: float = 1.0, home_side: float = 1.0) -> RoleContext:
	var snap := WorldSnapshot.new()
	var have_self: bool = false
	for entry: Array in skaters:
		if entry[0] == 1:
			have_self = true
	if not have_self:
		var s := SkaterNetworkState.new()
		s.position = self_pos
		snap.skater_states[1] = s
	for entry: Array in skaters:
		var sk := SkaterNetworkState.new()
		sk.position = entry[2]
		sk.velocity = entry[3] if entry.size() > 3 else Vector3.ZERO
		snap.skater_states[entry[0]] = sk
	var puck := PuckNetworkState.new()
	puck.carrier_peer_id = carrier_pid
	if carrier_pid != -1 and snap.skater_states.has(carrier_pid):
		puck.position = snap.skater_states[carrier_pid].position
	else:
		puck.position = puck_pos
	snap.puck_state = puck

	var team_map: Dictionary = {1: TEAM_ID}
	for entry: Array in skaters:
		team_map[entry[0]] = entry[1]

	var ctx := RoleContext.new()
	ctx.snapshot = snap
	ctx.self_pos = self_pos
	ctx.team_id = TEAM_ID
	ctx.peer_id = 1
	ctx.attacking_goal_pos = Vector3(0.0, 0.0, -OUR_NET_Z)
	ctx.defending_goal_pos = Vector3(0.0, 0.0, OUR_NET_Z)
	ctx.own_goal_dir = 1.0
	ctx.team_id_by_peer = team_map
	ctx.strong_x = strong_x
	ctx.team_size = 5
	ctx.self_is_defense = true
	ctx.self_home_side = home_side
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


# ── OZONE points ─────────────────────────────────────────────────────────────

func test_a_point_on_his_stand_is_a_receiver_the_carrier_may_feed() -> void:
	# The pass search drops a receiver whose lead is not past the reception
	# buffer, which left the low-to-high to the point off for half the cycle.
	assert_gt(AIRoleDefenseman.POINT_INSET_M,
			AICarrierField.OZ_RECEIVE_LINE_BUFFER_M + GameRules.DEFAULT_BLADE_LENGTH_M - 0.001,
			"the point stands a blade past the carrier's reception buffer")


func test_point_holds_just_inside_the_offensive_blue_line() -> void:
	# Own carrier cycling low, no opponents: the strong point stands at the
	# line on the strong side.
	var ctx: RoleContext = _make_ctx(Vector3(6.0, 0.0, -8.0),
			[[2, TEAM_ID, Vector3(8.0, 0.0, -22.0)]], 2)
	var d: RoleDecision = AIRoleDefenseman.decide(ctx, AIRoleSlots.Slot.POINT_STRONG)
	# Inside the zone (z past the attacking blue line), near the line.
	assert_lt(d.target_position.z, -GameRules.BLUE_LINE_Z + 0.01)
	assert_gt(d.target_position.z, -GameRules.BLUE_LINE_Z - 6.0)
	assert_gt(d.target_position.x, 0.0, "strong point works the strong side")


# A shot-blocker parked 3 m down the lane from the point's stand to the net.
func _covered_wall_lane_ctx() -> RoleContext:
	var blocker: Vector3 = COVERED_STAND + (Vector3(0, 0, -OUR_NET_Z) - COVERED_STAND).normalized() * 3.0
	return _make_ctx(COVERED_STAND, [
			[2, TEAM_ID, Vector3(8.0, 0.0, -22.0)],
			[10, 1, blocker],
	], 2)


func test_point_walks_off_a_covered_shot_lane() -> void:
	# The walk-the-line argmax moves the stand to a lane the point shot gets
	# through better than it does from the covered stand.
	var ctx: RoleContext = _covered_wall_lane_ctx()
	var blocker: Array[Vector3] = [ctx.snapshot.skater_states[10].position]
	var net := Vector3(0, 0, -OUR_NET_Z)
	var target: Vector3 = AIRoleDefenseman.decide(ctx, AIRoleSlots.Slot.POINT_STRONG).target_position
	assert_gt(AIPuckLane.lane_clear(target, net, blocker, ctx.self_wrister_shot_speed),
			AIPuckLane.lane_clear(COVERED_STAND, net, blocker, ctx.self_wrister_shot_speed),
			"a blocked lane walks the point to a clearer one; got %s" % target)


func test_point_holds_the_line_against_high_zone_coverage() -> void:
	# The reported oscillation bug. Own team cycling deep in the O-zone, a
	# defending winger covering the point HIGH in his zone (the researched
	# D-zone winger stand) — no puck on his blade. The old beat-him-to-our-net
	# radius read that winger as an un-raceable counter threat (equal top
	# speeds, similar distance home) and sagged the point to center ice, then
	# skated back up when he drifted deeper: blue-line-to-blue-line pacing.
	# The grounded read: a counter must move the PUCK (outlet flight, then a
	# carry the point man stands directly in the path of), so the line holds.
	var line_stand := Vector3(6.71, 0.0, -8.29)
	var ctx: RoleContext = _make_ctx(line_stand, [
			[2, TEAM_ID, Vector3(8.0, 0.0, -22.0)],   # our carrier, cycling low
			[10, 1, Vector3(5.0, 0.0, -10.0)],        # winger covering the point
			[11, 1, Vector3(-4.0, 0.0, -21.0)],       # rest of the coverage, low
			[12, 1, Vector3(3.0, 0.0, -24.0)],
	], 2)
	var d: RoleDecision = AIRoleDefenseman.decide(ctx, AIRoleSlots.Slot.POINT_STRONG)
	assert_lt(d.target_position.z, -GameRules.BLUE_LINE_Z + 0.01,
			"puckless high coverage must not chase the point off the line; got %s"
			% d.target_position)


func test_point_does_not_pace_the_neutral_zone_as_coverage_jitters() -> void:
	# Stability half of the oscillation regression: as the covering winger
	# drifts up and down his wall with small velocity swings (a real cycle's
	# coverage motion), the point's stand must stay in the zone every single
	# read — the old radius model flipped between "hold the line" and "sag to
	# center ice" whenever the winger's naive ETA-home crossed the knife edge.
	for wz: float in [-14.0, -12.0, -10.0, -8.5, -10.0, -13.0]:
		for wvz: float in [-1.5, 0.0, 1.5]:
			var ctx: RoleContext = _make_ctx(Vector3(6.71, 0.0, -8.29), [
					[2, TEAM_ID, Vector3(8.0, 0.0, -22.0)],
					[10, 1, Vector3(5.0, 0.0, wz), Vector3(0.0, 0.0, wvz)],
			], 2)
			var d: RoleDecision = AIRoleDefenseman.decide(
					ctx, AIRoleSlots.Slot.POINT_STRONG)
			assert_lt(d.target_position.z, -GameRules.BLUE_LINE_Z + 2.0,
					("coverage jitter (wz=%.1f wvz=%.1f) must not pull the point"
					+ " out of the zone; got %s") % [wz, wvz, d.target_position])


func test_point_sags_when_the_race_home_is_lost() -> void:
	# A stretch opponent already behind our point pair, burning for our net: the
	# stand must be pulled out of the deep zone. He sits at centre ice rather than
	# past our blue line — inside our zone ahead of the puck he would be
	# offside-positioned, and an illegal outlet is deliberately NOT a counter
	# threat (see test_offside_cherry_picker_does_not_drag_the_valve_home).
	var ctx: RoleContext = _make_ctx(Vector3(6.0, 0.0, -8.0), [
			[2, TEAM_ID, Vector3(8.0, 0.0, -22.0)],
			[10, 1, Vector3(0.0, 0.0, 5.0), Vector3(0.0, 0.0, 8.0)],
	], 2)
	var d: RoleDecision = AIRoleDefenseman.decide(ctx, AIRoleSlots.Slot.POINT_STRONG)
	var stand_dist_home: float = d.target_position.distance_to(Vector3(0, 0, OUR_NET_Z))
	var line_dist_home: float = Vector3(6.71, 0, -8.29).distance_to(Vector3(0, 0, OUR_NET_Z))
	assert_lt(stand_dist_home, line_dist_home,
			"a lurking stretch threat pulls the point toward home")


# ── FORECHECK line pair ──────────────────────────────────────────────────────

func test_dp_holds_the_line_on_a_bottled_forecheck() -> void:
	# Opp carrier pinned deep in THEIR zone, nobody moving: the read allows the
	# forward stand, and the stand is the OFFENSIVE BLUE LINE on the lane — the
	# 1-2-2's back wall (docs/5v5-ai-plan.md §2). Just inside the line, because
	# the job there is keeping pucks in.
	#
	# This replaced a pinch to the top of the end-zone circles, which put BOTH
	# defencemen 8.8 m inside the line, unconditionally — the weak-side D
	# included, and 9 m deeper than the slot election that assigns them races
	# to. The plan lists a deliberate D pinch as a v1 non-goal precisely because
	# it is a per-puck read (my winger owns the wall, a forward is covering
	# behind me) rather than a standing shape.
	var ctx: RoleContext = _make_ctx(Vector3(6.0, 0.0, -4.0),
			[[10, 1, Vector3(4.0, 0.0, -24.0)]], 10)
	var d: RoleDecision = AIRoleDefenseman.decide(ctx, AIRoleSlots.Slot.DP_STRONG)
	assert_almost_eq(d.target_position.z,
			-(GameRules.BLUE_LINE_Z + AIRoleDefenseman.DP_LINE_INSET_M), 0.6,
			"holds the offensive blue line when the play is bottled")
	assert_almost_eq(d.target_position.x, 6.7, 0.1, "strong lane inside the dots")


func test_the_weak_side_d_holds_the_line_too_never_deeper() -> void:
	# The asymmetry that must NOT exist: whatever the strong-side D is doing,
	# the weak-side D is the safety, so he is never deeper into their zone than
	# his partner. Same bottled forecheck as above.
	var ctx: RoleContext = _make_ctx(Vector3(6.0, 0.0, -4.0),
			[[10, 1, Vector3(4.0, 0.0, -24.0)]], 10)
	var strong: RoleDecision = AIRoleDefenseman.decide(
			ctx, AIRoleSlots.Slot.DP_STRONG)
	var weak: RoleDecision = AIRoleDefenseman.decide(
			ctx, AIRoleSlots.Slot.DP_WEAK)
	assert_gte(weak.target_position.z, strong.target_position.z - 0.01,
			"the weak-side D is never deeper in their zone than the strong side")
	assert_almost_eq(weak.target_position.z,
			-(GameRules.BLUE_LINE_Z + AIRoleDefenseman.DP_LINE_INSET_M), 0.6,
			"the weak-side D holds the line as well")


func test_dp_releases_the_pinch_as_the_breakout_forms() -> void:
	# The gap-up seam: the carrier has controlled the puck and is gathering
	# speed up-ice — still deep in HIS zone, the puck not yet out. The pinch
	# must already be fully released (back at/behind the blue line, sliding
	# down the NZ): the set-arrival margin collapses the mid-path stations
	# while the breakout is FORMING, not after the carrier is at full flight
	# past the line ("start backing off as the puck is exiting the O-zone").
	var ctx: RoleContext = _make_ctx(Vector3(6.0, 0.0, -14.0), [
			[10, 1, Vector3(2.0, 0.0, -14.0), Vector3(0.0, 0.0, 7.0)],
	], 10)
	var d: RoleDecision = AIRoleDefenseman.decide(ctx, AIRoleSlots.Slot.DP_STRONG)
	assert_gt(d.target_position.z, -GameRules.BLUE_LINE_Z - 0.01,
			"the pinch is released to the NZ side while the puck is still exiting; got %s"
			% d.target_position)


func _line_d_against(carrier_pos: Vector3, carrier_vel: Vector3) -> RoleDecision:
	var ctx: RoleContext = _make_ctx(
			Vector3(6.7, 0.0, -(GameRules.BLUE_LINE_Z + AIRoleDefenseman.DP_LINE_INSET_M)),
			[[10, 1, carrier_pos, carrier_vel]], 10)
	return AIRoleDefenseman.decide(ctx, AIRoleSlots.Slot.DP_STRONG)


func test_dp_holds_the_line_while_the_carrier_skates_out_of_his_corner() -> void:
	# Moving our way, but the length of the zone off: outside the gap the D has
	# to keep on him, holding the line gives up nothing.
	var d: RoleDecision = _line_d_against(Vector3(10.0, 0.0, -25.0), Vector3(0.0, 0.0, 3.0))
	assert_almost_eq(d.target_position.z,
			-(GameRules.BLUE_LINE_Z + AIRoleDefenseman.DP_LINE_INSET_M), 0.1,
			"a carrier leaving his corner does not move the line; got %s" % d.target_position)


func test_dp_backs_off_a_carrier_in_step_with_him() -> void:
	# Inside the gap he gives ice down his own lane, as much as the gap asks:
	# more for a carrier nearer, and short of his post while the carrier is still
	# in their zone.
	var line_z: float = -(GameRules.BLUE_LINE_Z + AIRoleDefenseman.DP_LINE_INSET_M)
	var far: RoleDecision = _line_d_against(Vector3(4.0, 0.0, -19.0), Vector3(0.0, 0.0, 6.0))
	var near: RoleDecision = _line_d_against(Vector3(4.0, 0.0, -16.0), Vector3(0.0, 0.0, 6.0))
	assert_gt(far.target_position.z, line_z + 0.5, "he gives ice to a carrier coming at pace")
	assert_gt(near.target_position.z, far.target_position.z + 0.5,
			"and more of it the nearer the carrier is")
	assert_lt(near.target_position.z, GameRules.BLUE_LINE_Z - 0.5,
			"but he is not sent home for a carrier still in their zone; got %s"
			% near.target_position)
	assert_almost_eq(near.target_position.x, 6.7, 0.01, "down his own lane")


func test_dp_sags_off_a_stretch_threat() -> void:
	# A stretch man lurking at center ice: the race home shrinks — the line
	# stand slides down the NZ toward our end.
	var ctx: RoleContext = _make_ctx(Vector3(6.0, 0.0, -4.0), [
			[10, 1, Vector3(4.0, 0.0, -24.0)],
			[11, 1, Vector3(0.0, 0.0, 2.0), Vector3(0.0, 0.0, 6.0)],
	], 10)
	var d: RoleDecision = AIRoleDefenseman.decide(ctx, AIRoleSlots.Slot.DP_WEAK)
	assert_gt(d.target_position.z, -GameRules.BLUE_LINE_Z + 0.5,
			"the stand sags off the line when the race home tightens")


# ── TRANS_OFFENSE valve ───────────────────────────────────────────────────────────

func test_valve_trails_the_rush_at_speed() -> void:
	var ctx: RoleContext = _make_ctx(Vector3(0.0, 0.0, 6.0),
			[[2, TEAM_ID, Vector3(2.0, 0.0, -4.0)]], 2)
	var d: RoleDecision = AIRoleDefenseman.decide(ctx, AIRoleSlots.Slot.DVALVE)
	assert_true(d.arrive_at_speed, "the valve paces a moving waypoint")
	assert_gt(d.target_position.z, -4.0, "trails goal-side of the carrier")
	assert_almost_eq(d.target_position.x, 0.0, 0.5, "central reset lane")


func test_valve_never_loses_the_race_home() -> void:
	# An ONSIDE burner (in the NZ, driving at our net) behind the valve: the
	# race-home cap must pull the trail point toward our net, whatever the
	# carrier is doing. (In the NZ he's a legal outlet — an opponent already
	# INSIDE our zone is the offside cherry-picker the next test covers.)
	var ctx: RoleContext = _make_ctx(Vector3(0.0, 0.0, 6.0), [
			[2, TEAM_ID, Vector3(2.0, 0.0, -18.0)],
			[10, 1, Vector3(1.0, 0.0, 4.0), Vector3(0.0, 0.0, 7.0)],
	], 2)
	var d: RoleDecision = AIRoleDefenseman.decide(ctx, AIRoleSlots.Slot.DVALVE)
	# The un-threatened trail point would sit a zone behind the carrier
	# (z ≈ -8); the burner already behind the valve must pull the stand
	# well into our half, near even with him — never left playing catch-up.
	assert_gt(d.target_position.z, 5.0,
			"a deep burner pulls the valve home toward even; got %s"
			% d.target_position)


func test_offside_cherry_picker_does_not_drag_the_valve_home() -> void:
	# The same lurker parked INSIDE our zone while we possess in the NZ: he
	# is offside-positioned — no legal outlet exists to him where he stands
	# (ARCADE ghosts him, NHL whistles the touch), so his counter channel
	# routes through his blue-line tag-up and the valve keeps trailing the
	# rush instead of babysitting a man who cannot be passed to.
	var ctx: RoleContext = _make_ctx(Vector3(0.0, 0.0, 6.0), [
			[2, TEAM_ID, Vector3(2.0, 0.0, -18.0)],
			[10, 1, Vector3(1.0, 0.0, 14.0), Vector3(0.0, 0.0, 7.0)],
	], 2)
	var d: RoleDecision = AIRoleDefenseman.decide(ctx, AIRoleSlots.Slot.DVALVE)
	assert_lt(d.target_position.z, 0.0,
			"an illegal outlet does not drag the valve off the trail; got %s"
			% d.target_position)


func test_off_ruleset_plays_the_cherry_picker_as_live() -> void:
	# Same fixture with offsides OFF: the cherry-picker is a genuine doorstep
	# outlet and the valve must respect him again.
	var ctx: RoleContext = _make_ctx(Vector3(0.0, 0.0, 6.0), [
			[2, TEAM_ID, Vector3(2.0, 0.0, -18.0)],
			[10, 1, Vector3(1.0, 0.0, 14.0), Vector3(0.0, 0.0, 7.0)],
	], 2)
	# The read is built inside _make_ctx under the default ruleset — refill it for
	# OFF (production rebuilds it every brain tick from the latched rule set).
	ctx.rush_read.fill(ctx.snapshot, TEAM_ID, OUR_NET_Z, ctx.team_id_by_peer,
			{}, {}, false)
	var d: RoleDecision = AIRoleDefenseman.decide(ctx, AIRoleSlots.Slot.DVALVE)
	assert_gt(d.target_position.z, 5.0,
			"with no offside rule the lurker is real and pulls the valve home; got %s"
			% d.target_position)


# ── NEUTRAL back pair ────────────────────────────────────────────────────────

func test_dback_holds_side_posts_at_our_blue_line() -> void:
	var ctx: RoleContext = _make_ctx(Vector3(-4.0, 0.0, 6.0), [],
			-1, Vector3(0.0, 0.0, -2.0))
	var left: RoleDecision = AIRoleDefenseman.decide(ctx, AIRoleSlots.Slot.DBACK_L)
	var right: RoleDecision = AIRoleDefenseman.decide(ctx, AIRoleSlots.Slot.DBACK_R)
	assert_lt(left.target_position.x, 0.0)
	assert_gt(right.target_position.x, 0.0)
	assert_almost_eq(left.target_position.z, GameRules.BLUE_LINE_Z, 0.1)


func test_dback_shades_with_the_puck() -> void:
	var ctx: RoleContext = _make_ctx(Vector3(-4.0, 0.0, 6.0), [],
			-1, Vector3(10.0, 0.0, -2.0))
	var left: RoleDecision = AIRoleDefenseman.decide(ctx, AIRoleSlots.Slot.DBACK_L)
	assert_gt(left.target_position.x, -5.0,
			"the back post slides toward the puck side, bounded")


# ── O-zone rim keep-ins (breakout plan §C.3) ─────────────────────────────────
# A board-hugging clear coming up MY wall pre-empts the walk: step to the
# boards at the line and kill it — gated by the honest intercept race.

func test_point_steps_to_the_wall_on_a_winnable_rim() -> void:
	# Rim fired up the +x wall from deep in the attacking zone; the strong
	# point (side +x) wins the race to the line comfortably.
	var ctx: RoleContext = _make_ctx(Vector3(9.5, 0.0, -9.3),
			[[2, TEAM_ID, Vector3(0.0, 0.0, -20.0)]], -1,
			Vector3(11.5, 0.0, -22.0))
	ctx.snapshot.puck_state.velocity = Vector3(0.2, 0.0, 10.5)
	var d: RoleDecision = AIRoleDefenseman.decide(ctx, AIRoleSlots.Slot.POINT_STRONG)
	assert_gt(d.target_position.x, 10.5, "the keep-in stand is ON the wall")
	assert_almost_eq(d.target_position.z, -(GameRules.BLUE_LINE_Z + 0.5), 0.01,
			"...at the blue line, just inside the zone")
	assert_true(d.arrive_at_speed, "attack the meet point in stride")


func test_point_bails_when_the_rim_wins_the_race() -> void:
	# The same rim already at the hash marks and flying — the race is lost;
	# chasing it seals the point out of the play. Hold the walk instead.
	var ctx: RoleContext = _make_ctx(Vector3(6.7, 0.0, -9.3),
			[[2, TEAM_ID, Vector3(0.0, 0.0, -20.0)]], -1,
			Vector3(11.5, 0.0, -10.0))
	ctx.snapshot.puck_state.velocity = Vector3(0.2, 0.0, 12.0)
	var d: RoleDecision = AIRoleDefenseman.decide(ctx, AIRoleSlots.Slot.POINT_STRONG)
	assert_lt(d.target_position.x, 10.5,
			"a lost race holds the station — never chase a gone puck")


func test_point_ignores_a_slow_drifting_wall_puck() -> void:
	# Below rim pace it's an ordinary loose puck — the chase election's
	# business, not a keep-in pre-empt.
	var ctx: RoleContext = _make_ctx(Vector3(9.5, 0.0, -9.3),
			[[2, TEAM_ID, Vector3(0.0, 0.0, -20.0)]], -1,
			Vector3(11.5, 0.0, -22.0))
	ctx.snapshot.puck_state.velocity = Vector3(0.0, 0.0, 3.0)
	var d: RoleDecision = AIRoleDefenseman.decide(ctx, AIRoleSlots.Slot.POINT_STRONG)
	assert_lt(d.target_position.x, 10.5, "a drifting puck is not a rim")


func test_weak_point_ignores_a_rim_on_the_far_wall() -> void:
	# The rim is on the +x wall; the weak point's wall is -x — his read
	# never fires, the strong point owns that boards lane.
	var ctx: RoleContext = _make_ctx(Vector3(-4.5, 0.0, -9.3),
			[[2, TEAM_ID, Vector3(0.0, 0.0, -20.0)]], -1,
			Vector3(11.5, 0.0, -22.0))
	ctx.snapshot.puck_state.velocity = Vector3(0.2, 0.0, 10.5)
	var d: RoleDecision = AIRoleDefenseman.decide(ctx, AIRoleSlots.Slot.POINT_WEAK)
	assert_lt(d.target_position.x, 0.0, "the weak point holds his own side")


# ── DBACK: the blue-line stand is numbers-bounded like every other station ───
# It was the one D station that held its line no matter what was behind it —
# the puckwatching last man standing at his own blue line into a guaranteed
# breakaway.

func test_dback_holds_the_line_when_nobody_is_behind_it() -> void:
	# The only opponent is deep in his own end, up-ice of the pair: nobody has
	# beaten them, so the stand is untouched and ordinary NZ shape is unchanged.
	var ctx: RoleContext = _make_ctx(Vector3(-4.0, 0.0, 6.0),
			[[2, 1 - TEAM_ID, Vector3(2.0, 0.0, -22.0)]],
			-1, Vector3(0.0, 0.0, -2.0))
	var d: RoleDecision = AIRoleDefenseman.decide(ctx, AIRoleSlots.Slot.DBACK_L)
	assert_almost_eq(d.target_position.z, GameRules.BLUE_LINE_Z, 0.1,
			"a contained counter leaves the blue-line stand alone")


func test_dback_holds_the_line_against_an_offside_lurker() -> void:
	# A man parked deep in our zone with the puck up ice. Under the enforced
	# ruleset he is not a threat at all — he cannot legally receive where he
	# stands — and the blue line is precisely the bound that says so. This is the
	# pair's whole reason to stand there, so the stand must not flinch.
	var ctx: RoleContext = _make_ctx(Vector3(-4.0, 0.0, 6.0),
			[[2, 1 - TEAM_ID, Vector3(2.0, 0.0, 13.0), Vector3(0.0, 0.0, 8.0)]],
			-1, Vector3(0.0, 0.0, -8.0))
	var d: RoleDecision = AIRoleDefenseman.decide(ctx, AIRoleSlots.Slot.DBACK_L)
	assert_almost_eq(d.target_position.z, GameRules.BLUE_LINE_Z, 0.1,
			"an illegal lurker does not pull the back pair off its line")


func test_dback_sags_off_the_line_against_a_threat_already_behind_it() -> void:
	# The same lurker with offsides OFF: now he is a genuine doorstep threat with
	# nobody covering, holding the line IS the breakaway, and the stand gives
	# ground down the retreat line until it is back on his covering side.
	var ctx: RoleContext = _make_ctx(Vector3(-4.0, 0.0, 6.0),
			[[2, 1 - TEAM_ID, Vector3(2.0, 0.0, 13.0), Vector3(0.0, 0.0, 8.0)]],
			-1, Vector3(0.0, 0.0, -8.0))
	# Refill the read for the OFF ruleset — production rebuilds it every brain
	# tick from the latched rule set.
	ctx.rush_read.fill(ctx.snapshot, TEAM_ID, OUR_NET_Z, ctx.team_id_by_peer,
			{}, {}, false)
	var d: RoleDecision = AIRoleDefenseman.decide(ctx, AIRoleSlots.Slot.DBACK_L)
	assert_gt(d.target_position.z, GameRules.BLUE_LINE_Z + 0.5,
			"the back pair sags home rather than stand into a breakaway")


# ── FORECHECK keep-ins: their clear up my wall ───────────────────────────────

func test_dp_keeps_their_wall_clear_in_at_the_line() -> void:
	# Their D rims it up the +x wall out of his corner. The strong-side D of the
	# line pair steps to the boards at the line instead of holding his lane.
	var ctx: RoleContext = _make_ctx(Vector3(6.7, 0.0, -8.29),
			[[10, 1, Vector3(8.0, 0.0, -24.0)]], -1,
			Vector3(11.8, 0.0, -22.0))
	ctx.snapshot.puck_state.velocity = Vector3(0.0, 0.0, 10.0)
	var d: RoleDecision = AIRoleDefenseman.decide(ctx, AIRoleSlots.Slot.DP_STRONG)
	assert_gt(d.target_position.x, 9.0, "the keep-in stand is out in the wall lane")
	assert_almost_eq(d.target_position.z, -(GameRules.BLUE_LINE_Z + 0.5), 0.01,
			"...at the line")


func test_weak_dp_keeps_a_clear_in_on_his_own_wall() -> void:
	# A clear up the weak wall is the weak D's to keep in — it is still the line.
	# His lane is further off the boards than his partner's, so the rim starts
	# deep enough in the corner for him to win the race to the crossing.
	var ctx: RoleContext = _make_ctx(
			Vector3(-AIRoleDefenseman.DP_WEAK_LANE_X_M, 0.0, -8.29),
			[[10, 1, Vector3(-8.0, 0.0, -24.0)]], -1,
			Vector3(-11.8, 0.0, -25.0))
	ctx.snapshot.puck_state.velocity = Vector3(0.0, 0.0, 10.0)
	var d: RoleDecision = AIRoleDefenseman.decide(ctx, AIRoleSlots.Slot.DP_WEAK)
	assert_lt(d.target_position.x, -9.0, "the weak D kills it on his wall")


# ── The pinch (#711) and the rotation behind it (#737) ───────────────────────

class StubStrategy extends TeamStrategyView:
	var slots: Dictionary = {}
	# The peers on a line slot who are forwards (a point the election gave one):
	# everyone else on one is a defenseman.
	var forwards_on_the_line: Array[int] = []

	func get_slot(peer_id: int) -> int:
		return slots.get(peer_id, AIRoleSlots.Slot.NONE)

	func position_of(peer_id: int) -> int:
		var on_the_line: bool = get_slot(peer_id) in [AIRoleSlots.Slot.POINT_STRONG,
				AIRoleSlots.Slot.POINT_WEAK, AIRoleSlots.Slot.DP_STRONG, AIRoleSlots.Slot.DP_WEAK]
		return PlayerRules.FIRST_DEFENSE_SLOT \
				if on_the_line and not forwards_on_the_line.has(peer_id) else 0


const PARTNER := 3
const FILLER := 4
const WALL_CARRIER := 10


# Me (peer 1) on DP_STRONG at the strong line stand, my partner on DP_WEAK, a
# forward on F3_WALL on the near wall, and their carrier bottled on my wall
# a few metres inside their line.
func _pinch_ctx(partner_pos: Vector3 = Vector3(-5.0, 0.0, -8.29),
		filler: bool = true, carrier_vel: Vector3 = Vector3.ZERO,
		carrier_pos: Vector3 = Vector3(11.5, 0.0, -12.5)) -> RoleContext:
	var skaters: Array = [
		[PARTNER, TEAM_ID, partner_pos],
		[WALL_CARRIER, 1, carrier_pos, carrier_vel],
		[11, 1, Vector3(-3.0, 0.0, -22.0)],
	]
	if filler:
		skaters.append([FILLER, TEAM_ID, Vector3(0.0, 0.0, -11.0)])
	var ctx: RoleContext = _make_ctx(Vector3(6.7, 0.0, -8.29), skaters, WALL_CARRIER)
	var strategy := StubStrategy.new()
	strategy.slots = {1: AIRoleSlots.Slot.DP_STRONG,
			PARTNER: AIRoleSlots.Slot.DP_WEAK, FILLER: AIRoleSlots.Slot.F3_WALL}
	ctx.team_brain = strategy
	return ctx


func test_the_pinch_depth_is_where_f3_wall_takes_the_wall() -> void:
	assert_almost_eq(AIRoleDefenseman.PINCH_MAX_DEPTH_M,
			GameRules.GOAL_LINE_Z - AIRoleForecheck.F3_WALL_DEPTH_OFF_GOAL_M
					- GameRules.BLUE_LINE_Z, 0.01,
			"the D's wall ends where F3_WALL's half-wall post begins")


func test_strong_d_pinches_a_bottled_wall_carrier_with_cover() -> void:
	var ctx: RoleContext = _pinch_ctx()
	var d: RoleDecision = AIRoleDefenseman.decide(ctx, AIRoleSlots.Slot.DP_STRONG)
	assert_true(d.pressures_puck, "the pinch is a pressurer on the carrier")
	assert_lt(d.target_position.z, -(GameRules.BLUE_LINE_Z + 2.0),
			"...down the wall, off the line; got %s" % d.target_position)


func test_no_pinch_without_a_forward_to_fill() -> void:
	var ctx: RoleContext = _pinch_ctx(Vector3(-5.0, 0.0, -8.29), false)
	var d: RoleDecision = AIRoleDefenseman.decide(ctx, AIRoleSlots.Slot.DP_STRONG)
	assert_false(d.pressures_puck, "nobody can fill my point — hold the line")
	assert_almost_eq(d.target_position.z,
			-(GameRules.BLUE_LINE_Z + AIRoleDefenseman.DP_LINE_INSET_M), 0.6)


func test_never_both_d_pinch() -> void:
	# My partner is already down his wall: I am the only D on the line.
	var ctx: RoleContext = _pinch_ctx(Vector3(-10.0, 0.0, -16.0))
	var d: RoleDecision = AIRoleDefenseman.decide(ctx, AIRoleSlots.Slot.DP_STRONG)
	assert_false(d.pressures_puck, "never both D")


func test_no_pinch_on_a_carrier_already_skating_out() -> void:
	var ctx: RoleContext = _pinch_ctx(Vector3(-5.0, 0.0, -8.29), true,
			Vector3(0.0, 0.0, 7.0))
	var d: RoleDecision = AIRoleDefenseman.decide(ctx, AIRoleSlots.Slot.DP_STRONG)
	assert_false(d.pressures_puck, "he is on his way out — the line is the play")


func test_no_pinch_into_the_corner() -> void:
	# Below the half-wall the wall is F3_WALL's.
	var ctx: RoleContext = _pinch_ctx(Vector3(-5.0, 0.0, -8.29), true,
			Vector3.ZERO, Vector3(11.0, 0.0, -21.0))
	var d: RoleDecision = AIRoleDefenseman.decide(ctx, AIRoleSlots.Slot.DP_STRONG)
	assert_false(d.pressures_puck, "the corner is not the D's")


func test_the_weak_d_never_pinches() -> void:
	# Same bottled carrier, but on the weak D's wall and him on DP_WEAK.
	var ctx: RoleContext = _pinch_ctx(Vector3(6.7, 0.0, -8.29), true,
			Vector3.ZERO, Vector3(-11.5, 0.0, -12.5))
	ctx.self_pos = Vector3(-5.0, 0.0, -8.29)
	ctx.snapshot.skater_states[1].position = ctx.self_pos
	var d: RoleDecision = AIRoleDefenseman.decide(ctx, AIRoleSlots.Slot.DP_WEAK)
	assert_false(d.pressures_puck, "the weak-side D is the safety")


func test_f3_wall_fills_the_point_while_the_strong_d_is_down_the_wall() -> void:
	# The forecheck half of the rotation, read from the forward's side.
	var ctx: RoleContext = _make_ctx(Vector3(0.0, 0.0, -11.0), [
		# Strong D, pinched: still driving down the wall onto the carrier.
		[2, TEAM_ID, Vector3(11.0, 0.0, -14.0), Vector3(1.0, 0.0, -4.0)],
		[3, TEAM_ID, Vector3(-5.0, 0.0, -8.29)],
		[10, 1, Vector3(11.8, 0.0, -14.5)],
	], 10)
	ctx.self_is_defense = false
	var strategy := StubStrategy.new()
	strategy.slots = {1: AIRoleSlots.Slot.F3_WALL, 2: AIRoleSlots.Slot.DP_STRONG,
			3: AIRoleSlots.Slot.DP_WEAK}
	ctx.team_brain = strategy
	var d: RoleDecision = AIRoleForecheck.decide_wall(ctx)
	var stand: Vector3 = AIRoleDefenseman.strong_point_stand(
			ctx, AIRoleSlots.Slot.DP_STRONG)
	assert_lt(d.target_position.distance_to(stand), 0.6,
			"F3_WALL takes the vacated strong point; got %s" % d.target_position)
	# And the weak D slides to the middle of the line.
	ctx.self_pos = Vector3(-5.0, 0.0, -8.29)
	ctx.self_is_defense = true
	ctx.peer_id = 3
	var w: RoleDecision = AIRoleDefenseman.decide(ctx, AIRoleSlots.Slot.DP_WEAK)
	assert_almost_eq(w.target_position.x, 0.0, 0.3,
			"the weak D holds the middle of the line")


func test_high_slot_fills_the_point_while_the_strong_d_battles_low() -> void:
	# O-zone: our strong point chased a loose puck into the corner.
	var ctx: RoleContext = _make_ctx(Vector3(0.0, 0.0, -16.0), [
		[2, TEAM_ID, Vector3(10.5, 0.0, -22.0)],         # strong point, deep
		[3, TEAM_ID, Vector3(-4.5, 0.0, -9.3)],
		[10, 1, Vector3(9.0, 0.0, -23.0)],
	], -1, Vector3(11.0, 0.0, -23.0))
	ctx.self_is_defense = false
	var strategy := StubStrategy.new()
	strategy.slots = {1: AIRoleSlots.Slot.HIGH_SLOT, 2: AIRoleSlots.Slot.POINT_STRONG,
			3: AIRoleSlots.Slot.POINT_WEAK}
	ctx.team_brain = strategy
	var d: RoleDecision = AIRoleHighSlot.decide(ctx)
	var stand: Vector3 = AIRoleDefenseman.strong_point_stand(
			ctx, AIRoleSlots.Slot.POINT_STRONG)
	assert_lt(d.target_position.distance_to(stand), 1.0,
			"F3 rotates up to the strong point; got %s" % d.target_position)


func test_high_slot_leaves_a_point_a_forward_holds() -> void:
	# Our strong D carries it low and the election has given his point to a
	# forward, who is still on his way up to it. He is the cover: a second
	# forward going up for the same point is two of them on the line.
	var ctx: RoleContext = _make_ctx(Vector3(0.0, 0.0, -16.0), [
		[2, TEAM_ID, Vector3(8.0, 0.0, -20.0)],          # the forward given the point
		[3, TEAM_ID, Vector3(-4.5, 0.0, -9.3)],          # weak D on his line
		[5, TEAM_ID, Vector3(10.5, 0.0, -18.0)],         # strong D, carrying low
	], 5)
	ctx.self_is_defense = false
	var strategy := StubStrategy.new()
	strategy.slots = {1: AIRoleSlots.Slot.HIGH_SLOT, 2: AIRoleSlots.Slot.POINT_STRONG,
			3: AIRoleSlots.Slot.POINT_WEAK, 5: AIRoleSlots.Slot.CARRIER}
	strategy.forwards_on_the_line = [2]
	ctx.team_brain = strategy
	var stand: Vector3 = AIRoleDefenseman.strong_point_stand(
			ctx, AIRoleSlots.Slot.POINT_STRONG)
	assert_gt(AIRoleHighSlot.decide(ctx).target_position.distance_to(stand), 3.0,
			"F3 keeps his own ice")
	# The same man on the point as its D, as far off it and not coming: vacated.
	strategy.forwards_on_the_line = []
	assert_lt(AIRoleHighSlot.decide(ctx).target_position.distance_to(stand), 1.0,
			"F3 takes a point its D has left")


# The O-zone rotation with our carrier low on the strong side: me (peer 1) on
# HIGH_SLOT in the slot, the strong D on his point, and the weak D at `weak_d`
# skating at `weak_vel`.
func _weak_rotation_ctx(weak_d: Vector3, weak_vel: Vector3 = Vector3.ZERO) -> RoleContext:
	var ctx: RoleContext = _make_ctx(Vector3(1.0, 0.0, -18.0), [
		[2, TEAM_ID, Vector3(6.0, 0.0, -9.5)],           # strong D, on the line
		[3, TEAM_ID, weak_d, weak_vel],                   # weak D
		[5, TEAM_ID, Vector3(10.0, 0.0, -23.0)],         # our carrier, low
	], 5)
	ctx.self_is_defense = false
	var strategy := StubStrategy.new()
	strategy.slots = {1: AIRoleSlots.Slot.HIGH_SLOT, 2: AIRoleSlots.Slot.POINT_STRONG,
			3: AIRoleSlots.Slot.POINT_WEAK, 5: AIRoleSlots.Slot.CARRIER}
	ctx.team_brain = strategy
	return ctx


func test_high_slot_fills_the_weak_point_while_its_d_is_down_the_flank() -> void:
	# The weak D sneaked down to his dot and is still there: F3 takes his point.
	var ctx: RoleContext = _weak_rotation_ctx(Vector3(-6.5, 0.0, -21.0))
	var d: RoleDecision = AIRoleHighSlot.decide(ctx)
	assert_lt(d.target_position.distance_to(AIRoleDefenseman.weak_point_stand(ctx)), 1.0,
			"F3 rotates up to the weak point; got %s" % d.target_position)
	# And the strong D keeps his own side of the line: F3 covers the weak point,
	# and a strong D sliding to the middle for it leaves his wall to their
	# breaker (test_counter_layer.gd).
	ctx.self_pos = Vector3(6.0, 0.0, -9.5)
	ctx.self_is_defense = true
	ctx.peer_id = 2
	var s: RoleDecision = AIRoleDefenseman.decide(ctx, AIRoleSlots.Slot.POINT_STRONG)
	assert_gt(s.target_position.x * ctx.strong_x, 2.0,
			"the strong D stays on his side of the line; got %s" % s.target_position)
	assert_gt(-s.target_position.z, GameRules.BLUE_LINE_Z + 1.0,
			"...on the line, never sinking with his partner down; got %s" % s.target_position)


func test_high_slot_leaves_a_point_its_d_is_skating_back_to() -> void:
	# The same weak D just as deep, but already skating back up to his line at
	# pace (a strong-side flip relabels a sunk strong D this way): he gets there
	# before F3 could, so F3 keeps his own ice.
	var ctx: RoleContext = _weak_rotation_ctx(Vector3(-6.0, 0.0, -14.5),
			Vector3(0.0, 0.0, 6.0))
	var d: RoleDecision = AIRoleHighSlot.decide(ctx)
	assert_gt(d.target_position.distance_to(AIRoleDefenseman.weak_point_stand(ctx)), 3.0,
			"F3 stays off the point; got %s" % d.target_position)


func test_high_slot_floats_below_a_puck_at_the_point() -> void:
	# Our D has it on the line: above-the-puck has no ice in the band, and F3 keeps
	# the band — the seam below the point — instead of standing on the line with
	# the D (#942).
	var ctx: RoleContext = _make_ctx(Vector3(0.0, 0.0, -16.0), [
		[2, TEAM_ID, Vector3(6.0, 0.0, -9.0)],           # D carrying on the point
		[3, TEAM_ID, Vector3(-3.0, 0.0, -9.0)],
		[5, TEAM_ID, Vector3(-1.0, 0.0, -24.5)],
	], 2)
	ctx.self_is_defense = false
	var strategy := StubStrategy.new()
	strategy.slots = {1: AIRoleSlots.Slot.HIGH_SLOT, 2: AIRoleSlots.Slot.CARRIER,
			3: AIRoleSlots.Slot.POINT_WEAK, 5: AIRoleSlots.Slot.NET_FRONT}
	ctx.team_brain = strategy
	var d: RoleDecision = AIRoleHighSlot.decide(ctx)
	var depth: float = d.target_position.z + GameRules.GOAL_LINE_Z
	assert_lte(depth, AIRoleHighSlot.GRID_DEPTHS_M[AIRoleHighSlot.GRID_DEPTHS_M.size() - 1],
			"F3 floats the high slot; got %s" % d.target_position)


func test_high_slot_stays_home_while_the_strong_point_only_sinks() -> void:
	# The staggered pair's normal wall slide is not a vacated point.
	var ctx: RoleContext = _make_ctx(Vector3(0.0, 0.0, -16.0), [
		[2, TEAM_ID, Vector3(7.5, 0.0, -15.5)],          # sunk two rows: legal
		[3, TEAM_ID, Vector3(-4.5, 0.0, -9.3)],
		[5, TEAM_ID, Vector3(10.0, 0.0, -23.0)],         # our carrier, low
	], 5)
	ctx.self_is_defense = false
	var strategy := StubStrategy.new()
	strategy.slots = {1: AIRoleSlots.Slot.HIGH_SLOT, 2: AIRoleSlots.Slot.POINT_STRONG,
			3: AIRoleSlots.Slot.POINT_WEAK, 5: AIRoleSlots.Slot.CARRIER}
	ctx.team_brain = strategy
	var d: RoleDecision = AIRoleHighSlot.decide(ctx)
	assert_gt(-d.target_position.z, GameRules.GOAL_LINE_Z - 11.5,
			"F3 keeps the high slot; got %s" % d.target_position)


func test_point_reads_a_rim_still_coming_around_the_end_boards() -> void:
	# Fired around the end boards from behind their net: it is not on the side
	# wall yet, but its path comes up the +x wall to the line. The straight
	# heading points across the rink; only the path says it is mine.
	var ctx: RoleContext = _make_ctx(Vector3(9.5, 0.0, -9.3),
			[[2, TEAM_ID, Vector3(0.0, 0.0, -20.0)]], -1,
			Vector3(2.0, 0.0, -28.6))
	# Hard enough to reach the line inside the 3 s race walk with the corner's
	# losses paid; an 18 m/s rim dies ~1 m short of it.
	ctx.snapshot.puck_state.velocity = Vector3(20.0, 0.0, 0.0)
	var d: RoleDecision = AIRoleDefenseman.decide(ctx, AIRoleSlots.Slot.POINT_STRONG)
	assert_gt(d.target_position.x, 10.0,
			"the rim around the boards is read before it reaches the wall; got %s"
			% d.target_position)
	assert_true(d.arrive_at_speed, "...and met in stride")


func test_point_walk_snapshot() -> void:
	var snap := Snapshot.new(SNAPSHOT_PATH)
	var target: Vector3 = AIRoleDefenseman.decide(
			_covered_wall_lane_ctx(), AIRoleSlots.Slot.POINT_STRONG).target_position
	snap.record("strong point, stand's lane covered, target x", target.x)
	snap.record("strong point, stand's lane covered, target z", target.z)
	snap.verify(self)


# ── The point's pinch: a puck we are losing up his wall ──────────────────────
# O-zone: the puck caroms loose up the +x wall and their winger is coming down
# to collect it below my point. Me (peer 1) on POINT_STRONG, my partner on
# POINT_WEAK, a forward on HIGH_SLOT.
const LOOSE_FROM := Vector3(12.0, 0.0, -20.0)
const LOOSE_VEL := Vector3(0.0, 0.0, 7.0)


func _point_pinch_ctx(self_pos: Vector3 = Vector3(9.5, 0.0, -9.6),
		filler: bool = true, our_low_man: Vector3 = Vector3(0.0, 0.0, -22.0)) -> RoleContext:
	var skaters: Array = [
		[PARTNER, TEAM_ID, Vector3(-4.5, 0.0, -9.6)],
		[5, TEAM_ID, our_low_man],
		[WALL_CARRIER, 1, Vector3(10.5, 0.0, -14.0)],
		[11, 1, Vector3(-3.0, 0.0, -22.0)],
	]
	if filler:
		skaters.append([FILLER, TEAM_ID, Vector3(0.0, 0.0, -13.0)])
	var ctx: RoleContext = _make_ctx(self_pos, skaters, -1, LOOSE_FROM)
	ctx.snapshot.puck_state.velocity = LOOSE_VEL
	var strategy := StubStrategy.new()
	strategy.slots = {1: AIRoleSlots.Slot.POINT_STRONG,
			PARTNER: AIRoleSlots.Slot.POINT_WEAK, FILLER: AIRoleSlots.Slot.HIGH_SLOT}
	ctx.team_brain = strategy
	return ctx


func test_strong_point_pinches_a_puck_we_are_losing_up_his_wall() -> void:
	var d: RoleDecision = AIRoleDefenseman.decide(_point_pinch_ctx(),
			AIRoleSlots.Slot.POINT_STRONG)
	assert_true(d.pressures_puck, "he steps down onto their man as he collects it")
	assert_lt(d.target_position.z, -(GameRules.BLUE_LINE_Z + AIRoleDefenseman.POINT_INSET_M
			+ 1.0), "...down the wall, off his point; got %s" % d.target_position)


func test_no_point_pinch_without_a_forward_to_take_his_point() -> void:
	var d: RoleDecision = AIRoleDefenseman.decide(_point_pinch_ctx(Vector3(9.5, 0.0, -9.6),
			false), AIRoleSlots.Slot.POINT_STRONG)
	assert_false(d.pressures_puck, "nobody can fill the point: keep it")


func test_no_point_pinch_on_a_puck_we_collect_first() -> void:
	# Our winger is on the wall between the puck and their man: it is his puck.
	var d: RoleDecision = AIRoleDefenseman.decide(_point_pinch_ctx(Vector3(9.5, 0.0, -9.6),
			true, Vector3(11.5, 0.0, -15.2)), AIRoleSlots.Slot.POINT_STRONG)
	assert_false(d.pressures_puck, "ours to collect")


func test_no_point_pinch_he_cannot_get_on_before_the_play() -> void:
	# From across the line he arrives after their man has moved it.
	var d: RoleDecision = AIRoleDefenseman.decide(_point_pinch_ctx(Vector3(1.0, 0.0, -9.6)),
			AIRoleSlots.Slot.POINT_STRONG)
	assert_false(d.pressures_puck, "too far to pressure the pickup")


# ── The set shape's D on their line ──────────────────────────────────────────

class ManDown extends TeamStrategyView:
	func man_down() -> bool:
		return true


# Our D at `self_pos`, their carrier behind his net moving at `carrier_vel`, and
# `others` of theirs.
func _set_shape_ctx(self_pos: Vector3, others: Array = [],
		carrier_pos: Vector3 = Vector3(3.0, 0.0, -28.0),
		carrier_vel: Vector3 = Vector3.ZERO) -> RoleContext:
	var ctx: RoleContext = _make_ctx(self_pos,
			[[10, 1, carrier_pos, carrier_vel]] + others, 10)
	ctx.team_brain = TeamStrategyView.new()
	return ctx


const ON_THE_LINE := Vector3(6.0, 0.0, -(GameRules.BLUE_LINE_Z + 1.0))


func test_the_set_shapes_d_keep_the_line_while_nothing_takes_it_off_them() -> void:
	for slot: int in [AIRoleSlots.Slot.BACK_STRONG, AIRoleSlots.Slot.BACK_MID]:
		var d: RoleDecision = AIRoleRushD.decide(_set_shape_ctx(ON_THE_LINE), slot)
		assert_almost_eq(d.target_position.z, ON_THE_LINE.z, 0.01)
		assert_eq(signf(d.target_position.x),
				1.0 if slot == AIRoleSlots.Slot.BACK_STRONG else -1.0, "his own side of it")


func test_a_carrier_inside_their_gap_or_a_man_behind_takes_it_off_them() -> void:
	var slot: int = AIRoleSlots.Slot.BACK_STRONG
	assert_null(AIRoleDefenseman.hold_line_in_set_shape(_set_shape_ctx(ON_THE_LINE, [],
			Vector3(5.0, 0.0, -13.0), Vector3(0.0, 0.0, 8.0)), slot))
	assert_null(AIRoleDefenseman.hold_line_in_set_shape(_set_shape_ctx(ON_THE_LINE,
			[[11, 1, Vector3(-9.0, 0.0, 2.0)]]), slot))
	assert_null(AIRoleDefenseman.hold_line_in_set_shape(_set_shape_ctx(ON_THE_LINE,
			[[11, 1, Vector3(-9.0, 0.0, 2.0)],
			[2, TEAM_ID, Vector3(0.0, 0.0, 20.0)]]), slot),
			"a stretch man too, whoever of ours is home")


func test_the_line_is_kept_not_retaken_and_never_a_man_down() -> void:
	var slot: int = AIRoleSlots.Slot.BACK_STRONG
	assert_null(AIRoleDefenseman.hold_line_in_set_shape(
			_set_shape_ctx(Vector3(6.0, 0.0, 0.0)), slot), "already backed off it")
	assert_null(AIRoleDefenseman.hold_line_in_set_shape(_set_shape_ctx(ON_THE_LINE, [],
			Vector3(3.0, 0.0, -5.0)), slot), "the puck is out")
	var down: RoleContext = _set_shape_ctx(ON_THE_LINE)
	down.team_brain = ManDown.new()
	assert_null(AIRoleDefenseman.hold_line_in_set_shape(down, slot))
	var forward: RoleContext = _set_shape_ctx(ON_THE_LINE)
	forward.self_is_defense = false
	assert_null(AIRoleDefenseman.hold_line_in_set_shape(forward, slot))


# ── A live draw ──────────────────────────────────────────────────────────────

class LiveDraw extends TeamStrategyView:
	var dot: Vector2 = Vector2.INF

	func live_draw_dot() -> Vector2:
		return dot


func _faceoff_ctx(dot: Vector2, seat: int) -> RoleContext:
	var spot: Vector3 = PlayerRules.faceoff_position(
			TEAM_ID, seat, dot, -1.0, PlayerRules.MAX_PER_TEAM)
	var ctx: RoleContext = _make_ctx(Vector3(spot.x, 0.0, spot.z), [], -1,
			Vector3(dot.x, 0.0, dot.y))
	var view := LiveDraw.new()
	view.dot = dot
	ctx.team_brain = view
	return ctx


func test_the_back_pair_is_never_up_ice_of_its_faceoff_depth_or_our_line() -> void:
	for dot: Vector2 in GameRules.NEUTRAL_ZONE_FACEOFF_DOTS + [GameRules.CENTER_ICE_DOT]:
		# Team 0 faces -Z: its left defenseman is on -X, DBACK_L.
		for pairing: Array in [[3, AIRoleSlots.Slot.DBACK_L], [4, AIRoleSlots.Slot.DBACK_R]]:
			var ctx: RoleContext = _faceoff_ctx(dot, pairing[0])
			var d: RoleDecision = AIRoleDefenseman.decide(ctx, pairing[1])
			var who: String = "seat %d at %s" % [pairing[0], dot]
			assert_almost_eq(d.target_position.x, ctx.self_pos.x, 0.01, who)
			assert_almost_eq(d.target_position.z,
					maxf(ctx.self_pos.z, GameRules.BLUE_LINE_Z), 0.01, who)


func test_the_points_keep_their_faceoff_spots_until_the_draw_is_won() -> void:
	for dot_x: float in [-1.0, 1.0]:
		var dot := Vector2(dot_x * GameRules.END_ZONE_FACEOFF_DOT_X,
				-GameRules.ICING_FACEOFF_DOT_Z)
		var strong_seat: int = 4 if dot_x > 0.0 else 3
		for pairing: Array in [
				[strong_seat, AIRoleSlots.Slot.POINT_STRONG],
				[7 - strong_seat, AIRoleSlots.Slot.POINT_WEAK],
				[strong_seat, AIRoleSlots.Slot.DP_STRONG],
				[7 - strong_seat, AIRoleSlots.Slot.DP_WEAK]]:
			var ctx: RoleContext = _faceoff_ctx(dot, pairing[0])
			var d: RoleDecision = AIRoleDefenseman.decide(ctx, pairing[1])
			assert_almost_eq(AIRoleReads.xz_distance(d.target_position, ctx.self_pos),
					0.0, 0.01, "seat %d at %s" % [pairing[0], dot])


func test_a_settled_draw_frees_the_pair() -> void:
	var dot: Vector2 = GameRules.NEUTRAL_ZONE_FACEOFF_DOTS[0]
	var ctx: RoleContext = _faceoff_ctx(dot, 3)
	(ctx.team_brain as LiveDraw).dot = Vector2.INF
	var d: RoleDecision = AIRoleDefenseman.decide(ctx, AIRoleSlots.Slot.DBACK_L)
	assert_almost_eq(d.target_position.z, GameRules.BLUE_LINE_Z, 0.01)
