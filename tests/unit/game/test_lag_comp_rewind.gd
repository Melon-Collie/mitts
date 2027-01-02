extends GutTest

# LagCompRewind — time-base helpers for lag-compensated validation. Tests pin
# the formulas so a future tweak that re-introduces RTT (or any other
# accidental coupling) trips immediately. The bug class these helpers replaced
# — pickup/poke/hit resolvers each open-coding their own rewind math — was the
# kind that ships invisibly because no integration test exercised the geometry
# path. Pinning the formulas at the unit level is the cheapest backstop.

const EPSILON: float = 1e-6
const ClockSyncScript: GDScript = preload("res://Scripts/networking/clock_sync.gd")


# ── self_view_time ───────────────────────────────────────────────────────────

func test_self_view_time_adds_input_lead() -> void:
	# The claimant's own predicted entity at view-time T lives in the host's
	# buffer at T + INPUT_LEAD_SEC (the host's gated processing applied the
	# input that produced the client's view at exactly that wall time).
	var t: float = LagCompRewind.self_view_time(10.0)
	assert_almost_eq(t, 10.0 + NetworkManager.INPUT_LEAD_SEC, EPSILON)


func test_self_view_time_is_rtt_independent() -> void:
	# Same host_timestamp, two notional RTTs — the formula must not change.
	# This is the property that distinguishes the new rewind from the prior
	# host_timestamp + rtt/2: lower-ping players don't get an artificial
	# pickup advantage.
	var a: float = LagCompRewind.self_view_time(100.0)
	var b: float = LagCompRewind.self_view_time(100.0)
	assert_eq(a, b)


# ── remote_view_time ─────────────────────────────────────────────────────────

func test_remote_view_time_subtracts_interp_delay() -> void:
	# The claimant rendered remote entities at host_time - interp_delay; the
	# host's matching snapshot lives at the same offset behind host_timestamp.
	assert_almost_eq(LagCompRewind.remote_view_time(10.0, 75.0), 9.925, EPSILON)


func test_remote_view_time_clamps_upper() -> void:
	# Anything past 200ms gets clamped — defends against a malicious or
	# warmup-glitched claim that would otherwise query arbitrarily far back.
	assert_almost_eq(LagCompRewind.remote_view_time(10.0, 300.0), 10.0 - 0.2, EPSILON)


func test_remote_view_time_clamps_lower() -> void:
	# Negative interp_delay would push the rewind into the future of host
	# time, which is meaningless for an interpolated entity. Clamp at 0.
	assert_almost_eq(LagCompRewind.remote_view_time(10.0, -5.0), 10.0, EPSILON)


# ── prev_tick ────────────────────────────────────────────────────────────────

func test_prev_tick_subtracts_one_physics_tick() -> void:
	# Used as the "prev" endpoint in the swept-segment pickup/poke geometry
	# test. Works for either view perspective.
	assert_almost_eq(LagCompRewind.prev_tick(10.0), 10.0 - 1.0 / float(Constants.PHYSICS_TICK), EPSILON)


# ── forward_predict_ticks (stage-3 render == rewind depth) ────────────────────

func test_forward_predict_ticks_zero_fraction_is_zero() -> void:
	# The shipped default: no forward integration -> render == rewind in the past.
	assert_eq(LagCompRewind.forward_predict_ticks(0.0, 0.075), 0)


func test_forward_predict_ticks_full_fraction_is_interp_delay_worth() -> void:
	# fraction 1.0, 75 ms interp delay -> 0.075 s of ticks.
	assert_eq(LagCompRewind.forward_predict_ticks(1.0, 0.075), roundi(0.075 * Constants.PHYSICS_TICK))


func test_forward_predict_ticks_half_fraction() -> void:
	assert_eq(LagCompRewind.forward_predict_ticks(0.5, 0.075), roundi(0.5 * 0.075 * Constants.PHYSICS_TICK))


