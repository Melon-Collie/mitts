class_name AIArrival

# The momentum-honest arrival clock the bots share: how long a body carrying
# its current velocity takes to reach a point, routed around the nets, or to
# meet another body. A leaf — it reads GameRules, SkaterMovementRules,
# AIStrideRamp and AINetObstacle only — so the scorer and AICarrySpace can both
# depend on it (test_scoring_split_stays_acyclic.gd).

# Reference (league-average) top skating speed, shared with
# SkaterController.max_speed via GameRules. A FALLBACK: a read with a peer in
# view resolves his real top speed through AISkaterCaps (caps_by_peer). The
# sites that price at this reference by design — the realization discount and
# the counter-cover teammate races — say so at the site.
const SKATER_REF_SPEED_M_S: float = GameRules.DEFAULT_SKATER_MAX_SPEED_M_S

# Floor (m/s) for momentum-adverse `time_to_arrive` returns, so reverse
# candidates get finite (large) ETAs rather than infinite ones.
const MIN_TRAVEL_SPEED_M_S: float = 1.0

# League-default all-direction thrust — the redirect authority a caps-less
# time_to_arrive caller assumes for the cross-momentum shed. Per-bot callers
# pass the skater's real AISkaterCaps.max_accel instead. Mirrors
# SkaterController.thrust.
const SHED_ACCEL_DEFAULT_M_S2: float = GameRules.DEFAULT_SKATER_THRUST_M_S2

# ── Calibrated phase model ─────────────────────────────────────────────────────
# The measured controller (SkaterMovementRules at the tick driven by the bot's
# own steering — the velocity-matched seek, the pivot brake or its stance cut,
# the stance carve; tests/unit/ai/test_time_to_arrive_calibration.gd holds the
# model against simulated arrivals) decomposes into:
#
#   TURN — cross-momentum past the seek's free band (REDIRECT's) is carved
#     round onto the point on the loaded stance's edges (turn_accel × grip ×
#     the stance's grip) while the speed bleeds at the scrape, the glide and
#     the stick's share along travel: a skid where the seek points it behind
#     the travel, a stride where ahead.
#     Constant lateral authority over a constant bleed is a logarithmic spiral,
#     so the carve is closed form. The bearing swings while the body travels,
#     so a second carve takes up what the first left. A point inside the
#     carve's curl is flown past, and what is left is a REVERSAL.
#   REDIRECT — cross-momentum the carve leaves beyond what the seek sheds for
#     free: only the EXCESS above VM_FREE_SHED_M_S pays, at the measured net
#     shed rate.
#   REVERSAL — velocity pointed away brakes out at the brake key's real
#     stop decel and gives back the ground lost while braking.
#   PURSUIT — the stride's own ramp at the NET push the movement model
#     delivers after glide losses: constant accel up to the power knee,
#     constant power above it (AIStrideRamp), up to top speed,
#     then cruise. A standing start genuinely pays ~0.5 s over a plain
#     dist/speed read; a full-speed head-on drive pays nothing.
#
# Never collapse this to `effective = ref + v_along` with the shed as a pure
# delay: that credits a full-speed closer with up to DOUBLE top speed and hands
# standing starts top speed for free. The one place the clock can be off by
# more than ERROR_FRAC is the edge between a short cut at speed the carve just
# makes and one it just flies past, where a few tenths of a metre decide a
# loop: up to ~2× either way there.

# The clock's error against the live controller on the clean families: a share
# of the trip, with a floor (test_time_to_arrive_calibration.gd holds it).
const ERROR_FRAC: float = 0.25
const ERROR_FLOOR_S: float = 0.18

# Cross speed the velocity-matched seek redirects for free (costs no time).
# Measured.
const VM_FREE_SHED_M_S: float = 2.0
# Net shed rate for cross speed beyond the free band. Measured.
const VM_SHED_DECEL_M_S2: float = 11.0
# Brake-key deceleration for reversals — the hockey stop itself.
const REVERSAL_BRAKE_DECEL_M_S2: float = GameRules.DEFAULT_SKATER_STOP_DECEL_M_S2
# Within a blade's contact of a point the body has arrived at it: the clock's
# arrival, which the calibration measures to.
const ARRIVE_CONTACT_M: float = 0.5
# Carves the TURN takes: the first onto the bearing at the start, the second
# onto where the first left the point.
const TURN_CARVES: int = 2
# Bisections of the speed a braked turn comes inside the stance cut at: v / 2^6,
# under 0.2 m/s at top speed.
const _GATE_SPEED_HALVINGS: int = 6
static var _STANCE_CUT_COS: float = cos(deg_to_rad(AISteering.STANCE_CUT_MAX_ANGLE_DEG))
# The league body the carve's stance edges, scrape and glide are read from;
# grip, thrust and top speed come in per call.
static var _body: SkaterMovementRules.MovementConfig = SkaterMovementRules.league_config()


