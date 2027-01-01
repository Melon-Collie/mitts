class_name RemoteController
extends SkaterController

# Host-side: the remote client's Shot Power Sensitivity, replicated at join and
# set by GameManager._on_player_spawned, so the host fires this player's wrister
# at the same power their own client predicted.
func shot_power_sensitivity() -> float:
	return net_shot_power_sensitivity

# (host_time: float, out: SkaterController.PuckView) -> void — reads the host's
# world-state buffer, leaving `out` untouched when it has no sample at that
# time. Injected by GameManager, which owns the buffer.
var _puck_history_provider: Callable = Callable()

func set_puck_history_provider(provider: Callable) -> void:
	_puck_history_provider = provider


# The puck this remote shooter was aiming at. Its client draws the loose puck on
# the render clock — host time plus its input lead, its input stamp — and its
# tick reads the puck the previous tick drew, so the swing stamped `S` was judged
# against the puck at `S` less one tick. That is the puck the host's own player
# reads off the live puck at the same point of a tick; it comes out of the buffer
# here because a remote's input can pop a frame or more overdue. Falls back to
# the live puck whenever the buffer has no sample (warmup, or a stamp older than
# the buffer).
func sample_shooter_puck_view(input: InputState, out: SkaterController.PuckView) -> void:
	super(input, out)
	if not _is_host or _puck_history_provider.is_null():
		return
	_puck_history_provider.call(input.host_timestamp - Constants.TICK_DURATION, out)


# The host arms this carrier's caught-one-timer window on the tick it grants the
# pickup; the carrier's own client arms it a one-way trip later and releases an
# input lead before the host sees it. Hold the host's deadline open by that
# offset so the client's honest window lands inside it, and the two cancel on
# the same input stamp. See ShotReleaseRules.one_timer_window_grace.
func one_timer_window_lag_grace() -> float:
	if not _is_host:
		return 0.0
	return ShotReleaseRules.one_timer_window_grace(
			float(NetworkManager.get_peer_ping_ms(net_peer_id)),
			NetworkManager.peer_input_lead_s(net_peer_id),
			1.0 / float(Constants.STATE_RATE))

@export var extrapolation_max_ms: float = 50.0
# Critically-damped smoothing time (s) for the remote body position. Larger =
# smoother corrections, more chase lag; smaller = snappier, jumpier.
@export var position_smooth_time: float = 0.05

var _input_queue: Array[InputState] = []
# The newest stamp a client's input has arrived with, played or not.
var _newest_received_ts: float = 0.0
# The newest stamp a fallback tick was counted as (_stand_in_for_due_input).
var _stood_in_to_ts: float = -INF
# The presses of inputs that landed after a fallback had stood in for them.
var _late_presses: InputState = InputState.new()
# Stamp set for the input dedupe, hoisted out of receive_input_batch (90 batches/s
# per client). Built lazily — see there — and never escapes the call.
var _input_dedupe_scratch: Dictionary = {}
var _fallback_input: InputState = InputState.new()
var _slip: InputSlip = InputSlip.new(Constants.TICK_DURATION)
var _margin_estimator: InputMarginEstimator = InputMarginEstimator.new(Constants.PHYSICS_TICK)
var _state_buffer: Array[BufferedSkaterState] = []
var is_extrapolating: bool = false

# Knockback lead (Lever B): a brief, self-zeroing forward bias on the interpolated
# position right after a credited check, so the victim's knockback reads as a sharp
# punch on remote screens instead of reading soft under the SmoothDamp stage.
# Applied as a final additive AFTER the position smoother (see _interpolate) so the
# offset is a 0→peak→0 pulse that never causes lasting divergence — it lurches the
# body into the hit direction immediately, then decays as the real (now less-delayed)
# knockback samples catch up and hand off. Magnitude and duration are feel-tunable.
var _knockback_lead_elapsed: float = -1.0  # < 0 means inactive
var _knockback_lead_offset: Vector3 = Vector3.ZERO  # peak offset = dir * meters
const _KNOCKBACK_LEAD_DURATION_S: float = 0.12
const _KNOCKBACK_LEAD_MAX_M: float = 0.22  # peak lead at a full-strength check
# Reused scratch objects for the per-tick interpolation lookup + output —
# allocating fresh ones each tick was measurable churn at the physics rate × 5 remotes.
var _scratch_bracket := BufferedStateInterpolator.BracketResult.new()
var _scratch_interp := SkaterNetworkState.new()
# Stage-3 forward-prediction scratch (see _interpolate): reused so the per-tick ×
# remotes intent-integration allocates nothing.
var _fp_result := SkaterMovementRules.ForwardResult.new()
# Critically-damped position smoother state (see _interpolate). Persistent across
# ticks; SmoothDamp tracks the moving render target so lead errors blend out.
var _smooth_pos: Vector3 = Vector3.ZERO
var _smooth_vel: Vector3 = Vector3.ZERO
var _smooth_initialized: bool = false
const _SMOOTH_SNAP_DIST: float = 2.0  # teleport/faceoff jump → snap, don't slide

func get_buffer_depth() -> int:
	return _state_buffer.size()

# Whether the player is asking to skate, as of the last input played.
func is_steering() -> bool:
	return not _fallback_input.move_vector.is_zero_approx()


func get_queue_depth() -> int:
	return _input_queue.size()

func apply_ghost_rpc(is_ghost: bool) -> void:
	if skater != null:
		skater.set_ghost(is_ghost)

# Called by GameManager when this remote skater is the victim of a credited check
# (Lever B). Starts the knockback-lead pulse, scaled by the
# hit's 0..1 hardness. No-op on the host (host drives remotes from input, not
# interpolation) and for a zero/degenerate hit direction.
func start_knockback_lead(hit_dir: Vector3, intensity: float) -> void:
	# A hit the local skater made is already drawn, by its own contact.
	if _is_host or (forecast != null and forecast.was_just_hit()):
		return
	var flat := Vector3(hit_dir.x, 0.0, hit_dir.z)
	if flat.length_squared() < 0.0001:
		return
	_knockback_lead_offset = flat.normalized() * (_KNOCKBACK_LEAD_MAX_M * clampf(intensity, 0.0, 1.0))
	_knockback_lead_elapsed = 0.0

# This body near the local skater, on a client; null on the host.
var forecast: ContactForecast = null


func setup(assigned_skater: Skater, assigned_puck: Puck, game_state: Node) -> void:
	super(assigned_skater, assigned_puck, game_state)
	if not _is_host:
		forecast = ContactForecast.new(self)
		skater.contact_predicted.connect(forecast.take_contact)


