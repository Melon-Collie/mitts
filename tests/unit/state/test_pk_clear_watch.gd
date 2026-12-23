extends GutTest

const DEEP: float = GameRules.BLUE_LINE_Z + 5.0

var _watch: PkClearWatch = null


func before_each() -> void:
	_watch = PkClearWatch.new()


func test_a_puck_sent_down_the_ice_from_the_killers_zone_is_a_clear() -> void:
	assert_false(_watch.update(0, DEEP, 1))
	assert_false(_watch.update(0, 3.0, -1), "not past the red line yet")
	assert_true(_watch.update(0, -1.0, -1))
	assert_false(_watch.update(0, -5.0, -1), "one clear, one cheer")


func test_team_one_kills_at_the_other_end() -> void:
	assert_false(_watch.update(1, -DEEP, 0))
	assert_true(_watch.update(1, 1.0, 1), "carried out by a killer")


func test_the_power_play_regrouping_is_not_a_clear() -> void:
	_watch.update(0, DEEP, 1)
	assert_false(_watch.update(0, -1.0, 1))


func test_a_puck_never_hemmed_in_is_not_cleared() -> void:
	assert_false(_watch.update(0, 2.0, -1))
	assert_false(_watch.update(0, -1.0, -1))


func test_even_strength_has_no_kill_to_clear() -> void:
	_watch.update(0, DEEP, 1)
	assert_false(_watch.update(-1, -1.0, -1))
	assert_false(_watch.update(0, -2.0, -1), "the kill that ended took its hem with it")