# A first carve (first_carve), filled in place by the caller's scratch.
class Carve:
	var exit_pos: Vector3 = Vector3.ZERO
	var exit_vel: Vector3 = Vector3.ZERO
	var time: float = 0.0


# `ref_speed_m_s` is the actor's flat skating speed; `accel_m_s2` its all-direction
# thrust (Acceleration-scaled) — both default to league references so cross-player
# callers (opponent / teammate ETA, the loose-puck election that must stay
# consistent across all bots) keep the shared baseline. A bot estimating ITS OWN
# arrival passes its attribute-scaled top speed AND max_accel (a higher-Acceleration
# build redirects and ramps faster, so it reaches an off-axis cut sooner).
#
# NET-AWARE: a route whose straight line crosses a cage prices the real
# around-the-cage detour (_route_s). The common open-ice case
# pays only the cheap z-gate below (a segment that never reaches the goal line
# cannot cross a cage).
static func time_to_arrive(from_pos: Vector3, dest: Vector3,
		from_velocity: Vector3, ref_speed_m_s: float = SKATER_REF_SPEED_M_S,
		accel_m_s2: float = SHED_ACCEL_DEFAULT_M_S2,
		lateral_grip: float = 1.0) -> float:
	# Route only when the segment passes THROUGH a cage — an endpoint inside
	# the inflated frame box is a conceptual "at the net" destination (race-
	# home reads target the net center as their home proxy; a pinned body
	# starts against the mesh) and keeps the direct model.
	if maxf(absf(from_pos.z), absf(dest.z)) \
			>= GameRules.GOAL_LINE_Z - AINetObstacle.CARRY_NET_CLEAR_MARGIN_M \
			and AINetObstacle.carry_path_blocked_by_net(from_pos, dest) \
			and not AINetObstacle.point_in_cage_box(from_pos) \
			and not AINetObstacle.point_in_cage_box(dest):
		return _route_s(from_pos, dest, from_velocity, ref_speed_m_s, accel_m_s2,
				lateral_grip, 0.0)
	return _time_to_arrive_direct(
			from_pos, dest, from_velocity, ref_speed_m_s, accel_m_s2,
			lateral_grip)


# ETA for the BLADE to touch `point`, rather than for the body to land on it.
# The destination is the nearest spot on the reach circle around `point` — the
# path point pulled `reach` back along the approach line — so the last stick-
# length is never charged as travel. Already inside reach is 0: the stick is on
# it now.
static func reach_eta(from_pos: Vector3, point: Vector3, vel: Vector3,
		max_speed: float, accel: float, reach: float) -> float:
	if reach <= 0.0:
		return time_to_arrive(from_pos, point, vel, max_speed, accel)
	var dx: float = point.x - from_pos.x
	var dz: float = point.z - from_pos.z
	var d: float = sqrt(dx * dx + dz * dz)
	if d <= reach:
		return 0.0
	var f: float = (d - reach) / d
	return time_to_arrive(from_pos,
			Vector3(from_pos.x + dx * f, point.y, from_pos.z + dz * f),
			vel, max_speed, accel)


# Extra lateral/depth clearance the net-aware ETA's corner waypoints keep
# beyond the inflated frame — a body's half-width, the corner is skated
# around, not clipped (see _route_s).
const NET_ROUTE_CLEAR_M: float = 0.4


# The route's waypoint beside a post: on the `side` of the ice (the sign of x)
# at the `end` of the rink (the sign of z), at mid-cage depth.
static func post_waypoint(side: float, end: float) -> Vector3:
	return Vector3(side * (GameRules.NET_BACK_HALF_WIDTH
			+ AINetObstacle.CARRY_NET_CLEAR_MARGIN_M + NET_ROUTE_CLEAR_M), 0.0,
			end * (GameRules.GOAL_LINE_Z + GameRules.NET_DEPTH * 0.5))


