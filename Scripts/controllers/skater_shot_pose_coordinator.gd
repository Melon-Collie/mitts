class_name SkaterShotPoseCoordinator
extends RefCounted

# Owns the blade and top-hand pose during shot states: the slapper wind-up
# (charge with or without puck) and the post-release follow-through for both
# wrister and slapper. The aim/IK flow in SkaterIKCoordinator is bypassed for
# these states because the blade pose is choreographed, not player-aimed.
#
# All clamp helpers (net exclusion, goalie body / butterfly) and the small
# geometry utilities (blade_y_local, solve_stick_length) live on SkaterIKCoordinator
# because they are also used by the per-tick IK pipeline.

const State = SkaterStateMachine.State

# Every pose in this file is AUTHORED — hand and blade placed from tunables
# rather than solved against each other — so nothing in the placement keeps them
# a stick-length apart, and the rendered shaft is exactly that distance
# (Skater.update_stick_mesh). The slapper finish drew 2.00 m of a 1.30 m stick at
# its peak with nothing in the way, and any obstacle clamp added its whole
# correction on top. So every pose here runs through `_ik.rigid_stick` twice:
# once on what it authored, once on what the clamps left. Where length has to
# come off, it comes off the REACH — see TopHandIK.enforce_rigid_stick.

# ── References ────────────────────────────────────────────────────────────────
var _skater: Skater = null
var _sm: SkaterStateMachine = null
var _aiming: SkaterAimingBehavior = null
var _ik: SkaterIKCoordinator = null
var _controller: SkaterController = null

func setup(skater: Skater, sm: SkaterStateMachine, aiming: SkaterAimingBehavior,
		ik: SkaterIKCoordinator, controller: SkaterController) -> void:
	_skater = skater
	_sm = sm
	_aiming = aiming
	_ik = ik
	_controller = controller


# ── Slapper Charge Pose ───────────────────────────────────────────────────────
# Authored, not aimed: the blade starts on the ice where the puck is struck
# (_contact_local) and rises to the wind-up apex out on the stick side
# (slapper_wind_up_blade_x/z, height slapper_wind_up_height) as the charge
# fills, while the top hand comes up and across the chest. The pose is the
# charge gauge, so it fills over the full charge time.
func apply_slapper_blade_position() -> void:
	var blade_side_sign: float = -1.0 if _skater.is_left_handed else 1.0
	var wind_up_t: float = _controller.slapper_wind_up_t()
	# Full-charge tell: a small quiver at the apex (see slapper_full_quiver_m).
	# Phase runs off the charge timer past max — deterministic through reconcile
	# replay; remotes see it through the replicated hand/blade wire state like
	# the rest of the pose.
	var quiver: float = 0.0
	if wind_up_t >= 1.0:
		quiver = sin(_controller.slapper_overcharge_seconds()
				* TAU * _controller.slapper_full_quiver_hz) * _controller.slapper_full_quiver_m
	var pos: Vector3 = _wind_up_blade(wind_up_t)
	pos.y += quiver
	var hand_pos: Vector3 = _wind_up_hand(wind_up_t)
	hand_pos.y += quiver * 0.5
	var rigid: TopHandIK.Result = _ik.rigid_stick(hand_pos, pos, blade_side_sign)
	hand_pos = rigid.hand
	pos = _skater.clamp_blade_to_walls(rigid.blade)
	var blade_world: Vector3 = _skater.upper_body_to_global(pos)
	var clamped_heel: Vector3 = blade_world + _ik.resolve_blade_against_goalies(blade_world,
			_skater.upper_body_to_global(hand_pos))
	clamped_heel += _ik.resolve_blade_against_net(clamped_heel).offset
	if clamped_heel != blade_world:
		pos = _skater.upper_body_to_local(clamped_heel)
	rigid = _ik.rigid_stick(hand_pos, pos, blade_side_sign)
	_skater.set_top_hand_position(rigid.hand)
	_skater.set_blade_position(rigid.blade)


