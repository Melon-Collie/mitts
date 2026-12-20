class_name KeeperGlide
extends RefCounted

# Skating to a spot that moves: the way he tracks the play, where footwork's
# moves go to a spot and stop on it. Pure, stepped at the tick.
#
# His body is driven by velocity, never stopped between spots, read against
# the spot's own motion so a spot that keeps moving costs him no lag. A gap
# he strokes to close at the speed that would close it in `CLOSE_S`, as a
# T-push does (KeeperFootwork.push_time is the time onto a still one), at his
# lateral acceleration and at most the T-push's top speed (in depth, where his
# strokes are C-cuts, at most theirs, however fast the spot goes), then glides
# on what the stroke gave him; only when the glide would carry him past the spot do
# his edges dig, as late and as hard as the edge stop
# (GoaliePushRules.braking_speed_cap), so he stops on one that stops.
#
# His legs show what that takes. Gaining speed, the trail skate (behind the way
# he goes) strokes: it holds its place on the ice while the body passes over
# it, then slides back in under him along the ice. Matched, he glides in the
# stance, both skates on the ice. Faster than a shuffle, the lead skate turns
# toward the travel as a T-push's does; slowing, the lead skate's edge digs and
# he leans back against it. A move mostly in depth strokes as C-cuts, the
# skates taking turns.
#
# The net frame, as the motor's places: x across, z back toward the net; his
# turn `yaw` is the motor's, given to step and pose.

# A spot this near, moving no faster than this relative to him, he is on.
const THERE_M: float = 0.005
const MATCHED_M_S: float = 0.05
# How soon a stroke means to close the gap it is for: a T-push's.
const CLOSE_S: float = KeeperFootwork.CLOSE_S
# The least speed a stroke is taken for, once he is gliding: short of it he
# glides on.
const STROKE_GAIN_M_S: float = 0.3
const _REACHED_M_S: float = 1e-4
# The stroke: the body travel per stroke, and how much of it the skate holds
# its place for; at a T-push's speed the stroke is a push this much longer.
const STROKE_M: float = 0.45
const HOLD_M: float = 0.14
const LONG_STROKE_SHARE: float = 1.0
# How fast the drive, the brake and the lead skate's turn come on and go.
const EASE_S: float = 0.08
# The brake's look at full: the lead skate out and onto its edge, the lean
# back; and the lean into a drive.
const BRAKE_OUT_M: float = 0.05
const BRAKE_EDGE_RAD: float = deg_to_rad(12.0)
const BRAKE_LEAN_RAD: float = deg_to_rad(6.0)
const DRIVE_LEAN_RAD: float = deg_to_rad(4.0)
# A C-cut stroke's skate heel turned out at its widest.
const CUT_HEEL_RAD: float = KeeperFootwork.C_CUT_HEEL_OUT_RAD
# A skate left out when he stops driving comes back in at least this fast: the
# footwork's push leg coming back under him.
const RETURN_S: float = KeeperFootwork.RECOVER_S

var t_push_speed: float = GameRules.DEFAULT_GOALIE_T_PUSH_SPEED_M_S
var c_cut_speed: float = GameRules.DEFAULT_GOALIE_DEPTH_SPEED_M_S
var shuffle_speed: float = GameRules.DEFAULT_GOALIE_SHUFFLE_SPEED_M_S
var accel: float = GameRules.DEFAULT_GOALIE_LATERAL_ACCEL_M_S2
var stride_speed: float = GameRules.DEFAULT_GOALIE_STRIDE_SPEED_M_S
var stride_accel: float = GameRules.DEFAULT_GOALIE_STRIDE_ACCEL_M_S2

var x: float = 0.0
var z: float = 0.0
var velocity := Vector2.ZERO

