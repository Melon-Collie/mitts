extends RefCounted

# ── One defender against a carrier who skates a fixed line ───────────────────
# The carrier is the duel harness's scripted attacker on the real stride,
# strippable, and blind to the defender: what a run measures is the defender
# alone, and it does not move when the attack learns something. `time_to_gate`
# skates the same line with nobody on it, which is the clock a best-retreat
# bound is priced against.
#
# WHAT IT DOES NOT MODEL: a carrier who reads the defender. A deke, a cut made
# because of where the defender stands, is the bot sweeps' to show
# (tests/instruments/ai/test_rush_defence_sweep.gd).

const Duel := preload("res://tests/unit/ai/duel_harness.gd")

const DT: float = preload("res://Scripts/game/constants.gd").TICK_DURATION
const CARRIER: int = 1
const DEFENDER: int = 2
const NET := Vector3(0.0, 0.0, -GameRules.GOAL_LINE_Z)

# The puck taken off him before the gate.
var held: bool = false
# Where and when the carrier crossed the gate (held: unset).
var gate_pos: Vector3 = Vector3.ZERO
var gate_time: float = INF
# How far goal-side of the carrier the defender was as he crossed it, along the
# carrier's line to the net (held: INF), and the least of that over every tick
# the carrier spent inside the blue line.
var margin_at_gate: float = INF
var worst_inside: float = INF
# As the carrier crossed our blue line (never: unset): the ice between the two,
# how far goal-side the defender was, his pace toward our net as a share of the
# carrier's, and whether he had turned to skate.
var crossed_line: bool = false
var gap_at_line: float = INF
var margin_at_line: float = INF
var pace_share_at_line: float = 0.0
var turned_at_line: bool = false


static func gate_z() -> float:
	return -(GameRules.GOAL_LINE_Z - AIZoneCoverage.HOUSE_TOP_DEPTH_M)


static func goal_side(carrier: Vector3, defender: Vector3) -> float:
	return (defender - carrier).dot((NET - carrier).normalized())


# The carrier down `path` from `speed`, striding up to `top_speed`; the
# defender (a hard bot) at `d_pos` moving at `d_vel`, facing `d_facing`. No
# defender when `d_pos` is not finite.
static func run(path: Array[Vector3], speed: float, top_speed: float, secs: float,
		d_pos: Vector3 = Vector3.INF, d_vel: Vector3 = Vector3.ZERO,
		d_facing: Vector2 = Vector2(0.0, 1.0)) -> RefCounted:
	var out: RefCounted = new()
	var duel := Duel.new()
	duel.add_scripted_attacker(CARRIER, 0, path, top_speed)
	var car: Object = duel._skater(CARRIER)
	car.script_skates = true
	car.script_strippable = true
	car.vel = (path[1] - path[0]).normalized() * speed
	var defended: bool = d_pos.is_finite()
	if defended:
		duel.add_skater(DEFENDER, 1, d_pos, BotSkillProfile.hard(), d_vel)
	duel.start(CARRIER)
	if defended:
		duel._skater(DEFENDER).facing = d_facing
	for t: int in int(secs / DT):
		duel.step()
		if duel.strips > 0 or duel.carrier_id != CARRIER:
			out.held = true
			return out
		var margin: float = INF
		if defended:
			margin = goal_side(car.pos, duel._skater(DEFENDER).pos)
			if car.pos.z < -GameRules.BLUE_LINE_Z:
				out.worst_inside = minf(out.worst_inside, margin)
				if not out.crossed_line:
					out._read_the_line(car, duel._skater(DEFENDER), margin)
		if car.pos.z <= gate_z():
			out.gate_pos = car.pos
			out.gate_time = float(t + 1) * DT
			out.margin_at_gate = margin
			return out
	out.held = true
	return out


func _read_the_line(car: Object, def: Object, margin: float) -> void:
	crossed_line = true
	gap_at_line = car.pos.distance_to(def.pos)
	margin_at_line = margin
	pace_share_at_line = def.vel.z / minf(car.vel.z, -0.01)
	turned_at_line = def.facing.y < 0.0