# Where the blade meets the puck, upper-body-local, on the ice: the pinned puck
# while there is one, where a committed one-timer is to meet its feed, else the
# strike spot. All are fixed in the hips' frame, so this turns against the
# shoulders as they coil.
func _contact_local() -> Vector3:
	var spot: Vector2 = _controller.slapper_strike_local()
	if _skater.is_slapshot_pinning():
		spot = _skater.slapshot_pin_local()
	elif _aiming.one_timer_contact_local.is_finite():
		spot = _aiming.one_timer_contact_local
	var local: Vector3 = _skater.upper_body_to_local(_skater.to_global(Vector3(spot.x, 0.0, spot.y)))
	local.y = _ik.blade_y_lean_corrected(local.x, local.z)
	return local


# The blade `wind_up_t` (0..1) of the way through the backswing: the XZ eases
# out front-loaded (sqrt, matching the torso coil) and the height climbs with
# the raw charge, so the swing snaps into motion and creeps to its apex at max.
func _wind_up_blade(wind_up_t: float) -> Vector3:
	var blade_side_sign: float = -1.0 if _skater.is_left_handed else 1.0
	var eased: float = sqrt(wind_up_t)
	var contact: Vector3 = _contact_local()
	var shoulder: Vector3 = _drawn_shoulder()
	var apex := Vector3(
			shoulder.x + blade_side_sign * _controller.slapper_wind_up_blade_x,
			_controller.slapper_wind_up_height,
			shoulder.z + _controller.slapper_wind_up_blade_z)
	return Vector3(
			lerpf(contact.x, apex.x, eased),
			lerpf(contact.y, apex.y, wind_up_t),
			lerpf(contact.z, apex.z, eased))


func _wind_up_hand(wind_up_t: float) -> Vector3:
	var blade_side_sign: float = -1.0 if _skater.is_left_handed else 1.0
	var eased: float = sqrt(wind_up_t)
	var shoulder: Vector3 = _drawn_shoulder()
	return Vector3(
			shoulder.x + blade_side_sign * _controller.slapper_wind_up_hand_inward * eased,
			_rest_hand_y(shoulder) + _controller.slapper_wind_up_hand_up * eased,
			shoulder.z + (_controller.slapper_wind_up_hand_back
				- _controller.slapper_wind_up_hand_forward) * eased)


# The top shoulder the body is drawn with this tick (UpperBody's frame): the
# solve's, under what the hold's ease still has of the ready fold. The poses
# here take the stick from a chest folded over it, and the fold eases off
# after; a hand placed off the marker lies behind the shoulder it hangs from
# until it has.
func _drawn_shoulder() -> Vector3:
	return CarryPostureRules.folded_shoulder(_ik.arm_shoulder(), _ik.ready_fold())


# The height the top hand hangs at below `shoulder` with the arm at rest.
func _rest_hand_y(shoulder: Vector3) -> float:
	return shoulder.y - (_skater.shoulder.position.y - _controller.hand_rest_y)

# ── Shot-Block Pose ───────────────────────────────────────────────────────────
# Choreographed "stick down" block: the blade lies flat on the ice extended
# forward (toward the shooter the stance snapped to on entry) and slightly to
# the stick side, with the top hand dropped low and pushed forward so the shaft
# lies across the lane. Authored in upper-body-local space like the slapper
# pose; the torso stays yaw-locked at the snapped facing for the duration
# (SkaterPoseCoordinator's block branch only pitches the chest over the knees
# — blade_y_lean_corrected re-lands the blade on the ice under that pitch), so
# the pose holds steady relative to the snapped facing.
func apply_block_blade_position() -> void:
	var blade_side_sign: float = -1.0 if _skater.is_left_handed else 1.0
	var blade_x: float = _skater.shoulder.position.x + blade_side_sign * _controller.block_blade_x
	var blade_z: float = _skater.shoulder.position.z - _controller.block_blade_reach
	var blade_y: float = _ik.blade_y_lean_corrected(blade_x, blade_z)
	var blade_local := Vector3(blade_x, blade_y, blade_z)
	var hand_pos := Vector3(
			_skater.shoulder.position.x + blade_side_sign * _controller.block_hand_x,
			_controller.block_hand_y,
			_skater.shoulder.position.z - _controller.block_hand_forward)
	var rigid: TopHandIK.Result = _ik.rigid_stick(hand_pos, blade_local, blade_side_sign)
	hand_pos = rigid.hand
	blade_local = _skater.clamp_blade_to_walls(rigid.blade)
	rigid = _ik.rigid_stick(hand_pos, blade_local, blade_side_sign)
	_skater.set_top_hand_position(rigid.hand)
	_skater.set_blade_position(rigid.blade)