# The first waypoint of the quickest route round the cage from `from_pos` to
# `dest` (see _route_s). A carrier round his OWN cage (`carrier_own_goal_dir`,
# 0 for anyone else) skates the side and front waypoints at the edge of the
# keep-out of his own mouth (AINetObstacle.own_mouth_keep_out_depth), so the puck
# on his stick cannot reach it on the way.
static func cage_waypoint(from_pos: Vector3, dest: Vector3, from_velocity: Vector3,
		ref_speed_m_s: float, accel_m_s2: float, lateral_grip: float = 1.0,
		carrier_own_goal_dir: float = 0.0) -> Vector3:
	_route_s(from_pos, dest, from_velocity, ref_speed_m_s, accel_m_s2, lateral_grip,
			carrier_own_goal_dir)
	return _route_wp


# Where a body at `from_pos` steers to get to `dest`: `dest` itself, or the first
# waypoint of the route round a cage its straight line runs through. A line that
# only starts or ends inside the body's margin of the frame (a man at the crease
# top, a puck lying against the twine) goes round only when it crosses the frame
# itself, and an end inside the frame has no way round. Round his own cage
# (`own_goal_dir`) he skates the carrier's route, wide of our mouth: a body
# sent to a puck there is about to have it on his stick.
static func steer_point(from_pos: Vector3, dest: Vector3, from_velocity: Vector3,
		ref_speed_m_s: float, accel_m_s2: float, lateral_grip: float = 1.0,
		own_goal_dir: float = 0.0) -> Vector3:
	if maxf(absf(from_pos.z), absf(dest.z)) \
			< GameRules.GOAL_LINE_Z - AINetObstacle.CARRY_NET_CLEAR_MARGIN_M \
			or not AINetObstacle.carry_path_blocked_by_net(from_pos, dest):
		return dest
	if AINetObstacle.pass_lane_blocked_by_net(from_pos, from_pos) \
			or AINetObstacle.pass_lane_blocked_by_net(dest, dest):
		return dest
	if (AINetObstacle.point_in_cage_box(from_pos) or AINetObstacle.point_in_cage_box(dest)) \
			and not AINetObstacle.pass_lane_blocked_by_net(from_pos, dest):
		return dest
	return cage_waypoint(from_pos, dest, from_velocity, ref_speed_m_s, accel_m_s2,
			lateral_grip, own_goal_dir)


# The first waypoint of the route _route_s last timed.
static var _route_wp: Vector3 = Vector3.ZERO


