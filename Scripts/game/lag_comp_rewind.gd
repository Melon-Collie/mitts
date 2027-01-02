class_name LagCompRewind

# Time-base helpers for lag-compensated validation: the host reproduces what a
# client saw at their view-time. Which perspective an entity is rewound with —
# self view for what the claimant predicted locally, remote view for what they
# interpolated — is per-claim doctrine in `Scripts/networking/CLAUDE.md`. Every
# resolver goes through these helpers instead of shifting a raw timestamp.

const _ClockSyncScript: GDScript = preload("res://Scripts/networking/clock_sync.gd")
const _INTERP_DELAY_CLAMP_MS_MAX: float = 200.0

# The outer age fence every claim resolver shares, single-sourced from the domain
# rule the shot-release path already uses. Inside this window the per-peer stamp
# check below is what stops timestamp shopping; this is the absolute bound, and
# it is a helper rather than a re-exported constant so a resolver cannot hold a
# copy of the number to drift from.
static func claim_is_fresh(host_timestamp: float) -> bool:
	return NetworkManager.local_time() - host_timestamp <= ShotReleaseRules.MAX_CLAIM_AGE_S


# Claim-stamp plausibility bounds. A legit claim is stamped with the client's
# estimated_host_time() at send and arrives ~one-way later, so its age at
# arrival is one_way + frame alignment + NTP error. The claim resolvers'
# claim_is_fresh (200ms) bounds age absolutely, but inside that window the
# earlier stamp wins contested pickups outright — a claimant backdating
# ~190ms would win essentially every 50/50 puck ("timestamp shopping").
# Validating age against the host's own ping measurement for that peer
# shrinks the shoppable window to real jitter. Future stamps are never legit.
const _STAMP_FUTURE_SLACK_S: float = 0.05
const _STAMP_PAST_SLACK_S: float = 0.1  # frame alignment + ping jitter + NTP error
# Conservative RTT assumed when the host has no ping sample for the peer yet
# (warmup, or a modified client that deliberately never calls report_ping to
# escape the past bound). Must exceed a real bad-link one-way + slack so a
# legitimate high-ping claim in the warmup gap isn't rejected, while still
# denying the "no sample -> unbounded backdate" hole.
const _STAMP_NO_SAMPLE_RTT_MS: float = 150.0


# `peer_rtt_ms` is the host-measured ping for the claiming peer
# (NetworkManager.get_peer_ping_ms); <= 0 means no sample yet. The resolvers'
# absolute claim_is_fresh cap still holds on top of this.
static func is_claim_stamp_plausible(now: float, host_timestamp: float, peer_rtt_ms: float) -> bool:
	if not is_finite(host_timestamp):
		return false
	var elapsed: float = now - host_timestamp
	if elapsed < -_STAMP_FUTURE_SLACK_S:
		return false
	var effective_rtt_ms: float = peer_rtt_ms if peer_rtt_ms > 0.0 else _STAMP_NO_SAMPLE_RTT_MS
	return elapsed <= effective_rtt_ms / 2000.0 + _STAMP_PAST_SLACK_S


# Generous allowance over the link-derived floor for the client's LEGITIMATE
# jitter margin (its adaptive delay adds the measured PDV spread, which can
# genuinely spike). The bound halves the exploit window on a clean link; it is
# not, and cannot be, exact — the host can't see the client's downstream PDV.
const _INTERP_DELAY_JITTER_ALLOWANCE_MS: float = 100.0


