extends GutTest

# When a one-timer's swing meets its feed: early and late are forgiven along the
# puck's line, wide never is.

const RADIUS: float = 0.5
const REACH: float = 1.25
const EARLY_S: float = 0.2
const FEED := Vector2(20.0, 0.0)


func _meets(puck: Vector2, feed: Vector2 = FEED, airborne: bool = false) -> bool:
	return OneTimerSwingRules.meets(Vector2.ZERO, puck, feed, airborne, RADIUS, REACH, EARLY_S)


func test_the_time_to_the_spot_is_signed() -> void:
	assert_almost_eq(OneTimerSwingRules.time_to_spot(Vector2.ZERO, Vector2(-2.0, 0.3), FEED),
			0.1, 0.0001, "still on its way")
	assert_almost_eq(OneTimerSwingRules.time_to_spot(Vector2.ZERO, Vector2(1.0, 0.3), FEED),
			-0.05, 0.0001, "already through")
	assert_eq(OneTimerSwingRules.time_to_spot(Vector2.ZERO, Vector2(0.3, 0.0), Vector2.ZERO), 0.0,
			"a still puck is struck where it lies")


func test_a_still_puck_has_to_be_in_the_circle() -> void:
	assert_true(_meets(Vector2(0.3, 0.0), Vector2.ZERO))
	assert_false(_meets(Vector2(0.7, 0.0), Vector2.ZERO))


func test_an_early_swing_waits_for_the_feed_only_so_long() -> void:
	assert_true(_meets(-FEED * EARLY_S * 0.9))
	assert_false(_meets(-FEED * EARLY_S - Vector2(RADIUS * 1.2, 0.0)))


func test_a_late_swing_reaches_only_as_far_as_the_stick() -> void:
	assert_true(_meets(Vector2(REACH * 0.9, 0.0)))
	assert_false(_meets(Vector2(REACH * 1.1, 0.0)))


func test_a_wide_feed_is_missed_at_any_pace() -> void:
	for pace: float in [2.0, 10.0, 30.0]:
		assert_false(_meets(Vector2(-0.2, RADIUS * 1.1), Vector2(pace, 0.0)), "%.0f m/s" % pace)


func test_a_puck_in_the_air_is_swung_under() -> void:
	assert_false(_meets(Vector2(0.1, 0.0), FEED, true))


func test_off_centre_is_the_miss_until_the_puck_is_late() -> void:
	var slack: float = 0.02
	assert_almost_eq(OneTimerSwingRules.off_centre(Vector2.ZERO, Vector2(0.3, 0.1), FEED, slack),
			0.1, 0.0001, "a tick or two of travel is nobody's fault")
	assert_gt(OneTimerSwingRules.off_centre(Vector2.ZERO, Vector2(1.0, 0.1), FEED, slack), 0.5)