# How far through its stroke the stroking skate is (0 at rest under him), the
# strokes taken, which way he last went in his own frame (+x his blocker side),
# and how far the drive, the brake and the lead skate's turn are on.
var _phase: float = 0.0
var _strokes: int = 0
var _way := Vector2.RIGHT
# The stroke's form, held from its start until it is back under him: lateral
# (a shuffle's or a T-push's) or in depth (a C-cut's), the way it goes (+1 his
# blocker side, or back), and the leg a C-cut strokes with.
var _lateral: bool = true
var _side: float = 1.0
var _cut_leg: int = 0
var _drive: float = 0.0
var _brake: float = 0.0
var _turn: float = 0.0
# Whether a stroke is under way, gaining him speed until it has what it was for.
var _stroking: bool = false
# Whether he strides: forward, the way he faces, he skates up to stride_speed,
# built past a T-push's at stride_accel, and what a turn leaves him going
# faster than its way allows his edges take off, not the turn itself.
var striding: bool = false


# Whether he is on `spot`, moving with it.
func is_on(spot: Vector2, spot_velocity: Vector2) -> bool:
	return Vector2(x, z).distance_to(spot) <= THERE_M and velocity.distance_to(spot_velocity) <= MATCHED_M_S


# His legs back in the stance: no stroke out, no drive, brake or turn left.
func is_settled() -> bool:
	return _phase <= 0.0 and _drive <= 0.0 and _brake <= 0.0 and _turn <= 0.0


func step(dt: float, spot: Vector2, spot_velocity: Vector2, yaw: float) -> void:
	var at := Vector2(x, z)
	var to: Vector2 = spot - at
	var d: float = to.length()
	var dir: Vector2 = to / d if d > 1e-6 else Vector2.ZERO
	# How fast he closes on the spot, in its own motion, and what is left of
	# the way after this tick's travel.
	var rel: Vector2 = velocity - spot_velocity
	var closing: float = rel.dot(dir)
	var next_left: float = d - maxf(closing, 0.0) * dt
	var edge: float = accel * GameRules.GOALIE_EDGE_STOP_DECEL_RATIO
	var was: Vector2 = velocity
	var pushing: bool
	if d > 1e-6 and closing > 0.0 and closing >= GoaliePushRules.braking_speed_cap(next_left, accel):
		# The stop starts the tick it would be too late to after this one's
		# travel, the edges digging as hard as it takes to stop on the spot,
		# no harder than they can (a spot that turns back on him he goes past),
		# and any drift across it killed on them too.
		var across: Vector2 = (rel - dir * closing).move_toward(Vector2.ZERO, edge * dt)
		closing = maxf(closing - minf(closing * closing / (2.0 * d), edge) * dt, 0.0)
		velocity = spot_velocity + dir * closing + across
		pushing = false
		_stroking = false
	else:
		var want: float = d / CLOSE_S
		if closing < want - minf(STROKE_GAIN_M_S, 0.5 * want):
			_stroking = true
		# Gliding, he keeps what he has toward the spot; a stroke takes him on
		# to what it is for; going away from it, he turns back.
		var aim: float = want if _stroking or closing < 0.0 else closing
		var change: Vector2 = spot_velocity + dir * aim - velocity
		# Speeding up along the way he goes is his push; anything else his
		# edges.
		pushing = change.dot(velocity) >= 0.0 or velocity.length() < MATCHED_M_S
		var push: float = stride_accel if striding and velocity.length() >= t_push_speed else accel
		velocity += change.limit_length((push if pushing else edge) * dt)
		velocity = velocity.limit_length(maxf(stride_speed if striding else t_push_speed, spot_velocity.length()))
		# Limited onto `want` exactly, the dot product can round a hair under it,
		# and the stroke would follow `want` back down as the gap closes.
		if (velocity - spot_velocity).dot(dir) >= want - _REACHED_M_S:
			_stroking = false
	var mine_now: Vector2 = velocity.rotated(yaw)
	if striding:
		mine_now = _held_to_his_ways(mine_now, edge * dt)
	else:
		mine_now.y = clampf(mine_now.y, -c_cut_speed, c_cut_speed)
	velocity = mine_now.rotated(-yaw)
	var moved: Vector2 = 0.5 * (was + velocity) * dt
	x += moved.x
	z += moved.y
	if d <= THERE_M and spot_velocity.length() < MATCHED_M_S and velocity.length() < accel * dt:
		x = spot.x
		z = spot.y
		velocity = Vector2.ZERO
	var change_now: float = (velocity - was).length() / maxf(dt, 1e-6)
	# The legs: in his own frame.
	var mine: Vector2 = velocity.rotated(yaw)
	var speed: float = mine.length()
	if speed > MATCHED_M_S:
		_way = mine / speed
	var gaining: bool = pushing and change_now > accel * 0.5 and speed > MATCHED_M_S
	var slowing: bool = not pushing and change_now > accel * 0.5
	_drive = move_toward(_drive, 1.0 if gaining else 0.0, dt / EASE_S)
	_brake = move_toward(_brake, (clampf(speed / shuffle_speed, 0.0, 1.0) if slowing else 0.0), dt / EASE_S)
	var fast: float = clampf((speed - shuffle_speed) / maxf(t_push_speed - shuffle_speed, 1e-3), 0.0, 1.0)
	# The T-push's form is a lateral one: in depth the strokes stay C-cuts.
	_turn = move_toward(_turn, fast * _drive if _lateral else 0.0, dt / EASE_S)
	# A stroke goes with the ground under him while he drives; one under way
	# when he stops driving still comes in, at least as fast as a skate comes
	# back under a standing goalie.
	if _phase <= 0.0 and (_drive <= 0.0 or _turn <= 0.0) and _brake <= 0.0:
		_take_form()
	if _drive > 0.0 or _phase > 0.0:
		var on: float = speed * dt / _stroke_length()
		if _drive <= 0.0:
			on = maxf(on, dt / RETURN_S)
		_phase += on
		if _phase >= 1.0:
			_strokes += 1
			_phase = fmod(_phase, 1.0) if _drive > 0.0 else 0.0
			_take_form()


