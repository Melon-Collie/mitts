class_name AIRoleDefenseman

# The off-puck defenseman (5v5 only). Design: docs/5v5-ai-plan.md §4 and its
# appendix.
#
#   OZONE points (POINT_STRONG / POINT_WEAK) — hold the offensive blue line and
#     walk it for a shooting lane; the strong point sinks down his wall as the
#     cycle goes low, and PINCHES on a puck we are losing up it.
#   FORECHECK line pair (DP_STRONG / DP_WEAK) — hold the line per lane, keep
#     wall clears in, go home once their breakout is under way. The strong D
#     alone may PINCH.
#   TRANS_OFFENSE safety valve (DVALVE) — trail the rush centrally.
#   NEUTRAL back pair (DBACK_L / DBACK_R) — goal-side at our blue line inside
#     the dots, shading with the puck.
#
# Every stand goes through the shared station read
# (AILastManDiscipline.offensive_station_target / neutral_station_target).
#
# THE ROTATION. While either D is deeper than any stand his slot takes (a pinch,
# a battle, the weak D down his flank), a forward takes the vacated point:
# HIGH_SLOT in the O-zone, F3_WALL on the forecheck (the strong point only), via
# rotate_up_to_point from his own role. The strong D gone, the weak D also
# slides to the middle of the line; the weak D gone, the strong D keeps his
# wall. Only one D is ever off the line: each leaves it only with his partner on
# it and a forward able to take his point. A D who CARRIES off his point holds
# no point slot to read, so that cover is the election's
# (AIRoleSlots5._settle_the_carriers_point), and a point a forward holds is
# never filled a second time from here.

# How far inside the offensive zone the points stand: a full puck-handling
# radius, so a backswing never drags the puck back across the line, and past
# the reception buffer an in-zone carrier keeps a feed's catch inside the line
# by (AICarrierField.OZ_RECEIVE_LINE_BUFFER_M), so a feed to a point jockeying on
# his stand is one the carrier makes. test_role_defenseman holds the order. Any
# deeper costs the back layer its head start on a man breaking out of their
# zone (test_counter_layer.gd).
const POINT_INSET_M: float = 2.0
# The strong point's sink rows down his wall while the puck is within
# POINT_SINK_PUCK_DEPTH_M of their goal line.
const POINT_SINK_M: float = 3.5
const POINT_SINK_ROWS: int = 2
const POINT_SINK_PUCK_DEPTH_M: float = 6.0
# Lateral walk-the-line samples (strong-signed u = s·x), wall → middle.
const POINT_STRONG_LANES_U: Array[float] = [9.5, 7.5, 5.5, 3.5, 1.5]
const POINT_WEAK_LANES_U: Array[float] = [6.0, 4.5, 3.0, 1.5, 0.0]
# Forecheck line pair lanes (world-x magnitude, inside the dots).
const DP_STRONG_LANE_X_M: float = 6.7
const DP_WEAK_LANE_X_M: float = 5.0
# Forecheck line-hold stand, this far INSIDE the offensive blue line: inside so
# it can keep pucks in, under a stick so stepping back out is one stride.
const DP_LINE_INSET_M: float = 1.0
# DVALVE: how far behind the play it trails, and its pad off our goal line.
const DVALVE_TRAIL_M: float = 10.0
const DVALVE_GOAL_LINE_PAD_M: float = 2.0
# DBACK posts: inside the dots at our blue line, with a small puck shade.
const DBACK_X_M: float = 5.0
const DBACK_PUCK_SHADE: float = 0.2
const DBACK_SHADE_MAX_M: float = 1.5

# ── Rim keep-ins (docs/breakout-plan.md, Phase C) ────────────────────────────
# The walk-the-line stands hold the line OFF the wall, so a rim up it would sail
# out untouched.
# A FIRED clear; slower loose pucks are the chase election's business.
const RIM_MIN_SPEED_M_S: float = 8.0
const RIM_KEEPIN_WALL_INSET_M: float = 1.0

# ── The pinch and its rotation (docs/5v5-ai-plan.md: "D pinches, F3 fills") ──
# One stick of slack past the deepest stand a strong-D slot ever takes: beyond
# it he has left the point, short of it he is merely sinking with the cycle.
const POINT_VACATED_SLACK_M: float = \
		GameRules.DEFAULT_STICK_LENGTH_M + GameRules.DEFAULT_BLADE_LENGTH_M
