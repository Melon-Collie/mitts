class_name AICarrierRolledKeep
extends RefCounted

# The odds of keeping the puck along a rolled move: AICarrierCarrySearch's read
# of every move it prices.

# A swing to a hold further off the presented line than this is read through
# the hold half way round as well: the blade goes round the front of the body,
# not through it.
const SWING_STEP_RAD: float = PI / 4.0 + 0.01

# The holds a shielded carry is read at: the carry-handle swung off the
# presented line by each share of the protect aim's swing, to either side, the
# least swing first.
const HOLD_SHARES: Array[float] = [0.5, -0.5, 1.0, -1.0]

# Where the last read strips the puck (INF when it keeps it).
var strip_point: Vector3 = Vector3.INF
# The last read's hold: the carry-handle's swing off the presented line, in
# radians (0 presented).
var hold_turn: float = 0.0
# The last read's odds with the puck presented, and where that carry strips it.
var presented: float = 1.0
var presented_strip_point: Vector3 = Vector3.INF

var _field: AICarrierField
# When the move being read sets off, s from now: a second step's is the first's
# horizon.
var _t_from: float = 0.0


func _init(field: AICarrierField) -> void:
	_field = field


# The odds of keeping the puck along rolled move `m` of `roll` from `from`,
# against the defence at the move's start `opps` (moving at the field's
# velocities), the move setting off `t_from` from now. A carrier who protects the puck holds it where it is kept best,
# the whole move at one hold: presented while that carry is sure, else the
# best of presented and each shielded hold, the lesser swing on a tie.
func along(ctx: RoleContext, roll: AICarryRollout, m: int, from: Vector3,
		opps: Array[Vector3], reach: int = AICarryRollout.SAMPLES,
		t_from: float = 0.0) -> float:
	_t_from = t_from
	hold_turn = 0.0
	presented = _along(ctx, roll, m, from, opps, reach, 0.0)
	presented_strip_point = strip_point
	if presented >= 1.0 or not ctx.protects_the_puck:
		return presented
	var best: float = presented
	var best_turn: float = 0.0
	var best_strip: Vector3 = presented_strip_point
	var max_turn: float = deg_to_rad(AIBotMechanics.CARRY_PROTECT_MAX_TURN_DEG)
	for share: float in HOLD_SHARES:
		hold_turn = share * max_turn
		var kept: float = _along(ctx, roll, m, from, opps, reach, best)
		if kept > best:
			best = kept
			best_turn = hold_turn
			best_strip = strip_point
			if best >= 1.0:
				break
	hold_turn = best_turn
	strip_point = best_strip
	return best


# Takes the last read back to the presented carry's.
func present() -> void:
	hold_turn = 0.0
	strip_point = presented_strip_point


# Where a body at `body` holds the puck at `turn`: the carry-handle swung that
# far off the presented line, inside the goal line and the boards as the carry
# cursor holds it.
static func hold_puck(body: Vector3, goal: Vector3, turn: float) -> Vector3:
	var in_front: Vector3 = AICarrierField.puck_pos_at(body, goal)
	if turn == 0.0:
		return in_front
	var held: Vector2 = Vector2(in_front.x - body.x, in_front.z - body.z).rotated(turn)
	var z: float = body.z + held.y
	var goal_side: float = signf(goal.z)
	var deepest_z: float = goal.z - goal_side * AIStationSearch.GOAL_LINE_BUFFER_M
	if (z - deepest_z) * goal_side > 0.0:
		z = deepest_z
	var on_ice: Vector2 = GameRules.clamp_to_rink_inner(Vector2(body.x + held.x, z),
			AIBotMechanics.CARRY_BLADE_WALL_MARGIN_M)
	return Vector3(on_ice.x, body.y, on_ice.y)