# Seconds the celebration's raised stick eases in and back out over: the shaft
# swings ~150° on a 1.4 m lever, and quicker than this its tip's turn alone
# outruns the body's smoothness bounds (test_body_stays_smooth.gd).
const CELEBRATION_EASE_S: float = 0.4

# ── Goal Celebration Pose ─────────────────────────────────────────────────────
# Cosmetic raised-stick celebration for the scorer: the top arm thrown up near
# full extension with the stick held up its full length, leaning out off the
# helmet, and the free hand pumping a fist on the hops the knees bounce. The
# pose authors the HAND and derives the blade one solve_stick_length() along
# the shaft's bearing; through the ease both the hand and that bearing blend
# from the stick the tick placed, and the span from its length, so the stick
# never draws short. Applied AFTER the tick's normal hand/blade placement, on
# the machine that simulates the scorer, and rides the hand/blade wire state to
# everyone else. `elapsed` and `left` are seconds into and remaining of the
# window.
func apply_celebration_pose(elapsed: float, left: float) -> void:
	var blade_side_sign: float = -1.0 if _skater.is_left_handed else 1.0
	var ramp: float = celebration_ramp(elapsed, left)
	var pump: float = _controller.celebration_pump()
	var arm: float = _skater.upper_arm_length + _skater.forearm_length
	var top_side: float = signf(_skater.shoulder.position.x)
	var bearing: Vector3 = _controller.celebration_hand_bearing
	var raised_hand: Vector3 = _ik.arm_shoulder() \
			+ Vector3(bearing.x * top_side, bearing.y, bearing.z).normalized() * arm \
			* (_controller.celebration_hand_reach - _controller.celebration_hand_pump * pump)
	bearing = _controller.celebration_stick_bearing
	var raised_shaft: Vector3 = Vector3(bearing.x * top_side, bearing.y, bearing.z).normalized()

	var hand_from: Vector3 = _skater.get_top_hand_position()
	var shaft_from: Vector3 = _skater.get_blade_position() - hand_from
	var span_from: float = shaft_from.length()
	# Slerped, so the shaft turns at an even rate: a lerp between bearings this
	# far apart all but vanishes midway and whips the stick through it.
	var shaft: Vector3 = raised_shaft
	if span_from > 0.001:
		shaft = (shaft_from / span_from).slerp(raised_shaft, ramp)
	var hand_pos: Vector3 = hand_from.lerp(raised_hand, ramp)
	var blade_pos: Vector3 = hand_pos + shaft * lerpf(span_from, _ik.solve_stick_length(), ramp)
	# The rigid pass is inert while the stick is held at its own length; a board
	# clamp that moves the blade is what it answers, by sliding the hand.
	var rigid: TopHandIK.Result = _ik.rigid_stick(hand_pos, blade_pos, blade_side_sign)
	hand_pos = rigid.hand
	blade_pos = _skater.clamp_blade_to_walls(rigid.blade)
	rigid = _ik.rigid_stick(hand_pos, blade_pos, blade_side_sign)
	_skater.set_top_hand_position(rigid.hand)
	_skater.set_blade_position(rigid.blade)
	# Off hand: punched up as the knees drive out of each hop, taken from the
	# shaft by the same ramp (SkaterIKCoordinator.update_bottom_hand).
	var bottom_side: float = signf(_skater.bottom_shoulder.position.x)
	bearing = _controller.celebration_fist_bearing
	_ik.hold_free_hand(_skater.bottom_shoulder.position
			+ Vector3(bearing.x * bottom_side, bearing.y, bearing.z).normalized() * arm
			* lerpf(_controller.celebration_fist_reach_high,
					_controller.celebration_fist_reach_low, pump), ramp)


# 0..1 ease with no step in its rate or its acceleration at either end.
# How much of the celebration's pose is on, `elapsed` into its window with
# `left` to go.
static func celebration_ramp(elapsed: float, left: float) -> float:
	return _smootherstep(elapsed / CELEBRATION_EASE_S) * _smootherstep(left / CELEBRATION_EASE_S)


