class_name LocalController
extends SkaterController

# The player's own controller on their own machine — reads their local Shot
# Power Sensitivity pref (calibrates flick-for-power to their mouse DPI).
func shot_power_sensitivity() -> float:
	return PlayerPrefs.shot_power_sensitivity

# A client's puck node carries no velocity (PuckController drives only its
# position), so the one-timer and the deflect judge the rendered flight.
func _sample_live_puck_view(out: SkaterController.PuckView) -> void:
	if is_replaying and _replay_view != null:
		out.position = _replay_view.puck_position
		out.velocity = _replay_view.puck_velocity
		return
	super(out)
	if not _is_host and GameManager.puck_controller != null:
		out.velocity = GameManager.puck_controller.rendered_loose_velocity


func goalie_save_boxes() -> PackedFloat32Array:
	if is_replaying and _replay_view != null:
		return _replay_view.goalie_boxes
	return super()


# The live tick reads the puck and the goalie where this client draws them at
# the input's stamp; the replay runs an unacked window later, when both have
# moved on. So the live tick notes what it read (_append_prediction_snapshot
# records it) and the replay plays it back (_replay_view).
func _process_input(input: InputState, delta: float) -> void:
	if not is_replaying:
		_sample_live_puck_view(_tick_puck_view)
		var boxes: PackedFloat32Array = goalie_save_boxes()
		_tick_goalie_boxes = boxes if _goalie_in_reach(boxes) else _no_boxes
	super(input, delta)


# Holding the goalie's arrays costs GameManager a copy on its next in-place
# refresh, so a tick records them only with a box in reach. Out of reach, the
# live clamps did nothing and the replay's empty boxes do nothing; the slack is
# how far the replayed body may part from the live one and still agree — far
# past the reconcile threshold. Asked as a body that wide: one his gear does not
# touch holds every blade and body within that reach clear of it.
func _goalie_in_reach(boxes: PackedFloat32Array) -> bool:
	var reach: float = _ik.full_blade_reach() + skater.blade_length + _GOALIE_RECORD_SLACK_M
	return GoalieGearCollision.body_out(skater.global_position, reach, boxes) != Vector3.ZERO

const _PhysicsConstants: GDScript = preload("res://Scripts/game/constants.gd")

# Carries the victim knockback impulse (its length is the hit magnitude, its
# horizontal heading the direction the local player was shoved — used to aim the
# camera impact kick).
signal hit_received(impulse: Vector3)

# Compared predicted-vs-server at the SAME host_timestamp, so the prediction
# lead is already subtracted out and these can stay tight: they gate only true
# non-determinism (body-check mis-replay, contested collision resolution).
@export var reconcile_position_threshold: float = 0.05
@export var reconcile_velocity_threshold: float = 0.3
# Upper-body frame yaw divergence past this triggers reconcile — the blade
# markers hang under that frame, so a twist desync moves the blade.
# 0.1 rad ≈ 5.7°: well above lerp-convergence noise, well below visible desync.
@export var reconcile_upper_body_rotation_threshold: float = 0.1

@onready var camera: GameCamera = null
var _gatherer: LocalInputGatherer = null
# A script's input in place of the devices': called once a tick for that tick's
# InputState, in the gatherer's own conventions. It must return a NEW InputState
# each call: the tick stamps it and keeps it in the input history. The loopback
# harness's way to drive a real client.
var input_source: Callable = Callable()
var _shuffle_steps := ShuffleStepShaper.new()
var _current_input: InputState = InputState.new()
var _input_history: Array[InputState] = []
# Per-tick prediction snapshots keyed by input.host_timestamp.
var _prediction_history: Array[PredictedState] = []
const _PREDICTION_HISTORY_CAP: int = _PhysicsConstants.PHYSICS_TICK * 2  # ~2 s, matches the reconcile input cap
# Highest ack (last_processed_host_timestamp) a reconcile has already consumed;
# gates the stale-ack early-out in reconcile(). Reset wherever
# _prediction_history is cleared (teleport / dead-puck lock).
var _last_reconcile_ack_ts: float = 0.0
# Set true in _physics_process on any tick that processed an input (normal play
# or FACEOFF_PREP), cleared on ticks that didn't (early-outs, dead-puck drain).
# Gates the deferred snapshot connected in setup().
var _snapshot_pending: bool = false
var _team_id: int = -1  # set at setup; needed for client-side offside prediction
var _puck_zone: PuckZoneTracker = PuckZoneTracker.new()
var last_reconcile_error: float = 0.0
var _claim_cooldown: float = 0.0
# Claim edge state: whether the blade was within pickup / poke range last tick,
# plus short anti-jitter floors. Each claim type fires on the rising edge of
# entering range so a fast/contested contact still claims at the instant the
# host's lag-comp rewind needs, instead of being missed between throttle windows.
# Pickup and poke carry separate cooldowns so neither blocks the other.
var _was_in_pickup_range: bool = false
var _pickup_claim_floor: float = 0.0
var _was_in_poke_range: bool = false
var _poke_cooldown: float = 0.0
var _poke_claim_floor: float = 0.0
# Reconcile replay RE-RESOLVES skater-vs-skater contact each replayed tick
# against where the host actually had the other skaters (sampled from their
# interpolation buffers via this provider), so the replayed trajectory matches
# host authority rather than an impulse captured against live interpolated
# positions. Never cache a recorded impulse and replay that instead.
# Provider: func(exclude_skater: Skater, host_ts: float) -> Array of
# {skater, position, velocity, hit, puck, ghost}. Set by GameManager (_sample_historical_others).
var _historical_others_provider: Callable = Callable()
# Inputs a running replay has still to step after the current one.
var _replay_ticks_left: int = 0
# The live tick's reads of the puck and goalie (_process_input), and the entry
# the replay plays them back from while it runs.
var _tick_puck_view := SkaterController.PuckView.new()
var _tick_goalie_boxes := PackedFloat32Array()
var _no_boxes := PackedFloat32Array()
var _replay_view: PredictedState = null
const _GOALIE_RECORD_SLACK_M: float = 1.0
# Reused across pairs during replay re-resolution — no per-pair allocation.
var _replay_collision_result: SkaterCollisionRules.Result = SkaterCollisionRules.Result.new()
const _BLADE_JUMP_THRESHOLD: float = 0.05
const _CLAIM_COOLDOWN_S: float = 0.3  # sustained re-fire gap while a claim target stays in range
const _PICKUP_CLAIM_FLOOR_S: float = 0.05  # min gap between pickup claims; caps rising-edge jitter spam
const _POKE_CLAIM_FLOOR_S: float = 0.05    # same for poke / stick-lift claims

const _RECONCILE_VISUAL_ALPHA: float = 0.20  # decay factor per 1/_RECONCILE_VISUAL_HZ s, whatever the tick (see _physics_process)
const _RECONCILE_VISUAL_HZ: float = 120.0

func setup(assigned_skater: Skater, assigned_puck: Puck, game_state: Node) -> void:
	camera = $Camera3D
	super.setup(assigned_skater, assigned_puck, game_state)
	show_one_timer_indicator = true
	_gatherer = LocalInputGatherer.new(camera)
	# The gamepad skill-stick cursor anchors on the local skater's screen position.
	_gatherer.set_aim_skater(assigned_skater)
	add_child(_gatherer)
	camera.skater = assigned_skater
	camera.puck = assigned_puck
	camera.local_controller = self
	# Drives the camera shake / impact feedback only — reconcile re-resolves
	# contact from buffered history (see _historical_others_provider), so live
	# prediction stays uncoupled from replay.
	skater.body_check_impulse_applied.connect(
		func(impulse: Vector3) -> void:
			hit_received.emit(impulse))
	# Capture the reconcile prediction snapshot AFTER the body has integrated this
	# tick (integration + collisions + clamps), matching the post-move sub-step
	# the host samples for its broadcast — a pre-move capture puts a ~1-tick
	# client-behind phase offset into every comparison. Fires at Skater priority
	# 0, after this controller's priority -1 pass has set _current_input and the
	# flag.
	skater.post_move_integrated.connect(func() -> void:
		if _snapshot_pending:
			_snapshot_pending = false
			_append_prediction_snapshot())

# Called after setup() to provide the local player's team — needed for
# client-side offside prediction. Separate from setup() because GDScript
# requires overrides to match the parent signature exactly.
func set_local_team_id(team_id: int) -> void:
	_team_id = team_id
	camera.set_local_team_id(team_id)
	_gatherer.set_local_team_id(team_id)


