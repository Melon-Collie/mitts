class_name SkaterStateMachine
extends RefCounted

enum State {
	SKATING_WITHOUT_PUCK,
	SKATING_WITH_PUCK,
	WRISTER_AIM,
	SLAPPER_CHARGE_WITH_PUCK,
	SLAPPER_CHARGE_WITHOUT_PUCK,
	FOLLOW_THROUGH,
	SHOT_BLOCKING,
	ONE_TIMER_RETENTION,
	RELEASE_SNAP,
}
# Append only: replays and the wire carry the value (WorldStateCodec, 4 bits).


# States in which the skater is handling the puck — carrying, aiming a wrister, or
# a slapper wind-up that still holds it (the one-timer SLAPPER_CHARGE_WITHOUT_PUCK
# does NOT). Pure/static so it reads the same on host, client, reconcile replay,
# and the lag-comp claim path (which only has the replicated shot_state, not a live
# carrier reference). Gates the "committed check" split: a carrier can hold the Hit
# button to BRACE but can't DELIVER an offensive check while carrying.
static func state_has_puck(state: int) -> bool:
	return state == State.SKATING_WITH_PUCK \
			or state == State.WRISTER_AIM \
			or state == State.RELEASE_SNAP \
			or state == State.SLAPPER_CHARGE_WITH_PUCK

# States whose body is committed to a shot — a wind-up, a wrister's load, a
# follow-through, a slapshot's downswing — so a hit catches him off balance
# (BodyBalanceRules.Posture.VULNERABLE). Pure, like state_has_puck, so the host,
# the local victim's prediction and the bots read it alike.
static func state_off_balance(state: int) -> bool:
	return state == State.WRISTER_AIM \
			or state == State.RELEASE_SNAP \
			or state == State.SLAPPER_CHARGE_WITH_PUCK \
			or state == State.SLAPPER_CHARGE_WITHOUT_PUCK \
			or state == State.FOLLOW_THROUGH \
			or state == State.ONE_TIMER_RETENTION

# States in which the puck is RIGIDLY PINNED to the carrier's body rather than
# riding a live, sweeping blade — the shot wind-ups plus the slapshot's downswing,
# which keeps the pin while the blade comes down to it. WRISTER_AIM freezes the
# blade at its body-local pose (SkaterIKCoordinator.apply_blade_from_mouse under
# hold_blade, which also carries the smoothed blade along with skater
# translation); SLAPPER_CHARGE_WITH_PUCK pins to a skater-local spot
# (Skater.enter_slapshot_pinning); RELEASE_SNAP drives it down a line already
# settled. Either way there is NO independent puck motion
# left: the puck's world velocity IS the carrier's, and a position-derived puck
# velocity estimate double-counts the body if it's added on top of a carrier lead.
# The one exception is a carried slapshot's set-up, the first fraction of a
# second, while the blade is still bringing the puck to the strike spot; the
# replicated state cannot tell it apart.
#
# Distinct from state_has_puck (which includes ordinary carry, where the blade
# genuinely dangles independently of the body — the motion the puck lead exists
# to catch). Consumed by the goalie's threat tracking; pure/static so it reads
# identically from a replicated shot_state with no live carrier reference.
#
# NOTE this says nothing about the carrier's MOBILITY, which differs sharply
# between the two: the slapper takes no stride or steer and glides on its
# momentum, while the wrister suppresses nothing and stays fully steerable.
# Reads that depend on the shooter's mobility must test for that separately.
static func state_pins_puck(state: int) -> bool:
	return state == State.WRISTER_AIM \
			or state == State.RELEASE_SNAP \
			or state == State.SLAPPER_CHARGE_WITH_PUCK \
			or state == State.ONE_TIMER_RETENTION

# A skater waiting on a feed with the shot already loaded — the one-timer wind-up
# taken before the puck arrives, or the committed swing it becomes. Visible on
# every peer from the replicated shot_state, so it is a read a goalie can make.
static func state_loads_one_timer(state: int) -> bool:
	return state == State.SLAPPER_CHARGE_WITHOUT_PUCK \
			or state == State.ONE_TIMER_RETENTION

# A shot or pass whose aim is being chosen or has just been committed: the
# wrister's charge, the carried slapper's wind-up, and a slapshot's downswing. The
# puckless one-timer wind-up is not one — it is still waiting on the feed.
static func state_aims_shot(state: int) -> bool:
	return state == State.WRISTER_AIM \
			or state == State.RELEASE_SNAP \
			or state == State.SLAPPER_CHARGE_WITH_PUCK \
			or state == State.ONE_TIMER_RETENTION

