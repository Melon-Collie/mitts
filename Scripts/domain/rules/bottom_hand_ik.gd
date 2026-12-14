class_name BottomHandIK

# Pure bottom-hand rules: how far the blade's swing to the backhand lets the hand
# off the stick (release_weight), and where on the shaft it can hold
# (reachable_grip). SkaterIKCoordinator.update_bottom_hand composes them.
#
# The release is driven by the blade's angle toward the backhand side:
#   Within release_angle_max        → on the stick.
#   release_angle_max → +band       → smoothstep toward the free hand's rest.
#   Beyond release_angle_max + band → at rest (one-handed look).
#
# This ties the release to the upper body's rotation limit rather than the arm's
# reach, so the hand never gives up during a normal swing — only when the blade is
# genuinely past what the body can rotate to follow.

class Config:
	var backhand_angle: float = 0.0      # current blade angle toward backhand (rad, >=0)
	var release_angle_max: float = 0.0   # angle at which blending begins (radians)
	var release_angle_band: float = 0.0  # blend band width past release_angle_max (rad)


# How far the angle has let the hand go, 0 (on the stick) to 1 (at rest).
static func release_weight(cfg: Config) -> float:
	return smoothstep(cfg.release_angle_max, cfg.release_angle_max + cfg.release_angle_band,
			cfg.backhand_angle)


# Where on the shaft the bottom hand can hold, as a fraction from the top hand
# (0) to the blade (1): the point nearest the preferred `grip` that lies within
# `reach` of the shoulder and at least `spacing` metres down from the top hand
# (the shaft the top glove takes up) — the hand slides up the shaft rather than
# out-reach its arm, as far as the top glove. Returned as (fraction, overshoot):
# when no such point is in reach, the fraction is the nearest one and the
# overshoot how far beyond reach it lies (0 otherwise), which is what lets the
# hand come off the stick.
static func reachable_grip(shoulder: Vector3, top: Vector3, blade: Vector3,
		grip: float, reach: float, spacing: float = 0.0) -> Vector2:
	var u: Vector3 = blade - top
	var w: Vector3 = top - shoulder
	var a: float = u.length_squared()
	if a < 0.000001:
		return Vector2(grip, maxf(w.length() - reach, 0.0))
	var floor_g: float = minf(spacing / sqrt(a), 1.0)
	# |w + g·u|² = reach²  →  a·g² + 2b·g + c = 0
	var b: float = u.dot(w)
	var c: float = w.length_squared() - reach * reach
	var disc: float = b * b - a * c
	if disc >= 0.0:
		var root: float = sqrt(disc)
		var lo: float = maxf((-b - root) / a, floor_g)
		var hi: float = minf((-b + root) / a, 1.0)
		if lo <= hi:
			return Vector2(clampf(grip, lo, hi), 0.0)
	var nearest: float = clampf(-b / a, floor_g, 1.0)
	return Vector2(nearest, maxf((w + u * nearest).length() - reach, 0.0))


# How far a stick from `top` to `blade` has to come, across the ice toward the
# bottom shoulder, for the bottom hand to hold it within `reach` at `spacing`
# down from the top hand or lower: nothing while it can, eased in from `band`
# (m) short of the reach running out, so a pose that carries the stick away
# brings both hands with it rather than leaving one behind. One frame, y up.
static func drawn_in(shoulder: Vector3, top: Vector3, blade: Vector3, reach: float,
		spacing: float, band: float) -> Vector3:
	var u: Vector3 = blade - top
	var a: float = u.length_squared()
	if a < 0.000001:
		return Vector3.ZERO
	var w: Vector3 = top - shoulder
	var g: float = clampf(-u.dot(w) / a, minf(spacing / sqrt(a), 1.0), 1.0)
	var to_shoulder: Vector3 = -(w + u * g)
	var flat := Vector2(to_shoulder.x, to_shoulder.z)
	var out: float = flat.length()
	if out < 0.0001:
		return Vector3.ZERO
	var within: float = sqrt(maxf(reach * reach - to_shoulder.y * to_shoulder.y, 0.0))
	var come: float = minf(StickHoldRules.eased_in(out - within, band), out)
	return Vector3(flat.x, 0.0, flat.y) * (come / out)