func set_historical_others_provider(provider: Callable) -> void:
	_historical_others_provider = provider

func set_goal_context(goal_0: HockeyGoal, goal_1: HockeyGoal, carrier_team_getter: Callable,
		carrier_getter: Callable) -> void:
	camera.set_goal_context(goal_0, goal_1, carrier_team_getter, carrier_getter)

# Forces the player-locked camera framing regardless of the user's camera-mode
# pref. Used by the tutorial for the puckless movement steps so the camera sits
# centered on the player instead of zooming out toward the stashed puck.
func set_camera_force_locked(locked: bool) -> void:
	if camera != null:
		camera.force_locked = locked

func get_current_input() -> InputState:
	return _current_input

# Fills `out` with the newest `frames` inputs, oldest first — the redundant
# trailing window the batch send ships for loss resilience. Fills a caller-owned
# Array rather than returning `_input_history.slice(start)`: this runs 90x/s and
# the slice was a fresh Array every batch.
func fill_input_batch(out: Array[InputState], frames: int = 12) -> void:
	out.clear()
	var n: int = _input_history.size()
	var i: int = maxi(n - frames, 0)
	while i < n:
		out.append(_input_history[i])
		i += 1

# Used by WorldStateCodec during goal replay to reposition the local skater the
# same way RemoteController does, bypassing reconcile which is a no-op during
# dead-puck phases anyway. Mirrors RemoteController._apply_state_to_skater.
# This skater as predicted for the input stamped at or last before host time
# `at` (the instant the host applies it), null before the history's start; the
# newest past its end. Read, never kept: the entry is the history's own.
func predicted_at(at: float) -> PredictedState:
	var n: int = _prediction_history.size()
	if n == 0 or _prediction_history[0].host_timestamp > at + PredictedState.TS_MATCH_EPSILON:
		return null
	var lo: int = 0
	var hi: int = n - 1
	while lo < hi:
		var mid: int = (lo + hi + 1) >> 1
		if _prediction_history[mid].host_timestamp <= at + PredictedState.TS_MATCH_EPSILON:
			lo = mid
		else:
			hi = mid - 1
	return _prediction_history[lo]


func apply_network_state(state: SkaterNetworkState, _host_ts: float) -> void:
	if skater == null:
		return
	skater.global_position = state.position
	skater.velocity = state.velocity
	skater.set_facing(state.facing)
	skater.set_upper_body_rotation(state.upper_body_rotation_y)
	skater.set_top_hand_position(state.top_hand_position)
	_pose.apply_wire_lean(state)
	skater.set_blade_position(state.blade_position)
	# Arm/stick meshes derive from the markers once per rendered frame in
	# Skater._process.


func teleport_to(pos: Vector3, facing: Vector2 = Vector2.ZERO) -> void:
	super.teleport_to(pos, facing)
	_shuffle_steps.reset()
	_input_history.clear()
	_prediction_history.clear()
	_last_reconcile_ack_ts = 0.0
	if skater != null:
		skater.visual_offset = Vector3.ZERO

func _physics_process(delta: float) -> void:
	var t0: int = Time.get_ticks_usec()
	_step_tick(delta)
	HostCostProbe.record(HostCostProbe.Section.HUMAN_STEP, Time.get_ticks_usec() - t0)


func _gather() -> InputState:
	if input_source.is_valid():
		return input_source.call() as InputState
	return _gatherer.gather()

# Freezes the aim where it is (LocalInputGatherer.hold_cursor), and how far the
# hand has pushed since.
func hold_aim(held: bool) -> void:
	if _gatherer != null:
		_gatherer.hold_cursor(held)


func held_aim_offset() -> Vector2:
	return _gatherer.held_offset() if _gatherer != null else Vector2.ZERO