func newest_snapshot() -> SkaterNetworkState:
	return _state_buffer[-1].state


# Whether his snapshots still come: past a gap this long a forecast is a guess.
func can_forecast() -> bool:
	return not _state_buffer.is_empty() and NetworkManager.estimated_host_time() \
			- _state_buffer[-1].timestamp < _FORECAST_MAX_GAP_S


# His velocity after tick `tick` past `snap`, from `velocity`: his own stride,
# or the slide of a body that is down.
func stride_from(snap: SkaterNetworkState, velocity: Vector3, tick: int) -> Vector3:
	if snap.knockdown_timer <= 0.0:
		_integrate_from(snap, Vector3.ZERO, velocity, tick, 1)
		return _fp_result.velocity
	var left: float = snap.knockdown_timer - float(tick) * Constants.TICK_DURATION
	if left <= 0.0:
		return velocity
	return velocity.move_toward(Vector3.ZERO, Constants.TICK_DURATION
			* KnockdownFallRules.slide_friction(left, knockdown_getup_seconds, snap.stumbling,
					knockdown_friction, knockdown_getup_friction))


func pressed_velocity(body: PressBody, other: PressBody, velocity: Vector3) -> Vector3:
	return PressRules.press(body, other, velocity, _body_check_config(), Constants.TICK_DURATION)


# The instant the local player's own body occupies: where every remote is drawn.
func _shared_render_time() -> float:
	return NetworkManager.estimated_host_time() \
			+ LagCompRewind.clamped_lead_s(NetworkManager.get_input_lead_ms())


func _physics_process(delta: float) -> void:
	if skater == null:
		return
	if NetworkManager.is_replay_mode():
		return
	# Blade history for this tick, before any path below can move the stick. On
	# the host that includes the faceoff-prep aim-only sync and the skate-in
	# glide, neither of which runs _process_input, yet both feed the host's
	# swept-segment pickup/poke test. See Skater.capture_prev_blade_contact.
	skater.capture_prev_blade_contact()
	if _is_host:
		var t0: int = Time.get_ticks_usec()
		_drive_from_input(delta)
		HostCostProbe.record(HostCostProbe.Section.HUMAN_STEP, Time.get_ticks_usec() - t0)
	else:
		# Live interpolation owns this body's cosmetics, so the render-rate gait
		# hook must run. Clear _self_posing here: a replay driving this same skater
		# via apply_replay_state raises the flag (that path poses its own gait) and
		# nothing else lowers it on a client-rendered remote — _process_input, the
		# only other reset, never runs on this path — so a stuck flag makes the
		# render hook yield forever and freezes every remote's legs for the rest of
		# the match. Guarded by the is_replay_mode() early-return above, so this
		# only fires in live play.
		_self_posing = false
		if _knockback_lead_elapsed >= 0.0:
			_knockback_lead_elapsed += delta
		_interpolate(delta)
		# Cosmetic leg gait + lower-body yaw run at render rate (_render_pose_
		# update below, invoked from Skater._process). The goal-celebration timer
		# ages HERE at physics rate instead: the render gait is visibility-gated
		# and an off-screen remote still needs its celebration leg bounce to end.
		tick_celebration(delta)

# Render-rate cosmetic pose for a remote body (overrides SkaterController).
# Two sub-cases:
#  - Host-simulating this client's real inputs (_is_host): apply_facing already
#    wrote the leg-yaw.
#  - Client-rendering an interpolated remote: apply_facing never ran, so mirror
#    the gait's leg-yaw channels here — every frame, since the gait reads
#    LowerBody back.
func _render_pose_update(delta: float) -> void:
	if skater == null or _self_posing:
		return
	_skating.apply(delta)
	_apply_knockdown_fall()
	if not _is_host:
		skater.set_lower_body_lag(
				_skating.stop_yaw_offset + _skating.travel_align_yaw + _skating.shot_hip_yaw)
	# The head and the off hand are mesh (Skater.on_camera).
	if not skater.on_camera():
		return
	_pose.apply_head_tracking(delta)
	_ik.update_bottom_hand(delta)


static func _input_ts_less(a: InputState, b: InputState) -> bool:
	return a.host_timestamp < b.host_timestamp


# Returns this queue's DEDUPE WATERMARK: the newest stamp already known here,
# whether processed or still queued. The host's decoder skips records at or below
# it, so it never pays InputState.from_bytes for the redundant frames
# a batch carries for loss resilience. Reported by the caller, which owns the
# peer id (GameManager._on_input_batch_received).
func receive_input_batch(batch: Array[InputState]) -> float:
	# Reject inputs whose timestamps fall outside a plausible window around the
	# host clock. Legitimate timestamps land in [now - RTT, now + the input margin];
	# anything wildly outside is either a malicious peer or a desynced clock and
	# would otherwise sit in the queue indefinitely (future) or fail the gate
	# forever (past). The queue cap below already truncates older stragglers.
	const FUTURE_SLACK_S: float = 0.1   # the largest margin (44 ms) + slack for jitter / clock convergence
	const PAST_SLACK_S: float = 2.0     # generous: queue cap is ~0.5 s, this is 4x
	var now: float = NetworkManager.estimated_host_time()
	# The queue is kept sorted below, so its last entry is the newest stamp in it.
	# A record strictly newer than that cannot be a duplicate — which, behind the
	# host-side skip, is every record of a healthy batch — so the dedupe set is
	# built only if some record lands at or below the newest queued stamp.
	var newest_queued: float = -INF
	if not _input_queue.is_empty():
		newest_queued = _input_queue.back().host_timestamp
	var seen: Dictionary = _input_dedupe_scratch
	var seen_built: bool = false
	var out_of_order: bool = false
	_measure_margin(batch, now - PAST_SLACK_S)
	for state: InputState in batch:
		if state.host_timestamp <= maxf(last_processed_host_timestamp,
				_stood_in_to_ts + _SAME_STAMP_S):
			_keep_late_presses(state, now)
			continue
		if state.host_timestamp <= newest_queued:
			if not seen_built:
				seen_built = true
				seen.clear()
				for queued: InputState in _input_queue:
					seen[queued.host_timestamp] = true
			if seen.has(state.host_timestamp):
				continue
			# A gap fill: this lands before the queue's newest entry, so the
			# append below breaks the sort order and has to be repaired.
			out_of_order = true
		if state.host_timestamp < now - PAST_SLACK_S or state.host_timestamp > now + FUTURE_SLACK_S:
			continue
		_input_queue.append(state)
		_newest_received_ts = maxf(_newest_received_ts, state.host_timestamp)
		if seen_built:
			seen[state.host_timestamp] = true
		if state.host_timestamp > newest_queued:
			newest_queued = state.host_timestamp
	# Batches are chronological and the queue only grows at its newest end, so the
	# ordering is normally preserved by construction — sort only when a gap fill
	# actually broke it, rather than paying O(n log n) plus a fresh comparator
	# lambda on every batch.
	if out_of_order:
		_input_queue.sort_custom(_input_ts_less)
	var MAX_QUEUE_DEPTH: int = Constants.PHYSICS_TICK / 2  # ~0.5 s
	while _input_queue.size() > MAX_QUEUE_DEPTH:
		_input_queue.pop_front()
	# Never the ack: a stand-in moves it past inputs that have not arrived, and
	# their presses are still wanted.
	return _newest_received_ts