func test_forward_predict_ticks_clamps_and_guards() -> void:
	assert_eq(LagCompRewind.forward_predict_ticks(2.0, 0.075), roundi(0.075 * Constants.PHYSICS_TICK),
			"fraction clamps to 1.0")
	assert_eq(LagCompRewind.forward_predict_ticks(-1.0, 0.075), 0, "negative fraction -> 0")
	assert_eq(LagCompRewind.forward_predict_ticks(1.0, -0.05), 0, "negative delay -> 0")


func test_forward_predict_ticks_caps_hostile_delay() -> void:
	# The host-side caller feeds this the RAW client-reported interp_delay_ms —
	# without the 200 ms ceiling (same clamp as remote_view_time) a crafted
	# claim with a huge delay turns the per-claim integration loop into an
	# unbounded host stall. 200 ms of ticks is the hard ceiling.
	var ceiling: int = roundi(0.2 * Constants.PHYSICS_TICK)
	assert_eq(LagCompRewind.forward_predict_ticks(1.0, 1.0e6), ceiling)
	assert_eq(LagCompRewind.forward_predict_ticks(1.0, 0.2), ceiling, "legit delay at the ceiling")
	assert_eq(LagCompRewind.forward_predict_ticks(1.0, INF), 0, "non-finite -> 0")
	assert_eq(LagCompRewind.forward_predict_ticks(1.0, NAN), 0, "non-finite -> 0")


# ── Composition ──────────────────────────────────────────────────────────────

func test_self_and_remote_diverge_by_input_lead_plus_interp_delay() -> void:
	# The same view-time resolves to two host-times for the two perspectives.
	# The gap between them is exactly INPUT_LEAD_SEC + interp_delay — useful
	# to assert in case a future refactor accidentally collapses them.
	var host_ts: float = 5.0
	var interp_ms: float = 75.0
	var self_t: float = LagCompRewind.self_view_time(host_ts)
	var remote_t: float = LagCompRewind.remote_view_time(host_ts, interp_ms)
	assert_almost_eq(self_t - remote_t, NetworkManager.INPUT_LEAD_SEC + interp_ms / 1000.0, EPSILON)

# ── Claim-stamp plausibility ──────────────────────────────────────────────────

func test_stamp_legit_one_way_delay_accepted() -> void:
	# 80ms RTT peer, claim arrives one-way (40ms) after the stamp.
	assert_true(LagCompRewind.is_claim_stamp_plausible(10.0, 10.0 - 0.04, 80.0))


func test_stamp_backdated_beyond_ping_rejected() -> void:
	# 30ms RTT peer backdating 190ms (still inside the 200ms absolute age cap)
	# — the timestamp-shopping exploit this check closes.
	assert_false(LagCompRewind.is_claim_stamp_plausible(10.0, 10.0 - 0.19, 30.0))


func test_stamp_jitter_slack_tolerated() -> void:
	# Elapsed = one_way + 90ms of frame alignment / jitter — inside the slack.
	assert_true(LagCompRewind.is_claim_stamp_plausible(10.0, 10.0 - 0.105, 30.0))


func test_stamp_future_rejected() -> void:
	assert_false(LagCompRewind.is_claim_stamp_plausible(10.0, 10.2, 80.0))


func test_stamp_small_future_ntp_error_tolerated() -> void:
	assert_true(LagCompRewind.is_claim_stamp_plausible(10.0, 10.02, 80.0))


func test_stamp_no_ping_sample_uses_conservative_past_bound() -> void:
	# No host ping sample yet must NOT mean "unbounded past" (a modified client
	# could never report ping and then backdate freely to win every 50/50). A
	# conservative default RTT (150ms -> 75ms one-way + 100ms slack = 175ms)
	# bounds the age; the future bound and the resolvers' absolute cap still hold.
	assert_true(LagCompRewind.is_claim_stamp_plausible(10.0, 10.0 - 0.15, 0.0),
			"legit warmup claim within the conservative default is accepted")
	assert_false(LagCompRewind.is_claim_stamp_plausible(10.0, 10.0 - 0.19, 0.0),
			"190ms backdate with no sample is rejected (was accepted before P0)")
	assert_false(LagCompRewind.is_claim_stamp_plausible(10.0, 9.5, 0.0),
			"500ms backdate with no sample is rejected (was accepted before P0)")
	assert_false(LagCompRewind.is_claim_stamp_plausible(10.0, 10.5, 0.0))