static func _smootherstep(x: float) -> float:
	var t: float = clampf(x, 0.0, 1.0)
	return t * t * t * (t * (t * 6.0 - 15.0) + 10.0)


# ── Release Snap ──────────────────────────────────────────────────────────────
# The blade driven down the shot line from where the commit found it, flat on
# the ice with the puck still on it, the hand reaching out behind it.
func apply_release_snap() -> void:
	var at: Vector3 = _skater.global_position
	var snap: ReleaseSnap = _sm.snap
	var blade: Vector3 = at + snap.blade_from + snap.travel(at, _controller.release_snap_push_m)
	var hand: Vector3 = at + snap.hand_from + snap.travel(at,
			_controller.release_snap_push_m * _controller.release_snap_hand_share)
	var stick: float = snap.hand_from.distance_to(snap.blade_from)
	var out := Vector2(blade.x - hand.x, blade.z - hand.z)
	hand.y = blade.y + sqrt(maxf(stick * stick - out.length_squared(), 0.0))
	_place_finish(_skater.upper_body_to_local(hand), _skater.upper_body_to_local(blade),
			-1.0 if _skater.is_left_handed else 1.0)


# ── Wrister Follow-Through ────────────────────────────────────────────────────
# The release swing continued: the blade sweeps from wherever the release left
# it onto the shot line while the stick carries FORWARD along that line and
# climbs to a high finish pointed at the target, then settles back to the ice
# by the end of the timer (a clean handoff to the aim IK). The forward carry
# (wrister_follow_through_reach) is what makes the finish read as the player
# reaching THROUGH the shot rather than the blade bobbing up and down over the
# release spot — a genuine continuation, not a canned pump. Reach and heights
# ride finish_envelope, scaled by follow_through_power so a full-charge wrister
# finishes extended and high while a snap pass barely flicks. The blade stays a rigid stick_length
# from the top hand (the horizontal reach re-solves as the blade climbs), so
# the finish reads as the stick swinging up about the hands rather than the
# shaft stretching.
func apply_wrister_follow_through() -> void:
	var total: float = maxf(_sm.follow_through_duration_total, 0.001)
	var t: float = clampf(1.0 - _sm.follow_through_timer / total, 0.0, 1.0)
	# Aim axis (world XZ): the shot line, eased back to the LIVE cursor over the
	# tail (follow_through_return_frac) so the finish hands off to blade-tracking
	# without a re-rotate. Whiffed releases (shot_dir zero) return ZERO here.
	var cursor_dir: Vector3 = _controller._current_aim_world - _skater.global_position
	var aim_world: Vector3 = ShotMechanics.follow_through_aim(
			_sm.shot_dir, cursor_dir, t, _controller.follow_through_return_frac)
	var stick_line: Vector3 = _sm.finish_stick_dir
	if stick_line.length_squared() <= 0.0001:
		stick_line = _sm.shot_dir
	var stick_world: Vector3 = ShotMechanics.follow_through_aim(
			stick_line, cursor_dir, t, _controller.follow_through_return_frac)
	_apply_wrister_whip(t, aim_world, stick_world)