# How early each input met for the first time came in, against the margin it was
# stamped with. Live play only: a locked phase's inputs follow its own cadence.
func _measure_margin(batch: Array[InputState], oldest: float) -> void:
	if _game_state == null or _movement_locked():
		return
	var margin: float = NetworkManager.peer_input_margin_s(net_peer_id)
	var now: float = NetworkManager.sim_time()
	for state: InputState in batch:
		if state.host_timestamp > _newest_received_ts and state.host_timestamp > oldest:
			_margin_estimator.note(margin, state.host_timestamp - now)
	if _margin_estimator.is_ready():
		NetworkManager.ask_input_margin(net_peer_id, _margin_estimator.target_s())
		NetworkTelemetry.record_input_margin_need(_margin_estimator.need_s())


# An input already played, or whose tick has been. The second kind is met once,
# and only its presses are left to play.
func _keep_late_presses(late: InputState, now: float) -> void:
	if late.host_timestamp <= _newest_received_ts:
		return
	_newest_received_ts = late.host_timestamp
	if now - late.host_timestamp <= _DRAIN_STALE_SOLO_S:
		_late_presses.fold_edges_from(late)


# Counts this tick's fallback as the input that was due and has not come. The
# client made one for this instant: played as well when it lands, it would skate
# him a tick the client never did, and play every input after it a tick later
# than its stamp.
func _stand_in_for_due_input(now: float) -> void:
	var due: float = last_processed_host_timestamp + Constants.TICK_DURATION
	if last_processed_host_timestamp <= 0.0 or due > now:
		return
	if not _input_queue.is_empty() \
			and _input_queue.front().host_timestamp <= due + _SAME_STAMP_S:
		return
	last_processed_host_timestamp = due
	_stood_in_to_ts = due
	# Everything the tick reads by its input's stamp moves on with it: the puck as
	# the shooter saw it (sample_shooter_puck_view), a settle's deadline.
	_fallback_input.host_timestamp = due

# Backlog drain thresholds. Consumption is one input per tick and production is
# one per tick, so a queue that has slipped behind its stamps never catches up on
# its own. The client's stamps slewing back as its lead shrinks slip it a little
# a tick, and so does an input played after its fallback (which is why
# _stand_in_for_due_input drops it). Past the trigger, stale inputs are
# acked-without-applying down to the target, with edge flags (presses) folded
# into the next applied input so a press inside the dropped span still fires
# once. The client sees one reconcile correction for the dropped span.
#
# SIZING (measured on a 3-peer 5v5 host): the front pops ~12 ms overdue in
# steady state on a healthy queue. That is not lateness: when the host renders
# below the tick rate, physics ticks bunch two to a frame and a pop lands up to a
# frame after its due instant. Ordinary hitches add ~15-25 ms on top.
#
# A trigger inside that band fires 4-12/s on a perfectly healthy deep queue, and
# every fire discards real inputs the client already predicted with — one visible
# reconcile each. A target below the ~12 ms quantization floor is just as wrong:
# the very next frame reads as overdue again and re-arms the trigger.
#
# The trade is asymmetric and that decides the sizing: tolerating slip costs
# input LATENCY (invisible, bounded, and corrected when it grows); draining
# costs a visible correction. So the trigger sits above the quantization +
# hitch band and only catches a genuine ratchet, and the target lands clear of
# the quantization floor so one drain actually settles it.
const _DRAIN_TRIGGER_S: float = 0.067  # overdue past this engages the drain
const _DRAIN_TARGET_S: float = 0.017  # drained back to, clear of the ~12 ms floor
# A LONE input this stale is a phase-resume artifact (parked across a goal
# replay / intermission), not the freshest available intent — drop-and-ack it
# (fallback covers the tick) instead of applying seconds-old held state. Its
# presses are equally stale actions and are deliberately NOT carried.
const _DRAIN_STALE_SOLO_S: float = 0.25
# While movement is locked nobody skates, so a drain costs no correction and the
# queue is brought right up to date.
const _DRAIN_LOCKED_S: float = Constants.TICK_DURATION
# Stamps are a tick apart, so two this close name one input.
const _SAME_STAMP_S: float = 0.5 * Constants.TICK_DURATION
# Drains counted in telemetry only at jitter scale — a phase-resume flush is a
# designed catch-up, and counting it buried the ratchet-fix signal the metric
# exists to show.
const _DRAIN_TELEMETRY_MAX_S: float = 1.0
# How far behind a queue may sit before its client's margin is measured: what the
# margin may yet rise by, the only cushion a rough link has until it does.
const _UNMEASURED_SLIP_S: float = _ClockSyncScript.MAX_MARGIN_S - _ClockSyncScript.INPUT_LEAD_SEC
# The states an input may be played on top of another in (_catch_up).
const _PLAIN_STATES: Array[int] = [State.SKATING_WITHOUT_PUCK, State.SKATING_WITH_PUCK]


