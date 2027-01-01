extends GutTest

# The input-timing pipeline under a framerate x latency matrix.
#
# These are the assertions that would have caught the wall-clock stamping bug
# before it reached a playtest — and the reason to trust them is
# test_legacy_wall_stamping_loses_inputs below, which asserts the harness still
# REPRODUCES that bug when switched back to the old scheme. A harness that only
# ever passes is evidence of nothing.

const H := preload("res://tests/harness/net_timing_harness.gd")

# Deliberately includes rates that do NOT divide the physics tick (75,
# 100, 144): those produce an irregular 1-2-1-2 step pattern per frame, which is
# harder on the clock than a clean 2-per-frame.
const CLIENT_FPS: Array[float] = [30.0, 60.0, 75.0, 100.0, 144.0, 240.0]
const RTTS: Array[float] = [10.0, 30.0, 80.0, 160.0]


func _cfg(client_fps: float, rtt: float) -> RefCounted:
	var c: RefCounted = H.Config.new()
	c.client_fps = client_fps
	c.host_fps = 60.0  # the case that broke: host slower than its physics rate
	c.rtt_ms = rtt
	c.duration_s = 4.0
	return c


# ── The regression the harness exists for ────────────────────────────────────

func test_legacy_wall_stamping_loses_inputs_at_60fps() -> void:
	# Proof the harness has teeth. Under the old scheme two physics steps in one
	# rendered frame read the same 1 ms wall clock, produce the same stamp, and
	# the host's strictly-greater dedupe throws one away. If this test ever goes
	# green, the harness has stopped modelling the burst and every assertion
	# below it is worthless.
	var cfg: RefCounted = _cfg(60.0, 30.0)
	cfg.stamp_mode = H.StampMode.WALL_CLOCK
	var r: RefCounted = H.new().run(cfg)
	assert_gt(r.colliding_stamps, 0,
			"wall stamping must collide at 60 fps — else the burst is not modelled")
	assert_gt(r.deduped, 0, "collided stamps must be dropped by the dedupe: " + r.summary())


func test_tick_domain_stamping_never_collides_at_any_framerate() -> void:
	for fps: float in CLIENT_FPS:
		var r: RefCounted = H.new().run(_cfg(fps, 30.0))
		assert_eq(r.colliding_stamps, 0,
				"client %d fps: stamps must stay a tick apart — %s" % [int(fps), r.summary()])


# ── Delivery integrity ───────────────────────────────────────────────────────

func test_no_input_is_dropped_by_the_dedupe() -> void:
	# Every input that survives the link must be queued. A dedupe drop on a clean
	# link is a stamping bug, not a network event.
	for fps: float in CLIENT_FPS:
		for rtt: float in RTTS:
			var r: RefCounted = H.new().run(_cfg(fps, rtt))
			assert_eq(r.deduped, 0,
					"client %d fps @ %d ms: %s" % [int(fps), int(rtt), r.summary()])


# ── Queue health ─────────────────────────────────────────────────────────────

func test_backlog_drain_does_not_fire_on_a_healthy_link() -> void:
	# The drain is a lossy correction that costs the client a visible reconcile.
	# On a clean link it must never engage; if it does, either the trigger is
	# mistuned or inputs genuinely arrive late — and the whole point of tracking
	# it here is that those are different problems with different fixes.
	for fps: float in CLIENT_FPS:
		var r: RefCounted = H.new().run(_cfg(fps, 30.0))
		assert_eq(r.drains, 0,
				"client %d fps: drain fired on a clean link — %s" % [int(fps), r.summary()])


func test_queue_depth_stays_bounded() -> void:
	for fps: float in CLIENT_FPS:
		for rtt: float in RTTS:
			var r: RefCounted = H.new().run(_cfg(fps, rtt))
			assert_lt(r.queue_depth_max, 40,
					"client %d fps @ %d ms: %s" % [int(fps), int(rtt), r.summary()])


# ── The stamp lead ───────────────────────────────────────────────────────────

