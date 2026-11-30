extends GutTest

# ── Does a carrier beat a lone container, and keep the puck? ─────────────────
# test_bot_duels' container duel (a carrier driving at the net, a lone defender
# stepping up between them, real bot against real bot in duel_harness) swept
# over the carrier's lane, the defender's offset off it and the gap between
# them, so a change to the carry is read across the arrangement rather than off
# one scripted six seconds. Per start: did the puck get past the container's
# starting line in the carrier's hands (resolved), did he keep it to the end, and
# when he lost it, where and how. Reported, not pinned.

const DuelHarness := preload("res://tests/unit/ai/duel_harness.gd")
const CARRIER := 101
const DEFENDER := 201
const WINDOW_S: float = 6.0
const LANES_M: Array[float] = [-3.0, 0.0, 3.0]
const OFFSETS_M: Array[float] = [-1.5, 0.0, 1.5]
const GAPS_M: Array[float] = [7.0, 8.0, 10.0]


func test_report_container_duels() -> void:
	var runs: int = 0
	var resolved: int = 0
	var kept: int = 0
	var lost_at: PackedStringArray = []
	for lane: float in LANES_M:
		for off: float in OFFSETS_M:
			for gap: float in GAPS_M:
				var duel: RefCounted = DuelHarness.new()
				duel.add_skater(CARRIER, 0, Vector3(lane, 0, -6.0), null, Vector3(0, 0, -7.0))
				var line_z: float = -6.0 - gap
				duel.add_skater(DEFENDER, 1, Vector3(lane + off, 0, line_z), null,
						Vector3(0, 0, 4.0))
				duel.start(CARRIER)
				var got_past: bool = false
				var lost_t: float = -1.0
				var lost_pos := Vector3.INF
				for i: int in int(WINDOW_S / DuelHarness.DT):
					duel.step()
					if duel.puck_pos.z < line_z \
							and (duel.carrier() == CARRIER or duel.releases.size() > 0):
						got_past = true
					if lost_t < 0.0 and duel.carrier() != CARRIER and duel.releases.size() == 0:
						lost_t = i * DuelHarness.DT
						lost_pos = duel.puck_pos
				runs += 1
				if got_past:
					resolved += 1
				var keeps: bool = duel.carrier() == CARRIER or duel.releases.size() > 0
				if keeps:
					kept += 1
				elif lost_t >= 0.0:
					lost_at.append("lane %.0f off %.1f gap %.0f: lost at %.2f s (%.1f, %.1f) strips %d lifts %d" % [
							lane, off, gap, lost_t, lost_pos.x, lost_pos.z, duel.hit_strips, duel.lifts])
				else:
					lost_at.append("lane %.0f off %.1f gap %.0f: lost after a release" % [lane, off, gap])
	gut.p("container duels: %d runs, %d resolved, %d kept the puck (or released it)" % [
			runs, resolved, kept])
	for line: String in lost_at:
		gut.p("  " + line)
	assert_gt(runs, 0)