# `live` is false while movement is locked: the drain still runs there, but
# like the pop below it records nothing, since a locked phase's cadence says
# nothing about the link.
func _drain_backlog(now: float, live: bool = true) -> void:
	if _input_queue.is_empty():
		return
	# Lone-stale drop (see _DRAIN_STALE_SOLO_S).
	if _input_queue.size() == 1 			and now - _input_queue.front().host_timestamp > _DRAIN_STALE_SOLO_S:
		var solo: InputState = _input_queue.pop_front()
		last_processed_host_timestamp = solo.host_timestamp
		return
	if _input_queue.size() <= 1:
		return
	if now - _input_queue.front().host_timestamp \
			<= (_DRAIN_TRIGGER_S if live else _DRAIN_LOCKED_S):
		return
	var target: float = now - (_DRAIN_TARGET_S if live else _DRAIN_LOCKED_S)
	while _input_queue.size() > 1 and _input_queue.front().host_timestamp < target:
		var stale: InputState = _input_queue.pop_front()
		var overdue: float = now - stale.host_timestamp
		last_processed_host_timestamp = stale.host_timestamp
		# Record the lead here too. A drained input is BY DEFINITION the most
		# overdue one in the queue, so omitting it makes input_lead_ms
		# survivorship-biased — its max bounded by _DRAIN_TARGET_S, which reads as
		# mutually impossible next to a session draining several times a second.
		# Phase-resume artifacts stay out.
		if live and overdue <= _DRAIN_STALE_SOLO_S:
			NetworkTelemetry.record_input_lead(overdue)
		# Presses are edges the player committed — dropping the frame that carried
		# one must not eat the action. Held/absolute state (move vector, brake,
		# aim, elevation_level) is NOT carried: the next applied input holds the
		# current truth, which is the point of the drain. Presses older than the
		# stale-solo bound are phase artifacts and are dropped with their frame.
		if overdue <= _DRAIN_STALE_SOLO_S:
			(_input_queue.front() as InputState).fold_edges_from(stale)
		if live and overdue <= _DRAIN_TELEMETRY_MAX_S:
			NetworkTelemetry.record_input_drain()


# Plays one input on top of the tick's own when the queue sits behind its stamps.
# Both are inputs the client predicted with, so he sees no correction; everyone
# else sees a tick more of his travel, once. Only through plain skating: a press, a
# shot, a check or a fall gets ticks of its own.
func _catch_up(now: float, delta: float) -> void:
	if not _slip.wants_catch_up() or _input_queue.size() < 2 \
			or _input_queue[1].host_timestamp > now or not _is_plainly_skating() \
			or _input_queue[0].has_edges():
		return
	_slip.reset()
	var extra: InputState = _input_queue.pop_front()
	last_processed_host_timestamp = extra.host_timestamp
	_process_input(extra, delta)
	skater.step(delta)
	NetworkTelemetry.record_input_catch_up()


func _is_plainly_skating() -> bool:
	return _sm.get_state() in _PLAIN_STATES and not skater.is_knocked_down \
			and not skater.is_draw_tracking() and not skater.hit_committed


func _drive_from_input(delta: float) -> void:
	# Pop one input per physics tick so every client input gets simulated on the
	# host in order. last_processed_host_timestamp advances only for inputs that
	# were actually simulated — the client's reconcile filter drops confirmed inputs
	# from its replay history based on this value.
	# During locked phases drain the queue (advancing the ack) but don't apply
	# movement — stale input would contaminate server state and cause a velocity
	# burst when the phase lifts.
	#
	# Timestamp gate: only pop an input when its scheduled host time has arrived.
	# Without this, inputs are consumed immediately on arrival regardless of their
	# timestamp, so the queue empties between batches and fallback-input fires
	# every gap. Fall through when clock isn't ready to preserve behaviour during
	# NTP warmup.
	if NetworkManager.is_clock_ready():
		_drain_backlog(NetworkManager.sim_time(), not _movement_locked())
		if _movement_locked():
			_slip.reset()
		else:
			_catch_up(NetworkManager.sim_time(), delta)
	var input_due: bool = _input_queue.size() > 0 and (
			not NetworkManager.is_clock_ready() or
			_input_queue.front().host_timestamp <= NetworkManager.sim_time())
	if input_due:
		var input: InputState = _input_queue.pop_front()
		last_processed_host_timestamp = input.host_timestamp
		input.fold_edges_from(_late_presses)
		_late_presses.clear_edges()
		if not _movement_locked():
			# Recorded for LIVE pops only: locked-phase pops (faceoff prep,
			# celebrations) measure phase cadence, not link health, and would skew
			# the metric the input lead is judged by.
			# sim_time, not wall: overdue is stamp-vs-consumption, both tick-domain.
			# On wall time this reads the frame-bunching offset as lateness (see
			# NetworkManager's sim clock).
			var overdue: float = NetworkManager.sim_time() - input.host_timestamp
			NetworkTelemetry.record_input_lead(overdue)
			_slip.note_played(overdue, 0.0 if _margin_estimator.is_ready() else _UNMEASURED_SLIP_S)
		if not _movement_locked():
			_process_input(input, delta)
		elif not tick_faceoff_approach(delta):
			# Faceoff / intro skate-in glides the body to the dot (host-authoritative;
			# broadcasts to clients like any other motion). On arrival it returns
			# false and we fall back to the frozen aim-only sync below.
			skater.velocity = Vector3.ZERO
			tick_locked_celebration(delta)
			# FACEOFF_PREP: keep the host's view of this remote peer's stick in
			# sync with their mouse so world state broadcasts the right blade
			# position for everyone else to see. _process_input still doesn't
			# run, so body/shot inputs stay suppressed.
			if _blade_aim_allowed_in_lock():
				apply_blade_aim_only(input, delta)
		# The fallback replays through a queue gap: its presses must not re-fire
		# every tick. Held and absolute state (elevation_level) stays — holding
		# the last known level through a gap is exactly right.
		input.clear_edges()
		_fallback_input = input
	else:
		if _movement_locked():
			if not tick_faceoff_approach(delta):
				skater.velocity = Vector3.ZERO
				tick_locked_celebration(delta)
				if _blade_aim_allowed_in_lock():
					# Keep the stick on the most recent mouse aim we have — stale
					# but better than freezing mid-swing while the input queue gaps.
					apply_blade_aim_only(_fallback_input, delta)
			return
		# Empty, or the front not due yet: either way no input for this tick, the
		# fallback runs, and the client may pay a reconcile for it.
		NetworkTelemetry.record_input_starvation()
		_slip.reset()
		if NetworkManager.is_clock_ready():
			_stand_in_for_due_input(NetworkManager.sim_time())
		_process_input(_fallback_input, delta)


func apply_network_state(state: SkaterNetworkState, host_ts: float) -> void:
	if _is_host:
		return
	match BufferedStateInterpolator.intake(_state_buffer, host_ts, state):
		BufferedStateInterpolator.Intake.OUT_OF_ORDER:
			NetworkTelemetry.record_ooo_drop()
			return
		BufferedStateInterpolator.Intake.REPLACED:
			return
	# Recycle the evicted front entry as the new back one instead of allocating a
	# fresh wrapper per packet (see PuckController.apply_state). Safe because the
	# interpolation bracket is re-derived from the buffer every tick before use,
	# so no consumer holds a wrapper across frames.
	var buffered: BufferedSkaterState
	if _state_buffer.size() >= 30:
		buffered = _state_buffer.pop_front()
	else:
		buffered = BufferedSkaterState.new()
	buffered.timestamp = host_ts
	buffered.state = state
	_state_buffer.append(buffered)