# Anti-cheat bound on the claim-carried interp_delay_ms. The client self-reports
# the interpolation delay its render used, and every remote-view rewind AND the
# forward-predict depth trust it. Bounded only by the flat 200 ms cap, a
# modified client on a 20 ms link could report the cap and get victims rewound
# ~175 ms further into the past than it ever saw ("hit them where they were").
# The host bounds the report against what the delay SHOULD be on the measured
# link: one-way + one broadcast interval + the jitter allowance. No ping sample
# yet → the same conservative default RTT the stamp check uses.
static func plausible_interp_delay_ms(reported_ms: float, peer_rtt_ms: float) -> float:
	if not is_finite(reported_ms):
		return 0.0
	var rtt: float = peer_rtt_ms if peer_rtt_ms > 0.0 else _STAMP_NO_SAMPLE_RTT_MS
	var ceiling: float = rtt / 2.0 + 1000.0 / float(Constants.STATE_RATE) \
			+ _INTERP_DELAY_JITTER_ALLOWANCE_MS
	var bounded: float = clampf(reported_ms, 0.0, minf(ceiling, _INTERP_DELAY_CLAMP_MS_MAX))
	# Telemetry: legit players should never trip this — sustained clamps mean
	# the allowance is too tight (mis-rewinding honest high-jitter claims) or a
	# client is inflating its delay. >1 ms guard skips float noise.
	if reported_ms - bounded > 1.0:
		NetworkTelemetry.record_delay_clamped(reported_ms - bounded)
	return bounded


# Host-time at which to query StateBufferManager for the claimant's
# locally-predicted entity: the claim stamp plus the input lead the client
# stamped with (ClockSync.input_lead_for_rtt, carried on the claim). No open-coded
# RTT term — contested claims are arbitrated by these stamped view-times, not by
# whose packet landed first. input_lead_ms < 0 (or absent — the host's own local
# claims) uses the base constant.
static func self_view_time(host_timestamp: float, input_lead_ms: float = -1.0) -> float:
	return host_timestamp + clamped_lead_s(input_lead_ms)


# Allowance for the client's own RTT estimate disagreeing with the host's ping
# of the same link: the lead pays rtt/2, so this admits 50 ms of RTT
# disagreement either way.
const _INPUT_LEAD_ALLOWANCE_MS: float = 25.0


# Anti-cheat bound on the claim-carried input_lead_ms, applied at the RPC
# boundary. The stamp is bounded against the host's ping, but the arbitration
# instant is stamp + lead: reporting the minimum lead with a backdated stamp
# moved a reach ~rtt/2 + 100 ms earlier than an honest one and won contested
# pickups. The lead the client SHOULD stamp with is the host's own
# reconstruction (ClockSync.input_lead_for_rtt on its ping), at the margin the
# host asked it for and never the one it reports, so the report is held within the
# allowance of it. An honest client may still be on its way from the starting
# margin or an earlier target, which the span from the starting one covers. No
# ping sample yet → only clamped_lead_s's absolute range.
static func plausible_input_lead_ms(reported_ms: float, peer_rtt_ms: float,
		asked_margin_s: float = _ClockSyncScript.INPUT_LEAD_SEC) -> float:
	if not is_finite(reported_ms) or peer_rtt_ms <= 0.0:
		return reported_ms
	var base: float = _ClockSyncScript.INPUT_LEAD_SEC
	var low_ms: float = _ClockSyncScript.input_lead_for_rtt(
			peer_rtt_ms, minf(asked_margin_s, base)) * 1000.0
	var high_ms: float = _ClockSyncScript.input_lead_for_rtt(
			peer_rtt_ms, maxf(asked_margin_s, base)) * 1000.0
	return clampf(reported_ms, low_ms - _INPUT_LEAD_ALLOWANCE_MS,
			high_ms + _INPUT_LEAD_ALLOWANCE_MS)


# The claim-carried input lead, in seconds, bounded to the range a legitimate
# client can actually stamp with. Shared by every consumer of the lead — the two
# view-times and the forward-predict depth — so a modified client cannot buy
# itself a different rewind depth in one of them. A negative or absent value
# (the host's own local claims, bots) falls back to the base constant.
static func clamped_lead_s(input_lead_ms: float = -1.0) -> float:
	if input_lead_ms < 0.0 or not is_finite(input_lead_ms):
		return NetworkManager.INPUT_LEAD_SEC
	return clampf(input_lead_ms / 1000.0,
			_ClockSyncScript.MIN_INPUT_LEAD_SEC, NetworkManager.MAX_INPUT_LEAD_SEC)


