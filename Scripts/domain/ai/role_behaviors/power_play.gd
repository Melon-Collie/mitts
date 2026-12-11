class_name AIRolePowerPlay

# The 1-3-1's own three jobs (AIPowerPlayShape; NET_FRONT is the finisher's):
# the point man on top, the two flanks and the bumper. Each holds the ice round
# his post and stands where he is worth most inside it, through the shared
# station read (AILastManDiscipline.offensive_station_target).

# The point man's walk along their line, world x either side of its middle.
const POINT_LANES_X_M: Array[float] = [0.0, 1.5, -1.5, 3.0, -3.0, 4.5, -4.5]
# A flank's ice: lateral offsets out from the middle on his side, the dot lane
# to the half wall, and depths off the attacked goal line from the dot to above
# the circle.
const FLANK_OUT_M: Array[float] = [GameRules.END_ZONE_FACEOFF_DOT_X, 8.5, 10.5]
const FLANK_DEPTHS_M: Array[float] = [6.5, 9.0, 11.5]
# The bumper's: between the dots, from the hash marks to the slot's top.
const BUMPER_X_M: Array[float] = [0.0, 2.0, -2.0]
const BUMPER_DEPTHS_M: Array[float] = [5.5, 7.0, 8.5]
const _WALL_SIDES: Array[float] = [-1.0, 1.0]


static func decide(ctx: RoleContext, slot: int) -> RoleDecision:
	match slot:
		AIRoleSlots.Slot.PP_POINT:
			return _decide_point(ctx)
		AIRoleSlots.Slot.PP_FLANK_L:
			return _decide_feed_station(ctx, slot, -1.0, FLANK_OUT_M, FLANK_DEPTHS_M, false)
		AIRoleSlots.Slot.PP_FLANK_R:
			return _decide_feed_station(ctx, slot, 1.0, FLANK_OUT_M, FLANK_DEPTHS_M, false)
		_:
			return _decide_feed_station(ctx, AIRoleSlots.Slot.PP_BUMPER, 1.0,
					BUMPER_X_M, BUMPER_DEPTHS_M, true)


# The top of the shape: a rim up either wall he can win is kept in; otherwise he
# walks their line to the lane his point shot gets through, the middle first.
static func _decide_point(ctx: RoleContext) -> RoleDecision:
	var d := RoleDecision.new()
	for side: float in _WALL_SIDES:
		var keepin: Vector3 = AIRoleDefenseman.wall_rim_keepin(ctx, side)
		if keepin.is_finite():
			d.target_position = keepin
			d.arrive_at_speed = true
			return d
	var rest: Vector3 = AIPowerPlayShape.post(AIRoleSlots.Slot.PP_POINT, ctx.own_goal_dir)
	var opp_positions: Array[Vector3] = ctx.scratch_opp_positions
	var opp_states: Array[SkaterNetworkState] = ctx.scratch_opp_states
	AIRoleReads.collect_opponents(ctx, opp_positions, opp_states)
	var teammates: Array[Vector3] = ctx.scratch_teammates
	AIRoleReads.collect_teammates_excluding_self(ctx, teammates)
	var best_pos: Vector3 = rest
	var best_score: float = -INF
	for x: float in POINT_LANES_X_M:
		var c := Vector3(x, 0.0, rest.z)
		if AIStationSearch.too_close_to_teammate(c, teammates):
			continue
		var score: float = AIPuckLane.lane_clear(c, ctx.attacking_goal_pos, opp_positions,
				ctx.self_wrister_shot_speed, AIActionScoring.EMPTY_VEC3, ctx.scratch_opp_caps) \
				+ AIStationSearch.incumbent_bonus(ctx, c)
		if score > best_score:
			best_score = score
			best_pos = c
	return _through_station_read(ctx, d, best_pos)


