extends GutTest

# ── What a defender caught standing holds on a rush by our blue line ─────────
# One hard bot standing in the neutral zone, a scripted carrier (blind to him,
# on the real stride) coming from `runway` metres up the ice. The retreat is
# judged where it is coached: the gap, the pace and the side he is on as the
# carrier crosses our line, and whether he is still goal-side at the house gate.
#
# The table is a snapshot: a change to the retreat moves rows, and the diff says
# which starts and by how much. The assertions are the properties any retreat
# has to keep.

const Race := preload("res://tests/slow/ai/retreat_race.gd")
const Snapshot := preload("res://tests/snapshot.gd")
const SNAPSHOT_PATH := "res://tests/slow/ai/snapshots/rush_gap_at_the_line.txt"

const DEFENDER_Z: float = 4.0
const SECS: float = 8.0
const SPEEDS: Array[float] = [6.0, 7.5, 9.0]
const RUNWAYS_M: Array[float] = [10.0, 16.0, 24.0]
# [carrier x, defender x]: head on, the carrier a lane outside him, both wide.
const LANES: Array = [[0.0, 0.0], [-8.0, -3.0], [8.0, 8.0]]
# The runway from which a standing defender has the time to build the
# carrier's pace: the longest staged.
const FULL_RUNWAY_M: float = 24.0
# Seconds of two bodies skating differ by millimetres between machines; a row
# that moves by more than this is the retreat changing.
const ROW_TOLERANCE: float = 0.02


func _rush(speed: float, runway: float, lane: Array) -> RefCounted:
	var start := Vector3(lane[0], 0.0, DEFENDER_Z + runway)
	var path: Array[Vector3] = [start, Race.NET]
	return Race.run(path, speed, speed, SECS, Vector3(lane[1], 0.0, DEFENDER_Z))


func test_the_gap_a_standing_defender_holds_at_our_line() -> void:
	var snap := Snapshot.new(SNAPSHOT_PATH, ROW_TOLERANCE)
	for speed: float in SPEEDS:
		for runway: float in RUNWAYS_M:
			for lane: Array in LANES:
				var r: RefCounted = _rush(speed, runway, lane)
				var key: String = "v%.1f runway %.0f c%+.0f d%+.0f" % [
						speed, runway, lane[0], lane[1]]
				if not r.crossed_line:
					snap.record(key, "held short of our line")
					continue
				snap.record(key + " gap m", r.gap_at_line)
				snap.record(key + " goal-side m", r.margin_at_line)
				snap.record(key + " pace share", r.pace_share_at_line)
				snap.record(key + " turned", r.turned_at_line)
				snap.record(key + " at the gate",
						"held" if r.held else "%.4f" % r.margin_at_gate)
				if runway < FULL_RUNWAY_M:
					continue
				assert_gt(r.margin_at_line, 0.0,
						"%s: with a full runway he is goal-side at our line" % key)
				assert_gt(r.pace_share_at_line, 0.0,
						"%s: and skating back with the carrier, not standing" % key)
				assert_true(r.held or r.margin_at_gate > 0.0,
						"%s: and still goal-side at the house gate" % key)
	snap.verify(self)