# Where the HOST had this skater at host_time, from the interpolation buffer: what
# the keeper's prediction plays its ticks against (GameKeeperWorld). Returns a
# shared scratch (read it before the next call), or null when the buffer can't
# bracket the time (warmup / gap). Separate bracket scratch from _interpolate so
# a sample can't clobber the live render bracket.
var _sample_bracket: BufferedStateInterpolator.BracketResult = BufferedStateInterpolator.BracketResult.new()
var _sample_scratch: SkaterNetworkState = SkaterNetworkState.new()

func sample_state_at(host_time: float) -> SkaterNetworkState:
	if _state_buffer.is_empty():
		return null
	var bracket: BufferedStateInterpolator.BracketResult = BufferedStateInterpolator.find_bracket(
			_state_buffer, host_time, _sample_bracket)
	if bracket == null:
		return null
	if bracket.is_extrapolating:
		# The keeper's ticks run ahead of the snapshots, so this is the steady
		# state. Never freeze at the newest sample here (except past
		# _SAMPLE_PREDICT_MAX_S): the keeper would read a man a trip and more behind
		# the puck beside him.
		var newest: SkaterNetworkState = bracket.to_state
		_sample_scratch.position = newest.position
		_sample_scratch.velocity = newest.velocity
		_sample_scratch.shot_state = newest.shot_state
		_sample_scratch.is_ghost = newest.is_ghost
		_predict_sample_forward(newest, bracket.extrapolation_dt)
	else:
		var f: SkaterNetworkState = bracket.from_state
		var to: SkaterNetworkState = bracket.to_state
		_sample_scratch.position = BufferedStateInterpolator.hermite(
				f.position, f.velocity, to.position, to.velocity, bracket.t, bracket.bracket_dt)
		_sample_scratch.velocity = f.velocity.lerp(to.velocity, bracket.t)
		# Discrete fields from the newer endpoint, as the host's rewind
		# (StateBufferManager._interpolate_skater) and this client's render take them.
		_sample_scratch.shot_state = to.shot_state
		_sample_scratch.is_ghost = to.is_ghost
	return _sample_scratch


# Beyond this the buffer is too stale to project honestly and the sample freezes
# at the newest snapshot instead — the deep-loss fallback. The steady gap is the
# input lead plus the snapshot's one-way trip plus up to a broadcast interval, so
# the cap is that on the slowest link the lead covers, with one more broadcast
# for a lost packet: under it a slow link's every sample would freeze.
const _ClockSyncScript: GDScript = preload("res://Scripts/networking/clock_sync.gd")
const _SAMPLE_PREDICT_MAX_S: float = _ClockSyncScript.MAX_INPUT_LEAD_SEC \
		+ _ClockSyncScript.MAX_ONE_WAY_S + 2.0 / Constants.STATE_RATE
# Snapshots leave every broadcast interval and take the trip here to arrive.
const _FORECAST_MAX_GAP_S: float = _ClockSyncScript.MAX_ONE_WAY_S + 4.0 / Constants.STATE_RATE


# The last projection `_predict_sample_forward` made: the snapshot and config it
# ran from, how many ticks it covered, and where it ended. The keeper's replay
# asks for the same snapshot one tick further per replayed tick, so the next
# request resumes here instead of re-integrating from the snapshot. Holding the snapshot
# keeps it alive, so identity cannot alias a newer one.
var _fwd_from: SkaterNetworkState = null
var _fwd_cfg: SkaterMovementRules.MovementConfig = null
var _fwd_ticks: int = 0
var _fwd_position: Vector3 = Vector3.ZERO
var _fwd_velocity: Vector3 = Vector3.ZERO


# Advances `_sample_scratch` from `newest` by `dt` using the shared movement
# integration — the same primitive/decay/has_puck=false convention as
# `_interpolate`'s stage-3 lead and `LagCompRewind.forward_predict_skater`, so all
# three reconstruct a free remote body identically. Facing is held (matching both), and
# the intent fields come from the snapshot the wire already quantized, so no
# re-quantization is needed here (unlike the host-side helper, which reads raw
# analog bot intent).
func _predict_sample_forward(newest: SkaterNetworkState, dt: float) -> void:
	if dt <= 0.0 or dt > _SAMPLE_PREDICT_MAX_S or not is_finite(dt):
		return
	var ticks: int = roundi(dt * float(Constants.PHYSICS_TICK))
	if ticks <= 0:
		return
	var cfg: SkaterMovementRules.MovementConfig = _movement_config()
	var first_tick: int = 0
	var pos: Vector3 = newest.position
	var vel: Vector3 = newest.velocity
	if newest == _fwd_from and cfg == _fwd_cfg and _fwd_ticks <= ticks:
		first_tick = _fwd_ticks
		pos = _fwd_position
		vel = _fwd_velocity
	_integrate_from(newest, pos, vel, first_tick, ticks - first_tick)
	# The cache holds the raw integration, so a resumed run continues from it; the
	# downed slide is a correction to each window's result, not part of the state.
	_fwd_from = newest
	_fwd_cfg = cfg
	_fwd_ticks = ticks
	_fwd_position = _fp_result.position
	_fwd_velocity = _fp_result.velocity
	_correct_forward(newest, float(ticks) / float(Constants.PHYSICS_TICK))
	_sample_scratch.position = _fp_result.position
	_sample_scratch.velocity = _fp_result.velocity


# Fills _fp_result with `ticks` ticks of `snap`'s stride from `pos` and `vel`, the
# first of them `first_tick` past the snapshot.
func _integrate_from(snap: SkaterNetworkState, pos: Vector3, vel: Vector3, first_tick: int,
		ticks: int) -> void:
	var heading: float = atan2(snap.facing.x, snap.facing.y)
	var posture: SkaterMovementRules.Posture = SkaterMovementRules.posture_of(
			snap.stance_active, snap.hit_committed)
	var nm: RefCounted = native_movement()
	if nm != null:
		nm.integrate_forward(pos, vel, snap.move_intent, heading, false, snap.brake_intent, posture,
				Constants.TICK_DURATION, ticks, Constants.FORWARD_PREDICT_INTENT_DECAY_TICKS,
				snap.stagger_timer, true, first_tick)
		_fp_result.position = nm.get_forward_position()
		_fp_result.velocity = nm.get_forward_velocity()
	else:
		SkaterMovementRules.integrate_forward(pos, vel, snap.move_intent, heading, false,
				snap.brake_intent, posture, _movement_config(), Constants.TICK_DURATION, ticks,
				Constants.FORWARD_PREDICT_INTENT_DECAY_TICKS, _fp_result, snap.stagger_timer,
				_body_check_config(), first_tick)