func _step_tick(delta: float) -> void:
	if skater == null or puck == null or _gatherer == null:
		return
	# Cleared every tick; set true below only on ticks that process an input, so
	# the deferred post-move snapshot fires iff the old inline call would have.
	_snapshot_pending = false
	if NetworkManager.is_replay_mode():
		return
	# Blade history for this tick, before any path below can move the stick — the
	# aim-only prep path and the skate-in glide both do, and neither runs
	# _process_input. See Skater.capture_prev_blade_contact.
	skater.capture_prev_blade_contact()
	if not skater.visual_offset.is_zero_approx():
		var decay: float = pow(1.0 - _RECONCILE_VISUAL_ALPHA, delta * _RECONCILE_VISUAL_HZ)
		var new_offset: Vector3 = skater.visual_offset * decay
		skater.visual_offset = new_offset if new_offset.length_squared() > 0.000001 else Vector3.ZERO
	if _movement_locked():
		# Faceoff / intro skate-in: while an approach is active the body glides to
		# the dot (see SkaterController.begin_approach) instead of freezing. On
		# arrival tick_faceoff_approach returns false and we fall through to the
		# normal prep freeze so the player can pre-aim the draw.
		if tick_faceoff_approach(delta):
			return
		skater.velocity = Vector3.ZERO
		tick_locked_celebration(delta)
		if _blade_aim_allowed_in_lock() and _gatherer != null:
			# FACEOFF_PREP: keep the stick alive so centers can pre-angle the draw
			# during the countdown. We neutralize move_vector and the shot flags
			# so the input that flows to the host (and the same frames in our
			# reconcile history) can't smuggle locomotion or a shot trigger into
			# the live phase the instant the freeze lifts. Blade IK is the only
			# side effect — _process_input and the state machine stay skipped.
			var prep_input: InputState = _gather()
			prep_input.delta = delta
			if NetworkManager.is_clock_ready():
				prep_input.host_timestamp = NetworkManager.estimated_input_stamp_time()
			prep_input.move_vector = Vector2.ZERO
			prep_input.shoot_pressed = false
			prep_input.shoot_held = false
			prep_input.slap_pressed = false
			prep_input.slap_held = false
			prep_input.brake = false
			prep_input.stance_held = false
			# elevation_level passes through untouched — it's a mode, not an
			# action, so the faceoff freeze shouldn't flatten the chosen loft.
			prep_input.block_held = false
			prep_input.stick_lift_held = false
			_current_input = prep_input
			_input_history.append(_current_input)
			if _input_history.size() > input_history_cap(NetworkManager.get_latest_rtt_ms()):
				_input_history.pop_front()
			apply_blade_aim_only(_current_input, delta)
			# Snapshot the frozen prep frame too, so a broadcast that acks a
			# prep-phase input after the lock lifts matches in find_at instead of
			# falling back to the live position (a spurious post-faceoff reconcile).
			# Deferred to post-move like the live path (position is frozen here, so
			# pre/post-move are identical, but the flag keeps one capture site).
			_snapshot_pending = true
		else:
			# Dead-puck phase with sticks frozen too — drain history so reconcile
			# can't replay stale inputs once the phase lifts.
			_input_history.clear()
			_prediction_history.clear()
			_last_reconcile_ack_ts = 0.0
		return
	# When input is blocked (menu open) the gatherer returns a neutral
	# InputState — zero movement, no held buttons. We still run the full
	# pipeline below so the skater decelerates naturally, the state machine
	# transitions cleanly, and host + client process identical inputs to
	# stay in reconcile sync. No carve-out needed here.

	# Predict offsides locally for instant ghost feedback
	_predict_offside()
	var gathered: InputState = _gather()
	gathered.delta = delta
	if NetworkManager.is_clock_ready():
		gathered.host_timestamp = NetworkManager.estimated_input_stamp_time()
	var input: InputState = gathered
	_shuffle_steps.shape(input, skater.velocity, shuffle_step_distance, stop_decel)
	_current_input = input
	_input_history.append(_current_input)
	if _input_history.size() > input_history_cap(NetworkManager.get_latest_rtt_ms()):
		_input_history.pop_front()
	_process_input(_current_input, _current_input.delta)
	# Snapshot is deferred to skater.post_move_integrated (post integration) so
	# it captures the same post-integration position the host broadcasts.
	_snapshot_pending = true
	skater.current_shot_state = _sm.get_state() as int
	_update_one_timer_indicator()
	_claim_cooldown = maxf(_claim_cooldown - delta, 0.0)
	_pickup_claim_floor = maxf(_pickup_claim_floor - delta, 0.0)
	_poke_cooldown = maxf(_poke_cooldown - delta, 0.0)
	_poke_claim_floor = maxf(_poke_claim_floor - delta, 0.0)
	# Down, only a laid-out diver's stick plays (and only to poke: see the pickup gate).
	if not _is_host and NetworkManager.is_clock_ready() and not skater.is_ghost \
			and GameManager.puck_controller != null:
		GameManager.puck_controller.own_body_skater = skater
	if not _is_host and NetworkManager.is_clock_ready() and not skater.is_ghost and not puck.pickup_locked and _sm.get_state() != State.SHOT_BLOCKING \
			and (not skater.is_knocked_down or skater.dive_laid_out):
		var blade_pos_for_claim: Vector3 = skater.get_blade_contact_global()
		# Branch on the CLIENT-side carrier view (PuckController, driven by the
		# carrier events). Never gate this on puck.carrier: it is host-only and
		# never set on clients, so it reads "loose" forever here — the
		# poke/stick-lift branch goes unreachable and the pickup branch
		# re-claims a carried puck (pinned ~0 m from the blade) for whole carries.
		var pctrl: PuckController = GameManager.puck_controller
		var view_carrier_pid: int = pctrl.get_client_carrier_peer_id() if pctrl != null else -1
		var view_carrier: Skater = pctrl.get_client_carrier_skater() if pctrl != null else null
		if view_carrier_pid == -1:
			# A puckless one-timer wind-up takes the feed as a catch into the
			# shot; the host's pickup brings it.
			if pctrl != null and _sm.get_state() != State.SLAPPER_CHARGE_WITHOUT_PUCK:
				pctrl.own_blade_skater = skater
			# Loose puck — speculative pickup claim. Host validates with rewind.
			# Edge-triggered: fire the instant the puck enters blade range so a fast
			# or contested puck brushing the blade claims at the contact moment (the
			# timestamp the host's lag-comp rewind needs) instead of being missed
			# between throttle windows. While it stays in range, re-fire on the
			# _CLAIM_COOLDOWN_S throttle to cover a sustained hover whose first claim
			# the host rejected. _PICKUP_CLAIM_FLOOR_S caps the rate so boundary
			# jitter can't spam claims.
			var dist: float = puck.global_position.distance_to(blade_pos_for_claim)
			var in_range: bool = dist <= PuckController.PICKUP_RADIUS \
					and (pctrl == null or pctrl.loose_puck_within(
							blade_pos_for_claim, PuckController.PICKUP_RADIUS)) \
					and not PuckInteractionRules.net_between(blade_pos_for_claim, puck.global_position)
			var rising_edge: bool = in_range and not _was_in_pickup_range
			# A deliberate deflect or a hit (the deflect or the shoot button held
			# without the puck) is NOT a pickup — suppress the speculative claim +
			# optimistic pin so we don't predict a catch the host will resolve as a
			# deflect or a hit (which would roll back). Either comes back
			# authoritatively through the puck sync. A puckless
			# one-timer wind-up (SLAPPER_CHARGE_WITHOUT_PUCK) is suppressed for the same
			# reason: it's a redirect, not a corral. Front-running it would pin the puck
			# to the raised wind-up blade (snapping it overhead for a frame) until the
			# host confirm re-pinned it to the ice zone — the host catches the feed and
			# it arrives through the puck sync.
			if in_range and not skater.deflect_intent and not skater.hit_intent and _sm.get_state() != State.SLAPPER_CHARGE_WITHOUT_PUCK \
					and not skater.stick_tied \
					and not skater.is_knocked_down \
					and not StickCheckRules.is_stick_busy(skater.stick_check_phase) \
					and _pickup_claim_floor <= 0.0 and (rising_edge or _claim_cooldown <= 0.0):
				_pickup_claim_floor = _PICKUP_CLAIM_FLOOR_S
				_claim_cooldown = _CLAIM_COOLDOWN_S
				# Report the ADAPTED interp delay (get_interpolation_delay) — the value
				# that actually positioned the rendered puck this frame — not the target.
				# remote_view_time on the host subtracts exactly this to reproduce the
				# puck we reached for; target can lead adapted by tens of ms mid-jitter
				# (adapt clamps +10/-1.5 ms per packet), which is exactly when a
				# stale-view rewind makes a legit grab miss. Poke / stick-lift / hit
				# claims report the same adapted delay for the same reason.
				# Send the blade geometry WE reached with (client-authoritative aim):
				# curr + one-tick-prior blade for the host's swept test and its
				# catch read. The host reach-clamps them to our server-authoritative
				# body. blade_pos_for_claim is this frame's blade contact;
				# get_prev_blade_contact_global is last tick's.
				NetworkManager.send_pickup_claim(
					NetworkManager.estimated_host_time(),
					NetworkManager.get_interpolation_delay() * 1000.0,
					blade_pos_for_claim, skater.get_prev_blade_contact_global())
				# Optimistic visual-only attach for uncontested pickups: pins the
				# puck to our blade immediately so the grab feels instant, rolling
				# back if the host doesn't confirm. Idempotent + self-gating, so
				# calling it on every claim (rising edge or throttle re-fire) is safe.
				if GameManager.puck_controller != null:
					GameManager.puck_controller.try_provisional_pickup(skater)
			_was_in_pickup_range = in_range
			_was_in_poke_range = false
		elif view_carrier != null and view_carrier != skater:
			_was_in_pickup_range = false
			# Opposing carrier — speculative poke OR stick-lift claim, edge-triggered
			# on the same rationale as pickup: fire the instant the blade enters poke
			# range / hooks under the shaft, so a fast sweep isn't missed between the
			# 300ms throttle windows; re-fire on the throttle while it stays in range.
			# Own timers (not the pickup cooldown) so the two actions don't block each
			# other. Skip same-team carriers — the host would reject. Carrier peer_id
			# and skater come from PuckController's client carrier view (carrier-event
			# managed, never world state), so the expected-carrier check is safe.
			var carrier_team: int = view_carrier.get_team_id()
			var carrier_pid: int = view_carrier_pid
			var in_poke_range: bool = false
			var is_lift: bool = false
			# Committed to a body check, the stick is off the ice: the host refuses
			# both, so send neither.
			if carrier_team != _team_id and carrier_team != -1 and not skater.hit_committed:
				if skater.stick_check_phase == StickCheckRules.Phase.HOOK:
					# Hooking — under the carrier's shaft for a stick lift.
					is_lift = true
					var c_hand: Vector3 = view_carrier.upper_body_to_global(view_carrier.get_top_hand_position())
					var c_blade: Vector3 = view_carrier.get_blade_contact_global()
					in_poke_range = PuckInteractionRules.check_blade_under_stick(
							blade_pos_for_claim, c_hand, c_blade,
							PuckController.STICK_LIFT_RADIUS, PuckController.STICK_LIFT_UNDER_MARGIN)
				elif not skater.blade_up and not skater.stick_tied \
						and not StickCheckRules.is_stick_busy(skater.stick_check_phase):
					if not skater.is_ghost and _sm.get_state() != State.SHOT_BLOCKING \
							and (not skater.is_knocked_down or skater.dive_laid_out):
						pctrl.own_poke_skater = skater
					in_poke_range = puck.global_position.distance_to(blade_pos_for_claim) <= PuckController.POKE_RADIUS \
							and not PuckInteractionRules.net_between(blade_pos_for_claim, puck.global_position)
			var rising_poke_edge: bool = in_poke_range and not _was_in_poke_range
			if in_poke_range and _poke_claim_floor <= 0.0 and (rising_poke_edge or _poke_cooldown <= 0.0):
				_poke_claim_floor = _POKE_CLAIM_FLOOR_S
				_poke_cooldown = _CLAIM_COOLDOWN_S
				if is_lift:
					# Stick-lift is an instantaneous point test — only the current blade
					# (client aim); the victim's shaft stays host-reconstructed.
					NetworkManager.send_stick_lift_claim(
						NetworkManager.estimated_host_time(),
						NetworkManager.get_interpolation_delay() * 1000.0,
						carrier_pid, blade_pos_for_claim)
					pctrl.predict_own_lift()
				else:
					# Poke is a swept test — curr + one-tick-prior blade (client aim).
					NetworkManager.send_poke_claim(
						NetworkManager.estimated_host_time(),
						NetworkManager.get_interpolation_delay() * 1000.0,
						carrier_pid, blade_pos_for_claim, skater.get_prev_blade_contact_global())
			_was_in_poke_range = in_poke_range
		else:
			# We carry the puck (or the carrier's skater isn't spawned on this
			# client — no geometry to aim a claim at). Reset both edges so a
			# future loose / contest contact registers as a clean rising edge.
			_was_in_pickup_range = false
			_was_in_poke_range = false