# Seconds by the quickest route round the cage none of whose legs runs through
# the frame: beside either post at mid-cage depth, the behind-net alley, or the
# front lip, each leg the calibrated direct model with pace carried through the
# waypoint. A post whose straight leg from the start (or on to `dest`) clips the
# frame is skated by the corner outside it first: from square behind the cage
# that is the alley's depth beside the post, then the post.
static func _route_s(from_pos: Vector3, dest: Vector3, from_velocity: Vector3,
		ref_speed_m_s: float, accel_m_s2: float, lateral_grip: float,
		carrier_own_goal_dir: float) -> float:
	# The cage being crossed is on the side the route actually reaches.
	var s: float = signf(from_pos.z) \
			if absf(from_pos.z) >= absf(dest.z) else signf(dest.z)
	var side_x: float = post_waypoint(1.0, 1.0).x
	var front_in: float = AINetObstacle.CARRY_NET_CLEAR_MARGIN_M + NET_ROUTE_CLEAR_M
	if carrier_own_goal_dir != 0.0 and s == carrier_own_goal_dir:
		side_x = maxf(side_x,
				AINetObstacle.OWN_MOUTH_HALF_WIDTH_M + AINetObstacle.OWN_MOUTH_KEEP_OUT_M)
		front_in = maxf(front_in,
				AINetObstacle.OWN_MOUTH_DEPTH_M + AINetObstacle.OWN_MOUTH_KEEP_OUT_M)
	var mid_z: float = post_waypoint(1.0, s).z
	var back_z: float = s * (GameRules.GOAL_LINE_Z + GameRules.NET_DEPTH \
			+ AINetObstacle.CARRY_NET_CLEAR_MARGIN_M + NET_ROUTE_CLEAR_M)
	var front_z: float = s * (GameRules.GOAL_LINE_Z - front_in)
	var best: float = INF
	_route_wp = dest
	for i: int in 4:
		var wp := Vector3(0.0, 0.0, back_z if i == 2 else front_z)
		if i < 2:
			wp = Vector3(side_x if i == 1 else -side_x, 0.0, mid_z)
		var from_cut: bool = AINetObstacle.pass_lane_blocked_by_net(from_pos, wp)
		var dest_cut: bool = AINetObstacle.pass_lane_blocked_by_net(wp, dest)
		var first: Vector3 = wp
		var t: float = INF
		if not from_cut and not dest_cut:
			t = _time_via(from_pos, wp, dest, from_velocity, ref_speed_m_s, accel_m_s2,
					lateral_grip)
		elif i < 2 and from_cut != dest_cut:
			var cut_end: Vector3 = from_pos if from_cut else dest
			var corner := Vector3(wp.x, 0.0,
					back_z if absf(cut_end.z) > absf(mid_z) else front_z)
			if AINetObstacle.pass_lane_blocked_by_net(cut_end, corner):
				continue
			if from_cut:
				first = corner
			t = _time_via_two(from_pos, first, wp if from_cut else corner, dest, from_velocity,
					ref_speed_m_s, accel_m_s2, lateral_grip)
		if t < best:
			best = t
			_route_wp = first
	if best < INF:
		return best
	# An end against the mesh, which nothing reaches clear: the nearer post.
	_route_wp = Vector3(side_x * (1.0 if from_pos.x + dest.x >= 0.0 else -1.0), 0.0, mid_z)
	return _time_via(from_pos, _route_wp, dest, from_velocity, ref_speed_m_s, accel_m_s2,
			lateral_grip)


# The pace a skater `secs` over the leg from `from_pos` to `at` carries on toward
# `toward`: his mean over the leg, turned onto the next.
static func _pace_through(from_pos: Vector3, at: Vector3, toward: Vector3, secs: float,
		ref_speed_m_s: float) -> Vector3:
	var on: Vector3 = toward - at
	on.y = 0.0
	if on.length_squared() <= 0.0001:
		return Vector3.ZERO
	return on.normalized() * minf(from_pos.distance_to(at) / maxf(secs, 0.001),
			maxf(ref_speed_m_s, MIN_TRAVEL_SPEED_M_S))


# The three direct legs from_pos → wp1 → wp2 → dest, pace carried through each.
static func _time_via_two(from_pos: Vector3, wp1: Vector3, wp2: Vector3, dest: Vector3,
		from_velocity: Vector3, ref_speed_m_s: float, accel_m_s2: float,
		lateral_grip: float) -> float:
	var t1: float = _time_to_arrive_direct(
			from_pos, wp1, from_velocity, ref_speed_m_s, accel_m_s2, lateral_grip)
	var t2: float = _time_to_arrive_direct(wp1, wp2,
			_pace_through(from_pos, wp1, wp2, t1, ref_speed_m_s), ref_speed_m_s, accel_m_s2,
			lateral_grip)
	return t1 + t2 + _time_to_arrive_direct(wp2, dest,
			_pace_through(wp1, wp2, dest, t2, ref_speed_m_s), ref_speed_m_s, accel_m_s2,
			lateral_grip)


# The two direct legs from_pos → wp → dest, pace carried through the waypoint.
static func _time_via(from_pos: Vector3, wp: Vector3, dest: Vector3,
		from_velocity: Vector3, ref_speed_m_s: float, accel_m_s2: float,
		lateral_grip: float) -> float:
	var t1: float = _time_to_arrive_direct(
			from_pos, wp, from_velocity, ref_speed_m_s, accel_m_s2, lateral_grip)
	return t1 + _time_to_arrive_direct(wp, dest,
			_pace_through(from_pos, wp, dest, t1, ref_speed_m_s), ref_speed_m_s, accel_m_s2,
			lateral_grip)