# A snapshot's downed slide over a forward window, on _fp_result — the
# correction LagCompRewind makes host-side too (render == rewind).
func _correct_forward(snap: SkaterNetworkState, window_s: float) -> void:
	if snap.knockdown_timer > 0.0:
		slide_down_forward(_fp_result, snap, window_s)


func _interpolate(delta: float) -> void:
	# Shared delay (NetworkManager) keeps the goalie and other remotes on the same
	# timeline. The buffer lookup itself is a pure interpolate-in-the-past at a
	# full interp_delay behind host-present; the forward prediction further down
	# is what carries this body toward the shared render instant.
	var interp_delay: float = NetworkManager.get_interpolation_delay()
	var render_time: float = NetworkManager.estimated_host_time() \
			- interp_delay
	var bracket: BufferedStateInterpolator.BracketResult = BufferedStateInterpolator.find_bracket(
			_state_buffer, render_time, _scratch_bracket)
	is_extrapolating = bracket != null and bracket.is_extrapolating
	if bracket == null:
		return
	# Reused scratch (per-tick path): both branches below write every field that
	# _apply_state_to_skater reads, so no stale value can leak across ticks.
	var interpolated := _scratch_interp
	if bracket.is_extrapolating:
		var dt: float = minf(bracket.extrapolation_dt, extrapolation_max_ms / 1000.0)
		var newest: SkaterNetworkState = bracket.to_state
		interpolated.position = newest.position + newest.velocity * dt
		interpolated.velocity = newest.velocity
		# blade_position and top_hand_position are in upper_body local space;
		# velocity is world space — do not advance them here. The scene graph
		# moves their world positions when body position advances above.
		interpolated.blade_position = newest.blade_position
		interpolated.top_hand_position = newest.top_hand_position
		interpolated.upper_body_rotation_y = newest.upper_body_rotation_y + newest.upper_body_angular_velocity * dt
		var extrap_fa: float = atan2(newest.facing.x, newest.facing.y) + newest.facing_angular_velocity * dt
		interpolated.facing = Vector2(sin(extrap_fa), cos(extrap_fa))
		interpolated.facing_angular_velocity = newest.facing_angular_velocity
		interpolated.upper_body_angular_velocity = newest.upper_body_angular_velocity
		interpolated.is_ghost = newest.is_ghost
		interpolated.elevation_level = newest.elevation_level
		interpolated.copy_stick_play_from(newest)
		interpolated.slapshot_pin_offset = newest.slapshot_pin_offset
		interpolated.shot_state = newest.shot_state
		interpolated.shot_charge = newest.shot_charge
		interpolated.stagger_timer = newest.stagger_timer
		interpolated.knockdown_timer = newest.knockdown_timer
		interpolated.move_intent = newest.move_intent
		interpolated.brake_intent = newest.brake_intent
		interpolated.hit_committed = newest.hit_committed
		interpolated.stance_active = newest.stance_active
		interpolated.blade_side = newest.blade_side
		interpolated.balance_tilt = newest.balance_tilt
		interpolated.balance_tilt_vel = newest.balance_tilt_vel
		interpolated.torso_lean = newest.torso_lean
		interpolated.posture_lean = newest.posture_lean
		interpolated.recoil_dir = newest.recoil_dir
	else:
		var from_state: SkaterNetworkState = bracket.from_state
		var to_state: SkaterNetworkState = bracket.to_state
		var t: float = bracket.t
		var dt: float = bracket.bracket_dt
		interpolated.position = BufferedStateInterpolator.hermite(from_state.position, from_state.velocity,
				to_state.position, to_state.velocity, t, dt)
		interpolated.velocity = from_state.velocity.lerp(to_state.velocity, t)
		interpolated.blade_position = from_state.blade_position.lerp(to_state.blade_position, t)
		interpolated.top_hand_position = from_state.top_hand_position.lerp(to_state.top_hand_position, t)
		interpolated.upper_body_rotation_y = BufferedStateInterpolator.hermite_angle(
				from_state.upper_body_rotation_y, from_state.upper_body_angular_velocity,
				to_state.upper_body_rotation_y, to_state.upper_body_angular_velocity, t, dt)
		var interp_fa: float = BufferedStateInterpolator.hermite_angle(
				atan2(from_state.facing.x, from_state.facing.y), from_state.facing_angular_velocity,
				atan2(to_state.facing.x, to_state.facing.y), to_state.facing_angular_velocity, t, dt)
		interpolated.facing = Vector2(sin(interp_fa), cos(interp_fa))
		# Boolean/enum fields can't be lerped; take the freshest value so
		# ghost-mode and shot-pose toggles flow through to remote skaters
		# without a one-broadcast delay. Every such field must be copied here —
		# _apply_state_to_skater writes the scratch's type defaults otherwise.
		interpolated.is_ghost = to_state.is_ghost
		interpolated.elevation_level = to_state.elevation_level
		interpolated.copy_stick_play_from(to_state)
		interpolated.slapshot_pin_offset = from_state.slapshot_pin_offset.lerp(
				to_state.slapshot_pin_offset, t)
		interpolated.shot_state = to_state.shot_state
		# Charge is a scalar — lerp it so the remote's stick-flex load bow
		# grows smoothly through the drag instead of stepping per broadcast.
		interpolated.shot_charge = lerpf(from_state.shot_charge, to_state.shot_charge, t)
		interpolated.stagger_timer = lerpf(from_state.stagger_timer, to_state.stagger_timer, t)
		interpolated.knockdown_timer = lerpf(from_state.knockdown_timer, to_state.knockdown_timer, t)
		interpolated.move_intent = to_state.move_intent
		interpolated.brake_intent = to_state.brake_intent
		interpolated.hit_committed = to_state.hit_committed
		interpolated.stance_active = to_state.stance_active
		interpolated.blade_side = to_state.blade_side
		interpolated.balance_tilt = from_state.balance_tilt.lerp(to_state.balance_tilt, t)
		interpolated.balance_tilt_vel = from_state.balance_tilt_vel.lerp(to_state.balance_tilt_vel, t)
		interpolated.torso_lean = from_state.torso_lean.lerp(to_state.torso_lean, t)
		interpolated.posture_lean = lerpf(from_state.posture_lean, to_state.posture_lean, t)
		# A new hit swaps the direction outright; lerping would sweep the reel
		# through every bearing in between.
		interpolated.recoil_dir = to_state.recoil_dir
		# The hermite result sits a full interp_delay in the past (or, past the
		# newest sample, the is_extrapolating branch dead-reckons it); the stage-3
		# intent integration below is what carries the body toward present. Any
		# correction error is absorbed by the SmoothDamp stage. blade/top_hand are
		# upper_body-local and ride the body through the scene tree, so they need
		# no projection.
	# Stage-3 forward prediction: intent-integrate the interpolated-past body toward
	# host-present so a remote reads at its true closing distance instead of a full
	# interp_delay behind. The host runs the IDENTICAL integration on the hit-claim
	# rewind snapshot (HitClaimResolver) via the shared forward_predict_ticks depth,
	# so render == rewind holds at any fraction. has_puck is forced false to match
	# that host reconstruction exactly (the carry speed cap is a ~cm-scale term over
	# the window and both sides drop it). Facing is held (rendered from the
	# interpolated value); position + velocity advance. No-op at fraction 0 —
	# forward_predict_ticks returns 0 and integrate_forward is the identity.
	# Depth includes the local input LEAD, so at fraction 1 the body lands on
	# estimated_host_time() + lead — the same instant this client's own predicted
	# skater occupies (inputs are applied immediately and stamped a lead ahead, and
	# the body can't leave that instant without introducing local input delay).
	# One clock for the whole rendered scene is what makes the local collision step
	# resolve its own body against remotes at a shared instant instead of across a
	# lead-wide skew. The host reconstructs the identical depth from the
	# claim-carried input_lead_ms (bounded by LagCompRewind.clamped_lead_s), so
	# render == rewind still holds. Fraction 0 stays exact legacy: 0 ticks.
	var fp_ticks: int = LagCompRewind.forward_predict_ticks(
			Constants.REMOTE_FORWARD_PREDICT_FRACTION, interp_delay,
			LagCompRewind.clamped_lead_s(NetworkManager.get_input_lead_ms()))
	if fp_ticks > 0:
		# Stagger from the bracket's NEWER endpoint — the same snapshot the host's
		# rewind reads (StateBufferManager copies newer-endpoint too), so the
		# thrust penalty is identical on both sides.
		var fp_stagger: float = _scratch_bracket.to_state.stagger_timer \
				if _scratch_bracket.to_state != null else 0.0
		var nm: RefCounted = native_movement()
		if nm != null:
			nm.integrate_forward(
					interpolated.position, interpolated.velocity, interpolated.move_intent,
					atan2(interpolated.facing.x, interpolated.facing.y), false,
					interpolated.brake_intent,
					SkaterMovementRules.posture_of(interpolated.stance_active,
							interpolated.hit_committed),
					1.0 / float(Constants.PHYSICS_TICK), fp_ticks,
					Constants.FORWARD_PREDICT_INTENT_DECAY_TICKS, fp_stagger, true)
			_fp_result.position = nm.get_forward_position()
			_fp_result.velocity = nm.get_forward_velocity()
		else:
			SkaterMovementRules.integrate_forward(
					interpolated.position, interpolated.velocity, interpolated.move_intent,
					atan2(interpolated.facing.x, interpolated.facing.y), false,
					interpolated.brake_intent,
					SkaterMovementRules.posture_of(interpolated.stance_active,
							interpolated.hit_committed),
					_movement_config(),
					1.0 / float(Constants.PHYSICS_TICK), fp_ticks,
					Constants.FORWARD_PREDICT_INTENT_DECAY_TICKS, _fp_result,
					fp_stagger, _body_check_config())
		# The interpolated base, as the host's rewind reads it.
		_correct_forward(interpolated, float(fp_ticks) / float(Constants.PHYSICS_TICK))
		interpolated.position = _fp_result.position
		interpolated.velocity = _fp_result.velocity
	if forecast != null and forecast.active:
		interpolated.position = forecast.position_before_move()
		interpolated.velocity = forecast.velocity
	# Forward-prediction quality: the pre-damp error the smoother is about to
	# absorb on this body (fp error + correction pressure). Teleport-scale
	# distances (faceoff/goal resets — anything the snap guard hard-snaps) are
	# excluded: legitimate repositions, not prediction error — at ~40 m they bury
	# the real peaks.
	if _smooth_initialized:
		var residual: float = (interpolated.position - _smooth_pos).length()
		if residual < _SMOOTH_SNAP_DIST:
			NetworkTelemetry.record_remote_correction(residual)
	# Velocity-feed-forward error smoothing on the collision body position. We advance
	# by the target's OWN velocity each frame (zero steady-state lag — smoothing the
	# absolute position instead trails a moving body by ~velocity × smooth_time) and
	# critically-damp only the residual error toward the authoritative target. So a
	# wrong lead, a contradicting snapshot, or an interp<->extrap branch flip blends
	# out, while straight-line motion tracks exactly. position_smooth_time governs
	# how fast that residual decays, not steady tracking, and it absorbs every seam
	# on its own; a large delta (teleport / faceoff / goal reset) snaps instead.
	var target_pos: Vector3 = interpolated.position
	if not _smooth_initialized or _smooth_pos.distance_to(target_pos) > _SMOOTH_SNAP_DIST:
		_smooth_pos = target_pos
		_smooth_vel = Vector3.ZERO
		_smooth_initialized = true
		if forecast != null:
			forecast.forget_contacts()
	else:
		_smooth_pos += interpolated.velocity * delta
		_smooth_pos = _smooth_damp(_smooth_pos, target_pos, position_smooth_time, delta)
	interpolated.position = _smooth_pos
	# Knockback lead pulse (Lever B), applied as a final additive AFTER smoothing so
	# the punch stays sharp instead of being absorbed by SmoothDamp. sin(t·π) is a
	# clean 0→1→0: the body lurches into the hit immediately, peaks ~60ms, then
	# decays as the real (now less-delayed) knockback samples arrive.
	if _knockback_lead_elapsed >= 0.0:
		var klt: float = _knockback_lead_elapsed / _KNOCKBACK_LEAD_DURATION_S
		if klt >= 1.0:
			_knockback_lead_elapsed = -1.0
		else:
			interpolated.position += _knockback_lead_offset * sin(klt * PI)
	_apply_state_to_skater(interpolated)
	BufferedStateInterpolator.drop_stale(_state_buffer, render_time)


