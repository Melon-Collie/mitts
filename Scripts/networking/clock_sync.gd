extends RefCounted

# Warm-up probes densely and starts the clock on the mean of the best four of
# six round trips (OUTLIER_DROP), at about half a second plus a round trip,
# once four of them agree (STALL_RTT_RATIO).
const INITIAL_PING_COUNT: int = 6
const INITIAL_PING_INTERVAL: float = 0.1
const ONGOING_PING_INTERVAL: float = 1.0
const SAMPLE_WINDOW: int = 8
const OUTLIER_DROP: int = 2
const OFFSET_EMA_ALPHA: float = 0.3  # after is_ready; ~3 pings to reach 66% of a new target
# A round trip longer than the best in the window waited somewhere, and up to
# half the excess is error in its offset. Jitter stays inside this band; a pong
# held up by a stalled frame (a scene load on joining) is several trips long.
const STALL_RTT_RATIO: float = 1.5
const STALL_RTT_SLACK_S: float = 0.01
# A link whose round trips never agree that closely still gets a clock.
const READY_PONG_LIMIT: int = SAMPLE_WINDOW * 3
# A frame this long leaves any pong that lands during it unread until it ends,
# by which the offset reads behind by half. Well above a slow machine's frame.
const STALL_FRAME_S: float = 0.05
# A started clock this far off a much faster round trip's offset was started on
# stalled ones. Above half the jitter of a rough link, so jitter never reads so.
const STALLED_START_S: float = 0.025
# Stalled pongs a resync turns away before it takes the link to be slower now.
const RESYNC_REFUSAL_LIMIT: int = 3

# Input stamps lead host-present by the one-way trip plus a margin, so an
# input lands at the host before its stamp comes due. estimated_host_time() is
# the host's clock NOW, not when the input arrives — the trip is not already in
# it, and rtt/2 is the exact amount even on an asymmetric link, because the NTP
# offset's asymmetry error cancels against it.
# BUFFER_TICKS: what the margin is for — the link's jitter, and the ticks a
#   client or host drawing below the tick rate runs bunched in one frame. Inputs
#   go out at the end of the frame that made them, so no send wait is in it.
#   Sized from staged pairs (docs/performance-findings.md → The input margin):
#   NetTimingHarness draws even frames and lets a smaller one pass. Jitter is a
#   time and this is counted in ticks, so a tick-rate change must re-derive it.
const _PhysicsConstants: GDScript = preload("res://Scripts/game/constants.gd")
const BUFFER_TICKS: float = 2.5
const TICK_DURATION: float = 1.0 / _PhysicsConstants.PHYSICS_TICK
const INPUT_LEAD_SEC: float = BUFFER_TICKS * TICK_DURATION  # the margin until the host has measured one: ~28 ms
# What the host may ask for (InputMarginEstimator). Past the top a longer guess at
# everything on screen costs more than an input played twice.
const MIN_MARGIN_S: float = TICK_DURATION
const MAX_MARGIN_S: float = 4.0 * TICK_DURATION
# A target this close to the margin in use is the same one.
const MARGIN_DEADBAND_S: float = 0.002
# One-way trips past this are not covered: inputs from such a link land overdue
# and the host's backlog drain absorbs them. Also the bound a claim-carried lead
# is clamped to, so a modified client cannot buy a deeper rewind.
const MAX_ONE_WAY_S: float = 0.1
const MIN_INPUT_LEAD_SEC: float = MIN_MARGIN_S
const MAX_INPUT_LEAD_SEC: float = MAX_MARGIN_S + MAX_ONE_WAY_S
# Per-tick cap on how far the lead moves when the RTT estimate changes. Stamps
# then stay within a hair of one tick apart, so a falling lead never reorders
# them and a rising one never opens a gap the host's queue starves through.
const _LEAD_SLEW_S: float = 0.0001
var _lead: float = INPUT_LEAD_SEC
var _lead_started: bool = false
var _margin: float = INPUT_LEAD_SEC
var _margin_target: float = INPUT_LEAD_SEC


# The lead for a link of this RTT. The client feeds its own estimate; the host
# feeds the ping it measures to that client and the margin that client reports,
# to recover the lead a remote stamped with where nothing on the wire carries it.
static func input_lead_for_rtt(link_rtt_ms: float, margin_s: float = INPUT_LEAD_SEC) -> float:
	return margin_s + _one_way_s(link_rtt_ms)


