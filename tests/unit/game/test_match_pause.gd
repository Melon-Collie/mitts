extends GutTest

# The pause freezes the tree and the sim clock together. The host takes it and
# counts a resume down; a client holds the host's and cannot lift it.

var _pause: MatchPause = null
var _was_host: bool = false


func before_each() -> void:
	_pause = MatchPause.new(get_tree())
	_was_host = NetworkManager.is_host


func after_each() -> void:
	_pause.resume()
	GameManager._match_pause.resume()
	NetworkManager.is_host = _was_host
	get_tree().paused = false
	SimClock.release()


func test_only_the_host_may_pause_and_not_at_game_over() -> void:
	assert_true(MatchPause.allowed(true, false))
	assert_false(MatchPause.allowed(true, true), "the game is over")
	assert_false(MatchPause.allowed(false, false), "a client never pauses")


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


func test_a_countdown_keeps_the_pause() -> void:
	watch_signals(_pause)
	_pause.begin_countdown(3.0)
	assert_signal_not_emitted(_pause, "resuming", "nothing to count down from live play")
	_pause.pause()
	_pause.begin_countdown(3.0)
	assert_signal_emitted_with_parameters(_pause, "resuming", [3.0])
	assert_true(_pause.is_paused())
	assert_true(get_tree().paused)
	assert_eq(_pause.state(), MatchPause.State.RESUMING)
	_pause.resume()
	assert_false(get_tree().paused)


func test_the_sim_clock_reports_its_hold() -> void:
	assert_false(SimClock.is_held())
	var before: int = SimClock.ticks_usec()
	_pause.pause()
	assert_true(SimClock.is_held())
	assert_almost_eq(float(SimClock.last_hold_usec()), float(before), 5000.0)
	_pause.resume()
	assert_false(SimClock.is_held())


func test_a_client_holds_the_hosts_pause_and_cannot_lift_it() -> void:
	NetworkManager.is_host = false
	GameManager.set_match_paused(true)
	assert_false(get_tree().paused, "a client never takes one of its own")
	GameManager._apply_remote_match_pause(MatchPause.State.PAUSED, 0.0)
	assert_true(get_tree().paused)
	GameManager.set_match_paused(false)
	assert_true(get_tree().paused, "its menu cannot resume")
	GameManager._apply_remote_match_pause(MatchPause.State.RESUMING, 3.0)
	assert_true(get_tree().paused, "the count is still the pause")
	assert_true(GameManager.is_match_resuming())
	GameManager._apply_remote_match_pause(MatchPause.State.RUNNING, 0.0)
	assert_false(get_tree().paused)


# The suite's GameManager has no match, which is a joiner before its world.
func test_a_joiner_takes_the_pause_once_its_world_is_up() -> void:
	NetworkManager.is_host = false
	NetworkManager.match_pause_received.emit(MatchPause.State.PAUSED, 0.0)
	assert_false(get_tree().paused, "nothing to freeze yet, and a load to finish")
	GameManager._apply_pending_remote_pause()
	assert_true(get_tree().paused)
	GameManager._apply_remote_match_pause(MatchPause.State.RUNNING, 0.0)
	NetworkManager.match_pause_received.emit(MatchPause.State.PAUSED, 0.0)
	NetworkManager.match_pause_received.emit(MatchPause.State.RUNNING, 0.0)
	GameManager._apply_pending_remote_pause()
	assert_false(get_tree().paused, "a pause lifted before the world came up is not taken")


func test_a_notice_already_passed_is_dropped() -> void:
	NetworkManager.is_host = false
	var seq_before: int = NetworkManager._pause_seq
	watch_signals(NetworkManager)
	NetworkManager._apply_match_pause(MatchPause.State.PAUSED, 0.0, seq_before + 2)
	NetworkManager._apply_match_pause(MatchPause.State.RUNNING, 0.0, seq_before + 1)
	assert_signal_emit_count(NetworkManager, "match_pause_received", 1,
			"an older edge cannot lift a newer pause")
	NetworkManager._apply_match_pause(MatchPause.State.RUNNING, 0.0, seq_before + 3)
	assert_signal_emit_count(NetworkManager, "match_pause_received", 2)
	NetworkManager._pause_seq = seq_before
	GameManager._pending_remote_pause = []


# A round trip timed across a pause edge ran on a clock held for part of it.
func test_a_probe_across_a_pause_is_discarded() -> void:
	OS.delay_msec(2)
	var sent_before: float = NetworkManager.local_time()
	assert_false(NetworkManager._probe_spans_pause(sent_before + 10.0),
			"an earlier test's pause is behind a later probe")
	_pause.pause()
	assert_true(NetworkManager._probe_spans_pause(sent_before), "it landed in the pause")
	_pause.resume()
	assert_true(NetworkManager._probe_spans_pause(sent_before), "it was sent before the pause")
	OS.delay_msec(2)
	assert_false(NetworkManager._probe_spans_pause(NetworkManager.local_time()),
			"one sent after the resume counts")


func test_the_game_manager_pauses_for_a_host_alone_and_resumes_at_once() -> void:
	NetworkManager.is_host = true
	GameManager.set_match_paused(true)
	assert_true(get_tree().paused)
	GameManager.set_match_paused(false)
	assert_false(get_tree().paused, "nobody to count down for")
