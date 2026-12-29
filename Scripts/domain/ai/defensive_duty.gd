class_name AIDefensiveDuty
extends RefCounted

# Where one player belongs while his team defends: on a man, on the puck, or at
# a post. It is read off the same roles and partition the bots play
# (TeamBrain.slot_assignments / threat_assignments), so what a human is shown is
# the job the bots are playing round. Written once and never mutated, which is
# what lets the AI worker hand it to the main thread by reference.

enum Kind {
	NONE,  # we have the puck, or nobody is defending
	MAN,   # goal side of `man_peer`
	PUCK,  # the loose puck is his
	POST,  # `post`, on the ice
}

var kind: int = Kind.NONE
var man_peer: int = -1
var post: Vector3 = Vector3.ZERO


static func on_man(peer_id: int) -> AIDefensiveDuty:
	var d := AIDefensiveDuty.new()
	d.kind = Kind.MAN
	d.man_peer = peer_id
	return d


static func on_puck() -> AIDefensiveDuty:
	var d := AIDefensiveDuty.new()
	d.kind = Kind.PUCK
	return d


static func at_post(at: Vector3) -> AIDefensiveDuty:
	var d := AIDefensiveDuty.new()
	d.kind = Kind.POST
	d.post = Vector3(at.x, 0.0, at.z)
	return d


# Whether `other` sends him somewhere else: another job, or a post moved by more
# than `post_step_m`.
func differs(other: AIDefensiveDuty, post_step_m: float) -> bool:
	return other == null or kind != other.kind or man_peer != other.man_peer \
			or post.distance_to(other.post) > post_step_m


# The spot the job asks for with his man at `man_pos` and the puck at `puck_pos`;
# INF for no job.
func spot(man_pos: Vector3, puck_pos: Vector3, own_goal_z: float) -> Vector3:
	match kind:
		Kind.MAN:
			return AIThreatAssignment.cover_anchor(Vector3(man_pos.x, 0.0, man_pos.z),
					Vector3(0.0, 0.0, own_goal_z))
		Kind.PUCK:
			return Vector3(puck_pos.x, 0.0, puck_pos.z)
		Kind.POST:
			return post
	return Vector3.INF


# The post of `slot` in the defending `state`, for a body with no man to be on.
static func post_of(slot: int, state: int, own_goal_z: float, strong_x: float,
		puck_pos: Vector3, team_size: int, view: TeamStrategyView) -> Vector3:
	if state == AIPossessionState.State.DZONE:
		# A marker with nobody left to mark has the net front.
		var area: int = slot if AIRoleSlots5.is_zone_slot(slot) \
				else AIRoleSlots.Slot.ZONE_D_WEAK
		if view.coverage_shape() == AIZoneCoverage.Shape.BOX:
			return AIZoneBox.post(area, AIZoneCoverage.pressure_slot(view, strong_x, own_goal_z,
					puck_pos), strong_x, own_goal_z, puck_pos)
		return AIZoneCoverage.anchor_of(area, strong_x, own_goal_z, puck_pos,
				view.coverage_shape())
	if team_size >= 5:
		return AIRolePosts5.post_of(slot, state, own_goal_z, strong_x, puck_pos,
				view.tactics() if not view.man_down() else AITeamTactics.standard,
				view.nz_shape_stands())
	match slot:
		AIRoleSlots.Slot.BACK_STRONG:
			return AIRoleSlots.back_post(own_goal_z, puck_pos,
					strong_x * AIRoleSlots.BACK_LANE_X_M)
		AIRoleSlots.Slot.BACK_MID:
			return AIRoleSlots.back_post(own_goal_z, puck_pos, 0.0)
		AIRoleSlots.Slot.F2_NET:
			return AIRolePosts5.post_of(slot, state, own_goal_z, strong_x, puck_pos)
		AIRoleSlots.Slot.F3_HIGH:
			return Vector3(0.0, 0.0, -signf(own_goal_z) * GameRules.BLUE_LINE_Z)
	return Vector3.INF
