extends GutTest

# AnnouncedRelease: what a client makes of the release the host's snapshots announce.

const OWN: int = 2
const SHOOTER: int = 3
const DT: float = Constants.TICK_DURATION

var _news := AnnouncedRelease.new()


func before_each() -> void:
	_news = AnnouncedRelease.new()


func _state(ticks_left: int, carrier: int, releaser: int = SHOOTER) -> PuckNetworkState:
	var s := PuckNetworkState.new()
	s.carrier_peer_id = carrier
	s.release_ticks_left = ticks_left
	s.releaser_peer_id = releaser if ticks_left > 0 else -1
	return s


func test_it_is_due_on_the_tick_the_puck_still_sits_there() -> void:
	_news.note(_state(6, SHOOTER), 10.0, OWN)
	assert_false(_news.is_due(10.0 + 4.5 * DT))
	assert_true(_news.is_due(10.0 + 5.01 * DT))


func test_his_own_release_is_not_news() -> void:
	_news.note(_state(6, OWN, OWN), 10.0, OWN)
	assert_false(_news.is_due(11.0))


func test_one_that_never_left_is_called_off() -> void:
	_news.note(_state(6, SHOOTER), 10.0, OWN)
	_news.played = true
	assert_eq(_news.note(_state(0, 5), 10.0 + 2.0 * DT, OWN), AnnouncedRelease.News.CALLED_OFF)
	assert_eq(_news.releaser_id, -1)


func test_one_still_on_his_stick_after_its_tick_is_called_off() -> void:
	_news.note(_state(2, SHOOTER), 10.0, OWN)
	_news.played = true
	assert_eq(_news.note(_state(0, SHOOTER), 10.0 + 5.0 * DT, OWN),
			AnnouncedRelease.News.CALLED_OFF)


func test_one_that_left_on_time_stands() -> void:
	_news.note(_state(2, SHOOTER), 10.0, OWN)
	_news.played = true
	assert_eq(_news.note(_state(0, -1), 10.0 + 3.0 * DT, OWN), AnnouncedRelease.News.NOTHING)
	assert_true(_news.played)


func test_one_heard_of_too_late_to_play_is_dropped() -> void:
	_news.note(_state(2, SHOOTER), 10.0, OWN)
	assert_eq(_news.note(_state(0, -1), 10.0 + 3.0 * DT, OWN), AnnouncedRelease.News.NOTHING)
	assert_false(_news.is_due(11.0), "the snapshot has the flight already")


func test_another_mans_release_replaces_the_one_played() -> void:
	_news.note(_state(2, SHOOTER), 10.0, OWN)
	_news.played = true
	assert_eq(_news.note(_state(4, 7, 7), 10.1, OWN), AnnouncedRelease.News.ANOTHER)
	assert_false(_news.played)
	assert_eq(_news.releaser_id, 7)