# A filler whose last target sat this close to the vacated stand is already
# covering it — generous, because the leash and numbers bound move the target.
const ROTATION_HELD_M: float = 3.0
# Either D's lanes while his partner is off the line (signed toward his own
# side, so the negative entry is across centre): the middle of the line.
const POINT_COVER_LANES_U: Array[float] = [1.5, 0.0, -1.5]
# The weak D's activation down his flank (docs/bot-net-front-offense-plan.md
# step 1): weak-signed lateral and depth off the attacked goal line of each
# spot he may sneak to, from the weak dot up to the inside of his circle top.
const FLANK_WEAK_U_M: Array[float] = [GameRules.END_ZONE_FACEOFF_DOT_X, 5.0, 3.5]
const FLANK_DEPTH_M: Array[float] = [6.1, 8.5, 10.5]
# How far down his wall the strong D may pinch, off their blue line: to
# F3_WALL's post (AIRoleForecheck.F3_WALL_DEPTH_OFF_GOAL_M), which owns the
# wall below. test_role_defenseman holds the two together.
const PINCH_MAX_DEPTH_M: float = 7.36
# The worker's scratch for the pinch's loose-puck read.
static var _loose := AIForecheckRead.LoosePlay.new()


static func decide(ctx: RoleContext, slot: int) -> RoleDecision:
	var held: RoleDecision = _hold_faceoff_spot(ctx, slot)
	if held != null:
		return held
	match slot:
		AIRoleSlots.Slot.POINT_STRONG:
			return _decide_point(ctx, true)
		AIRoleSlots.Slot.POINT_WEAK:
			return _decide_point(ctx, false)
		AIRoleSlots.Slot.DP_STRONG:
			return _decide_line_hold(ctx, ctx.strong_x * DP_STRONG_LANE_X_M, true)
		AIRoleSlots.Slot.DP_WEAK:
			return _decide_line_hold(ctx, -ctx.strong_x * DP_WEAK_LANE_X_M, false)
		AIRoleSlots.Slot.DVALVE:
			return _decide_valve(ctx)
		AIRoleSlots.Slot.DBACK_L:
			return _decide_back(ctx, -1.0)
		AIRoleSlots.Slot.DBACK_R:
			return _decide_back(ctx, 1.0)
		_:
			# Unreachable from the dispatcher; hold rather than target the origin.
			var d := RoleDecision.new()
			d.target_position = ctx.self_pos
			return d


# The spot this slot's defenseman lined up on, held while the draw is still
# being fought over: off a dot between the lines his depth behind it, or our
# line when that is deeper; in their end his point on the line, unwalked and
# unpinched. Both teams are level round the dot, so the ground the alignment
# gives him is all the gap there is. Null once somebody has it, and for a slot
# whose stand is not at that dot.
static func _hold_faceoff_spot(ctx: RoleContext, slot: int) -> RoleDecision:
	if ctx.team_brain == null:
		return null
	var dot: Vector2 = ctx.team_brain.live_draw_dot()
	if not dot.is_finite():
		return null
	var own_dir: float = ctx.own_goal_dir
	var between_lines: bool = absf(dot.y) <= GameRules.BLUE_LINE_Z
	var side: float
	match slot:
		AIRoleSlots.Slot.DBACK_L, AIRoleSlots.Slot.DBACK_R:
			if not between_lines:
				return null
			side = -1.0 if slot == AIRoleSlots.Slot.DBACK_L else 1.0
		AIRoleSlots.Slot.POINT_STRONG, AIRoleSlots.Slot.DP_STRONG:
			side = signf(dot.x)
		AIRoleSlots.Slot.POINT_WEAK, AIRoleSlots.Slot.DP_WEAK:
			side = -signf(dot.x)
		_:
			return null
	if not between_lines and signf(dot.y) == own_dir:
		return null
	var seat: int = PlayerRules.FIRST_DEFENSE_SLOT
	if PlayerRules.home_side_x(seat, own_dir) != side:
		seat += 1
	var spot: Vector3 = PlayerRules.faceoff_position(
			ctx.team_id, seat, dot, -1.0, PlayerRules.MAX_PER_TEAM)
	var stand := Vector3(spot.x, 0.0, spot.z)
	if between_lines:
		stand.z = own_dir * maxf(own_dir * spot.z, GameRules.BLUE_LINE_Z)
	var d := RoleDecision.new()
	d.target_position = AILastManDiscipline.neutral_station_target(
			ctx, stand, ctx.prev_held_forward_stand) if between_lines \
			else AILastManDiscipline.offensive_station_target(
					ctx, stand, ctx.prev_held_forward_stand)
	d.held_forward_stand = d.target_position.distance_to(stand) < 0.5
	return d