# A flank or the bumper: the spot of his ice (`lateral` × `side`, `depths` off
# the attacked goal line) where the one-timer off our carrier's feed is worth
# most (AIRoleHighSlot.station_value), his post when none is worth anything.
# `camps`: he is set for that one-timer there while the feed clears the bar a
# shot is taken over; below it, and for a flank always, the feed is a pass to
# take and play. A flank's one-timer from the circle measured worth nothing
# against the keeper (docs/penalties-plan.md).
static func _decide_feed_station(ctx: RoleContext, slot: int, side: float,
		lateral: Array[float], depths: Array[float], camps: bool) -> RoleDecision:
	var d := RoleDecision.new()
	var rest: Vector3 = AIPowerPlayShape.post(slot, ctx.own_goal_dir)
	var carrier_pos: Vector3 = AIRoleReads.resolve_offensive_play_ref(ctx)
	if not carrier_pos.is_finite():
		d.target_position = ctx.self_pos
		return d
	if not AIStationSearch.station_needs_refinement(ctx.self_pos, rest):
		return _through_station_read(ctx, d, rest, true)

	var opp_positions: Array[Vector3] = ctx.scratch_opp_positions
	var opp_states: Array[SkaterNetworkState] = ctx.scratch_opp_states
	AIRoleReads.collect_opponents(ctx, opp_positions, opp_states)
	var teammates: Array[Vector3] = ctx.scratch_teammates
	AIRoleReads.collect_teammates_excluding_self(ctx, teammates)
	var goalie_pos: Vector3 = AIRoleReads.resolve_opp_goalie_pos(ctx)
	AIStationSearch.fill_opened_values(ctx, carrier_pos, goalie_pos, opp_positions, teammates)

	var best_pos: Vector3 = Vector3.INF
	var best_score: float = 0.0
	for depth: float in depths:
		for u: float in lateral:
			var c := Vector3(side * u, 0.0,
					ctx.attacking_goal_pos.z + ctx.own_goal_dir * depth)
			var s: float = AIRoleHighSlot.station_value(
					ctx, c, carrier_pos, goalie_pos, opp_positions, teammates)
			if s > best_score:
				best_score = s
				best_pos = c
	if not best_pos.is_finite():
		return _through_station_read(ctx, d, rest, true)
	_through_station_read(ctx, d, best_pos, true)
	d.is_one_timer_ready = camps and AIRoleReads.resolve_teammate_carrier_pos(ctx).is_finite() \
			and ctx.self_pos.distance_to(best_pos) < AIStationSearch.SEARCH_STEP_M * 0.5 \
			and AIActionScoring.score_pass_value(carrier_pos, best_pos, ctx.attacking_goal_pos,
					goalie_pos, opp_positions, AIPuckLane.expected_pass_speed(carrier_pos, best_pos),
					ctx.scratch_opp_caps, true) > AIRoleCarrier.SHOT_MIN_VALUE
	return d


# The shared station read, which the point man takes whole. A flank or the
# bumper (`low`) also keeps his stand through the one man of theirs behind it
# whom our puck is still goal-side of: the kill's one on our point man. The
# shape has a single man high, so that read finds nobody home behind the low
# three whenever he has the puck, and backing them off for it takes his outlets
# away. A man behind the puck, or a second one behind the stand, backs them
# off as it does anyone.
static func _through_station_read(ctx: RoleContext, d: RoleDecision,
		stand: Vector3, low: bool = false) -> RoleDecision:
	var was_holding: bool = ctx.prev_held_forward_stand
	if low and _only_the_man_on_our_puck_is_behind(ctx, stand, was_holding):
		d.target_position = AILastManDiscipline.pull_into_play(ctx, stand)
	else:
		d.target_position = AILastManDiscipline.offensive_station_target(
				ctx, stand, was_holding)
	d.held_forward_stand = d.target_position.distance_to(stand) < 0.5
	return d


static func _only_the_man_on_our_puck_is_behind(ctx: RoleContext, stand: Vector3,
		was_holding: bool) -> bool:
	var puck: Vector3 = AIRoleReads.resolve_offensive_play_ref(ctx)
	if not puck.is_finite():
		return false
	var puck_home_m: float = AIRoleReads.xz_distance(puck, ctx.defending_goal_pos)
	return AILastManDiscipline.attackers_behind(ctx, stand, was_holding) == 1 \
			and AILastManDiscipline.attackers_behind(ctx, stand, was_holding, puck_home_m) == 0