# Controller operations injected at setup. All methods that need @export params
# or actor/puck references stay on SkaterController and are wired as Callables
# so the state machine only owns transition logic.
class Callbacks:
	# Blade / IK
	var apply_blade_from_mouse: Callable          # (input: InputState, delta: float)
	var apply_wrister_aim_blade: Callable         # (input: InputState, delta: float) — holds the blade at the shot origin while the torso coils
	var apply_slapper_blade_position: Callable    # ()
	var apply_slapper_setup: Callable             # (input: InputState, delta: float) — the blade takes the puck to the strike spot
	var update_slapper_aim: Callable              # (input: InputState) — the aim, live until the swing commits
	var apply_block_blade_position: Callable      # ()
	var apply_wrister_follow_through: Callable    # ()
	var apply_slapper_follow_through: Callable    # ()
	# State entry
	var enter_shot_block: Callable                # ()
	var enter_slapper_charge: Callable            # (input: InputState)
	var cancel_slapper: Callable                  # (input: InputState) — call a slapshot off: the stick comes back down
	var transition_to_skating: Callable           # ()
	# Shot releases
	var release_wrister: Callable                 # (input: InputState)
	var fire_quick_pass: Callable                 # (input: InputState)
	var step_release_snap: Callable               # (delta: float) — a committed wrister or quick pass on its way to leaving
	# A slapshot's downswing: the swing commits, the blade comes down, THEN the shot
	# leaves. `enter` times the swing; `track` stops a feed that beats the blade
	# there; `release` fires the carried shot or the one-timer at contact and
	# returns { fired: bool, direction: Vector3, follow_through_duration: float,
	# follow_through_left: float }, the finish's length and what is left of it.
	var enter_one_timer_retention: Callable       # (input: InputState)
	var track_one_timer_feed: Callable            # (input: InputState, delta: float)
	var release_retained_one_timer: Callable      # (input: InputState) -> Dictionary
	# Per-frame updates that need @export params from SkaterController
	var update_wrister_charge: Callable           # (input: InputState)
	var update_slapper_charge: Callable           # (delta: float)
	var apply_block_movement: Callable            # (input: InputState, delta: float)

# ── Owned state (moved from SkaterController) ─────────────────────────────────
var _state: State = State.SKATING_WITHOUT_PUCK
# No underscore: LocalController accesses these directly in reconcile().
var follow_through_timer: float = 0.0
var follow_through_is_slapper: bool = false
# Total the timer started from (normalizes follow-through progress — durations
# differ per shot type) and the amplitude scale of this follow-through (set at
# release: wrister by charge, quick pass fixed low, slapper full). Saved and
# restored through reconcile in LocalController alongside the timer.
var follow_through_duration_total: float = 0.25
var follow_through_power: float = 1.0
# The loft a wrister or a pass left with, 0 (along the ice) to 1 (the high
# rung): its finish is as high as the shot. Latched at release and restored
# through reconcile with the rest.
var follow_through_loft: float = 0.0
var shot_dir: Vector3 = Vector3.ZERO
# World XZ lines a wrist shot's finish turns the hips and swings the stick
# along: as far round onto shot_dir as the torso drove it. ZERO is shot_dir.
var finish_facing_dir: Vector3 = Vector3.ZERO
var finish_stick_dir: Vector3 = Vector3.ZERO
var locked_slapper_dir: Vector2 = Vector2.ZERO
# The wrister or quick pass committed but still on the blade. Saved and restored
# through reconcile, as the timers are.
var snap := ReleaseSnap.new()

var _cb: Callbacks
var _aiming: SkaterAimingBehavior

# ── Setup ─────────────────────────────────────────────────────────────────────

func setup(callbacks: Callbacks, aiming: SkaterAimingBehavior) -> void:
	_cb = callbacks
	_aiming = aiming

# ── State accessors ───────────────────────────────────────────────────────────

func get_state() -> State:
	return _state

func aim_finish(shot: Vector3, facing_line: Vector3 = Vector3.ZERO,
		stick_line: Vector3 = Vector3.ZERO) -> void:
	shot_dir = shot
	finish_facing_dir = facing_line
	finish_stick_dir = stick_line


func set_state(s: State) -> void:
	_state = s

# ── Dispatch ─────────────────────────────────────────────────────────────────

