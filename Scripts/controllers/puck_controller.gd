class_name PuckController
extends Node

const PICKUP_RADIUS: float = 0.5
# How far over the ice a swung blade (Skater.hit_intent) strikes a hopping puck:
# the biggest pop a stick battle gives (~25 cm) and the lift of the swing's arc.
const HIT_REACH_UP_M: float = 0.35
# What a loose puck does on meeting a blade (_judge_touch).
enum Touch { DEFLECT, HIT, TIED_BOBBLE, BOBBLE, CATCH }
const POKE_RADIUS: float = GameRules.POKE_RADIUS_M
# Contested-pickup squirt tuning (see PuckCollisionRules.contested_pickup_velocity).
# The exit is biased toward the stronger blade and paced by the combined blade
# momentum, clamped here; a true deadlock pops out sideways at contest_deadlock_speed.
# Speeds are kept gentle so faceoffs read as doable rather than a coin flip:
# winning a draw should deliver the puck toward your target at a pace you can skate
# onto (contest_min_speed), while a hard committed sweep still snaps it out toward
# contest_max_speed. A true 50/50 only trickles off the dot (contest_deadlock_speed)
# and stays a live loose puck to keep battling for, instead of firing to a random side.
@export var contest_min_speed: float = 1.5
@export var contest_max_speed: float = 9.0
@export var contest_deadlock_speed: float = 1.2
@export var contest_deadlock_threshold: float = 0.5  # net blade momentum (m/s) below which it's a 50/50
# Faceoff-draw timing REWARD (see FaceoffDrawRules.timing_weight). When a center is
# draw-tracking (armed by PhaseCoordinator), its contest momentum is the retained
# swipe crest (SkaterController.faceoff_draw_*) scaled by this timing weight, so a
# blade crest landing on the drop wins decisively and a late stab is discounted.
# contest_draw_timing_bonus is the peak multiplier added for a crest right on the
# drop; it eases to contest_draw_timing_min_weight by contest_draw_timing_miss_
# window seconds later. Off a faceoff (board scrambles) no center is tracking, so
# the contest keeps reading the raw blade velocity — these don't apply.
@export var contest_draw_timing_bonus: float = 0.4
@export var contest_draw_timing_miss_window: float = 0.35
@export var contest_draw_timing_min_weight: float = 0.7
# Stick-lift geometry: how close the attacker's (lifted) blade must be to the
# carrier's hand→blade shaft, and how far below it, to hook under and pop it up.
const STICK_LIFT_RADIUS: float = GameRules.STICK_LIFT_RADIUS_M
const STICK_LIFT_UNDER_MARGIN: float = 0.0

@export var extrapolation_max_ms: float = 50.0
# Below this speed (m/s) the along-track decomposition in PuckHandoffRules is
# meaningless: the smoother's snap guard falls back to the plain distance
# check (covers faceoff/goal-reset teleports, at rest), and a triggered snap
# isn't counted as divergence telemetry (resets are legitimate teleports).
const _HANDOFF_MIN_SPEED: float = 2.0
# Along-track smoother error is tolerated up to velocity × this window before
# snapping — the expected timeline offset across the release-seed → snapshot
# prediction seam, which the SmoothDamp tail (not a teleport) absorbs.
const _ALONG_SNAP_TIME_S: float = 0.3
# Critically-damped smoothing time (s) for the loose-puck position. Slightly above
# the skater's so bounce overshoot blends out cleanly.
@export var position_smooth_time: float = 0.06
# Smart extrapolation: when the forward dead-reckon would carry the puck across a
# board within the lead window, stop leading for that frame and hold at the newest
# authoritative position instead of projecting through the boards (see _interpolate).
@export var stop_extrapolation_at_boards: bool = true
@export var carry_smoothing_speed: float = 80.0
# Optimistic (visual-only) pickup: a loose pickup is treated as uncontested —
# safe to attach locally before the host confirms — only when no other skater's
# blade is within this radius of the puck on our rendered view. Inflated past
# PICKUP_RADIUS to absorb the ~interp-delay lag in other skaters' rendered
# positions, so a converging opponent still trips it. Tune up for fewer
# rollbacks, down for snappier attaches in light traffic.
@export var contest_danger_radius: float = 1.5

var puck: Puck = null
var is_server: bool = false

# ── State ─────────────────────────────────────────────────────────────────────
var _carrier_peer_id: int = -1            # server-side authoritative carrier
var _local_carrier_skater: Skater = null  # client-side: local skater while carrying
# Client-side carrier VIEW (peer id, -1 = loose), driven EXCLUSIVELY by the
# carrier events — pickup grant / carrier-changed / steal / drop, arriving via
# reliable RPC or the snapshot event block — never by world state (unreliable
# ordering vs locally-predicted transitions). This is what LocalController's
# claim gate branches on. Never substitute puck.carrier: it is HOST-only and
# reads loose forever on a client.
var _client_carrier_peer_id: int = -1
# Client-side: the remote skater currently carrying, when it's NOT the local
# player. While set, the puck is pinned to this skater's interpolated blade
# rather than interpolating from its own buffer, so it shares the carrier's
# render timeline instead of drifting off the stick on an independent delay.
var _remote_carrier_skater: Skater = null
# Client-side optimistic pickup (visual only). When the local blade enters an
# uncontested loose puck, the puck pins to it immediately so the grab looks
# instant, but the carry state machine does NOT engage until the host confirms
# via notify_local_pickup — on grant the pin promotes seamlessly, on timeout or
# a different carrier it rolls back to interpolation. Gating on "uncontested"
# preserves the no-pickup-prediction guarantee for contested plays (the case
# where rollback feels worse than the round-trip).
var _provisional_carrier_skater: Skater = null
var _provisional_deadline: float = -1.0       # local_time past which we roll back
# Post-loss lockout: don't optimistically re-grab while the host's reattach
# cooldown would still refuse us, which would attach then visibly pop off.
var _provisional_lockout_until: float = -1.0
const _PROVISIONAL_TIMEOUT_S: float = 0.3     # floor; scaled up by RTT in try_provisional_pickup
var _prev_puck_pos: Vector3 = Vector3.ZERO
var _state_buffer: Array[BufferedPuckState] = []
# ── Release seed (Phase 4b) ──────────────────────────────────────────────────
# A local release/nudge seeds the loose-puck prediction from the client's own
# release instant instead of waiting for a host snapshot: while active,
# _predict_loose runs the shared analytic sim forward from (seed pos, vel,
# stamp) rather than from the newest buffered snapshot — which still shows the
# puck carried until the host processes our release ~one-way later. The seed
# hands over to normal snapshot prediction the moment the newest snapshot is
# BOTH loose (carrier == -1) and stamped at/after the seed (the host's view of
# this same release), measuring shot-launch divergence at that handover. The
# timeout is the deep-loss escape hatch: if no confirming snapshot ever lands
# (host never got the release, or we lost every broadcast), fall back to
# whatever the buffer says rather than predicting a shot the host never fired.
var _release_seed_active: bool = false
var _release_seed_stamp: float = 0.0      # host time of the release; for his own, _render_instant() at it
var _release_seed_pos: Vector3 = Vector3.ZERO
var _release_seed_vel: Vector3 = Vector3.ZERO
const _RELEASE_SEED_TIMEOUT_S: float = 0.5  # ~2× worst healthy RTT + broadcast interval
# Whether the seed is this client's prediction of its own blade's touch, not a
# release. A snapshot confirms a touch only from this far past it: the host may
# meet the blade a tick or two after this client does, and a snapshot from
# between shows the puck untouched.
var _seed_is_touch: bool = false
const _TOUCH_CONFIRM_MARGIN_S: float = 3.0 / Constants.PHYSICS_TICK
# Whether the seed is a one-timer's shot. Its puck was loose before it as well, so
# a loose snapshot stamped after it may still be from before the host's contact:
# one confirms it by being on the shot (PuckHandoffRules.shows_the_shot), or by
# being this far past it, when the host never took the shot or something has
# already turned it.
var _seed_is_one_timer: bool = false
# Who lets a seeded release go and where the puck sat off him as he did; null for a
# puck nobody carried. Read by a predicted keeper's world for the ticks before it.
var _seed_releaser: Skater = null
var _seed_offset: Vector3 = Vector3.ZERO
# Client: another player's shot, announced ahead of leaving and played on its tick.
# While it flies the puck is drawn loose on the seed, and the carrier view, which
# only events write, still names him.
var _announced := AnnouncedRelease.new()
# Client: whether another player's catch is drawn before the host's word on it.
var predicts_remote_catches: bool = true
# Client: the remote skater this client predicts has just caught the loose puck
# (_predict_remote_catch), drawn with it until the host's carrier event confirms it or
# its snapshots show the puck go by. The carrier view stays loose until then.
var _caught_by: Skater = null
var _caught_at: float = 0.0  # host time
var _catch_prev_pos: Vector3 = Vector3.ZERO
var _catch_prev_frame: int = -2
# Nobody's catch is predicted until this local_time(), after one that was not.
var _catch_quiet_until: float = 0.0
const _CATCH_TIMEOUT_S: float = 0.4
const _CATCH_QUIET_S: float = 0.15
# With another stick this near the puck, whose it will be is not predicted.
const _CATCH_CONTEST_M: float = 1.0
# How long a puck has been loose before a catch of it is predicted.
const _CATCH_LOOSE_S: float = 0.1
# The last remote this client saw lose the puck, and when (local_time()): the host lets
# him have it back no sooner than his reattach cooldown.
var _let_go_by: Skater = null
var _let_go_at: float = -1000.0
# Callable (peer_id: int) -> Skater, or null.
var _skater_resolver: Callable = Callable()
const _ONE_TIMER_CONFIRM_S: float = 0.12
# Client: the local skater whose blade this tick's predicted puck is tested
# against. LocalController names him on each tick his stick could play a loose
# puck, and the test consumes it.
var own_blade_skater: Skater = null
# Client: the local skater whose body may block the loose puck this tick, set by
# LocalController each tick it could and taken by _predict_own_touch.
var own_body_skater: Skater = null
# The predicted puck one tick back, for the swept test; current only while
# _own_prev_frame is the last physics frame.
var _own_prev_pos: Vector3 = Vector3.ZERO
var _own_prev_frame: int = -2
# local_time() until which his blade's next touch is not predicted: the cooldown
# the host puts on him at the touch this one predicted.
var _own_touch_quiet_until: float = 0.0
# The same for his own feet, which his stick does not wait on.
var _own_feet_quiet_until: float = 0.0
# Client: the local skater whose blade is tested against the puck a remote
# carrier holds. LocalController names him on each tick his stick could poke
# it, and the test consumes it.
var own_poke_skater: Skater = null
# The pinned puck one tick back, for the swept test; current only while
# _poke_prev_frame is the last physics frame.
var _poke_prev_pos: Vector3 = Vector3.ZERO
var _poke_prev_frame: int = -2
# local_time() by which the host's carrier event must confirm a strip this
# client predicted off its own poke; negative with none predicted. Until then
# the puck is drawn loose on the touch seed while the carrier view, which only
# events write, still names the carrier.
# Where a pickup claim's puck is on this client: the drawn one (a pin of its
# own, the interpolated fallback), the loose prediction, or nowhere loose.
enum ClaimPuck { DRAWN, PREDICTED, NONE }
var _claim_puck: ClaimPuck = ClaimPuck.DRAWN
var _predicted_strip_deadline: float = -1.0
# The confirm is a lead and a one-way trip behind the prediction; this much on
# top of the round trip, within these bounds (the seed's own timeout is above).
const _STRIP_CONFIRM_SLACK_S: float = 0.1
const _STRIP_CONFIRM_MIN_S: float = 0.2
const _STRIP_CONFIRM_MAX_S: float = 0.45
# A strip the host did not confirm goes back onto the carrier's stick over this
# long, from where it was drawn loose, and his blade predicts no other for the
# quiet after it.
const _STRIP_TAKEBACK_S: float = 0.1
const _STRIP_TAKEBACK_QUIET_S: float = 0.3
var _takeback_offset: Vector3 = Vector3.ZERO
var _takeback_left: float = 0.0
var _own_poke_quiet_until: float = 0.0
var is_extrapolating: bool = false

# Returns Array[Goalie]: feeds the host drive's contact detection (forwarded to
# the puck in set_goalie_provider) and the client prediction's goalie stop.
var _goalie_provider: Callable = Callable()
# ── Phase-3/4b loose-puck prediction scratch (client only; see _predict_loose) ──
var _predict_frame_scratch: PuckGeometryCollision.Result = null
var _predict_tick_result: PuckAuthorityRules.TickResult = null
var _whole_tick := PuckAuthorityRules.TickResult.new()
var _predict_obstacle_scratch: SweptDiscOBB.Result = null
var _predict_obstacle_result: PuckObstacleCollision.Result = null
# NativePuckStep (null = extension absent, GDScript step). Same factory as the
# host drive's instance, so prediction and authority run the identical step.
var _native_step: RefCounted = null
# Per-re-predict goalie-box gather scratches (GoalieContactDetector
# .gather_boxes) — reused so the per-frame predictor allocates nothing.
var _gather_packed := PackedFloat32Array()
var _gather_parts: Array = []
var _gather_goalies: Array = []
var _gather_velocities := PackedVector3Array()
# Scratch for the reachable-end goalie filter in _run_prediction — reused per frame.
var _reachable_goalies: Array = []
# Shared read-only empty (const arrays are frozen): the no-goalie-reachable default
# on every mid-ice re-predict, instead of allocating a fresh `[]` per frame.
const _NO_GOALIES: Array = []
var _predict_goalie_contact: GoalieContactDetector.Contact = null
var _predict_obb_scratch: SweptDiscOBB.Result = null
# _run_prediction's output slots (filled per call; members so the per-frame
# prediction allocates nothing and the seed-handover probe can reuse the loop).
var _sim_pos: Vector3 = Vector3.ZERO
var _sim_vel: Vector3 = Vector3.ZERO
var _sim_stopped: bool = false
var _touch_load: float = 0.0
# Cross-frame latches for the predicted contact cues. The prediction is a
# stateless re-predict from the newest snapshot every frame, so one physical
# contact stays inside the re-simulated span (and keeps being re-detected) for
# ~a one-way trip until a post-contact snapshot advances the base — up to
# PUCK_PREDICT_MAX_S under loss. Mirroring the host drive's cross-tick contact
# latches, a cue fires only on the rising edge: this frame's span contains the
# contact class, last frame's didn't. A gap in prediction coverage (carry pin,
# whistle, fallback interpolation) resets the latches so the first contact of
# the next loose flight isn't eaten by a stale latch.
var _pred_cue_post_prev: bool = false
var _pred_cue_net_prev: bool = false
var _pred_cue_boards_prev: bool = false
var _pred_cue_goalie_prev: bool = false
var _pred_cue_frame_ms: int = -10_000
const _PRED_CUE_STALE_MS: int = 250
# The victim's forced lift, set only while a stick-lift strip is being applied,
# so the synchronous puck_stripped_from handlers (sound + victim notify) can tell
# a stick lift apart from a poke/body-check strip and send its length. Read via
# stick_lift_forced_seconds(); always zeroed right after apply_stick_lift_strip.
var _processing_stick_lift_s: float = 0.0