func test_stamp_nan_rejected() -> void:
	assert_false(LagCompRewind.is_claim_stamp_plausible(10.0, NAN, 80.0))


# ── clamp_client_blade ────────────────────────────────────────────────────────
# The client-authoritative blade is trusted as aim but pinned to within the
# claimant's physical reach of the server body, so a modified client can't
# teleport its blade onto a distant puck.

func test_clamp_blade_within_reach_passes_through() -> void:
	# A blade 1m from the body with a 2m reach is legal — returned untouched.
	var body := Vector3(5.0, 0.0, 5.0)
	var blade := Vector3(6.0, 0.0, 5.0)
	assert_eq(LagCompRewind.clamp_client_blade(blade, body, 2.0), blade)


func test_clamp_blade_beyond_reach_pinned_to_sphere() -> void:
	# A blade 4m from the body with a 2m reach is impossible — pulled back to the
	# reach sphere surface ALONG the aim line (direction preserved, distance clipped).
	var body := Vector3.ZERO
	var blade := Vector3(4.0, 0.0, 0.0)
	var clamped: Vector3 = LagCompRewind.clamp_client_blade(blade, body, 2.0)
	assert_almost_eq(clamped.x, 2.0, EPSILON)
	assert_almost_eq(body.distance_to(clamped), 2.0, EPSILON)


func test_clamp_blade_zero_reach_no_ops() -> void:
	# max_reach <= 0 (no caps entry for the peer) skips the clamp — the blade is
	# returned as-is rather than collapsed onto the body.
	var body := Vector3.ZERO
	var blade := Vector3(9.0, 0.0, 0.0)
	assert_eq(LagCompRewind.clamp_client_blade(blade, body, 0.0), blade)


# ── continuity_clamp ──────────────────────────────────────────────────────────
# Second, tighter anti-cheat bound: the client blade is pinned to within a
# plausible continuity distance of the host's OWN reconstruction of the blade,
# shrinking the exploitable slop from the reach sphere to the reconstruction error.

func test_continuity_within_tolerance_passes_through() -> void:
	# A client blade 0.4m from the host reconstruction, tolerance 0.6m — a legit
	# precise aim inside the reconstruction error is returned untouched.
	var recon := Vector3(5.0, 0.0, 5.0)
	var blade := Vector3(5.4, 0.0, 5.0)
	assert_eq(LagCompRewind.continuity_clamp(blade, recon, 0.6), blade)


func test_continuity_beyond_tolerance_pinned_along_aim() -> void:
	# A blade 2m from the reconstruction with a 0.6m tolerance — an implausible
	# teleport toward the puck, pulled back to the tolerance sphere ALONG the aim
	# line (direction preserved, distance clipped). Non-zero anchor so the
	# ZERO-means-no-sample guard doesn't fire.
	var recon := Vector3(5.0, 0.0, 5.0)
	var blade := Vector3(7.0, 0.0, 5.0)
	var clamped: Vector3 = LagCompRewind.continuity_clamp(blade, recon, 0.6)
	assert_almost_eq(clamped.x, 5.6, EPSILON)
	assert_almost_eq(recon.distance_to(clamped), 0.6, EPSILON)


func test_continuity_zero_reconstruction_no_ops() -> void:
	# reconstructed == ZERO means the host has no sample (warmup / unpopulated
	# host-only field) — skip the clamp rather than pull the blade to the origin.
	var blade := Vector3(9.0, 0.0, 0.0)
	assert_eq(LagCompRewind.continuity_clamp(blade, Vector3.ZERO, 0.6), blade)


func test_continuity_zero_tolerance_no_ops() -> void:
	# max_offset <= 0 skips the clamp (defensive — a zero tolerance would collapse
	# the blade onto the reconstruction).
	var recon := Vector3(1.0, 0.0, 0.0)
	var blade := Vector3(3.0, 0.0, 0.0)
	assert_eq(LagCompRewind.continuity_clamp(blade, recon, 0.0), blade)