func dispatch(skater: Skater, input: InputState, delta: float, has_puck: bool, is_movement_locked: bool) -> void:
	match _state:
		State.SKATING_WITHOUT_PUCK:
			_state_skating_without_puck(skater, input, delta, has_puck, is_movement_locked)
		State.SKATING_WITH_PUCK:
			_state_skating_with_puck(skater, input, delta, has_puck, is_movement_locked)
		State.WRISTER_AIM:
			_state_wrister_aim(skater, input, delta, has_puck, is_movement_locked)
		State.SLAPPER_CHARGE_WITH_PUCK:
			_state_slapper_charge_with_puck(skater, input, delta, has_puck, is_movement_locked)
		State.SLAPPER_CHARGE_WITHOUT_PUCK:
			_state_slapper_charge_without_puck(skater, input, delta, has_puck, is_movement_locked)
		# The shot is committed: no input is read until it has left.
		State.RELEASE_SNAP:
			_cb.step_release_snap.call(delta)
		State.FOLLOW_THROUGH:
			_state_follow_through(skater, input, delta, has_puck, is_movement_locked)
		State.SHOT_BLOCKING:
			_state_shot_blocking(skater, input, delta, has_puck, is_movement_locked)
		State.ONE_TIMER_RETENTION:
			_state_one_timer_retention(skater, input, delta, has_puck, is_movement_locked)

# ── State handlers ────────────────────────────────────────────────────────────

func _state_skating_without_puck(_skater: Skater, input: InputState, delta: float, _has_puck: bool, _is_movement_locked: bool) -> void:
	if input.block_held:
		_cb.enter_shot_block.call()
		return
	_cb.apply_blade_from_mouse.call(input, delta)
	if input.shoot_pressed:
		_state = State.WRISTER_AIM
		aim_finish(Vector3.ZERO)
	if input.slap_pressed:
		_cb.enter_slapper_charge.call(input)


func _state_skating_with_puck(skater: Skater, input: InputState, delta: float, _has_puck: bool, _is_movement_locked: bool) -> void:
	_cb.apply_blade_from_mouse.call(input, delta)
	# Quick pass: dedicated button, no aim state. Checked
	# before the wrister so the blade target computed above is this tick's, and
	# returns so a same-tick shoot/slap press can't stack on top.
	if input.quick_pass_pressed:
		_cb.fire_quick_pass.call(input)
		return
	if input.shoot_pressed:
		_enter_wrister_aim(skater, input)
	if input.slap_pressed:
		_cb.enter_slapper_charge.call(input)


func _state_wrister_aim(_skater: Skater, input: InputState, delta: float, _has_puck: bool, _is_movement_locked: bool) -> void:
	# The OTHER shot button cancels: tap the slapper (RMB) to bail a wrister
	# charge back to carry without firing. The slap_pressed edge is consumed here,
	# so returning to carry this tick can't stack into a slapper charge next tick.
	if input.slap_pressed:
		_cb.transition_to_skating.call()
		return
	# Holds the blade frozen at the shot origin (the puck sits still where the shot
	# fires from) while the torso coils toward the cursor.
	_cb.apply_wrister_aim_blade.call(input, delta)
	_cb.update_wrister_charge.call(input)
	if not input.shoot_held:
		_cb.release_wrister.call(input)


func _state_slapper_charge_with_puck(_skater: Skater, input: InputState, delta: float, _has_puck: bool, _is_movement_locked: bool) -> void:
	# The OTHER shot button cancels: tap the wrister (LMB) to bail the slapper
	# wind-up back to carry. Block is the shot-block stance and cancels nothing.
	if input.shoot_pressed:
		_cancel_slapper_internal(input)
		return

	# Set-up: the blade is still taking the puck to the strike spot and the
	# charge has not started. Letting go before it is set is no shot at all.
	if not _aiming.slapper_setup_done:
		if not input.slap_held:
			_cancel_slapper_internal(input)
			return
		_cb.update_slapper_aim.call(input)
		_cb.apply_slapper_setup.call(input, delta)
		return

	# One-timer window: puck arrived mid-charge. Player must release before
	# the window expires or the shot is cancelled (they keep the puck).
	if _aiming.one_timer_window_timer > 0.0:
		_aiming.tick_one_timer_window(delta)
		if _aiming.one_timer_window_timer <= 0.0:
			# Window expired — cancel slapper, keep puck in carry state.
			_cancel_slapper_internal(input)
			return
		if not input.slap_held:
			_commit_slap_swing(input)
			return

	_cb.update_slapper_aim.call(input)
	_cb.update_slapper_charge.call(delta)
	_cb.apply_slapper_blade_position.call()

	if not input.slap_held:
		_commit_slap_swing(input)