# Inputs kept for replay. The unacked window is the round trip plus the stamp's
# margin, the wait for the next broadcast and the host queue's slip before a
# drain (~rtt + 0.12 s at worst); an input that falls off the front is silently
# missing from the replay, which then lands short and reconciles again. Capped
# so a link that stops acking can't grow it without bound.
static func input_history_cap(rtt_ms: float) -> int:
	var window_s: float = 2.0 * maxf(rtt_ms, 0.0) / 1000.0 + 0.2
	return clampi(ceili(window_s * float(Constants.PHYSICS_TICK)),
			Constants.PHYSICS_TICK / 5, Constants.PHYSICS_TICK * 2)


func _append_prediction_snapshot() -> void:
	# Appended on every gathered input — including frozen
	# FACEOFF_PREP frames (position locked, velocity zero) — so a broadcast that
	# acks a prep-phase input after the lock lifts finds a match instead of falling
	# back to the live position and firing a spurious reconcile on the first touch.
	var snap := PredictedState.new()
	snap.host_timestamp = _current_input.host_timestamp
	snap.position = skater.global_position
	snap.velocity = skater.velocity
	snap.facing = _pose.facing
	snap.shot_state = _sm.get_state() as int
	_pose.record_twist(snap)
	snap.record_tick_state(skater)
	snap.carry_side_smoothed = skater.carry_read_side()
	snap.carry_hop = skater.carry_read_hop()
	snap.hold_ease = _ik.hold.state()
	_ik.record_smoother(snap)
	var state: State = _sm.get_state()
	snap.situation = CorrectionTally.classify(
			_near_another_skater(), skater.is_touching_boundary(),
			state != State.SKATING_WITH_PUCK and state != State.SKATING_WITHOUT_PUCK,
			has_puck)
	snap.puck_position = _tick_puck_view.position
	snap.puck_velocity = _tick_puck_view.velocity
	snap.goalie_boxes = _tick_goalie_boxes
	_tick_goalie_boxes = _no_boxes
	# The body clamp ran this tick just before this capture, on these boxes.
	var body_boxes: PackedFloat32Array = skater.goalie_body_boxes()
	snap.goalie_body_boxes = body_boxes if _goalie_in_reach(body_boxes) else _no_boxes
	_prediction_history.append(snap)
	if _prediction_history.size() > _PREDICTION_HISTORY_CAP:
		_prediction_history.pop_front()


func _near_another_skater() -> bool:
	for other: Skater in skater.contact_others():
		if other == skater:
			continue
		var gap: float = skater.collision_radius() + other.collision_radius() \
				+ CorrectionTally.CONTACT_MARGIN_M
		var apart: Vector3 = other.global_position - skater.global_position
		if apart.x * apart.x + apart.z * apart.z < gap * gap:
			return true
	return false


