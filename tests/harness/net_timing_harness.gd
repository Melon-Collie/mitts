class_name NetTimingHarness
extends RefCounted

const NetworkManagerScript := preload("res://Scripts/networking/network_manager.gd")

# Deterministic simulation of the INPUT TIMING PIPELINE — the seam every netcode
# defect found so far has actually lived in.
#
# Not a physics harness. Nothing here skates or shoots. It models the plumbing:
# how a client's physics steps are scheduled against its render loop, what
# instant each input is stamped with, how the link delays/reorders/drops the
# batch, how the host dedupes and gates consumption, and how overdue each input
# is when the host pops it. Those are clocks, queues, buffers and ordering — and clocks, queues,
# buffers and ordering are where the bugs have been.
#
# It exists because the alternative is finding these by feel. Every defect in
# this area so far surfaced from reading code or reading telemetry after a
# session, one at a time, months apart. An assertion that fails in 20 seconds is
# a different development loop.
#
# THE CRITICAL PROPERTY: the harness can reproduce the KNOWN bug. `StampMode`
# switches between the legacy wall-clock stamping and the shipping tick-domain
# clock, and the suite asserts that the legacy mode loses inputs while the
# current one does not. A harness that only ever passes proves nothing about the
# next defect; one that fails on demand has teeth.
#
# Real code under test, not reimplementations:
#   - NetworkManager.next_sim_offset  (the tick-domain slew)
#   - ClockSync.input_lead_for_rtt  (the stamp lead)
# The dedupe, gate and drain rules mirror RemoteController; they live in a Node
# that can't be stood up headless, and the mirrors are pinned to the same
# constants so a divergence shows up as a failing expectation rather than drift.

const _ClockSyncScript: GDScript = preload("res://Scripts/networking/clock_sync.gd")

# Mirrors of RemoteController's queue policy. Sourced from the class consts so a
# change there is a change here.
const DRAIN_TRIGGER_S: float = RemoteController._DRAIN_TRIGGER_S
const DRAIN_TARGET_S: float = RemoteController._DRAIN_TARGET_S


const BATCH_FRAMES: int = 12  # NetworkManager's redundancy on a link losing under 10%


const PING_INTERVAL_S: float = NetworkManagerScript._PING_INTERVAL


enum StampMode {
	WALL_CLOCK,   # legacy: Time.get_ticks_msec() at 1 ms resolution
	TICK_DOMAIN,  # shipping: NetworkManager.sim_time()
}

enum LeadMode {
	MARGIN_ONLY,  # legacy: the fixed margin alone, as if the trip rode inside the clock
	RTT,          # shipping: ClockSync.input_lead_for_rtt — the trip plus the margin
}


# When the client ships the inputs its ticks made.
enum SendMode {
	TIMER,  # legacy: a timer of its own at the input rate, so up to a tick after the input
	TICK,   # shipping: the end of every frame that ran a tick
}


class Config:
	var send_mode: SendMode = SendMode.TICK
	# TIMER only: how far into its interval the timer is as the first tick runs, 0..1.
	var timer_phase: float = 0.0
	# The lead's margin over the trip, s; negative takes the shipping one.
	var margin_s: float = -1.0
	var client_fps: float = 60.0
	var host_fps: float = 60.0
	var physics_hz: float = float(Constants.PHYSICS_TICK)
	var rtt_ms: float = 30.0
	var jitter_ms: float = 0.0
	var loss_pct: float = 0.0
	var duration_s: float = 5.0
	var stamp_mode: StampMode = StampMode.TICK_DOMAIN
	var rng_seed: int = 12345
	var lead_mode: LeadMode = LeadMode.RTT
	# How far each frame strays from the even interval, as a share of it, and how
	# long a hitch each peer takes every `hitch_every_s` (0: none).
	var frame_wobble: float = 0.0
	var hitch_ms: float = 0.0
	var hitch_every_s: float = 0.0
	# How far over the real one the client's first RTT reads, until it settles at 3 s.
	var rtt_first_over_ms: float = 0.0
	# Whether the host plays two inputs in a tick to catch a slipped queue up.
	var catch_up: bool = true
	# Whether the client follows the margin the host measures (host_ping's path).
	var adaptive: bool = false
	# Movement is locked from lock_at_s for lock_s, the one time a margin may fall.
	var lock_at_s: float = INF
	var lock_s: float = 3.0
	# Results count from here on.
	var measure_from_s: float = 0.0


