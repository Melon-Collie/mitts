class_name PokeClaimResolver
extends RefCounted

# Host-only resolver for client-initiated poke check claims with lag compensation.
# Mirrors PickupClaimResolver but with no contest window — first valid claim
# wins, the carrier loses the puck either way. DeferredClaimQueue releases
# simultaneous claims in order of their self-view instant; the second sees
# carrier == null from the first's apply_poke_check and skips.
#
# Flow:
#   receive_claim(peer_id, host_ts, interp_delay, expected_carrier_peer_id,
#                 client_blade_curr, client_blade_prev)
#     → reject if puck locked, no carrier, carrier changed, claim stale,
#       skater missing/ghost, attempting to poke self or teammate
#     → sweep the carried puck from where it lay off the carrier at
#       LagCompRewind.remote_view_time to where it lay at stick_view_time, on his
#       body as the claimant drew it (drawn_position); rewind the attacker's body to self_view_time(host_ts)
#       and reach-clamp the CLIENT-sent attacker blade to it
#     → reject if PuckInteractionRules.check_poke fails against that geometry
#     → apply_lag_comp_poke (idempotent)
#
# The shared claim-resolver contract — the interp-delay bound, the age fence,
# the two view times, the claimant-side reconstruction — is in
# Scripts/game/CLAUDE.md, and the pieces of it that are the same on every
# resolver live in LagCompRewind.claim_is_fresh and ClaimantView.

# What a claimant's drawing of a remote stick is usually off by, past his newest
# snapshot. He claims the tick his blade comes into reach, so the separation sits on
# the edge of it and less than this would refuse an honest poke.
const _DRAWN_STICK_SLACK_M: float = 0.05

var _registry: PlayerRegistry = null
var _state_buffer: StateBufferManager = null
var _puck_getter: Callable = Callable()             # () -> Puck
var _puck_controller_getter: Callable = Callable()  # () -> PuckController
# Stage-3 forward-prediction scratch (reused; receive_claim is host-only).
var _fp_result := SkaterMovementRules.ForwardResult.new()
# Owns its own scratch, so the claimant reconstruction can never alias the
# carrier one above.
var _claimant := ClaimantView.new()


func setup(
		registry: PlayerRegistry,
		state_buffer: StateBufferManager,
		puck_getter: Callable,
		puck_controller_getter: Callable) -> void:
	_registry = registry
	_state_buffer = state_buffer
	_puck_getter = puck_getter
	_puck_controller_getter = puck_controller_getter