# Host-time of the claimant's interpolated past: where it drew the goalie, and
# the base remote skaters (and a carried puck) are forward-predicted from.
# `interp_delay_ms` is clamped to a sane range so a malicious or
# warmup-glitched claim can't query arbitrarily far back.
static func remote_view_time(host_timestamp: float, interp_delay_ms: float) -> float:
	return host_timestamp - clampf(interp_delay_ms, 0.0, _INTERP_DELAY_CLAMP_MS_MAX) / 1000.0


# How much nearer the present than remote_view_time a client draws another player's
# stick, and so a puck on it (RemotePose), seconds.
const STICK_LEAD_S: float = 5.0 * Constants.TICK_DURATION


# Host-time a claimant drew another player's stick at, never past its own present:
# the instant a poke, a lift or a tie is tested against, on a body still predicted
# from remote_view_time.
static func stick_view_time(host_timestamp: float, interp_delay_ms: float) -> float:
	return minf(remote_view_time(host_timestamp, interp_delay_ms) + STICK_LEAD_S, host_timestamp)


# Timestamp one physics tick before `view_time` — used as the prev-snapshot
# endpoint in swept-segment pickup/poke tests. Works for either perspective.
static func prev_tick(view_time: float) -> float:
	return view_time - 1.0 / float(Constants.PHYSICS_TICK)


# Host-time at which to query the LOOSE puck for a claim. The claimant renders
# the loose puck predicted to the shared render clock — the claim stamp plus its
# input lead, the instant its own body occupies — so the host reads its history
# there (the callers' freshness gates clamp a stale/future stamp). The CARRIED puck is unaffected —
# it rides the carrier's render timeline (remote_view + forward_predict_skater);
# this helper is only for claims against a loose puck (pickup / deflect
# verdicts, the one-timer range gate).
static func puck_view_time(host_timestamp: float, input_lead_ms: float = -1.0) -> float:
	return host_timestamp + clamped_lead_s(input_lead_ms)


# Forward-prediction depth: how many physics ticks a remote body is
# intent-integrated forward from its interpolated-past base toward host-present.
# The client (RemoteController render) and the host claim rewinds (hit / poke /
# stick-lift, via forward_predict_skater below) ALL call this with the SAME
# fraction (Constants.REMOTE_FORWARD_PREDICT_FRACTION) and interp_delay, so
# their tick counts — and therefore the predicted positions — agree, keeping
# render == rewind. `fraction` is a param rather than a direct read of the
# constant so the formula is unit-testable at any value.
# The delay is clamped to the same ceiling remote_view_time uses — the host-side
# caller feeds it the raw client-reported interp_delay_ms, and without the clamp
# a crafted claim (or a NaN/huge warmup glitch) turns the integration loop into
# an unbounded host stall.
static func forward_predict_ticks(fraction: float, interp_delay_s: float,
		lead_s: float = 0.0) -> int:
	if not is_finite(interp_delay_s) or not is_finite(lead_s):
		return 0
	var delay_s: float = clampf(interp_delay_s, 0.0, _INTERP_DELAY_CLAMP_MS_MAX / 1000.0)
	var lead: float = clampf(lead_s, 0.0,
			NetworkManager.MAX_INPUT_LEAD_SEC)
	return roundi(clampf(fraction, 0.0, 1.0) * (delay_s + lead) * float(Constants.PHYSICS_TICK))


# Shared reconstruction: intent-integrate a remote-rendered skater from its
# rewound (interpolated-past) snapshot to the instant the claimant actually
# rendered it, filling caller-owned `scratch`. Returns true when integration ran
# (fraction > 0, valid inputs); false = fraction 0 / no controller, and the
# caller uses the raw snapshot. One helper so every claim resolver reconstructs
# identically to RemoteController's render:
#  - same primitive (SkaterMovementRules.integrate_forward), same shared
#    fraction/decay constants, same has_puck=false convention;
#  - intent quantized through the wire codec (quantize_move_intent) so the host's
#    raw buffered intent (bots are analog) matches what clients decoded;
#  - depth from the claim-carried interp_delay_ms — the same value the
#    claimant's render used that frame.
static func forward_predict_skater(snap: SkaterNetworkState, ctrl: SkaterController,
		interp_delay_ms: float, input_lead_ms: float,
		scratch: SkaterMovementRules.ForwardResult) -> bool:
	if snap == null or ctrl == null:
		return false
	var ticks: int = forward_predict_ticks(
			Constants.REMOTE_FORWARD_PREDICT_FRACTION, interp_delay_ms / 1000.0,
			clamped_lead_s(input_lead_ms))
	if ticks <= 0:
		return false
	return _integrate_skater(snap, ctrl, ticks, scratch)


