extends GutTest

# ── A carrier already at speed against one defender with a start ─────────────
# test_nz_turnover_recovery catches the defender flat on a turnover; this one
# gives him the depth a gap D should have and asks whether a carrier who has
# built his speed through the neutral zone still skates past him.
#
# The carrier skates a fixed line (retreat_race.gd): straight down his lane, or
# down the wall and in off it at the blue line. Each start is scored against the
# best a body could do: a straight backward retreat to where the carrier crosses
# the house gate, from a stand, after a real bot's reaction, on the movement
# model's own backward caps (AIStrideRamp). A start is WINNABLE when that
# retreat gets there a body's width early, and on every winnable start the
# defender is goal-side of the carrier (between him and our net along his line
# to it) at every tick the carrier is inside our blue line, or has the puck off
# him. On the starts that retreat loses, he loses by no more than a stride
# beyond it. The depths are staged from the straight lane's retreat:
# DEPTH_OFFSETS_M either side of the least winnable depth at each speed.
#
# WHAT THE HARNESS DOES NOT MODEL: board pins. A carrier stalled on the wall is
# stopped only by a strip or a check, never pinned there.

const Race := preload("res://tests/slow/ai/retreat_race.gd")
const Duel := preload("res://tests/unit/ai/duel_harness.gd")

const SECS: float = 5.0
const START_Z: float = 8.0
const WALL_X: float = 8.0
# Where the carrier off the wall crosses the gate.
const CUT_GATE_X: float = 2.0
# A hard bot's perception delay plus one brain period before its role changes.
const BOUND_REACTION_S: float = 0.05 + TeamBrain.TICK_PERIOD
# A body's width, so a coin-flip finish is not held against the bot.
const WINNABLE_MARGIN_M: float = 0.5
# One stride's glide: what a real retreat may give up on the straight one.
const STRIDE_M: float = 1.5

# Start depths, from the least depth a straight retreat wins at that speed.
const DEPTH_OFFSETS_M: Array[float] = [-1.5, 0.5, 2.5, 4.5]


func _straight(x: float) -> Array[Vector3]:
	return [Vector3(x, 0.0, START_Z), Vector3(x, 0.0, Race.NET.z)]


func _off_the_wall(x: float) -> Array[Vector3]:
	return [Vector3(x, 0.0, START_Z), Vector3(x, 0.0, -GameRules.BLUE_LINE_Z),
			Vector3(signf(x) * CUT_GATE_X, 0.0, Race.gate_z()), Race.NET]


# How much further than he needs the best backward retreat gets from `d_pos`
# toward `spot` in the `time` the carrier takes to reach it.
func _best_margin(cfg: SkaterMovementRules.MovementConfig, d_pos: Vector3, spot: Vector3,
		time: float) -> float:
	var retreat: float = AIStrideRamp.distance_in(0.0, maxf(time - BOUND_REACTION_S, 0.0),
			cfg.max_speed * cfg.backward_max_speed_multiplier,
			cfg.thrust * cfg.backward_thrust_multiplier)
	return retreat - d_pos.distance_to(spot)


func test_a_defender_with_a_start_is_not_skated_past() -> void:
	var cfg: SkaterMovementRules.MovementConfig = Duel.new().move_cfg
	var lost: Array[String] = []
	var short: Array[String] = []
	var winnable: int = 0
	# Each line: its name, the carrier's path, the defender's x.
	var lines: Array[Array] = [
		["middle", _straight(0.0), 0.0],
		["wall L, D inside", _straight(-WALL_X), -3.0],
		["wall R, D inside", _straight(WALL_X), 3.0],
		["wall L, D on it", _straight(-WALL_X), -WALL_X],
		["wall R, D on it", _straight(WALL_X), WALL_X],
		["cut L, D inside", _off_the_wall(-WALL_X), -3.0],
		["cut R, D inside", _off_the_wall(WALL_X), 3.0],
		["cut L, D on it", _off_the_wall(-WALL_X), -WALL_X],
		["cut R, D on it", _off_the_wall(WALL_X), WALL_X],
	]
	for speed: float in [7.5, 9.0]:
		var to_gate: float = START_Z - Race.gate_z()
		var least_winnable: float = to_gate + WINNABLE_MARGIN_M - AIStrideRamp.distance_in(0.0,
				maxf(to_gate / speed - BOUND_REACTION_S, 0.0),
				cfg.max_speed * cfg.backward_max_speed_multiplier,
				cfg.thrust * cfg.backward_thrust_multiplier)
		for line: Array in lines:
			var path: Array[Vector3] = line[1]
			var solo: RefCounted = Race.run(path, speed, speed, SECS)
			var row: String = "  v%.1f %-17s:" % [speed, line[0]]
			for offset: float in DEPTH_OFFSETS_M:
				var depth: float = least_winnable + offset
				var d_pos := Vector3(line[2], 0.0, START_Z - depth)
				var best: float = _best_margin(cfg, d_pos, solo.gate_pos, solo.gate_time)
				var r: RefCounted = Race.run(path, speed, speed, SECS, d_pos)
				var tag: String = "v%.1f/%s/%.1fm" % [speed, line[0], depth]
				if r.held:
					row += "  %4.1f m [%+5.1f]  held" % [depth, best]
				else:
					row += "  %4.1f m [%+5.1f] %+5.1f" % [depth, best, r.worst_inside]
				if best > WINNABLE_MARGIN_M:
					winnable += 1
					if not r.held and r.worst_inside < 0.0:
						lost.append("%s (best %+.1f, worst %+.1f)" % [tag, best, r.worst_inside])
				elif not r.held and r.margin_at_gate < best - STRIDE_M:
					short.append("%s (best %+.1f, at the gate %+.1f)" % [tag, best,
							r.margin_at_gate])
			gut.p(row)
	gut.p("  → winnable %d, lost %d, a stride short of the best retreat %d" % [
			winnable, lost.size(), short.size()])
	assert_gt(winnable, 24, "the sweep produced too few winnable starts to read anything")
	assert_eq(lost.size(), 0,
			"a carrier at speed got inside a defender a straight retreat keeps goal-side:\n  %s"
					% "\n  ".join(lost))
	assert_eq(short.size(), 0,
			"a defender gave up more than a stride on the best retreat:\n  %s"
					% "\n  ".join(short))