# Blade whip for the frozen wrister (coil → instant release → blade replays the
# shot), posed in the arm's level frame, the hold's own (StickHoldRules): below
# the shoulder is below it and the ice is flat however the body leans, so a
# finish at speed has the shape of one standing. The hand goes from the hold's
# pocket out along the shot line and up, and the blade is one stick-length
# beyond it along `stick_world`, the finish line
# (SkaterStateMachine.finish_stick_dir): the shot line when the torso drove the
# shot, where the puck sat when only the arms pushed it. So a loaded shot's blade
# extends along the shot vector FROM THE BODY — never radially outward — and an
# unloaded one pushes the stick through the puck rather than swinging it round
# the body. The aim points straight down the shot line from t=0 (no coiled-back
# sweep) and the reach rides an attack-hold-release envelope, so the blade
# SNAPS to the extended finish, HOLDS it, then comes back down to the ice with
# the hand in its pocket, which is where the tracked stick takes it from.
func _apply_wrister_whip(t: float, aim_world: Vector3, stick_world: Vector3) -> void:
	var env: float = whip_envelope(t, _sm.follow_through_duration_total,
			_controller.whip_attack_time, _controller.wrister_whip_release_frac) \
			* _sm.follow_through_power
	var axis: Vector3 = aim_world
	if axis.length_squared() < 0.0001:
		axis = -_skater.global_transform.basis.z  # whiff: skate-forward, never radial
		axis.y = 0.0
	var lean: Vector3 = _skater.upper_body.rotation
	var tilt: Basis = Basis.from_euler(Vector3(lean.x, 0.0, lean.z))
	var level_basis: Basis = _skater.upper_body.global_transform.basis * tilt.transposed()
	var shot_dir: Vector3 = ShotMechanics.whip_local_dir(axis, level_basis)
	if shot_dir.length_squared() < 0.0001:
		return
	var stick_dir: Vector3 = ShotMechanics.whip_local_dir(stick_world, level_basis)
	if stick_dir.length_squared() < 0.0001:
		stick_dir = shot_dir
	var blade_side_sign: float = -1.0 if _skater.is_left_handed else 1.0
	var shoulder: Vector3 = tilt * _drawn_shoulder()
	var home: Vector2 = SkaterIKCoordinator.HOLD_HOME_OF_ARM \
			* (_skater.upper_arm_length + _skater.forearm_length)
	var pocket := Vector3(signf(_skater.shoulder.position.x) * home.x, 0.0, -home.y)
	var hand: Vector3 = shoulder + pocket.lerp(
			shot_dir * _controller.wrister_follow_through_reach, env)
	var height: float = env * lerpf(_controller.wrister_follow_through_flat_share, 1.0,
			_sm.follow_through_loft)
	hand.y = _rest_hand_y(shoulder) + height * _controller.wrister_follow_through_hand_y
	var blade_y: float = _ik.blade_y_local() \
			+ height * _controller.wrister_follow_through_blade_lift
	var drop: float = hand.y - blade_y
	var stick: float = _ik.solve_stick_length()
	var blade: Vector3 = hand + stick_dir * sqrt(maxf(stick * stick - drop * drop, 0.0001))
	blade.y = blade_y
	var both: Vector3 = _ik.drawn_in_to_both_hands(hand, blade)
	_place_finish(tilt.transposed() * (hand + both), tilt.transposed() * (blade + both),
			blade_side_sign)

# ── Slapper Follow-Through ────────────────────────────────────────────────────
# A real swing in two phases. Downswing (the first slapper_downswing_time of
# the timer): the blade falls from wherever the wind-up
# actually left it — re-derived from the charge timer so an early release
# starts from the half-coiled pose instead of popping to full wind-up — down to
# the contact point, accelerating like a swing under gravity, hands riding down
# from the wind-up grip. Finish (the rest): the blade releases through contact,
# arcs out along the shot line and up into a high finish, hands rising with it,
# then settles back to the ice by the end of the timer for a clean handoff to
# the aim IK. The shot line is re-derived body-local each frame so the finish
# stays on target while the torso rotates through the swing.
func apply_slapper_follow_through() -> void:
	var total: float = _controller.slap_finish_total()
	var t: float = _controller.slap_finish_t()
	var blade_side_sign: float = -1.0 if _skater.is_left_handed else 1.0
	# Whiffed swings (shot never fired) follow the direction locked at charge.
	var dir_world: Vector3 = _sm.shot_dir
	if dir_world.length_squared() <= 0.0001:
		dir_world = Vector3(_sm.locked_slapper_dir.x, 0.0, _sm.locked_slapper_dir.y)
	# Shot line in the upper-body frame — the SAME primitive the wrister whip uses,
	# so both shots' finishes stay on the shot vector as the torso rotates through.
	var dir_local: Vector3 = ShotMechanics.whip_local_dir(
			dir_world, _skater.upper_body.global_transform.basis)
	if dir_local.length_squared() < 0.0001:
		dir_local = Vector3.FORWARD
	var contact: Vector3 = _contact_local()
	var shoulder: Vector3 = _drawn_shoulder()
	var hand_pos := Vector3(shoulder.x, _rest_hand_y(shoulder), shoulder.z)
	var blade_pos: Vector3
	var cf: float = _controller.slap_contact_t(total)
	if t < cf:
		# Downswing: quadratic ease-in — the blade accelerates into the ice from
		# wherever the wind-up was at release (an early release starts from the
		# half-coiled pose; the apex quiver is skipped — a ±2 cm start offset is
		# invisible in the downswing).
		var u: float = t / cf
		u *= u
		var wind_up_t: float = _controller.slapper_wind_up_t()
		blade_pos = _wind_up_blade(wind_up_t).lerp(contact, u)
		hand_pos = _wind_up_hand(wind_up_t).lerp(hand_pos, u)
	else:
		# Finish: out along the shot line and up into the high finish, held,
		# then settled — the wrister's envelope over what is left of the timer.
		var v: float = (t - cf) / (1.0 - cf)
		var env: float = finish_envelope(v, total * (1.0 - cf),
				_controller.whip_attack_time, _controller.wrister_whip_release_frac) \
				* _sm.follow_through_power
		var reach: float = env * _controller.slapper_follow_through_arc_dist
		blade_pos = contact + dir_local * reach
		blade_pos.y = _ik.blade_y_lean_corrected(blade_pos.x, blade_pos.z) \
				+ env * _controller.slapper_follow_through_height
		hand_pos.y += env * _controller.slapper_follow_through_hand_y
		var hand_follow: float = reach * _controller.slapper_follow_through_hand_follow
		hand_pos.x += dir_local.x * hand_follow
		hand_pos.z += dir_local.z * hand_follow
	_place_finish(hand_pos, blade_pos, blade_side_sign)