# The calibrated direct-route travel model (no net awareness — the public
# time_to_arrive gates and routes; the routed legs call this).
static func _time_to_arrive_direct(from_pos: Vector3, dest: Vector3,
		from_velocity: Vector3, ref_speed_m_s: float = SKATER_REF_SPEED_M_S,
		accel_m_s2: float = SHED_ACCEL_DEFAULT_M_S2,
		lateral_grip: float = 1.0) -> float:
	var dx: float = dest.x - from_pos.x
	var dz: float = dest.z - from_pos.z
	if dx * dx + dz * dz < 0.000001:
		return 0.0
	var vmax: float = maxf(ref_speed_m_s, MIN_TRAVEL_SPEED_M_S)
	var grip: float = maxf(lateral_grip, 0.001)
	var vx: float = from_velocity.x
	var vz: float = from_velocity.z
	var t: float = 0.0
	for _carve: int in TURN_CARVES:
		var c: Vector4 = _carve_from(vx, vz, dx, dz, vmax, accel_m_s2, grip)
		if c.z < 0.0:
			break
		t += c.z
		var after: Vector4 = _after_carve(vx, vz, dx, dz, c)
		dx = after.x
		dz = after.y
		vx = after.z
		vz = after.w
	var dist: float = sqrt(dx * dx + dz * dz)
	if dist < 0.001:
		return t
	var inv: float = 1.0 / dist
	var v_along: float = vx * dx * inv + vz * dz * inv
	var v_perp: float = sqrt(maxf(0.0, vx * vx + vz * vz - v_along * v_along))
	# REDIRECT: only the cross momentum the seek can't shed for free pays,
	# scaled by this build's edge grip — the turn authority SkaterMovementRules
	# scales in the real body (turning redirects momentum on the edges; the
	# stride plays no part, and grip never limits the ramp below).
	t += maxf(0.0, v_perp - VM_FREE_SHED_M_S * grip) / (VM_SHED_DECEL_M_S2 * grip)
	var r: float = dist
	var v0: float = v_along
	if v0 < 0.0:
		# Reversal: brake the retreat out, giving back the ground lost while
		# braking; the pursuit then ramps from rest. (Brake friction is
		# attribute-flat — the brake key, not thrust.)
		t += -v0 / REVERSAL_BRAKE_DECEL_M_S2
		r += v0 * v0 / (2.0 * REVERSAL_BRAKE_DECEL_M_S2)
		v0 = 0.0
	return t + AIStrideRamp.time_to_cover(v0, r, vmax, accel_m_s2)



# One carve of the TURN, from velocity (vx, vz) onto the point (dx, dz) off:
# Vector4(ahead, aside, time, exit speed), `ahead` along the entry heading and
# `aside` toward the point's side of it. Time < 0: no carve — too slow to have a
# heading, a turn the steering stops for instead (a REVERSAL), cross speed inside the seek's free
# band (REDIRECT), or a point the travel already passes within contact of.
static func _carve_from(vx: float, vz: float, dx: float, dz: float, vmax: float,
		accel_m_s2: float, grip: float) -> Vector4:
	var speed_sq: float = vx * vx + vz * vz
	var to_dest: float = sqrt(dx * dx + dz * dz)
	if speed_sq <= SkaterMovementRules.GRIP_MIN_SPEED * SkaterMovementRules.GRIP_MIN_SPEED \
			or to_dest < 0.001:
		return Vector4(0.0, 0.0, -1.0, 0.0)
	var speed: float = sqrt(speed_sq)
	var cos_off: float = (vx * dx + vz * dz) / (speed * to_dest)
	var sin_off: float = absf((vx * dz - vz * dx) / (speed * to_dest))
	# Carved from no faster than top speed, as the ramp prices: no return then
	# beats the straight distance over vmax (the callers' exact prunes).
	var v: float = minf(speed, vmax)
	# The steering cuts in the stance while the seek's stick is within
	# STANCE_CUT_MAX_ANGLE_DEG of the travel, and stops past it.
	if speed * sin_off <= VM_FREE_SHED_M_S * grip or to_dest * sin_off <= ARRIVE_CONTACT_M:
		return Vector4(0.0, 0.0, -1.0, 0.0)
	if _stick_along(cos_off, sin_off, v, vmax) <= _STANCE_CUT_COS:
		return _brake_then_carve(vx / speed, vz / speed, v, dx, dz, cos_off, sin_off, vmax,
				accel_m_s2, grip)
	# The speed the seek's stick takes depends on the bearing, which the carve
	# closes on a far point and opens on one it is running past: two half
	# carves, the second bled at the bearing the first leaves him on.
	var off: float = atan2(sin_off, cos_off)
	var half: float = 0.5 * off
	var first: Vector4 = _spiral(v, half, off, vmax, accel_m_s2, grip)
	var half_cos: float = cos(half)
	var half_sin: float = sin(half)
	var left_ahead: float = to_dest * cos_off - first.x
	var left_aside: float = to_dest * sin_off - first.y
	var bearing: float = maxf(atan2(left_aside * half_cos - left_ahead * half_sin,
			left_ahead * half_cos + left_aside * half_sin), 0.0)
	var second: Vector4 = _spiral(first.w, half, bearing, vmax, accel_m_s2, grip)
	return Vector4(first.x + second.x * half_cos - second.y * half_sin,
			first.y + second.x * half_sin + second.y * half_cos,
			first.z + second.z, minf(second.w, vmax))


