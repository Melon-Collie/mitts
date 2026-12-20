extends GutTest

# Which rims he goes for (KeeperRim), and by how much: a puck sent down the
# side boards to rim round behind his net, from three depths at three paces,
# with nobody chasing and with a forechecker skating after it from four spots,
# per tier. Each row: whether he goes and why not, the side he meets it on,
# when the puck gets to his blade, and what each condition had to spare.

const PACES: Array[float] = [14.0, 20.0, 26.0]
# How far out from his goal line it is released, down the boards.
const FROM_M: Array[float] = [20.0, 14.0, 8.0]
# The forechecker, in the net's frame; INF for none.
const CHASERS: Array[Vector2] = [Vector2.INF, Vector2(10.0, -20.0), Vector2(10.0, -14.0), Vector2(8.0, -8.0),
		Vector2(-8.0, -8.0)]
# The forechecker's speed as it is released, toward the puck.
const CHASER_M_S: float = 6.0
const WHY: Array[String] = ["goes", "no rim", "ours", "not set", "cut off", "not home"]


func test_report() -> void:
	var lines: PackedStringArray = []
	var tiers: Array[GoalieSkillProfile] = [GoalieSkillProfile.easy(), GoalieSkillProfile.normal(),
			GoalieSkillProfile.hard()]
	var names: Array[String] = ["easy", "normal", "hard"]
	for t: int in tiers.size():
		lines.append("%s (read %.2f s)" % [names[t], tiers[t].reaction_delay_s])
		lines.append("  from  pace  chaser        | verdict   side  puck_s |   set    cut   home")
		for from: float in FROM_M:
			for pace: float in PACES:
				for chaser: Vector2 in CHASERS:
					lines.append(_row(tiers[t], from, pace, chaser))
	gut.p("\n" + "\n".join(lines))
	assert_true(true)


func _row(tier: GoalieSkillProfile, from: float, pace: float, chaser: Vector2) -> String:
	var motor := KeeperMotor.new()
	motor.z = -CreaseRules.ARC_RADIUS
	var rim := KeeperRim.new()
	var opponents := PackedVector2Array()
	var moving := PackedVector2Array()
	var puck := Vector2(GameRules.INNER_HALF_WIDTH - 0.2, -from)
	if chaser.is_finite():
		opponents.append(chaser)
		moving.append((puck - chaser).normalized() * CHASER_M_S)
	rim.plan(puck, AITrajectory.PUCK_REST_HEIGHT_M, Vector2(0.0, pace), 0.0, motor, opponents,
			moving, PackedVector2Array(), tier.reaction_delay_s, tier.blocker_react_max_speed_mps, false)
	var who: String = "none" if not chaser.is_finite() else "(%5.1f,%5.1f)" % [chaser.x, chaser.y]
	if rim.why == KeeperRim.Why.NO_RIM:
		return "  %4.0f  %4.0f  %-13s | no rim" % [from, pace, who]
	return "  %4.0f  %4.0f  %-13s | %-8s  %+.0f    %5.2f  | %+5.2f  %+5.2f  %+5.2f" % [from, pace, who,
			WHY[rim.why], rim.side, rim.puck_s, rim.set_margin_s, minf(rim.cut_margin_s, 99.0),
			minf(rim.home_margin_s, 99.0)]