func test_continuity_tolerance_is_blade_speed_plus_slack() -> void:
	# Grounded in the real Hands-scaled blade speed: traverse over the
	# reconstruction window + slack. Pins the formula so a tightening pass is
	# deliberate. (10 m/s default -> 10*0.033 + 0.30 = 0.63 m.)
	assert_almost_eq(LagCompRewind.blade_continuity_tolerance(10.0), 0.63, 1e-4)


func test_continuity_tolerance_floor_at_zero_blade_speed() -> void:
	# No caps entry (blade_speed 0) -> the slack floor, still a valid bound.
	assert_almost_eq(LagCompRewind.blade_continuity_tolerance(0.0), 0.30, 1e-4)


func test_continuity_tolerance_negative_blade_speed_clamped() -> void:
	assert_almost_eq(LagCompRewind.blade_continuity_tolerance(-5.0), 0.30, 1e-4)


# ── puck_view_time (Phase-3/4b loose-puck claim rewind) ───────────────────────

func test_puck_view_time_is_the_stamp_plus_the_lead() -> void:
	# The claimant renders the loose puck predicted to host-present + its input
	# lead — the instant its own blade occupies — so the host rewinds there too.
	# (Before the clock unification this was the bare stamp, which put the puck a
	# lead behind the blade reaching for it.)
	assert_almost_eq(LagCompRewind.puck_view_time(10.0, 25.0),
			10.0 + LagCompRewind.clamped_lead_s(25.0), EPSILON,
			"loose-puck claims rewind to the instant the claimant rendered")


func test_puck_and_blade_share_one_instant() -> void:
	# The whole point of the unification: the loose puck and the claimant's own
	# blade are judged at the SAME instant, so a grab is never adjudicated across
	# a lead-wide skew between the two.
	assert_almost_eq(LagCompRewind.puck_view_time(10.0, 40.0),
			LagCompRewind.self_view_time(10.0, 40.0), EPSILON)


func test_puck_view_time_lead_is_bounded_like_the_self_view() -> void:
	# Same anti-cheat ceiling as every other lead consumer — an inflated report
	# can't push the loose-puck rewind further forward than a real client stamps.
	var inflated: float = LagCompRewind.puck_view_time(10.0, 5000.0)
	assert_almost_eq(inflated,
			10.0 + NetworkManager.MAX_INPUT_LEAD_SEC,
			EPSILON)


# ── forward_predict_ticks (depth carries the lead after the clock unification) ─

func test_forward_predict_depth_includes_the_lead() -> void:
	# At fraction 1 the remote body lands on (H - d) + (d + lead) == H + lead —
	# the instant the client's own predicted body already occupies.
	var d: float = 0.05
	var lead: float = 0.025
	assert_eq(LagCompRewind.forward_predict_ticks(1.0, d, lead),
			roundi((d + lead) * Constants.PHYSICS_TICK))


func test_forward_predict_fraction_zero_is_still_exact_legacy() -> void:
	# Fraction 0 must remain "interpolate in the past, no integration at all",
	# lead or no lead — it is the documented one-line revert.
	assert_eq(LagCompRewind.forward_predict_ticks(0.0, 0.05, 0.025), 0)


func test_forward_predict_depth_bounds_a_crafted_lead() -> void:
	var bounded: int = LagCompRewind.forward_predict_ticks(1.0, 0.0, 99.0)
	assert_eq(bounded, roundi(NetworkManager.MAX_INPUT_LEAD_SEC * Constants.PHYSICS_TICK))


func test_forward_predict_depth_rejects_garbage_lead() -> void:
	assert_eq(LagCompRewind.forward_predict_ticks(1.0, 0.05, NAN), 0)


# ── clamped_lead_s ───────────────────────────────────────────────────────────

func test_clamped_lead_absent_uses_the_base_constant() -> void:
	assert_almost_eq(LagCompRewind.clamped_lead_s(), NetworkManager.INPUT_LEAD_SEC, EPSILON)
	assert_almost_eq(LagCompRewind.clamped_lead_s(-1.0), NetworkManager.INPUT_LEAD_SEC, EPSILON)