static func _one_way_s(link_rtt_ms: float) -> float:
	return clampf(link_rtt_ms / 2000.0, 0.0, MAX_ONE_WAY_S) if is_finite(link_rtt_ms) else 0.0


static func clamped_margin_s(margin_s: float) -> float:
	return clampf(margin_s, MIN_MARGIN_S, MAX_MARGIN_S) if is_finite(margin_s) else INPUT_LEAD_SEC


# The margin the host asks this client to stamp with.
func set_margin_target(margin_s: float) -> void:
	_margin_target = clamped_margin_s(margin_s)


# The margin in the stamps now: what the lead holds over the trip, slew included.
func current_margin_s() -> float:
	return _lead - _one_way_s(rtt_ms)


# One physics step: slew the lead toward this link's target. Snaps on the first
# step after sync, before any stamp has been issued against it. The margin comes
# down only when `may_fall`: the host's queue then holds an input too many, and
# loses it for free only while nobody can move.
func advance_input_lead(may_fall: bool = false) -> void:
	if not is_ready:
		return
	if _margin_target > _margin + MARGIN_DEADBAND_S \
			or (may_fall and _margin_target < _margin - MARGIN_DEADBAND_S):
		_margin = _margin_target
	var target: float = input_lead_for_rtt(rtt_ms, _margin)
	_lead = move_toward(_lead, target, _LEAD_SLEW_S) if _lead_started else target
	_lead_started = true


func current_input_lead_s() -> float:
	return _lead

var is_ready: bool = false
var rtt_ms: float = 0.0
var latest_rtt_ms: float = 0.0
# Magnitude of the last post-ready EMA correction to the offset (ms) — the
# clock-quality telemetry signal.
var last_correction_ms: float = 0.0

# The NTP estimate (_offset) moves in steps, one per pong; the clock reads the
# applied offset, which follows it at OFFSET_SLEW_S of host time per second, so
# a correction runs the clock 0.5% fast or slow for a while instead of jumping
# every render instant at once — or, downward, freezing them behind the
# monotone floor. Past OFFSET_SNAP_S the error is warm-up or a changed path
# rather than drift, and crawling would leave the clock wrong for tens of
# seconds, so it snaps (the sim clock's _SIM_RESYNC_S, for the same reason).
const OFFSET_SLEW_S: float = 0.005
const OFFSET_SNAP_S: float = 0.1

var _offset: float = 0.0
var _applied_offset: float = 0.0
var _applied_started: bool = false
var _applied_at_wall: float = 0.0
var _last_estimated_time: float = 0.0
var _samples: Array = []  # Array of {rtt: float, offset: float}
var _timer: float = 0.0
var _pongs: int = 0
var _quick_pings_left: int = 0
var _kept: int = 0
# The best round trip before a resync (s), 0 without one: what its first pong is
# judged against, the window that would judge it being empty.
var _resync_best_rtt: float = 0.0
var _resync_refused: int = 0
var _last_frame_at: float = -1.0
var _stall_ended_at: float = -1.0
var _stalled_pongs: int = 0
var _start_over: bool = false
var _session_start_us: int = 0

func init_session(us: int) -> void:
	_session_start_us = us

# Once a rendered frame, with the session clock.
func note_frame(wall: float) -> void:
	if _is_long_frame(wall):
		_stall_ended_at = wall
	_last_frame_at = wall


func _is_long_frame(wall: float) -> bool:
	return _last_frame_at >= 0.0 and wall - _last_frame_at > STALL_FRAME_S


# Whether a probe was out during one of this client's long frames. Pongs are read
# ahead of note_frame, so the frame under way is judged here.
func _waited_on_a_frame(sent: float, recv: float) -> bool:
	return sent < _stall_ended_at or _is_long_frame(recv)


# Warm-up keeps the quick cadence until enough pongs have LANDED, not until
# enough pings were sent: the probes are unreliable, and one lost in warm-up
# would otherwise hold the clock unready for a whole ongoing interval.
func tick(delta: float) -> bool:
	_timer -= delta
	if _timer > 0.0:
		return false
	var quick: bool = not is_ready or _quick_pings_left > 0
	_quick_pings_left = maxi(_quick_pings_left - 1, 0)
	_timer = INITIAL_PING_INTERVAL if quick else ONGOING_PING_INTERVAL
	return true


