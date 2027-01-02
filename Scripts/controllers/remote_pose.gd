class_name RemotePose
extends RefCounted

# Another player's pose as a client draws it: everything but where his body is.
# Nothing foretells a stick as thrust foretells a body, so it is drawn on its own
# clock, LagCompRewind.stick_view_time: LagCompRewind.STICK_LEAD_S nearer the
# present than the base his body is predicted from, which on a good link is past
# the newest snapshot. There each part runs on at the pace it last moved, and what
# the next snapshot says instead is eased in.

# The longest a part runs on past the newest snapshot, seconds.
const MAX_AHEAD_S: float = 5.0 * Constants.TICK_DURATION
# How fast a wrong guess is given up.
const EASE_S: float = 0.05
# The hands and blade are on the wire to a centimetre, which between two snapshots
# reads as up to half a metre a second from a stick held still: pace under this is
# dropped, and taken whole from twice it, m/s.
const STILL_M_S: float = 0.4
# A blade further than this from where it was going is somewhere new, not a guess
# to ease out of, m.
const JUMP_M: float = 1.5

var _bracket := BufferedStateInterpolator.BracketResult.new()
var _has_last: bool = false
var _blade: Vector3 = Vector3.ZERO
var _hand: Vector3 = Vector3.ZERO
var _torso_yaw: float = 0.0
var _facing: float = 0.0
var _tilt: Vector2 = Vector2.ZERO
var _lean: Vector2 = Vector2.ZERO
var _posture: float = 0.0


# The body has been put somewhere else: nothing to ease from.
func reset() -> void:
	_has_last = false


# Fills `out` with the pose at `pose_t`, all but its position and velocity. False
# when the buffer does not reach back that far.
func sample(buffer: Array[BufferedSkaterState], pose_t: float, delta: float,
		out: SkaterNetworkState) -> bool:
	var found := BufferedStateInterpolator.find_bracket(buffer, pose_t, _bracket)
	if found == null:
		return false
	var a: SkaterNetworkState = found.from_state
	var b: SkaterNetworkState = found.to_state
	var span: float = found.bracket_dt
	# Seconds from `b` to the pose's instant: negative between two snapshots.
	var past: float = (found.t - 1.0) * span
	if found.is_extrapolating:
		past = minf(found.extrapolation_dt, MAX_AHEAD_S)
		if buffer.size() > 1:
			a = buffer[-2].state
			span = buffer[-1].timestamp - buffer[-2].timestamp
	_copy_whole(b, out)
	out.shot_charge = clampf(b.shot_charge + _pace(a.shot_charge, b.shot_charge, span) * past, 0.0, 1.0)
	out.stagger_timer = maxf(b.stagger_timer - past, 0.0) if b.stagger_timer > 0.0 else 0.0
	out.knockdown_timer = maxf(b.knockdown_timer - past, 0.0) if b.knockdown_timer > 0.0 else 0.0
	_sample_parts(a, b, span, past, delta)
	out.blade_position = _blade
	out.top_hand_position = _hand
	out.upper_body_rotation_y = _torso_yaw
	out.facing = Vector2(sin(_facing), cos(_facing))
	out.balance_tilt = _tilt
	out.torso_lean = _lean
	out.posture_lean = _posture
	return true


func _sample_parts(a: SkaterNetworkState, b: SkaterNetworkState, span: float, past: float,
		delta: float) -> void:
	var per_s: float = 1.0 / span if span > 0.0 else 0.0
	var blade_pace: Vector3 = _moving((b.blade_position - a.blade_position) * per_s, past)
	var hand_pace: Vector3 = _moving((b.top_hand_position - a.top_hand_position) * per_s, past)
	var torso_pace: float = angle_difference(a.upper_body_rotation_y, b.upper_body_rotation_y) * per_s
	var facing_b: float = atan2(b.facing.x, b.facing.y)
	var facing_pace: float = angle_difference(atan2(a.facing.x, a.facing.y), facing_b) * per_s
	var tilt_pace: Vector2 = (b.balance_tilt - a.balance_tilt) * per_s
	var lean_pace: Vector2 = (b.torso_lean - a.torso_lean) * per_s
	var posture_pace: float = (b.posture_lean - a.posture_lean) * per_s
	var blade: Vector3 = b.blade_position + blade_pace * past
	# The share of the way off its own course each part still is.
	var off: float = exp(-delta / EASE_S)
	if not _has_last or _blade.distance_to(blade) > JUMP_M:
		off = 0.0
	_has_last = true
	_blade = blade.lerp(_blade + blade_pace * delta, off)
	_hand = (b.top_hand_position + hand_pace * past).lerp(_hand + hand_pace * delta, off)
	_torso_yaw = lerp_angle(b.upper_body_rotation_y + torso_pace * past,
			_torso_yaw + torso_pace * delta, off)
	_facing = lerp_angle(facing_b + facing_pace * past, _facing + facing_pace * delta, off)
	_tilt = (b.balance_tilt + tilt_pace * past).lerp(_tilt + tilt_pace * delta, off)
	_lean = (b.torso_lean + lean_pace * past).lerp(_lean + lean_pace * delta, off)
	_posture = lerpf(b.posture_lean + posture_pace * past, _posture + posture_pace * delta, off)


# A part's pace with the wire's grain taken out of it, where it is run on with.
static func _moving(pace: Vector3, past: float) -> Vector3:
	if past <= 0.0:
		return pace
	return pace * clampf((pace.length() - STILL_M_S) / STILL_M_S, 0.0, 1.0)


static func _pace(a: float, b: float, span: float) -> float:
	return (b - a) / span if span > 0.0 else 0.0


# What cannot be blended, from the newer snapshot, so it shows without waiting a
# broadcast. Every such field RemoteController._apply_state_to_skater reads has to be here: it writes
# what the scratch holds otherwise.
static func _copy_whole(s: SkaterNetworkState, out: SkaterNetworkState) -> void:
	out.facing_angular_velocity = s.facing_angular_velocity
	out.upper_body_angular_velocity = s.upper_body_angular_velocity
	out.balance_tilt_vel = s.balance_tilt_vel
	out.is_ghost = s.is_ghost
	out.elevation_level = s.elevation_level
	out.copy_stick_play_from(s)
	out.slapshot_pin_offset = s.slapshot_pin_offset
	out.shot_state = s.shot_state
	out.move_intent = s.move_intent
	out.brake_intent = s.brake_intent
	out.hit_committed = s.hit_committed
	out.stance_active = s.stance_active
	out.blade_side = s.blade_side
	out.recoil_dir = s.recoil_dir
