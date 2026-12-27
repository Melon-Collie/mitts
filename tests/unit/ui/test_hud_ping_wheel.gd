extends GutTest

# HudPingWheel: which call a push of the mouse or stick points at, and that a
# key let go before the wheel is out is a tap.

func test_the_middle_is_the_smart_ping() -> void:
	assert_eq(HudPingWheel.slice_at(Vector2.ZERO), SmartPingCoordinator.TAP)
	assert_eq(HudPingWheel.slice_at(Vector2(0.2, -0.2)), SmartPingCoordinator.TAP)


func test_the_calls_run_clockwise_from_the_top() -> void:
	assert_eq(HudPingWheel.slice_at(Vector2(0.0, -1.0)), PingRules.Wheel.PASS)
	assert_eq(HudPingWheel.slice_at(Vector2(1.0, 0.0)), PingRules.Wheel.COVER)
	assert_eq(HudPingWheel.slice_at(Vector2(0.0, 1.0)), PingRules.Wheel.HELP)
	assert_eq(HudPingWheel.slice_at(Vector2(-1.0, 0.0)), PingRules.Wheel.CLAIM)
	assert_eq(HudPingWheel.slice_at(Vector2(-0.7, -0.7)), PingRules.Wheel.DUMP)
	assert_eq(HudPingWheel.slice_at(Vector2(-0.05, -1.0)), PingRules.Wheel.PASS)


func test_a_quick_release_is_a_tap_and_never_opened() -> void:
	var root := Control.new()
	add_child_autofree(root)
	var wheel := HudPingWheel.new()
	wheel.build(root)
	watch_signals(wheel)
	wheel.press()
	assert_eq(wheel.release(), SmartPingCoordinator.TAP)
	assert_false(wheel.is_open())
	assert_signal_not_emitted(wheel, "opened")
	assert_signal_not_emitted(wheel, "closed")
