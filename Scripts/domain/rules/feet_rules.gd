class_name FeetRules

# A loose puck meeting a skater's feet: one upright circle under his body, from
# the ice to the bottom of the body block's band. It follows the body's position
# alone, which every machine has, and never the drawn skates, which are posed at
# render rate. A slow puck is kicked toward his blade, a hard one comes off.

# The middle of the drawn skates' distance from the body's axis: about 0.14 m in
# a glide, 0.17 to 0.40 through a stride, out to 0.47 in a hard stop or a tight turn.
const RADIUS_M: float = 0.25
# Closing pace (m/s) up to which he kicks the puck where he means to, and past
# which it only comes off him. In between it is some of each, so a contact read a
# little faster or slower on another machine leaves a little differently, never
# the other way.
const KICK_FULL_M_S: float = 8.0
const KICK_NONE_M_S: float = 14.0
# A kick's pace over his own (m/s): about a quarter second loose on the way to a
# blade held at arm's length, where anyone can take it.
const KICK_PACE_M_S: float = 3.5
# The share of the frozen puck's rigid-wall COR a boot keeps, and the puck's grip
# on it: stiffer than the padding of a body block.
const COR_SCALE: float = 0.7
const FRICTION: float = 0.3


# Where along the puck's travel this tick, 0..1, it meets the feet, or -1. Swept
# in the skater's own frame: `axis` is his position now, `body_vel` what carried
# him there over `dt`. 0 for a puck already among them.
static func contact_share(puck_prev: Vector3, puck_curr: Vector3, axis: Vector3,
		body_vel: Vector3, dt: float, top: float) -> float:
	var from := Vector2(puck_prev.x - axis.x + body_vel.x * dt,
			puck_prev.z - axis.z + body_vel.z * dt)
	var step := Vector2(puck_curr.x - axis.x, puck_curr.z - axis.z) - from
	var reach: float = RADIUS_M + GameRules.PUCK_COLLISION_RADIUS
	var share: float = 0.0
	var outside: float = from.length_squared() - reach * reach
	if outside > 0.0:
		var a: float = step.length_squared()
		var b: float = from.dot(step)
		var disc: float = b * b - a * outside
		if b >= 0.0 or disc < 0.0:
			return -1.0
		share = (-b - sqrt(disc)) / a
		if share > 1.0:
			return -1.0
	return share if lerpf(puck_prev.y, puck_curr.y, share) < top else -1.0


# Out of the feet toward the puck at `share` (contact_share), flat, unit.
static func contact_normal(puck_prev: Vector3, puck_curr: Vector3, axis: Vector3,
		body_vel: Vector3, dt: float, share: float) -> Vector3:
	var out: Vector3 = puck_prev.lerp(puck_curr, share) - axis + body_vel * dt * (1.0 - share)
	out.y = 0.0
	return out.normalized() if out.length_squared() > 1e-8 else Vector3.RIGHT


# How much of a contact closing at `pace` is his kick, 1..0.
static func kick_share(pace: float) -> float:
	return 1.0 - smoothstep(KICK_FULL_M_S, KICK_NONE_M_S, pace)


# The velocity a puck at `puck_pos` moving at `puck_vel` leaves the feet with.
# `can_kick` false for a man whose stick or legs are not his to use: it only
# comes off him.
static func exit_velocity(puck_vel: Vector3, body_vel: Vector3, normal: Vector3,
		puck_pos: Vector3, blade: Vector3, can_kick: bool) -> Vector3:
	var body := Vector3(body_vel.x, 0.0, body_vel.z)
	var closing: Vector3 = Vector3(puck_vel.x, 0.0, puck_vel.z) - body
	var off: Vector3 = PuckCollisionRules.deflect_velocity_3d(closing, normal, COR_SCALE, FRICTION)
	if can_kick:
		var to_blade := Vector3(blade.x - puck_pos.x, 0.0, blade.z - puck_pos.z)
		var kick: Vector3 = to_blade.normalized() * KICK_PACE_M_S
		off = off.lerp(kick, kick_share(closing.length()))
	return body + off