func reconcile(server_state: SkaterNetworkState) -> void:
	var pre_reconcile_blade: Vector3 = skater.get_blade_contact_global()
	var pre_reconcile_visual_pos: Vector3 = skater.global_position + skater.visual_offset
	# Apply authoritative ghost state. Server ghost=true always wins. Server
	# ghost=false is held back if the client is still locally predicting offside —
	# the broadcast was encoded before the host computed the transition and is stale.
	if server_state.is_ghost:
		skater.set_ghost(true)
	elif skater.is_ghost:
		# has_puck, not the host-only puck.carrier (see _predict_offside): a
		# carrier is never offside, and reading it wrong here also refuses the
		# server's authoritative un-ghost.
		if not InfractionRules.is_offside(skater.global_position.z, _team_id,
				_puck_zone.in_attacking_zone(_team_id), has_puck):
			skater.set_ghost(false)
	# A tie is the host's call alone (StickTieTracker), so it lands every
	# broadcast rather than only on a reconcile.
	skater.stick_tied = server_state.stick_tied
	_adopt_fight(server_state)
	if _movement_locked():
		# Dead-puck phase: don't reconcile. on_faceoff_positions is the reliable
		# source of truth for teleport positions; world-state snapshots may lag behind
		# and would fight it if applied here.
		return
	# Front-trim the acked prefix of each history. All three arrays are
	# timestamp-sorted (appended chronologically), so everything at or before
	# last_processed_host_timestamp sits at the front. Trimmed in place — a
	# filter() rebuild allocates a fresh array per broadcast, even in
	# the healthy no-reconcile case.
	# The trim boundary carries TS_MATCH_EPSILON slack: the ack arrives
	# through the 0.1ms wire grid while local stamps are full-precision f64,
	# so without it the exact acked input could survive the trim (grid value
	# a hair below the local stamp) and be double-applied on replay. Epsilon
	# (1ms) is far below the 11.1 ms input spacing, so it can never trim an
	# unacked input. find_at below uses the pure ack (its own epsilon match
	# handles the grid error symmetrically).
	var ack_ts: float = PredictedState.stamp_named(
			_prediction_history, server_state.last_processed_host_timestamp)
	# Stale-ack gate: consecutive broadcasts routinely repeat the same ack (the
	# host advances it only when it pops a due input). The first reconcile at ack
	# T matches its prediction and then trims it away below, so a repeat would
	# find_at-miss, fall back to the prediction-lead-ahead live position, and fire
	# a spurious snap. There is no new confirmed input to compare against, so
	# skip; a real desync is caught on the next advanced ack. Ghost state above is
	# authoritative every broadcast and has already been applied.
	if not ReconciliationRules.ack_is_new(ack_ts, _last_reconcile_ack_ts, PredictedState.TS_MATCH_EPSILON):
		return
	_last_reconcile_ack_ts = ack_ts
	var trim_ts: float = ack_ts + PredictedState.TS_MATCH_EPSILON
	while not _input_history.is_empty() and _input_history[0].host_timestamp <= trim_ts:
		_input_history.pop_front()
	# Trajectory-based threshold check: compare what we predicted for the input
	# at last_processed_host_timestamp against what the server says happened at
	# that same instant. Falls back to the live position when no match is found
	# (history capped, post-teleport, dead-puck gap, session warmup).
	var predicted: PredictedState = PredictedState.find_at(_prediction_history, ack_ts)
	NetworkTelemetry.record_reconcile_match(predicted != null)
	var situation: CorrectionTally.Situation = predicted.situation if predicted != null \
			else CorrectionTally.Situation.UNMATCHED
	NetworkTelemetry.record_correction_check(situation)
	# On a miss, attribute WHERE the ack fell relative to the kept history — a miss
	# forces the prediction-lead fallback below (divergence_position = live), which
	# trips a spurious position snap, so the miss cause is the residual-churn signal.
	if predicted == null:
		var reason: int = ReconciliationRules.classify_match_miss(
				_prediction_history.is_empty(),
				_prediction_history[0].host_timestamp if not _prediction_history.is_empty() else 0.0,
				_prediction_history[-1].host_timestamp if not _prediction_history.is_empty() else 0.0,
				ack_ts, PredictedState.TS_MATCH_EPSILON)
		var gap_ms: float = 0.0
		if reason == ReconciliationRules.MatchMiss.OLDER:
			gap_ms = (_prediction_history[0].host_timestamp - ack_ts) * 1000.0
		elif reason == ReconciliationRules.MatchMiss.NEWER:
			gap_ms = (ack_ts - _prediction_history[-1].host_timestamp) * 1000.0
		NetworkTelemetry.record_reconcile_miss(reason, gap_ms)
		# The host has played on past a stall here, and there is nothing to hold it
		# against until this client's own ticks get there.
		if reason == ReconciliationRules.MatchMiss.NEWER:
			return
	var divergence_position: Vector3 = predicted.position if predicted != null else skater.global_position
	var divergence_velocity: Vector3 = predicted.velocity if predicted != null else skater.velocity
	var divergence_upper_body: float = predicted.upper_body_rotation_y if predicted != null else skater.get_upper_body_rotation()
	# Trim confirmed predictions — future reconciles only ever look at strictly
	# later timestamps.
	while not _prediction_history.is_empty() and _prediction_history[0].host_timestamp <= trim_ts:
		_prediction_history.pop_front()
	if not ReconciliationRules.skater_needs_reconcile(
			divergence_position, divergence_velocity,
			server_state.position, server_state.velocity,
			reconcile_position_threshold, reconcile_velocity_threshold,
			divergence_upper_body, server_state.upper_body_rotation_y,
			reconcile_upper_body_rotation_threshold):
		return
	# Suppress reconcile jitter while pressing against a boundary. Analytic
	# containment (boards / net / goalie) vs. server-physics noise repeatedly sets
	# small visual_offsets that compound into visible oscillation. is_touching_boundary
	# is raised by the clamps whenever they repositioned the body last tick.
	# Errors above 5 cm are real desync and still fire through.
	if skater.is_touching_boundary() and skater.global_position.distance_to(server_state.position) < 0.05:
		return
	# Attribute which channel tripped the snap (diagnostic): at rest the position
	# and velocity channels are ~zero, so a non-zero "rot" count isolates
	# pose/aim (upper-body) divergence firing reconciles, vs a position desync.
	var position_off: bool = divergence_position.distance_to(server_state.position) \
			>= reconcile_position_threshold
	var velocity_off: bool = divergence_velocity.distance_to(server_state.velocity) \
			>= reconcile_velocity_threshold
	var twist_off: bool = reconcile_upper_body_rotation_threshold > 0.0 \
			and absf(angle_difference(divergence_upper_body, server_state.upper_body_rotation_y)) \
				>= reconcile_upper_body_rotation_threshold
	NetworkTelemetry.record_reconcile_cause(position_off, velocity_off, twist_off)
	# Diagnostic: express the same-timestamp position offset in units of one tick
	# of travel, signed +/- by whether the prediction leads or lags the server
	# along the velocity. ~+1.0 = predicted is one integration step AHEAD of the
	# server; ~-1.0 = one behind. Isolates a capture/integration phase mismatch
	# (vs random non-determinism, which wouldn't sit at a clean +/-1).
	if predicted != null:
		var off_vec: Vector3 = predicted.position - server_state.position
		var spd: float = server_state.velocity.length()
		if spd > 0.05:
			var one_tick: float = spd / float(Constants.PHYSICS_TICK)
			NetworkTelemetry.record_pos_offset_ticks(
					(off_vec.length() / one_tick) * signf(off_vec.dot(server_state.velocity)))
	# Record how far the client has predicted ahead of the server's last known position.
	# This grows naturally with RTT and speed — it is not a non-determinism signal.
	var pre_replay_divergence: float = skater.global_position.distance_to(server_state.position)
	NetworkTelemetry.record_prediction_divergence(pre_replay_divergence)
	# Save shot/state-machine state — replay can transition through shoot states
	# (WRISTER_AIM → FOLLOW_THROUGH → SKATING) and leave _state wrong. Restore so
	# the next _process_input runs the correct handler and blade doesn't teleport.
	var pre_state: State = _sm.get_state()
	var pre_follow_through_timer: float = _sm.follow_through_timer
	var pre_follow_through_is_slapper: bool = _sm.follow_through_is_slapper
	var pre_follow_through_total: float = _sm.follow_through_duration_total
	var pre_follow_through_power: float = _sm.follow_through_power
	var pre_follow_through_loft: float = _sm.follow_through_loft
	# shot_dir feeds the follow-through pose (blade sweep target + torso
	# uncoil). Replay can overwrite it with a re-derived direction, or zero it
	# outright when the replayed window walks the timer through
	# _transition_to_skating / re-enters a slapper charge — without restore the
	# rest of the live follow-through animates toward Vector3.ZERO and the
	# blade pops off the shot line.
	var pre_shot_dir: Vector3 = _sm.shot_dir
	var pre_finish_facing_dir: Vector3 = _sm.finish_facing_dir
	var pre_finish_stick_dir: Vector3 = _sm.finish_stick_dir
	var pre_one_timer_window_timer: float = _aiming.one_timer_window_timer
	# Same rail as the charge timer: _state_one_timer_retention counts this down
	# inside the replay loop, so without save/restore each reconcile drains the
	# unconfirmed window again and the one-timer fires ahead of its own hold.
	var pre_one_timer_retention_timer: float = _aiming.one_timer_retention_timer
	# slapper_charge_timer ticks inside _update_slapper_charge during replay; without
	# save/restore each reconcile re-ticks the unconfirmed inputs and the timer
	# inflates O(N) per broadcast, popping the blade above slapper_wind_up_height.
	var pre_slapper_charge_timer: float = _aiming.slapper_charge_timer
	# The set-up ends, and pins the puck where it lies, on whichever tick the blade
	# gets it there; a replay reaching that tick at a different spot must not move
	# the live pin.
	var pre_slapper_setup_done: bool = _aiming.slapper_setup_done
	var pre_slapper_stance_line: Vector2 = _aiming.slapper_stance_line
	var pre_slapshot_pin_active: bool = skater.is_slapshot_pinning()
	var pre_slapshot_pin_local: Vector2 = skater.slapshot_pin_local()
	var pre_setup_prev_puck: Vector2 = _slapper_setup_prev_puck
	var pre_fake_puck_offset: Vector2 = fake_puck_offset
	var pre_setup_still_s: float = _slapper_setup_still_s
	# Same shape of problem as the slapper timer: tick_wrister_charge evolves the
	# cursor-speed EMA inside _update_wrister_charge during replay, so without
	# save/restore each reconcile re-runs the unconfirmed window's stroke and
	# perturbs the live power signal. Save the live values and
	# restore after replay; live tick state is the truth, replay's pass through
	# the same inputs is discarded.
	var pre_charge_cursor_speed: float = _aiming.cursor_speed_ema
	var pre_charge_prev_intent_pos: Vector3 = _aiming.prev_intent_pos
	# Pinned at stroke start; set once on the WRISTER_AIM entry edge. Restored so a
	# replay that re-crosses that edge can't re-anchor the live origin (or the
	# skater-position reference the wrister load measures from).
	var pre_charge_origin_world: Vector3 = _aiming.wrister_origin_world
	var pre_charge_origin_skater_pos: Vector3 = _aiming.wrister_origin_skater_pos
	# shot_charge is re-derived from the (restored) charge timers / swing state on
	# every live tick, but _update_slapper_charge / _update_wrister_charge also
	# rewrite it during replay from the unconfirmed window. Save/restore it with its
	# source state so it isn't left at a replay-derived value until the next live
	# tick recomputes it — otherwise the local player's stick-flex pose reads a
	# stale charge for one frame after a reconcile (cosmetic; completes the set).
	var pre_shot_charge: float = skater.shot_charge
	_settle.save()
	skater.global_position = server_state.position
	skater.velocity = server_state.velocity
	# Body-check stagger is deterministic from the host baseline, the tick decay
	# (in _apply_movement) and the replayed contacts, exactly like velocity: snap
	# to the server value, then the replay loop re-derives it forward (do NOT
	# save/restore it — that's for fields replay must not advance, like the
	# charge timers).
	stagger_timer = server_state.stagger_timer
	stagger_recoil_dir = server_state.recoil_dir
	# The lift phase rides the same rail: the host's at the ack, stepped on by
	# the replayed inputs.
	_adopt_stick_check(server_state)
	_adopt_check_drive(server_state)
	# The balance and torso leans ride the same rail: the host's values at the
	# ack, then the replay steps them forward through the unacked inputs.
	balance_tilt_vel = server_state.balance_tilt_vel
	skater.set_balance_tilt(server_state.balance_tilt, server_state.balance_tilt_vel)
	_pose.adopt_wire_lean(server_state)
	# Knockdown rides the same rail — snap to the host value, replay re-derives the
	# per-tick decay, the lock and any hit since the ack. is_knocked_down follows so the replay's _apply_movement
	# gates correctly from the first replayed tick. The meta sync covers the
	# unpredicted case (host knocked us down, prediction didn't): the rising edge
	# seeds the fall off the snapped slide velocity; a predicted knockdown keeps
	# its impulse-seeded metadata (timer extension only grows the window total).
	var prev_kd: float = knockdown_timer
	knockdown_timer = server_state.knockdown_timer
	_set_down_flags(server_state.diving, server_state.stumbling)
	_sync_knockdown_meta(prev_kd)
	# Snap facing for replay accuracy — facing drives the direction of travel,
	# so the replay must start from the server's facing to reproduce the trajectory.
	_pose.facing = server_state.facing
	_pose.facing_turn_rate = -server_state.facing_angular_velocity
	skater.set_facing(_pose.facing)
	_sync_dive_layout()
	_pose.lower_body_lag = 0.0
	_pose.apply_lower_body_yaw(0.0)
	# The host's frame yaw at the ack, with the tracked angle and twist spring
	# rebuilt under it — the replay's first tick reads the blade in this frame.
	_pose.adopt_wire_twist(server_state.upper_body_rotation_y, predicted)
	# The blade smoother starts where the host's blade was at the ack, as far off
	# it and moving as this client's was then. A carrier's blade is speed-capped
	# and trails the cursor, so a restart on the first input's target would snap it
	# onto the cursor and turn the twist up to 0.2 rad off the live one.
	if predicted != null:
		_ik.seed_blade_smoothing(skater.upper_body_to_global(server_state.blade_position)
				+ predicted.blade_smoother_offset, predicted.blade_dangle_vel)
	else:
		_ik.reset_blade_smoothing()
	# Replay under the ACK-TIME baseline: the host evolved these same inputs
	# starting from server_state.shot_state, so seed the state machine there
	# rather than replaying under the LIVE state (which post-dates the whole
	# unacked window — a window spanning a shot transition otherwise replays
	# its pre-release ticks in the wrong movement branch: aim facing-freeze /
	# follow-through damping vs skating). State transitions re-fire from the
	# replayed input edges with is_replaying suppressing their side effects;
	# the live state is restored below and server authority is then applied
	# through the in-flight guards, exactly as before.
	_sm.set_state(server_state.shot_state as SkaterStateMachine.State)
	# The stick-check timers and the blade eases as they stood after the acked
	# input; the replay steps them forward from there. Without a match they keep
	# their live values and are not stepped, which would advance them twice.
	if predicted != null:
		predicted.adopt_tick_state(skater)
	# The carry contact is played back rather than stepped (see the loop), and
	# its live values come back after the replay.
	var live_carry_side: float = skater.carry_read_side()
	var live_carry_hop: float = skater.carry_read_hop()
	var live_hold_ease: Vector2 = _ik.hold.state()
	var carry_from: PredictedState = predicted
	is_replaying = true
	# Walk the (already ack-trimmed, chronological) prediction history alongside
	# the replayed inputs so each entry can be RE-RECORDED from the corrected
	# trajectory below — see the re-record comment inside the loop.
	var replay_hist_i: int = 0
	_replay_ticks_left = _input_history.size()
	for input in _input_history:
		_replay_ticks_left -= 1
		# This input's live entry, matched by timestamp (epsilon-tolerant) rather
		# than assumed 1:1: the live capture is deferred to post_move_integrated
		# and can skip a tick. Its reads of the puck and goalie are played back
		# through this input, and it is re-recorded after it.
		while replay_hist_i < _prediction_history.size() \
				and _prediction_history[replay_hist_i].host_timestamp \
					< input.host_timestamp - PredictedState.TS_MATCH_EPSILON:
			replay_hist_i += 1
		var entry: PredictedState = null
		if replay_hist_i < _prediction_history.size() \
				and absf(_prediction_history[replay_hist_i].host_timestamp - input.host_timestamp) \
					<= PredictedState.TS_MATCH_EPSILON:
			entry = _prediction_history[replay_hist_i]
		_replay_view = entry
		if carry_from != null:
			skater.adopt_carry_read(carry_from.carry_side_smoothed, carry_from.carry_hop)
			_ik.hold.adopt(carry_from.hold_ease)
		_process_input(input, input.delta)
		skater.global_position += skater.velocity * input.delta
		# Re-resolve skater-vs-skater body checks against where the host actually had
		# the other skaters at this input's timestamp (from their interpolation
		# buffers). Runs AFTER integration to mirror the host exactly: the live resolver
		# runs after the integration step, so it (a) evaluates contact geometry at the
		# POST-integration self position — the same instant host_ts=T samples the others
		# at and the authoritative snapshot captures — and (b) applies dvel after the
		# move, landing it on the next tick. Never move it before integration: that
		# offsets the geometry by ~one tick of travel and mis-phases dvel, which
		# position-based re-resolution (unlike a recorded impulse) is sensitive to.
		# sep still lands before the clamps below.
		_replay_resolve_body_checks(input.host_timestamp, skater.hit_committed)
		# Clamp to the rink boundary after every replay step — the same analytic
		# projection the live tick applies. Without this, a board interaction that
		# differed by even one frame between client and host compounds into a
		# divergence feedback loop that triggers repeated reconciles.
		skater.clamp_body_to_rink()
		if BoardWallRules.is_slam(skater.board_into_speed()):
			_absorb_board_slam(skater.board_into_speed(), skater.board_out())
		# Same for the goal net — keep the replay in lockstep with the live tick so a
		# net brush can't compound into a reconcile loop.
		skater.clamp_body_to_net()
		# And the goalie footprint, for the same reason, where the live tick had him.
		if entry != null:
			skater.clamp_body_to_goalie_boxes(entry.goalie_body_boxes)
		else:
			skater.clamp_body_to_goalies()
		if predicted != null:
			skater.step_tick_state(input.delta)
		# Re-record this input's prediction from the corrected trajectory: the
		# pre-correction snapshots sit on the trajectory the replay just
		# abandoned, so leaving them re-trips the threshold on every subsequent
		# advanced ack in the unacked span — ~an RTT window of redundant
		# corrections per real divergence. Only the trajectory is re-recorded:
		# the world reads it was run against stay the live tick's.
		if entry != null:
			var replay_snap: PredictedState = entry
			replay_snap.position = skater.global_position
			replay_snap.velocity = skater.velocity
			replay_snap.facing = _pose.facing
			replay_snap.shot_state = _sm.get_state() as int
			_pose.record_twist(replay_snap)
			replay_snap.record_tick_state(skater)
			_ik.record_smoother(replay_snap)
			replay_snap.was_replay_rerecorded = true
			carry_from = replay_snap
			replay_hist_i += 1
	is_replaying = false
	_replay_view = null
	skater.adopt_carry_read(live_carry_side, live_carry_hop)
	_ik.hold.adopt(live_hold_ease)
	var replayed_state: State = _sm.get_state()
	# Restore shot-state fields that replay must not transition past.
	_sm.set_state(pre_state)
	_sm.follow_through_timer = pre_follow_through_timer
	_sm.follow_through_is_slapper = pre_follow_through_is_slapper
	_sm.follow_through_duration_total = pre_follow_through_total
	_sm.follow_through_power = pre_follow_through_power
	_sm.follow_through_loft = pre_follow_through_loft
	_sm.aim_finish(pre_shot_dir, pre_finish_facing_dir, pre_finish_stick_dir)
	_aiming.one_timer_window_timer = pre_one_timer_window_timer
	_aiming.one_timer_retention_timer = pre_one_timer_retention_timer
	_aiming.slapper_charge_timer = pre_slapper_charge_timer
	_aiming.slapper_setup_done = pre_slapper_setup_done
	_aiming.slapper_stance_line = pre_slapper_stance_line
	_slapper_setup_prev_puck = pre_setup_prev_puck
	fake_puck_offset = pre_fake_puck_offset
	_slapper_setup_still_s = pre_setup_still_s
	if pre_slapshot_pin_active:
		skater.enter_slapshot_pinning(pre_slapshot_pin_local)
	else:
		skater.exit_slapshot_pinning()
	_aiming.cursor_speed_ema = pre_charge_cursor_speed
	_aiming.prev_intent_pos = pre_charge_prev_intent_pos
	_aiming.wrister_origin_world = pre_charge_origin_world
	_aiming.wrister_origin_skater_pos = pre_charge_origin_skater_pos
	skater.shot_charge = pre_shot_charge
	_settle.restore()
	# Server authority on shot state, judged against where the replay landed
	# (ShotStateAuthority holds the in-flight guards).
	var apply_server_shot_state: bool = ShotStateAuthority.server_applies(
			server_state.shot_state as SkaterStateMachine.State, pre_state, replayed_state,
			has_puck, skater.is_slapshot_pinning())
	if apply_server_shot_state:
		_sm.set_state(server_state.shot_state as SkaterStateMachine.State)
	# Wrister charge is a local control input (the player's precision sweep), not a
	# server-owned consequence. Never import the host's value here: it yanks the
	# live charge to the host's lagged re-sim every broadcast, which reads as
	# rubber-banded charge. The save/restore above already keeps replay from
	# inflating it; the local prediction stays authoritative and charge does not
	# round-trip through server state.
	skater.set_facing(_pose.facing)
	# The frame keeps the yaw the replay left it at (the host's, if nothing
	# replayed): re-writing the tracked angle would drop the whip off the blade.
	# Through the summing site, not the lag alone: the gait's yaw channels ride
	# on it (SkaterPoseCoordinator.apply_lower_body_yaw).
	_pose.apply_lower_body_yaw(0.0)
	# Report trajectory divergence (predicted vs server at the same timestamp) so
	# the F3 Reconcile magnitude reflects true non-determinism. Falls back to
	# post-replay residual when no prediction was matched.
	if predicted != null:
		last_reconcile_error = predicted.position.distance_to(server_state.position)
	else:
		last_reconcile_error = (skater.global_position - server_state.position).length()
	# Count the reconcile HERE, at the per-world-state source, never once per
	# rendered frame: a render-rate sample coalesces multiple reconciles on a
	# client slower than the world-state rate and caps reconcile_per_sec at the
	# frame rate. This runs only past the snap threshold, so it counts real
	# corrections only.
	NetworkTelemetry.record_reconcile(last_reconcile_error, _input_history.size())
	# Attribution: did this reconcile fire against a replay-RE-RECORDED
	# prediction (the correction echoing through replay approximations) or a
	# live one (genuine fresh divergence)? Separates replay-fidelity churn
	# from real prediction misses in the storm telemetry.
	if predicted != null and predicted.was_replay_rerecorded:
		NetworkTelemetry.record_reconcile_on_replayed_entry()
	# Post-replay residual: distance from the server AFTER snap+replay. At rest
	# (no unacked movement to predict) this should be ~0 if the snap converged; a
	# persistently non-zero value means the replay itself leaves the body
	# off-server, so the offset rebuilds every cycle instead of settling.
	NetworkTelemetry.record_post_replay_residual(skater.global_position.distance_to(server_state.position))
	# Ease the body's correction before the blade is laid, never after: the offset
	# moves the frame the blade hangs in, so a blade laid first is dragged off the
	# cursor with it until the next tick puts it back.
	skater.visual_offset = pre_reconcile_visual_pos - skater.global_position
	# Re-apply the blade in the final replayed frame, by state and then the down pose
	# over it, as the tick does: the mouse IK alone pops it to the cursor on every
	# reconcile (off a slapper wind-up, or a diver's laid-out stick).
	match _sm.get_state():
		State.SLAPPER_CHARGE_WITH_PUCK, State.SLAPPER_CHARGE_WITHOUT_PUCK, \
		State.ONE_TIMER_RETENTION:
			_shot_pose.apply_slapper_blade_position()
		State.FOLLOW_THROUGH:
			if _sm.follow_through_is_slapper:
				_shot_pose.apply_slapper_follow_through()
			else:
				_shot_pose.apply_wrister_follow_through()
		State.SHOT_BLOCKING:
			pass  # block stance owns the pose; no per-frame blade write
		_:
			# During the celebration the raised-stick pose owns the hands;
			# re-IKing to the mouse here would pop the blade down for a frame
			# on every reconcile. Skip — the next real tick re-applies it.
			if is_fighting():
				lay_fight_hands()
			elif not is_celebrating():
				_ik.apply_blade_from_mouse(_current_input, 0.0)
	_apply_down_pose()
	# Measured under the body's eased correction, so this is the stick's jump on
	# screen.
	var blade_reconcile_delta: float = skater.get_blade_contact_global().distance_to(pre_reconcile_blade)
	NetworkTelemetry.record_blade_reconcile(blade_reconcile_delta)
	var stick_jumped: bool = blade_reconcile_delta > _BLADE_JUMP_THRESHOLD
	if stick_jumped:
		NetworkTelemetry.record_blade_jump(blade_reconcile_delta)
	NetworkTelemetry.record_correction(situation,
			predicted != null and not predicted.was_replay_rerecorded,
			position_off, velocity_off, twist_off, stick_jumped)
	if OS.is_debug_build() and skater.visual_offset.length() > 0.05:
		push_warning("Reconcile: %.3fm snap applied (inputs replayed: %d)" \
				% [skater.visual_offset.length(), _input_history.size()])