# The seek's stick along the travel (a cosine) for a point `cos_off`, `sin_off`
# off it at `v`: the bearing less the cross drift over vmax.
static func _stick_along(cos_off: float, sin_off: float, v: float, vmax: float) -> float:
	var drift: float = v * sin_off / vmax
	return (cos_off - drift * sin_off) / sqrt(1.0 + drift * drift)


# A turn past the stance cut's angle at `v` along (hx, hz): the hockey stop held
# down to the speed the stick comes inside it at, then the carve from where the
# slide leaves him, as one _carve_from result. Time < 0 when no speed brings it
# inside (the bearing itself is past the angle) or nothing is left to carve.
static func _brake_then_carve(hx: float, hz: float, v: float, dx: float, dz: float,
		cos_off: float, sin_off: float, vmax: float, accel_m_s2: float,
		grip: float) -> Vector4:
	if cos_off <= _STANCE_CUT_COS:
		return Vector4(0.0, 0.0, -1.0, 0.0)
	var lo: float = 0.0
	var hi: float = v
	for _halving: int in _GATE_SPEED_HALVINGS:
		var mid: float = 0.5 * (lo + hi)
		if _stick_along(cos_off, sin_off, mid, vmax) <= _STANCE_CUT_COS:
			hi = mid
		else:
			lo = mid
	var slid: float = (v * v - lo * lo) / (2.0 * REVERSAL_BRAKE_DECEL_M_S2)
	var c: Vector4 = _carve_from(hx * lo, hz * lo, dx - hx * slid, dz - hz * slid, vmax,
			accel_m_s2, grip)
	if c.z < 0.0:
		return c
	return Vector4(c.x + slid, c.y, c.z + (v - lo) / REVERSAL_BRAKE_DECEL_M_S2, c.w)


# A carve at `v` through the heading change `turn` (rad), the point `bearing`
# (rad) off the travel as it starts: Vector4(ahead, aside, time, exit speed),
# `ahead` along the heading it starts on. The edges are the stance's authority,
# the turn-rate ceiling binding at low speed, and the scrape for what it holds
# past the upright edges; the spiral they cut is speed v·e^(−bleed·φ/lateral)
# at heading φ, radius speed²/lateral.
static func _spiral(v: float, turn: float, bearing: float, vmax: float, accel_m_s2: float,
		grip: float) -> Vector4:
	var upright: float = minf(GameRules.DEFAULT_SKATER_TURN_ACCEL_M_S2 * grip,
			GameRules.DEFAULT_SKATER_MAX_TURN_RATE_RAD_S * v)
	var lateral: float = minf(
			GameRules.DEFAULT_SKATER_TURN_ACCEL_M_S2 * grip * _body.stance_grip_mult,
			GameRules.DEFAULT_SKATER_MAX_TURN_RATE_RAD_S * v)
	var stride: float = minf(accel_m_s2, accel_m_s2 \
			* GameRules.DEFAULT_SKATER_POWER_KNEE_M_S / v) * _body.stance_stride_mult
	var bleed: float = _body.friction + _body.friction_drag * v \
			+ _body.stance_scrape * (lateral - upright) \
			+ _stick_bleed(cos(bearing), sin(bearing), v, vmax, stride)
	var c: float = 2.0 * bleed / lateral
	var e: float = exp(-c * turn)
	var kept: float = sqrt(e)
	var arm: float = v * v / lateral / (1.0 + c * c)
	var turn_sin: float = sin(turn)
	var turn_cos: float = cos(turn)
	return Vector4(arm * (e * (turn_sin - c * turn_cos) + c),
			arm * (1.0 - e * (c * turn_sin + turn_cos)),
			v * turn / lateral if absf(bleed) < 0.0001 else v * (1.0 - kept) / bleed,
			v * kept)