# After a pause the offset is off by the difference between the two notices'
# trips. Every sample in the window measured the old one, so they go, and the
# next window of probes goes out at the warm-up cadence.
func resync_quickly() -> void:
	_resync_best_rtt = INF
	for s: Dictionary in _samples:
		_resync_best_rtt = minf(_resync_best_rtt, s.rtt)
	if not is_finite(_resync_best_rtt):
		_resync_best_rtt = 0.0
	_resync_refused = 0
	_samples.clear()
	_quick_pings_left = SAMPLE_WINDOW
	_timer = 0.0

func record_pong(client_send_time: float, host_time: float, recv_time: float) -> void:
	var rtt := recv_time - client_send_time
	latest_rtt_ms = rtt * 1000.0
	if is_ready and _samples.is_empty() and _resync_best_rtt > 0.0 \
			and _resync_refused < RESYNC_REFUSAL_LIMIT and rtt > _stalled_from(_resync_best_rtt):
		_resync_refused += 1
		return
	# Bounded, so that a machine that never draws faster still gets a clock.
	if not is_ready and _stalled_pongs < READY_PONG_LIMIT \
			and _waited_on_a_frame(client_send_time, recv_time):
		_stalled_pongs += 1
		return
	var offset := (host_time + rtt / 2.0) - recv_time
	if is_ready and rtt_ms / 1000.0 > _stalled_from(rtt) \
			and absf(offset - _offset) > STALLED_START_S:
		_start_over_from(offset)
	_samples.append({rtt = rtt, offset = offset})
	if _samples.size() > SAMPLE_WINDOW:
		_samples.pop_front()
	_pongs += 1
	_recompute()
	if not is_ready and _samples.size() >= INITIAL_PING_COUNT \
			and (_kept >= INITIAL_PING_COUNT - OUTLIER_DROP or _pongs >= READY_PONG_LIMIT):
		is_ready = true

# The clock started on round trips that had all waited, a wait the filter cannot
# see when every one of them carries it (a host loading does this too). This far
# faster one shows it: they go, and the clock takes its offset now, since the
# slew would take tens of seconds to.
func _start_over_from(offset: float) -> void:
	_samples.clear()
	_offset = offset
	_start_over = true
	_quick_pings_left = SAMPLE_WINDOW
	_timer = 0.0


func estimated_host_time() -> float:
	return host_time_at((SimClock.ticks_usec() - _session_start_us) / 1000000.0)


# The host's clock at session-relative wall time `wall` (s), which only moves
# forward. Advances the applied offset to `wall`.
func host_time_at(wall: float) -> float:
	if not _applied_started:
		_applied_started = true
		_applied_offset = _offset
	else:
		var err: float = _offset - _applied_offset
		if _start_over or absf(err) > OFFSET_SNAP_S:
			_applied_offset = _offset
		else:
			var step: float = OFFSET_SLEW_S * maxf(wall - _applied_at_wall, 0.0)
			_applied_offset += clampf(err, -step, step)
	_start_over = false
	_applied_at_wall = wall
	# Only a snap can step the clock back; the floor holds it there until real
	# time catches up rather than let a render instant repeat.
	_last_estimated_time = maxf(wall + _applied_offset, _last_estimated_time)
	return _last_estimated_time

func estimated_input_stamp_time() -> float:
	return estimated_host_time() + _lead

static func _stalled_from(best_rtt: float) -> float:
	return best_rtt * STALL_RTT_RATIO + STALL_RTT_SLACK_S


func _recompute() -> void:
	var sorted := _samples.duplicate()
	sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.rtt < b.rtt)
	var keep_end: int = maxi(sorted.size() - OUTLIER_DROP, 1)
	var stalled_from: float = _stalled_from(sorted[0].rtt)
	while keep_end > 1 and (sorted[keep_end - 1].rtt as float) > stalled_from:
		keep_end -= 1
	var keep := sorted.slice(0, keep_end)
	_kept = keep.size()
	var rtt_sum := 0.0
	var offset_sum := 0.0
	for s: Dictionary in keep:
		rtt_sum += s.rtt
		offset_sum += s.offset
	rtt_ms = (rtt_sum / keep.size()) * 1000.0
	var raw_offset := offset_sum / keep.size()
	if is_ready:
		var corrected := lerpf(_offset, raw_offset, OFFSET_EMA_ALPHA)
		last_correction_ms = absf(corrected - _offset) * 1000.0
		_offset = corrected
	else:
		_offset = raw_offset