# ── OZONE point play: hold the line, walk it for a lane ─────────────────────
static func _decide_point(ctx: RoleContext, is_strong: bool) -> RoleDecision:
	var d := RoleDecision.new()
	var own_dir: float = ctx.own_goal_dir
	var opp_net: Vector3 = ctx.attacking_goal_pos
	var line_z: float = -own_dir * (GameRules.BLUE_LINE_Z + POINT_INSET_M)
	var side: float = ctx.strong_x if is_strong else -ctx.strong_x

	# A rim coming up MY wall that I can win: kill it at the boards, at pace.
	var keepin: Vector3 = wall_rim_keepin(ctx, side)
	if keepin.is_finite():
		d.target_position = keepin
		d.arrive_at_speed = true
		return d
	# Puck depth off the ATTACKED goal line.
	var puck_depth: float = INF
	if ctx.snapshot != null and ctx.snapshot.puck_state != null:
		puck_depth = AIZoneCoverage.depth_of(
				opp_net.z, ctx.snapshot.puck_state.position)
	# The rotation's partner half: the strong D off the line (his pinch down his
	# wall) → the weak D holds its middle, on the line. Never the other way: the
	# weak D leaves only with HIGH_SLOT taking his point (_flank_activation), and
	# a strong D sliding to the middle for him leaves his own wall to their
	# breaker.
	var partner_off: bool = not is_strong \
			and _partner_vacated(ctx, AIRoleSlots.Slot.POINT_STRONG)
	var allow_sink: bool = is_strong and not partner_off \
			and puck_depth < POINT_SINK_PUCK_DEPTH_M
	if is_strong:
		var pinch: RoleDecision = _wall_pinch(ctx, side,
				strong_point_stand(ctx, AIRoleSlots.Slot.POINT_STRONG),
				_stand_depth_m(ctx, AIRoleSlots.Slot.POINT_STRONG),
				AIRoleSlots.Slot.POINT_WEAK, POINT_INSET_M, AIRoleSlots.Slot.HIGH_SLOT)
		if pinch != null:
			return pinch

	var opp_positions: Array[Vector3] = ctx.scratch_opp_positions
	var opp_states: Array[SkaterNetworkState] = ctx.scratch_opp_states
	AIRoleReads.collect_opponents(ctx, opp_positions, opp_states)
	var teammates: Array[Vector3] = ctx.scratch_teammates
	AIRoleReads.collect_teammates_excluding_self(ctx, teammates)

	var lanes: Array[float] = POINT_STRONG_LANES_U if is_strong else POINT_WEAK_LANES_U
	if partner_off:
		lanes = POINT_COVER_LANES_U
	var shot_speed: float = ctx.self_wrister_shot_speed
	var base_stand := Vector3(side * lanes[0], 0.0, line_z)
	var best_pos: Vector3 = base_stand
	var best_score: float = -INF
	for u: float in lanes:
		for row: int in (POINT_SINK_ROWS + 1 if allow_sink else 1):
			var z: float = line_z - own_dir * (POINT_SINK_M * float(row))
			var c := Vector3(side * u, 0.0, z)
			if not AIStationSearch.is_legal_position(c):
				continue
			if AIStationSearch.too_close_to_teammate(c, teammates):
				continue
			# Walking the line: could I get my point shot through from here?
			var lane: float = AIPuckLane.lane_clear(
					c, opp_net, opp_positions, shot_speed,
					AIActionScoring.EMPTY_VEC3, ctx.scratch_opp_caps)
			var score: float = lane + AIStationSearch.incumbent_bonus(ctx, c)
			if score > best_score:
				best_score = score
				best_pos = c
	if best_score == -INF:
		best_pos = base_stand
	if not is_strong and not partner_off:
		var flank: Vector3 = _flank_activation(ctx, best_pos, opp_positions, teammates)
		if flank.is_finite():
			best_pos = flank
	d.target_position = AILastManDiscipline.offensive_station_target(
			ctx, best_pos, ctx.prev_held_forward_stand)
	d.held_forward_stand = d.target_position.distance_to(best_pos) < 0.5
	return d


