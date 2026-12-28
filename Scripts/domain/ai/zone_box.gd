class_name AIZoneBox
extends RefCounted

# The box and one's rotation (Scripts/domain/ai/CLAUDE.md → "The box and one").
# The corner of the box whose ice the puck is on goes out to it, and the centre
# fills the corner he left. The corners' own ice and posts are
# AIZoneCoverage's (Shape.BOX). `on_puck_slot`: the role on the puck
# (AIZoneCoverage.pressure_slot).

# The wall is the defenseman's up to the hash marks, the winger's above them.
const WALL_HANDOFF_DEPTH_M: float = GameRules.GOAL_LINE_Z - GameRules.ICING_FACEOFF_DOT_Z


static func inside(own_goal_z: float, pos: Vector3, margin: float = 0.0) -> bool:
	var d: float = AIZoneCoverage.depth_of(own_goal_z, pos)
	return d >= -margin and d <= AIZoneCoverage.BOX_TOP_HIGH_DEPTH_M + margin \
			and absf(pos.x) <= AIZoneCoverage.BOX_HALF_WIDTH_M + margin


# The corner whose man is out of the box on the puck, which the centre fills.
# NONE with the puck in the box, or the centre on it himself.
static func vacated(on_puck_slot: int, own_goal_z: float, puck_pos: Vector3) -> int:
	if on_puck_slot == AIRoleSlots.Slot.ZONE_C or inside(own_goal_z, puck_pos):
		return AIRoleSlots.Slot.NONE
	return on_puck_slot


# Where `slot` stands with no man to be on.
static func post(slot: int, on_puck_slot: int, strong_x: float, own_goal_z: float,
		puck_pos: Vector3) -> Vector3:
	var stand_in: int = slot
	if slot == AIRoleSlots.Slot.ZONE_C:
		var corner: int = vacated(on_puck_slot, own_goal_z, puck_pos)
		if corner != AIRoleSlots.Slot.NONE:
			stand_in = corner
	return AIZoneCoverage.anchor_of(stand_in, strong_x, own_goal_z, puck_pos,
			AIZoneCoverage.Shape.BOX)


# Adds to `kept` (peer → label) the centre's label, unless he is on the puck.
# The posts are raced one at a time: the corner he is to fill is as often the
# winger's sooner, who would take his label and leave him the puck on the wall.
static func keep_the_filler(slots: Dictionary, on_puck: int, kept: Dictionary) -> void:
	for pid: int in slots:
		if slots[pid] == AIRoleSlots.Slot.ZONE_C and pid != on_puck:
			kept[pid] = AIRoleSlots.Slot.ZONE_C


# Where `slot` is raced to when the roles are dealt: its post, or the puck for
# the corner that goes out to it.
static func race_target(slot: int, strong_x: float, own_goal_z: float, puck_pos: Vector3) -> Vector3:
	var owner: int = AIZoneCoverage.pressure_owner(strong_x, own_goal_z, puck_pos,
			AIZoneCoverage.Shape.BOX)
	if slot == vacated(owner, own_goal_z, puck_pos):
		return Vector3(puck_pos.x, 0.0, puck_pos.z)
	return post(slot, owner, strong_x, own_goal_z, puck_pos)


# Fills `out` with whose ice each of `slots` (peer → slot) covers: his own, but
# in the box (`shape`) the vacated corner for the centre and none for the man who
# left it. Returns the slot on the puck while its ice is everybody's
# (AIZoneCoverage.may_be_handed), NONE when the centre has it.
static func fill_areas(slots: Dictionary, shape: int, on_puck_slot: int, own_goal_z: float,
		puck_pos: Vector3, out: Dictionary) -> int:
	var corner: int = vacated(on_puck_slot, own_goal_z, puck_pos) \
			if shape == AIZoneCoverage.Shape.BOX else AIRoleSlots.Slot.NONE
	out.clear()
	for pid: int in slots:
		var slot: int = slots[pid]
		if corner != AIRoleSlots.Slot.NONE and slot == corner:
			slot = AIRoleSlots.Slot.NONE
		elif corner != AIRoleSlots.Slot.NONE and slot == AIRoleSlots.Slot.ZONE_C:
			slot = corner
		out[pid] = slot
	return on_puck_slot if corner == AIRoleSlots.Slot.NONE else AIRoleSlots.Slot.NONE


# The body on the puck, of `peers`, -1 for the corner whose ice it is on. Loose,
# whoever of ours is elected to race it. On an opponent's stick, whoever is on
# him already (AIZoneCoverage.on_carrier): nobody lets him go before the next
# man has him. Else the centre goes in the corner's place when he is the sooner
# there, or when the corner has a man in the house (`men`: peer → man, last
# tick's) whom the centre could not take over before he could be on the puck.
static func puck_owner(snapshot: WorldSnapshot, team_id: int, team_id_by_peer: Dictionary,
		strong_x: float, own_goal_z: float, slots: Dictionary, peers: Array[int],
		men: Dictionary, prev_owner: int) -> int:
	if snapshot == null or snapshot.puck_state == null:
		return -1
	var carrier: int = snapshot.puck_state.carrier_peer_id
	if carrier == -1:
		var racer: int = snapshot.closest_to_puck_by_team.get(team_id, -1)
		return racer if peers.has(racer) else -1
	var on_him: int = AIZoneCoverage.on_carrier(snapshot, team_id, team_id_by_peer, strong_x,
			own_goal_z, slots, peers, prev_owner, AIZoneCoverage.Shape.BOX)
	var puck_pos: Vector3 = snapshot.puck_state.position
	if on_him != -1 or inside(own_goal_z, puck_pos) \
			or team_id_by_peer.get(carrier, team_id) == team_id:
		return on_him
	var owner_slot: int = AIZoneCoverage.pressure_owner(strong_x, own_goal_z, puck_pos,
			AIZoneCoverage.Shape.BOX)
	var corner: SkaterNetworkState = null
	var centre: SkaterNetworkState = null
	var centre_pid: int = -1
	var man: SkaterNetworkState = null
	for pid: int in peers:
		var s: SkaterNetworkState = snapshot.skater_states.get(pid)
		if slots.get(pid, AIRoleSlots.Slot.NONE) == owner_slot:
			corner = s
			man = snapshot.skater_states.get(men.get(pid, -1))
		elif slots.get(pid, AIRoleSlots.Slot.NONE) == AIRoleSlots.Slot.ZONE_C:
			centre = s
			centre_pid = pid
	if corner == null or centre == null:
		return -1
	var corner_s: float = AIArrival.time_to_arrive(corner.position, puck_pos, corner.velocity)
	var centre_s: float = AIArrival.time_to_arrive(centre.position, puck_pos, centre.velocity)
	var handoff_s: float = AIThreatAssignment.HOUSE_HANDOFF_S * (-1.0 if prev_owner == centre_pid else 1.0)
	if centre_s < corner_s - handoff_s:
		return centre_pid
	if man != null and AIZoneCoverage.in_house(own_goal_z, man.position) \
			and centre_s < AIArrival.time_to_arrive(centre.position, man.position,
					centre.velocity) - handoff_s:
		return centre_pid
	return -1
