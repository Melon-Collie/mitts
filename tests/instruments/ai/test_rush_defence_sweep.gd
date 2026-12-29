extends GutTest

# ── One defender against a bot carrier on the rush ───────────────────────────
# The starts test_speed_rush_defence and test_nz_turnover_recovery stage, with a
# hard bot carrying instead of their scripted carrier: what the defender makes
# of a carrier who reads him. Both sides are the decision stack, so a count here
# moves whenever either gets better; it is for reading, not for holding.
#
# WHAT THE HARNESS DOES NOT MODEL: board pins and body collisions. A carrier is
# stopped only by a strip or a check.

const Duel := preload("res://tests/unit/ai/duel_harness.gd")
const Race := preload("res://tests/slow/ai/retreat_race.gd")

const DT: float = preload("res://Scripts/game/constants.gd").TICK_DURATION


# One rush to the house gate. Returns "held" for a strip or a carrier who never
# got there, else how far goal-side the defender was at his worst while the
# carrier was inside the blue line and as he crossed the gate.
func _rush(c_pos: Vector3, c_speed: float, d_pos: Vector3, d_vel: Vector3,
		secs: float) -> String:
	var duel := Duel.new()
	duel.add_skater(1, 0, c_pos, BotSkillProfile.hard(), Vector3(0.0, 0.0, -c_speed))
	duel.add_skater(2, 1, d_pos, BotSkillProfile.hard(), d_vel)
	duel.start(1)
	duel._skater(1).facing = Vector2(0.0, -1.0)
	duel._skater(2).facing = Vector2(0.0, 1.0)
	var worst: float = INF
	for _t: int in int(secs / DT):
		duel.step()
		if duel.strips > 0 or duel.carrier_id != 1:
			return "    held   "
		var car: Object = duel._skater(1)
		var margin: float = Race.goal_side(car.pos, duel._skater(2).pos)
		if car.pos.z < -GameRules.BLUE_LINE_Z:
			worst = minf(worst, margin)
		if car.pos.z <= Race.gate_z():
			return "%+5.1f/%+5.1f" % [worst, margin]
	return "    held   "


func test_report_a_carrier_at_speed_against_a_defender_with_a_start() -> void:
	gut.p("worst inside the line / at the gate, m goal-side (+) of the carrier")
	for speed: float in [7.5, 9.0]:
		for depth: float in [6.0, 9.0, 12.0, 15.0]:
			var row: String = "  v%.1f %4.1f m :" % [speed, depth]
			for lane: Array in [[0.0, 0.0], [-8.0, -3.0], [8.0, 3.0], [-8.0, -8.0], [8.0, 8.0]]:
				row += "  c%+2.0f/d%+2.0f %s" % [lane[0], lane[1], _rush(
						Vector3(lane[0], 0.0, 8.0), speed, Vector3(lane[1], 0.0, 8.0 - depth),
						Vector3.ZERO, 5.0)]
			gut.p(row)
	assert_true(true)


func test_report_a_defender_caught_flat_at_a_turnover() -> void:
	gut.p("worst inside the line / at the gate, m goal-side (+) of the carrier")
	for speed: float in [3.0, 6.0]:
		for depth: float in [12.0, 8.0, 5.0, 3.0]:
			var row: String = "  carrier %.0f m/s, %2.0f m goal-side :" % [speed, depth]
			for up: float in [0.0, 3.0]:
				for x: float in [0.0, 2.0, 4.0]:
					row += "  up%.0f x%.0f %s" % [up, x, _rush(Vector3(0.0, 0.0, 3.0), speed,
							Vector3(x, 0.0, 3.0 - depth), Vector3(0.0, 0.0, up), 4.0)]
			gut.p(row)
	assert_true(true)


# The gap as the carrier crosses our line and at the tops of the circles: metres
# between the two, how far goal-side the defender is, and whether he has turned
# to skate (T) or faces the play (F).
func _gap_at_the_line(c_pos: Vector3, c_speed: float, d_pos: Vector3) -> String:
	var duel := Duel.new()
	duel.add_skater(1, 0, c_pos, BotSkillProfile.hard(), Vector3(0.0, 0.0, -c_speed))
	duel.add_skater(2, 1, d_pos, BotSkillProfile.hard(), Vector3.ZERO)
	duel.start(1)
	duel._skater(1).facing = Vector2(0.0, -1.0)
	duel._skater(2).facing = Vector2(0.0, 1.0)
	var out: String = ""
	var marks: Array[float] = [-GameRules.BLUE_LINE_Z, -GameRules.BLUE_LINE_Z - 7.0]
	var next: int = 0
	for _t: int in int(8.0 / DT):
		duel.step()
		if duel.strips > 0 or duel.carrier_id != 1:
			return out + " strip"
		var car: Object = duel._skater(1)
		var def: Object = duel._skater(2)
		if car.pos.z <= marks[next]:
			out += " %4.1f/%+5.1f%s" % [car.pos.distance_to(def.pos),
					Race.goal_side(car.pos, def.pos), "T" if def.facing.y < 0.0 else "F"]
			next += 1
			if next == marks.size():
				return out
	return out + " stall"


func test_report_the_gap_held_at_our_line() -> void:
	gut.p("gap m / goal-side m, facing: at our line, then 7 m inside it")
	for speed: float in [6.0, 7.5, 9.0]:
		for runway: float in [10.0, 16.0, 24.0]:
			var row: String = "  v%.1f %2.0f m runway :" % [speed, runway]
			for lane: Array in [[0.0, 0.0], [-8.0, -3.0], [8.0, 8.0]]:
				row += "  c%+2.0f/d%+2.0f%s" % [lane[0], lane[1], _gap_at_the_line(
						Vector3(lane[0], 0.0, 4.0 + runway), speed, Vector3(lane[1], 0.0, 4.0))]
			gut.p(row)
	assert_true(true)
