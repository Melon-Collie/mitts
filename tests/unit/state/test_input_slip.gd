extends GutTest

# InputSlip: whether a client's queue on the host sits behind its stamps.

const TICK: float = 1.0 / 90.0


func _play(slip: InputSlip, overdue_ticks: float, ticks: int) -> void:
	for _i: int in ticks:
		slip.note_played(overdue_ticks * TICK)


func test_a_queue_that_keeps_up_is_left_alone() -> void:
	var slip := InputSlip.new(TICK)
	_play(slip, 1.0, 900)
	assert_false(slip.wants_catch_up())


func test_a_queue_that_sits_behind_wants_to_catch_up() -> void:
	var slip := InputSlip.new(TICK)
	_play(slip, 2.0, 44)
	assert_false(slip.wants_catch_up(), "not before half a second")
	_play(slip, 2.0, 1)
	assert_true(slip.wants_catch_up())
	slip.reset()
	assert_false(slip.wants_catch_up())


func test_an_allowance_moves_the_line() -> void:
	var slip := InputSlip.new(TICK)
	for _i: int in 90:
		slip.note_played(2.0 * TICK, 1.5 * TICK)
	assert_false(slip.wants_catch_up())
	for _i: int in 90:
		slip.note_played(3.0 * TICK, 1.5 * TICK)
	assert_true(slip.wants_catch_up())


func test_a_burst_that_clears_by_itself_starts_the_count_again() -> void:
	var slip := InputSlip.new(TICK)
	_play(slip, 2.0, 30)
	_play(slip, 0.5, 1)
	_play(slip, 2.0, 30)
	assert_false(slip.wants_catch_up())


func test_catching_up_does_not_miss_the_next_tick() -> void:
	# A tick off the smallest slip still leaves the front due, or the two would
	# trade off for good.
	assert_gt(InputSlip.SLIPPED_TICKS, 1.0)
