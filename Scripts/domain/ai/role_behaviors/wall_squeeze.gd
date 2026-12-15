class_name AIWallSqueeze
extends RefCounted

# A defender on a carrier the boards leave no dodge, with cover behind him: he
# angles out to meet him at the wall, rides him hip to hip and runs him out of
# room (Scripts/domain/ai/CLAUDE.md, "The wall squeeze"). Depths are metres
# off our goal line.


# The squeeze's decision for the back line's D on the carrier (`owns_alone`:
# the brain's pick, not bracketing), or null while it is off and the ladder is
# his. He meets him no further up the ice than our line.
static func decide_back_line(ctx: RoleContext, owns_alone: bool) -> RoleDecision:
	var ap: AICarrierApproach = ctx.scratch_carrier_approach
	if not owns_alone or not is_on(ctx, ap):
		return null
	return _decide(ctx, ap, 0.0, AIRoleNeutralZone.line_depth_m())


# The squeeze's decision for the high forward of the set shape, or null while
# it is off and the steer is his. His ice is their half, no deeper into their
# zone than `deepest_their_m` off their goal line.
static func decide_high(ctx: RoleContext, deepest_their_m: float) -> RoleDecision:
	var ap: AICarrierApproach = ctx.scratch_carrier_approach
	if not is_on_high(ctx, ap):
		return null
	return _decide(ctx, ap, GameRules.GOAL_LINE_Z,
			2.0 * GameRules.GOAL_LINE_Z - deepest_their_m)


# Whether the back line's squeeze is on, filling `ap`: their carrier is out of
# his own zone, a teammate holds the middle behind me (whose man he is if he
# cuts in), and I close him at the wall somewhere short of our goal line.
static func is_on(ctx: RoleContext, ap: AICarrierApproach) -> bool:
	return _closes(ctx, ap, 0.0) \
			and ctx.own_goal_dir * ap.carrier_pos.z > -GameRules.BLUE_LINE_Z \
			and AIRoleRushD.middle_held(ctx)


# Whether the high forward's squeeze is on, filling `ap`: I close him at the
# wall short of the red line. The four behind me are his cover.
static func is_on_high(ctx: RoleContext, ap: AICarrierApproach) -> bool:
	return _closes(ctx, ap, GameRules.GOAL_LINE_Z)


# Whether I close him at the wall no deeper than `end_depth_m`, filling `ap`:
# their carrier is not leaving, I am inside him and still ahead of him, and
# the wall pins him (pins_him). Outnumbered by two it is off, as the gap-up is.
static func _closes(ctx: RoleContext, ap: AICarrierApproach, end_depth_m: float) -> bool:
	var read: AIRushRead = ctx.rush_read
	if read == null or read.carrier_peer == -1 \
			or read.numbers == AIRushRead.Numbers.DOWN_TWO_PLUS \
			or not AIDefensiveVerbs.read_carrier_approach(ctx, ap):
		return false
	var wall: float = signf(ap.carrier_pos.x)
	return ctx.own_goal_dir * ap.carrier_vel.z > -AIRoleRushD.GAP_UP_CLOSING_M_S \
			and wall * (ap.carrier_pos.x - ctx.self_pos.x) > 0.0 \
			and ctx.own_goal_dir * (ctx.self_pos.z - ap.carrier_pos.z) > 0.0 \
			and pins_him(ctx, ap, end_depth_m)


# Meeting him no deeper than `end_depth_m` and no further up the ice than
# `up_ice_depth_m`.
static func _decide(ctx: RoleContext, ap: AICarrierApproach, end_depth_m: float,
		up_ice_depth_m: float) -> RoleDecision:
	var d := RoleDecision.new()
	d.arrive_at_speed = true
	var inside := Vector3(signf(ap.carrier_pos.x) * _inside_m(ctx), 0.0, 0.0)
	if AIRoleReads.xz_distance(ctx.self_pos, ap.carrier_pos) \
			<= AIRoleRushD.stick_m(ctx) + _inside_m(ctx):
		# On him: his hip, riding him, facing the man.
		d.target_position = ap.carrier_pos - inside
		d.target_velocity = ap.carrier_vel
	else:
		# The angle: the first ice in his lane I am on no later than he is,
		# skated to turned down the ice.
		var meet_m: float = _meet_m(ctx, ap, ap.carrier_pos.x - inside.x, end_depth_m)
		if not is_finite(meet_m):
			meet_m = 0.0
		d.target_position = ap.carrier_pos - inside \
				+ Vector3(0.0, 0.0, ctx.own_goal_dir * meet_m)
		if AIRoleNeutralZone.depth_of(ctx, d.target_position) > up_ice_depth_m:
			d.target_position.z = ctx.own_goal_dir * (GameRules.GOAL_LINE_Z - up_ice_depth_m)
		d.face_travel = true
	var check: AIBodyCheck.Result = AIDefensiveVerbs.evaluate_body_check(ctx)
	if check.commit:
		d.commit_check = true
		d.target_position = check.target
	return d


# Whether the boards leave him no dodge. With me on his inside, the only ice
# away from me is the room between where his skating takes him (the rush
# read's lead) and the wall: within my stick, it is room my blade covers from
# his hip, and closing on him is a race that ends. So it is on when that room
# is inside a stick and I can be at contact inside his OUTERMOST lane,
# no deeper than `end_depth_m`, no later than he gets down to it.
static func pins_him(ctx: RoleContext, ap: AICarrierApproach, end_depth_m: float) -> bool:
	var wall: float = signf(ap.carrier_pos.x)
	var i: int = ctx.rush_read.attackers.find(ctx.rush_read.carrier_peer)
	var going_x: float = ctx.rush_read.attacker_leads[i].x if i != -1 else ap.carrier_pos.x
	if _outermost_x() - wall * going_x > AIRoleRushD.stick_m(ctx):
		return false
	return is_finite(_meet_m(ctx, ap, wall * (_outermost_x() - _inside_m(ctx)),
			end_depth_m))


# The widest a body skates: its centre a body's radius off the boards.
static func _outermost_x() -> float:
	return GameRules.INNER_HALF_WIDTH - AISkaterCaps.LEAGUE_BODY_RADIUS_M


# How far down the ice from him the first point at `lane_x` is that I reach no
# later than he does at his top speed, walked in the cut-off's steps down to
# `end_depth_m`. INF with none.
static func _meet_m(ctx: RoleContext, ap: AICarrierApproach, lane_x: float,
		end_depth_m: float) -> float:
	var caps: AISkaterCaps = ctx.caps_by_peer.get(ctx.rush_read.carrier_peer)
	var his_speed: float = caps.max_speed if caps != null else AIArrival.SKATER_REF_SPEED_M_S
	var left: float = AIRoleNeutralZone.depth_of(ctx, ap.carrier_pos) - end_depth_m
	var s: float = AIDefensiveVerbs.CUT_OFF_STEP_M
	while s < left:
		var at := Vector3(lane_x, 0.0, ap.carrier_pos.z + ctx.own_goal_dir * s)
		if AIArrival.time_to_arrive(ctx.self_pos, at, ctx.self_velocity,
				ctx.self_max_speed, ctx.self_max_accel) <= s / his_speed:
			return s
		s += AIDefensiveVerbs.CUT_OFF_STEP_M
	return INF


# How far inside him I ride: bodies in contact, plus the tier's standoff.
static func _inside_m(ctx: RoleContext) -> float:
	return AIRolePressure.CONTACT_STAND_M + ctx.pursuit_standoff_m
