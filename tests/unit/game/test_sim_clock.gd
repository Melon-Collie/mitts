extends GutTest

const NetworkManagerScript := preload("res://Scripts/networking/network_manager.gd")

# The tick-domain simulation clock (NetworkManager.next_sim_offset).
#
# Godot runs physics from an accumulator inside the main loop, so at 60 fps with
# a 120 Hz tick TWO steps execute back to back and only then does the frame
# render. Both read the same Time.get_ticks_msec() — at 1 ms resolution, the same
# value. A wall-derived stamp therefore hands two different ticks the SAME
# instant, and RemoteController's dedupe (strictly-greater) silently drops the
# second input. These pin the property that makes that impossible.

const TICK: float = Constants.TICK_DURATION
const SLEW: float = 0.0001


func _sim_time(offset: float, ticks: int) -> float:
	return float(ticks) * TICK + offset


# ── The headline invariant ───────────────────────────────────────────────────

func test_stamps_advance_a_tick_even_when_the_wall_clock_is_frozen() -> void:
	# The burst case: several physics steps inside one rendered frame, all
	# reading an identical wall clock. Stamps must still separate.
	var wall: float = 100.0
	var offset: float = 0.0
	var prev: float = _sim_time(offset, 0)
	for tick: int in range(1, 9):
		offset = NetworkManagerScript.next_sim_offset(offset, tick, wall)
		var now: float = _sim_time(offset, tick)
		assert_gt(now - prev, TICK - SLEW - 1e-9,
				"tick %d must advance a full tick minus at most the slew" % tick)
		prev = now


func test_a_full_frame_of_bursting_never_collides() -> void:
	# 60 fps host, 120 Hz tick, one second: the wall clock steps 16.67 ms every
	# OTHER tick and stands still in between. No two stamps may be equal.
	var seen: Array[float] = []
	var offset: float = 0.0
	var wall: float = 50.0
	for tick: int in range(1, 121):
		if tick % 2 == 1:
			wall += 2.0 * TICK  # the frame boundary; both steps then share it
		offset = NetworkManagerScript.next_sim_offset(offset, tick, wall)
		var stamp: float = _sim_time(offset, tick)
		for other: float in seen:
			assert_gt(absf(stamp - other), 1e-4,
					"stamps must stay distinguishable on the 0.1 ms wire grid")
		seen.append(stamp)


# ── Tracking ─────────────────────────────────────────────────────────────────

func test_slew_tracks_a_slow_drift_without_chasing_jitter() -> void:
	# Host ticking marginally fast: sim time must follow, not diverge.
	var offset: float = 0.0
	var wall: float = 0.0
	for tick: int in range(1, 2001):
		wall += TICK * 1.0002  # +0.02% drift
		offset = NetworkManagerScript.next_sim_offset(offset, tick, wall)
	assert_almost_eq(_sim_time(offset, 2000), wall, 0.005,
			"a slow drift is tracked to within a few ms")


func test_frame_jitter_is_rejected_not_followed() -> void:
	# A single one-frame excursion must move sim time by at most the slew, not by
	# the excursion — this is the whole reason the servo saw frame cadence as
	# lateness.
	var offset: float = 0.0
	var settled: float = NetworkManagerScript.next_sim_offset(offset, 1, TICK)
	var jittered: float = NetworkManagerScript.next_sim_offset(settled, 2, 2.0 * TICK + 0.0167)
	assert_almost_eq(jittered - settled, SLEW, 1e-9,
			"a 16.7 ms wall excursion moves the offset by one slew step, no more")


func test_large_error_snaps_rather_than_crawling() -> void:
	# NTP warmup / a step change in the offset: crawling at 0.1 ms/tick would
	# take tens of seconds, so beyond the resync bound it jumps.
	var offset: float = 0.0
	var wall: float = 5.0
	var owed: bool = false
	for tick: int in range(1, 3):
		wall += TICK
		var resync: bool = NetworkManagerScript.sim_resync_now(offset, tick, wall, true, owed)
		owed = NetworkManagerScript.sim_resync_carried(offset, tick, wall, true, owed)
		offset = NetworkManagerScript.next_sim_offset(offset, tick, wall, resync)
	assert_almost_eq(offset, 5.0, 1e-9, "the frame after the step sees it, it snaps")
	assert_false(owed)