func _state_slapper_charge_without_puck(_skater: Skater, input: InputState, delta: float, _has_puck: bool, _is_movement_locked: bool) -> void:
	# The OTHER shot button cancels: tap the wrister (LMB) to bail a one-timer
	# wind-up back to carry.
	if input.shoot_pressed:
		_cancel_slapper_internal(input)
		return

	_cb.update_slapper_aim.call(input)
	_cb.update_slapper_charge.call(delta)
	_cb.apply_slapper_blade_position.call()

	if not input.slap_held:
		_commit_slap_swing(input)


# Letting go commits the swing, but the puck does NOT leave yet — the blade has
# to travel down to it. The shot itself runs as it lands
# (_state_one_timer_retention).
func _commit_slap_swing(input: InputState) -> void:
	_cb.enter_one_timer_retention.call(input)
	_state = State.ONE_TIMER_RETENTION


# Every slapshot's downswing, the carried one's and the one-timer's. The swing is already committed — no input is read
# here, not even a cancel — so the ONLY exit is the shot (or its whiff) on the
# tick the blade lands. The pose is the finish's own downswing
# (SkaterController.slap_finish_t), so the finish carries straight on from it.
func _state_one_timer_retention(_skater: Skater, input: InputState, delta: float, _has_puck: bool, _is_movement_locked: bool) -> void:
	_cb.track_one_timer_feed.call(input, delta)
	_aiming.tick_one_timer_retention(delta)
	if _aiming.one_timer_retention_timer > 0.0:
		_cb.apply_slapper_follow_through.call()
		return
	var result: Dictionary = _cb.release_retained_one_timer.call(input)
	# A whiff plays the full finish through empty air: the pose falls back to
	# locked_slapper_dir.
	aim_finish(result.direction if result.get("fired", false) else Vector3.ZERO)
	follow_through_is_slapper = true
	_state = State.FOLLOW_THROUGH
	follow_through_duration_total = result.get("follow_through_duration", 0.5)
	follow_through_timer = result.get("follow_through_left", follow_through_duration_total)
	_cb.apply_slapper_follow_through.call()
	follow_through_timer -= delta


func _state_follow_through(_skater: Skater, _input: InputState, delta: float, _has_puck: bool, _is_movement_locked: bool) -> void:
	if follow_through_is_slapper:
		_cb.apply_slapper_follow_through.call()
	else:
		_cb.apply_wrister_follow_through.call()
	follow_through_timer -= delta
	if follow_through_timer <= 0.0:
		_cb.transition_to_skating.call()


func _state_shot_blocking(skater: Skater, input: InputState, delta: float, _has_puck: bool, is_movement_locked: bool) -> void:
	if not input.block_held or is_movement_locked:
		skater.set_block_stance(false)
		_cb.transition_to_skating.call()
		return
	_cb.apply_block_movement.call(input, delta)
	_cb.apply_block_blade_position.call()

# ── Internal helpers ──────────────────────────────────────────────────────────

func _enter_wrister_aim(skater: Skater, input: InputState) -> void:
	_state = State.WRISTER_AIM
	aim_finish(Vector3.ZERO)
	# Seed the cursor (screen-space) baseline the speed EMA differences against,
	# so the first tick after press reads zero speed rather than a jump.
	var intent_pos := Vector3(input.mouse_screen_pos.x, 0.0, input.mouse_screen_pos.y)
	# Pin the aim ORIGIN at stroke start (the puck's on-blade contact point, where
	# the shot will fire from) for the positional-aim wrister — see
	# SkaterAimingBehavior.wrister_origin_world. Anchoring here, before the blade
	# addresses and the torso coils, keeps origin→cursor off the swinging blade.
	var origin_world: Vector3 = skater.get_blade_contact_global()
	# Skater position at the pin (XZ): what the frozen puck rides along from
	# (WristerLoad).
	var origin_skater_pos: Vector3 = skater.global_position
	origin_skater_pos.y = 0.0
	_aiming.reset_wrister(intent_pos, origin_world, origin_skater_pos)


func _cancel_slapper_internal(input: InputState) -> void:
	_cb.cancel_slapper.call(input)
