extends GutTest

# A lone bot sent to a loose puck the cage stands between him and: how long the
# retrieval takes and how long his body spends against the frame, per start,
# puck and end (his own net, theirs). Read by a person; it asserts nothing.

const Harness := preload("res://tests/unit/ai/duel_harness.gd")
const LINE: float = GameRules.GOAL_LINE_Z
const BOT := 1
const LIMIT_S: float = 8.0
# A body this near the frame is held by it (the harness's push-out).
const ON_FRAME_M: float = 0.05

const STARTS: Array[Vector3] = [
	Vector3(0.0, 0.0, -8.0), Vector3(0.6, 0.0, -8.0), Vector3(3.0, 0.0, -10.0),
	Vector3(0.0, 0.0, -20.0), Vector3(-5.0, 0.0, -3.0), Vector3(0.3, 0.0, -2.5),
]
# Position behind the line (x, depth past it) and velocity.
const PUCKS: Array[Array] = [
	[Vector3(0.0, 0.0, 1.8), Vector3.ZERO],
	[Vector3(-0.8, 0.0, 1.5), Vector3.ZERO],
	[Vector3(1.6, 0.0, 0.6), Vector3.ZERO],
	[Vector3(9.0, 0.0, 2.6), Vector3(-9.0, 0.0, 0.0)],
	[Vector3(-11.0, 0.0, 1.0), Vector3(7.0, 0.0, 2.0)],
]


func test_sweep() -> void:
	for team: int in [0, 1]:
		# Team 0 defends +Z, so its own net and team 1's attacked net are the same.
		var total: float = 0.0
		var frame_total: float = 0.0
		for pi: int in PUCKS.size():
			for si: int in STARTS.size():
				for speed: float in [0.0, 7.0]:
					var r: Vector2 = _run(team, STARTS[si], speed, PUCKS[pi][0], PUCKS[pi][1])
					total += r.x
					frame_total += r.y
					print("team %d puck %d start %d v %.0f: %.2f s, on frame %.2f s"
							% [team, pi, si, speed, r.x, r.y])
		print("TEAM %d TOTAL %.1f s, on frame %.1f s" % [team, total, frame_total])
	assert_true(true)


func _run(team: int, start_rel: Vector3, speed: float, puck_rel: Vector3,
		puck_vel: Vector3) -> Vector2:
	var h := Harness.new()
	var start := Vector3(start_rel.x, 0.0, LINE + start_rel.z)
	var puck := Vector3(puck_rel.x, 0.0, LINE + puck_rel.z)
	h.add_skater(BOT, team, start, null, (puck - start).normalized() * speed)
	h.add_skater(11, 1 - team, Vector3(8.0, 0.0, -LINE + 6.0))
	h.start(-1, puck)
	h.puck_vel = puck_vel
	var on_frame: int = 0
	var ticks: int = 0
	while ticks < int(LIMIT_S / Harness.DT) and h.carrier() != BOT:
		h.step()
		ticks += 1
		var p: Vector3 = h.skater_pos(BOT)
		var xz := Vector2(p.x, p.z)
		var r: float = 0.4 + ON_FRAME_M
		if GameRules.push_out_of_net(xz, r).distance_to(xz) > 1e-4:
			on_frame += 1
	return Vector2(ticks * Harness.DT, on_frame * Harness.DT)
