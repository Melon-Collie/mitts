class_name AIRolePowerPlay

# The power play's own three jobs (AIPowerPlayShape; NET_FRONT is the finisher's):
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
# The umbrella's: flanks above the circles, and the second low man either side
# of the net, off the crease from the one screening on it.
const UMBRELLA_FLANK_DEPTHS_M: Array[float] = [11.0, 12.5, 14.0]
const UMBRELLA_LOW_X_M: Array[float] = [0.0, 2.5, -2.5]
const UMBRELLA_LOW_DEPTHS_M: Array[float] = [3.5, 5.0]
const _WALL_SIDES: Array[float] = [-1.0, 1.0]
# The low man's pop-out beside the net: outside the near post and just in front
# of their goal line, a short pass down the wall from the flank.
const LOW_OUTLET_OUT_M: float = GameRules.NET_HALF_WIDTH + 3.0
const LOW_OUTLET_DEPTH_M: float = 1.2
# A carrier is on a flank from a stride inside the dot lane out, between the
# goal line and the circle's top; the wider pair is what a pop-out already made
# is kept through.
const FLANK_CARRY_MIN_X_M: float = GameRules.END_ZONE_FACEOFF_DOT_X - 1.0
const FLANK_CARRY_KEPT_X_M: float = GameRules.END_ZONE_FACEOFF_DOT_X - 2.5
const FLANK_CARRY_MIN_DEPTH_M: float = 3.0
const FLANK_CARRY_MAX_DEPTH_M: float = 13.0


static func decide(ctx: RoleContext, slot: int) -> RoleDecision:
	var umbrella: bool = _system(ctx) == AITeamTactics.PowerPlay.UMBRELLA
	var flank_depths: Array[float] = UMBRELLA_FLANK_DEPTHS_M if umbrella else FLANK_DEPTHS_M
	match slot:
		AIRoleSlots.Slot.PP_POINT:
			return _decide_point(ctx)
		AIRoleSlots.Slot.PP_FLANK_L:
			return _decide_feed_station(ctx, slot, -1.0, FLANK_OUT_M, flank_depths, true)
		AIRoleSlots.Slot.PP_FLANK_R:
			return _decide_feed_station(ctx, slot, 1.0, FLANK_OUT_M, flank_depths, true)
		_:
			return _decide_feed_station(ctx, AIRoleSlots.Slot.PP_BUMPER, 1.0,
					UMBRELLA_LOW_X_M if umbrella else BUMPER_X_M,
					UMBRELLA_LOW_DEPTHS_M if umbrella else BUMPER_DEPTHS_M, false)


static func _system(ctx: RoleContext) -> int:
	return ctx.team_brain.tactics().power_play if ctx.team_brain != null \
			else AITeamTactics.PowerPlay.ONE_THREE_ONE


# Where the 1-3-1's low man stands as the low outlet of a teammate carrying on
# a flank: beside the net on the carrier's side, the low triangle with the
# bumper. INF when the shape is not set or nobody of ours carries there, and
# he holds the net front.
static func low_outlet(ctx: RoleContext, carrier_pos: Vector3) -> Vector3:
	if not _shape_is_set(ctx):
		return Vector3.INF
	var side: float = signf(carrier_pos.x)
	var spot := Vector3(side * LOW_OUTLET_OUT_M, 0.0,
			ctx.attacking_goal_pos.z + ctx.own_goal_dir * LOW_OUTLET_DEPTH_M)
	var popped: bool = ctx.prev_role_target.is_finite() \
			and ctx.prev_role_target.distance_to(spot) < 0.5
	var depth: float = absf(carrier_pos.z - ctx.attacking_goal_pos.z)
	if absf(carrier_pos.x) < (FLANK_CARRY_KEPT_X_M if popped else FLANK_CARRY_MIN_X_M) \
			or depth < FLANK_CARRY_MIN_DEPTH_M or depth > FLANK_CARRY_MAX_DEPTH_M:
		return Vector3.INF
	return spot


