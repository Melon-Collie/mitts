extends GutTest

# A nudge is a self-pass: whatever the carrier's speed, whichever way the blade
# was swinging and whatever he does with his skates after, the puck is his
# again once he puts his stick on it, at once or after letting it run.

const REACH_AFTER_S: Array[float] = [0.0, 0.6]

var _harness: NudgeHarness = null
var _nudge_speed: float = 0.0
var _lockout_s: float = 0.0


func before_all() -> void:
	_harness = NudgeHarness.new(self)
	var controller := SkaterController.new()
	_nudge_speed = controller.nudge_speed
	controller.free()
	var puck: Puck = NudgeHarness.PUCK_SCENE.instantiate() as Puck
	_lockout_s = puck.nudge_cooldown
	puck.free()


func test_the_carrier_gets_his_nudge_back() -> void:
	for stride: float in NudgeHarness.STRIDES:
		for swing: String in NudgeHarness.SWINGS:
			for then: String in NudgeHarness.THENS:
				for reach_after_s: float in REACH_AFTER_S:
					var r: NudgeHarness.Result = _harness.run(
							_harness.spec_for(stride, swing, then, reach_after_s))
					var case: String = "stride %.2f (%.1f m/s), %s, skates %s, reaches after %.1f s" % [
							stride, r.speed, swing, then, reach_after_s]
					assert_true(r.tapped, "the tap leaves the blade: " + case)
					assert_true(r.back, "the puck comes back: " + case)
					assert_gte(r.back_s, _lockout_s - NudgeHarness.DT,
							"not before the re-grab lockout: " + case)


func test_a_swing_is_the_whole_tap_at_every_speed() -> void:
	for stride: float in NudgeHarness.STRIDES:
		for swing: String in NudgeHarness.SWINGS:
			if swing == "still":
				continue
			var r: NudgeHarness.Result = _harness.run(_harness.spec_for(stride, swing, "on", 0.0))
			var case: String = "stride %.2f, %s" % [stride, swing]
			assert_almost_eq(r.tap.length(), _nudge_speed, 0.01, "nudge_speed in his frame: " + case)
			assert_eq(r.tap.y, 0.0, "it stays on the ice: " + case)


func test_a_held_blade_only_lets_the_puck_go_at_every_speed() -> void:
	for stride: float in NudgeHarness.STRIDES:
		var r: NudgeHarness.Result = _harness.run(_harness.spec_for(stride, "still", "on", 0.0))
		assert_almost_eq(r.tap.length(), 0.0, 0.001, "no tap off a held blade: stride %.2f" % stride)


func test_a_swing_across_him_taps_the_way_it_swings_at_every_speed() -> void:
	for stride: float in NudgeHarness.STRIDES:
		var right: NudgeHarness.Result = _harness.run(
				_harness.spec_for(stride, "left to right", "on", 0.0))
		var left: NudgeHarness.Result = _harness.run(
				_harness.spec_for(stride, "right to left", "on", 0.0))
		assert_gt(right.tap.x, absf(right.tap.z),
				"swung to his right, it goes right: stride %.2f" % stride)
		assert_lt(left.tap.x, -absf(left.tap.z),
				"swung to his left, it goes left: stride %.2f" % stride)


func test_a_swing_along_his_line_taps_ahead_or_back_at_every_speed() -> void:
	for stride: float in NudgeHarness.STRIDES:
		var ahead: NudgeHarness.Result = _harness.run(
				_harness.spec_for(stride, "push ahead", "on", 0.0))
		var back: NudgeHarness.Result = _harness.run(
				_harness.spec_for(stride, "pull back", "on", 0.0))
		assert_lt(ahead.tap.z, -absf(ahead.tap.x), "pushed ahead, it goes up ice: stride %.2f" % stride)
		assert_gt(back.tap.z, absf(back.tap.x), "pulled back, it comes back: stride %.2f" % stride)