# Reused scratch objects for the per-tick interpolation lookup + output.
var _scratch_bracket := BufferedStateInterpolator.BracketResult.new()
var _scratch_interp := PuckNetworkState.new()
# Critically-damped position smoother for the loose puck (see
# _smooth_apply_and_prune). Reseeded from the puck's live position on every
# fresh entry into the loose modes (carry / pin → loose), so it blends those
# seams instead of snapping — subsumes the former rejoin-blend.
var _smooth_pos: Vector3 = Vector3.ZERO
var _smooth_vel: Vector3 = Vector3.ZERO
var _smooth_initialized: bool = false
const _SMOOTH_SNAP_DIST: float = 2.0  # pathological gap → snap rather than slide

func get_buffer_depth() -> int:
	return _state_buffer.size()


func get_carrier_peer_id() -> int:
	return _carrier_peer_id

# Client-side carrier view (see _client_carrier_peer_id). -1 = loose/unknown.
func get_client_carrier_peer_id() -> int:
	return _client_carrier_peer_id

# The carrier's Skater on this client's view, when spawned locally: the pinned
# remote carrier or the local skater. Null while loose, or when the carrier's
# skater isn't available here (unspawned record) — callers that need geometry
# (poke/stick-lift aim) must handle null.
func get_client_carrier_skater() -> Skater:
	if _local_carrier_skater != null and is_instance_valid(_local_carrier_skater):
		return _local_carrier_skater
	if _remote_carrier_skater != null and is_instance_valid(_remote_carrier_skater):
		return _remote_carrier_skater
	return null

# Whoever this peer draws the puck on: the host's carrier, or a client's pin —
# local, provisional or remote. Null while the puck is drawn loose.
# Whether the puck the host will test a pickup claim against is within `radius`
# of `blade`, for a caller that has found the DRAWN puck there. The two part
# after a carrier lets go: the event runs ahead of the tick, the newest
# snapshot can still show the carry, and the drawn puck is then eased onto its
# flight rather than snapped to it.
func loose_puck_within(blade: Vector3, radius: float) -> bool:
	match _claim_puck:
		ClaimPuck.NONE:
			return false
		ClaimPuck.PREDICTED:
			return _sim_pos.distance_to(blade) <= radius
	return true


func drawn_carrier() -> Skater:
	if is_server:
		return puck.carrier
	if _provisional_carrier_skater != null and is_instance_valid(_provisional_carrier_skater):
		return _provisional_carrier_skater
	if _predicted_strip_deadline >= 0.0 or _announced_in_flight():
		return null
	if _caught_by != null and is_instance_valid(_caught_by):
		return _caught_by
	return get_client_carrier_skater()

# Callable (Skater) -> int peer_id, or -1 if not registered.
var _peer_id_resolver: Callable = Callable()
# Host-only. Callable (grabber: Skater, grabber_peer_id: int, blade_pos: Vector3,
# blade_vel: Vector3, now: float) -> bool — PickupClaimResolver.arbitrate_present_grab,
# wired by GameManager. Consulted at the present-time pickup grant moment so a
# pending lag-comp claim contests the grab by STAMP instead of always losing to
# whichever blade is host-live (the "host wins every 50/50" hole). True = the
# resolver consumed the grab (contest squirt / pending granted) — don't set carrier.
var _present_grab_arbiter: Callable = Callable()


func set_present_grab_arbiter(arbiter: Callable) -> void:
	_present_grab_arbiter = arbiter
# Callable () -> Array[Skater] of all active skaters. Host-only interaction detection.
var _skater_getter: Callable = Callable()
# Live Skater -> team_id dict owned by PlayerRegistry. Read in the
# host-side poke-check loop at the physics rate — used to be a Callable that
# internally scanned the player dict, which doubled up the cost.
var _team_id_by_skater: Dictionary = {}

# ── Signals (server-side puck events, GameManager listens) ───────────────────
# `settle_s`: how long the catch leaves the carrier settling (0 = clean).
signal puck_picked_up_by(peer_id: int, settle_s: float, feed: Vector2)  # feed: puck − carrier at the catch, world XZ
signal puck_released_by_carrier(peer_id: int)
# `peer_id` is the dispossessed carrier; `stripper_peer_id` is the defender who
# took the puck (poke / stick-lift / body-check), or -1 when a goalie stripped
# it. Stat attribution credits the takeaway to the stripper.
signal puck_stripped_from(peer_id: int, stripper_peer_id: int)
signal puck_poke_checked_by(peer_id: int)  # defender who poke-stripped the carrier
signal puck_touched_while_loose(peer_id: int)  # deflection or body block — peer who touched
signal puck_touched_by_goalie(goalie: Goalie)  # puck contacted a goalie body while a shot was in flight

# ── Signals (client-only predicted contact cues, GameManager plays sound/VFX) ──
# Fired from the loose-puck prediction the instant the predicted flight rings a
# post / thumps the net frame / caroms off the boards / meets a goalie. Without
# these the only cue is the host's broadcast, which lands ~RTT late and can be
# lost outright — so the client would hear its own post ping a beat after seeing
# it. Emission is edge-latched across frames (the stateless
# re-predict re-detects the same contact every frame until the snapshot base
# passes it — see the _pred_cue_*_prev latches in _run_prediction) and the
# host's broadcast of the same contact is echo-suppressed in GameManager
# (_cue_is_echo).
signal predicted_post_contact(position: Vector3, speed: float)
signal predicted_net_contact(position: Vector3, speed: float)
signal predicted_board_contact(position: Vector3, speed: float)
signal predicted_goalie_contact(position: Vector3, speed: float)
# Client: the local skater's own blade on the puck, as this client predicts it
# (a redirect, a swing or a bobble off a loose puck; a poke off a carrier's
# stick; his body in a shot's way). Each fires once, where the prediction is
# seeded, and the host's broadcast of it is echo-suppressed the same way. Each
# carries what the host's cue does (Puck.contact_speed): a blade touch how far
# it changed the puck's velocity and the speed the puck left at, a strip the
# speed it left at, a block the speed it arrived at.
signal predicted_blade_touch(position: Vector3, speed: float, exit_speed: float)
signal predicted_strip(position: Vector3, speed: float)
signal predicted_body_block(position: Vector3, speed: float)
signal predicted_lift(position: Vector3, speed: float)
# Client: another player's announced release leaves his stick on this screen.
signal announced_release_played(releaser_peer_id: int, position: Vector3, speed: float,
		is_slapper: bool)
# Client: the local skater's own catch, pinned ahead of the host's grant.
signal predicted_pickup(skater: Skater)

# ── Setup ─────────────────────────────────────────────────────────────────────
func setup(assigned_puck: Puck, assigned_is_server: bool) -> void:
	puck = assigned_puck
	is_server = assigned_is_server
	puck.set_server_mode(is_server)
	# Cooldown expiry timestamps share the host's local_time base (the same clock
	# StateBufferManager stamps rewind snapshots with) so is_on_cooldown_at can be
	# queried at a claimant's view-time. Injected here to keep the actor clock-agnostic.
	puck.set_time_provider(NetworkManager.local_time)
	process_physics_priority = 1  # Run after Skater's integration so blade world pos is current
	puck.set_carrier_view(drawn_carrier)
	if is_server:
		puck.puck_released.connect(_on_puck_released)
		puck.puck_stripped.connect(_on_puck_stripped)
		puck.puck_touched_loose.connect(func(s: Skater) -> void: puck_touched_while_loose.emit(_peer_id_resolver.call(s)))
		puck.puck_body_blocked.connect(func(s: Skater) -> void: puck_touched_while_loose.emit(_peer_id_resolver.call(s)))
		puck.puck_touched_goalie.connect(func(g: Goalie) -> void: puck_touched_by_goalie.emit(g))
		# The analytic sim IS the authority for the loose puck on every host —
		# the puck's own _physics_process drives it (the goalie provider is
		# forwarded in set_goalie_provider). This is what lets clients run the
		# same sim predictively.
	else:
		# Phase-3/4b prediction scratch (built once; the loose-puck predictor —
		# which also carries the shooter's own release via the seed — runs per
		# physics frame and must allocate nothing). No contact-signal wiring:
		# the client puck has no physics body (it's a plain Node3D) — contacts
		# are detected analytically inside the prediction loop itself.
		_predict_frame_scratch = PuckGeometryCollision.Result.new()
		_predict_tick_result = PuckAuthorityRules.TickResult.new()
		_predict_obstacle_scratch = SweptDiscOBB.Result.new()
		_predict_obstacle_result = PuckObstacleCollision.Result.new()
		_predict_goalie_contact = GoalieContactDetector.Contact.new()
		_predict_obb_scratch = SweptDiscOBB.Result.new()
		_native_step = NativePuckStepFactory.make_configured()

func set_peer_id_resolver(resolver: Callable) -> void:
	_peer_id_resolver = resolver

func set_skater_getter(getter: Callable) -> void:
	_skater_getter = getter

func set_team_id_by_skater(d: Dictionary) -> void:
	_team_id_by_skater = d


# A Callable returning the live Array[Goalie], for the analytic puck drive's goalie
# contact detection (host) and the client prediction's goalie stop. Injected by
# GameManager; forwarded to the puck so its host drive can detect goalie contacts.
func set_skater_resolver(resolver: Callable) -> void:
	_skater_resolver = resolver


# Whoever drawn_carrier draws the puck on, as of host time `at`: a catch this client
# has only predicted is not one before its instant.
func drawn_carrier_at(at: float) -> Skater:
	if _caught_by != null and at < _caught_at:
		return null
	return drawn_carrier()


func seed_releaser() -> Skater:
	return _seed_releaser


func seed_offset() -> Vector3:
	return _seed_offset


func set_goalie_provider(provider: Callable) -> void:
	_goalie_provider = provider
	if puck != null:
		puck.set_goalie_provider(provider)

func _physics_process(delta: float) -> void:
	if puck == null:
		return
	if is_server:
		var t0: int = Time.get_ticks_usec()
		_check_interactions()
		_prev_puck_pos = puck.get_puck_position()
		HostCostProbe.record(HostCostProbe.Section.PUCK_PHYS, Time.get_ticks_usec() - t0)
		return
	# A despawned / demoted remote carrier drops the pin back to interpolation.
	if _remote_carrier_skater != null and not is_instance_valid(_remote_carrier_skater):
		_remote_carrier_skater = null
	# Drop an optimistic pin the instant it stops being legitimate: the puck went
	# dead (whistle/goal — host is about to reset it) or we got ghosted (offside —
	# can't hold the puck). Timeout/grant/steal are handled below and in the RPCs.
	if _provisional_carrier_skater != null and (puck.pickup_locked \
			or not is_instance_valid(_provisional_carrier_skater) \
			or _provisional_carrier_skater.is_ghost or _provisional_carrier_skater.is_knocked_down):
		_clear_provisional()
	# Same freed-object guard as the remote/provisional pins: a despawn/demote
	# that lands before the carrier-drop notification must not dereference a
	# freed skater for the gap frame.
	if _local_carrier_skater != null and not is_instance_valid(_local_carrier_skater):
		_local_carrier_skater = null
	_claim_puck = ClaimPuck.DRAWN
	_play_announced_release()
	if _local_carrier_skater != null:
		is_extrapolating = false
		_smooth_initialized = false
		_pin_puck_to_carrier(_local_carrier_skater, delta)
		if NetworkTelemetry.instance: NetworkTelemetry.instance.puck_mode = "pinned"
	elif _provisional_carrier_skater != null:
		if not is_instance_valid(_provisional_carrier_skater) or NetworkManager.local_time() > _provisional_deadline:
			# No host grant arrived in time (or the carrier despawned): roll back to
			# interpolation. The buffer stayed warm during the pin, so the hand-off
			# is seamless. This is the felt "grab, then lose it" — the host silently
			# declined the claim (no grant, no steal). The predicate gate above should
			# drive this toward zero; the counter proves it session-over-session.
			NetworkTelemetry.record_provisional_timeout()
			_clear_provisional()
			_interpolate(delta)
			if NetworkTelemetry.instance: NetworkTelemetry.instance.puck_mode = "interpolating"
		else:
			is_extrapolating = false
			_smooth_initialized = false
			_pin_puck_to_carrier(_provisional_carrier_skater, delta)
			if NetworkTelemetry.instance: NetworkTelemetry.instance.puck_mode = "pinned_provisional"
	elif _remote_carrier_skater != null:
		if _predicted_strip_deadline >= 0.0 and (not _release_seed_active \
				or NetworkManager.local_time() > _predicted_strip_deadline):
			_take_back_predicted_strip()
		if _predicted_strip_deadline >= 0.0 or _announced_in_flight():
			_predict_loose(delta)
			_track_loose_velocity(delta)
		else:
			is_extrapolating = false
			_smooth_initialized = false
			_pin_puck_to_carrier(_remote_carrier_skater, delta)
			_ease_taken_back_puck(delta)
			_claim_puck = ClaimPuck.NONE
			if NetworkTelemetry.instance: NetworkTelemetry.instance.puck_mode = "pinned_remote"
			_predict_own_poke()
	elif _holds_predicted_catch():
		is_extrapolating = false
		_smooth_initialized = false
		_pin_puck_to_carrier(_caught_by, delta)
		_claim_puck = ClaimPuck.NONE
		if NetworkTelemetry.instance: NetworkTelemetry.instance.puck_mode = "pinned_caught"
	else:
		# Phase-3/4b: ONE predicted mode for every loose puck — including the
		# shooter's own shot, which _predict_loose runs from the local release
		# seed until the host's snapshots catch up. The interpolated past is
		# the fallback for stale data (deep loss) / clock warmup.
		if not _predict_loose(delta):
			_interpolate(delta)
			if NetworkTelemetry.instance:
				NetworkTelemetry.instance.puck_mode = "interpolating"
		_track_loose_velocity(delta)


# Rendered loose-puck velocity, one tick stale — the arrival velocity the
# reception cushion reads at the attach instant. The client's physics body is
# frozen (velocity ~0) and the newest buffered snapshot can already be
# post-catch when the pickup notify lands, but the rendered timeline trails
# the newest snapshot by the interpolation delay, so at that moment it still
# shows the pre-catch flight — which is also exactly what the player saw the
# puck doing, and the flight the local one-timer and deflect judge. Client-only
# (the host reads the live analytic velocity).
var _loose_vel_prev_pos: Vector3 = Vector3.INF
var rendered_loose_velocity: Vector3 = Vector3.ZERO
# Host: who caught last and the receiver-relative speed it arrived at (sound).
var _granted_arrival_skater: Skater = null
var _granted_arrival_speed: float = 0.0


func _track_loose_velocity(delta: float) -> void:
	var pos: Vector3 = puck.get_puck_position()
	if _loose_vel_prev_pos.is_finite() and delta > 0.0:
		rendered_loose_velocity = (pos - _loose_vel_prev_pos) / delta
	_loose_vel_prev_pos = pos