# The weak D's activation: the flank spot down his side where the one-timer off
# our carrier's feed adds more than at his spot on the line (both
# score_pass_value less AIStationSearch.shared_cover, the switch hysteresis on
# whichever he holds), or
# Vector3.INF to stay on the line. He leaves it as the pinch does: the numbers
# read lets him, nobody of theirs is behind his stand, his partner is on the
# line, and HIGH_SLOT on his point inside the late-man window: the cover is
# there before he goes, not merely able to come, since his going takes his
# partner's pinch away and leaves the strong D the middle. Once down, he stays
# while that still holds; a cover that leaves sends him back.
static func _flank_activation(ctx: RoleContext, line_spot: Vector3,
		opp_positions: Array[Vector3], teammates: Array[Vector3]) -> Vector3:
	var carrier_pos: Vector3 = AIRoleReads.resolve_teammate_carrier_pos(ctx)
	if not carrier_pos.is_finite():
		return Vector3.INF
	var goalie_pos: Vector3 = AIRoleReads.resolve_opp_goalie_pos(ctx)
	AIStationSearch.fill_feed_values(ctx, carrier_pos, goalie_pos, opp_positions, teammates)
	var opp_net: Vector3 = ctx.attacking_goal_pos
	var weak: float = -ctx.strong_x
	var best: Vector3 = Vector3.INF
	var best_score: float = _feed_value(ctx, line_spot, carrier_pos, goalie_pos,
			opp_positions) - AIStationSearch.shared_cover(line_spot, teammates) \
			+ AIStationSearch.incumbent_bonus(ctx, line_spot)
	for i: int in FLANK_DEPTH_M.size():
		var c := Vector3(weak * FLANK_WEAK_U_M[i], 0.0,
				opp_net.z + ctx.own_goal_dir * FLANK_DEPTH_M[i])
		if not AIStationSearch.is_legal_position(c) \
				or AIStationSearch.too_close_to_teammate(c, teammates):
			continue
		var s: float = _feed_value(ctx, c, carrier_pos, goalie_pos, opp_positions) \
				- AIStationSearch.shared_cover(c, teammates) \
				+ AIStationSearch.incumbent_bonus(ctx, c)
		if s > best_score:
			best_score = s
			best = c
	if not best.is_finite():
		return Vector3.INF
	var down: bool = ctx.prev_role_target.is_finite() \
			and _depth_inside_attacked_zone(ctx, ctx.prev_role_target) \
					> POINT_INSET_M + POINT_VACATED_SLACK_M
	if down:
		if point_vacated(ctx, AIRoleSlots.Slot.POINT_STRONG, false):
			return Vector3.INF
		return best if _pinch_is_covered(ctx, weak_point_stand(ctx), 0.0,
				AIRoleSlots.Slot.POINT_STRONG,
				_stand_depth_m(ctx, AIRoleSlots.Slot.POINT_STRONG), AIRoleSlots.Slot.HIGH_SLOT) \
				else Vector3.INF
	if not AILastManDiscipline.may_hold_forward_stand(
			ctx, ctx.prev_held_forward_stand, line_spot):
		return Vector3.INF
	if not _pinch_is_covered(ctx, weak_point_stand(ctx), 0.0,
			AIRoleSlots.Slot.POINT_STRONG,
			_stand_depth_m(ctx, AIRoleSlots.Slot.POINT_STRONG), AIRoleSlots.Slot.HIGH_SLOT):
		return Vector3.INF
	return best


static func _feed_value(ctx: RoleContext, c: Vector3, carrier_pos: Vector3,
		goalie_pos: Vector3, opp_positions: Array[Vector3]) -> float:
	return AIActionScoring.score_pass_value(carrier_pos, c, ctx.attacking_goal_pos,
			goalie_pos, opp_positions, AIPuckLane.expected_pass_speed(carrier_pos, c),
			ctx.scratch_opp_caps, true)


# The keep-in stand for a fired loose puck whose PREDICTED path (the chase
# election's walk, caroms included) crosses the keep-in line in `side`'s wall
# lane outside the dots — the crossing, just inside the zone — or Vector3.INF
# when there is none or I lose the race to it. Whose rim it was does not enter.
static func wall_rim_keepin(ctx: RoleContext, side: float) -> Vector3:
	if ctx.snapshot == null or ctx.snapshot.puck_state == null:
		return Vector3.INF
	var puck: PuckNetworkState = ctx.snapshot.puck_state
	if puck.carrier_peer_id != -1:
		return Vector3.INF
	if Vector2(puck.velocity.x, puck.velocity.z).length() < RIM_MIN_SPEED_M_S:
		return Vector3.INF
	var own_dir: float = ctx.own_goal_dir
	var stand := Vector3(
			side * (GameRules.INNER_HALF_WIDTH - RIM_KEEPIN_WALL_INSET_M),
			0.0, -own_dir * (GameRules.BLUE_LINE_Z + 0.5))
	# Already past the line: the TRANS flip owns it.
	if (puck.position.z - stand.z) * own_dir >= 0.0:
		return Vector3.INF
	var traj: Array[Vector3] = AILoosePuckChase.race_trajectory(
			puck.position, puck.velocity)
	var step_dt: float = AILoosePuckChase.RACE_LOOKAHEAD_S \
			/ float(AILoosePuckChase.RACE_STEPS)
	var prev: Vector3 = puck.position
	for i: int in traj.size():
		var p: Vector3 = traj[i]
		var past: float = (p.z - stand.z) * own_dir
		if past >= 0.0:
			var before: float = (stand.z - prev.z) * own_dir
			var f: float = before / maxf(before + past, 0.001)
			var cross_x: float = lerpf(prev.x, p.x, f)
			if signf(cross_x) != signf(side) \
					or absf(cross_x) < GameRules.END_ZONE_FACEOFF_DOT_X:
				return Vector3.INF
			stand.x = side * minf(absf(cross_x),
					GameRules.INNER_HALF_WIDTH - RIM_KEEPIN_WALL_INSET_M)
			var t_me: float = AIArrival.time_to_arrive(
					ctx.self_pos, stand, ctx.self_velocity,
					ctx.self_max_speed, ctx.self_max_accel, ctx.self_lateral_grip)
			return stand if t_me <= (float(i) + f) * step_dt else Vector3.INF
		prev = p
	return Vector3.INF


