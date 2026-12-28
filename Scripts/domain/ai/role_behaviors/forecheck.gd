class_name AIRoleForecheck

# The off-puck forecheckers (FORECHECK: their puck in THEIR zone, and we can get
# on it — AIForecheckRead). F1 is AIRolePressure, dispatched directly.
#
#   F2_NET (both sizes) — reacts in front of their net: takes the most ice off
#     the breakout (_breakout_on_offer) from the slot, where the reverse and the
#     net-front outlet run.
#   F3_HIGH (3v3) — high on the near wall at their line, the first man back:
#     holds the line only while the shared pinch read allows it.
#   F3_WALL (5v5) — support on the near wall at half-wall height: the same
#     argmax, which kills the half-wall outlet; fills the strong point while its
#     D pinches.
#
#   F2_DEEP (5v5's 2-1-2) — the second man in: the same argmax down low on the
#     far side, where the D-to-D pass and the reverse go.
#   F3_SLOT (the 2-1-2) — the one high forward, the same argmax up the middle;
#     fills the strong point as F3_WALL does.
#
# Nobody is offside here: the puck is in their zone, so F1 and F2 press freely.

# How far off the strong-side boards 3v3's F3 holds at the blue line, so it can
# step to either breakout lane.
const F3_HIGH_WALL_INSET_M: float = 4.0

# F2's read in front of their net: the search centre this far off their goal
# line (the slot), shaded toward the carrier's side, inside the slot corridor.
const F2_NET_DEPTH_OFF_GOAL_M: float = 6.0
const F2_NET_PUCK_SHADE: float = 0.3
const F2_NET_HALF_WIDTH_M: float = AIZoneCoverage.SLOT_HALF_WIDTH_M

# 5v5's F3 on the near wall at half-wall height: the search centre.
const F3_WALL_INSET_M: float = 4.0
const F3_WALL_DEPTH_OFF_GOAL_M: float = 12.0

# The 2-1-2's: F2 in the far corner's mouth, F3 high in the slot.
const F2_DEEP_X_M: float = 5.5
const F2_DEEP_DEPTH_OFF_GOAL_M: float = 3.0
const F3_SLOT_DEPTH_OFF_GOAL_M: float = 12.0

# A stand is left only for one that takes this much more ice off the breakout.
const SWITCH_MARGIN_M: float = 1.0


# ── F2: the read in front of their net ───────────────────────────────────────
static func decide_net(ctx: RoleContext) -> RoleDecision:
	var carrier_pos: Vector3 = AIRoleReads.resolve_defensive_play_ref(ctx)
	if not carrier_pos.is_finite():
		var d := RoleDecision.new()
		d.target_position = ctx.self_pos
		return d
	var center := Vector3(
			clampf(carrier_pos.x * F2_NET_PUCK_SHADE, -F2_NET_HALF_WIDTH_M,
					F2_NET_HALF_WIDTH_M),
			0.0,
			-ctx.own_goal_dir * (GameRules.GOAL_LINE_Z
					- _read_depth_m(ctx, carrier_pos, F2_NET_DEPTH_OFF_GOAL_M)))
	return _decide_read_at(ctx, carrier_pos, center)


# ── F3_WALL: support on the near wall ────────────────────────────────────────
static func decide_wall(ctx: RoleContext) -> RoleDecision:
	# The 1-2-2's high forward on the strong side is the one who fills when the
	# strong D pinches down his wall.
	var fill: RoleDecision = AIRoleDefenseman.rotate_up_to_point(
			ctx, AIRoleSlots.Slot.DP_STRONG)
	if fill != null:
		return fill
	var carrier_pos: Vector3 = AIRoleReads.resolve_defensive_play_ref(ctx)
	if not carrier_pos.is_finite():
		var d := RoleDecision.new()
		d.target_position = ctx.self_pos
		return d
	var center := Vector3(
			ctx.strong_x * (GameRules.RINK_HALF_WIDTH - F3_WALL_INSET_M),
			0.0,
			-ctx.own_goal_dir * (GameRules.GOAL_LINE_Z
					- _read_depth_m(ctx, carrier_pos, F3_WALL_DEPTH_OFF_GOAL_M)))
	return _decide_read_at(ctx, carrier_pos, center)


# ── The 2-1-2's F2 and F3 ────────────────────────────────────────────────────
static func decide_deep(ctx: RoleContext) -> RoleDecision:
	return _decide_read_near(ctx, -ctx.strong_x * F2_DEEP_X_M, F2_DEEP_DEPTH_OFF_GOAL_M)


static func decide_slot(ctx: RoleContext) -> RoleDecision:
	var fill: RoleDecision = AIRoleDefenseman.rotate_up_to_point(
			ctx, AIRoleSlots.Slot.DP_STRONG)
	return fill if fill != null else _decide_read_near(ctx, 0.0, F3_SLOT_DEPTH_OFF_GOAL_M)


# The forward who covers the strong D's pinch.
static func pinch_filler_slot(ctx: RoleContext) -> int:
	return AIRoleSlots.Slot.F3_SLOT if ctx.team_brain != null \
			and ctx.team_brain.tactics().forecheck == AITeamTactics.Forecheck.TWO_ONE_TWO \
			else AIRoleSlots.Slot.F3_WALL


static func _decide_read_near(ctx: RoleContext, x: float, post_depth_m: float) -> RoleDecision:
	var carrier_pos: Vector3 = AIRoleReads.resolve_defensive_play_ref(ctx)
	if not carrier_pos.is_finite():
		var d := RoleDecision.new()
		d.target_position = ctx.self_pos
		return d
	return _decide_read_at(ctx, carrier_pos, Vector3(x, 0.0, -ctx.own_goal_dir
			* (GameRules.GOAL_LINE_Z - _read_depth_m(ctx, carrier_pos, post_depth_m))))


