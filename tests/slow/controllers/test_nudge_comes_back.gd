extends GutTest

# A nudge is a self-pass: whatever the carrier's speed, forward or backward,
# whichever way the blade was swinging and whatever he does with his skates
# after, the puck is his again once he puts his stick on it, at once or after
# letting it run.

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


# Every skated line of the grid as [stride, backward]. Standing has no line to
# skate backward on.
func _lines() -> Array[Array]:
	var lines: Array[Array] = []
	for backward: bool in [false, true]:
		for stride: float in NudgeHarness.STRIDES:
			if not (backward and stride == 0.0):
				lines.append([stride, backward])
	return lines


func _named(line: Array) -> String:
	return "stride %.2f %s" % [line[0], "backward" if line[1] else "forward"]


func _run(line: Array, swing: String, then: String, reach_after_s: float) -> NudgeHarness.Result:
	var r: NudgeHarness.Result = _harness.run(
			_harness.spec_for(line[0], swing, then, reach_after_s, line[1]))
	if line[0] > 0.0:
		assert_eq(signf(r.facing_along), -1.0 if line[1] else 1.0,
				"he skates the line the case names: %s, %s" % [_named(line), swing])
	return r


func test_the_carrier_gets_his_nudge_back() -> void:
	for line: Array in _lines():
		for swing: String in NudgeHarness.SWINGS:
			for then: String in NudgeHarness.THENS:
				for reach_after_s: float in REACH_AFTER_S:
					var r: NudgeHarness.Result = _run(line, swing, then, reach_after_s)
					var case: String = "%s (%.1f m/s), %s, skates %s, reaches after %.1f s" % [
							_named(line), r.speed, swing, then, reach_after_s]
					assert_true(r.tapped, "the tap leaves the blade: " + case)
					assert_true(r.back, "the puck comes back: " + case)
					assert_gte(r.back_s, _lockout_s - NudgeHarness.DT,
							"not before the re-grab lockout: " + case)


func test_a_swing_is_the_whole_tap_at_every_speed() -> void:
	for line: Array in _lines():
		for swing: String in NudgeHarness.SWINGS:
			if swing == "still":
				continue
			var r: NudgeHarness.Result = _run(line, swing, "on", 0.0)
			var case: String = "%s, %s" % [_named(line), swing]
			assert_almost_eq(r.tap.length(), _nudge_speed, 0.01, "nudge_speed in his frame: " + case)
			assert_eq(r.tap.y, 0.0, "it stays on the ice: " + case)


func test_a_held_blade_only_lets_the_puck_go_at_every_speed() -> void:
	for line: Array in _lines():
		var r: NudgeHarness.Result = _run(line, "still", "on", 0.0)
		assert_almost_eq(r.tap.length(), 0.0, 0.001, "no tap off a held blade: " + _named(line))


func test_a_swing_across_him_taps_the_way_it_swings_at_every_speed() -> void:
	for line: Array in _lines():
		var right: NudgeHarness.Result = _run(line, "left to right", "on", 0.0)
		var left: NudgeHarness.Result = _run(line, "right to left", "on", 0.0)
		assert_gt(right.tap.x, absf(right.tap.z), "swung to his right, it goes right: " + _named(line))
		assert_lt(left.tap.x, -absf(left.tap.z), "swung to his left, it goes left: " + _named(line))


func test_a_swing_out_or_in_taps_away_from_him_or_back_at_every_speed() -> void:
	for line: Array in _lines():
		var out: NudgeHarness.Result = _run(line, "push ahead", "on", 0.0)
		var back: NudgeHarness.Result = _run(line, "pull back", "on", 0.0)
		assert_lt(out.tap.z, -absf(out.tap.x), "pushed out in front of him, it goes out: " + _named(line))
		assert_gt(back.tap.z, absf(back.tap.x), "pulled in, it comes in: " + _named(line))