# Re-resolve the local skater's body-check contact for one replayed tick against
# the OTHER skaters' host-authoritative positions at `host_ts`. Applies
# BOTH the velocity impulse AND the positional push-out (sep) to the local skater
# only — the historical others are read-only. Both are required to match the host:
# the live resolver applies sep every tick (Skater._resolve_player_collisions), so
# the host's authoritative position includes it. Omitting sep here would leave a
# per-tick residual = self's inverse-mass share of the overlap for reconcile to
# snap out — worst on LOW-TRANSFER glancing contact, where dvel is small and sep
# does the positional work (exactly the "glance off, don't dead-stop" case).
# Called AFTER this tick's integration (see the replay loop) so the geometry is
# evaluated at the post-integration self position — matching the host's resolve
# instant and the host_ts=T sample instant — and dvel lands on the next tick.
# Runs the SAME inelastic model + aggressor gate as the live resolver, so
# aggressor → decel/drive-through, victim → incoming knockback. Deterministic from
# replicated data + the replayed tick: the local commit / brace is the
# hit_committed this tick's replayed input produced — what the live resolver
# reads, not the raw button, which a knockdown, a pin, a planted slapper or a
# rocked hit refuses — and the other's is his replicated one.
func _replay_resolve_body_checks(host_ts: float, local_hit_committed: bool) -> void:
	if not _historical_others_provider.is_valid():
		return
	# Ghost gate — mirrors the live resolver (Skater._resolve_player_collisions):
	# a ghosted skater has no body contact in either direction. Self reads the
	# live flag (same read the live resolver makes on the host); the others read
	# their rewound snapshot's flag so a mid-window ghost transition replays the
	# way the host actually resolved it.
	if skater.is_ghost:
		return
	var others: Array = _historical_others_provider.call(skater, host_ts)
	var my_radius: float = skater.collision_radius()
	for rec: Dictionary in others:
		var other: Skater = rec["skater"]
		if other == null or rec["ghost"]:
			continue
		var opos: Vector3 = rec["position"]
		var other_radius: float = other.collision_radius()
		var my_pos: Vector3 = skater.global_position
		var d: Vector3 = opos - my_pos
		d.y = 0.0
		var dist: float = d.length()
		# Exactly the resolver's own no-overlap test, so a skip changes nothing.
		if dist >= my_radius + other_radius:
			continue
		var ovel: Vector3 = rec["velocity"]
		# The live resolver's transfer, from this tick's commit and possession and
		# the other's replicated ones.
		var local_has_puck: bool = SkaterStateMachine.state_has_puck(skater.current_shot_state)
		var local_driving: bool = skater.is_check_driving()
		var transfer: float = SkaterCollisionRules.contact_transfer(
				skater.body_check_transfer, local_hit_committed, local_driving,
				local_has_puck, skater.body_check_brace_resistance,
				other.body_check_transfer, rec["hit"], rec["drive"], rec["puck"],
				other.body_check_brace_resistance, skater.hit_passive_transfer_mult)
		var kick_on_other: float = SkaterCollisionRules.drive_kick(local_driving,
				local_hit_committed, local_has_puck, skater.press_thrust, skater.weight,
				other.weight, rec["hit"] and rec["puck"], other.body_check_brace_resistance)
		var kick_on_local: float = SkaterCollisionRules.drive_kick(rec["drive"], rec["hit"],
				rec["puck"], other.press_thrust, other.weight, skater.weight,
				local_hit_committed and local_has_puck, skater.body_check_brace_resistance)
		var n: Vector3 = Vector3(1.0, 0.0, 0.0) if dist < 0.0001 else d / dist
		# Aggressor gate from the local player's perspective — identical rule to the
		# live resolver (sum of velocities along the axis, tie-broken by the stable id).
		var agg: float = (skater.velocity + ovel).dot(n)
		var local_is_aggressor: bool
		if agg > 0.0001:
			local_is_aggressor = true
		elif agg < -0.0001:
			local_is_aggressor = false
		else:
			local_is_aggressor = skater.collision_tiebreak_id < other.collision_tiebreak_id
		if local_is_aggressor:
			SkaterCollisionRules.resolve(_replay_collision_result,
					my_pos, skater.velocity, skater.weight, my_radius,
					opos, ovel, other.weight, other_radius, transfer,
					kick_on_other, kick_on_local)
			skater.velocity += _replay_collision_result.dvel_a
			skater.global_position += _replay_collision_result.sep_a
			_replay_absorb_contact(other, _replay_collision_result.dvel_a, n, transfer,
					_replay_collision_result.kick_on_a)
		else:
			SkaterCollisionRules.resolve(_replay_collision_result,
					opos, ovel, other.weight, other_radius,
					my_pos, skater.velocity, skater.weight, my_radius,
					transfer, kick_on_local, kick_on_other)
			skater.velocity += _replay_collision_result.dvel_b
			skater.global_position += _replay_collision_result.sep_b
			_replay_absorb_contact(other, _replay_collision_result.dvel_b, n, transfer,
					_replay_collision_result.kick_on_b)


