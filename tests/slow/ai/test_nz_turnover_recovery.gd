extends GutTest

# ── A defender caught flat in the neutral zone at a turnover ─────────────────
# The regime test_rush_gap_discipline does not reach: that suite starts the gap
# defender at home, behind the stand, so his question is how to MEET a rush. Here
# the puck turns over near him — he is standing (or still drifting up-ice from
# the attack) a few metres goal-side of a carrier who has just got it, and his
# question is whether he can still stop the rush before it reaches the house.
#
# Under the skating ramp a standing body concedes metres before it can match a
# carrier who is already moving, so many of these races are lost by physics
# before any decision is made. Each start is therefore scored against the BEST
# a body could do: a straight retreat at full drive to where the carrier crosses
# the house gate, after a real bot's reaction, priced on the stride ramp the
# movement model runs (AIStrideRamp). The carrier skates a fixed line
# (retreat_race.gd): straight at the net, or away from the defender's side. A
# start is WINNABLE when that retreat gets there a body's width early, and the
# defender wins every one: goal-side of the carrier as he crosses the gate, or
# the puck off him first. On the starts that retreat loses, he loses by no more
# than a stride beyond it.
#
# WHAT THE HARNESS DOES NOT MODEL: body collisions. The carrier skates through
# the defender, so a body in his lane only stops him by stripping the puck.

const Race := preload("res://tests/slow/ai/retreat_race.gd")
const Duel := preload("res://tests/unit/ai/duel_harness.gd")

const SECS: float = 4.0
const CARRIER_START := Vector3(0.0, 0.0, 3.0)
# Where the carrier skating away from the defender crosses the gate.
const AWAY_GATE_X: float = -4.0
# The best retreat still has to be read: a hard bot's perception delay plus one
# brain period before its role can change.
const BOUND_REACTION_S: float = 0.05 + TeamBrain.TICK_PERIOD
# How much room the best retreat must have at the gate for the start to count
# as winnable — a body's width, so a coin-flip finish is not held against the bot.
const WINNABLE_MARGIN_M: float = 0.5
# One stride's glide: what a real retreat may give up on the straight one.
const STRIDE_M: float = 1.5


# How much further than he needs the best retreat gets toward `spot` in the
# `time` the carrier takes to reach it: the defender drifts on `d_vel` through
# his reaction, then drives at the spot, any pace against that line braked out.
func _best_margin(cfg: SkaterMovementRules.MovementConfig, d_pos: Vector3, d_vel: Vector3,
		spot: Vector3, time: float) -> float:
	var from: Vector3 = d_pos + d_vel * minf(BOUND_REACTION_S, time)
	var along: float = d_vel.dot((spot - from).normalized())
	return AIStrideRamp.signed_distance_in(along, maxf(time - BOUND_REACTION_S, 0.0),
			cfg.max_speed, cfg.thrust, cfg.stop_decel) - from.distance_to(spot)


func test_defender_caught_in_the_neutral_zone_wins_the_races_he_can() -> void:
	var cfg: SkaterMovementRules.MovementConfig = Duel.new().move_cfg
	var carry_max: float = cfg.max_speed * cfg.puck_carry_speed_multiplier
	var lost: Array[String] = []
	var short: Array[String] = []
	var winnable: int = 0
	var paths: Dictionary[String, Array] = {
		"straight": [CARRIER_START, Race.NET] as Array[Vector3],
		"away": [CARRIER_START, Vector3(AWAY_GATE_X, 0.0, Race.gate_z()),
				Race.NET] as Array[Vector3],
	}
	for line: String in paths:
		var path: Array[Vector3] = paths[line]
		for speed: float in [3.0, 6.0]:
			var solo: RefCounted = Race.run(path, speed, carry_max, SECS)
			for depth: float in [12.0, 8.0, 5.0, 3.0]:
				var row: String = "  %-8s carrier %.0f m/s, %2.0f m goal-side :" % [line, speed,
						depth]
				for up: float in [0.0, 3.0]:
					for x: float in [0.0, 2.0, 4.0]:
						var d_pos := Vector3(x, 0.0, CARRIER_START.z - depth)
						var d_vel := Vector3(0.0, 0.0, up)
						var best: float = _best_margin(cfg, d_pos, d_vel, solo.gate_pos,
								solo.gate_time)
						var r: RefCounted = Race.run(path, speed, carry_max, SECS, d_pos, d_vel)
						var tag: String = "%s/v%.0f/d%.0f/up%.0f/x%.0f" % [line, speed, depth,
								up, x]
						row += "  up%.0f x%.0f [%+5.1f] %s" % [up, x, best,
								" held" if r.held else "%+5.1f" % r.margin_at_gate]
						if best > WINNABLE_MARGIN_M:
							winnable += 1
							if not r.held and r.margin_at_gate < 0.0:
								lost.append("%s (best %+.1f, at the gate %+.1f)" % [tag, best,
										r.margin_at_gate])
						elif not r.held and r.margin_at_gate < best - STRIDE_M:
							short.append("%s (best %+.1f, at the gate %+.1f)" % [tag, best,
									r.margin_at_gate])
				gut.p(row)
	gut.p("  → winnable %d, lost %d, a stride short of the best retreat %d" % [
			winnable, lost.size(), short.size()])
	assert_gt(winnable, 12, "the sweep produced too few winnable starts to read anything")
	assert_eq(lost.size(), 0,
			"the defender lost races a straight retreat wins:\n  %s" % "\n  ".join(lost))
	assert_eq(short.size(), 0,
			"a defender gave up more than a stride on the best retreat:\n  %s"
					% "\n  ".join(short))
