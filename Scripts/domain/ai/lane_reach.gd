class_name AILaneReach

# A skater's body on a fired puck's lane, read on the shared momentum-honest
# arrival clock (AIArrival): the accurate lane read AIPuckLane.lane_clear prices
# a pass the carrier fires with, and the mate a feed meets on its way
# (AICarrierPassSearch._mate_take), and a carry's path read the same way
# (carry_clear). A leaf — GameRules, AIArrival, AIBotMechanics
# and AISkaterCaps only — that AIPuckLane calls and never the other way.

# Lane points the reach read samples, evenly along the stretch it reads.
const SAMPLES: int = 8


# One defender's block on an accurate lane (AIPuckLane.lane_clear) and where he makes
# it: the best lane point his BODY can get within a blade of before the puck
# passes it, on the shared momentum-honest arrival clock (AIArrival.time_to_arrive)
# from where his momentum carries him through his read. The same reach the
# loose-puck chase plays a pass with (AILoosePuckChase.reach_meet_time, stick out),
# so a lane the passer reads open is one the defender cannot take.
#
# Graded by the clock's own calibrated error (AIArrival.ERROR_FRAC, ERROR_FLOOR_S):
# arriving exactly as the puck does is even odds, a full error band early is a
# certain block, a band late none. Returns (block, lane arc-coord of the pick).
#
# The stretch read runs from arc `u0`, which the puck reaches at `t0`, to
# `line_len` at `eff_speed` — a saucer's landed run is the stretch after its
# touch-down. `read_delay` is when he starts skating to it, from the release
# (AIPuckLane.LANE_REACTION_DELAY_S).
static func block(fx: float, fz: float, dirx: float, dirz: float,
		line_len: float, eff_speed: float, px: float, pz: float,
		vx: float, vz: float, reach: float, vmax: float, accel: float,
		read_delay: float, u0: float = 0.0, t0: float = 0.0) -> Vector2:
	var span: float = line_len - u0
	if span <= 0.0:
		return Vector2.ZERO
	var t_end: float = t0 + span / eff_speed
	# Out of reach of the whole stretch at any pace he could hold: no read.
	var rx: float = px - fx
	var rz: float = pz - fz
	var along: float = clampf(rx * dirx + rz * dirz, u0, line_len)
	var gx: float = rx - dirx * along
	var gz: float = rz - dirz * along
	var reachable: float = reach + (sqrt(vx * vx + vz * vz) + vmax) * t_end
	if gx * gx + gz * gz > reachable * reachable:
		return Vector2.ZERO
	# Where his momentum has him when he starts to skate to it: (px, pz) is his
	# spot at the release, so a read before it is back along his momentum.
	var from := Vector3(px + vx * read_delay, 0.0, pz + vz * read_delay)
	var vel := Vector3(vx, 0.0, vz)
	# His own crossing first, so a tie is picked where he stands.
	var foot: float = clampf((from.x - fx) * dirx + (from.z - fz) * dirz, u0, line_len)
	var best := Vector2(_block_at(fx, fz, dirx, dirz, foot,
			t0 + (foot - u0) / eff_speed, px, pz, from, vel, reach, vmax, accel,
			read_delay), foot)
	for k: int in SAMPLES:
		if best.x >= 1.0:
			break
		var u: float = u0 + span * float(k + 1) / float(SAMPLES)
		var at_u: float = _block_at(fx, fz, dirx, dirz, u,
				t0 + (u - u0) / eff_speed, px, pz, from, vel, reach, vmax, accel,
				read_delay)
		if at_u > best.x:
			best = Vector2(at_u, u)
	return best


# block's read of one lane point `u`, which the puck reaches at
# `t_puck`. A stick already within a blade of it is in the path whatever the
# timing; otherwise he skates to it from `from` (where his read finds him).
static func _block_at(fx: float, fz: float, dirx: float, dirz: float,
		u: float, t_puck: float, px: float, pz: float, from: Vector3, vel: Vector3,
		reach: float, vmax: float, accel: float, read_delay: float) -> float:
	var lx: float = fx + dirx * u
	var lz: float = fz + dirz * u
	var window: float = t_puck - read_delay
	if window <= 0.0:
		var nx: float = px - lx
		var nz: float = pz - lz
		return 1.0 if nx * nx + nz * nz <= reach * reach else 0.0
	var ox: float = from.x - lx
	var oz: float = from.z - lz
	var off: float = sqrt(ox * ox + oz * oz)
	if off <= reach:
		return 1.0
	var t_arrive: float = AIArrival.time_to_arrive(from,
			Vector3(lx + ox / off * reach, 0.0, lz + oz / off * reach), vel, vmax, accel)
	var err: float = maxf(AIArrival.ERROR_FRAC * t_arrive, AIArrival.ERROR_FLOOR_S)
	return clampf(0.5 + (window - t_arrive) / (2.0 * err), 0.0, 1.0)


# Whether his body, at (px, pz) skating (vx, vz) at the release, can be within
# `hold` of the lane point (lx, lz) when the puck gets there at `t_puck`: skated
# to from his read on the arrival clock block uses. What a stick put on the lane
# needs of the body holding it (AIPuckLane._blade_block).
static func holds(lx: float, lz: float, t_puck: float, px: float, pz: float,
		vx: float, vz: float, hold: float, vmax: float, accel: float,
		read_delay: float) -> bool:
	# Before his read he is where his momentum has him, no nearer.
	var lead: float = minf(t_puck, read_delay)
	var from := Vector3(px + vx * lead, 0.0, pz + vz * lead)
	var ox: float = from.x - lx
	var oz: float = from.z - lz
	var off: float = sqrt(ox * ox + oz * oz)
	if off <= hold:
		return true
	if t_puck <= read_delay:
		return false
	return AIArrival.time_to_arrive(from,
			Vector3(lx + ox / off * hold, 0.0, lz + oz / off * hold),
			Vector3(vx, 0.0, vz), vmax, accel) <= t_puck - read_delay


# How clear a carry from `from` to `to` is, set off `t_start` from now and skated
# in `t_travel`: 1 less the surest block any defender makes on it, each skating
# from where he is now (`opps`, `vels`) to a blade's reach of the best point of
# the path he can make before the carrier does. Never a defender carried on at
# his present velocity: one closing on the carrier is then read out of the ice
# behind him.
static func carry_clear(from: Vector3, to: Vector3, t_start: float, t_travel: float,
		opps: Array[Vector3], vels: Array[Vector3], caps: Array[AISkaterCaps],
		league: AISkaterCaps) -> float:
	var dx: float = to.x - from.x
	var dz: float = to.z - from.z
	var dist: float = sqrt(dx * dx + dz * dz)
	if dist < 0.1 or t_travel <= 0.0:
		return 1.0
	var blocked: float = 0.0
	for i: int in opps.size():
		var c: AISkaterCaps = caps[i] if i < caps.size() and caps[i] != null else league
		blocked = maxf(blocked, block(from.x, from.z, dx / dist, dz / dist, dist,
				dist / t_travel, opps[i].x, opps[i].z, vels[i].x, vels[i].z,
				defender_reach(c), c.max_speed, c.max_accel, 0.0, 0.0, t_start).x)
		if blocked >= 1.0:
			return 0.0
	return 1.0 - blocked


# A skater's reach for the accurate lane read: his blade span and the outward
# buffer, the same "within a blade" the loose-puck chase plays a puck at.
static func defender_reach(caps: AISkaterCaps) -> float:
	return caps.blade_span + AIBotMechanics.BLADE_REACH_BUFFER_M if caps != null \
			else AIBotMechanics.BLADE_REACH_M