# carry_safety's regimes on each leg of the skated path: the meeting band
# against the defence where it is on the leg he is on, a moving puck at every
# interior sample and the middle of every later leg, a dwelling one with the
# arrival lunge at the end, each read at its own time from now, the puck at
# hold_turn. The path starts at the
# presented puck and swings to the hold over its first leg. Leaves where the
# earliest uncertain leg strips it in strip_point. A read down to `at_most` is
# no better than one the caller already has, and ends there.
func _along(ctx: RoleContext, roll: AICarryRollout, m: int, from: Vector3,
		opps: Array[Vector3], reach: int, at_most: float) -> float:
	var goal: Vector3 = ctx.attacking_goal_pos
	var prev: Vector3 = AICarrierField.puck_pos_at(from, goal)
	var t_prev: float = 0.0
	var keep: float = 1.0
	strip_point = Vector3.INF
	# What a defender reaches of a sample is read from where he is now, over all
	# the time until the puck is there: a step that sets off later never starts
	# him from where his present velocity would have carried him.
	var reach_opps: Array[Vector3] = opps if _t_from == 0.0 else _field.opponents
	for k: int in reach:
		var t: float = AICarryRollout.HORIZON_S * float(k + 1) / AICarryRollout.SAMPLES
		var body: Vector3 = roll.sample(m, k)
		var p: Vector3 = hold_puck(body, goal, hold_turn)
		if k == 0 and absf(hold_turn) > SWING_STEP_RAD:
			var half_way: Vector3 = hold_puck((from + body) * 0.5, goal,
					hold_turn * 0.5)
			var swing: float = AICarrySpace.carry_crossing_keep(prev, half_way, t * 0.5, opps,
					_field.opponent_vels, _field.opponent_caps)
			var round_front := Vector2(half_way.x - prev.x, half_way.z - prev.z)
			var swung_m: float = round_front.length()
			swing = minf(swing, AICarrySpace.transit_clearance_to_safety(
					AICarrySpace.reach_clearance(half_way, _t_from + t * 0.5, reach_opps,
							_field.opponent_vels, _field.opponent_caps, -1.0,
							round_front / swung_m if swung_m > 0.001 else Vector2.ZERO,
							swung_m / (t * 0.5))))
			if swing < 1.0:
				strip_point = AICarrySpace.carry_strip_point(prev, half_way, t * 0.5, opps,
						_field.opponent_vels, _field.opponent_caps, true)
			keep = swing
			if keep <= at_most:
				return keep
			prev = half_way
			t_prev = t * 0.5
		var leg_t: float = t - t_prev
		var leg := Vector2(p.x - prev.x, p.z - prev.z)
		var leg_len: float = leg.length()
		var dir: Vector2 = leg / leg_len if leg_len > 0.001 else Vector2.ZERO
		var last: bool = k == reach - 1
		var c: float = AICarrySpace.reach_clearance(p, _t_from + t, reach_opps,
				_field.opponent_vels, _field.opponent_caps,
				minf(t, AICarrySpace.CARRY_LUNGE_WINDOW_S) if last else -1.0,
				dir, leg_len / leg_t)
		var piece: float = AICarrySpace.clearance_to_safety(c) if last \
				else AICarrySpace.transit_clearance_to_safety(c)
		var struck: Vector3 = p
		if t_prev == 0.0 and _t_from == 0.0:
			# The leg he is on meets the defence where it is.
			var met: float = AICarrySpace.carry_crossing_keep(prev, p, leg_t, opps,
					_field.opponent_vels, _field.opponent_caps)
			if met < piece:
				piece = met
				struck = AICarrySpace.carry_strip_point(prev, p, leg_t, opps,
						_field.opponent_vels, _field.opponent_caps, true)
		else:
			# A later leg's inside is read as its ends are: by who reaches it.
			var mid: Vector3 = prev.lerp(p, 0.5)
			var through: float = AICarrySpace.transit_clearance_to_safety(
					AICarrySpace.reach_clearance(mid, _t_from + (t_prev + t) * 0.5, reach_opps,
							_field.opponent_vels, _field.opponent_caps, -1.0, dir,
							leg_len / leg_t))
			if through < piece:
				piece = through
				struck = mid
		if piece < 1.0 and not strip_point.is_finite():
			strip_point = struck
		keep = minf(keep, piece)
		if keep <= at_most:
			return keep
		prev = p
		t_prev = t
	return keep