# The stagger and fall of a replayed contact, by the live resolver's own gate
# (Skater._resolve_player_collisions). `n` points from him to `other`.
func _replay_absorb_contact(other: Skater, delta_v: Vector3, n: Vector3, transfer: float,
		drive_kick: float) -> void:
	if delta_v.length_squared() > 0.0001:
		_absorb_hit(delta_v, Skater.backstopped(skater, other, delta_v, -n, transfer,
				drive_kick, _replay_collision_result.closing_speed))


func _tick_frame() -> int:
	return Engine.get_physics_frames() - (_replay_ticks_left if is_replaying else 0)


# How far from the host's instant a client's read of a press partner can land:
# the host gates an input on its tick clock but labels its snapshots with its
# wall clock, which can sit a tick apart, and the two ticks of one rendered
# frame share one wall reading, a tick more.
const PRESS_READ_TIMING_S: float = 2.0 * Constants.TICK_DURATION
# A drawn body this close (edge to edge, m) may be pressed against: the drawn
# remote sits on the render clock, centimetres from its buffered sample.
const _PRESS_NEAR_M: float = 0.5


# A client reads its partner where the host had him at the input's stamp, from
# the buffered sample, in its live step and its replay alike, so both meet the
# host's press the same way. The host's own player reads the bodies themselves.
func _find_press_partner(host_ts: float, out: PressPartner) -> bool:
	if _is_host or not _historical_others_provider.is_valid():
		return super._find_press_partner(host_ts, out)
	if skater.is_ghost or (not is_replaying and not _press_candidate_near()):
		return false
	var my_pos: Vector3 = skater.global_position
	var my_radius: float = skater.collision_radius()
	var others: Array = _historical_others_provider.call(skater, host_ts)
	var best_i: int = -1
	var best_gap: float = INF
	for i: int in others.size():
		var rec: Dictionary = others[i]
		var other: Skater = rec["skater"]
		if other == null or rec["ghost"] or other.is_knocked_down \
				or other.press_cfg == null:
			continue
		var d: Vector3 = (rec["position"] as Vector3) - my_pos
		d.y = 0.0
		var dist: float = d.length()
		if dist < 0.0001:
			continue
		var gap: float = dist - my_radius - other.collision_radius()
		var speed_along: float = (rec["velocity"] as Vector3).dot(d / dist)
		if PressRules.touching(gap, speed_along, PRESS_READ_TIMING_S) and gap < best_gap:
			best_gap = gap
			best_i = i
	if best_i < 0:
		return false
	var best: Dictionary = others[best_i]
	var partner: Skater = best["skater"]
	out.position = best["position"]
	out.velocity = best["velocity"]
	out.radius = partner.collision_radius()
	out.weight = partner.weight
	out.cfg = partner.press_cfg
	out.thrust = partner.press_thrust
	out.hold_decel = partner.press_hold_decel
	out.facing = best["facing"]
	out.intent = best["intent"]
	out.braking = best["brake"]
	out.planted = plants_feet(best["shot_state"])
	out.posture = SkaterMovementRules.posture_of(best["stance"], best["hit"])
	out.stagger = best["stagger"]
	return true


