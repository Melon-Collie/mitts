class_name AIBackLineStands
extends RefCounted

# Where the back line's carrier D stands other than on the gap ladder
# (AIRoleRushD): held on our line while the carrier comes to it, and bracketed
# with his partner while the carrier has not picked a side of the pair.

# The stand on our line (AIRoleNeutralZone.line_depth_m) when `stand` would be
# up-ice of it: slid down the carrier's line to the line, inside the dots. INF
# when the stand is already at or inside it.
static func line_stand(ctx: RoleContext, ap: AICarrierApproach,
		stand: Vector3) -> Vector3:
	var line: float = AIRoleNeutralZone.line_depth_m()
	var over: float = AIRoleNeutralZone.depth_of(ctx, stand) - line
	if over <= 0.0:
		return Vector3.INF
	var toward: float = ctx.own_goal_dir * ap.dir_net.z
	var held: Vector3 = stand + ap.dir_net * (over / toward) if toward > 0.05 \
			else stand
	held.z = ctx.own_goal_dir * (GameRules.GOAL_LINE_Z - line)
	held.x = clampf(held.x, -GameRules.END_ZONE_FACEOFF_DOT_X,
			GameRules.END_ZONE_FACEOFF_DOT_X)
	return held


# A lost draw: the deepest of us skates for our line while it is still live
# (TeamStrategyView.live_draw_dot), on the line from their man to our net. The
# gap ladder reads a man still collecting the puck as no threat and stops the
# defender on it, flat-footed when that man gets going. Null for anyone else,
# off an end-zone dot, and once the puck or the defender is home.
static func start_home(ctx: RoleContext) -> RoleDecision:
	if ctx.team_brain == null or not ctx.rush_read.is_live \
			or ctx.rush_read.carrier_peer == -1:
		return null
	var dot: Vector2 = ctx.team_brain.live_draw_dot()
	if not dot.is_finite() or absf(dot.y) > GameRules.BLUE_LINE_Z or not _is_deepest(ctx):
		return null
	var ap: AICarrierApproach = ctx.scratch_carrier_approach
	if not AIDefensiveVerbs.read_carrier_approach(ctx, ap) or ap.dir_net == Vector3.ZERO:
		return null
	var home: Vector3 = line_stand(ctx, ap, ap.carrier_pos)
	if not home.is_finite() or AIRoleNeutralZone.depth_of(ctx, ctx.self_pos) \
			<= AIRoleNeutralZone.line_depth_m():
		return null
	var d := RoleDecision.new()
	d.target_position = home
	d.arrive_at_speed = true
	AIRoleRushD.set_retreat_facing(ctx, ap, d, false, home)
	return d


# Level bodies go by peer id, so exactly one of them is.
static func _is_deepest(ctx: RoleContext) -> bool:
	var mine: float = AIRoleNeutralZone.depth_of(ctx, ctx.self_pos)
	for pid: int in ctx.snapshot.skater_states:
		if pid == ctx.peer_id or ctx.team_id_by_peer.get(pid, -1) != ctx.team_id:
			continue
		var mate: SkaterNetworkState = ctx.snapshot.skater_states[pid]
		var his: float = AIRoleNeutralZone.depth_of(ctx, mate.position)
		if not mate.is_ghost and (his < mine or (his == mine and pid < ctx.peer_id)):
			return false
	return true


# Can a back man deep in his zone be SET on `held`, the line stand (there, his skate
# braked out) before the carrier eats the slack a man standing on it has — the
# ice from `standing_stand` (the stand a standing start needs) down to the line?
# Arriving with up-ice momentum in front of a carrier at speed is how he is
# walked back into his net.
static func set_on_line_in_time(ctx: RoleContext, ap: AICarrierApproach,
		held: Vector3, standing_stand: Vector3) -> bool:
	var d: float = AIRoleReads.xz_distance(ctx.self_pos, held)
	var arrive_v: float = minf(ctx.self_max_speed, sqrt(2.0 * ctx.self_max_accel * d))
	var t_set: float = AIArrival.time_to_arrive(ctx.self_pos, held, ctx.self_velocity,
			ctx.self_max_speed, ctx.self_max_accel) + arrive_v / AISteering.ARRIVAL_BRAKE_DECEL_M_S2
	var slack: float = (held - standing_stand).dot(ap.dir_net)
	return t_set <= AIRoleRushD.carrier_time_to(ctx, ap, maxf(slack, 0.0))