# ── Lag Compensation ─────────────────────────────────────────────────────────
# Called by GameManager after validating a client pickup claim against the
# state buffer. Re-checks carrier == null so a concurrent _check_interactions
# detection (which needs no validation) is never double-applied, and the lock so
# a claim resolving after a goal or a goalie's cover can't take the puck back.
# `catch_load` is the claim's reception load, judged on the rewound contact like its
# catch verdict; scripted grants pass 0 (no settle).
func apply_lag_comp_pickup(skater: Skater, catch_load: float = 0.0) -> void:
	if not is_instance_valid(skater) or puck.carrier != null or puck.pickup_locked:
		return
	_grant_catch(skater, puck.get_puck_velocity() - skater.velocity, catch_load)


# Every host catch lands here. The settle a catch at `catch_load` costs rides the
# pickup signal; the cushion's give returns to the seat as the settle ends.
func _grant_catch(skater: Skater, relative_velocity: Vector3, catch_load: float) -> void:
	var settle_s: float = PuckReceptionRules.settle_time(
			catch_load, puck.settle_clean_load, puck.settle_max_s)
	_granted_arrival_skater = skater
	_granted_arrival_speed = relative_velocity.length()
	skater.trigger_reception_cushion(relative_velocity, catch_load, settle_s)
	puck.set_carrier(skater)
	_on_puck_picked_up(skater, settle_s, Vector2(relative_velocity.x, relative_velocity.z))


# Client-side cushion for a carrier this machine just learned of, from its own
# view of the arrival. `hold_s` < 0 estimates the settle from that view (an
# observer); the carrier's own client passes the time its lock has left.
func _cushion_from_rendered(skater: Skater, hold_s: float) -> void:
	# The host cushioned the catch at its grant, and tracks no rendered flight.
	if NetworkManager.is_host:
		return
	var relative_vel: Vector3 = rendered_loose_velocity - skater.velocity
	var catch_load: float = PuckReceptionRules.reception_load(rendered_loose_velocity,
			skater.velocity, path_offset_for(skater, puck.get_puck_position(), relative_vel,
					skater.get_blade_contact_global()),
			puck.deflect_min_speed * skater.reception_ceiling_mult,
			puck.alignment_receive_bonus * skater.reception_ceiling_mult) \
			+ hop_load_of(puck.get_puck_position(), rendered_loose_velocity)
	if hold_s < 0.0:
		hold_s = PuckReceptionRules.settle_time(catch_load, puck.settle_clean_load, puck.settle_max_s)
	skater.trigger_reception_cushion(relative_vel, catch_load, hold_s)


# Receiver-relative speed the puck arrived at for `carrier`'s latest catch, as
# this machine saw it — the host from the grant, a client from its rendered
# flight (which holds the pre-catch velocity once the puck pins).
func arrival_speed_for(carrier: Skater) -> float:
	if not is_instance_valid(carrier):
		return 0.0
	if NetworkManager.is_host:
		return _granted_arrival_speed if carrier == _granted_arrival_skater else 0.0
	return (rendered_loose_velocity - carrier.velocity).length()


# Host-only scripted teleports (tutorial staging). Each restarts next tick's
# sweep where the puck landed: the swept pickup / poke / block tests read the
# puck's travel since last tick, and a teleport is not travel — swept, the jump
# hits whatever lies along it (an opposing blade strips a fresh grant straight
# back; any blade collects a puck being parked).

# The pickup path above, then the puck lands on the new blade at once.
func apply_scripted_grant(skater: Skater) -> void:
	apply_lag_comp_pickup(skater)
	if puck.carrier != skater:
		return
	puck.set_puck_position(puck.pinned_position())
	_prev_puck_pos = puck.get_puck_position()


# Parks the puck loose and at rest at `pos`, dropping any carrier.
func stage_scripted(pos: Vector3) -> void:
	puck.stage_at(pos)
	_prev_puck_pos = puck.get_puck_position()


# How far off the path of a puck at `puck_pos`, coming at `relative_velocity` in
# `skater`'s frame, his blade's middle `blade_mid` sits
# (PuckReceptionRules.path_offset) — what his catch, its load and its bobble line
# are read off. The claim resolver passes the claim's own blade, so every
# verdict reads one blade.
func path_offset_for(skater: Skater, puck_pos: Vector3, relative_velocity: Vector3,
		blade_mid: Vector3) -> float:
	return PuckReceptionRules.path_offset(puck_pos, relative_velocity, blade_mid,
			skater.blade_length * 0.5, PICKUP_RADIUS)


# What the hop of a puck at `puck_pos` moving at `puck_vel` adds to a catch's
# load, on every verdict path.
func hop_load_of(puck_pos: Vector3, puck_vel: Vector3) -> float:
	return PuckReceptionRules.hop_load(
			PuckReceptionRules.hop_height(puck_pos, puck_vel), puck.hop_catch_ceiling)


# Lag-comp counterpart for the bobble verdict: idempotent as the deflect's
# below, and the exit is recomputed from the present puck like every deflect.
func apply_lag_comp_bobble(skater: Skater) -> void:
	if not is_instance_valid(skater) or puck.carrier != null or puck.pickup_locked:
		return
	if puck.is_on_cooldown(skater):
		return
	puck.apply_reception_bobble(skater)


# Lag-comp counterpart to apply_lag_comp_pickup for the deflect verdict: the
# claim's rewound state ran PuckReceptionRules.should_receive and decided the
# contact should redirect the puck, not corral it. Same idempotency philosophy —
# skip if the puck is now carried/locked, and skip if the present-time
# _check_interactions already deflected this contact (it sets deflect_cooldown,
# which is_on_cooldown reads), so a contact never deflects twice. The deflect
# itself recomputes from present puck velocity + blade pose, like every other
# deflect, so it stays on the one shared apply_blade_deflect path.
func apply_lag_comp_deflect(skater: Skater) -> void:
	if not is_instance_valid(skater) or puck.carrier != null or puck.pickup_locked:
		return
	if puck.is_on_cooldown(skater):
		return
	puck.apply_blade_deflect(skater)


# Called after PokeClaimResolver validates a client poke claim against the
# state buffer. Idempotency guards:
#   - carrier == null: a host-side _check_interactions detection beat us to
#     the strip, or the carrier released the puck. Skip.
#   - carrier == checker: claimant became the carrier between send and apply
#     (shouldn't happen — client gates on `puck.carrier != skater` — but
#     defend). Skip.
#   - carrier != expected_ex_carrier: the carrier changed between claim send
#     and apply (X → Z). The claimant intended to strip X, not Z; the action
#     isn't valid against Z. Skip.
func apply_lag_comp_poke(checker: Skater, expected_ex_carrier: Skater) -> void:
	if not is_instance_valid(checker) or puck.carrier == null:
		return
	if puck.carrier == checker:
		return
	if puck.carrier != expected_ex_carrier:
		return
	puck.apply_poke_check(checker)
	puck_poke_checked_by.emit(_peer_id_resolver.call(checker))


# Called after StickLiftClaimResolver validates a client stick-lift claim
# against the state buffer. Same idempotency guards as apply_lag_comp_poke
# (carrier null / claimant became carrier / carrier changed). `quality` is the
# hook's, judged on the rewound geometry.
func apply_lag_comp_stick_lift(checker: Skater, expected_ex_carrier: Skater,
		quality: float) -> void:
	if not is_instance_valid(checker) or puck.carrier == null:
		return
	if puck.carrier == checker:
		return
	if puck.carrier != expected_ex_carrier or checker.is_stick_check_cooling():
		return
	_land_stick_lift(checker, quality)


# Both detection paths land here: the carrier's blade is forced up for as long
# as the hook earned, and the puck carries on without it. The lifter goes on the
# shared stick-check cooldown, so the same press held into TIE can't tie the
# stick it just lifted.
func _land_stick_lift(checker: Skater, quality: float) -> void:
	checker.start_stick_check_cooldown()
	var forced_s: float = StickCheckRules.forced_lift_seconds(quality)
	puck.carrier.force_blade_lift(forced_s)
	_processing_stick_lift_s = forced_s
	puck.apply_stick_lift_strip(checker, forced_s + StickCheckRules.REGRAB_MARGIN_S)
	_processing_stick_lift_s = 0.0


func stick_lift_forced_seconds() -> float:
	return _processing_stick_lift_s


# Two blades reach the same loose puck at once (near-simultaneous client claims,
# or two would-be corrallers on the host's present-time tick). Neither ever gets
# possession — the puck squirts free — but its heading is biased toward the
# stronger blade (the vector sum of the two blade momenta) and paced by that
# momentum; a true 50/50 pops out sideways like a pinched seed. All the math is in
# PuckCollisionRules.contested_pickup_velocity, the 50/50's side in contest_side.
#
# Blade kinematics (raw per-tick velocity + world contact point) for BOTH
# contestants are passed in rather than read off the live skaters, so the claim
# path can supply each claimant's REWOUND blade — the kinematics they actually
# saw at their view-time — instead of present-time values sampled up to a contest
# window + RTT later. The host present-time path passes the live values, so the
# two scrambles resolve from the same shared rule on matching inputs. (Draw-crest
# substitution still reads the live skater — the retained faceoff peak isn't in
# the snapshot; see _contest_blade_velocity.)
func apply_contested_pickup(
		skater_a: Skater, skater_b: Skater,
		blade_vel_a: Vector3, blade_vel_b: Vector3,
		blade_pos_a: Vector3, blade_pos_b: Vector3) -> void:
	if not is_instance_valid(skater_a) or not is_instance_valid(skater_b):
		return
	var contest_a: Vector3 = _contest_blade_velocity(skater_a, blade_vel_a)
	var contest_b: Vector3 = _contest_blade_velocity(skater_b, blade_vel_b)
	var incoming: Vector3 = puck.get_puck_velocity()
	var perp_sign: float = PuckCollisionRules.contest_side(
			contest_a, contest_b, blade_pos_a, blade_pos_b, incoming)
	var exit: Vector3 = PuckCollisionRules.contested_pickup_velocity(
			contest_a, contest_b,
			blade_pos_a, blade_pos_b,
			contest_min_speed, contest_max_speed,
			contest_deadlock_speed, contest_deadlock_threshold,
			perp_sign, incoming)
	# Raw blade velocities, not the draw crest: the hop is the squeeze the blades
	# actually made, and a well-timed draw must not earn a bigger pop.
	exit.y = PuckCollisionRules.pinch_lift_speed(blade_vel_a, blade_vel_b,
			blade_pos_a, blade_pos_b, puck.pinch_lift_threshold,
			puck.pinch_lift_gain, puck.pinch_lift_max_speed)
	puck.set_puck_velocity(exit)
	puck.set_skater_cooldown(skater_a, puck.reattach_cooldown)
	puck.set_skater_cooldown(skater_b, puck.reattach_cooldown)
	# The draw is resolved — stop retaining the swipe crest so it can't leak into a
	# later contest (self-expiry backs this up if a center never reaches the puck).
	skater_a.end_draw_tracking()
	skater_b.end_draw_tracking()


# The blade momentum this skater contributes to a contested pickup. At a faceoff a
# center is draw-tracking, so we use its retained swipe crest scaled by how well the
# crest landed on the drop (a well-timed sweep wins decisively; a late stab is
# discounted). Anywhere else — a board scramble — nobody is tracking, so it's the
# `raw_blade_vel` the caller supplies: the live per-tick blade velocity on the host
# present-time path, or the claimant's rewound view-time blade velocity on the
# claim path. (The retained draw crest is host-live state, not snapshotted, so a
# faceoff contest reads it live even on the claim path — acceptable since it's a
# retained peak, not an instantaneous value.)
func _contest_blade_velocity(skater: Skater, raw_blade_vel: Vector3) -> Vector3:
	if not skater.is_draw_tracking():
		return raw_blade_vel
	var weight: float = FaceoffDrawRules.timing_weight(
			skater.draw_since_drop(), contest_draw_timing_miss_window,
			contest_draw_timing_bonus, contest_draw_timing_min_weight)
	return skater.draw_peak_velocity() * weight


# Scans for a SECOND skater that would corral the same loose puck this tick — the
# other half of a contest. Returns the first such skater (excluding `first`), or
# null. Same eligibility gauntlet as the main pickup loop, minus the deflect
# branches: a blade that would only tip or strike the puck (lifted / deflect or
# hit intent / too fast for how near the line it is) isn't corralling, so it isn't a possession contest.
# Host present-time only, and only invoked at the rare instant a pickup is about
# to be granted, so it adds no per-tick cost on the common no-pickup path.
func _find_contesting_corraller(first: Skater, skaters: Array, puck_curr: Vector3,
		puck_airborne: bool, now: float) -> Skater:
	for skater: Skater in skaters:
		if skater == first or skater.is_ghost or skater.is_knocked_down \
				or puck.is_on_cooldown_at(skater, now):
			continue
		if skater.current_shot_state == SkaterStateMachine.State.SHOT_BLOCKING \
				or skater.current_shot_state == SkaterStateMachine.State.FOLLOW_THROUGH:
			continue
		# blade_up / deflect_intent / hit_intent already withdraw the stick; a
		# committed body-check and a stick lift in progress do the same (stick off
		# the ice — no corral).
		if skater.blade_up or skater.deflect_intent or skater.hit_intent \
				or skater.hit_committed \
				or skater.stick_tied \
				or StickCheckRules.is_stick_busy(skater.stick_check_phase):
			continue
		if not PuckReceptionRules.blade_can_interact(skater.blade_up, puck_airborne):
			continue
		var blade_curr: Vector3 = skater.get_blade_contact_global()
		var blade_prev: Vector3 = skater.get_prev_blade_contact_global()
		if not PuckInteractionRules.check_pickup(_prev_puck_pos, puck_curr,
				blade_prev, blade_curr, PICKUP_RADIUS):
			continue
		var puck_vel: Vector3 = puck.get_puck_velocity()
		var offset: float = path_offset_for(skater, puck_curr, puck_vel - skater.velocity,
				blade_curr)
		# Deflect ceiling + on-the-line bonus lean with the RECEIVER's blade curve
		# (Skater.reception_ceiling_mult); the always-catches floor does not.
		if PuckReceptionRules.should_receive(puck_vel, skater.velocity, offset,
				puck.pickup_max_speed,
				puck.deflect_min_speed * skater.reception_ceiling_mult,
				puck.alignment_receive_bonus * skater.reception_ceiling_mult):
			return skater
	return null