# What the seek's stick takes from a carving body's speed (m/s², negative
# drives it) at a bearing `cos_off`, `sin_off` off its travel at `v`: the stick
# is the bearing less the cross drift over vmax; behind the travel it is the
# skid, ahead of it the stance's `stride`.
static func _stick_bleed(cos_off: float, sin_off: float, v: float, vmax: float,
		stride: float) -> float:
	var along: float = _stick_along(cos_off, sin_off, v, vmax)
	if along < 0.0:
		return -along * REVERSAL_BRAKE_DECEL_M_S2 * _body.reverse_skid_fraction
	return -along * stride


# What a carve `c` (_carve_from) leaves: Vector4(the point's x, z off the body,
# the body's velocity x, z). He leaves it on the bearing he started it on.
static func _after_carve(vx: float, vz: float, dx: float, dz: float, c: Vector4) -> Vector4:
	var speed: float = sqrt(vx * vx + vz * vz)
	var to_dest: float = sqrt(dx * dx + dz * dz)
	var hx: float = vx / speed
	var hz: float = vz / speed
	var side: float = signf(vx * dz - vz * dx)
	return Vector4(dx - (c.x * hx - c.y * hz * side), dz - (c.x * hz + c.y * hx * side),
			dx / to_dest * c.w, dz / to_dest * c.w)


# Where the clock's first carve from `from_pos` toward `dest` leaves the body:
# filled into `out` (the exit, its velocity, and its time), true when the clock
# carves at all; false leaves `out` at the start, still, at time 0. The carve
# time_to_arrive prices (_carve_from), so a reader walking the route and the
# clock cannot disagree on it.
static func first_carve(out: Carve, from_pos: Vector3, dest: Vector3,
		from_velocity: Vector3, ref_speed_m_s: float = SKATER_REF_SPEED_M_S,
		accel_m_s2: float = SHED_ACCEL_DEFAULT_M_S2, lateral_grip: float = 1.0) -> bool:
	var dx: float = dest.x - from_pos.x
	var dz: float = dest.z - from_pos.z
	var c: Vector4 = _carve_from(from_velocity.x, from_velocity.z, dx, dz,
			maxf(ref_speed_m_s, MIN_TRAVEL_SPEED_M_S), accel_m_s2, maxf(lateral_grip, 0.001))
	if c.z < 0.0:
		out.exit_pos = from_pos
		out.exit_vel = from_velocity
		out.time = 0.0
		return false
	var after: Vector4 = _after_carve(from_velocity.x, from_velocity.z, dx, dz, c)
	out.exit_pos = Vector3(dest.x - after.x, from_pos.y, dest.z - after.y)
	out.exit_vel = Vector3(after.z, 0.0, after.w)
	out.time = c.z
	return true

# How long (s, at most `horizon_s`) a skater at `pos` carrying `vel` skates before
# his body meets one of `others`, each dead-reckoned on his own velocity, their
# centres `contact_m` apart then: nobody skates through a body. A man he is
# already against counts only while he is still skating into him.
static func body_contact_time(pos: Vector3, vel: Vector3, others: Array[Vector3],
		other_vels: Array[Vector3], contact_m: float, horizon_s: float) -> float:
	var t_c: float = horizon_s
	var n: int = others.size()
	if other_vels.size() != n:
		return t_c
	var contact_sq: float = contact_m * contact_m
	for i: int in n:
		var rx: float = pos.x - others[i].x
		var rz: float = pos.z - others[i].z
		var wx: float = vel.x - other_vels[i].x
		var wz: float = vel.z - other_vels[i].z
		var b: float = rx * wx + rz * wz
		if b >= 0.0:
			continue   # not closing on him
		var c: float = rx * rx + rz * rz - contact_sq
		if c <= 0.0:
			return 0.0
		var a: float = wx * wx + wz * wz
		var disc: float = b * b - a * c
		if disc < 0.0:
			continue   # his line passes clear of the body
		t_c = minf(t_c, (-b - sqrt(disc)) / a)
	return t_c