# ── FORECHECK: hold the line on the lane, or go home ────────────────────────
# Two things pre-empt the hold: a rim keep-in (either D — the stand is still the
# line) and the strong D's pinch. Never let both D pinch: every failed forecheck
# becomes an odd-man rush. See Scripts/domain/ai/CLAUDE.md → "A pinch is priced
# on both halves".
static func _decide_line_hold(ctx: RoleContext, lane_x: float,
		is_strong: bool) -> RoleDecision:
	var d := RoleDecision.new()
	var own_dir: float = ctx.own_goal_dir
	var line_z: float = -own_dir * (GameRules.BLUE_LINE_Z + DP_LINE_INSET_M)

	var keepin: Vector3 = wall_rim_keepin(ctx, signf(lane_x))
	if keepin.is_finite():
		d.target_position = keepin
		d.arrive_at_speed = true
		return d

	var line_stand := Vector3(lane_x, 0.0, line_z)
	if is_strong:
		var pinch: RoleDecision = _wall_pinch(ctx, signf(lane_x), line_stand,
				DP_LINE_INSET_M, AIRoleSlots.Slot.DP_WEAK, DP_LINE_INSET_M,
				AIRoleForecheck.pinch_filler_slot(ctx))
		if pinch != null:
			return pinch
	elif _partner_vacated(ctx, AIRoleSlots.Slot.DP_STRONG):
		# The rotation's weak-D half.
		line_stand.x = 0.0
	d.target_position = AILastManDiscipline.offensive_station_target(
			ctx, line_stand, ctx.prev_held_forward_stand)
	d.held_forward_stand = d.target_position.distance_to(line_stand) < 0.5
	return d


# The set shape's D (`slot` BACK_STRONG / BACK_MID) keeps the line he is on while
# their puck is still in their zone: until its carrier is inside the gap he has to
# keep on it (AILastManDiscipline.may_hold_forward_stand) or a man of theirs is
# behind him. Null when it is not his to hold; never a trip back up to it.
static func hold_line_in_set_shape(ctx: RoleContext, slot: int) -> RoleDecision:
	if ctx.team_size < 5 or not ctx.self_is_defense or ctx.team_brain == null \
			or ctx.team_brain.man_down() \
			or ctx.snapshot == null or ctx.snapshot.puck_state == null \
			or _depth_inside_attacked_zone(ctx, ctx.snapshot.puck_state.position) <= 0.0 \
			or _depth_inside_attacked_zone(ctx, ctx.self_pos) \
					< DP_LINE_INSET_M - POINT_VACATED_SLACK_M:
		return null
	var lane_x: float = ctx.strong_x * (DP_STRONG_LANE_X_M \
			if slot == AIRoleSlots.Slot.BACK_STRONG else -DP_WEAK_LANE_X_M)
	var stand := Vector3(lane_x, 0.0,
			-ctx.own_goal_dir * (GameRules.BLUE_LINE_Z + DP_LINE_INSET_M))
	var was_holding: bool = ctx.prev_held_forward_stand
	if not AILastManDiscipline.may_hold_forward_stand(ctx, was_holding, stand) \
			or AILastManDiscipline.attackers_behind(ctx, stand, was_holding) > 0:
		return null
	return _decide_line_hold(ctx, lane_x, false)