# ── Server Interaction Detection ─────────────────────────────────────────────
func _check_interactions() -> void:
	if not _skater_getter.is_valid():
		return
	var puck_curr: Vector3 = puck.get_puck_position()
	var skaters: Array = _skater_getter.call()
	# One clock sample serves every cooldown gate this tick — is_on_cooldown()
	# would otherwise call the injected time provider per skater per loop.
	var now: float = NetworkManager.local_time()

	if puck.carrier != null:
		if not puck.pickup_locked:
			# Hoisted out of the loop — invariant across all checkers.
			var carrier_team: int = _team_id_by_skater.get(puck.carrier, -1)
			var carrier_skater: Skater = puck.carrier
			# Carrier pose is likewise invariant across checkers this tick (a
			# strip/poke breaks the loop) — hoisted out of the stick-lift test.
			var carrier_hand: Vector3 = carrier_skater.upper_body_to_global(
					carrier_skater.get_top_hand_position())
			var carrier_blade: Vector3 = carrier_skater.get_blade_contact_global()
			for skater: Skater in skaters:
				# Down plays no puck — except a diver's stick, laid out to knock it away.
				if skater == puck.carrier or skater.is_ghost \
						or (skater.is_knocked_down and not skater.dive_laid_out):
					continue
				var checker_team: int = _team_id_by_skater.get(skater, -1)
				if not PuckCollisionRules.can_poke_check(carrier_team, checker_team):
					continue
				# Committed to a body check — the stick is off the ice, so no poke
				# (nor stick-lift). It's the body or nothing; matches the loose-puck
				# withdrawal gates and the claim/provisional paths.
				if skater.hit_committed:
					continue
				# A committed shot block is the same bargain for the blade: it is
				# choreographed flat across the lane and stops tracking the cursor,
				# so it pokes and lifts nothing. The body is what the block buys, and
				# a puck carried into it comes off the stick.
				if skater.current_shot_state == SkaterStateMachine.State.SHOT_BLOCKING:
					if _body_blocks(skater, _prev_puck_pos, puck_curr):
						puck.apply_block_strip(skater,
								PuckInteractionRules.body_block_contact_normal(
										_prev_puck_pos, puck_curr,
										_body_block_axis(skater, _prev_puck_pos, puck_curr)))
						break
					continue
				var blade_curr: Vector3 = skater.get_blade_contact_global()
				# Stick lift: a hooking blade under the carrier's shaft pops their
				# blade up and strips the puck. A stick mid-lift or otherwise up
				# (a raised deflect, a forced pop) pokes nothing — it's off the ice.
				if skater.stick_check_phase == StickCheckRules.Phase.HOOK:
					if not skater.is_stick_check_cooling() and PuckInteractionRules.check_blade_under_stick(
							blade_curr, carrier_hand, carrier_blade,
							STICK_LIFT_RADIUS, STICK_LIFT_UNDER_MARGIN):
						_land_stick_lift(skater, StickCheckRules.hook_quality(
								PuckInteractionRules.distance_to_shaft(
										blade_curr, carrier_hand, carrier_blade),
								STICK_LIFT_RADIUS))
						break
					continue
				if skater.blade_up or skater.stick_tied \
						or StickCheckRules.is_stick_busy(skater.stick_check_phase):
					continue
				var blade_prev: Vector3 = skater.get_prev_blade_contact_global()
				if PuckInteractionRules.check_poke(_prev_puck_pos, puck_curr,
						blade_prev, blade_curr, POKE_RADIUS):
					puck.apply_poke_check(skater)
					puck_poke_checked_by.emit(_peer_id_resolver.call(skater))
					break
	else:
		if not puck.pickup_locked:
			# Body block first: a puck driven into a player's torso is absorbed/dampened before
			# any stick play. If one lands, the velocity changed this tick — skip the pickup pass.
			if _check_body_blocks(skaters, puck_curr, now):
				return
			# On-ice/off-ice gate is invariant across skaters this tick.
			var puck_airborne: bool = puck.is_airborne()
			for skater: Skater in skaters:
				if puck.is_on_cooldown_at(skater, now) or not _stick_plays_loose(skater):
					continue
				if not _blade_meets(skater, _prev_puck_pos, puck_curr, puck_airborne):
					continue
				match _judge_touch(skater, puck_curr, puck.get_puck_velocity()):
					Touch.DEFLECT:
						puck.apply_blade_deflect(skater)
					Touch.HIT:
						puck.apply_blade_hit(skater)
					Touch.TIED_BOBBLE:
						puck.apply_tied_bobble(skater)
					Touch.BOBBLE:
						puck.apply_reception_bobble(skater)
					Touch.CATCH:
						_grant_or_contest(skater, skaters, puck_curr, puck_airborne, now)
				return
			_check_feet(skaters, puck_curr, now)


# The feet take what no stick did (FeetRules).
func _check_feet(skaters: Array, puck_curr: Vector3, now: float) -> void:
	for skater: Skater in skaters:
		if puck.is_on_cooldown_at(skater, now) or not puck.feet_ready_at(skater, now):
			continue
		var share: float = _feet_meet(skater, _prev_puck_pos, puck_curr, puck.get_puck_velocity())
		if share >= 0.0:
			puck.apply_feet(skater, _feet_normal(skater, _prev_puck_pos, puck_curr, share),
					_can_kick(skater))
			return


# Where along its travel this tick a loose puck meets `skater`'s feet, or -1. They
# let by a puck his stick is about to play, and a feed he is wound up to one-time.
func _feet_meet(skater: Skater, puck_prev: Vector3, puck_curr: Vector3,
		puck_vel: Vector3) -> float:
	if skater.is_ghost or skater.dive_laid_out \
			or SkaterStateMachine.state_loads_one_timer(skater.current_shot_state):
		return -1.0
	var share: float = FeetRules.contact_share(puck_prev, puck_curr, skater.global_position,
			skater.velocity, 1.0 / Constants.PHYSICS_TICK, skater.get_body_block_y_range().x)
	if share < 0.0 or not _can_kick(skater):
		return share
	var blade: Vector3 = skater.get_blade_contact_global()
	var relative_vel: Vector3 = puck_vel - skater.velocity
	var is_coming: bool = (blade - puck_curr).dot(relative_vel) > 0.0
	if is_coming and path_offset_for(skater, puck_curr, relative_vel, blade) < 1.0:
		return -1.0
	return share


func _feet_normal(skater: Skater, puck_prev: Vector3, puck_curr: Vector3,
		share: float) -> Vector3:
	return FeetRules.contact_normal(puck_prev, puck_curr, skater.global_position,
			skater.velocity, 1.0 / Constants.PHYSICS_TICK, share)


# Whether he has a stick on the ice to kick the puck to.
func _can_kick(skater: Skater) -> bool:
	return _stick_plays_loose(skater) and not skater.stick_tied \
			and not skater.is_forced_lift_active()


# Whether `skater`'s stick can play a loose puck at all, his cooldown aside. A
# man down plays none, but for a diver's stick laid out to knock it away; a
# committed body check has the stick off the ice; a crouched shot-blocker's
# blade is committed to the block and a shooter's is whipping through its
# finish (which also closes the instant self-rebound), as a one-timer's is coming
# down on the shot; mid-lift the stick is hooking. Past those the puck rides by,
# and the body may still block it.
func _stick_plays_loose(skater: Skater) -> bool:
	if skater.is_ghost or (skater.is_knocked_down and not skater.dive_laid_out):
		return false
	if skater.hit_committed:
		return false
	if skater.current_shot_state == SkaterStateMachine.State.SHOT_BLOCKING \
			or skater.current_shot_state == SkaterStateMachine.State.FOLLOW_THROUGH \
			or skater.current_shot_state == SkaterStateMachine.State.ONE_TIMER_RETENTION:
		return false
	return not StickCheckRules.is_stick_busy(skater.stick_check_phase)


# Whether the puck's travel this tick, `puck_prev` to `puck_curr`, meets
# `skater`'s blade over its own. Grounded blade meets grounded puck and lifted
# meets airborne, so a saucer flies over a grounded blade; a deflect rises to
# the puck instead, and a swung blade takes one hopping up to HIT_REACH_UP_M.
func _blade_meets(skater: Skater, puck_prev: Vector3, puck_curr: Vector3,
		puck_airborne: bool) -> bool:
	var stick_free: bool = not skater.stick_tied and not skater.is_forced_lift_active()
	var deflect_reach: bool = skater.deflect_intent and stick_free
	var hit_reach: bool = skater.hit_intent and stick_free
	if not deflect_reach and not hit_reach and not PuckReceptionRules.blade_can_interact(
			skater.blade_up or skater.stick_tied, puck_airborne):
		return false
	var blade_curr: Vector3 = skater.get_blade_contact_global()
	var blade_prev: Vector3 = skater.get_prev_blade_contact_global()
	if deflect_reach or hit_reach:
		return PuckInteractionRules.check_deflect(puck_prev, puck_curr, blade_prev, blade_curr,
				PICKUP_RADIUS,
				DeflectReachRules.VERTICAL_REACH_M if deflect_reach else HIT_REACH_UP_M)
	return PuckInteractionRules.check_pickup(puck_prev, puck_curr, blade_prev, blade_curr,
			PICKUP_RADIUS)


# What a loose puck at `puck_pos`, moving at `puck_vel`, does on meeting
# `skater`'s blade: the host's verdict, and what a client predicts of its own
# blade. A catch leaves its load in `_touch_load`.
func _judge_touch(skater: Skater, puck_pos: Vector3, puck_vel: Vector3) -> Touch:
	# A diver's stick knocks the puck away; he catches nothing from the ice.
	if skater.dive_laid_out:
		return Touch.DEFLECT
	# A tied blade receives nothing: whatever reaches it bobbles off.
	if skater.stick_tied:
		return Touch.TIED_BOBBLE
	# A committed deflect, or a blade forced up meeting an airborne puck, tips
	# even a puck he could have caught.
	if skater.deflect_intent or skater.blade_up:
		return Touch.DEFLECT
	# A blade swung at it strikes it.
	if skater.hit_intent:
		return Touch.HIT
	# Judged in the RECEIVER'S frame, by how near his blade is to the puck's
	# path there.
	var relative_vel: Vector3 = puck_vel - skater.velocity
	var offset: float = path_offset_for(skater, puck_pos, relative_vel,
			skater.get_blade_contact_global())
	var ceiling: float = puck.deflect_min_speed * skater.reception_ceiling_mult
	var align_bonus: float = puck.alignment_receive_bonus * skater.reception_ceiling_mult
	if not PuckReceptionRules.should_receive(puck_vel, skater.velocity, offset,
			puck.pickup_max_speed, ceiling, align_bonus):
		return Touch.DEFLECT
	_touch_load = PuckReceptionRules.reception_load(puck_vel, skater.velocity, offset,
			ceiling, align_bonus) + hop_load_of(puck_pos, puck_vel)
	# Nearly held: it bobbles by his stick, nobody's yet.
	if _touch_load >= PuckReceptionRules.bobble_load_at(
			offset, puck.bobble_load, puck.bobble_edge_share):
		return Touch.BOBBLE
	return Touch.CATCH


# Host: `skater`'s blade would catch the puck this tick. A second blade that
# would ALSO corral it (a faceoff draw, a board scramble) makes it a contest,
# and a pending lag-comp claim may contest or win the grab by its stamp;
# otherwise he takes it.
func _grant_or_contest(skater: Skater, skaters: Array, puck_curr: Vector3,
		puck_airborne: bool, now: float) -> void:
	var contender: Skater = _find_contesting_corraller(
			skater, skaters, puck_curr, puck_airborne, now)
	if contender != null:
		# Both blades are host-live this tick, so the contest reads their live
		# kinematics (the claim path feeds rewound ones).
		apply_contested_pickup(skater, contender,
				skater.blade_world_velocity, contender.blade_world_velocity,
				skater.get_blade_contact_global(), contender.get_blade_contact_global())
		return
	if _present_grab_arbiter.is_valid() and _present_grab_arbiter.call(
			skater,
			_peer_id_resolver.call(skater) if _peer_id_resolver.is_valid() else -1,
			skater.get_blade_contact_global(), skater.blade_world_velocity,
			NetworkManager.local_time()):
		# The resolver applied the outcome; no carrier here.
		return
	_grant_catch(skater, puck.get_puck_velocity() - skater.velocity, _touch_load)


# Analytic body-block: a loose puck driven into a player's body CYLINDER is absorbed/dampened.
# A swept segment-vs-vertical-cylinder test (so a fast puck can't tunnel through the torso),
# reading the skater's body cylinder (torso-band passive, ice-sealing shot-block crouch).
# Ghost skaters never block; knocked-down ones do. body_block_cooldown de-dups the
# level-triggered test. Returns true on the first block so the caller skips the pickup pass
# this tick.
func _check_body_blocks(skaters: Array, puck_curr: Vector3, now: float) -> bool:
	for skater: Skater in skaters:
		if skater.is_ghost or puck.is_on_cooldown_at(skater, now):
			continue
		if _body_blocks(skater, _prev_puck_pos, puck_curr):
			puck.on_body_block(skater, PuckInteractionRules.body_block_contact_normal(
					_prev_puck_pos, puck_curr, _body_block_axis(skater, _prev_puck_pos, puck_curr)))
			return true
	return false


# Whether the puck's travel from `puck_prev` to `puck_curr` meets `skater`'s body.
func _body_blocks(skater: Skater, puck_prev: Vector3, puck_curr: Vector3) -> bool:
	var reach: float = skater.get_body_block_radius() + GameRules.PUCK_COLLISION_RADIUS
	var y_range: Vector2 = skater.get_body_block_y_range()
	if skater.dive_laid_out:
		reach = DiveRules.BODY_RADIUS_M + GameRules.PUCK_COLLISION_RADIUS
		y_range = Vector2(0.0, DiveRules.SEAL_HEIGHT_M)
	return PuckInteractionRules.check_body_block(puck_prev, puck_curr,
			_body_block_axis(skater, puck_prev, puck_curr), reach, y_range.x, y_range.y)


# The upright axis (XZ) of the body the puck's travel is tested against. A diver
# lies along his layout across his line, skates behind it and stick out past
# him: his is the point of that low line nearest the puck's path, not a
# cylinder at his skates.
func _body_block_axis(skater: Skater, puck_prev: Vector3, puck_curr: Vector3) -> Vector2:
	var axis := Vector2(skater.global_position.x, skater.global_position.z)
	if skater.dive_laid_out:
		return DiveRules.block_point(puck_prev, puck_curr, axis - skater.dive_layout
				* DiveRules.feet_back_m(), axis + skater.dive_layout * DiveRules.reach_m())
	return axis


# ── Local Prediction ──────────────────────────────────────────────────────────
# `settle_until_ms`: the deadline of the lock the host granted with the pickup.
func notify_local_pickup(local_skater: Skater, settle_until_ms: int = 0) -> void:
	# Fresh attach re-arms the slapshot-pin snap (see _pin_puck_to_carrier):
	# a one-timer is picked up straight INTO the charge, with no ordinary carry
	# tick in between to clear the latch.
	_was_slapshot_pinned = false
	_local_carrier_skater = local_skater
	_remote_carrier_skater = null
	_client_carrier_peer_id = NetworkManager.local_peer_id()
	# Host confirmed our pickup. If we were already provisionally pinned to this
	# same blade, this promotes it seamlessly (no visible change); otherwise it
	# attaches now — cushion the catch on that fresh attach only (a promoted
	# pin already fired it at pin time).
	if _provisional_carrier_skater != null:
		NetworkTelemetry.record_provisional_confirmed()
	elif is_instance_valid(local_skater):
		_cushion_from_rendered(local_skater, maxf(0.0,
				settle_until_ms / 1000.0 - NetworkManager.estimated_input_stamp_time()))
	_clear_provisional()
	_predicted_strip_deadline = -1.0
	_release_seed_active = false
	_announced.clear()
	_caught_by = null
	_state_buffer.clear()