func test_a_margin_only_lead_lands_inputs_after_their_tick() -> void:
	# This half's teeth. A lead that leaves out the one-way trip — the belief
	# that estimated_host_time() already carries it — has inputs land after their
	# tick, where the host has played a stand-in and drops them. If this goes
	# green the harness has stopped modelling transit.
	var cfg: RefCounted = _cfg(60.0, 120.0)
	cfg.lead_mode = H.LeadMode.MARGIN_ONLY
	var short: RefCounted = H.new().run(cfg)
	assert_gt(short.late_drops, short.produced / 2, "margin-only must land late: " + short.summary())
	assert_gt(short.starvations, short.produced / 2, "and starve the host: " + short.summary())
	cfg.lead_mode = H.LeadMode.RTT
	var full: RefCounted = H.new().run(cfg)
	assert_lt(full.starvations, 5, "which the trip in the lead does not: " + full.summary())


func test_the_lead_keeps_inputs_on_time_at_every_rtt() -> void:
	# What remains is the host's frame quantization: a 60 fps frame runs up to
	# two ticks, so a pop lands up to two ticks after its due instant.
	var bound_ms: float = 2.0 * Constants.TICK_DURATION * 1000.0
	for fps: float in CLIENT_FPS:
		for rtt: float in RTTS:
			var r: RefCounted = H.new().run(_cfg(fps, rtt))
			assert_lt(r.overdue_mean_ms, bound_ms,
					"client %d fps @ %d ms: %s" % [int(fps), int(rtt), r.summary()])
			assert_eq(r.drains, 0,
					"client %d fps @ %d ms: %s" % [int(fps), int(rtt), r.summary()])


func test_overdue_is_not_inflated_by_render_cadence() -> void:
	# Pop-overdue must measure link lateness, not the host's frame cadence. Two
	# clients on the SAME link at very different framerates should measure
	# comparably; when they don't, render rate is leaking into the measurement.
	var slow: RefCounted = H.new().run(_cfg(60.0, 30.0))
	var fast: RefCounted = H.new().run(_cfg(240.0, 30.0))
	assert_lt(absf(slow.overdue_mean_ms - fast.overdue_mean_ms), 8.0,
			"overdue tracks framerate: 60fps=%s / 240fps=%s"
			% [slow.summary(), fast.summary()])


# ── Adverse conditions ───────────────────────────────────────────────────────

func test_jitter_and_loss_do_not_desynchronise_the_pipeline() -> void:
	var cfg: RefCounted = _cfg(60.0, 80.0)
	cfg.jitter_ms = 20.0
	cfg.loss_pct = 3.0
	var r: RefCounted = H.new().run(cfg)
	assert_eq(r.deduped, 0, "loss and jitter must not cause dedupe drops: " + r.summary())
	assert_lt(r.queue_depth_max, 60, r.summary())


# ── The send and the margin ──────────────────────────────────────────────────

# Live ticks a second the host had no input for, over a link with this much jitter
# each way: the worst of a 60 and a 144 fps host and of where a send timer starts.
func _starved_per_s(client_fps: float, send_mode: int, jitter_ms: float, loss_pct: float) -> float:
	var worst: float = 0.0
	for phase: float in [0.1, 0.35, 0.6, 0.85]:
		for host_fps: float in [60.2, 144.2]:
			var cfg: RefCounted = H.Config.new()
			cfg.client_fps = client_fps
			cfg.host_fps = host_fps
			cfg.rtt_ms = 60.0
			cfg.jitter_ms = jitter_ms
			cfg.loss_pct = loss_pct
			cfg.duration_s = 10.0
			cfg.send_mode = send_mode
			cfg.timer_phase = phase
			worst = maxf(worst, H.new().run(cfg).starvations / cfg.duration_s)
	return worst


func test_the_margin_covers_an_average_link_at_every_framerate() -> void:
	# 0.5/s is the healthy band docs/telemetry_dictionary.md gives.
	for fps: float in CLIENT_FPS:
		if fps < 60.0:
			continue
		var starved: float = _starved_per_s(fps + 0.3, H.SendMode.TICK, 16.0, 1.0)
		assert_lt(starved, 0.5, "client %d fps: %.2f starved ticks a second" % [int(fps), starved])


func test_a_send_timer_out_of_step_with_the_tick_eats_the_margin() -> void:
	# The teeth: the same margin, and inputs that wait for a timer of their own.
	var ticked: float = _starved_per_s(240.3, H.SendMode.TICK, 40.0, 6.0)
	var timed: float = _starved_per_s(240.3, H.SendMode.TIMER, 40.0, 6.0)
	assert_gt(timed, 2.0 * ticked + 0.5, "timer %.2f, tick %.2f" % [timed, ticked])