# Where the claimant drew a remote skater's body, from his remote_view_time snapshot.
static func drawn_position(snap: SkaterNetworkState, ctrl: SkaterController,
		interp_delay_ms: float, input_lead_ms: float,
		scratch: SkaterMovementRules.ForwardResult) -> Vector3:
	if forward_predict_skater(snap, ctrl, interp_delay_ms, input_lead_ms, scratch):
		return scratch.position
	return snap.position


# Displacement to ADD to body-anchored quantities read from the claimant's own
# self-view snapshot (position, blade_contact_world — the blade rides the body,
# the same rigid translation the carrier reconstructions above apply to a
# carried puck / stick shaft), covering the gap between the newest buffered
# capture and the requested self-view instant.
#
# Vector3.ZERO when the buffer already reaches that instant, which
# DeferredClaimQueue normally guarantees; this is the backstop for the queue's
# hold clamp and for any path that reaches a resolver undeferred. There the
# lookup lands past the newest sample and StateBufferManager._find_bracket
# answers it with the newest entry and no signal at all, rewinding the
# claimant's own body SHORT and dragging the reach and continuity clamps back
# toward a stale body — eating honest claims at full extension. Depth is bounded
# by the same lead ceiling the self-view rewind is bounded by, so a crafted
# claim cannot buy itself integration distance.
static func self_view_catch_up(snap: SkaterNetworkState, ctrl: SkaterController,
		self_view_t: float, newest_ts: float,
		scratch: SkaterMovementRules.ForwardResult) -> Vector3:
	if snap == null or ctrl == null or newest_ts < 0.0 or not is_finite(self_view_t):
		return Vector3.ZERO
	var gap: float = minf(self_view_t - newest_ts,
			NetworkManager.MAX_INPUT_LEAD_SEC)
	var ticks: int = roundi(gap * float(Constants.PHYSICS_TICK))
	if ticks <= 0:
		return Vector3.ZERO
	if not _integrate_skater(snap, ctrl, ticks, scratch):
		return Vector3.ZERO
	return scratch.position - snap.position


# Shared integration core for both reconstructions above — one body, so the
# remote-render rewind and the self-view catch-up can never drift apart.
static func _integrate_skater(snap: SkaterNetworkState, ctrl: SkaterController,
		ticks: int, scratch: SkaterMovementRules.ForwardResult) -> bool:
	var nm: RefCounted = ctrl.native_movement()
	if nm != null:
		# The native instance was configured from the base-thrust build, so it
		# integrates at base + the symmetric stagger scaling, same as the client
		# render — no equivalent of get_movement_config()'s thrust
		# re-normalization is needed on this path.
		nm.integrate_forward(
				snap.position, snap.velocity,
				WorldStateCodec.quantize_move_intent(snap.move_intent),
				atan2(snap.facing.x, snap.facing.y), false,
				snap.brake_intent,
				SkaterMovementRules.posture_of(snap.stance_active, snap.hit_committed),
				1.0 / float(Constants.PHYSICS_TICK), ticks,
				Constants.FORWARD_PREDICT_INTENT_DECAY_TICKS,
				snap.stagger_timer, true)
		scratch.position = nm.get_forward_position()
		scratch.velocity = nm.get_forward_velocity()
	else:
		SkaterMovementRules.integrate_forward(
				snap.position, snap.velocity,
				WorldStateCodec.quantize_move_intent(snap.move_intent),
				atan2(snap.facing.x, snap.facing.y), false,
				snap.brake_intent,
				SkaterMovementRules.posture_of(snap.stance_active, snap.hit_committed),
				ctrl.get_movement_config(), 1.0 / float(Constants.PHYSICS_TICK),
				ticks, Constants.FORWARD_PREDICT_INTENT_DECAY_TICKS, scratch,
				snap.stagger_timer, ctrl.get_body_check_config())
	# A downed body slides, as the client render applies it
	# (RemoteController._correct_forward).
	var window_s: float = float(ticks) / float(Constants.PHYSICS_TICK)
	if snap.knockdown_timer > 0.0:
		ctrl.slide_down_forward(scratch, snap, window_s)
	return true