# A remote (non-local) player took possession. Pin the puck to their
# interpolated blade so it shares the carrier's render timeline instead of
# interpolating from its own buffer. Mirrors notify_local_pickup. GameManager
# only calls this for non-local carriers whose skater is spawned on this client.
func notify_remote_pickup(remote_skater: Skater, carrier_peer_id: int) -> void:
	# Fresh attach re-arms the slapshot-pin snap (see _pin_puck_to_carrier):
	# a one-timer is picked up straight INTO the charge, with no ordinary carry
	# tick in between to clear the latch.
	_was_slapshot_pinned = false
	_remote_carrier_skater = remote_skater
	_local_carrier_skater = null
	_client_carrier_peer_id = carrier_peer_id
	# A predicted catch has had its cushion.
	if is_instance_valid(remote_skater) and remote_skater != _caught_by:
		_cushion_from_rendered(remote_skater, -1.0)
	if _provisional_carrier_skater != null:
		NetworkTelemetry.record_provisional_stolen()  # legit loss of a 50/50, not the felt bug
	_clear_provisional()  # a different player won the puck — roll back our optimistic pin
	_predicted_strip_deadline = -1.0
	_release_seed_active = false
	_announced.clear()
	_caught_by = null
	_state_buffer.clear()

# `shooter`: who fired, when they were not carrying (a loose one-timer); the
# local carrier otherwise. Returns the release origin.
func notify_local_release(direction: Vector3, power: float, shooter: Skater = null) -> Vector3:
	# PuckController (priority 1) runs after LocalController (priority 0), so the puck
	# hasn't been re-pinned to the current blade position yet this frame. Read the
	# origin straight off the shooter so we start from the current-frame position,
	# not last frame's pin — the same point the host's Puck.release fires from.
	var release_pos: Vector3 = puck.get_puck_position()
	var from: Skater = shooter if shooter != null else _local_carrier_skater
	if from != null:
		release_pos = puck.release_origin(from)
		release_pos.y = puck.ice_height
	_local_carrier_skater = null
	_client_carrier_peer_id = -1
	_arm_provisional_lockout()  # post-release reattach cooldown — don't optimistically re-grab
	# Fire from the blade and seed the shared loose-puck prediction — no forward
	# advance. The host is authoritative and fires from this same (client-sent)
	# origin at its own release tick; _predict_loose runs the seed forward on the
	# shared solver until the host's confirming snapshot takes over, so
	# prediction and authority stay aligned without shoving the puck ahead of
	# the stick.
	puck.set_puck_position(release_pos)
	puck.set_puck_velocity(direction * power)
	_seed_release_prediction(release_pos, direction * power)
	_seed_is_one_timer = shooter != null
	if shooter == null:
		_remember_seed_releaser(from, release_pos)
	return release_pos

# The local player's committed one-timer stopped its feed
# (SkaterController.one_timer_trap_requested): the loose puck rides with him at
# `position` until his shot leaves. Seeded as a touch, since the host's own
# snapshots of the puck still flying in are what it must outlast.
func notify_local_trap(position: Vector3, velocity: Vector3) -> void:
	puck.set_puck_position(position)
	puck.set_puck_velocity(velocity)
	_seed_release_prediction(position, velocity, true)


# Client-side prediction seed for a nudge — the self-tap counterpart to
# notify_local_release. Same release-seed handoff, but the puck takes the full
# controller-computed velocity (momentum + stick push) instead of direction ×
# power, and the post-nudge re-grab lockout uses the short nudge_cooldown so
# the carrier can scoop it back up past the defender.
func notify_local_nudge(velocity: Vector3) -> void:
	var release_pos: Vector3 = puck.get_puck_position()
	var from: Skater = _local_carrier_skater
	if from != null:
		release_pos = from.get_blade_contact_global()
		release_pos.y = puck.ice_height
	_local_carrier_skater = null
	_client_carrier_peer_id = -1
	_arm_provisional_lockout(puck.nudge_cooldown)
	var v := velocity
	v.y = 0.0
	puck.set_puck_position(release_pos)
	puck.set_puck_velocity(v)
	_seed_release_prediction(release_pos, v)
	_remember_seed_releaser(from, release_pos)

# Shared tail of the two local-release paths: arm the release seed so
# _predict_loose predicts this flight from OUR release instant while the
# still-carried (pre-release) snapshots stream in, and clear the buffer — every
# buffered sample predates the release by construction (the newest still shows
# us carrying), and the seed → snapshot handover keys on the first fresh loose
# snapshot arriving after this stamp.
func _seed_release_prediction(pos: Vector3, vel: Vector3, is_touch: bool = false) -> void:
	_release_seed_active = true
	_seed_is_touch = is_touch
	_seed_is_one_timer = false
	_seed_releaser = null
	_announced.clear()
	_caught_by = null
	# Our blade — and the tick the host fires on — sit a lead past host-present.
	_release_seed_stamp = _render_instant()
	_release_seed_pos = pos
	_release_seed_vel = vel
	_state_buffer.clear()

func notify_remote_carrier_changed(new_carrier_peer_id: int) -> void:
	# A confirmed carrier obsoletes any live release seed (someone holds the
	# puck we thought was in flight). A change TO loose (-1) leaves the seed
	# alone — that's the host confirming our own release, and the seed hands
	# over on the snapshot timeline (see _predict_loose), not on this RPC.
	if new_carrier_peer_id != -1:
		_release_seed_active = false
		_announced.clear()
		_caught_by = null
	elif _remote_carrier_skater != null and not _announced.played:
		_let_go_by = _remote_carrier_skater
		_let_go_at = NetworkManager.local_time()
	_remote_carrier_skater = null
	_client_carrier_peer_id = new_carrier_peer_id
	_predicted_strip_deadline = -1.0
	_clear_provisional()

# Called when the server forcibly ends a carry (e.g. goal scored).
# Does not seed release prediction — just drops back to the loose-puck path.
func notify_local_puck_dropped() -> void:
	_local_carrier_skater = null
	_remote_carrier_skater = null
	_client_carrier_peer_id = -1
	_arm_provisional_lockout()  # we just lost the puck — host won't hand it back during reattach cooldown
	_predicted_strip_deadline = -1.0
	_release_seed_active = false
	_announced.clear()
	_caught_by = null
	_state_buffer.clear()


# Host NACK'd our pickup claim (stamp reject, geometry miss, deflect verdict,
# contest loss) — roll the optimistic pin back immediately instead of waiting
# out the RTT-scaled timeout. Same felt outcome as the timeout (host declined),
# so it shares the provisional_timeouts counter; arriving sooner is the point.
func notify_claim_rejected() -> void:
	if is_server or _provisional_carrier_skater == null:
		return
	NetworkTelemetry.record_provisional_timeout()
	_clear_provisional()


# ── Optimistic (visual-only) pickup ──────────────────────────────────────────
# Called by LocalController when its blade enters pickup range of a loose puck.
# Pins the puck to the local blade immediately so the grab looks instant — but
# only when the host is overwhelmingly likely to GRANT A CATCH: the puck is
# grounded and slow enough to always be caught (never deflected), we're not in
# the post-loss reattach lockout, and no other skater is contesting on our
# rendered view. The speed gate reads ABSOLUTE puck speed even though the host's
# receive decision is receiver-relative: worst case the relative speed is
# absolute + top skating speed (~8 + ~10.7), still under deflect_min_speed (22), so
# "below pickup_max_speed ⇒ host grants" holds at every attribute level. Visual only — the carry state machine engages on the host's
# confirming notify_local_pickup, not here.
func try_provisional_pickup(local_skater: Skater, judged_catch: bool = false) -> void:
	if is_server or not is_instance_valid(local_skater):
		return
	# Already committed, or the puck isn't loose on our view.
	if _local_carrier_skater != null or _provisional_carrier_skater != null:
		return
	if _remote_carrier_skater != null or _release_seed_active:
		return
	if _provisional_lockout_until > 0.0 and NetworkManager.local_time() < _provisional_lockout_until:
		return
	# A catch _predict_own_touch judged needs no speed bound: the verdict is the
	# host's own. A claim's pin has only the bound to go by.
	if not judged_catch and (puck.is_airborne() or _newest_puck_may_bobble()
			or _estimated_puck_speed() >= puck.pickup_max_speed):
		return
	# Mid follow-through the stick can't corral (mirrors the host's pickup
	# gate) — don't pin a puck the host is guaranteed not to grant.
	if local_skater.current_shot_state == SkaterStateMachine.State.FOLLOW_THROUGH:
		return
	# Knocked down — can't corral the puck (mirrors the host's is_knocked_down gate).
	if local_skater.is_knocked_down:
		return
	# Committed to a body check — stick's off the ice (mirrors the host's
	# hit_committed pickup gate), so don't pin a puck the host won't grant.
	if local_skater.hit_committed or local_skater.stick_tied \
			or StickCheckRules.is_stick_busy(local_skater.stick_check_phase):
		return
	if _is_pickup_contested(local_skater):
		return
	_provisional_carrier_skater = local_skater
	NetworkTelemetry.record_provisional_pin()
	# The pin IS this machine's attach instant, so the catch cushion fires here
	# (the confirming notify_local_pickup skips it on promotion). A claim's pin
	# is bounded to slow pucks, whose give is near-nothing; a judged catch may
	# be a hard one, and holds the settle this client reads off its own view.
	_cushion_from_rendered(local_skater, -1.0 if judged_catch else 0.0)
	# Grant travels ~1 RTT (claim out, confirm back) plus host processing; scale
	# the rollback deadline off RTT so a slow link doesn't pop the pin before the
	# confirm arrives.
	_provisional_deadline = NetworkManager.local_time() + provisional_window_s()
	predicted_pickup.emit(local_skater)


# How long a provisional pin waits for the host's grant.
func provisional_window_s() -> float:
	return maxf(_PROVISIONAL_TIMEOUT_S, NetworkManager.get_latest_rtt_ms() / 1000.0 * 2.0)


func _is_pickup_contested(local_skater: Skater) -> bool:
	if not _skater_getter.is_valid():
		return true  # can't tell who's around → assume contested (conservative)
	# Their blades are predicted, hence the inflated radius.
	return _blade_near(puck.get_puck_position(), local_skater, contest_danger_radius)


# Whether a skater of either team besides `but` has his blade within `reach_m` of `at`.
func _blade_near(at: Vector3, but: Skater, reach_m: float) -> bool:
	for s: Skater in _skater_getter.call():
		if s == but or not is_instance_valid(s) or s.is_ghost or s.is_knocked_down:
			continue
		if s.get_blade_contact_global().distance_to(at) <= reach_m:
			return true
	return false


# Whether the newest snapshot's puck hops high enough to bobble at the rim of a
# blade's reach, where the least holds it.
func _newest_puck_may_bobble() -> bool:
	if _state_buffer.is_empty():
		return true
	var state: PuckNetworkState = _state_buffer.back().state
	return hop_load_of(state.position, state.velocity) >= puck.settle_clean_load


# During interpolation the RigidBody is frozen (velocity ~0), so read the host's
# broadcast speed from the newest buffered snapshot. Empty buffer → no data yet,
# treat as fast so we stay conservative and skip the optimistic attach.
func _estimated_puck_speed() -> float:
	if _state_buffer.is_empty():
		return INF
	return _state_buffer.back().state.velocity.length()


# Rising-edge latch for the slapshot pin, so the carry smoother is reseeded once
# on entry instead of filtering across a discrete relocation. See
# _pin_puck_to_carrier.
var _was_slapshot_pinned: bool = false


func _clear_provisional() -> void:
	_provisional_carrier_skater = null
	_provisional_deadline = -1.0


func _arm_provisional_lockout(duration: float = -1.0) -> void:
	var d: float = duration if duration >= 0.0 else puck.reattach_cooldown
	_provisional_lockout_until = NetworkManager.local_time() + d
	_clear_provisional()

func _pin_puck_to_carrier(carrier: Skater, delta: float) -> void:
	# Retire the loose-velocity memory: differencing across a carry would fake
	# a huge velocity on release, and a stale flight velocity must not cushion
	# a later direct carrier→carrier handoff (attach notifies land BEFORE the
	# first pinned tick, so the genuine catch has already read it by now).
	_loose_vel_prev_pos = Vector3.INF
	rendered_loose_velocity = Vector3.ZERO
	# Smooth puck toward the carrier's carry target each tick. Shared by the local
	# carry and the remote-carrier pin. The lerp damps rapid blade movements so the
	# puck feels weighty during stickhandling rather than teleporting instantly to
	# the blade tip. Carry target is the un-offset contact (= cursor position on the
	# owning client) so the puck stays under the cursor while the blade renders to
	# the pushing side. A remote view reproduces the carrier's blade-beside-puck
	# arrangement: the replicated blade carries the host's side offset, and the
	# carrier takes the host's side off the wire (Skater.apply_wire_blade_side),
	# so the two cancel and this pin lands where the host's does.
	var contact: Vector3 = carrier.get_carry_target_global()
	contact.y = puck.ice_height
	# SNAP ON THE SLAPSHOT PIN, don't smooth into it. Entering a slapper charge
	# relocates the carry target ~1.2 m in one tick — from the blade contact to the
	# fixed slapper-zone offset — and that is a discrete MODE CHANGE, not the rapid
	# blade movement this smoother exists to damp. Filtered, the puck instead
	# SLIDES across the ice on its own for a few tenths while the shooter stands
	# still, and every consumer reading puck position during the wind-up sees a
	# threat that is moving when nothing is.
	#
	# The goalie is the one that showed it: he reads `puck.global_position` to
	# price whether a shot is answerable, and his block threshold sits at
	# gap > 4.9 m. Measured live, the transit walked the gap 4.33 -> 5.64 m, so he
	# dropped on the pre-pin position, watched the puck drift past his threshold,
	# and stood back out of a committed butterfly — "he drops, backs up a bit, then
	# gets back up", from a standstill. The puck also never fires from any of those
	# intermediate spots: Puck.release reads the pin itself.
	#
	# Same convention the loose-mode smoother already follows (reseed on every
	# fresh mode entry rather than filtering across it).
	if carrier.is_slapshot_pinning() and not _was_slapshot_pinned:
		puck.set_puck_position(contact)
	else:
		puck.set_puck_position(puck.get_puck_position().lerp(contact, carry_smoothing_speed * delta))
	_was_slapshot_pinned = carrier.is_slapshot_pinning()

