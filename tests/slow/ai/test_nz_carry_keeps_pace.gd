extends GutTest

# A carrier leaving his own blue line at pace, one defender gapping up ahead and
# a path to the line, carries the puck in without pulling up.
#
# Real bot against real bot (duel_harness). Each run must cross the attacking
# blue line inside the window, keep the puck, and never bleed below half the
# pace it started with. Two reads made the carrier stall short of the line: his
# rolled move flipped between near-equal cuts every re-plan, each turn spending
# the speed neither priced; and the defence he priced was carried on at its
# retreat, so every delay of the entry read as a blue line the defender had
# left, and pulling up to wait for it won.
#
# The path is the premise. A defender who keeps pace with him across the ice
# (square at a mid gap, or close and off his line) angles him into the wall
# short of the line: that is the defence playing it right, and the carrier alone
# has no entry to take. There he is held only to not being stripped: the puck
# stays his, or leaves by his own release, the dump-in.

const Duel := preload("res://tests/unit/ai/duel_harness.gd")
const DT: float = preload("res://Scripts/game/constants.gd").TICK_DURATION
const CARRIER := 1
const DEFENDER := 201
const START_Z: float = 8.0
const PACE_M_S: float = 7.5
const ENTRY_PAST_LINE_M: float = 1.0
# The trip to the line at the slowest pace the carry may bleed to: a defender
# holding the line turns him across the ice first, and a carrier who works
# round him without pulling up is still inside it.
const WINDOW_S: float = (START_Z + GameRules.BLUE_LINE_Z + ENTRY_PAST_LINE_M) \
		/ (0.5 * PACE_M_S)


func _carry(gap: float, offset_x: float) -> Dictionary:
	var duel := Duel.new()
	duel.add_skater(CARRIER, 0, Vector3(-1.0, 0, START_Z), null, Vector3(0, 0, -PACE_M_S))
	duel.add_skater(DEFENDER, 1, Vector3(-1.0 + offset_x, 0, START_Z - gap),
			null, Vector3(0, 0, -2.0))
	duel.start(CARRIER)
	var out := {"entered": false, "lost": false, "min_speed": INF, "t": WINDOW_S}
	for t: int in int(WINDOW_S / DT):
		duel.step()
		if duel.carrier_id != CARRIER:
			out["lost"] = duel.loose_released_by != CARRIER
			out["t"] = t * DT
			return out
		var s: Object = duel._skater(CARRIER)
		out["min_speed"] = minf(out["min_speed"], Vector2(s.vel.x, s.vel.z).length())
		if duel.puck_pos.z < -GameRules.BLUE_LINE_Z - ENTRY_PAST_LINE_M:
			out["entered"] = true
			out["t"] = t * DT
			return out
	return out


func _assert_carries_in(gap: float, offset_x: float) -> void:
	var label: String = "gap %.0f m, defender %.1f m across" % [gap, offset_x]
	var r: Dictionary = _carry(gap, offset_x)
	gut.p("%s: entered %s, lost %s at %.2f s, slowest %.1f m/s" % [
			label, r["entered"], r["lost"], r["t"], r["min_speed"]])
	assert_false(r["lost"], "%s: he keeps the puck" % label)
	assert_true(r["entered"], "%s: he carries it in inside %.1f s" % [label, WINDOW_S])
	assert_gt(r["min_speed"], 0.5 * PACE_M_S, "%s: he does not pull up" % label)


func test_defender_square_with_a_long_gap() -> void:
	_assert_carries_in(13.0, 0.0)


func _assert_is_not_stripped(gap: float, offset_x: float) -> void:
	var r: Dictionary = _carry(gap, offset_x)
	gut.p("gap %.0f m, defender %.1f m across: entered %s, lost %s at %.2f s, slowest %.1f m/s" % [
			gap, offset_x, r["entered"], r["lost"], r["t"], r["min_speed"]])
	assert_false(r["lost"], "angled to the wall, he is not stripped")


func test_defender_square_with_a_mid_gap_angles_him_off() -> void:
	_assert_is_not_stripped(10.0, 0.0)


func test_defender_off_his_line_close_angles_him_off() -> void:
	_assert_is_not_stripped(7.0, 2.5)


func test_defender_off_his_line_far() -> void:
	_assert_carries_in(13.0, 2.5)