func test_a_hitch_and_its_catch_up_burst_end_on_the_wall_clock() -> void:
	# A 150 ms frame, then the engine's eight catch-up steps inside the next one,
	# all reading one wall instant; the engine drops the rest of the time. A snap
	# on the burst's first step left the other seven a tick ahead each.
	var offset: float = 0.0
	var wall: float = 0.0
	var owed: bool = false
	var tick: int = 0
	for frame: int in range(200):
		var steps: int = 1
		wall += TICK
		if frame == 100:
			wall += 0.150
			steps = 8
		for step: int in range(steps):
			tick += 1
			var first: bool = step == 0
			var before: float = _sim_time(offset, tick - 1)
			var resync: bool = NetworkManagerScript.sim_resync_now(
					offset, tick, wall, first, owed)
			owed = NetworkManagerScript.sim_resync_carried(
					offset, tick, wall, first, owed)
			offset = NetworkManagerScript.next_sim_offset(offset, tick, wall, resync)
			assert_gt(_sim_time(offset, tick) - before, TICK - SLEW - 1e-9,
					"stamps still rise a tick a step through the hitch")
		if frame >= 102:
			assert_almost_eq(_sim_time(offset, tick), wall, 0.002,
					"frame %d: back on the wall clock within two frames" % frame)


func test_a_step_back_never_repeats_or_regresses_a_stamp() -> void:
	# The NTP offset drops 150 ms: estimated_host_time() holds still until real
	# time catches up (ClockSync.host_time_at), then runs on. The host drops any
	# input stamped at or behind the newest it has, so the stamps must keep rising
	# all the way back to the wall clock.
	var offset: float = 0.0
	var owed: bool = false
	var real: float = 0.0
	var wall: float = 0.0
	for tick: int in range(1, 121):
		real += TICK
		wall = maxf(wall, real - 0.150) if tick >= 20 else real
		var before: float = _sim_time(offset, tick - 1)
		var resync: bool = NetworkManagerScript.sim_resync_now(offset, tick, wall, true, owed)
		owed = NetworkManagerScript.sim_resync_carried(offset, tick, wall, true, owed)
		offset = NetworkManagerScript.next_sim_offset(offset, tick, wall, resync)
		assert_gt(_sim_time(offset, tick) - before, 0.002,
				"tick %d: the stamp moves on by many wire steps" % tick)
	assert_false(owed)
	assert_lt(absf(_sim_time(offset, 120) - wall), TICK + 1e-6, "and it is back on the wall clock")


# ── A new session ────────────────────────────────────────────────────────────

# Every player joins out of his own free play. A tick clock still on that
# session's time stamps his inputs in the host's future, and the host refuses
# them until its own clock catches up.
func test_a_new_session_starts_the_tick_clock_over() -> void:
	var nm: Node = autofree(NetworkManagerScript.new())
	nm.is_host = true
	nm._restart_clocks(SimClock.ticks_usec() - 60_000_000)
	nm._advance_sim_tick()
	assert_almost_eq(nm.sim_time() as float, 60.0, 0.05, "a minute into free play")
	nm._restart_clocks(SimClock.ticks_usec())
	nm._advance_sim_tick()
	assert_almost_eq(nm.sim_time() as float, nm.local_time() as float, 0.05)


func test_nothing_moves_the_session_clock_alone() -> void:
	var src: String = FileAccess.get_file_as_string("res://Scripts/networking/network_manager.gd")
	assert_eq(src.count("_session_start_us = "), 1,
			"only _restart_clocks may set it, or the tick clock is left behind")