# ── Server Signals ────────────────────────────────────────────────────────────
# Run on host only (connected in setup() when is_server). Each resolves the
# affected peer_id via the injected resolver and emits a signal upward — the
# three variants below differ only in how peer_id is sourced (resolve from
# the skater argument vs. read the cached carrier) and which signal fires.
# GameManager listens and does the player-registry / RPC work.
func _on_puck_picked_up(carrier: Skater, settle_s: float, feed: Vector2) -> void:
	var peer_id: int = _resolve_peer_id(carrier)
	if peer_id == -1:
		return
	_carrier_peer_id = peer_id
	puck_picked_up_by.emit(peer_id, settle_s, feed)

func _on_puck_released() -> void:
	var peer_id: int = _carrier_peer_id
	_carrier_peer_id = -1
	if peer_id != -1:
		puck_released_by_carrier.emit(peer_id)

func _on_puck_stripped(ex_carrier: Skater, checker: Skater) -> void:
	var peer_id: int = _resolve_peer_id(ex_carrier)
	if peer_id == -1:
		return
	# checker is null for a goalie strip — resolve to -1 (no player takeaway).
	var stripper_peer_id: int = _resolve_peer_id(checker) if checker != null else -1
	puck_stripped_from.emit(peer_id, stripper_peer_id)

func _resolve_peer_id(skater: Skater) -> int:
	if skater == null or not _peer_id_resolver.is_valid():
		return -1
	return _peer_id_resolver.call(skater)

# ── State Serialization ───────────────────────────────────────────────────────
# Returns the typed network state object. Flattening to Array happens at the
# RPC boundary (GameManager.get_world_state), not here.
func get_state() -> PuckNetworkState:
	var state := PuckNetworkState.new()
	fill_state(state)
	return state

# Caller-owned-instance variant for the per-tick StateBufferManager capture.
func fill_state(state: PuckNetworkState) -> void:
	state.position = puck.get_puck_position()
	state.velocity = puck.get_puck_velocity()
	state.carrier_peer_id = _carrier_peer_id

func apply_state(state: PuckNetworkState, host_ts: float) -> void:
	if is_server:
		return
	if _local_carrier_skater != null:
		_announced.clear()
		return  # Puck is pinned to local blade; the loose-puck paths aren't running
	# Everything else buffers unconditionally — this is JUST the snapshot intake.
	# Remote/provisional pins keep the buffer warm across the pin (the instant
	# the carrier releases, prediction has fresh data and hands off with no
	# refill freeze), and a live release seed watches the buffer for the host's
	# confirming loose snapshot (the seed → snapshot handover in _predict_loose),
	# so buffering during the seed is what makes the handover possible.
	if BufferedStateInterpolator.intake(_state_buffer, host_ts, state) \
			!= BufferedStateInterpolator.Intake.APPEND:
		return
	# Once the buffer is full, the evicted front entry becomes the new back one
	# rather than being dropped for a fresh allocation — so the wrapper churn
	# stops after the first 30 packets instead of running for the whole match.
	# Safe because no consumer holds a wrapper across frames: the interpolation
	# bracket is re-derived from the buffer every tick before it is read.
	var buffered: BufferedPuckState
	if _state_buffer.size() >= 30:
		buffered = _state_buffer.pop_front()
	else:
		buffered = BufferedPuckState.new()
	buffered.timestamp = host_ts
	buffered.state = state
	_state_buffer.append(buffered)
	_note_announced_release(state, host_ts)

# Coulomb ice friction: a puck on ice loses a fixed amount of speed per second
# (mu*g = GameRules.PUCK_ICE_DECEL_M_S2), independent of speed — matching the host's
# analytic ice friction. Never model this as viscous drag (speed × factor) — that
# decelerates ~100x too hard at game speeds and leaves extrapolated pucks behind
# the host. Horizontal in practice (a grounded puck's velocity is planar).
func _ice_friction_velocity(vel: Vector3, dt: float) -> Vector3:
	var speed: float = vel.length()
	if speed < 0.0001:
		return vel
	var new_speed: float = maxf(0.0, speed - GameRules.PUCK_ICE_DECEL_M_S2 * dt)
	return vel * (new_speed / speed)


# ── Phase-3/4b: client-side loose-puck prediction ────────────────────────────
# Run the SAME analytic sim the host drives the puck with
# (PuckAuthorityRules.step_frame_substep — integration, friction, gravity,
# boards, goal frame) forward to this client's estimate of host present, every
# frame. Stateless re-predict: each frame starts over from the source state, so
# host-side events the client couldn't know (deflects, blade touches, new
# shots) are incorporated the moment their snapshot lands — the "reconcile" is
# implicit and the residual is absorbed by the shared SmoothDamp tail.
#
# The source is normally the newest authoritative snapshot; the exceptions are a
# release of this player's own and one the host announced (AnnouncedRelease), which
# run from the release seed instead (see the _release_seed_* fields).
#
# Static geometry agrees with the host by construction (shared step); the
# GOALIE is a prediction STOP — hold at the detected contact, velocity zeroed,
# until authoritative snapshots reveal the save outcome (the save is a host
# decision; predicting a rebound would re-derive it — the ghost-save lesson).
# Returns false when prediction isn't possible (no data / stale snapshot) —
# caller falls back to the legacy interpolation path.
func _predict_loose(delta: float) -> bool:
	var render_t: float = _render_instant()
	if _release_seed_active:
		var confirmed: BufferedPuckState = null
		if not _state_buffer.is_empty():
			var newest: BufferedPuckState = _state_buffer.back()
			var margin: float = 0.0
			if _seed_is_touch:
				margin = _TOUCH_CONFIRM_MARGIN_S
			elif _seed_is_one_timer and not PuckHandoffRules.shows_the_shot(
					newest.state.velocity, _release_seed_vel):
				margin = _ONE_TIMER_CONFIRM_S
			var confirm_from: float = _release_seed_stamp + margin
			if newest.state.carrier_peer_id == -1 and newest.timestamp >= confirm_from:
				confirmed = newest
		if confirmed != null and _seed_is_touch:
			# The snapshot branch below takes over from the host's own touch.
			_release_seed_active = false
		elif confirmed != null:
			# Handover: the host's snapshots now carry this same flight. Both
			# sides fire from the same blade pose on the same solver, so the
			# seed-vs-snapshot gap at the snapshot's instant should be clock
			# error × puck speed; a spike is genuine launch divergence.
			_run_prediction(_release_seed_pos, _release_seed_vel,
					maxf(confirmed.timestamp - _release_seed_stamp, 0.0))
			if not _announced.played:
				NetworkTelemetry.record_shot_launch_divergence(
						(_sim_pos - confirmed.state.position).length(),
						(_sim_vel - confirmed.state.velocity).length())
			_release_seed_active = false
		elif render_t - _release_seed_stamp > _RELEASE_SEED_TIMEOUT_S:
			# No confirming snapshot inside the window (deep loss, or the host
			# never processed the release) — stop trusting the seed and let the
			# buffer (or the interpolation fallback) drive.
			_release_seed_active = false
		else:
			_run_prediction(_release_seed_pos, _release_seed_vel,
					maxf(render_t - _release_seed_stamp, 0.0))
			is_extrapolating = false
			if NetworkTelemetry.instance:
				NetworkTelemetry.instance.puck_mode = "predicted_hold" if _sim_stopped else "predicted_seed"
			_claim_puck = ClaimPuck.PREDICTED
			_record_predict_residual(_sim_pos)
			_smooth_apply_and_prune(_sim_pos, _sim_vel, delta, NetworkManager.get_interpolation_delay())
			if not _seed_is_touch:
				_predict_remote_catch()
			return true
	if _state_buffer.is_empty():
		return false
	var source: BufferedPuckState = _state_buffer.back()
	# Staleness is measured against host-present, not the render instant. A
	# snapshot newer than host-present is fresh, not bad data: whenever the
	# clock's error exceeds the one-way trip (a LAN or same-machine session) it
	# lands "from the future", and the fallback would draw the puck a whole
	# interpolation delay back for that packet. Only a clock still warming up
	# makes a negative age meaningless.
	var age: float = NetworkManager.estimated_host_time() - source.timestamp
	if age < 0.0 and not NetworkManager.is_clock_ready():
		return false
	if age > Constants.PUCK_PREDICT_MAX_S:
		NetworkTelemetry.record_puck_predict_fallback()
		return false
	# A dead puck at rest in the air is the faceoff puck in the linesman's hand,
	# not a ballistic one — predicting it would drop it between every snapshot.
	var held: bool = is_held_for_faceoff(source.state)
	_run_prediction(source.state.position, source.state.velocity,
			0.0 if held else maxf(render_t - source.timestamp, 0.0))
	if not held:
		if _predict_own_touch():
			_run_prediction(_release_seed_pos, _release_seed_vel, 0.0)
		elif _provisional_carrier_skater == null:
			_predict_remote_catch()
	is_extrapolating = false  # prediction is the mode, not a buffer underrun
	if NetworkTelemetry.instance:
		NetworkTelemetry.instance.puck_mode = "predicted_hold" if _sim_stopped else "predicted"
	_claim_puck = ClaimPuck.PREDICTED if source.state.carrier_peer_id == -1 else ClaimPuck.NONE
	_record_predict_residual(_sim_pos)
	_smooth_apply_and_prune(_sim_pos, _sim_vel, delta, NetworkManager.get_interpolation_delay())
	return true


# Client: tests this tick's predicted puck against the local skater's own body
# (_body_blocks) and blade with the host's tests (_stick_plays_loose,
# _blade_meets) and its verdict (_judge_touch), both sampled at the render
# instant, which is the instant the host meets them at. A block seeds the
# prediction off the body. A catch pins provisionally; anything else seeds the
# prediction with the exit the host will compute (true then). The host's
# snapshots confirm or correct it either way.
func _predict_own_touch() -> bool:
	var skater: Skater = own_blade_skater
	var body: Skater = own_body_skater
	own_blade_skater = null
	own_body_skater = null
	var frame: int = Engine.get_physics_frames()
	var prev_pos: Vector3 = _own_prev_pos
	var has_prev: bool = _own_prev_frame == frame - 1
	_own_prev_pos = _sim_pos
	_own_prev_frame = frame
	if not has_prev or _sim_stopped or puck.pickup_locked:
		return false
	var now: float = NetworkManager.local_time()
	if now < _own_touch_quiet_until or now < _provisional_lockout_until:
		return false
	# The body before the stick, as the host takes them.
	if is_instance_valid(body) and _body_blocks(body, prev_pos, _sim_pos):
		var off_body: Vector3 = puck.body_block_exit(body, _sim_vel,
				PuckInteractionRules.body_block_contact_normal(prev_pos, _sim_pos,
						_body_block_axis(body, prev_pos, _sim_pos)))
		_own_touch_quiet_until = now + puck.body_block_cooldown
		_seed_release_prediction(_sim_pos, off_body, true)
		predicted_body_block.emit(_sim_pos, _sim_vel.length())
		return true
	if not is_instance_valid(skater):
		return _predict_own_feet(body, prev_pos, now)
	var airborne: bool = _sim_pos.y > puck.ice_height + GameRules.PUCK_AIRBORNE_HEIGHT_M
	if not _stick_plays_loose(skater) or not _blade_meets(skater, prev_pos, _sim_pos, airborne):
		return _predict_own_feet(body, prev_pos, now)
	var exit_vel: Vector3
	match _judge_touch(skater, _sim_pos, _sim_vel):
		Touch.CATCH:
			_own_touch_quiet_until = now + puck.reattach_cooldown
			try_provisional_pickup(skater, true)
			return false
		Touch.DEFLECT:
			exit_vel = puck.deflect_exit(skater, _sim_vel, airborne)
			_own_touch_quiet_until = now + (puck.bobble_cooldown \
					if exit_vel.length() < puck.bobble_speed_threshold else puck.deflect_cooldown)
		Touch.HIT:
			exit_vel = puck.hit_exit(skater, _sim_vel,
					PuckReceptionRules.hop_height(_sim_pos, _sim_vel))
			_own_touch_quiet_until = now + puck.deflect_cooldown
		Touch.TIED_BOBBLE:
			exit_vel = puck.tied_bobble_exit(skater, _sim_vel)
			_own_touch_quiet_until = now + puck.bobble_cooldown
		Touch.BOBBLE:
			exit_vel = puck.bobble_exit(skater, _sim_vel, _sim_pos)
			_own_touch_quiet_until = now + puck.bobble_lockout_s(skater, _sim_vel)
	var change: float = (exit_vel - _sim_vel).length()
	_seed_release_prediction(_sim_pos, exit_vel, true)
	predicted_blade_touch.emit(_sim_pos, change, exit_vel.length())
	return true


# Client: tests this tick's predicted puck against the sticks of the others, as drawn,
# with the host's tests and verdict, and puts it on the stick of one who catches it.
# Only a catch: a tip off a stick drawn a little out of place would leave at the
# wrong angle, which is further from the truth than the puck's own line.
func _predict_remote_catch() -> void:
	var frame: int = Engine.get_physics_frames()
	var prev_pos: Vector3 = _catch_prev_pos
	var has_prev: bool = _catch_prev_frame == frame - 1
	_catch_prev_pos = _sim_pos
	_catch_prev_frame = frame
	if not predicts_remote_catches or not has_prev or _sim_stopped or puck.pickup_locked \
			or not _skater_getter.is_valid() \
			or NetworkManager.local_time() < _catch_quiet_until:
		return
	var airborne: bool = _sim_pos.y > puck.ice_height + GameRules.PUCK_AIRBORNE_HEIGHT_M
	var since_let_go: float = NetworkManager.local_time() - _let_go_at
	# Only just off a stick it is in a scramble, and who holds it next is a guess.
	if since_let_go < _CATCH_LOOSE_S:
		return
	for skater: Skater in _skater_getter.call():
		if not is_instance_valid(skater) or not _stick_plays_loose(skater) \
				or not _blade_meets(skater, prev_pos, _sim_pos, airborne):
			continue
		var is_own: bool = _peer_id_resolver.call(skater) == NetworkManager.local_peer_id()
		var on_cooldown: bool = skater == _let_go_by and since_let_go < puck.reattach_cooldown
		if not is_own and not on_cooldown \
				and not _blade_near(_sim_pos, skater, _CATCH_CONTEST_M) \
				and _judge_touch(skater, _sim_pos, _sim_vel) == Touch.CATCH:
			_hold_predicted_catch(skater)
		return


func _hold_predicted_catch(catcher: Skater) -> void:
	_caught_by = catcher
	_caught_at = _render_instant()
	_cushion_from_rendered(catcher, -1.0)


# Whether the predicted catch still stands. It falls once a snapshot from past its
# instant still has the puck loose.
func _holds_predicted_catch() -> bool:
	if _caught_by == null:
		return false
	if is_instance_valid(_caught_by) and not puck.pickup_locked \
			and NetworkManager.estimated_host_time() - _caught_at < _CATCH_TIMEOUT_S:
		if _state_buffer.is_empty():
			return true
		var newest: BufferedPuckState = _state_buffer.back()
		if newest.state.carrier_peer_id != -1 \
				or newest.timestamp < _caught_at + _TOUCH_CONFIRM_MARGIN_S:
			return true
	_caught_by = null
	_catch_quiet_until = NetworkManager.local_time() + _CATCH_QUIET_S
	return false