# How far off their goal line a second-layer read is centred: its post's
# depth, and never deeper in their zone than the puck. A breakout runs from the
# puck toward our end, so ice behind the puck takes nothing off it; the read
# stays inside their line, where its candidates are.
static func _read_depth_m(ctx: RoleContext, carrier_pos: Vector3, post_depth_m: float) -> float:
	var puck_depth_m: float = GameRules.GOAL_LINE_Z + ctx.own_goal_dir * carrier_pos.z
	return clampf(puck_depth_m, post_depth_m,
			GameRules.GOAL_LINE_Z - GameRules.BLUE_LINE_Z - AIStationSearch.SEARCH_STEP_M)


# ── F3_HIGH: high safety — hold the line only while the race home is winnable ─
static func decide_high(ctx: RoleContext) -> RoleDecision:
	var d := RoleDecision.new()
	var blue_z: float = -ctx.own_goal_dir * GameRules.BLUE_LINE_Z
	var wall_x: float = ctx.strong_x * (GameRules.RINK_HALF_WIDTH - F3_HIGH_WALL_INSET_M)

	# A rim keep-in is still the line, so the last man stays the last man.
	var keepin: Vector3 = AIRoleDefenseman.wall_rim_keepin(ctx, ctx.strong_x)
	if keepin.is_finite():
		d.target_position = keepin
		d.arrive_at_speed = true
		return d

	var line_stand := Vector3(wall_x, 0.0, blue_z)
	if AILastManDiscipline.is_last_man_on_their_carrier(
			ctx, ctx.prev_held_forward_stand, line_stand):
		return AIRoleRushD.decide_last_man(ctx)
	# F3_HIGH (3v3 only) IS the team's back layer, so he retreats to the
	# DEFENSEMAN's home post (as_back_layer).
	d.target_position = AILastManDiscipline.offensive_station_target(
			ctx, line_stand, ctx.prev_held_forward_stand, true)
	d.held_forward_stand = d.target_position.distance_to(line_stand) < 0.5
	return d


# The forecheck's second-layer argmax, F2's and F3_WALL's: the spot around
# `search_center` where his body leaves the breakout least (_breakout_on_offer).
static func _decide_read_at(ctx: RoleContext, carrier_pos: Vector3,
		search_center: Vector3) -> RoleDecision:
	var d := RoleDecision.new()

	var outlets: Array[Vector3] = ctx.scratch_opp_receivers
	AIRoleReads.collect_opp_team_excluding_carrier(ctx, outlets, true)
	var our_team_excluding_self: Array[Vector3] = ctx.scratch_teammates
	AIRoleReads.collect_teammates_excluding_self(ctx, our_team_excluding_self)

	var candidates: Array[Vector3] = AIStationSearch.generate_candidates_around(
			ctx.self_pos, search_center)
	# Switch-hysteresis (the cursor snaps to this target).
	AIStationSearch.append_incumbent(ctx, candidates)

	var best_pos: Vector3 = search_center
	var best_left: float = INF
	for c: Vector3 in candidates:
		if not AIStationSearch.is_legal_position(c):
			continue
		# Stay IN the attacking zone: sagging out concedes the forecheck.
		if ctx.own_goal_dir * c.z > -GameRules.BLUE_LINE_Z:
			continue
		if AIStationSearch.too_close_to_teammate(c, our_team_excluding_self):
			continue
		var left: float = _breakout_on_offer(ctx, c, carrier_pos, outlets)
		if ctx.prev_role_target.is_finite() and c == ctx.prev_role_target:
			left -= SWITCH_MARGIN_M
		if left < best_left:
			best_left = left
			best_pos = c

	d.target_position = best_pos
	return d


# The ice the breakout has on offer with our body at `candidate`, metres toward
# our goal line: each outlet's feed at the odds its lane is open × the ice it
# gains, plus the carrier's own skate out to their line, read as a lane at a
# skater's pace. The sum, not the best: one body closes one lane, and against
# the best alone every spot off that lane reads the same. A feed that gains no
# ice (the D-to-D) is F1's to chase.
static func _breakout_on_offer(ctx: RoleContext, candidate: Vector3, carrier_pos: Vector3,
		outlets: Array[Vector3]) -> float:
	var defenders: Array[Vector3] = ctx.scratch_teammates
	var caps: Array = ctx.scratch_teammate_caps
	var vels: Array[Vector3] = ctx.scratch_teammate_vels
	defenders.push_back(candidate)
	caps.push_back(ctx.caps_by_peer.get(ctx.peer_id))
	vels.push_back(Vector3.ZERO)
	var total: float = 0.0
	for to: Vector3 in outlets:
		var gain: float = ctx.own_goal_dir * (to.z - carrier_pos.z)
		if gain <= 0.0 or AINetObstacle.pass_lane_blocked_by_net(carrier_pos, to):
			continue
		total += gain * AIPuckLane.lane_clear(carrier_pos, to, defenders,
				AIPuckLane.expected_pass_speed(carrier_pos, to), vels, caps)
	var exit_z: float = -ctx.own_goal_dir * GameRules.BLUE_LINE_Z
	var carry: float = ctx.own_goal_dir * (exit_z - carrier_pos.z)
	if carry > 0.0:
		var to_net: Vector3 = ctx.defending_goal_pos - carrier_pos
		var exit := carrier_pos + to_net * ((exit_z - carrier_pos.z) / to_net.z)
		total += carry * AIPuckLane.lane_clear(carrier_pos, exit, defenders,
				AIArrival.SKATER_REF_SPEED_M_S, vels, caps, false,
				AIActionScoring.EMPTY_VEC3, 0.0)
	defenders.pop_back()
	caps.pop_back()
	vels.pop_back()
	return total