class Result:
	var produced: int = 0            # inputs the client's physics steps generated
	var sent: int = 0                # batches that survived the link
	var deduped: int = 0             # dropped as a TRUE duplicate (same stamp already queued)
	var late_drops: int = 0          # arrived after that instant was already consumed
	var consumed: int = 0            # actually applied
	var starvations: int = 0         # live ticks with no input due, after the first
	var drains: int = 0              # backlog drain fired
	var drained_inputs: int = 0      # inputs acked-without-applying by the drain
	var lead_ms: float = 0.0         # the stamp lead the client ran
	var late_inputs: int = 0         # read after their stamp was due, played or not
	var catch_ups: int = 0
	var margin_ms: float = 0.0       # the margin in the stamps at the end
	var need_ms: float = 0.0         # the margin the host measured at the end
	var margins_ms := PackedFloat64Array()  # every margin the client took up, in order
	var overdue_mean_ms: float = 0.0
	var overdue_max_ms: float = 0.0
	var queue_depth_max: int = 0
	var colliding_stamps: int = 0    # consecutive stamps that were not distinguishable

	func summary() -> String:
		return ("produced=%d sent=%d deduped=%d late=%d consumed=%d collisions=%d "
				+ "starve=%d drains=%d lead=%.1fms overdue_mean=%.1fms qmax=%d") % [
				produced, sent, deduped, late_drops, consumed, colliding_stamps,
				starvations, drains, lead_ms, overdue_mean_ms, queue_depth_max]


# A batch: every input's stamp from `first` (its place in the order they were
# made) on. The client repeats its newest BATCH_FRAMES in each.
class _Packet:
	var first: int = 0
	var stamps := PackedFloat64Array()
	var margin_s: float = 0.0
	var arrive_wall: float = 0.0


# A peer's physics scheduling. The whole point: Godot accumulates elapsed real
# time inside the main loop and runs however many fixed steps fit, THEN renders.
# So at 60 fps with a 120 Hz tick, two steps execute back to back and both
# observe the SAME wall clock — which is the entire bug this harness was built
# to catch.
class _Peer:
	var wall: float = 0.0
	var _accum: float = 0.0
	var _step: float = 0.0
	var _frame: float = 0.0
	# Tick-domain clock state (mirrors NetworkManager's, using its real slew).
	var sim_ticks: int = 0
	var sim_offset: float = 0.0
	var sim_started: bool = false
	var sim_resync_pending: bool = false
	var wobble: float = 0.0
	var hitch_s: float = 0.0
	var hitch_every_s: float = 0.0
	var _next_hitch: float = INF
	var _rng: RandomNumberGenerator
	# Wall clock as the engine actually exposes it: 1 ms resolution.
	var wall_offset: float = 0.0

	func _init(fps: float, physics_hz: float, clock_offset: float) -> void:
		_step = 1.0 / physics_hz
		_frame = 1.0 / fps
		wall_offset = clock_offset

	func stray(cfg: Config, rng: RandomNumberGenerator) -> void:
		_rng = rng
		wobble = cfg.frame_wobble
		hitch_s = cfg.hitch_ms / 1000.0
		hitch_every_s = cfg.hitch_every_s
		if hitch_every_s > 0.0:
			_next_hitch = rng.randf_range(0.5, 1.0) * hitch_every_s

	func frame_interval() -> float:
		if wall >= _next_hitch:
			_next_hitch += hitch_every_s
			return hitch_s
		if wobble <= 0.0:
			return _frame
		return _frame * (1.0 + _rng.randf_range(-wobble, wobble))

	# Advance this peer to a point on the SHARED wall timeline and return how many
	# physics steps that frame ran. Every step inside the returned count observes
	# the same wall clock — which is the entire effect being modelled.
	func advance_to(new_wall: float) -> int:
		_accum += new_wall - wall
		wall = new_wall
		var steps: int = 0
		while _accum >= _step:
			_accum -= _step
			steps += 1
		return steps

	# What Time.get_ticks_msec() would report: quantized to 1 ms.
	func wall_now() -> float:
		return floorf((wall + wall_offset) * 1000.0) / 1000.0

	func advance_sim_tick() -> void:
		var w: float = wall_now()
		if not sim_started:
			sim_started = true
			sim_ticks = 0
			sim_offset = w
			return
		sim_ticks += 1
		# One step a frame: the harness models no catch-up burst.
		var resync: bool = NetworkManagerScript.sim_resync_now(
				sim_offset, sim_ticks, w, true, sim_resync_pending)
		sim_resync_pending = NetworkManagerScript.sim_resync_carried(
				sim_offset, sim_ticks, w, true, sim_resync_pending)
		sim_offset = NetworkManagerScript.next_sim_offset(sim_offset, sim_ticks, w, resync)

	func sim_now() -> float:
		if not sim_started:
			return wall_now()
		return float(sim_ticks) * Constants.TICK_DURATION + sim_offset