func test_clamped_lead_honest_report_passes_through() -> void:
	var honest_ms: float = (NetworkManager.INPUT_LEAD_SEC + 0.01) * 1000.0
	assert_almost_eq(LagCompRewind.clamped_lead_s(honest_ms),
			NetworkManager.INPUT_LEAD_SEC + 0.01, EPSILON)


func test_clamped_lead_undercut_is_floored_at_the_smallest_margin() -> void:
	# The floor matters as much as the ceiling: a client reporting a tiny lead
	# would otherwise shrink its own rewind and under-reach itself.
	assert_almost_eq(LagCompRewind.clamped_lead_s(0.0), ClockSyncScript.MIN_INPUT_LEAD_SEC, EPSILON)


# ── plausible_interp_delay_ms (P2: bound the self-reported render delay) ──────

func test_interp_delay_honest_report_passes_through() -> void:
	# 80 ms RTT peer legitimately reporting ~60 ms (one-way 40 + interval + jitter).
	assert_almost_eq(LagCompRewind.plausible_interp_delay_ms(60.0, 80.0), 60.0, EPSILON)


func test_interp_delay_inflated_report_clamped_to_link() -> void:
	# 20 ms link reporting the 200 ms cap — the "hit them where they were"
	# exploit. Bound = one-way (10) + broadcast interval (~8.3) + 100 allowance.
	var bounded: float = LagCompRewind.plausible_interp_delay_ms(200.0, 20.0)
	assert_almost_eq(bounded, 10.0 + 1000.0 / float(Constants.STATE_RATE) + 100.0, 0.01)
	assert_lt(bounded, 200.0, "the flat cap alone no longer bounds a fast link")


func test_interp_delay_no_sample_uses_conservative_default() -> void:
	# No ping sample yet -> the same conservative default RTT the stamp check
	# uses (150 ms), not an unbounded pass-through.
	var bounded: float = LagCompRewind.plausible_interp_delay_ms(200.0, 0.0)
	assert_almost_eq(bounded, 75.0 + 1000.0 / float(Constants.STATE_RATE) + 100.0, 0.01)


func test_interp_delay_never_exceeds_absolute_cap() -> void:
	# A terrible-but-real link (300 ms RTT): the link-derived ceiling would pass
	# 258 ms, but the absolute 200 ms cap still rules.
	assert_almost_eq(LagCompRewind.plausible_interp_delay_ms(500.0, 300.0), 200.0, EPSILON)


func test_interp_delay_rejects_garbage() -> void:
	assert_almost_eq(LagCompRewind.plausible_interp_delay_ms(NAN, 80.0), 0.0, EPSILON)
	assert_almost_eq(LagCompRewind.plausible_interp_delay_ms(INF, 80.0), 0.0, EPSILON)
	assert_almost_eq(LagCompRewind.plausible_interp_delay_ms(-50.0, 80.0), 0.0, EPSILON)


# ── self_view_time with the claim-carried adaptive lead ───────────────────────

func test_self_view_honest_lead_passes_through() -> void:
	# A claim carrying base + 10 ms of adaptive extra rewinds to exactly that.
	var lead_ms: float = (NetworkManager.INPUT_LEAD_SEC + 0.010) * 1000.0
	assert_almost_eq(LagCompRewind.self_view_time(10.0, lead_ms),
			10.0 + NetworkManager.INPUT_LEAD_SEC + 0.010, EPSILON)


func test_self_view_inflated_lead_clamped() -> void:
	# A modified client reporting a huge lead can't push its self-view rewind
	# arbitrarily forward — bounded at the largest lead a client stamps with.
	var t: float = LagCompRewind.self_view_time(10.0, 500.0)
	assert_almost_eq(t, 10.0 + NetworkManager.MAX_INPUT_LEAD_SEC, EPSILON)


func test_self_view_undercut_lead_clamped_to_the_smallest_margin() -> void:
	assert_almost_eq(LagCompRewind.self_view_time(10.0, 1.0),
			10.0 + ClockSyncScript.MIN_INPUT_LEAD_SEC, EPSILON)