# `mine` (his own frame, −y ahead of him) brought toward what each way allows
# him striding: ahead the stride's speed, across the T-push's, back the
# C-cuts'; by no more than `most`, his edges' work in a tick.
func _held_to_his_ways(mine: Vector2, most: float) -> Vector2:
	var held := Vector2(clampf(mine.x, -t_push_speed, t_push_speed), clampf(mine.y, -stride_speed, c_cut_speed))
	return mine.move_toward(held, most)


# How long striding takes him to a spot `d` away from rest, stopped on it: a
# T-push's start, the stride built on it, and the edge stop.
func stride_time(d: float) -> float:
	if d <= 0.0:
		return 0.0
	var edge: float = accel * GameRules.GOALIE_EDGE_STOP_DECEL_RATIO
	var start: float = minf(t_push_speed, stride_speed)
	var started_m: float = start * start / (2.0 * accel)
	# The peak he reaches: the stride's top, or where building up meets the stop.
	var peak_sq: float = (d - started_m + start * start / (2.0 * stride_accel)) \
			/ (0.5 / stride_accel + 0.5 / edge)
	if peak_sq < start * start:
		var low: float = sqrt(d / (0.5 / accel + 0.5 / edge))
		return low / accel + low / edge
	var peak: float = minf(sqrt(peak_sq), stride_speed)
	var built_m: float = started_m + (peak * peak - start * start) / (2.0 * stride_accel)
	var glided_m: float = maxf(d - built_m - peak * peak / (2.0 * edge), 0.0)
	return start / accel + (peak - start) / stride_accel + glided_m / peak + peak / edge


# The next stroke's form, from the way he is going now.
func _take_form() -> void:
	_lateral = absf(_way.x) >= absf(_way.y)
	_side = signf(_way.x if _lateral else _way.y)
	if _side == 0.0:
		_side = 1.0
	_cut_leg = _strokes % 2