# The drawn grip: reachable_grip's, but easing up the shaft over the last `band`
# (shaft fraction) before the preferred grip runs out of reach, rather than
# turning there. A hard min turns the hand's path through a corner in one frame,
# and how sharp the corner is depends on how fast the reach was closing — a pop
# that comes and goes with the stride's phase. Never past what reachable_grip
# allows, so the drawn arm still reaches its hand. Cosmetic: the gameplay reach
# (TopHandIK.two_hand_reach) keeps the hard limit.
static func soft_reachable_grip(shoulder: Vector3, top: Vector3, blade: Vector3,
		grip: float, reach: float, spacing: float, band: float) -> Vector2:
	var held: Vector2 = reachable_grip(shoulder, top, blade, grip, reach, spacing)
	if held.y > 0.0 or band <= 0.0:
		return held
	var hi: float = reachable_grip(shoulder, top, blade, 1.0, reach, spacing).x
	var lo: float = reachable_grip(shoulder, top, blade, 0.0, reach, spacing).x
	var h: float = clampf(0.5 + 0.5 * (hi - grip) / band, 0.0, 1.0)
	var soft_min: float = lerpf(hi, grip, h) - band * h * (1.0 - h)
	return Vector2(maxf(soft_min, lo), 0.0)


# wrist_grip's bisection, which a line across its last bracket finishes.
const _WRIST_GRIP_BISECTIONS: int = 6


# The drawn grip a wrist can hold: `grip` (a fraction from `top` to `blade`),
# slid up the shaft toward the top hand, no nearer it than `spacing` and no
# further than abreast of the shoulder, as far as brings the forearm's opening
# to the shaft up to `open_min` (radians, wrist_opening). Held at the far end
# of its reach the arm is straight, and a shaft whose butt points at the
# shoulder leaves a straight arm lying along it. Eased onto the slide over
# `band` (shaft fraction) before it binds.
static func wrist_grip(shoulder: Vector3, top: Vector3, blade: Vector3, grip: float,
		upper_len: float, forearm_len: float, open_min: float, spacing: float,
		band: float) -> float:
	var u: Vector3 = blade - top
	var a: float = u.length_squared()
	if a < 0.000001:
		return grip
	# Abreast of the shoulder the opening is square, and it only closes from
	# there down the shaft: one crossing to find.
	var floor_g: float = minf(spacing / sqrt(a), 1.0)
	var lo: float = clampf(-u.dot(top - shoulder) / a, floor_g, 1.0)
	var hi: float = 1.0
	var open_lo: float = wrist_opening(shoulder, top, u, lo, upper_len, forearm_len)
	var open_hi: float = wrist_opening(shoulder, top, u, hi, upper_len, forearm_len)
	if open_hi >= open_min:
		return grip
	if open_lo <= open_min:
		hi = lo
	else:
		for _i: int in _WRIST_GRIP_BISECTIONS:
			var mid: float = (lo + hi) * 0.5
			var open_mid: float = wrist_opening(shoulder, top, u, mid, upper_len, forearm_len)
			if open_mid >= open_min:
				lo = mid
				open_lo = open_mid
			else:
				hi = mid
				open_hi = open_mid
		hi = lerpf(lo, hi, (open_lo - open_min) / maxf(open_lo - open_hi, 0.000001))
	if band <= 0.0:
		return minf(grip, hi)
	var h: float = clampf(0.5 + 0.5 * (hi - grip) / band, 0.0, 1.0)
	var slide: float = maxf(grip - (lerpf(hi, grip, h) - band * h * (1.0 - h)), 0.0)
	# And off it again as the glove's spacing stops it.
	return grip - StickHoldRules.soft_cap(slide, maxf(grip - floor_g, 0.0), band * 0.5)


# The widest opening to the shaft (radians) a forearm can make holding it `g`
# of the way from `top` along `u`: the angle its shoulder's line stands off the
# shaft there, plus what a bent elbow turns the forearm off that line (the
# triangle of `upper_len` and `forearm_len`).
static func wrist_opening(shoulder: Vector3, top: Vector3, u: Vector3, g: float,
		upper_len: float, forearm_len: float) -> float:
	var line: Vector3 = top + u * g - shoulder
	var d: float = line.length()
	if d < 0.0001:
		return PI
	var bent: float = acos(clampf((forearm_len * forearm_len + d * d - upper_len * upper_len)
			/ (2.0 * forearm_len * d), -1.0, 1.0))
	return line.angle_to(u) + bent
