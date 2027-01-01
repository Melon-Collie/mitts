class_name AIHopRead
extends RefCounted

# A hopping puck as a man about to play it reads it: how long until his blade
# would hold it rather than fumble it, and how high it is when he gets there.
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