# Unity-style critically damped smoothing toward a (possibly moving) target.
# Mutates _smooth_vel; returns the new position. Pure value-type math — no alloc,
# hot-path safe at the tick rate × remotes.
func _smooth_damp(current: Vector3, target: Vector3, smooth_time: float, delta: float) -> Vector3:
	var omega: float = 2.0 / maxf(smooth_time, 0.0001)
	var x: float = omega * delta
	var exp_factor: float = 1.0 / (1.0 + x + 0.48 * x * x + 0.235 * x * x * x)
	var change: Vector3 = current - target
	var temp: Vector3 = (_smooth_vel + change * omega) * delta
	_smooth_vel = (_smooth_vel - temp * omega) * exp_factor
	return target + (change + temp) * exp_factor

func _apply_state_to_skater(state: SkaterNetworkState) -> void:
	skater.global_position = state.position
	skater.velocity = state.velocity
	# Facing and upper-body rotation must be set before blade so the shaft mesh
	# orients against the correct body transform, not the previous tick's.
	skater.set_facing(state.facing)
	# The lean places the UpperBody frame the wire's hand and blade are local
	# to, so it lands before either of them.
	balance_tilt_vel = state.balance_tilt_vel
	skater.set_balance_tilt(state.balance_tilt, state.balance_tilt_vel)
	skater.set_upper_body_rotation(state.upper_body_rotation_y)
	# Top hand before blade so set_blade_position has the correct hand pivot.
	skater.set_top_hand_position(state.top_hand_position)
	# The stagger reel and the knockdown fold tilt the torso, so they land
	# before the lean. The stagger-stumble wobble reads the CONTROLLER's stagger_timer (the gait
	# derives its phase from the countdown), so it has to be mirrored onto
	# client-rendered remotes as well as the local victim's reconcile — otherwise
	# a checked opponent stumbles on the host and stands rock-steady elsewhere.
	stagger_timer = state.stagger_timer
	stagger_recoil_dir = state.recoil_dir
	skater.stick_jarred = BodyCheckRules.is_rocked(stagger_timer, _body_check_config())
	# Knockdown mirrors stagger onto client-rendered remotes: the controller value
	# and the skater flag so the down pose and any is_knocked_down read reflect a
	# checked opponent on every machine, not just the host. The meta sync seeds
	# the fall's tip rate from the replicated slide velocity stamped above.
	var prev_kd: float = knockdown_timer
	knockdown_timer = state.knockdown_timer
	_set_down_flags(state.diving, state.stumbling)
	_sync_knockdown_meta(prev_kd)
	_sync_dive_layout()
	# The torso's tilt is the frame the wire's blade is local to, so it too
	# lands before the blade.
	_pose.apply_wire_lean(state)
	skater.set_blade_position(state.blade_position)
	skater.step_close_choke(lone_hand())
	skater.set_ghost(state.is_ghost)
	# Replicated from the host so the loft-level blade scoop (Skater
	# ._update_blade_elevation) shows on spectated remotes, not just locally.
	skater.elevation_level = state.elevation_level
	# Resolved stick-lift state. The lifted blade pose already rides in via the
	# replicated blade_position above; this keeps skater.blade_up correct for
	# any reader (AI off-puck, VFX) on spectated remotes.
	skater.blade_up = state.blade_up
	skater.stick_check_phase = state.stick_check_phase
	skater.stick_tied = state.stick_tied
	_adopt_fight(state)
	# A remote fighter's hands are his own machine's (the local one keeps its
	# own, predicted), so only a remote takes them off the wire.
	skater.fight_grip = state.fight_grip
	skater.fight_punch_side = state.fight_punch_side
	_adopt_slapshot_pin(state)
	skater.current_shot_state = state.shot_state
	# The blade side, applied by state (the wire bit is garbage outside a wrister
	# aim or a carry): a spectated shooter's frozen blade re-addresses the side
	# the shooter sees, and a carrier's blade and puck sit on the host's side
	# (Skater.apply_wire_blade_side).
	skater.apply_wire_blade_side(state.blade_side)
	# Charge drives the stick-flex load bow (Skater._update_stick_flex reads it in
	# WRISTER_AIM every rendered frame), so a remote wrister bows at the shooter's
	# real charge rather than at zero.
	skater.shot_charge = state.shot_charge
	# Movement intent for the gait's input-driven reads (glide, intent
	# crossovers, brake-gated hockey stop) — the client-rendered remote's
	# equivalent of the per-tick stamp in SkaterController._process_input.
	skater.move_intent = state.move_intent
	skater.brake_intent = state.brake_intent
	# Replicated hit-commit so the body-check resolver reads this remote's brace /
	# full-vs-passive delivery on this machine.
	skater.hit_committed = state.hit_committed
	skater.check_drive_phase = state.check_drive_phase
	# The skid VFX (SkaterVFX trail marks + spray) keys off skater.is_braking,
	# which only _process_input stamps — mirror it from the replicated brake
	# bit so another player's hockey stop actually sprays on this machine.
	skater.is_braking = state.brake_intent
	# The gait's stance read keys off the CONTROLLER's stance_active, which
	# only the simulating machine resolves (_apply_movement) — mirror it from
	# the replicated bit so another player's stance reads on this machine.
	stance_active = state.stance_active
	skater.in_stance = stance_active
	skater.stagger_left = stagger_timer
	# Bottom hand is purely reactive to top_hand + blade and needs no network
	# state of its own; it's posed once per rendered frame in _render_pose_update
	# (Skater._process) along with the gait, not here.


# The host's slapshot pin, so the puck this machine pins to the carrier
# (PuckController._pin_puck_to_carrier) holds its spot on the ice instead of
# following the raised blade. The wire says only that it is set; where comes
# from the packet's own puck (slapshot_pin_offset), turned into this body's
# frame as drawn. Needs the facing already applied.
func _adopt_slapshot_pin(state: SkaterNetworkState) -> void:
	if not state.slapshot_pinned:
		skater.exit_slapshot_pinning()
		return
	var held: Vector3 = skater.to_local(skater.global_position
			+ Vector3(state.slapshot_pin_offset.x, 0.0, state.slapshot_pin_offset.y))
	skater.enter_slapshot_pinning(Vector2(held.x, held.z))
