class_name PuckBoardContactRules
extends RefCounted

# Whether a tick of the loose puck's flight struck the boards, for the cues a
# carom plays (the thud, the mark, the glass). The carom itself is resolved by
# the puck's step; this only reads the tick it resolved in.

# Below this pace a puck against the boards has settled there, not struck them.
const MIN_PACE_M_S: float = 1.0
# The least speed square into the boards that counts as striking them. A puck
# sliding along them re-crosses the boundary by float noise every tick, at none.
const MIN_INTO_M_S: float = 0.1
const NO_CONTACT: float = -1.0


# The puck's speed square into the boards (m/s) on a tick it began at `prev`
# with velocity `incoming`, or NO_CONTACT when it did not strike them. Read off
# the un-reflected full-tick position, inset by the disc's radius: contact is
# the puck's edge meeting the boards.
static func into_boards_speed(prev: Vector3, incoming: Vector3, dt: float) -> float:
	var pace := Vector2(incoming.x, incoming.z)
	if pace.length() < MIN_PACE_M_S:
		return NO_CONTACT
	var raw := Vector2(prev.x, prev.z) + pace * dt
	var past: Vector2 = raw - GameRules.clamp_to_rink_inner(raw, GameRules.PUCK_COLLISION_RADIUS)
	if past == Vector2.ZERO:
		return NO_CONTACT
	var into: float = pace.dot(past.normalized())
	return into if into >= MIN_INTO_M_S else NO_CONTACT