func pose(p: KeeperPose) -> void:
	KeeperPoses.ready(p)
	var side: float = _side
	var out: float = _stroke_out() * _stroke_length() / STROKE_M
	if _lateral:
		var lead: KeeperPose.Leg = p.legs[1 if side > 0.0 else 0]
		var trail: KeeperPose.Leg = p.legs[0 if side > 0.0 else 1]
		trail.ankle.x -= side * HOLD_M * out
		_drive_knee_over(p, trail, -side, out)
		# Faster than a shuffle the lead skate turns toward the travel.
		var way := Vector3(_way.x, 0.0, _way.y)
		lead.toe = lead.toe.slerp(way, _turn)
		# Slowing, its edge digs.
		lead.ankle.x += side * BRAKE_OUT_M * _brake
		lead.shin_front = lead.shin_front.rotated(Vector3.FORWARD, -side * BRAKE_EDGE_RAD * _brake)
		p.lumbar_rot.z -= side * (DRIVE_LEAN_RAD * _drive - BRAKE_LEAN_RAD * _brake)
	else:
		# In depth, the skates take turns carving out to the side.
		var leg: int = _cut_leg
		var sx: float = -1.0 if leg == 0 else 1.0
		var cut: KeeperPose.Leg = p.legs[leg]
		# Going back the C carves out in front of him; going forward it barely
		# holds behind, driven out to the side instead (KeeperFootwork's).
		var back: bool = side > 0.0
		cut.ankle.x += sx * (KeeperFootwork.C_CUT_OUT_BACK_M if back else KeeperFootwork.C_CUT_OUT_FORWARD_M) * out
		cut.ankle.z -= side * (KeeperFootwork.C_CUT_HOLD_BACK_M if back else KeeperFootwork.C_CUT_HOLD_FORWARD_M) * out
		var toe_out: float = KeeperPoses.READY_TOE_OUT_RAD - side * CUT_HEEL_RAD * out
		cut.toe = Vector3(sx * sin(toe_out), 0.0, -cos(toe_out))
		_drive_knee_over(p, cut, sx, out)
		for i: int in 2:
			var s: float = -1.0 if i == 0 else 1.0
			p.legs[i].ankle.x += s * 0.5 * BRAKE_OUT_M * _brake
		p.lumbar_rot.x += side * (DRIVE_LEAN_RAD * _drive - BRAKE_LEAN_RAD * _brake)


# The stroking leg's knee comes out of the stance's knee-in to drive over its
# skate, as the footwork's push leg's does, or the pad's corner is driven into
# the ice; and the hips sink as far as the leg needs to reach the skate.
static func _drive_knee_over(p: KeeperPose, leg: KeeperPose.Leg, sx: float, out: float) -> void:
	var drive := Vector3(sx * KeeperFootwork.PUSH_KNEE_OUT, 0.0, -1.0)
	var driven: float = smoothstep(0.0, KeeperFootwork.PUSH_KNEE_DRIVEN_AT, out)
	leg.knee_pole = leg.knee_pole.lerp(drive, driven)
	leg.shin_front = leg.shin_front.lerp(drive, driven)
	var reach: float = KeeperFootwork.TRAIL_REACH * (KeeperAnatomy.THIGH_M + KeeperAnatomy.SHIN_M)
	var across: float = leg.ankle.x - sx * KeeperAnatomy.HIP_HALF_SPACING_M
	var ahead: float = leg.ankle.z - p.pelvis.z
	var up: float = sqrt(maxf(reach * reach - across * across - ahead * ahead, 0.0))
	p.pelvis.y = minf(p.pelvis.y, leg.ankle.y + up)


# How far out the stroking skate is, 0 to 1 of the hold: out while it holds
# its place on the ice as he passes over it, then back in under him along it.
func _stroke_out() -> float:
	var hold: float = HOLD_M / STROKE_M
	if _phase < hold:
		return _phase / hold
	return 1.0 - smoothstep(0.0, 1.0, (_phase - hold) / (1.0 - hold))


func _stroke_length() -> float:
	return STROKE_M * (1.0 + LONG_STROKE_SHARE * _turn)


# His state on the wire (KeeperWire); the strokes only as which leg is next.
func wire(w: KeeperWire) -> void:
	x = w.s16(x, KeeperWire.MM)
	z = w.s16(z, KeeperWire.MM)
	velocity = w.v2_16(velocity, KeeperWire.SPEED)
	_phase = w.s16(_phase, KeeperWire.FRACTION)
	_strokes = 1 if w.bit(_strokes % 2 == 1) else 0
	_way = w.v2_16(_way, KeeperWire.MM)
	_lateral = w.bit(_lateral)
	_side = w.s16(_side, KeeperWire.MM)
	_cut_leg = w.s8(_cut_leg)
	_drive = w.s16(_drive, KeeperWire.MM)
	_brake = w.s16(_brake, KeeperWire.MM)
	_turn = w.s16(_turn, KeeperWire.ANGLE)
	_stroking = w.bit(_stroking)
	striding = w.bit(striding)