func test_self_view_default_and_garbage_use_base() -> void:
	assert_almost_eq(LagCompRewind.self_view_time(10.0),
			10.0 + NetworkManager.INPUT_LEAD_SEC, EPSILON)
	assert_almost_eq(LagCompRewind.self_view_time(10.0, NAN),
			10.0 + NetworkManager.INPUT_LEAD_SEC, EPSILON)


func test_lead_bound_covers_every_lead_a_client_stamps() -> void:
	# The host-side clamp must admit the largest lead a legit client runs, or a
	# fully-adapted claim gets mis-rewound.
	for margin: float in [ClockSyncScript.MIN_MARGIN_S, ClockSyncScript.MAX_MARGIN_S]:
		for rtt: float in [0.0, 10000.0]:
			var lead: float = ClockSyncScript.input_lead_for_rtt(rtt, margin)
			assert_almost_eq(LagCompRewind.clamped_lead_s(lead * 1000.0), lead, EPSILON)


# ── self_view_catch_up ───────────────────────────────────────────────────────
#
# The claimant's own body at self_view_time is NOT in the host's buffer whenever
# their input lead exceeds the link's one-way trip — the host holds the input
# until its stamp comes due, so the newest capture is behind the requested
# instant and StateBufferManager answers the future query with the newest sample
# and no signal. These pin the catch-up that closes that gap, including the
# no-op cases (a link whose one-way already covers the lead must be untouched).

func _moving_snap(speed: float) -> SkaterNetworkState:
	var snap := SkaterNetworkState.new()
	snap.position = Vector3.ZERO
	snap.velocity = Vector3(0.0, 0.0, -speed)
	snap.move_intent = Vector2(0.0, -1.0)
	snap.facing = Vector2(0.0, 1.0)  # atan2(x, y) == 0 -> heading 0, fully aligned
	return snap


func test_self_view_catch_up_no_op_when_buffer_covers_the_instant() -> void:
	# One-way exceeds the lead: the buffer genuinely holds the self-view instant,
	# so the lookup was answerable and nothing may be added to it.
	var ctrl := autofree(SkaterController.new()) as SkaterController
	var d: Vector3 = LagCompRewind.self_view_catch_up(
			_moving_snap(9.0), ctrl, 10.0, 10.05,
			SkaterMovementRules.ForwardResult.new())
	assert_eq(d, Vector3.ZERO)


func test_self_view_catch_up_no_op_before_first_capture() -> void:
	var ctrl := autofree(SkaterController.new()) as SkaterController
	var d: Vector3 = LagCompRewind.self_view_catch_up(
			_moving_snap(9.0), ctrl, 10.0, -1.0,
			SkaterMovementRules.ForwardResult.new())
	assert_eq(d, Vector3.ZERO)


func test_self_view_catch_up_no_op_without_snapshot_or_controller() -> void:
	var scratch := SkaterMovementRules.ForwardResult.new()
	var ctrl := autofree(SkaterController.new()) as SkaterController
	assert_eq(LagCompRewind.self_view_catch_up(null, ctrl, 10.05, 10.0, scratch), Vector3.ZERO)
	assert_eq(LagCompRewind.self_view_catch_up(_moving_snap(9.0), null, 10.05, 10.0, scratch),
			Vector3.ZERO)


func test_self_view_catch_up_advances_a_moving_body_by_the_gap() -> void:
	# 25 ms of gap (the base input lead on a zero-one-way link) at 9 m/s is
	# ~0.22 m — the under-rewind this closes, and more than a quarter of the
	# 0.7 m contact diameter the clamps fence against.
	var ctrl := autofree(SkaterController.new()) as SkaterController
	var d: Vector3 = LagCompRewind.self_view_catch_up(
			_moving_snap(9.0), ctrl, 10.025, 10.0,
			SkaterMovementRules.ForwardResult.new())
	assert_almost_eq(d.length(), 0.225, 0.05)
	assert_lt(d.z, 0.0)  # travelled along -Z, the direction of motion