func receive_claim(peer_id: int, host_timestamp: float,
		interp_delay_ms: float, input_lead_ms: float, expected_carrier_peer_id: int,
		client_blade_curr: Vector3, client_blade_prev: Vector3) -> void:
	if not _puck_getter.is_valid() or not _puck_controller_getter.is_valid():
		return
	var puck: Puck = _puck_getter.call() as Puck
	var pc: PuckController = _puck_controller_getter.call() as PuckController
	if puck == null or pc == null:
		return
	if puck.carrier == null or puck.pickup_locked:
		return
	# Anti-cheat: bound the self-reported render delay against the measured link
	# before any rewind / forward-predict depth reads it (see LagCompRewind).
	interp_delay_ms = LagCompRewind.plausible_interp_delay_ms(
			interp_delay_ms, float(NetworkManager.get_peer_ping_ms(peer_id)))
	if not LagCompRewind.claim_is_fresh(host_timestamp):
		return
	var record: PlayerRecord = _registry.get_record(peer_id)
	if record == null or record.skater == null:
		return
	# is_ghost is judged from the rewound snapshot below (skater_snap), not
	# present-time — matching PickupClaimResolver: a checker legal at their
	# view-time but ghosted (offside) in the last RTT/2 isn't wrongly denied, and
	# one who just tagged up isn't wrongly granted a poke that was illegal then.
	# Defense in depth — client-side gate already excludes these, but a
	# malformed RPC shouldn't be able to bypass the rules.
	if record.skater == puck.carrier:
		return
	var carrier_team: int = _registry.team_id_by_skater.get(puck.carrier, -1)
	var checker_team: int = _registry.team_id_by_skater.get(record.skater, -1)
	if not PuckCollisionRules.can_poke_check(carrier_team, checker_team):
		return
	if _state_buffer == null or not _state_buffer.is_ready():
		return
	# Checker's blade is SELF-view; the carrier is REMOTE-view. See LagCompRewind
	# for the derivation.
	var blade_rewind_time: float = LagCompRewind.self_view_time(host_timestamp, input_lead_ms)
	var puck_rewind_time: float = LagCompRewind.remote_view_time(host_timestamp, interp_delay_ms)
	var puck_snap: WorldSnapshot = _state_buffer.get_state_at(puck_rewind_time)
	if puck_snap.puck_state == null:
		return
	# Validate the carrier was the player the claimant was attacking. If the
	# carrier had already changed by the claimant's view-time (someone else
	# stripped first, or the carrier released the puck), the claim is stale.
	if puck_snap.puck_state.carrier_peer_id != expected_carrier_peer_id:
		return
	# Looked up here (rather than at apply time) because the stage-3 carrier
	# reconstruction below needs the carrier's controller.
	var expected_record: PlayerRecord = _registry.get_record(expected_carrier_peer_id)
	if expected_record == null or expected_record.skater == null:
		return
	var carrier_snap: SkaterNetworkState = puck_snap.get_skater_state(expected_carrier_peer_id)
	if carrier_snap == null:
		return
	var drawn_at: Vector3 = LagCompRewind.drawn_position(carrier_snap,
			expected_record.controller as SkaterController, interp_delay_ms, input_lead_ms,
			_fp_result)
	# The puck swept over the body as drawn, from where it lay off him at
	# remote_view_time to where it lay at stick_view_time. The claimant drew it at the
	# second, but past his newest snapshot that is his guess (RemotePose), and a dangle
	# that turned since has it somewhere between the two.
	var puck_prev: Vector3 = puck_snap.puck_state.position + drawn_at - carrier_snap.position \
			- carrier_snap.velocity * Constants.TICK_DURATION
	var puck_pos: Vector3 = puck_snap.puck_state.position + drawn_at - carrier_snap.position
	var stick_snap: WorldSnapshot = _state_buffer.get_state_at(
			LagCompRewind.stick_view_time(host_timestamp, interp_delay_ms))
	var carrier_then: SkaterNetworkState = stick_snap.get_skater_state(expected_carrier_peer_id)
	# Else he had lost it by then, and the last the claimant saw of it on him is older.
	if carrier_then != null and stick_snap.puck_state != null \
			and stick_snap.puck_state.carrier_peer_id == expected_carrier_peer_id:
		puck_pos = stick_snap.puck_state.position + drawn_at - carrier_then.position
	var blade_snap: WorldSnapshot = _state_buffer.get_state_at(blade_rewind_time)
	var blade_prev_snap: WorldSnapshot = _state_buffer.get_state_at(LagCompRewind.prev_tick(blade_rewind_time))
	var skater_snap: SkaterNetworkState = blade_snap.get_skater_state(peer_id)
	var skater_prev_snap: SkaterNetworkState = blade_prev_snap.get_skater_state(peer_id)
	if skater_snap == null or skater_prev_snap == null:
		return
	if skater_snap.is_ghost:
		return
	# Committed to a body check, the stick is off the ice: the body or nothing,
	# as in the host's present-time loop.
	if skater_snap.hit_committed:
		return
	# A committed shot block withdraws the blade from puck play — the same
	# withdrawal the present-time loop applies in PuckController. Judged from the
	# REWOUND snapshot (like is_ghost) so the verdict matches the stance the
	# claimant actually held at send time. The client suppresses the claim itself
	# while blocking (LocalController), but the grant is decided here.
	if skater_snap.shot_state == SkaterStateMachine.State.SHOT_BLOCKING:
		return
	# A stick mid-lift or held up pokes nothing (the same withdrawal as the
	# present-time loop).
	if skater_snap.blade_up or skater_snap.stick_tied \
			or StickCheckRules.is_stick_busy(skater_snap.stick_check_phase):
		return
	# Down pokes nothing, except a diver's stick laid out along the ice.
	if skater_snap.knockdown_timer > 0.0 and not skater_snap.diving:
		return
	# The attacker's blade is client-authoritative aim; ClaimantView is what bounds
	# it against the host's own body and blade reconstruction.
	if not _claimant.resolve(_registry, peer_id, skater_snap,
			record.controller as SkaterController,
			blade_rewind_time, _state_buffer.newest_host_timestamp()):
		return
	var blade_curr: Vector3 = _claimant.clamp_blade(client_blade_curr, skater_snap)
	var blade_prev: Vector3 = _claimant.clamp_blade(client_blade_prev, skater_prev_snap)
	# Host-only claim-outcome telemetry (no-op off the host): the claim reached the
	# rewound geometry test. A check_poke fail is the "reached for it, didn't get it"
	# signal — a high miss FRACTION on the host row flags a rewind not reproducing
	# the client's view. See NetworkTelemetry / network_sessions.
	NetworkTelemetry.record_poke_claim()
	if not PuckInteractionRules.check_poke(puck_prev, puck_pos, blade_prev, blade_curr,
			PuckController.POKE_RADIUS + _DRAWN_STICK_SLACK_M):
		NetworkTelemetry.record_poke_claim_miss()
		# HOW badly (see PickupClaimResolver's matching call): ~1.0-1.2 is a
		# boundary graze, >2 means the rewind reconstructed something unrelated.
		NetworkTelemetry.record_claim_miss_separation(
				PuckInteractionRules.sweep_separation(puck_prev, puck_pos, blade_prev, blade_curr),
				PuckController.POKE_RADIUS)
		return
	# Pass the intended victim through so apply guards against the carrier
	# having changed (X → Z) between claim send and apply. Looked up from the
	# claimant's expected target (above), not from the current `puck.carrier`.
	pc.apply_lag_comp_poke(record.skater, expected_record.skater)