# The feet's half of _predict_own_touch: the host's _check_feet on `body`.
func _predict_own_feet(body: Skater, prev_pos: Vector3, now: float) -> bool:
	if not is_instance_valid(body) or now < _own_feet_quiet_until:
		return false
	var share: float = _feet_meet(body, prev_pos, _sim_pos, _sim_vel)
	if share < 0.0:
		return false
	var exit_vel: Vector3 = puck.feet_exit(body, _sim_pos, _sim_vel,
			_feet_normal(body, prev_pos, _sim_pos, share), _can_kick(body))
	_own_feet_quiet_until = now + puck.feet_cooldown
	var change: float = (exit_vel - _sim_vel).length()
	_seed_release_prediction(_sim_pos, exit_vel, true)
	predicted_blade_touch.emit(_sim_pos, change, exit_vel.length())
	return true


# Client: tests the puck a remote carrier holds against the local skater's own
# blade with the host's swept test, on the pin this client draws. A hit draws
# the puck loose at once on a touch seed, leaving with the velocity the host's
# strip gives it; the host's carrier event confirms it, or the deadline takes
# it back.
func _predict_own_poke() -> void:
	var skater: Skater = own_poke_skater
	own_poke_skater = null
	var frame: int = Engine.get_physics_frames()
	var prev_pos: Vector3 = _poke_prev_pos
	var has_prev: bool = _poke_prev_frame == frame - 1
	var at: Vector3 = puck.get_puck_position()
	_poke_prev_pos = at
	_poke_prev_frame = frame
	if not has_prev or not is_instance_valid(skater) or puck.pickup_locked:
		return
	var now: float = NetworkManager.local_time()
	if now < _own_poke_quiet_until or _takeback_left > 0.0:
		return
	if not PuckInteractionRules.check_poke(prev_pos, at,
			skater.get_prev_blade_contact_global(), skater.get_blade_contact_global(), POKE_RADIUS):
		return
	var exit_vel: Vector3 = puck.poke_exit(skater, _remote_carrier_skater)
	_draw_predicted_strip(at, exit_vel)
	predicted_strip.emit(at, exit_vel.length())
	_own_touch_quiet_until = now + puck.poke_checker_cooldown


# Client: the local skater's hook is under the carrier's shaft and its claim is
# on the way (LocalController). The puck is drawn loose at once, carrying on at
# the carrier's pace as the host's lift leaves it (Puck.apply_stick_lift_strip);
# confirmed or taken back as a predicted poke is.
func predict_own_lift() -> void:
	if is_server or not is_instance_valid(_remote_carrier_skater) or puck.pickup_locked:
		return
	if NetworkManager.local_time() < _own_poke_quiet_until or _takeback_left > 0.0 \
			or _predicted_strip_deadline >= 0.0:
		return
	var at: Vector3 = puck.get_puck_position()
	var exit_vel := Vector3(_remote_carrier_skater.velocity.x, 0.0,
			_remote_carrier_skater.velocity.z)
	_draw_predicted_strip(at, exit_vel)
	predicted_lift.emit(at, exit_vel.length())


# Draws the puck off the remote carrier's stick from `at` at `exit_vel`, until
# the host's carrier event confirms it or the deadline takes it back.
func _draw_predicted_strip(at: Vector3, exit_vel: Vector3) -> void:
	_seed_release_prediction(at, exit_vel, true)
	_predicted_strip_deadline = NetworkManager.local_time() + clampf(
			NetworkManager.get_latest_rtt_ms() / 1000.0 + _STRIP_CONFIRM_SLACK_S,
			_STRIP_CONFIRM_MIN_S, _STRIP_CONFIRM_MAX_S)


func _take_back_predicted_strip() -> void:
	_predicted_strip_deadline = -1.0
	_release_seed_active = false
	_own_poke_quiet_until = NetworkManager.local_time() + _STRIP_TAKEBACK_QUIET_S
	_return_to_stick()


# A puck drawn loose goes back onto the remote carrier's stick, eased
# (_ease_taken_back_puck).
func _return_to_stick() -> void:
	if not is_instance_valid(_remote_carrier_skater):
		return
	var pin: Vector3 = _remote_carrier_skater.get_carry_target_global()
	pin.y = puck.ice_height
	_takeback_offset = puck.get_puck_position() - pin
	_takeback_left = _STRIP_TAKEBACK_S
	puck.set_puck_position(pin)


# Takes an announced release up or calls it off, from each newest snapshot.
func _note_announced_release(state: PuckNetworkState, host_ts: float) -> void:
	var was_off_loose_puck: bool = _announced.off_loose_puck
	match _announced.note(state, host_ts, NetworkManager.local_peer_id()):
		AnnouncedRelease.News.NOTHING:
			# The host's newest word on a shot already drawn: he skated on since.
			if _announced_in_flight():
				_seed_announced_release()
		_:
			if not _release_seed_active:
				return
			_release_seed_active = false
			if not was_off_loose_puck:
				_return_to_stick()


# Lets an announced release go once the render instant reaches the tick it leaves
# on. Not one this client's view of the puck has no place for: his own catch or
# poke under way, or a carrier he has not heard of yet.
func _play_announced_release() -> void:
	if not _announced.is_due(_render_instant()) or puck.pickup_locked:
		return
	if _local_carrier_skater != null or _provisional_carrier_skater != null \
			or _predicted_strip_deadline >= 0.0 or _release_seed_active:
		return
	if (_client_carrier_peer_id == -1) != _announced.off_loose_puck \
			or (_client_carrier_peer_id != -1 \
			and _client_carrier_peer_id != _announced.releaser_id):
		return
	_announced.played = true
	_let_go_by = _skater_resolver.call(_announced.releaser_id) as Skater
	_let_go_at = NetworkManager.local_time()
	_seed_announced_release()
	_takeback_left = 0.0
	announced_release_played.emit(_announced.releaser_id, _release_seed_pos,
			_release_seed_vel.length(), _announced.is_slapper)


# Keeps the buffer: a snapshot that confirms the shot may be in it already.
func _seed_announced_release() -> void:
	_release_seed_active = true
	_seed_is_touch = false
	_seed_is_one_timer = _announced.off_loose_puck
	_release_seed_stamp = _announced.leaves_at
	_release_seed_pos = Vector3(_announced.position.x, puck.release_height(_announced.velocity.y),
			_announced.position.y)
	_release_seed_vel = _announced.velocity
	_remember_seed_releaser(null if _announced.off_loose_puck \
			else _skater_resolver.call(_announced.releaser_id) as Skater, _release_seed_pos)


func _remember_seed_releaser(releaser: Skater, at: Vector3) -> void:
	_seed_releaser = releaser
	if releaser != null:
		_seed_offset = at - releaser.global_position


func _announced_in_flight() -> bool:
	return _announced.played and _release_seed_active


# Draws a just-pinned puck part of the way back out to where a strip that was
# taken back had it.
func _ease_taken_back_puck(delta: float) -> void:
	if _takeback_left <= 0.0:
		return
	_takeback_left = maxf(_takeback_left - delta, 0.0)
	var pin: Vector3 = _remote_carrier_skater.get_carry_target_global()
	pin.y = puck.ice_height
	puck.set_puck_position(pin + _takeback_offset * smoothstep(0.0, 1.0,
			_takeback_left / _STRIP_TAKEBACK_S))


# Host-present + the local input LEAD: the instant this client's own body and
# blade occupy, so a loose puck is reached for across one clock. The host
# reproduces it via LagCompRewind.puck_view_time (same bounded lead), and
# DeferredClaimQueue holds the claim until the buffer covers it.
func _render_instant() -> float:
	return NetworkManager.estimated_host_time() \
			+ LagCompRewind.clamped_lead_s(NetworkManager.get_input_lead_ms())


# Goalies whose end the predicted span can actually reach — the client-side twin
# of the host drive's same-end filter (Puck._drive_analytic). The per-tick range
# gate below is near-EITHER-goal-line, so without this the goalie ~55 m away gets
# all ~8 of its boxes swept on every predicted tick, and its parts are gathered
# even on a re-predict that never leaves centre ice.
#
# A goalie at end sign `s` can only be contacted while `pos.z * s > thresh`, and
# over the span `pos.z * s` never exceeds `start_pos.z * s + travel`. `travel` is
# an over-estimate — the puck starts at its fastest (ice friction and the speed
# clamp only slow it, board caroms only reverse it) and the vertical component of
# the speed buys no z — so no reachable goalie can be culled.
func _reachable_goalies_for(goalies: Array, start_pos: Vector3, start_vel: Vector3,
		age: float) -> Array:
	var thresh: float = GameRules.GOAL_LINE_Z - PuckAuthorityRules.GOALIE_DETECT_RANGE_Z
	var travel: float = start_vel.length() * age
	_reachable_goalies.clear()
	for g: Node3D in goalies:
		if g == null:
			continue
		if start_pos.z * signf(g.global_position.z) + travel > thresh:
			_reachable_goalies.append(g)
	return _reachable_goalies


# Resolve the predicted segment against the drill obstacles registered on the
# puck (see Puck.add_obstacle). Always fills _predict_obstacle_result, so the
# caller can read position/velocity back unconditionally — a miss echoes the
# inputs. The obstacle list is empty in a match, which is the only cost a normal
# tick pays for this.
func _resolve_predicted_obstacles(seg_prev: Vector3, seg_pos: Vector3, seg_vel: Vector3) -> void:
	PuckObstacleCollision.resolve(seg_prev, seg_pos, seg_vel, GameRules.PUCK_COLLISION_RADIUS,
			puck.get_obstacles(), _predict_obstacle_scratch, _predict_obstacle_result)


# The shared prediction loop: advance (start_pos, start_vel) forward `age`
# seconds on the host's analytic solver, writing the outcome to _sim_pos /
# _sim_vel / _sim_stopped (members, not a return — this runs per frame and
# must allocate nothing). Whole host ticks first, then a sub-tick velocity
# remainder so the render doesn't quantize to the tick grid.
func _run_prediction(start_pos: Vector3, start_vel: Vector3, age: float) -> void:
	var dt: float = 1.0 / float(Constants.PHYSICS_TICK)
	var ticks: int = floori(age * float(Constants.PHYSICS_TICK))
	var frac: float = age - float(ticks) * dt
	var pos: Vector3 = start_pos
	var vel: Vector3 = start_vel
	var radius: float = GameRules.PUCK_COLLISION_RADIUS
	var goalies: Array = _NO_GOALIES
	if not _goalie_provider.is_null():
		goalies = _reachable_goalies_for(_goalie_provider.call(), start_pos, start_vel, age)
	# Gather the goalie boxes ONCE per re-predict for the native fast path —
	# the rendered goalie pose is fixed for this frame, so a per-predicted-tick
	# gather would re-read the same engine properties.
	var goalie_box_count: int = 0
	if not goalies.is_empty() and GoalieContactDetector.native_available():
		goalie_box_count = GoalieContactDetector.gather_boxes(
				goalies, _gather_packed, _gather_parts, _gather_goalies,
				_gather_velocities)
	var stopped: bool = false
	# Predicted-cue latch upkeep: a gap since the last re-predict means a new
	# loose span (carry pin / whistle / fallback interpolation in between) —
	# clear the cross-frame latches so the next flight's first contact fires.
	var now_ms: int = Time.get_ticks_msec()
	if now_ms - _pred_cue_frame_ms > _PRED_CUE_STALE_MS:
		_pred_cue_post_prev = false
		_pred_cue_net_prev = false
		_pred_cue_boards_prev = false
		_pred_cue_goalie_prev = false
	_pred_cue_frame_ms = now_ms
	# Span-wide contact occurrence (any tick of THIS re-predict), compared
	# against last frame's span by the latches above to fire each cue once.
	# Every cue carries the pace the puck met the thing at (tick_vel_in), as the
	# host's does (Puck.contact_speed): its pace after is the rebound's.
	var span_post: bool = false
	var span_net: bool = false
	var span_boards: bool = false
	var span_goalie: bool = false
	for _t in ticks:
		var tick_prev: Vector3 = pos
		var tick_vel_in: Vector3 = vel
		_step_whole_tick(pos, vel, dt, _whole_tick)
		pos = _whole_tick.position
		vel = _whole_tick.velocity
		var tick_post: bool = _whole_tick.touched_post
		var tick_net: bool = _whole_tick.touched_net
		if tick_post and not span_post:
			span_post = true
			if not _pred_cue_post_prev:
				predicted_post_contact.emit(pos, tick_vel_in.length())
		# Net gate mirrors the host drive: only a puck arriving with real pace
		# (>= 1 m/s) reads as a net-frame thump.
		if tick_net and not span_net and tick_vel_in.length() >= 1.0:
			span_net = true
			if not _pred_cue_net_prev:
				predicted_net_contact.emit(pos, tick_vel_in.length())
		# Board carom: the host's own read of it.
		if not span_boards and PuckBoardContactRules.into_boards_speed(
				tick_prev, tick_vel_in, dt) != PuckBoardContactRules.NO_CONTACT:
			span_boards = true
			if not _pred_cue_boards_prev:
				predicted_board_contact.emit(pos, tick_vel_in.length())
		# Goalie stop: tested over the tick's chord (cheaper than the host's
		# per-sub-step interleave; the stop is cosmetic holding, not a response,
		# so chord-level timing is enough). The goalie pose used is the client's
		# RENDERED (interpolated) goalie — approximate by nature, which is
		# exactly why the response is never predicted, only the hold.
		var pred_goalie_hit: bool = false
		if not goalies.is_empty() \
				and absf(pos.z) > GameRules.GOAL_LINE_Z - PuckAuthorityRules.GOALIE_DETECT_RANGE_Z:
			if goalie_box_count > 0:
				pred_goalie_hit = GoalieContactDetector.nearest_packed(
						_gather_packed, goalie_box_count, _gather_parts, _gather_goalies,
						_gather_velocities,
						tick_prev, pos, radius, _predict_goalie_contact)
			elif not GoalieContactDetector.native_available():
				pred_goalie_hit = GoalieContactDetector.nearest(goalies, tick_prev, pos,
						radius, _predict_obb_scratch, _predict_goalie_contact)
		if pred_goalie_hit:
			pos = _predict_goalie_contact.point \
					+ _predict_goalie_contact.normal * _predict_goalie_contact.depth
			span_goalie = true
			if not _pred_cue_goalie_prev:
				predicted_goalie_contact.emit(pos, tick_vel_in.length())
			vel = Vector3.ZERO
			stopped = true
			break
	_pred_cue_post_prev = span_post
	_pred_cue_net_prev = span_net
	_pred_cue_boards_prev = span_boards
	_pred_cue_goalie_prev = span_goalie
	if not stopped and frac > 0.0:
		# The sub-tick remainder runs through the SAME solver as the whole ticks,
		# sub-stepped the same way — it is just a partial tick. Never shortcut it to
		# a raw `pos += vel * frac` lead with an after-the-fact rink clamp: that
		# bypasses every collision the step resolves, and at 33 m/s the remainder is
		# ~0.28 m — enough for an approach frame to render the puck through a board
		# or inside a post / the net panels.
		var rem_prev: Vector3 = pos
		if _native_step != null:
			_native_step.step_tick(pos, vel, frac, radius,
					puck.max_speed, puck.ice_height, puck.max_height)
			pos = _native_step.get_position()
			vel = _native_step.get_velocity()
		else:
			var rem_steps: int = PuckAuthorityRules.frame_substeps(pos.z, vel.length(), frac)
			var rem_dt: float = frac / float(rem_steps)
			for _r in rem_steps:
				PuckAuthorityRules.step_frame_substep(pos, vel, rem_dt, radius,
						puck.max_speed, puck.ice_height, puck.max_height,
						_predict_frame_scratch, _predict_tick_result)
				pos = _predict_tick_result.position
				vel = _predict_tick_result.velocity
		# The partial tick is a tick: it resolves every collision the full step
		# does, obstacles included, or a lead frame renders the puck through the
		# drill board it just rebounded off.
		_resolve_predicted_obstacles(rem_prev, pos, vel)
		pos = _predict_obstacle_result.position
		vel = _predict_obstacle_result.velocity
	# No goal prediction, for ANY predicted puck: park an inbound puck on the
	# goal line inside the posts and let the authoritative outcome arrive (the
	# goal horn is a host decision, like the save).
	#
	# Gated on the predicted center actually being INSIDE THE NET (_inside_net — the
	# shared GoalDetectionRules cavity definition), never merely "past the goal line
	# within the post width": the back frame sits only NET_DEPTH past the line, so
	# that laxer test also matches the ~2.2 m band of ice BEHIND the net and
	# teleports a rimmed or carried puck forward into the mouth on clients only.
	if pos.z * vel.z > 0.0 and _inside_net(pos):
		pos.z = GameRules.GOAL_LINE_Z * signf(pos.z)
		vel = Vector3.ZERO
	_sim_pos = pos
	_sim_vel = vel
	_sim_stopped = stopped