func test_a_frame_that_ran_a_tick_sends_and_only_that_one() -> void:
	var nm: Node = H.NetworkManagerScript.new()
	assert_false(nm.take_input_send(), "no tick yet")
	nm._physics_process(Constants.TICK_DURATION)
	nm._physics_process(Constants.TICK_DURATION)
	assert_true(nm.take_input_send(), "two ticks in a frame are one batch")
	assert_false(nm.take_input_send(), "and a frame without one sends nothing")
	nm.free()


# ── The margin measured for each client ──────────────────────────────────────

# Each way's jitter, loss %, and both ends' framerates, frames straying by a third.
const LINKS: Array[Array] = [[4.0, 0.0, 144.3, 144.2], [16.0, 1.0, 80.3, 80.2],
		[16.0, 1.0, 240.3, 90.2], [40.0, 6.0, 60.3, 60.2]]


func _uneven(link: Array, duration_s: float) -> RefCounted:
	var cfg: RefCounted = H.Config.new()
	cfg.jitter_ms = link[0]
	cfg.loss_pct = link[1]
	cfg.client_fps = link[2]
	cfg.host_fps = link[3]
	cfg.rtt_ms = 60.0
	cfg.frame_wobble = 0.3
	cfg.duration_s = duration_s
	return cfg


func test_the_measured_need_does_not_depend_on_the_margin() -> void:
	# What keeps it from being a loop: if this fails, the margin chases itself.
	for link: Array in LINKS:
		var needs: Array[float] = []
		for ticks: float in [1.0, 2.5, 4.0]:
			var cfg: RefCounted = _uneven(link, 30.0)
			cfg.margin_s = ticks * Constants.TICK_DURATION
			needs.append(H.new().run(cfg).need_ms)
		assert_almost_eq(needs[0], needs[1], 1.01, "%s" % [link])
		assert_almost_eq(needs[2], needs[1], 1.01, "%s" % [link])


func test_the_margin_settles_on_the_need_and_stays() -> void:
	for link: Array in LINKS:
		for start_ticks: float in [1.0, 4.0]:
			var cfg: RefCounted = _uneven(link, 90.0)
			cfg.margin_s = start_ticks * Constants.TICK_DURATION
			cfg.adaptive = true
			cfg.lock_at_s = 35.0
			cfg.measure_from_s = 40.0
			var res: RefCounted = H.new().run(cfg)
			var at: String = "%s from %.0f ticks: margin %.1f, need %.1f, moves %s" % [
					link, start_ticks, res.margin_ms, res.need_ms, res.margins_ms]
			var settled: float = clampf(res.need_ms + 2.0, Constants.TICK_DURATION * 1000.0,
					4000.0 * Constants.TICK_DURATION)
			assert_almost_eq(res.margin_ms, settled, 5.0, at)
			assert_lte(res.margins_ms.size(), 4, "it hunts: " + at)
			assert_lt(res.starvations / 50.0, 0.5, at)


func test_the_margin_falls_only_while_play_is_locked() -> void:
	var cfg: RefCounted = _uneven(LINKS[0], 50.0)
	cfg.adaptive = true
	var held: RefCounted = H.new().run(cfg)
	assert_almost_eq(held.margin_ms, H._ClockSyncScript.INPUT_LEAD_SEC * 1000.0, 0.01,
			"no stoppage, no fall")
	cfg.lock_at_s = 30.0
	cfg.measure_from_s = 35.0
	var fell: RefCounted = H.new().run(cfg)
	assert_lt(fell.margin_ms, held.margin_ms - 10.0)
	assert_lt(fell.overdue_mean_ms, 1.25 * Constants.TICK_DURATION * 1000.0,
			"the queue let go of what the margin did")


func test_a_queue_left_behind_catches_up() -> void:
	# A joiner's first round trip reads long, and its stamps move back as it
	# settles: as many inputs wait as before, each now due earlier.
	var cfg: RefCounted = _uneven(LINKS[1], 45.0)
	cfg.rtt_first_over_ms = 60.0
	cfg.measure_from_s = 30.0
	var with: RefCounted = H.new().run(cfg)
	cfg.catch_up = false
	var without: RefCounted = H.new().run(cfg)
	assert_gt(without.overdue_mean_ms, 20.0, "the teeth: left alone it stays. " + without.summary())
	assert_lt(with.overdue_mean_ms, 1.25 * Constants.TICK_DURATION * 1000.0, with.summary())
	assert_lte(with.catch_ups, 4, "a tick at a time, and no more than it needs")
