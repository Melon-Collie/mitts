extends GutTest

# SimClock driven: off the wall, moved only by advance(), still stopped by a
# hold, and back on the wall without a jump.

const TICK_US: int = 11111


func after_each() -> void:
	SimClock.release()
	SimClock.follow_wall()


func test_a_driven_clock_moves_only_when_advanced() -> void:
	SimClock.drive()
	var before: int = SimClock.ticks_usec()
	OS.delay_msec(5)
	assert_eq(SimClock.ticks_usec(), before, "wall time passing does not move it")
	SimClock.advance(TICK_US)
	SimClock.advance(TICK_US)
	assert_eq(SimClock.ticks_usec(), before + 2 * TICK_US)


func test_driving_starts_from_the_reading_it_had() -> void:
	var before: int = SimClock.ticks_usec()
	SimClock.drive()
	assert_between(SimClock.ticks_usec() - before, 0, 5000,
			"taking the clock off the wall is not a jump")


func test_a_held_driven_clock_stands_still() -> void:
	SimClock.drive()
	SimClock.advance(TICK_US)
	var at_hold: int = SimClock.ticks_usec()
	SimClock.hold()
	SimClock.advance(TICK_US)
	assert_eq(SimClock.ticks_usec(), at_hold, "a pause stops a driven clock too")
	assert_eq(SimClock.last_hold_usec(), at_hold)
	SimClock.release()
	SimClock.advance(TICK_US)
	assert_eq(SimClock.ticks_usec(), at_hold + TICK_US)


func test_advance_leaves_a_wall_clock_alone() -> void:
	var before: int = SimClock.ticks_usec()
	SimClock.advance(60 * 1000000)
	assert_lt(SimClock.ticks_usec() - before, 1000000,
			"advance is for a driven clock only")


func test_following_the_wall_again_carries_on_from_the_driven_reading() -> void:
	SimClock.drive()
	SimClock.advance(1000 * TICK_US)
	var driven: int = SimClock.ticks_usec()
	SimClock.follow_wall()
	assert_false(SimClock.is_driven())
	assert_between(SimClock.ticks_usec() - driven, 0, 5000)
	OS.delay_msec(5)
	assert_gt(SimClock.ticks_usec(), driven + 4000, "and it runs with the wall again")
