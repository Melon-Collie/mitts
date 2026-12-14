class_name BalanceRules

# How a skater's body leans to stay balanced, as pure math.
#
# A body accelerating over a fixed contact (the blades) balances by inclining
# toward its acceleration until gravity and the push resolve along the body:
# atan(|a| / g), in the direction of a. One model covers the whole family — a
# turn's centripetal acceleration banks it into the arc, a start's thrust tips it
# forward, a stop's deceleration sits it back — so none of them is authored.
#
# Getting there takes time, because the centre of mass has to be moved over the
# edges, so the lean is the response of a critically damped spring rather than
# the target itself. That is what makes a steering correction read as nothing
# and a sustained arc read as a lean: the spring passes the second and filters
# the first.
#
# Frame: XZ-plane vectors as Vector2(x, z), radians for tilt magnitudes.

const GRAVITY: float = 9.8


# The balancing tilt for a horizontal acceleration: direction of `accel`,
# magnitude atan(|a| / g) eased into `cap` (cap · tanh(angle / cap)) rather
# than clipped at it. A gentle push leans by its balancing angle; a hard one
# approaches the cap without a corner, so pushes of different strength still
# read as different leans instead of all landing on the same ceiling.
static func balance_tilt(accel: Vector2, cap: float) -> Vector2:
	var a: float = accel.length()
	if a < 1e-6 or cap <= 0.0:
		return Vector2.ZERO
	return accel / a * cap * tanh(atan2(a, GRAVITY) / cap)


# The acceleration a skater balances against by leaning, for one he is pushing
# himself backward with. Travelling backward he sits into the push with his
# chest over his skates rather than tipping back over them, so the part of
# `accel` toward his back (`back`, unit XZ) counts by `share` once he is moving
# that way at `full_speed`, eased in from rest. Braking out of forward travel
# is toward his back too, with him still moving forward: that one stays whole.
static func backpedal_accel(accel: Vector2, back: Vector2, back_speed: float,
		full_speed: float, share: float) -> Vector2:
	var toward: float = accel.dot(back)
	if toward <= 0.0 or back_speed <= 0.0:
		return accel
	var on: float = smoothstep(0.0, maxf(full_speed, 0.001), back_speed)
	return accel - back * (toward * on * (1.0 - share))


# One step of a critically damped spring toward a target held over the step,
# solved exactly rather than integrated, so the result does not depend on how
# the interval is chopped (render frames come at any rate). Returns
# (x.x, x.y, v.x, v.y): a value type, so the per-frame call allocates nothing.
static func spring_step(x: Vector2, v: Vector2, target: Vector2,
		omega: float, dt: float) -> Vector4:
	var d: Vector2 = x - target
	var c: Vector2 = v + d * omega
	var e: float = exp(-omega * dt)
	var x1: Vector2 = target + (d + c * dt) * e
	var v1: Vector2 = (v - c * (omega * dt)) * e
	return Vector4(x1.x, x1.y, v1.x, v1.y)


# The lean the boards leave room for. A body tipping toward a wall goes over
# until its shoulders meet it, and the wall holds it there: the tilt toward the
# wall is capped where the shoulders, `height_m` over the ice the lean pivots
# on, have crossed the `room_m` between the body's edge and the wall.
# `wall_out` is the wall's outward unit normal (XZ), ZERO with no wall in reach.
static func wall_held_tilt(tilt: Vector2, wall_out: Vector2, room_m: float,
		height_m: float) -> Vector2:
	if wall_out == Vector2.ZERO:
		return tilt
	var into: float = tilt.dot(wall_out)
	var most: float = asin(clampf(room_m / maxf(height_m, 0.01), 0.0, 1.0))
	if into <= most:
		return tilt
	return tilt - wall_out * (into - most)
