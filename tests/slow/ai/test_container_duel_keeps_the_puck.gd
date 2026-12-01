extends GutTest

# test_bot_duels' container duel (a carrier driving at the net, a lone
# defender stepping up between them) over a family of starts a hair apart:
# whether the carrier still has the puck six seconds in turns on a centimetre
# of where he started, on main as on any branch, so one run of it is a coin a
# machine's last float bits can flip. Over the family the duel must resolve
# almost always and keep the puck most of the time.
#
# Measured (native and GDScript alike, the paths being held to each other):
# before the board brake reached the duel harness, 12 of 15 resolved and 12
# kept the puck; with it, 15 resolved and 11 kept. A carry that walks the
# carrier into the corner keeps it far less often: the coast move that was
# backed out (#997) kept it in 8 of 15, and this fails on it.

const DuelHarness := preload("res://tests/unit/ai/duel_harness.gd")
const CARRIER := 101
const DEFENDER := 201
const WINDOW_S: float = 6.0
const NUDGES_X_M: Array[float] = [-0.02, -0.01, 0.0, 0.01, 0.02]
const NUDGES_V_M_S: Array[float] = [-0.01, 0.0, 0.01]
const MIN_RESOLVED: int = 12
const MIN_KEPT: int = 10


func test_the_carrier_beats_the_container_and_keeps_the_puck() -> void:
	var runs: int = 0
	var resolved: int = 0
	var kept: int = 0
	for dx: float in NUDGES_X_M:
		for dv: float in NUDGES_V_M_S:
			var duel: RefCounted = DuelHarness.new()
			duel.add_skater(CARRIER, 0, Vector3(dx, 0, -6.0), null, Vector3(0, 0, -7.0 - dv))
			duel.add_skater(DEFENDER, 1, Vector3(0, 0, -14.0), null, Vector3(0, 0, 4.0))
			duel.start(CARRIER)
			var got_past: bool = false
			for _i: int in int(WINDOW_S / DuelHarness.DT):
				duel.step()
				if duel.puck_pos.z < -14.0 \
						and (duel.carrier() == CARRIER or duel.releases.size() > 0):
					got_past = true
			runs += 1
			if got_past:
				resolved += 1
			if duel.carrier() == CARRIER or duel.releases.size() > 0:
				kept += 1
	gut.p("container duel over %d starts: %d resolved, %d kept the puck" % [runs, resolved, kept])
	assert_gte(resolved, MIN_RESOLVED, "the duel resolves from almost every start")
	assert_gte(kept, MIN_KEPT, "the carrier keeps the puck from most starts")