# A client reads the man it fights where the press reads its partner: in the
# snapshot sampled at the input's stamp, never the drawn node.
func _read_fight_partner(host_ts: float) -> void:
	if _is_host or not _historical_others_provider.is_valid():
		super._read_fight_partner(host_ts)
		return
	_fight_partner = null
	if not is_fighting():
		return
	var team: int = skater.get_team_id()
	var best_d2: float = INF
	var others: Array = _historical_others_provider.call(skater, host_ts)
	for rec: Dictionary in others:
		var other: Skater = rec["skater"]
		if other == null or other == skater or other.fight_role != FightRules.Role.FIGHTING \
				or other.get_team_id() == team:
			continue
		var pos: Vector3 = rec["position"]
		var d2: float = pos.distance_squared_to(skater.global_position)
		if d2 < best_d2:
			best_d2 = d2
			_fight_partner = other
			_fight_partner_pos = pos
			_fight_partner_vel = rec["velocity"]


func _press_candidate_near() -> bool:
	var my_pos: Vector3 = skater.global_position
	var my_radius: float = skater.collision_radius()
	for other: Skater in skater.contact_others():
		if other == null or other == skater:
			continue
		var d: Vector3 = other.global_position - my_pos
		d.y = 0.0
		if d.length() - my_radius - other.collision_radius() < _PRESS_NEAR_M:
			return true
	return false


func on_puck_picked_up_network(settle_until_ms: int = 0, feed: Vector2 = Vector2.ZERO) -> void:
	super.on_puck_picked_up_network(settle_until_ms, feed)
	_claim_cooldown = 0.0
	_poke_cooldown = 0.0
	# Reset claim edge state so a drop-then-regrab (or an immediate poke after
	# losing it) re-claims on the next contact instead of waiting out the throttle.
	_was_in_pickup_range = false
	_pickup_claim_floor = 0.0
	_was_in_poke_range = false
	_poke_claim_floor = 0.0


func _update_one_timer_indicator() -> void:
	var state: State = _sm.get_state()
	if state == State.SLAPPER_CHARGE_WITH_PUCK:
		# One-timer window (puck arrived mid-charge): shrink the reticle ring toward
		# the release. A plain carry → slapshot charge has no window, so it keeps
		# only the aim arrow (_update_slapshot_arrow) and shows no reticle.
		if _aiming.one_timer_window_timer > 0.0:
			var full_window: float = one_timer_window_duration + one_timer_window_lag_grace()
			var t: float = clampf(_aiming.one_timer_window_timer / full_window, 0.0, 1.0)
			skater.update_slapper_indicator_window(t)
		else:
			skater.set_slapper_indicator(false)
	elif state == State.SLAPPER_CHARGE_WITHOUT_PUCK:
		var zone_world: Vector3 = skater.get_slapper_zone_global_position()
		var zone_xz := Vector2(zone_world.x, zone_world.z)
		var puck_xz := Vector2(puck.global_position.x, puck.global_position.z)
		# READY is the honest answer to "would a swing landing now connect" — the
		# same test the release runs, so the tell can't promise a shot the swing
		# won't make. Convergence stays a plain distance ramp: it is the ring
		# closing on the puck, not a verdict.
		skater.set_slapper_indicator_ready(one_timer_would_connect())
		skater.update_slapper_indicator_convergence(
				clampf(zone_xz.distance_to(puck_xz) / slapper_zone_radius, 0.0, 1.0))
	else:
		# No slapper aim active — force BOTH HUD elements down. The arrow is
		# normally cleared by _hide_slapshot_hud on every deliberate exit, but a
		# reconcile force-set of shot_state leaves a slapper state without routing
		# through it, stranding the arrow on screen with no reticle. Driving both
		# off from the live state every tick makes the local HUD self-correcting
		# regardless of how the state was left.
		skater.set_slapper_indicator(false)
		skater.set_slapshot_arrow(false)

func _predict_offside() -> void:
	if _is_host:
		return  # Host computes authoritatively in GameManager
	# Only ARCADE uses the per-player offside ghost. OFF disables offsides;
	# NHL handles them via delayed-offside + whistle on the host (no client
	# prediction — the FACEOFF_PREP teleport is the visible feedback).
	if GameManager.get_rule_set() != GameRules.RuleSet.ARCADE:
		return
	_puck_zone.update(puck.global_position.z)
	# has_puck, NOT puck.carrier — puck.carrier is host-only (never set on
	# clients), so reading it here reports false while legally carrying, killing
	# the "carriers are never offside" exemption in local prediction: a
	# body-leading zone entry self-ghosts the carrier.
	var offside: bool = InfractionRules.is_offside(
		skater.global_position.z, _team_id, _puck_zone.in_attacking_zone(_team_id), has_puck)
	# Only predict offside → ghost. Icing ghost comes from server via reconcile.
	if offside and not skater.is_ghost:
		skater.set_ghost(true)
	# If not offside but ghost is set, we don't clear here — could be icing.
	# Server reconcile corrects within one broadcast cycle.