# How the line stand moves: across only, as the carrier's line to our net sweeps
# the line (similar triangles off the net), and not at all pinned at the dots.
static func line_ride(ctx: RoleContext, ap: AICarrierApproach,
		held: Vector3) -> Vector3:
	if absf(held.x) >= GameRules.END_ZONE_FACEOFF_DOT_X - 0.001:
		return Vector3.ZERO
	var carrier_depth: float = maxf(AIRoleNeutralZone.depth_of(ctx, ap.carrier_pos), 0.5)
	var k: float = AIRoleNeutralZone.line_depth_m() / carrier_depth
	return Vector3(k * (ap.carrier_vel.x
			+ ap.carrier_pos.x * ctx.own_goal_dir * ap.carrier_vel.z / carrier_depth),
			0.0, 0.0)


# Whether their carrier is going down a wing: his lead outside the mid-lane band
# a man driving the middle is picked up in. False with no carrier read.
static func carrier_in_a_wing(ctx: RoleContext) -> bool:
	return _in_a_wing(ctx.rush_read)


static func _in_a_wing(read: AIRushRead) -> bool:
	var i: int = read.attackers.find(read.carrier_peer) if read != null else -1
	return i != -1 \
			and absf(read.attacker_leads[i].x) >= AIRoleRushD.D2_MID_LANE_HALF_WIDTH_M


# Whether the back-line D in `slot` has the middle's job: the one of the pair
# who does not own the carrier, bar a BACK_STRONG whose partner's carrier is in
# the middle himself (he keeps the strong lane).
static func holds_middle(ctx: RoleContext, slot: int) -> bool:
	return AIRoleSlots.is_back_line_d(slot) and slot == middle_slot(
			ctx.team_brain.pressure_slot_override() if ctx.team_brain != null
					else AIRoleSlots.Slot.NONE, ctx.rush_read)


# The role with the middle's job (holds_middle) while `carrier_slot` has the
# carrier (BACK_STRONG by default, AIRoleSlots.owns_back_line_carrier); NONE
# while nobody has it.
static func middle_slot(carrier_slot: int, read: AIRushRead) -> int:
	if carrier_slot != AIRoleSlots.Slot.BACK_MID:
		return AIRoleSlots.Slot.BACK_MID
	return AIRoleSlots.Slot.BACK_STRONG if _in_a_wing(read) else AIRoleSlots.Slot.NONE


# 5v5: while the carrier's lead runs between the two back-line D, both goal-side
# of him, he has not picked a side, and the pair plays him together, each a
# stick off his line on his own side: no seam between them and no lane left by
# a man crossing to him. The side of the line this D is on (±1), else 0 — once
# the lead is outside one of them, he is that D's (AIRoleSlots.lane_owner) and
# the other goes back to his job.
static func bracket_side(ctx: RoleContext, slot: int) -> float:
	if ctx.team_size < 5 or ctx.team_brain == null or ctx.snapshot == null \
			or not AIRoleSlots.is_back_line_d(slot):
		return 0.0
	var read: AIRushRead = ctx.rush_read
	var i: int = read.attackers.find(read.carrier_peer) if read != null else -1
	if i == -1 or not ctx.snapshot.skater_states.has(read.carrier_peer):
		return 0.0
	var carrier_z: float = ctx.snapshot.skater_states[read.carrier_peer].position.z
	if ctx.own_goal_dir * (ctx.self_pos.z - carrier_z) <= 0.0:
		return 0.0
	var lead_x: float = read.attacker_leads[i].x
	var mine: float = ctx.self_pos.x - lead_x
	for pid: int in ctx.snapshot.skater_states:
		if pid == ctx.peer_id or ctx.team_id_by_peer.get(pid, -1) != ctx.team_id \
				or not AIRoleSlots.is_back_line_d(ctx.team_brain.get_slot(pid)):
			continue
		var mate: Vector3 = ctx.snapshot.skater_states[pid].position
		if ctx.own_goal_dir * (mate.z - carrier_z) > 0.0 and mine * (mate.x - lead_x) < 0.0:
			return signf(mine)
	return 0.0
