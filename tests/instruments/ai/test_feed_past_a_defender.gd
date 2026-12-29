extends GutTest

# ── Does the lane read say what a live defender does to a pass? ──────────────
# A flat feed forced down a lane up the ice past one live bot defender standing
# beside it, over lane length, his body's distance off the lane and the feed's
# pace, under both role schemes: who ends up with the puck, against what the
# carrier's lane read (AIPuckLane.lane_clear, his stick where he holds it at
# the release) says of the same feed. Reported, not pinned.

const Duel := preload("res://tests/unit/ai/duel_harness.gd")
const PASSER := 101
const MATE := 102
const DEFENDER := 201
const WINDOW_S: float = 2.5
const STARTS_X: Array[float] = [-0.04, -0.02, 0.0, 0.02, 0.04]
# Lane length, and how far down it the defender stands.
const LANES_M: Array[Vector2] = [Vector2(21.0, 6.5), Vector2(12.0, 6.0), Vector2(6.0, 3.0)]
const OFFS_M: Array[float] = [1.5, 2.0, 2.6, 3.0, 3.6, 4.5]
const PACES_M_S: Array[float] = [12.0, 16.0, 20.0]


func _skater(duel: Object, peer: int) -> Object:
	for sk: Object in duel.skaters:
		if sk.peer_id == peer:
			return sk
	return null


# One feed: (1 when the defender took it, 1 when our man did, the lane read's
# open share, his blade's distance off the lane at the release).
func _feed(lane: Vector2, off_m: float, pace: float, team_size: int, start_x: float) -> Vector4:
	var duel: Object = Duel.new()
	duel.team_size = team_size
	var from := Vector3(4.0 + start_x, 0.0, 20.0)
	duel.add_skater(PASSER, 0, from)
	duel.add_skater(MATE, 0, from + Vector3(0.0, 0.0, -lane.x))
	duel.add_skater(DEFENDER, 1, from + Vector3(off_m, 0.0, -lane.y))
	duel.start(PASSER)
	for _i: int in 3:
		duel.step()
	var to: Vector3 = _skater(duel, MATE).blade
	var origin: Vector3 = duel.puck_pos
	var dir := Vector3(to.x - origin.x, 0.0, to.z - origin.z).normalized()
	var man: Object = _skater(duel, DEFENDER)
	var open: float = AIPuckLane.lane_clear(origin, to, [man.pos] as Array[Vector3], pace,
			[man.vel] as Array[Vector3], [Duel.match_caps()], true,
			[man.blade] as Array[Vector3])
	var blade_off: float = absf((man.blade.x - origin.x) * dir.z
			- (man.blade.z - origin.z) * dir.x)
	duel.carrier_id = -1
	duel.loose_released_by = PASSER
	duel._release_grace[PASSER] = duel.ticks + Duel.RELEASE_GRACE_TICKS
	duel.puck_vel = dir * pace
	for _i: int in int(WINDOW_S / Duel.DT):
		var touches: int = duel.deflects + duel.bobbles + duel.contests
		duel.step()
		var has: int = duel.carrier()
		if has == DEFENDER:
			return Vector4(1.0, 0.0, open, blade_off)
		if has == MATE or has == PASSER:
			return Vector4(0.0, 1.0, open, blade_off)
		if duel.deflects + duel.bobbles + duel.contests > touches:
			var his: bool = duel.puck_pos.distance_to(_skater(duel, DEFENDER).blade) \
					< duel.puck_pos.distance_to(_skater(duel, MATE).blade)
			return Vector4(1.0 if his else 0.0, 0.0 if his else 1.0, open, blade_off)
	return Vector4(0.0, 0.0, open, blade_off)


func test_report_feeds_past_a_defender() -> void:
	for lane: Vector2 in LANES_M:
		gut.p("lane %.0f m, defender %.1f m down it" % [lane.x, lane.y])
		for off_m: float in OFFS_M:
			for pace: float in PACES_M_S:
				var line: String = "  body %.1f m off, %.0f m/s:" % [off_m, pace]
				for team_size: int in [3, 5]:
					var sum := Vector4.ZERO
					for start_x: float in STARTS_X:
						sum += _feed(lane, off_m, pace, team_size, start_x)
					var n: int = STARTS_X.size()
					line += "  %dv%d defender %d/%d, mate %d/%d, read %.2f open, blade %.1f m off" % [
							team_size, team_size, int(sum.x), n, int(sum.y), n, sum.z / n, sum.w / n]
				gut.p(line)
	assert_true(true)
