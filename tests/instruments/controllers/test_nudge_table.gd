extends GutTest

# The nudge across skating speeds, forward and backward, swings and what the
# carrier does next:
# the tap in his frame, whether the puck came back to his blade, how long it
# took and how far it got. A table for a person tuning nudge_speed or
# Puck.nudge_cooldown.

const REACH_AFTER_S: Array[float] = [0.0, 0.3, 0.6]


func test_nudge_table() -> void:
	var harness := NudgeHarness.new(self)
	print("skates    stride  speed  swing           then    reach   tap x   tap z   back    in s   far m")
	for backward: bool in [false, true]:
		for stride: float in NudgeHarness.STRIDES:
			if backward and stride == 0.0:
				continue
			for swing: String in NudgeHarness.SWINGS:
				for then: String in NudgeHarness.THENS:
					for reach_after_s: float in REACH_AFTER_S:
						var r: NudgeHarness.Result = harness.run(
								harness.spec_for(stride, swing, then, reach_after_s, backward))
						print("%-8s  %5.2f  %5.2f  %-14s  %-6s  %4.1f   %5.2f   %5.2f   %-5s  %5.2f   %5.2f" % [
								"backward" if r.facing_along < 0.0 else "forward",
								stride, r.speed, swing, then, reach_after_s, r.tap.x, r.tap.z,
								str(r.back) if r.tapped else "NOTAP", r.back_s, r.far_m])
	assert_true(true)