# The situational pinch: step down my wall onto their man as he plays a puck
# between the line and the half-wall — a carrier bottled there, or a loose puck
# we are losing up it that he will collect — to keep it in; or null to hold the
# line. Gated on WINNING it and COVERING it (_pinch_is_covered: `partner_slot`
# on the line, `filler_slot` able to take my point). Winning a carrier is
# reaching him before he skates it out; winning a loose puck is my blade on its
# collector before his first play is away (AIForecheckRead.read_loose), and one
# we collect first is not a pinch but the chase election's. A pinch already
# under way skips the race and cover checks so it finishes rather than
# flickers, but still bails once the breakout forms; it is under way once my
# last target sat deeper than the deepest stand my slot takes now
# (`stand_depth_m`) by a stick.
static func _wall_pinch(ctx: RoleContext, side: float, line_stand: Vector3,
		stand_depth_m: float, partner_slot: int, partner_inset_m: float,
		filler_slot: int) -> RoleDecision:
	if ctx.snapshot == null or ctx.snapshot.puck_state == null:
		return null
	var carrier_pid: int = ctx.snapshot.puck_state.carrier_peer_id
	var subject: Vector3
	var cs: SkaterNetworkState = null
	if carrier_pid != -1:
		if ctx.team_id_by_peer.get(carrier_pid, -1) == ctx.team_id:
			return null
		cs = ctx.snapshot.skater_states.get(carrier_pid)
		if cs == null:
			return null
		subject = cs.position
	else:
		if not AIForecheckRead.read_loose(ctx.snapshot, ctx.team_id, ctx.team_id_by_peer,
				ctx.caps_by_peer, _loose) or _loose.ours_s <= _loose.theirs_s:
			return null
		subject = _loose.meet
	if signf(subject.x) != side or absf(subject.x) < GameRules.END_ZONE_FACEOFF_DOT_X:
		return null
	var depth: float = _depth_inside_attacked_zone(ctx, subject)
	if depth < 0.0 or depth > PINCH_MAX_DEPTH_M:
		return null
	if not AILastManDiscipline.may_hold_forward_stand(
			ctx, ctx.prev_held_forward_stand, line_stand):
		return null
	var pinching: bool = ctx.prev_role_target.is_finite() \
			and _depth_inside_attacked_zone(ctx, ctx.prev_role_target) \
					> stand_depth_m + POINT_VACATED_SLACK_M
	if not pinching:
		var t_me: float
		if cs != null:
			t_me = AIArrival.time_to_arrive(
					ctx.self_pos, cs.position, ctx.self_velocity,
					ctx.self_max_speed, ctx.self_max_accel, ctx.self_lateral_grip)
			var out_speed: float = cs.velocity.z * ctx.own_goal_dir
			if out_speed > 0.0 and t_me >= depth / out_speed:
				return null
		else:
			t_me = AILoosePuckChase.reach_eta(ctx.self_pos, subject, ctx.self_velocity,
					ctx.self_max_speed, ctx.self_max_accel, ctx.self_blade_reach)
			if t_me > _loose.away_s:
				return null
		if not _pinch_is_covered(ctx, line_stand, t_me, partner_slot, partner_inset_m,
				filler_slot):
			return null
	var d: RoleDecision
	if cs != null:
		d = AIRolePressure.decide(ctx, true)
	else:
		d = RoleDecision.new()
		d.target_position = subject
		d.arrive_at_speed = true
	d.pressures_puck = true
	# Still the forward posture, so the numbers read keeps its holding hysteresis.
	d.held_forward_stand = true
	return d


# The cover half of the pinch: nobody of theirs behind my stand, my partner
# (`partner_slot`, whose stand is `partner_inset_m` inside the line) on the line,
# and `filler_slot` able to take my point inside `t_engage` + the late-man
# window.
static func _pinch_is_covered(ctx: RoleContext, line_stand: Vector3,
		t_engage: float, partner_slot: int, partner_inset_m: float,
		filler_slot: int) -> bool:
	var our_net: Vector3 = ctx.defending_goal_pos
	var stand_d: float = AIRoleReads.xz_distance(line_stand, our_net)
	for lead: Vector3 in ctx.rush_read.attacker_leads:
		if AIRoleReads.xz_distance(lead, our_net) \
				< stand_d - AIRushRead.cover_envelope_m():
			return false
	var partner: SkaterNetworkState = _slot_holder(ctx, partner_slot)
	if partner == null or _depth_inside_attacked_zone(ctx, partner.position) \
			> partner_inset_m + POINT_VACATED_SLACK_M:
		return false
	var filler: SkaterNetworkState = _slot_holder(ctx, filler_slot)
	if filler == null:
		return false
	return AIArrival.time_to_arrive(filler.position, line_stand,
			filler.velocity) <= t_engage + AIRushRead.LATE_MAN_WINDOW_S


# ── The rotation ─────────────────────────────────────────────────────────────

# The forward's half of the rotation: a vacated point's stand, held as a back
# layer, or null when both D are on the line. `strong_slot` names the shape:
# on the forecheck (DP_STRONG) only the strong D ever leaves; in the O-zone
# (POINT_STRONG) either may, the strong point read first.
static func rotate_up_to_point(ctx: RoleContext, strong_slot: int) -> RoleDecision:
	var fill: RoleDecision = _fill_if_vacated(ctx, strong_slot,
			strong_point_stand(ctx, strong_slot))
	if fill == null and strong_slot == AIRoleSlots.Slot.POINT_STRONG:
		fill = _fill_if_vacated(ctx, AIRoleSlots.Slot.POINT_WEAK, weak_point_stand(ctx))
	return fill


static func _fill_if_vacated(ctx: RoleContext, slot: int, stand: Vector3) -> RoleDecision:
	var covering: bool = ctx.prev_role_target.is_finite() \
			and AIRoleReads.xz_distance(ctx.prev_role_target, stand) < ROTATION_HELD_M
	if not point_vacated(ctx, slot, covering):
		return null
	var d := RoleDecision.new()
	d.target_position = AILastManDiscipline.offensive_station_target(
			ctx, stand, ctx.prev_held_forward_stand, true)
	d.held_forward_stand = d.target_position.distance_to(stand) < 0.5
	return d


