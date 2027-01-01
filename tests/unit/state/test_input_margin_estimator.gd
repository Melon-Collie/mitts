extends GutTest

# InputMarginEstimator: the margin a client needs, read off how early its inputs
# arrive. Everything rests on the reading not depending on the margin in use.

const RATE: int = 90


# `delays_s` is how late past the trip each input lands, over and over.
func _fed(margin_s: float, delays_s: Array, seconds: float) -> InputMarginEstimator:
	var est := InputMarginEstimator.new(RATE)
	_feed(est, margin_s, delays_s, seconds)
	return est


func _feed(est: InputMarginEstimator, margin_s: float, delays_s: Array, seconds: float) -> void:
	for i: int in int(seconds * RATE):
		est.note(margin_s, margin_s - (delays_s[i % delays_s.size()] as float))


func test_the_need_is_the_same_at_any_margin() -> void:
	for margin: float in [0.011, 0.028, 0.044]:
		assert_almost_eq(_fed(margin, [0.002, 0.0155, 0.007], 25.0).need_s(), 0.016, 1e-6,
				"stamped with %.0f ms" % (margin * 1000.0))


func test_it_answers_only_once_it_has_enough() -> void:
	assert_false(_fed(0.028, [0.01], 20.0).is_ready())
	assert_true(_fed(0.028, [0.01], 21.1).is_ready())


func test_a_joins_first_inputs_are_not_counted() -> void:
	var est := InputMarginEstimator.new(RATE)
	_feed(est, 0.028, [0.06], 1.0)
	_feed(est, 0.028, [0.0105], 12.0)
	assert_almost_eq(est.need_s(), 0.011, 1e-6)


func test_one_hitch_is_ignored_and_repeated_ones_are_followed() -> void:
	# A 100 ms hitch is the inputs of 9 ticks, landing together.
	var est := _fed(0.028, [0.0105], 30.0)
	_feed(est, 0.028, [0.05], 8.0 / RATE)
	_feed(est, 0.028, [0.0105], 4.0)
	assert_almost_eq(est.need_s(), 0.011, 1e-6, "one")
	for _i: int in 6:
		_feed(est, 0.028, [0.05], 8.0 / RATE)
		_feed(est, 0.028, [0.0105], 2.0)
	assert_gt(est.need_s(), 0.045, "one every two seconds")


func test_a_link_that_clears_up_is_forgotten() -> void:
	var est := _fed(0.028, [0.0405], 30.0)
	assert_almost_eq(est.need_s(), 0.041, 1e-6)
	_feed(est, 0.028, [0.0105], 130.0)
	assert_almost_eq(est.need_s(), 0.011, 1e-6)


func test_garbage_does_not_count() -> void:
	var est := _fed(0.028, [0.0105], 20.0)
	est.note(NAN, 0.0)
	est.note(0.028, INF)
	_feed(est, 0.028, [0.0105], 4.0)
	assert_almost_eq(est.need_s(), 0.011, 1e-6)
	assert_true(is_finite(est.target_s()))
