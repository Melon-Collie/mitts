class_name AIRoleZoneDefense

# The five 5v5 DZONE area roles (ZONE_D_STRONG / ZONE_D_WEAK / ZONE_C /
# ZONE_W_STRONG / ZONE_W_WEAK). Geometry lives in AIZoneCoverage, whose
# Shape says which areas a team plays. Design: docs/5v5-ai-plan.md §3.
#
# Per dispatch, in priority order:
#   1. PRESSURE — I own the puck (AIZoneCoverage.pressure_slot): my area holds it,
#      or I am goal-side of a carrier coming at pace — unless it is loose and a
#      teammate is elected to race it, when I cover a man like the rest.
#   2. COVER — the man TeamBrain's matching gave me; my area is his eligibility,
#      so when he leaves my ice the neighbour whose ice he enters picks him up.
#   3. BREATHE — the area's rest anchor, which slides with the puck; the net
#      front for the D who has the net; in the box and one, the corner a teammate
#      left for the puck is the centre's (AIZoneBox).
# With the puck carried behind the net (the hybrid), each D has a post and
# the strong one leaves his only when AIZoneHybrid.go_behind_after says to; the
# centre, with nobody, fills it behind him.

static func decide(ctx: RoleContext, role_slot: int) -> RoleDecision:
	var own_goal_z: float = ctx.defending_goal_pos.z
	var strong_x: float = ctx.strong_x
	var shape: int = ctx.team_brain.coverage_shape() if ctx.team_brain != null \
			else AIZoneCoverage.Shape.HYBRID

	if ctx.snapshot == null or ctx.snapshot.puck_state == null:
		var d0 := RoleDecision.new()
		d0.target_position = AIZoneCoverage.anchor_of(
				role_slot, strong_x, own_goal_z, ctx.self_pos, shape)
		return d0

	var puck_pos: Vector3 = ctx.snapshot.puck_state.position

	var hybrid: bool = ctx.team_brain != null and shape == AIZoneCoverage.Shape.HYBRID \
			and ctx.team_brain.tactics().d_zone == AITeamTactics.DZone.HYBRID
	var carrier: SkaterNetworkState = ctx.snapshot.skater_states.get(
			ctx.snapshot.puck_state.carrier_peer_id)
	var at_posts: bool = hybrid and carrier != null \
			and AIZoneHybrid.behind_the_net(own_goal_z, puck_pos)
	if at_posts and role_slot == AIRoleSlots.Slot.ZONE_D_STRONG \
			and not AIZoneHybrid.go_behind_after(ctx, carrier, strong_x):
		var held := RoleDecision.new()
		held.target_position = AIZoneHybrid.post(strong_x, own_goal_z)
		return held

	var on_puck_slot: int = AIZoneCoverage.pressure_slot(ctx.team_brain, strong_x, own_goal_z,
			puck_pos)
	if on_puck_slot == role_slot and not AIZoneCoverage.chased_by_another(ctx.snapshot, ctx.team_id,
					ctx.peer_id):
		return AIRolePressure.decide(ctx)

	var man_pid: int = ctx.assigned_threat_peer
	var d := RoleDecision.new()
	if AIDefensiveVerbs.cover_threat(ctx, d, man_pid,
			AIRoleReads.resolve_defensive_play_ref(ctx)):
		d.locked_man_pid = man_pid
		return d

	if hybrid and ctx.team_brain.has_the_net(ctx.peer_id):
		d.target_position = AIZoneHybrid.post(-strong_x, own_goal_z) if at_posts \
				else AIZoneCoverage.anchor_of(
						AIRoleSlots.Slot.ZONE_D_WEAK, strong_x, own_goal_z, puck_pos)
		return d
	if at_posts and role_slot == AIRoleSlots.Slot.ZONE_C and _strong_post_left(ctx):
		d.target_position = AIZoneHybrid.post(strong_x, own_goal_z)
		return d
	d.target_position = AIZoneBox.post(role_slot, on_puck_slot, strong_x, own_goal_z, puck_pos) \
			if shape == AIZoneCoverage.Shape.BOX \
			else AIZoneCoverage.anchor_of(role_slot, strong_x, own_goal_z, puck_pos, shape)
	return d


# Whether the strong D has gone behind the net after the puck and left his post.
static func _strong_post_left(ctx: RoleContext) -> bool:
	for pid: int in ctx.snapshot.skater_states:
		if ctx.team_brain.get_slot(pid) == AIRoleSlots.Slot.ZONE_D_STRONG:
			return AIZoneCoverage.depth_of(ctx.defending_goal_pos.z,
					ctx.snapshot.skater_states[pid].position) < 0.0
	return false
