extends GutTest

# The solo pause freezes the tree and the sim clock together, and only a host
# alone in its session may take one.

var _pause: MatchPause = null


func before_each() -> void:
	_pause = MatchPause.new(get_tree())


func after_each() -> void:
	_pause.resume()
	get_tree().paused = false
	SimClock.release()


func test_only_a_host_with_no_peers_may_pause() -> void:
	assert_true(MatchPause.allowed(true, 0))
	assert_false(MatchPause.allowed(true, 1), "a connected human blocks it")
	assert_false(MatchPause.allowed(false, 0), "a client never pauses")


func test_pause_freezes_the_tree_and_the_sim_clock() -> void:
	_pause.pause()
	assert_true(get_tree().paused)
	assert_true(_pause.is_paused())
	var held_at: int = SimClock.ticks_usec()
	OS.delay_msec(20)
	assert_eq(SimClock.ticks_usec(), held_at, "the sim clock stands still")


func test_resume_carries_on_from_where_the_clock_stopped() -> void:
	var wall_before: int = Time.get_ticks_usec()
	var sim_before: int = SimClock.ticks_usec()
	_pause.pause()
	OS.delay_msec(30)
	_pause.resume()
	assert_false(get_tree().paused)
	var wall_elapsed: int = Time.get_ticks_usec() - wall_before
	var sim_elapsed: int = SimClock.ticks_usec() - sim_before
	assert_gte(wall_elapsed - sim_elapsed, 30000, "the pause is taken out of sim time")
	OS.delay_msec(5)
	assert_gt(SimClock.ticks_usec() - sim_before, sim_elapsed, "and it runs again")


func test_changed_fires_once_an_edge() -> void:
	watch_signals(_pause)
	_pause.pause()
	_pause.pause()
	_pause.resume()
	_pause.resume()
	assert_signal_emit_count(_pause, "changed", 2)


func test_host_time_does_not_advance_through_a_pause() -> void:
	var before: float = NetworkManager.local_time()
	_pause.pause()
	OS.delay_msec(20)
	assert_almost_eq(NetworkManager.local_time(), before, 0.005)


func test_the_game_manager_refuses_a_pause_it_may_not_take() -> void:
	var was_host: bool = NetworkManager.is_host
	NetworkManager.is_host = false
	GameManager.set_match_paused(true)
	assert_false(get_tree().paused)
	NetworkManager.is_host = true
	GameManager.set_match_paused(true)
	assert_true(get_tree().paused)
	GameManager.set_match_paused(false)
	assert_false(get_tree().paused)
	NetworkManager.is_host = was_host
