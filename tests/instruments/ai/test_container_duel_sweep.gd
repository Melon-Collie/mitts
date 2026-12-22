extends GutTest

# ── What does a carrier do against a lone container in open ice? ─────────────
# test_bot_duels' container duel (a carrier driving at the net, a lone defender
# stepping up between them, real bot against real bot in duel_harness) swept
# over the carrier's lane, the defender's offset off it and the gap between
# them. Per start, what the carrier made of it: a shot from the slot, a release
# from anywhere else, the puck still on his stick (and where), or stripped (and
# where). Whether he keeps the puck turns on a centimetre of where he started,
# and with no teammate there is no right play to hold him to, so this is read
# by a person across the arrangement and nothing is pinned on it.

const DuelHarness := preload("res://tests/unit/ai/duel_harness.gd")
const CARRIER := 101
const DEFENDER := 201
const WINDOW_S: float = 6.0
const LANES_M: Array[float] = [-3.0, 0.0, 3.0]
const OFFSETS_M: Array[float] = [-1.5, 0.0, 1.5]
const GAPS_M: Array[float] = [7.0, 8.0, 10.0]
const GOAL_Z: float = -GameRules.GOAL_LINE_Z
const SLOT_DEPTH_M: float = 10.0
const SLOT_HALF_WIDTH_M: float = 4.0


func _in_slot(at: Vector3) -> bool:
	return absf(at.x) <= SLOT_HALF_WIDTH_M and at.z - GOAL_Z <= SLOT_DEPTH_M \
			and at.z > GOAL_Z


func test_report_container_duels() -> void:
	var slot_shots: int = 0
	var other_releases: int = 0
	var carrying: int = 0
	var stripped: int = 0
	var lines: PackedStringArray = []
	for lane: float in LANES_M:
		for off: float in OFFSETS_M:
			for gap: float in GAPS_M:
				var duel: RefCounted = DuelHarness.new()
				duel.add_skater(CARRIER, 0, Vector3(lane, 0, -6.0), null, Vector3(0, 0, -7.0))
				duel.add_skater(DEFENDER, 1, Vector3(lane + off, 0, -6.0 - gap), null,
						Vector3(0, 0, 4.0))
				duel.start(CARRIER)
				var outcome: String = ""
				for i: int in int(WINDOW_S / DuelHarness.DT):
					duel.step()
					var t: float = i * DuelHarness.DT
					if duel.releases.size() > 0 and duel.releases[0]["peer"] == CARRIER:
						var from: Vector3 = duel.releases[0]["pos"]
						if _in_slot(from):
							slot_shots += 1
							outcome = "released from the slot"
						else:
							other_releases += 1
							outcome = "released from outside it"
						outcome += " at %.1f s, %.1f m out, %.1f m off centre" % [
								t, from.z - GOAL_Z, from.x]
						break
					if duel.carrier() != CARRIER:
						stripped += 1
						outcome = "stripped at %.1f s, %.1f m out, %.1f m off centre" % [
								t, duel.puck_pos.z - GOAL_Z, duel.puck_pos.x]
						break
				if outcome == "":
					carrying += 1
					var at: Vector3 = duel.skater_pos(CARRIER)
					outcome = "still carrying, %.1f m out, %.1f m off centre" % [
							at.z - GOAL_Z, at.x]
				lines.append("lane %+.0f, defender %+.1f off it, gap %.0f: %s" % [
						lane, off, gap, outcome])
	gut.p("container duels, %d starts: %d released from the slot, %d from outside it, "
			% [lines.size(), slot_shots, other_releases]
			+ "%d still carrying at %.0f s, %d stripped" % [carrying, WINDOW_S, stripped])
	for line: String in lines:
		gut.p("  " + line)
	assert_true(true)
