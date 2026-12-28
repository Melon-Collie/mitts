class_name AINeutralZoneShape

# The 1-2-2 and 1-3-1 a 5v5 team sets in the neutral zone instead of the 1-1-3:
# their posts, and while there is time to stand in them. Both put a layer of
# forwards up the ice of our line where the 1-1-3 has its third back man, so
# they stand only while that layer can still get back to the line ahead of the
# puck; past that the 1-1-3 defends the rush, as it does for every team
# (Scripts/domain/ai/CLAUDE.md → "The other two set shapes").

# The layer's depth up-ice of our line's stand: NZ_MID's own, so a man changing
# jobs as the shape drops is already at the depth of the next one.
const LAYER_M: float = AIRoleNeutralZone.NZ_MID_LAYER_M
# The layer's outside men: between the dot lane and the boards.
const WALL_X_M: float = 8.5
# In the 1-2-2 there is nobody between them, so the one away from the puck
# comes in to the dot lane.
const WEAK_X_M: float = 5.0
# Our line's two men in the 1-2-2, either side of the middle.
const PAIR_X_M: float = 5.0
# Hysteresis on the time in hand: set again only with a stride to spare.
const ENTER_MARGIN_S: float = 0.4


# Whether `tactics`' own shape stands against the puck as it is, `standing` last
# tick or not: every man but the high one is goal-side of it, no more of theirs
# are behind the layer than our line has men for, and the layer gets back to our
# line before the puck does (a skater at top speed's brake to spare, as the
# line's own posts are timed).
static func stands(tactics: AITeamTactics, snapshot: WorldSnapshot, team_id: int,
		own_goal_z: float, team_id_by_peer: Dictionary, standing: bool) -> bool:
	if tactics.neutral_zone == AITeamTactics.NeutralZone.ONE_ONE_THREE \
			or snapshot == null or snapshot.puck_state == null:
		return false
	var own_dir: float = signf(own_goal_z)
	var puck: Vector3 = snapshot.puck_state.position
	var layer_z: float = own_dir * (GameRules.GOAL_LINE_Z
			- AIRoleNeutralZone.line_depth_m() - LAYER_M)
	var ours_up_ice: int = 0
	var theirs_behind: int = 0
	for pid: int in snapshot.skater_states:
		var z: float = snapshot.skater_states[pid].position.z
		if team_id_by_peer.get(pid, -1) == team_id:
			ours_up_ice += int(own_dir * z <= own_dir * puck.z)
		elif pid != snapshot.puck_state.carrier_peer_id:
			theirs_behind += int(own_dir * z > own_dir * layer_z)
	if ours_up_ice > 1 or theirs_behind > men_back(tactics):
		return false
	var line_z: float = own_dir * (GameRules.GOAL_LINE_Z - AIRoleNeutralZone.line_depth_m())
	var in_hand_s: float = AIArrival.time_to_arrive(puck, Vector3(puck.x, 0.0, line_z),
			snapshot.puck_state.velocity) \
			- GameRules.DEFAULT_SKATER_MAX_SPEED_M_S / AISteering.ARRIVAL_BRAKE_DECEL_M_S2 \
			- AIArrival.time_to_arrive(Vector3(0.0, 0.0, layer_z), Vector3(0.0, 0.0, line_z),
					Vector3.ZERO)
	return own_dir * puck.z < own_dir * layer_z \
			and in_hand_s > (0.0 if standing else ENTER_MARGIN_S)


# How many men the shape keeps on our line.
static func men_back(tactics: AITeamTactics) -> int:
	return 1 if tactics.neutral_zone == AITeamTactics.NeutralZone.ONE_THREE_ONE else 2


# Where BACK_MID holds our line, as x toward the weak side.
static func back_mid_weak_x(tactics: AITeamTactics) -> float:
	return 0.0 if men_back(tactics) == 1 else PAIR_X_M


# Where the layer's man on world side `side` (±1) stands across the ice.
static func wall_x(tactics: AITeamTactics, side: float, strong_x: float) -> float:
	var weak_in: bool = men_back(tactics) == 2 and side * strong_x < 0.0
	return side * (WEAK_X_M if weak_in else WALL_X_M)


# The five posts in election order: our line first, then the high man, then the
# layer. In the 1-3-1 the second defenseman is the layer's middle.
static func specs(tactics: AITeamTactics, own_goal_z: float, strong_x: float,
		puck_pos: Vector3) -> Array[AIRoleSlots5.SlotSpec]:
	var layer_z: float = signf(own_goal_z) * (GameRules.GOAL_LINE_Z
			- AIRoleNeutralZone.line_depth_m() - LAYER_M)
	var one_back: bool = men_back(tactics) == 1
	var out: Array[AIRoleSlots5.SlotSpec] = []
	if not one_back:
		out.append(AIRoleSlots5.SlotSpec.make(AIRoleSlots.Slot.BACK_STRONG, AIRoleSlots5.Group.D,
				AIRoleSlots.back_post(own_goal_z, puck_pos, strong_x * PAIR_X_M),
				AIRolePosts5.side_home_d(strong_x, own_goal_z)))
	out.append(AIRoleSlots5.SlotSpec.make(AIRoleSlots.Slot.BACK_MID, AIRoleSlots5.Group.D,
			AIRoleSlots.back_post(own_goal_z, puck_pos, -strong_x * back_mid_weak_x(tactics)),
			AIRolePosts5.side_home_d(-strong_x, own_goal_z)))
	out.append(AIRoleSlots5.SlotSpec.make(AIRoleSlots.Slot.NZ_F1, AIRoleSlots5.Group.F, puck_pos))
	if one_back:
		out.append(AIRoleSlots5.SlotSpec.make(AIRoleSlots.Slot.NZ_MID, AIRoleSlots5.Group.D,
				Vector3(AIRoleNeutralZone.mid_x(puck_pos.x), 0.0, layer_z)))
	for side: float in [-1.0, 1.0]:
		out.append(AIRoleSlots5.SlotSpec.make(
				AIRoleSlots.Slot.NZ_WALL_L if side < 0.0 else AIRoleSlots.Slot.NZ_WALL_R,
				AIRoleSlots5.Group.F, Vector3(wall_x(tactics, side, strong_x), 0.0, layer_z),
				AIRolePosts5.side_home_f(side, own_goal_z)))
	return out