# The weak O-zone point a forward takes while its D is off the line: the strong
# point's mirror.
static func weak_point_stand(ctx: RoleContext) -> Vector3:
	return Vector3(-ctx.strong_x * GameRules.END_ZONE_FACEOFF_DOT_X, 0.0,
			-ctx.own_goal_dir * (GameRules.BLUE_LINE_Z + POINT_INSET_M))


static func strong_point_stand(ctx: RoleContext, strong_slot: int) -> Vector3:
	var own_dir: float = ctx.own_goal_dir
	if strong_slot == AIRoleSlots.Slot.DP_STRONG:
		return Vector3(ctx.strong_x * DP_STRONG_LANE_X_M, 0.0,
				-own_dir * (GameRules.BLUE_LINE_Z + DP_LINE_INSET_M))
	return Vector3(ctx.strong_x * GameRules.END_ZONE_FACEOFF_DOT_X, 0.0,
			-own_dir * (GameRules.BLUE_LINE_Z + POINT_INSET_M))


# Has the teammate holding `slot` left his point: deeper into the zone we attack
# than any stand that slot takes now, by POINT_VACATED_SLACK_M, and not skating
# back to it sooner than the forward who would fill it (HIGH_SLOT, or F3_WALL on
# the forecheck), each on his momentum-honest arrival? A D not skating toward
# his stand is engaged elsewhere (a pinch, a battle, his flank) and is not
# coming. A D skating back keeps it, so a slot relabel when the strong side
# flips does not leave the forward on a point its D is retaking. `covering`
# drops the slack, so a rotation already made holds while he stays down. False
# when nobody holds the slot or no brain is wired.
static func point_vacated(ctx: RoleContext, slot: int, covering: bool) -> bool:
	var holder_pid: int = _slot_holder_pid(ctx, slot)
	if holder_pid == -1:
		return false
	# A forward on a point is the cover already made (a D carrier's, by the
	# election), wherever he is on his way to it.
	if not PlayerRules.is_defense_slot(ctx.team_brain.position_of(holder_pid)):
		return false
	var holder: SkaterNetworkState = ctx.snapshot.skater_states[holder_pid]
	if not off_the_point(_depth_inside_attacked_zone(ctx, holder.position),
			_stand_depth_m(ctx, slot), covering):
		return false
	var stand: Vector3 = _point_stand_of(ctx, slot)
	var to_stand: Vector3 = stand - holder.position
	to_stand.y = 0.0
	if holder.velocity.dot(to_stand) <= 0.0:
		return true
	var filler_slot: int = AIRoleForecheck.pinch_filler_slot(ctx) \
			if slot == AIRoleSlots.Slot.DP_STRONG or slot == AIRoleSlots.Slot.DP_WEAK \
			else AIRoleSlots.Slot.HIGH_SLOT
	var filler_pos: Vector3
	var filler_vel: Vector3
	if ctx.team_brain.get_slot(ctx.peer_id) == filler_slot:
		filler_pos = ctx.self_pos
		filler_vel = ctx.self_velocity
	else:
		var filler: SkaterNetworkState = _slot_holder(ctx, filler_slot)
		if filler == null:
			return true
		filler_pos = filler.position
		filler_vel = filler.velocity
	return AIArrival.time_to_arrive(filler_pos, stand, filler_vel) \
			< AIArrival.time_to_arrive(holder.position, stand, holder.velocity)


static func _point_stand_of(ctx: RoleContext, slot: int) -> Vector3:
	match slot:
		AIRoleSlots.Slot.POINT_WEAK:
			return weak_point_stand(ctx)
		AIRoleSlots.Slot.DP_WEAK:
			var s: Vector3 = strong_point_stand(ctx, AIRoleSlots.Slot.DP_STRONG)
			return Vector3(-ctx.strong_x * DP_WEAK_LANE_X_M, 0.0, s.z)
		_:
			return strong_point_stand(ctx, slot)


# Is a D `depth_inside_m` inside the zone we attack past a point stand
# `deepest_stand_m` deep, by POINT_VACATED_SLACK_M (none while `covering`)?
static func off_the_point(depth_inside_m: float, deepest_stand_m: float,
		covering: bool) -> bool:
	return depth_inside_m > deepest_stand_m + (0.0 if covering else POINT_VACATED_SLACK_M)


# Has a D carrying the puck left his point? The puck is on his stick, so his
# point's stand is the line stand, never the sink rows of a low puck.
static func carrier_off_the_point(depth_inside_m: float, covering: bool) -> bool:
	return off_the_point(depth_inside_m, POINT_INSET_M, covering)