# A teammate holding one of the shape's own posts: the election has set it.
static func _shape_is_set(ctx: RoleContext) -> bool:
	if ctx.team_brain == null or ctx.snapshot == null:
		return false
	for pid: int in ctx.snapshot.skater_states:
		var slot: int = ctx.team_brain.get_slot(pid)
		if slot == AIRoleSlots.Slot.PP_POINT or slot == AIRoleSlots.Slot.PP_BUMPER \
				or AIPowerPlayShape.is_flank(slot):
			return true
	return false


# The top of the shape: a rim up either wall he can win is kept in; otherwise he
# walks their line, the middle first, to where he is the reset: the odds a
# teammate's pass back reaches him, plus the odds it does and his point shot
# then gets through. With nobody of ours carrying, the shot's lane alone.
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
	var carrier_pos: Vector3 = AIRoleReads.resolve_teammate_carrier_pos(ctx)
	var best_pos: Vector3 = rest
	var best_score: float = -INF
	for x: float in POINT_LANES_X_M:
		var c := Vector3(x, 0.0, rest.z)
		if AIStationSearch.too_close_to_teammate(c, teammates):
			continue
		var shot: float = AIPuckLane.lane_clear(c, ctx.attacking_goal_pos, opp_positions,
				ctx.self_wrister_shot_speed, AIActionScoring.EMPTY_VEC3, ctx.scratch_opp_caps)
		var reset: float = 1.0
		if carrier_pos.is_finite():
			reset = AIPuckLane.lane_clear(carrier_pos, c, opp_positions,
					AIPuckLane.expected_pass_speed(carrier_pos, c),
					AIActionScoring.EMPTY_VEC3, ctx.scratch_opp_caps)
		var score: float = reset * (1.0 + shot) + AIStationSearch.incumbent_bonus(ctx, c)
		if score > best_score:
			best_score = score
			best_pos = c
	return _through_station_read(ctx, d, best_pos)


# A flank or the bumper: the spot of his ice (`lateral` × `side`, `depths` off
# the attacked goal line) where the one-timer off our carrier's feed is worth
# most (AIRoleHighSlot.station_value), his post when none is worth anything. A
# flank is the carrier's outlet too: a spot is worth no less than the lane to it
# × our possession of it kept (_outlet_value).
# Standing on it with a teammate carrying, he is set for that one-timer: a flank
# (`seam_only`) when the feed crosses the slot and clears the bar a shot is
# taken over; the bumper when it clears that bar, or when a catch there would
# be played under a stick (_caught_under_a_stick), since he does not hold the
# puck inside their box. Any other feed is a pass to take and play.
static func _decide_feed_station(ctx: RoleContext, slot: int, side: float,
		lateral: Array[float], depths: Array[float], seam_only: bool) -> RoleDecision:
	var d := RoleDecision.new()
	var rest: Vector3 = AIPowerPlayShape.post(slot, ctx.own_goal_dir, _system(ctx))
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
	var possession: AIPossessionValue = AIRoleReads.attack_possession(ctx, opp_positions) \
			if seam_only else null

	var best_pos: Vector3 = Vector3.INF
	var best_score: float = 0.0
	for depth: float in depths:
		for u: float in lateral:
			var c := Vector3(side * u, 0.0,
					ctx.attacking_goal_pos.z + ctx.own_goal_dir * depth)
			var s: float = AIRoleHighSlot.station_value(
					ctx, c, carrier_pos, goalie_pos, opp_positions, teammates)
			if possession != null and s > -INF:
				s = maxf(s, _outlet_value(ctx, possession, carrier_pos, c, opp_positions))
			if s > best_score:
				best_score = s
				best_pos = c
	if not best_pos.is_finite():
		return _through_station_read(ctx, d, rest, true)
	_through_station_read(ctx, d, best_pos, true)
	if not AIRoleReads.resolve_teammate_carrier_pos(ctx).is_finite() \
			or ctx.self_pos.distance_to(best_pos) >= AIStationSearch.SEARCH_STEP_M * 0.5:
		return d
	if seam_only:
		d.is_one_timer_ready = _crosses_the_slot(carrier_pos, best_pos) \
				and _one_timer_clears_the_bar(ctx, carrier_pos, best_pos, goalie_pos, opp_positions)
	else:
		d.is_one_timer_ready = _caught_under_a_stick(ctx, carrier_pos, best_pos, opp_states) \
				or _one_timer_clears_the_bar(ctx, carrier_pos, best_pos, goalie_pos, opp_positions)
	return d