# Structural anti-cheat for client-authoritative blade claims. A pickup / poke /
# stick-lift claim carries the client's OWN blade geometry — its "aim", the
# precise thing the client is authoritative over. The host trusts that aim but
# pins it to within the claimant's physical reach of the SERVER-authoritative
# body, so a modified client can't teleport its blade onto a distant puck.
# `max_reach` is the skater's fully-extended arm+stick+blade span
# (AISkaterCaps.max_blade_reach) — a real measurement, not a tuned margin. Points
# already within reach pass through untouched; only an impossible reach is pulled
# back to the reach sphere along the aim line (graceful — never rejects a legal
# claim over body-position residual, which the reach ceiling comfortably absorbs).
# max_reach <= 0 (no caps entry for the peer) skips the clamp.
static func clamp_client_blade(point: Vector3, body: Vector3, max_reach: float) -> Vector3:
	if max_reach <= 0.0:
		return point
	var offset: Vector3 = point - body
	var d: float = offset.length()
	if d <= max_reach:
		return point
	return body + offset * (max_reach / d)


# Second, tighter anti-cheat bound on the client-authoritative blade, layered on
# top of the reach clamp. The reach clamp alone leaves the whole arm+stick+blade
# sphere (~2.5 m) free, so a modified client could aim its blade straight at the
# puck on every contested tick ("always-max-reach, always-catch"). But the host
# INDEPENDENTLY reconstructs that skater's blade from the client's own replicated
# inputs (SkaterNetworkState.blade_contact_world, buffered + interpolated), so it
# knows roughly where the blade actually was. Pin the client point to within a
# physically-plausible continuity distance of that reconstruction: a legit precise
# aim differs from the lossy reconstruction only by the reconstruction error, so
# it passes untouched; a synthesized teleport onto the puck is pulled back.
#
# `reconstructed == ZERO` means the host has no sample for this skater at the
# rewind instant (warmup, or the host-only field never populated) — skip the
# clamp and lean on the reach clamp alone, exactly as if this bound didn't exist.
# GRACEFUL: like the reach clamp, it never rejects a claim, only clips an
# impossible offset along the aim line (angular aim preserved, distance capped).
static func continuity_clamp(point: Vector3, reconstructed: Vector3, max_offset: float) -> Vector3:
	if reconstructed == Vector3.ZERO or max_offset <= 0.0:
		return point
	var offset: Vector3 = point - reconstructed
	var d: float = offset.length()
	if d <= max_offset:
		return point
	return reconstructed + offset * (max_offset / d)


# Max legitimate distance between the client's exact-view-time blade and the
# host's buffer-reconstructed blade (continuity_clamp's `max_offset`). The
# reconstruction lags the true blade by the buffer interpolation window: the blade
# (the lever-scaled `blade_speed`, a real cap) traverses this far over that window,
# plus slack for IK smoothing, body translation, and NTP error. CONSERVATIVE by
# design — sized to clear fast-dangle / packet-loss reconstruction lag, because
# pulling a legitimate claim shows up as grab-then-lose on the claimant's
# screen.
const _BLADE_CONTINUITY_WINDOW_S: float = 0.033
const _BLADE_CONTINUITY_SLACK_M: float = 0.30

static func blade_continuity_tolerance(blade_speed: float) -> float:
	return maxf(blade_speed, 0.0) * _BLADE_CONTINUITY_WINDOW_S + _BLADE_CONTINUITY_SLACK_M