# The deepest stand `slot` takes now, metres inside the zone we attack: the
# forecheck line, the weak point's line, or the strong point with its sink rows
# while the puck is low.
static func _stand_depth_m(ctx: RoleContext, slot: int) -> float:
	if slot == AIRoleSlots.Slot.DP_STRONG or slot == AIRoleSlots.Slot.DP_WEAK:
		return DP_LINE_INSET_M
	if ctx.snapshot == null or ctx.snapshot.puck_state == null:
		return POINT_INSET_M
	return point_stand_depth_m(slot, AIZoneCoverage.depth_of(ctx.attacking_goal_pos.z,
			ctx.snapshot.puck_state.position))


# The deepest stand an O-zone point takes with the puck `puck_depth_m` off the
# goal line we attack, metres inside their line.
static func point_stand_depth_m(slot: int, puck_depth_m: float) -> float:
	if slot == AIRoleSlots.Slot.POINT_STRONG and puck_depth_m < POINT_SINK_PUCK_DEPTH_M:
		return POINT_INSET_M + POINT_SINK_M * float(POINT_SINK_ROWS)
	return POINT_INSET_M


# A D's read of his partner (`partner_slot`) off the line: his "already
# covering" is standing in the middle lanes.
static func _partner_vacated(ctx: RoleContext, partner_slot: int) -> bool:
	var covering: bool = ctx.prev_role_target.is_finite() \
			and absf(ctx.prev_role_target.x) < POINT_COVER_LANES_U[0] + 0.5
	return point_vacated(ctx, partner_slot, covering)


# The teammate (not me) the brain has in `slot`, or null.
static func _slot_holder(ctx: RoleContext, slot: int) -> SkaterNetworkState:
	var pid: int = _slot_holder_pid(ctx, slot)
	return ctx.snapshot.skater_states[pid] if pid != -1 else null


# His peer id, or -1.
static func _slot_holder_pid(ctx: RoleContext, slot: int) -> int:
	if ctx.team_brain == null or ctx.snapshot == null:
		return -1
	for pid: int in ctx.snapshot.skater_states:
		if pid == ctx.peer_id or ctx.team_id_by_peer.get(pid, -1) != ctx.team_id:
			continue
		if ctx.team_brain.get_slot(pid) == slot:
			return pid
	return -1


# Metres inside the zone we attack, past its blue line (negative = outside it).
static func _depth_inside_attacked_zone(ctx: RoleContext, pos: Vector3) -> float:
	return -ctx.own_goal_dir * pos.z - GameRules.BLUE_LINE_Z


# ── TRANS_OFFENSE: the safety valve ───────────────────────────────────────────────
static func _decide_valve(ctx: RoleContext) -> RoleDecision:
	var d := RoleDecision.new()
	var own_dir: float = ctx.own_goal_dir
	var play_ref: Vector3 = AIRoleReads.resolve_offensive_play_ref(ctx)
	if not play_ref.is_finite():
		d.target_position = ctx.self_pos
		return d
	# Trail the play centrally, DVALVE_TRAIL_M behind, never past our goal line.
	var cap: float = GameRules.GOAL_LINE_Z - DVALVE_GOAL_LINE_PAD_M
	var trail_z: float = clampf(play_ref.z + own_dir * DVALVE_TRAIL_M, -cap, cap)
	var target := Vector3(0.0, 0.0, trail_z)
	# The valve's whole job is never to be beaten home.
	var valve_stand: Vector3 = target
	target = AILastManDiscipline.offensive_station_target(
			ctx, valve_stand, ctx.prev_held_forward_stand)
	d.held_forward_stand = target.distance_to(valve_stand) < 0.5
	d.target_position = target
	# The rush advances every tick — pace the waypoint, don't brake at it.
	d.arrive_at_speed = true
	return d


# ── NEUTRAL: the goal-side back pair ─────────────────────────────────────────
static func _decide_back(ctx: RoleContext, side: float) -> RoleDecision:
	var d := RoleDecision.new()
	var own_dir: float = ctx.own_goal_dir
	var x: float = side * DBACK_X_M
	if ctx.snapshot != null and ctx.snapshot.puck_state != null:
		# The back wall slides with the puck; it doesn't chase.
		x += clampf(ctx.snapshot.puck_state.position.x * DBACK_PUCK_SHADE,
				-DBACK_SHADE_MAX_M, DBACK_SHADE_MAX_M)
	var stand := Vector3(x, 0.0, own_dir * GameRules.BLUE_LINE_Z)
	d.target_position = AILastManDiscipline.neutral_station_target(
			ctx, stand, ctx.prev_held_forward_stand)
	d.held_forward_stand = d.target_position.distance_to(stand) < 0.5
	return d