# One whole host tick of a loose puck from (`pos`, `vel`) on the shared solver,
# drill obstacles included, into `out` (its touched flags this tick's). No
# goalie and no cues: the caller holds the goalie stop and fires the cues.
func _step_whole_tick(pos: Vector3, vel: Vector3, dt: float, out: PuckAuthorityRules.TickResult) -> void:
	var tick_prev: Vector3 = pos
	var radius: float = GameRules.PUCK_COLLISION_RADIUS
	out.touched_post = false
	out.touched_net = false
	if _native_step != null:
		# The whole sub-stepped tick crosses the boundary once — the shape
		# the per-frame re-predict multiplies (age ticks x up to 16 substeps).
		_native_step.clear_touched()
		_native_step.step_tick(pos, vel, dt, radius,
				puck.max_speed, puck.ice_height, puck.max_height)
		pos = _native_step.get_position()
		vel = _native_step.get_velocity()
		out.touched_post = _native_step.get_touched_post()
		out.touched_net = _native_step.get_touched_net()
	else:
		var substeps: int = PuckAuthorityRules.frame_substeps(pos.z, vel.length(), dt)
		var sub_dt: float = dt / float(substeps)
		for _sub in substeps:
			_predict_tick_result.touched_post = false
			_predict_tick_result.touched_net = false
			PuckAuthorityRules.step_frame_substep(pos, vel, sub_dt, radius,
					puck.max_speed, puck.ice_height, puck.max_height,
					_predict_frame_scratch, _predict_tick_result)
			pos = _predict_tick_result.position
			vel = _predict_tick_result.velocity
			if _predict_tick_result.touched_post:
				out.touched_post = true
			if _predict_tick_result.touched_net:
				out.touched_net = true
	# Drill obstacles, over the whole tick segment. At TICK granularity rather
	# than the GDScript branch's sub-steps because the native branch above
	# resolves the entire tick inside C++ and leaves no sub-step seam to hook
	# — and the test is swept either way, so a hard shot can't tunnel. The
	# host interleaves the same resolve per sub-step (Puck._drive_analytic);
	# the two agree on any single-contact segment, which is every drill case.
	_resolve_predicted_obstacles(tick_prev, pos, vel)
	out.position = _predict_obstacle_result.position
	out.velocity = _predict_obstacle_result.velocity


# A client's loose puck as a predicted keeper's shadow world steps it
# (GameKeeperWorld): one whole host tick from (`pos`, `vel`) into `out`, as the
# re-predict steps it.
func step_loose_tick(pos: Vector3, vel: Vector3, out: PuckAuthorityRules.TickResult) -> void:
	_step_whole_tick(pos, vel, Constants.TICK_DURATION, out)


# Where a client last knew the puck loose, for a predicted keeper's shadow world
# at host time `at`: this client's own release seed once `at` reaches its
# instant, else the newest snapshot, into `out` (position, velocity, and
# carrier_peer_id -1 for a seed). Returns that origin's host time, -INF with
# none, INF while `at` is before a seeded release's instant: its shooter still
# carries it (seed_releaser, seed_offset).
func loose_origin(at: float, out: PuckNetworkState) -> float:
	if _release_seed_active:
		if at < _release_seed_stamp and _seed_releaser != null:
			return INF
		out.position = _release_seed_pos
		out.velocity = _release_seed_vel
		out.carrier_peer_id = -1
		return _release_seed_stamp
	if _state_buffer.is_empty():
		return -INF
	var newest: BufferedPuckState = _state_buffer.back()
	out.position = newest.state.position
	out.velocity = newest.state.velocity
	out.carrier_peer_id = newest.state.carrier_peer_id
	return newest.timestamp


# Whether the puck is dead in the linesman's hand: a faceoff puck held in the
# air, which no step drops.
func is_held_for_faceoff(state: PuckNetworkState) -> bool:
	return puck.pickup_locked and state.velocity.is_zero_approx() \
			and state.position.y > puck.ice_height + GameRules.PUCK_AIRBORNE_HEIGHT_M


# Prediction-quality metric: the pre-damp error the smoother is about to
# absorb. Steady-state ~0 when the shared sim agrees with the authority;
# spikes measure host-side events folding in (deflects, saves, releases) and
# the release-seed → snapshot handover seam. Teleport-scale distances
# (faceoff/goal resets — anything the snap guard hard-snaps) are excluded: they
# are legitimate repositions, and at ~30 m they bury the real signal.
func _record_predict_residual(target_pos: Vector3) -> void:
	if not _smooth_initialized:
		return
	var residual: float = (target_pos - _smooth_pos).length()
	if residual < _SMOOTH_SNAP_DIST:
		NetworkTelemetry.record_puck_predict_residual(residual)


func _interpolate(delta: float) -> void:
	# Shared delay keeps this fallback on the same timeline every interpolator
	# uses (render == the legacy lag-comp rewind instant).
	var interp_delay: float = NetworkManager.get_interpolation_delay()
	# Interpolate a full interp_delay in the past. This path is the stale-data
	# FALLBACK — the normal loose puck renders through _predict_loose at ~host
	# present, so entering here means the newest snapshot is already older than
	# the prediction cap.
	var render_time: float = NetworkManager.estimated_host_time() - interp_delay
	var bracket: BufferedStateInterpolator.BracketResult = BufferedStateInterpolator.find_bracket(
			_state_buffer, render_time, _scratch_bracket)
	is_extrapolating = bracket != null and bracket.is_extrapolating
	if bracket == null:
		return
	# Reused scratch (per-tick path); both branches write position + velocity,
	# the only fields _apply_state_to_puck consumes.
	var interpolated := _scratch_interp
	if bracket.is_extrapolating:
		var dt: float = minf(bracket.extrapolation_dt, extrapolation_max_ms / 1000.0)
		var newest: PuckNetworkState = bracket.to_state
		# Decay velocity to approximate ice friction so the extrapolated position
		# matches the host's analytic ice-friction deceleration rather than linear
		# dead-reckoning overshoot.
		var friction_vel: Vector3 = _ice_friction_velocity(newest.velocity, dt)
		var projected: Vector3 = newest.position + friction_vel * dt
		# Smart extrapolation: only dead-reckon forward when the puck won't cross a
		# board this frame. Projecting THROUGH a board overshoots outside the rink,
		# then snaps back when the host's reflected samples land. Predicting the
		# bounce client-side would risk disagreeing with the host's authoritative
		# restitution/angle, so instead we just stop leading when a board is in the
		# way — hold at the newest authoritative position until the post-bounce
		# trajectory streams in. Goalie/skater bounces still lean on the SmoothDamp
		# below.
		#
		# The NET gets the same treatment, and unconditionally: a straight lead of up
		# to extrapolation_max_ms (~1.5 m at 30 m/s) can put the rendered puck in the
		# cage while the host has it hitting the frame or going wide, which reads as a
		# goal that never happened. Leading INTO the net is never ours to draw — the
		# goal is a host decision — so hold at the authoritative position instead.
		# (A real goal still renders: the held position IS the host's, and its
		# post-crossing samples stream in behind it.)
		if (stop_extrapolation_at_boards and _crosses_board(projected)) or _inside_net(projected):
			# Hold at the last authoritative spot and report zero velocity so the
			# feed-forward smoother below doesn't nudge the held puck on toward the board.
			interpolated.position = newest.position
			interpolated.velocity = Vector3.ZERO
		else:
			interpolated.position = projected
			interpolated.velocity = friction_vel
	else:
		var from_state: PuckNetworkState = bracket.from_state
		var to_state: PuckNetworkState = bracket.to_state
		interpolated.position = BufferedStateInterpolator.hermite(from_state.position, from_state.velocity,
				to_state.position, to_state.velocity, bracket.t, bracket.bracket_dt)
		interpolated.velocity = from_state.velocity.lerp(to_state.velocity, bracket.t)
	# Velocity-feed-forward error smoothing on the rendered puck position. Advancing
	# by the target's own velocity gives zero steady-state lag (smoothing the absolute
	# position trails a fast puck by ~velocity × smooth_time — metres on a shot/pass);
	# only the residual error is critically damped. On a fresh entry into interpolation
	# (carry / trajectory / extrap → loose) seed from the puck's live spot so the seam
	# blends; a pathological gap snaps.
	_smooth_apply_and_prune(interpolated.position, interpolated.velocity, delta, interp_delay)


# Shared render tail for the loose puck (interpolated AND predicted targets):
# velocity-feed-forward SmoothDamp with the velocity-aware snap guard, commit
# to the puck, prune the buffer.
#
# Snap guard (PuckHandoffRules): only CROSS-track error at the snap distance
# means the rendered trajectory is genuinely wrong; along-track error up to
# velocity × _ALONG_SNAP_TIME_S is an expected timeline offset (the release-
# seed → snapshot handover, a prediction↔fallback seam) and must not teleport
# a fast puck. At rest (resets, faceoffs) it degrades to the plain distance
# check.
#
# Prune against the PAST instant (est_host − full interp_delay), NOT the
# render target's own time: the predicted target runs up to interp_delay ahead
# of the past instant, and pruning there discards exactly the samples an
# interpolation fallback needs. The past instant is the minimum any future
# frame can request, so pruning there is always safe.
func _smooth_apply_and_prune(target_pos: Vector3, vel: Vector3, delta: float,
		interp_delay: float) -> void:
	if not _smooth_initialized:
		_smooth_pos = puck.get_puck_position()
		_smooth_vel = Vector3.ZERO
		_smooth_initialized = true
	if PuckHandoffRules.needs_hard_snap(target_pos - _smooth_pos, vel,
			_SMOOTH_SNAP_DIST, _ALONG_SNAP_TIME_S, _HANDOFF_MIN_SPEED):
		# A moving-target hard snap is genuine trajectory divergence (a bounce that
		# differed, a missed deflect) — the canary. At-rest snaps are legitimate
		# teleports (faceoff/goal resets) and aren't counted.
		if vel.length() >= _HANDOFF_MIN_SPEED:
			NetworkTelemetry.record_puck_hard_snap()
		_smooth_pos = target_pos
		_smooth_vel = Vector3.ZERO
	else:
		_smooth_pos += vel * delta
		_smooth_pos = _smooth_damp(_smooth_pos, target_pos, position_smooth_time, delta)
	_scratch_interp.position = _smooth_pos
	_scratch_interp.velocity = vel
	_apply_state_to_puck(_scratch_interp)
	BufferedStateInterpolator.drop_stale(
			_state_buffer, NetworkManager.estimated_host_time() - interp_delay)


# True when world position `p` (XZ) lies outside the boundary the PUCK caroms off
# — the inner boards inset by the disc's radius, since contact is its edge, not
# its centre. Same rounded-rect projection as every other board caller, so the
# corners are handled exactly.
func _crosses_board(p: Vector3) -> bool:
	var xz := Vector2(p.x, p.z)
	return GameRules.clamp_to_rink_inner(
			xz, GameRules.PUCK_COLLISION_RADIUS).distance_squared_to(xz) > 1e-6


# True when world position `p` sits inside a goal's net cavity: THE render-side
# "never draw the puck in the net on our own initiative" predicate, shared by the
# prediction park and the extrapolation guard. Routes through GoalDetectionRules so
# it is the same "inside the net" live goal detection uses — in particular the ice
# BEHIND the net (past the back frame) is not in it.
func _inside_net(p: Vector3) -> bool:
	var end_sign: float = signf(p.z)
	if end_sign == 0.0:
		return false
	return GoalDetectionRules.center_inside_net(
			p, GameRules.GOAL_LINE_Z * end_sign, end_sign,
			GameRules.NET_HALF_WIDTH, GameRules.NET_HEIGHT, GameRules.NET_POST_RADIUS,
			GameRules.PUCK_COLLISION_RADIUS, GameRules.PUCK_COLLISION_HALF_HEIGHT,
			GameRules.NET_DEPTH)


# Unity-style critically damped smoothing toward a (possibly moving) target.
# Mutates _smooth_vel; returns the new position. Pure value-type math — no alloc.
# (Duplicated from RemoteController; hoist to a shared helper if a third caller
# appears — kept inline to avoid a per-tick out-param allocation on the hot path.)
func _smooth_damp(current: Vector3, target: Vector3, smooth_time: float, dt: float) -> Vector3:
	var omega: float = 2.0 / maxf(smooth_time, 0.0001)
	var x: float = omega * dt
	var exp_factor: float = 1.0 / (1.0 + x + 0.48 * x * x + 0.235 * x * x * x)
	var change: Vector3 = current - target
	var temp: Vector3 = (_smooth_vel + change * omega) * dt
	_smooth_vel = (_smooth_vel - temp * omega) * exp_factor
	return target + (change + temp) * exp_factor

func _apply_state_to_puck(state: PuckNetworkState) -> void:
	# Position only — the puck is a plain Node3D with no body, so only its
	# transform is driven here (velocity lives in the interpolator/predictor).
	puck.set_puck_position(state.position)