# A pass from our carrier taken at `c` and kept: the odds its lane is open × the
# continuation there against `opp_positions` (collect_opponents'), plus the
# switch hysteresis.
static func _outlet_value(ctx: RoleContext, possession: AIPossessionValue,
		carrier_pos: Vector3, c: Vector3, opp_positions: Array[Vector3]) -> float:
	var speed: float = AIPuckLane.expected_pass_speed(carrier_pos, c)
	var lane: float = AIPuckLane.lane_clear(carrier_pos, c, opp_positions, speed,
			AIActionScoring.EMPTY_VEC3, ctx.scratch_opp_caps)
	return lane * possession.base_at(c, carrier_pos.distance_to(c) / speed) \
			+ AIStationSearch.incumbent_bonus(ctx, c)


static func _one_timer_clears_the_bar(ctx: RoleContext, carrier_pos: Vector3, spot: Vector3,
		goalie_pos: Vector3, opp_positions: Array[Vector3]) -> bool:
	return AIActionScoring.score_pass_value(carrier_pos, spot, ctx.attacking_goal_pos,
			goalie_pos, opp_positions, AIPuckLane.expected_pass_speed(carrier_pos, spot),
			ctx.scratch_opp_caps, true) > AIRoleCarrier.SHOT_MIN_VALUE


# Whether a feed caught at `spot` is played with a stick of theirs already on
# it: one of them reaches the spot (AIArrival.reach_eta) before the feed has
# arrived, settled and his first play is away, the clock the forecheck prices a
# pickup on (AIForecheckRead). `opp_states` and ctx.scratch_opp_caps are
# collect_opponents'.
static func _caught_under_a_stick(ctx: RoleContext, carrier_pos: Vector3, spot: Vector3,
		opp_states: Array[SkaterNetworkState]) -> bool:
	var first_play_s: float = AIRoleReads.xz_distance(carrier_pos, spot) \
			/ AIPuckLane.expected_pass_speed(carrier_pos, spot) \
			+ AIFeedReception.receiver_settle_s(AIPuckLane.PASS_TARGET_CLOSING_M_S) \
			+ AIForecheckRead.CARRIER_READ_S + AIBotMechanics.BOT_WRISTER_LOOKAHEAD_S
	for i: int in opp_states.size():
		var caps: AISkaterCaps = ctx.scratch_opp_caps[i]
		var speed: float = caps.max_speed if caps != null else AIArrival.SKATER_REF_SPEED_M_S
		var reach: float = caps.max_blade_reach if caps != null else AIBotMechanics.BLADE_REACH_M
		if opp_states[i].position.distance_to(spot) - reach >= first_play_s * speed:
			continue
		if AIArrival.reach_eta(opp_states[i].position, spot, opp_states[i].velocity, speed,
				caps.max_accel if caps != null else AIArrival.SHED_ACCEL_DEFAULT_M_S2,
				reach) <= first_play_s:
			return true
	return false


# A feed from the far side of the net: passer and receiver each outside the post
# on his own side, so the keeper square to the one has the mouth's width to
# cross to be square to the other.
static func _crosses_the_slot(from: Vector3, to: Vector3) -> bool:
	return from.x * to.x < 0.0 and absf(from.x) > GameRules.NET_HALF_WIDTH \
			and absf(to.x) > GameRules.NET_HALF_WIDTH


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
