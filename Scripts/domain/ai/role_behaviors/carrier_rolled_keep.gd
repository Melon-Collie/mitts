class_name AICarrierRolledKeep
extends RefCounted

# The odds of keeping the puck along a rolled move: AICarrierCarrySearch's read
# of every move it prices.

# Where the last read strips the puck (INF when it keeps it).
var strip_point: Vector3 = Vector3.INF
# Whether the last read's odds are the shielded carry's.
var shielded: bool = false
# The last read's odds with the puck presented, and where that carry strips it.
var presented: float = 1.0
var presented_strip_point: Vector3 = Vector3.INF

var _field: AICarrierField
# Opponents projected to the start of a rolled path's later pieces.
var _scratch_opponents_cont: Array[Vector3] = []


func _init(field: AICarrierField) -> void:
	_field = field


# The odds of keeping the puck along rolled move `m` of `roll` from `from`,
# against the defence at the move's start `opps` (moving at the field's
# velocities). A carrier who protects the puck holds it where it is kept best:
# presented while that carry is sure, else the better of presented and
# shielded, the whole move one way.
func along(ctx: RoleContext, roll: AICarryRollout, m: int, from: Vector3,
		opps: Array[Vector3], reach: int = AICarryRollout.SAMPLES) -> float:
	shielded = false
	presented = _along(ctx, roll, m, from, opps, reach, 0.0)
	presented_strip_point = strip_point
	if presented >= 1.0 or not ctx.protects_the_puck:
		return presented
	shielded = true
	var behind_body: float = _along(ctx, roll, m, from, opps, reach, presented)
	if behind_body > presented:
		return behind_body
	present()
	return presented


# Takes the last read back to the presented carry's.
func present() -> void:
	shielded = false
	strip_point = presented_strip_point


# The shielded hold's offset off the carrier's body as he stands.
func shield_offset(ctx: RoleContext) -> Vector3:
	return shield_puck(ctx.self_pos, ctx.attacking_goal_pos, _field.opponents,
			_field.opponent_vels, 0.0) - ctx.self_pos


# Where a body at `body` holds the puck to shield it from the nearest of `opps`,
# each carried on `t` at its velocity: the carry-handle swung off the presented
# line away from him, no further than the protect aim swings and inside the
# goal line and the boards as the carry cursor holds it.
static func shield_puck(body: Vector3, goal: Vector3, opps: Array[Vector3],
		vels: Array[Vector3], t: float) -> Vector3:
	var in_front: Vector3 = AICarrierField.puck_pos_at(body, goal)
	var forward := Vector2(in_front.x - body.x, in_front.z - body.z)
	var away := Vector2.ZERO
	var nearest_sq: float = INF
	for i: int in opps.size():
		var o: Vector3 = AITrajectory.predict_at(opps[i], vels[i], t)
		var off := Vector2(body.x - o.x, body.z - o.z)
		if off.length_squared() < nearest_sq:
			nearest_sq = off.length_squared()
			away = off
	if forward.length_squared() < 0.0001 or away.length_squared() < 0.0001:
		return in_front
	var max_turn: float = deg_to_rad(AIBotMechanics.CARRY_PROTECT_MAX_TURN_DEG)
	var held: Vector2 = forward.rotated(clampf(forward.angle_to(away), -max_turn, max_turn))
	var z: float = body.z + held.y
	var goal_side: float = signf(goal.z)
	var deepest_z: float = goal.z - goal_side * AIStationSearch.GOAL_LINE_BUFFER_M
	if (z - deepest_z) * goal_side > 0.0:
		z = deepest_z
	var on_ice: Vector2 = GameRules.clamp_to_rink_inner(Vector2(body.x + held.x, z),
			AIBotMechanics.CARRY_BLADE_WALL_MARGIN_M)
	return Vector3(on_ice.x, body.y, on_ice.y)


# carry_safety's regimes on each leg of the skated path: the meeting band
# against the defence at the leg's start, a moving puck at every interior
# sample, a dwelling one with the arrival lunge at the end, each sample read at
# its own time into the move. The path starts at the presented puck either way:
# a shield is swung to, not started from. Leaves where the earliest uncertain
# leg strips it in strip_point. A read down to `at_most` is no better than one
# the caller already has, and ends there.
func _along(ctx: RoleContext, roll: AICarryRollout, m: int, from: Vector3,
		opps: Array[Vector3], reach: int, at_most: float) -> float:
	var goal: Vector3 = ctx.attacking_goal_pos
	var prev: Vector3 = AICarrierField.puck_pos_at(from, goal)
	var t_prev: float = 0.0
	var keep: float = 1.0
	strip_point = Vector3.INF
	for k: int in reach:
		var t: float = AICarryRollout.HORIZON_S * float(k + 1) / AICarryRollout.SAMPLES
		var body: Vector3 = roll.sample(m, k)
		var p: Vector3 = shield_puck(body, goal, opps, _field.opponent_vels, t) if shielded \
				else AICarrierField.puck_pos_at(body, goal)
		var leg_t: float = t - t_prev
		var leg := Vector2(p.x - prev.x, p.z - prev.z)
		var leg_len: float = leg.length()
		var dir: Vector2 = leg / leg_len if leg_len > 0.001 else Vector2.ZERO
		var leg_opps: Array[Vector3] = opps
		if t_prev > 0.0:
			_scratch_opponents_cont.clear()
			for i: int in opps.size():
				_scratch_opponents_cont.append(AITrajectory.predict_at(opps[i],
						_field.opponent_vels[i], t_prev))
			leg_opps = _scratch_opponents_cont
		var piece: float = AICarrySpace.carry_crossing_keep(prev, p, leg_t, leg_opps,
				_field.opponent_vels, _field.opponent_caps)
		var last: bool = k == reach - 1
		var c: float = AICarrySpace.reach_clearance(p, t, opps,
				_field.opponent_vels, _field.opponent_caps,
				minf(t, AICarrySpace.CARRY_LUNGE_WINDOW_S) if last else -1.0,
				dir, leg_len / leg_t)
		piece = minf(piece, AICarrySpace.clearance_to_safety(c) if last
				else AICarrySpace.transit_clearance_to_safety(c))
		if piece < 1.0 and not strip_point.is_finite():
			strip_point = AICarrySpace.carry_strip_point(prev, p, leg_t, leg_opps,
					_field.opponent_vels, _field.opponent_caps, true)
		keep = minf(keep, piece)
		if keep <= at_most:
			return keep
		prev = p
		t_prev = t
	return keep
