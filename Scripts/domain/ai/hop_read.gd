class_name AIHopRead
extends RefCounted

# A hopping puck as a man about to play it reads it: how long until his blade
# would hold it rather than fumble it, and whether he leaves it alone until then.
# The host's own numbers (PuckReceptionRules.hop_load, AITrajectory.landing_rebound).

# Puck.hop_catch_ceiling, live_bobble_cooldown and live_bobble_min_pace;
# test_bot_mirrors.gd holds the three.
const CATCH_CEILING_M: float = 0.07
const FUMBLE_LOCKOUT_S: float = 0.22
const FUMBLE_PACE_M_S: float = 2.5
# From fumbling a hopping puck to having the blade back on it: locked out of it
# while it slides off the face, then chased down.
const REGATHER_S: float = FUMBLE_LOCKOUT_S + FUMBLE_PACE_M_S * FUMBLE_LOCKOUT_S \
		/ (AISkaterCaps.LEAGUE_BLADE_SPEED_M_S - FUMBLE_PACE_M_S)
# How far short of the puck the blade is held while he waits: its touch radius
# (SkaterAgentOneTouch.TOUCH_M) and what the blade trails the cursor by.
const HOLD_OFF_M: float = 0.75


# Seconds until a blade closing on the puck at `closing` m/s holds it: 0 for one
# it holds now, or one that would bobble lying flat too.
static func settles_in(pos: Vector3, vel: Vector3, closing: float,
		ceiling_mult: float) -> float:
	var hop: float = PuckReceptionRules.hop_height(pos, vel)
	var room: float = AIFeedReception.BOBBLE_LOAD - PuckReceptionRules.reception_load(
			Vector3(closing, 0.0, 0.0), Vector3.ZERO, 0.0,
			AIFeedReception.RECEIVE_DEFLECT_MIN_M_S * ceiling_mult,
			AIFeedReception.RECEIVE_ALIGNMENT_BONUS_M_S * ceiling_mult)
	if room <= 0.0 or PuckReceptionRules.hop_load(hop, CATCH_CEILING_M) < room:
		return 0.0
	var g: float = GameRules.GRAVITY_M_S2
	var travel: float = Vector2(vel.x, vel.z).length()
	var impact: float = sqrt(2.0 * g * hop)
	var at_s: float = maxf(vel.y + impact, 0.0) / g
	while true:
		var up: float = AITrajectory.landing_rebound(impact, travel)
		if PuckReceptionRules.hop_load(up * up / (2.0 * g), CATCH_CEILING_M) < room:
			return at_s
		at_s += 2.0 * up / g
		impact = up
	return at_s


# The puck's height off the ice `after_s` from now.
static func height_at(pos: Vector3, vel: Vector3, after_s: float) -> float:
	var g: float = GameRules.GRAVITY_M_S2
	var travel: float = Vector2(vel.x, vel.z).length()
	var height: float = maxf(pos.y - GameRules.PUCK_COLLISION_HALF_HEIGHT, 0.0)
	var vy: float = vel.y
	var left: float = after_s
	while height > 0.0 or vy > 0.0:
		var impact: float = sqrt(vy * vy + 2.0 * g * height)
		var down_s: float = (vy + impact) / g
		if left <= down_s:
			return maxf(height + vy * left - 0.5 * g * left * left, 0.0)
		left -= down_s
		height = 0.0
		vy = AITrajectory.landing_rebound(impact, travel)
	return 0.0


# What the hop costs a man who goes to catch the puck in `meet_s`: the wait for
# it to settle or, when that is longer, the fumble and the regather.
static func cost_s(pos: Vector3, vel: Vector3, closing: float, ceiling_mult: float,
		meet_s: float) -> float:
	return minf(maxf(settles_in(pos, vel, closing, ceiling_mult) - meet_s, 0.0), REGATHER_S)


# Whether skater `pid` leaves the puck alone until it settles: his blade would
# fumble it now, it settles sooner than he would have a fumble back, still in
# his reach, and none of their sticks gets there first.
static func waits(snapshot: WorldSnapshot, pid: int, team_id: int,
		team_id_by_peer: Dictionary, caps_by_peer: Dictionary, reach: float) -> bool:
	var me: SkaterNetworkState = snapshot.skater_states.get(pid)
	if me == null or snapshot.real_puck_carrier_peer_id != -1:
		return false
	var at: Vector3 = snapshot.puck_state.position
	var vel: Vector3 = snapshot.puck_state.velocity
	var closing: float = Vector2(vel.x - me.velocity.x, vel.z - me.velocity.z).length()
	var settle_s: float = settles_in(at, vel, closing,
			AIFeedReception.receiver_ceiling_mult(caps_by_peer.get(pid)))
	if settle_s <= 0.0 or settle_s > REGATHER_S \
			or AIOneTouchRead.meet_time(me.position, me.velocity, at, vel, reach) >= settle_s \
			or AIOneTouchRead.leave_time(me.position, me.velocity, at, vel, reach) < settle_s:
		return false
	return not AIOneTouchRead.no_time_to_catch(snapshot, team_id, team_id_by_peer,
			caps_by_peer, Vector3(at.x + vel.x * settle_s, 0.0, at.z + vel.z * settle_s),
			Vector3.ZERO, settle_s, 0.0)


# Where the blade waits: on his side of the puck, clear of it.
static func hold_off_point(self_pos: Vector3, puck_pos: Vector3) -> Vector3:
	var out := Vector3(puck_pos.x - self_pos.x, 0.0, puck_pos.z - self_pos.z)
	return Vector3(self_pos.x, 0.0, self_pos.z) \
			+ out.limit_length(maxf(out.length() - HOLD_OFF_M, 0.0))