# Attack-hold-release, 0..1 at `t` (0..1 through a finish `span` seconds long):
# out over `attack_s` seconds, HELD, then relaxed over the last `release_frac`
# of the span. Never a symmetric bell: it eases the stick out and straight
# back, never commits to the finish, and reads as delayed. The attack is
# seconds, not a share, so a longer finish holds longer rather than snapping
# slower, and eased at both ends, so the motion starts rather than appears.
static func finish_envelope(t: float, span: float, attack_s: float, release_frac: float) -> float:
	var attack: float = smoothstep(0.0, maxf(attack_s, 0.001), t * span)
	return attack * _finish_release(t, release_frac)


# finish_envelope for a pose the bridge eases in (SkaterPoseBridge): it leaves
# at full speed and eases into the hold, as a stick let go of a shot does.
# Eased in as well, it spends the bridge's ticks going nowhere and the rest
# stopping dead.
static func whip_envelope(t: float, span: float, attack_s: float, release_frac: float) -> float:
	var left: float = 1.0 - clampf(t * span / maxf(attack_s, 0.001), 0.0, 1.0)
	return (1.0 - left * left) * _finish_release(t, release_frac)


static func _finish_release(t: float, release_frac: float) -> float:
	return 1.0 - smoothstep(1.0 - clampf(release_frac, 0.0, 1.0), 1.0, t)


# ── The finish, shared ────────────────────────────────────────────────────────
# Both finishes end here: make the pose rigid, run it past the boards and the
# net, make it rigid again. They differ in how they GET here — the wrister's is a
# whip from the hands out along the shot line (rigid by construction, so the
# first pass is inert), the slapper's a swing whose blade arcs from the contact
# point and is NOT rigid — ungoverned it draws 2.00 m of a 1.30 m stick at the
# peak of the finish, so the arc has to cost the reach it cannot afford.
#
# The clamps sit BETWEEN the two passes on purpose. Correcting first means the
# boards and the net see the pose the body can actually hold, rather than one
# reaching through them; correcting again after means a clamp that moves the
# blade cannot buy its correction in stick length.
func _place_finish(hand_pos: Vector3, blade_pos: Vector3, blade_side_sign: float) -> void:
	var rigid: TopHandIK.Result = _ik.rigid_stick(hand_pos, blade_pos, blade_side_sign)
	var hand: Vector3 = rigid.hand
	var blade: Vector3 = _skater.clamp_blade_to_walls(rigid.blade)
	var heel: Vector3 = _skater.upper_body_to_global(blade)
	var offset: Vector3 = _ik.resolve_blade_against_net(heel).offset
	if offset != Vector3.ZERO:
		blade = _skater.upper_body_to_local(heel + offset)
	rigid = _ik.rigid_stick(hand, blade, blade_side_sign)
	_skater.set_top_hand_position(rigid.hand)
	_skater.set_blade_position(rigid.blade)