func test_self_view_catch_up_depth_is_bounded_by_the_lead_ceiling() -> void:
	# A garbage or crafted view-time can't buy integration distance: the depth is
	# clamped to the same MAX_INPUT_LEAD_SEC ceiling that bounds the self-view
	# rewind itself. Five seconds of gap at 9 m/s would be 45 m unclamped.
	var ctrl := autofree(SkaterController.new()) as SkaterController
	var d: Vector3 = LagCompRewind.self_view_catch_up(
			_moving_snap(9.0), ctrl, 15.0, 10.0,
			SkaterMovementRules.ForwardResult.new())
	var ceiling_m: float = 9.0 * NetworkManager.MAX_INPUT_LEAD_SEC + 0.1
	assert_lt(d.length(), ceiling_m)


# ── Claim-carried lead, bounded against the host's ping (#905) ──────────────

func test_an_honest_lead_passes_unchanged() -> void:
	var rtt: float = 80.0
	var honest: float = (NetworkManager.INPUT_LEAD_SEC + rtt / 2000.0) * 1000.0
	assert_almost_eq(LagCompRewind.plausible_input_lead_ms(honest, rtt), honest, 1e-6)


func test_an_honest_lead_passes_at_any_margin_the_host_asks_for() -> void:
	# A client on its way between two margins is honest at both.
	for asked: float in [ClockSyncScript.MIN_MARGIN_S, ClockSyncScript.MAX_MARGIN_S]:
		for used: float in [asked, ClockSyncScript.INPUT_LEAD_SEC,
				ClockSyncScript.MIN_MARGIN_S, ClockSyncScript.MAX_MARGIN_S]:
			var honest: float = ClockSyncScript.input_lead_for_rtt(80.0, used) * 1000.0
			assert_almost_eq(LagCompRewind.plausible_input_lead_ms(honest, 80.0, asked),
					honest, 1e-6, "asked %.3f, stamped %.3f" % [asked, used])


func test_an_understated_lead_is_raised_to_the_link() -> void:
	# The exploit: report the minimum lead to move the reach earlier.
	var rtt: float = 120.0
	var expected: float = (NetworkManager.INPUT_LEAD_SEC + rtt / 2000.0) * 1000.0
	var bounded: float = LagCompRewind.plausible_input_lead_ms(
			NetworkManager.INPUT_LEAD_SEC * 1000.0, rtt)
	assert_gt(bounded, NetworkManager.INPUT_LEAD_SEC * 1000.0 + 1.0)
	assert_lt(expected - bounded, 25.5, "held within the allowance of the link's lead")


func test_an_overstated_lead_is_lowered_to_the_link() -> void:
	var rtt: float = 20.0
	var expected: float = (NetworkManager.INPUT_LEAD_SEC + rtt / 2000.0) * 1000.0
	var bounded: float = LagCompRewind.plausible_input_lead_ms(
			NetworkManager.MAX_INPUT_LEAD_SEC * 1000.0, rtt)
	assert_lt(bounded - expected, 25.5)


func test_no_ping_sample_leaves_the_lead_to_the_absolute_range() -> void:
	assert_eq(LagCompRewind.plausible_input_lead_ms(40.0, 0.0), 40.0)


func test_every_claim_rpc_bounds_the_lead_before_emitting() -> void:
	var src: String = FileAccess.get_file_as_string("res://Scripts/networking/network_manager.gd")
	var handlers: int = 0
	var at: int = src.find("\nfunc receive_")
	while at != -1:
		var end: int = src.find("\nfunc ", at + 1)
		var body: String = src.substr(at, end - at)
		if body.contains("_claim_received.emit("):
			handlers += 1
			var bound_at: int = body.find("LagCompRewind.plausible_input_lead_ms(")
			assert_gt(bound_at, -1, "%s emits a claim without bounding its lead" % body.split("(")[0].strip_edges())
			assert_lt(bound_at, body.find("_claim_received.emit("))
		at = src.find("\nfunc receive_", at + 1)
	assert_eq(handlers, 5, "expected the five claim RPCs")