var _rng := RandomNumberGenerator.new()


func run(cfg: Config) -> Result:
	var res := Result.new()
	_rng.seed = cfg.rng_seed

	var one_way: float = cfg.rtt_ms / 2000.0
	# Both peers share a clock ORIGIN because a real client's estimated_host_time()
	# is already NTP-corrected onto the host's timeline — the raw offset is removed
	# before anything here reads it. Modelling an uncorrected offset would simulate
	# a state the system never occupies. What still differs, and is the point, is
	# the two peers' FRAME cadence.
	var client := _Peer.new(cfg.client_fps, cfg.physics_hz, 0.0)
	var host := _Peer.new(cfg.host_fps, cfg.physics_hz, 0.0)
	client.stray(cfg, _rng)
	host.stray(cfg, _rng)

	# The round trips a client measures carry the mean jitter of both ways.
	var lead: float = _ClockSyncScript.input_lead_for_rtt(cfg.rtt_ms + cfg.jitter_ms) \
			if cfg.lead_mode == LeadMode.RTT else _ClockSyncScript.INPUT_LEAD_SEC
	if cfg.margin_s >= 0.0:
		lead += cfg.margin_s - _ClockSyncScript.INPUT_LEAD_SEC
	res.lead_ms = lead * 1000.0

	# The client's half of the margin: the shipping ClockSync, its RTT known.
	var clock: RefCounted = _ClockSyncScript.new()
	clock.is_ready = true
	clock.rtt_ms = cfg.rtt_ms + cfg.jitter_ms + cfg.rtt_first_over_ms
	if cfg.margin_s >= 0.0:
		clock._margin = cfg.margin_s
		clock._margin_target = cfg.margin_s
	# The host's half, and the ping its answer rides.
	var estimator := InputMarginEstimator.new(Constants.PHYSICS_TICK)
	var slip := InputSlip.new(Constants.TICK_DURATION)
	var next_ping: float = PING_INTERVAL_S
	var asked_at: float = INF
	var asked: float = 0.0

	var in_flight: Array[_Packet] = []
	var queue: Array[float] = []          # stamps, sorted
	var last_processed: float = -INF
	var stood_in_to: float = -INF
	var last_stamp: float = -INF
	var made := PackedFloat64Array()      # every stamp, in order
	var known: Dictionary[int, bool] = {} # the inputs the host has met
	var send_timer: float = cfg.timer_phase / cfg.physics_hz
	var same_stamp: float = 0.5 / cfg.physics_hz
	var overdue_sum: float = 0.0
	var overdue_n: int = 0

	# Shared wall timeline: each peer's frames fire when they are due, so two peers
	# at different framerates stay on ONE clock. Driving both once per iteration
	# instead lets their wall times diverge, which silently invalidates every
	# queue-depth and starvation assertion downstream.
	const EPS: float = 1e-9
	var t: float = 0.0
	var c_next: float = client.frame_interval()
	var h_next: float = host.frame_interval()
	while true:
		t = minf(c_next, h_next)
		if t > cfg.duration_s:
			break
		var locked: bool = t >= cfg.lock_at_s and t < cfg.lock_at_s + cfg.lock_s
		var counts: bool = t >= cfg.measure_from_s and not locked
		if cfg.adaptive and t >= next_ping:
			next_ping += PING_INTERVAL_S
			if estimator.is_ready():
				asked = estimator.target_s()
				asked_at = t + one_way
		if t >= asked_at:
			asked_at = INF
			clock.set_margin_target(asked)

		if c_next <= t + EPS:
			c_next += client.frame_interval()
			var made_before: int = made.size()
			for _s: int in client.advance_to(t):
				client.advance_sim_tick()
				if t >= 3.0:
					clock.rtt_ms = cfg.rtt_ms + cfg.jitter_ms
				if cfg.adaptive or cfg.rtt_first_over_ms > 0.0:
					var had: float = clock._margin
					clock.advance_input_lead(locked)
					lead = clock.current_input_lead_s()
					if clock._margin != had:
						res.margins_ms.append(clock._margin * 1000.0)
				var stamp: float = client.sim_now() \
						if cfg.stamp_mode == StampMode.TICK_DOMAIN else client.wall_now()
				stamp += lead
				res.produced += 1
				# Distinguishability on the 0.1 ms wire grid — the property the
				# host's strictly-greater dedupe depends on.
				if last_stamp > -INF and absf(stamp - last_stamp) < 0.0001:
					res.colliding_stamps += 1
				last_stamp = stamp
				made.append(stamp)
			var send: bool = made.size() > made_before
			if cfg.send_mode == SendMode.TIMER:
				var interval: float = 1.0 / cfg.physics_hz
				send_timer += client.frame_interval()
				send = send_timer >= interval
				if send:
					send_timer = minf(send_timer - interval, interval)
			if send and not made.is_empty() \
					and not (cfg.loss_pct > 0.0 and _rng.randf() * 100.0 < cfg.loss_pct):
				var pkt := _Packet.new()
				pkt.first = maxi(made.size() - BATCH_FRAMES, 0)
				pkt.stamps = made.slice(pkt.first)
				pkt.margin_s = lead - one_way - cfg.jitter_ms / 2000.0
				var jitter: float = 0.0
				if cfg.jitter_ms > 0.0:
					jitter = _rng.randf_range(0.0, cfg.jitter_ms / 1000.0)
				pkt.arrive_wall = t + one_way + jitter
				in_flight.append(pkt)
				res.sent += 1

		if h_next <= t + EPS:
			h_next += host.frame_interval()
			for _s: int in host.advance_to(t):
				host.advance_sim_tick()
				var now: float = host.sim_now() \
						if cfg.stamp_mode == StampMode.TICK_DOMAIN else host.wall_now()

				# Delivery + the host's strictly-greater dedupe.
				var still: Array[_Packet] = []
				for pkt: _Packet in in_flight:
					if pkt.arrive_wall > t:
						still.append(pkt)
						continue
					# Mirrors RemoteController.receive_input_batch: an input whose
					# instant has already been played is gone, but one that merely
					# arrives OUT OF ORDER is still new and gets inserted. Counted
					# apart: a late drop is an honest late packet, a different input
					# under a stamp already queued is a stamping bug.
					for i: int in pkt.stamps.size():
						if known.has(pkt.first + i):
							continue
						known[pkt.first + i] = true
						var got: float = pkt.stamps[i]
						# Read after the ticks of the frame before, as the RPC is.
						var slack: float = got - (now - 1.0 / cfg.physics_hz)
						if not locked:
							estimator.note(pkt.margin_s, slack)
						if counts and slack <= 0.0:
							res.late_inputs += 1
						if got <= maxf(last_processed, stood_in_to + same_stamp):
							res.late_drops += 1
						elif queue.has(got):
							res.deduped += 1
						else:
							queue.append(got)
				in_flight = still
				queue.sort()
				res.queue_depth_max = maxi(res.queue_depth_max, queue.size())

				# Backlog drain (mirrors RemoteController._drain_backlog).
				var trigger: float = RemoteController._DRAIN_LOCKED_S if locked else DRAIN_TRIGGER_S
				if queue.size() > 1 and now - queue[0] > trigger:
					res.drains += 0 if locked else 1
					var drain_to: float = now - (RemoteController._DRAIN_LOCKED_S if locked else DRAIN_TARGET_S)
					while queue.size() > 1 and queue[0] < drain_to:
						last_processed = queue.pop_front()
						res.drained_inputs += 1

				# Mirrors RemoteController._catch_up, through plain skating.
				if locked:
					slip.reset()
				elif cfg.catch_up and slip.wants_catch_up() \
						and queue.size() > 1 and queue[1] <= now:
					slip.reset()
					last_processed = queue.pop_front()
					res.catch_ups += 1

				# Consumption gate.
				if queue.is_empty() or queue[0] > now:
					if last_processed == -INF:
						continue
					res.starvations += 1 if counts else 0
					slip.reset()
					# Mirrors _stand_in_for_due_input: the tick counts as the input
					# that was due, which is dropped if it lands late.
					var due: float = last_processed + 1.0 / cfg.physics_hz
					if due <= now and (queue.is_empty() or queue[0] > due + same_stamp):
						last_processed = due
						stood_in_to = due
					continue
				var stamp: float = queue.pop_front()
				last_processed = stamp
				res.consumed += 1
				var overdue: float = now - stamp
				if locked:
					continue
				slip.note_played(overdue, 0.0 if estimator.is_ready() else RemoteController._UNMEASURED_SLIP_S)
				if not counts:
					continue
				overdue_sum += overdue
				overdue_n += 1
				res.overdue_max_ms = maxf(res.overdue_max_ms, overdue * 1000.0)

	res.margin_ms = (lead - one_way - cfg.jitter_ms / 2000.0) * 1000.0
	res.need_ms = estimator.need_s() * 1000.0
	res.overdue_mean_ms = (overdue_sum / float(maxi(overdue_n, 1))) * 1000.0
	return res
