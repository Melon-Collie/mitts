class_name KeeperSlide
extends RefCounted

# His butterfly slide: the push leg drives him off its skate while the lead pad
# stays flat on the ice, then folds back down to seal; he rides the pads, and
# the lead skate's edge stops him on his spot. Pure, stepped at the tick. From
# the butterfly the push leg comes up to push; from his feet the lead leg goes
# down to the half butterfly and the push leg never leaves its skate; from the
# RVH the skate on the post pushes him off it and the off leg drops to lead
# (`push_off`). A slide
# goes along his line: to a spot off it, he turns as he loads until his lead
# side faces it, so a slide back to a post is the same slide, turned; a turn
# past MAX_OFF_LINE_RAD holds the load for as long as his knees swivel the rest
# (`turn_s`), the turn and the push one move.
#
#   DROP   from his feet, out of the stance he is in: the lead knee falls to
#          the ice as the butterfly's drop from it does, and the push leg
#          drives off its skate where it stood through the last of the fall
#          (the power push), so he lands on the lead pad at the push's speed;
#          he turns to the spot as it falls
#   LOAD   from the butterfly: the push leg's knee comes up off the ice and
#          in, its skate planted out wide on its inside edge
#          (KeeperPoses.butterfly_push); he turns to the spot as it comes
#   OFF_POST from the RVH: the off knee falls to the ice as the lead pad while
#          the post leg's knee comes up off it, its skate on the post, loaded
#          as from the butterfly, so the push starts as the knee lands
#   PUSH   the skate holds its place on the ice while the leg drives him off
#          it, from rest up to the push's speed
#   GLIDE  the push leg folds back down beside the lead pad, sealing the ice,
#          and the pads slide on under their friction
#   STOP   the lead skate, behind its pad, digs its inside edge, and he leans
#          back against it; both pads stay down
#   DOWN   the butterfly, on the spot, once the stop has settled out of him
#   TURN   a rotation (`rotate_to`): loaded as for a slide, the push skate,
#          planted on its inside edge, swivels him on his knees to face where
#          he is turned, the leg folding back down as he comes round
#
# He pushes at the speed asked for, and starts the stop when the brake left
# would only just land him on the spot, so a slide is a push and a stop, not a
# coast. A spot too near for the push to be stopped in gets a softer push; one
# past where friction alone would stop the push is answered with that reach.
# What is left of the speed he dropped with (`drift`) goes on sliding him through
# the load and the push, which goes the way that speed does not take him. Until
# the push goes it can be made for another spot (`load_for`).
# Places are in the stances' frame, as KeeperFootwork's: x across his line (+
# toward his blocker side), z his depth (+ back toward his net), and `yaw` his
# turn about the vertical, as a Node3D's rotation.y; his pose is in his own
# frame, which `yaw` turns.

enum Phase { DOWN, DROP, LOAD, PUSH, GLIDE, STOP, TURN, OFF_POST }
# Where a slide sets out from.
enum From { BUTTERFLY, FEET, POST }

# The push leg rising onto its skate (the old goalie's coil), driving, and
# folding back down; the stop leaving his body once he is at rest.
const LOAD_S: float = KeeperDrop.PUSH_LOAD_S
const PUSH_S: float = 0.12
const FOLD_S: float = 0.15
const SETTLE_S: float = 0.15
# The off knee's fall to the ice out of the RVH: the fold out's.
const OFF_POST_S: float = KeeperPost.OUT_TO_BUTTERFLY_S
# How much of his weight he gets through the lead skate's edge with both knees
# down, against the whole of it in a standing edge stop.
const EDGE_WEIGHT_SHARE: float = 0.3
# How far off his line a slide is taken: turned further to it, he would be
# down with his chest off the shot.
const MAX_OFF_LINE_RAD: float = deg_to_rad(45.0)
# How high the push skate lifts folding down from his feet: higher than the
# drop's, since after a short slide the leg comes in barely stretched and its
# shin pitches the boot's rigid toe into the ice under the falling knee.
const FOLD_LIFT_M: float = 0.10
# How fast he scoots on his knees, both pads down, to a spot too near for a
# push to be worth its load (KeeperRoute.KNEE_REACH_M): the top of the pace
# goalies shuffle on their knees at (docs/AUDIT_2026-07_GOALIE_REALISM.md §5.4).
const KNEE_SHUFFLE_M_S: float = 0.8

# The push's speed, and the pads' friction on the ice (about μ 0.27).
var push_speed: float = 2.8
# The lead knee's fall to the ice from his feet: the butterfly drop's, and the
# share of it the fall from the stance he is in takes (KeeperLowReady's
# `fall_share`: less from the low ready).
var drop_s: float = GoalieSkillProfile.hard().butterfly_drop_s
var fall: float = 1.0
var friction: float = 2.6
# What the lead skate's edge adds to the pads' friction in the stop: his share
# of a standing edge stop's brake.
var edge_brake: float = EDGE_WEIGHT_SHARE * GameRules.DEFAULT_GOALIE_LATERAL_ACCEL_M_S2 \
		* GameRules.GOALIE_EDGE_STOP_DECEL_RATIO

# What is left of the speed he dropped with, sliding him on under all of it.
var drift := KeeperDrift.new()

var x: float = 0.0
var z: float = 0.0
var yaw: float = 0.0
var speed: float = 0.0
var phase: int = Phase.DOWN

# The lead side in his own frame (+1 his blocker side), where the slide set out
# from and which way it goes, his turn before it and on it, and how far along
# he has come of the way to the spot.
var _side: float = 1.0
var _origin := Vector2.ZERO
var _heading := Vector2.RIGHT
var _yaw_from: float = 0.0
var _yaw_to: float = 0.0
# How far through the load the turn in it set out from `_yaw_from`.
var _turn_from: float = 0.0
var _along: float = 0.0
var _target: float = 0.0
# The speed this slide's push builds to, how far through its phase he is, how
# far the push leg is folded back down, and how far into the stop he is and
# how hard a one.
var _peak: float = 0.0
var _from: int = From.BUTTERFLY
var _clock: float = 0.0
var _fold: float = 1.0
var _stop: float = 0.0
var _stop_from_speed: float = 0.0
var _stop_side: float = 1.0
# Where the push skate was planted, across him in his own frame when the push
# began; and the push leg as it was when its push ended, with the knee its
# solve put it at, to fold from.
var _plant: float = 0.0
var _released := KeeperPose.Leg.new()
var _released_knee := Vector3.ZERO
# Whether the load is for a rotation, and how long its turn takes.
var _rotating: bool = false
var _turn_s: float = 0.0
# How long the load under way takes, its turn past what a load does in it.
var _load_s: float = LOAD_S

var _low := KeeperPose.new()
var _ready := KeeperPose.new()
# The stance a slide from his feet falls out of, and its knees.
var _stance := KeeperPose.new()
var _stance_knees: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
# Loaded to push toward the glove side (index 0) or the blocker side (1), the
# lead pad down: from the butterfly, and from his feet.
var _loaded: Array[KeeperPose] = [KeeperPose.new(), KeeperPose.new()]
var _loaded_knee: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _set: Array[KeeperPose] = [KeeperPose.new(), KeeperPose.new()]
# The RVH on the glove-side post (index 0) or the blocker-side one (1), and
# loaded to push off the other one toward that side: the loaded butterfly with
# its skate where the RVH has it, on the post.
var _rvh: Array[KeeperPose] = [KeeperPose.new(), KeeperPose.new()]
var _off_post: Array[KeeperPose] = [KeeperPose.new(), KeeperPose.new()]
var _off_post_knee: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
# Where the lead pad's outer end lies, in his own frame, down in the butterfly.
var _pad_end: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _skel := KeeperSkeleton.new()


func _init() -> void:
	drift.friction = friction
	drift.brake = _brake()
	KeeperPoses.butterfly(_low)
	KeeperPoses.ready(_ready)
	_skel.pose(_low)
	_pad_end[0] = KeeperGear.post_pad_contact(_skel, -1.0)
	_pad_end[1] = KeeperGear.post_pad_contact(_skel, 1.0)
	for i: int in 2:
		var side: float = -1.0 if i == 0 else 1.0
		KeeperPoses.butterfly_push(_loaded[i], side)
		_skel.pose(_loaded[i])
		_loaded_knee[i] = _skel.xf[KeeperSkeleton.SHIN[1 - i]].origin
		KeeperPoses.half_butterfly_loaded(_set[i], side)
		KeeperPost.rvh_pose(_rvh[i], side, _skel)
	for i: int in 2:
		var post_leg: int = 1 - i
		_skel.pose(_rvh[post_leg])
		var on_post: Vector3 = _skel.xf[KeeperSkeleton.FOOT[post_leg]].origin
		_off_post[i].copy_from(_loaded[i])
		# The boot's toe stays on the post, the foot along the shin as the RVH
		# lays it, the knee coming up off the ice over it.
		var push: KeeperPose.Leg = _off_post[i].legs[post_leg]
		push.ankle = on_post
		push.foot_mode = KeeperPose.FootMode.FLAT
		push.along_shin = 1.0
		push.flex = _rvh[post_leg].legs[post_leg].flex
		_skel.pose(_off_post[i])
		_off_post_knee[i] = _skel.xf[KeeperSkeleton.SHIN[post_leg]].origin


# Slide toward `spot` (x, z) from the butterfly, pushing at up to `top` m/s;
# where he will come to rest.
func slide_to(spot: Vector2, top: float = INF) -> Vector2:
	return _start(spot, top, From.BUTTERFLY)


# Slide toward `spot` (x, z) from his feet, out of `stance` (the ready stance
# if none), by the half butterfly; where he will come to rest. He ends in the
# butterfly.
func slide_from_feet(spot: Vector2, top: float = INF, stance: KeeperPose = null) -> Vector2:
	if phase != Phase.DOWN:
		return Vector2(x, z)
	if stance == null:
		_stance.copy_from(_ready)
		for i: int in 2:
			_stance_knees[i] = KeeperDrop.ready_knee(i)
	else:
		_stance.copy_from(stance)
		_skel.pose(_stance)
		for i: int in 2:
			_stance_knees[i] = _skel.xf[KeeperSkeleton.SHIN[i]].origin
	return _start(spot, top, From.FEET)


# Slide toward `spot` (x, z) off the post on `post_side` (+1 his blocker side)
# from the RVH there, pushing at up to `top` m/s; where he will come to rest.
# Only away from the post: a spot on its side of him he stays for.
func push_off(spot: Vector2, post_side: float, top: float = INF) -> Vector2:
	if (spot - Vector2(x, z)).dot(_across(yaw)) * post_side >= 0.0:
		return Vector2(x, z)
	return _start(spot, top, From.POST)


func _start(spot: Vector2, top: float, from: int) -> Vector2:
	var here := Vector2(x, z)
	if phase != Phase.DOWN or here.distance_to(spot) < 1e-4:
		return here
	# The push goes the way the drift does not take him.
	var left: Vector2 = spot - here - (drift.aim(here, spot) if from == From.BUTTERFLY else Vector2.ZERO)
	var dist: float = left.length()
	if dist < 1e-4:
		return here
	_origin = here
	_heading = left / dist
	_side = 1.0 if _heading.dot(_across(yaw)) >= 0.0 else -1.0
	_yaw_from = yaw
	_yaw_to = facing(_heading, _side)
	_turn_from = 0.0
	_along = 0.0
	_peak = minf(minf(top, push_speed), _stoppable_peak(dist))
	_target = minf(dist, glide_reach(_peak))
	_from = from
	_load_s = _lead_in_s(from) + (turn_s(wrapf(_yaw_to - _yaw_from, -PI, PI)) if from == From.BUTTERFLY else 0.0)
	match from:
		From.FEET:
			phase = Phase.DROP
		From.POST:
			phase = Phase.OFF_POST
		_:
			phase = Phase.LOAD
	_clock = 0.0
	_fold = 0.0
	return _origin + _heading * _target


# Moved bodily by `push` (the iron's, KeeperMotor.shove): a post his gear ran
# onto. It takes off the speed he had into it, so a slide that lands a pad on
# a post stops there, and one that glances off it slides on along it.
func shove(push: Vector2) -> void:
	_origin += push
	x += push.x
	z += push.y
	var into: float = -_heading.dot(push.normalized())
	if speed <= 0.0 or into <= 0.0:
		return
	var kept: float = 1.0 - into * into
	speed *= kept
	_peak *= kept
	var carries: float = glide_reach(_peak) if phase == Phase.PUSH or phase == Phase.DROP \
			else speed * speed / (2.0 * friction)
	_target = minf(_target, _along + carries)


# Rotate on his knees from the butterfly to face `turn`: the push skate on
# the side he turns away from drives him round, the pads swinging over the ice
# about him.
func rotate_to(turn: float) -> void:
	var off: float = wrapf(turn - yaw, -PI, PI)
	if phase != Phase.DOWN or absf(off) < 1e-4:
		return
	_rotating = true
	_side = -signf(off)
	_yaw_from = yaw
	_yaw_to = yaw + off
	_turn_s = _turn_time(off)
	_origin = Vector2(x, z)
	_heading = _across(yaw) * _side
	_along = 0.0
	_target = 0.0
	speed = 0.0
	_from = From.BUTTERFLY
	_load_s = LOAD_S
	phase = Phase.LOAD
	_clock = 0.0
	_fold = 0.0


# How fast he swivels on his knees: the push's speed carried by the pads' far
# ends about him.
func turn_rate() -> float:
	return push_speed / Vector2(_pad_end[0].x, _pad_end[0].z).length()


# Seconds a rotation through `off` radians takes from the butterfly, load and
# turn.
func rotate_time(off: float) -> float:
	return LOAD_S + _turn_time(off) if absf(off) >= 1e-4 else 0.0


# The swivel through `off`, no quicker than the push leg folds back down.
func _turn_time(off: float) -> float:
	return maxf(absf(off) / turn_rate(), FOLD_S)


# His own +x (his blocker side) on the ice, turned `turn`.
static func _across(turn: float) -> Vector2:
	return Vector2(cos(turn), -sin(turn))


# The turn that faces his `side` (+1 his blocker side) along `heading`.
static func facing(heading: Vector2, side: float) -> float:
	return atan2(-heading.y * side, heading.x * side)


# Where to slide from `from` so that, down in the butterfly and turned along
# the slide, his lead pad's outer end meets the post at `post` (x, z). The
# pad's end lies a little behind his line, so the line that lands it on the
# post is the one the post lies that far behind; the slide runs along it until
# the end reaches the post's face. Already there, he stays where he is.
func post_spot(post: Vector2, from: Vector2) -> Vector2:
	var to_post: Vector2 = post - from
	var side: float = 1.0 if to_post.dot(_across(yaw)) >= 0.0 else -1.0
	var end: Vector3 = _pad_end[1 if side > 0.0 else 0]
	var behind: float = clampf(end.z / (side * to_post.length()), -1.0, 1.0)
	var heading: Vector2 = Vector2.from_angle(to_post.angle() - asin(behind))
	var out: float = to_post.dot(heading) - end.x * side - GameRules.NET_POST_RADIUS
	return from + heading * maxf(out, 0.0)


# Where he is, down in the butterfly turned `turn`, with his `side` pad's
# outer end (+1 his blocker side) on the face of the post at `post` (x, z).
func post_seal_spot(post: Vector2, side: float, turn: float) -> Vector2:
	var end: Vector3 = _pad_end[1 if side > 0.0 else 0]
	var back := Vector2(sin(turn), cos(turn))
	return post - _across(turn) * (end.x + side * GameRules.NET_POST_RADIUS) - back * end.z


# Whether this is a slide or a rotation from the butterfly that the pad on
# `side` (his own) leads: that pad down on the ice the whole way.
func leads_from_his_knees(side: float) -> bool:
	return _from == From.BUTTERFLY and _side == side


# Whether he is turning on his knees (`rotate_to`), the push leg coming back
# down as he comes round.
func turns() -> bool:
	return _rotating and phase == Phase.TURN


# The turn under way stopped where it has got to, the leg folding the rest of
# the way down in its own time: a rotation commits him to nothing, and gives
# way to a push the other way.
func stop_turning() -> void:
	if not turns():
		return
	_yaw_from = yaw
	_yaw_to = yaw
	_turn_s = FOLD_S


# The turn the rotation under way ends on.
func turning_to() -> float:
	return _yaw_to


# Whether he is loaded, or loading, for a push from the butterfly he has not
# yet made.
func loads() -> bool:
	return phase == Phase.LOAD and _from == From.BUTTERFLY and not _rotating


# Where the slide under way is going.
func bound_for() -> Vector2:
	return _origin + _heading * _target + drift.rest()


# The push he is loading for made for `spot` instead, where the same side leads
# it and he can still turn to it in what is left of the load: a turn he has no
# time for leaves him on the push he has loaded.
func load_for(spot: Vector2) -> void:
	if not loads():
		return
	var here := Vector2(x, z)
	var left: Vector2 = spot - here - drift.reach(here, spot)
	var dist: float = left.length()
	if dist < 1e-4 or left.dot(_across(yaw)) * _side <= 0.0:
		return
	var turn: float = wrapf(facing(left / dist, _side) - yaw, -PI, PI)
	if absf(turn) > MAX_OFF_LINE_RAD * (1.0 - _clock):
		return
	drift.aim(here, spot)
	_origin = here
	_heading = left / dist
	_yaw_from = yaw
	_yaw_to = yaw + turn
	_turn_from = minf(_clock, 1.0 - 1e-4)
	_peak = minf(push_speed, _stoppable_peak(dist))
	_target = minf(dist, glide_reach(_peak))


# The push he is loading for called off: turned as far as the load has
# brought him, he comes round on the loaded skate to face `turn` instead, as a
# rotation does, the leg folding down no quicker than it folds.
func turn_instead(turn: float) -> void:
	if not loads():
		return
	var off: float = wrapf(turn - yaw, -PI, PI)
	_rotating = true
	_yaw_from = yaw
	_yaw_to = yaw + off
	_turn_s = maxf(_turn_time(off), FOLD_S)
	_origin = Vector2(x, z)
	_target = 0.0
	speed = 0.0


# Down on his spot with the stop settled out of him: in the butterfly.
# Down on his spot with the push leg folded back: the next move can go. The
# lean back against the stop eases out of him over SETTLE_S whatever comes
# next.
func is_settled() -> bool:
	return phase == Phase.DOWN


func _brake() -> float:
	return friction + edge_brake


# The hardest push that can still be stopped `dist` along: its own travel plus
# the brake from it.
func _stoppable_peak(dist: float) -> float:
	var half_push: float = PUSH_S * 0.5
	var b: float = _brake()
	return b * (sqrt(half_push * half_push + 2.0 * dist / b) - half_push)


# How far a push at `peak` carries him with no stop, friction alone: further
# than that no stop is needed, and he cannot get there.
func glide_reach(peak: float) -> float:
	return peak * PUSH_S * 0.5 + peak * peak / (2.0 * friction)


# How much longer than LOAD_S he loads from the butterfly for a slide that
# turns him `turn`: nothing within what a slide's load already turns him
# (MAX_OFF_LINE_RAD), the rest at his knees' swivel.
func turn_s(turn: float) -> float:
	return maxf(absf(turn) - MAX_OFF_LINE_RAD, 0.0) / turn_rate()


# Seconds from the call until he is at rest `dist` along, pushing at up to
# `top`, within reach, setting out `from` (From), turned `turn` as he loads
# from the butterfly.
func time_to(dist: float, top: float = INF, from: int = From.BUTTERFLY, turn: float = 0.0) -> float:
	var v0: float = minf(minf(top, push_speed), _stoppable_peak(dist))
	var b: float = _brake()
	var left: float = maxf(dist - v0 * PUSH_S * 0.5, 0.0)
	# The speed the stop starts from: the glide on friction and the stop share
	# what the push left.
	var v1_sq: float = (v0 * v0 / (2.0 * friction) - left) / (1.0 / (2.0 * friction) - 1.0 / (2.0 * b))
	var v1: float = sqrt(clampf(v1_sq, 0.0, v0 * v0))
	# He is down only once the pads have folded, which a short slide outlasts.
	var turning: float = turn_s(turn) if from == From.BUTTERFLY else 0.0
	return _lead_in_s(from) + turning + PUSH_S + maxf((v0 - v1) / friction + v1 / b, FOLD_S)


# Seconds from the call to the push setting out `from` (From): from his feet,
# a push's time before the lead knee lands.
func _lead_in_s(from: int) -> float:
	match from:
		From.FEET:
			return maxf(_fall_s() - PUSH_S, 0.0)
		From.POST:
			return OFF_POST_S
	return LOAD_S


func _fall_s() -> float:
	return drop_s * fall


func step(dt: float) -> void:
	if phase != Phase.DOWN:
		_origin += drift.step(dt)
	if phase == Phase.DOWN or phase == Phase.GLIDE or phase == Phase.STOP:
		_fold = minf(_fold + dt / FOLD_S, 1.0)
	if phase != Phase.STOP:
		_stop = maxf(_stop - dt / SETTLE_S, 0.0)
	match phase:
		Phase.DROP:
			# The clock in seconds: the fall and the push in it run on their own.
			_clock += dt
			yaw = lerp_angle(_yaw_from, _yaw_to, smoothstep(0.0, 1.0, minf(_clock / _fall_s(), 1.0)))
			var was: float = speed
			var pushed: float = clampf((_clock - _lead_in_s(From.FEET)) / PUSH_S, 0.0, 1.0)
			speed = _peak * pushed
			_along += 0.5 * (was + speed) * dt
			if pushed >= 1.0 and _clock >= _fall_s():
				_release()
		Phase.LOAD, Phase.OFF_POST:
			_clock += dt / _load_s
			if not _rotating:
				yaw = lerp_angle(_yaw_from, _yaw_to, smoothstep(_turn_from, 1.0, minf(_clock, 1.0)))
			if _clock >= 1.0 and _rotating:
				phase = Phase.TURN
				_clock = 0.0
				_released.copy_from(_loaded[_lead()].legs[_push_leg()])
				_released_knee = _loaded_knee[_lead()]
			elif _clock >= 1.0:
				phase = Phase.PUSH
				_clock = 0.0
				_plant = _launch().legs[_push_leg()].ankle.x
		Phase.TURN:
			_clock = minf(_clock + dt / maxf(_turn_s, 1e-4), 1.0)
			yaw = lerp_angle(_yaw_from, _yaw_to, smoothstep(0.0, 1.0, _clock))
			_fold = _clock
			if _clock >= 1.0:
				yaw = _yaw_to
				_rotating = false
				phase = Phase.DOWN
		Phase.PUSH:
			var was: float = speed
			_clock = minf(_clock + dt / PUSH_S, 1.0)
			speed = _peak * _clock
			_along += 0.5 * (was + speed) * dt
			if _clock >= 1.0:
				_release()
		Phase.GLIDE, Phase.STOP:
			var left: float = _target - _along
			var braking_s: float = dt
			# The stop starts the tick it would be too late to after this one's,
			# and within it at the instant the brake stops him on the spot, so
			# the edge digs at its brake whatever the step.
			if phase == Phase.GLIDE and speed >= sqrt(2.0 * _brake() * maxf(left - speed * dt, 0.0)):
				phase = Phase.STOP
				_stop_from_speed = speed
				_stop_side = _side
				var glide_s: float = clampf(
						(left - speed * speed / (2.0 * _brake())) / maxf(speed, 1e-6), 0.0, dt)
				_along += speed * glide_s
				left -= speed * glide_s
				braking_s = dt - glide_s
			var was: float = speed
			if phase == Phase.STOP:
				# The edge digs as hard as it takes to stop on the spot, which
				# from the instant the stop starts is its brake.
				speed = maxf(speed - speed * speed / (2.0 * maxf(left, 1e-6)) * braking_s, 0.0)
				_stop = 1.0 - speed / maxf(_stop_from_speed, 1e-6)
			else:
				speed = maxf(speed - friction * dt, 0.0)
			_along += 0.5 * (was + speed) * braking_s
			if _target - _along <= 1e-4 or speed <= 1e-4:
				_along = _target
				speed = 0.0
				if _fold >= 1.0:
					phase = Phase.DOWN
	var at: Vector2 = _origin + _heading * _along
	x = at.x
	z = at.y


func _release() -> void:
	phase = Phase.GLIDE
	var p := KeeperPose.new()
	_pushing_pose(p)
	_released.copy_from(p.legs[_push_leg()])
	_skel.pose(p)
	_released_knee = _skel.xf[KeeperSkeleton.SHIN[_push_leg()]].origin


# The pose he pushes from: the half butterfly from his feet, the loaded
# butterfly from the butterfly, and off the post with its skate on the post.
func _launch() -> KeeperPose:
	match _from:
		From.FEET:
			return _set[_lead()]
		From.POST:
			return _off_post[_lead()]
	return _loaded[_lead()]


func _lead() -> int:
	return 1 if _side > 0.0 else 0


func _push_leg() -> int:
	return 1 - _lead()


# His pose this tick, relative to where he is.
func pose(p: KeeperPose) -> void:
	match phase:
		Phase.DROP:
			var falling: float = minf(_clock / _fall_s(), 1.0)
			_falling_pose(p, falling * falling)
		Phase.LOAD:
			var up: float = smoothstep(0.0, 1.0, _clock)
			KeeperDrop.blend_body(p, _low, _loaded[_lead()], up)
			p.legs[_lead()].copy_from(_low.legs[_lead()])
			KeeperDrop.swing_leg(p.legs[_push_leg()], _loaded[_lead()].legs[_push_leg()],
					_loaded_knee[_lead()], _low.legs[_push_leg()], 1.0 - up)
		Phase.OFF_POST:
			# The off knee falls as the drop's does; the post leg swings up round
			# its knee onto its skate as the butterfly's push leg loads.
			var down: float = _clock * _clock
			var rvh: KeeperPose = _rvh[_push_leg()]
			var loaded: KeeperPose = _launch()
			KeeperDrop.blend_body(p, rvh, loaded, down)
			KeeperDrop.blend_leg(p.legs[_lead()], rvh.legs[_lead()], rvh.legs[_lead()].knee, loaded.legs[_lead()],
					down)
			_kneel_up(p.legs[_push_leg()], rvh.legs[_push_leg()], loaded.legs[_push_leg()],
					_off_post_knee[_lead()], down)
		Phase.PUSH:
			_pushing_pose(p)
		_:
			var down: float = smoothstep(0.0, 1.0, _fold)
			if down >= 1.0:
				p.copy_from(_low)
			else:
				KeeperDrop.blend_body(p, _launch(), _low, down)
				p.legs[_lead()].copy_from(_low.legs[_lead()])
				# From his feet the leg comes down from standing, as the drop's do;
				# from the butterfly push it swings back round its knee.
				if _from == From.FEET:
					KeeperDrop.blend_leg(p.legs[_push_leg()], _released, _released_knee,
							_low.legs[_push_leg()], down, FOLD_LIFT_M)
				else:
					KeeperDrop.swing_leg(p.legs[_push_leg()], _released, _released_knee, _low.legs[_push_leg()], down)
					# Off the post the foot stays along the shin, as it pushed.
					if _from == From.POST:
						p.legs[_push_leg()].along_shin = 1.0
	# Back against the stop, as far as the speed it stops from asked, easing out
	# through whatever he does next.
	var stop: float = _stop * clampf(_stop_from_speed / GameRules.DEFAULT_GOALIE_T_PUSH_SPEED_M_S, 0.0, 1.0)
	p.lumbar_rot.z += _stop_side * KeeperFootwork.STOP_LEAN_RAD * stop


# A kneeling leg (`down`) `t` of the way up onto its planted foot (`up`, its
# solve's knee at `up_knee`): the knee rising off the ice over a foot that
# holds its place.
static func _kneel_up(leg: KeeperPose.Leg, down: KeeperPose.Leg, up: KeeperPose.Leg, up_knee: Vector3,
		t: float) -> void:
	leg.copy_from(up)
	leg.knee_pinned = true
	leg.knee = down.knee.lerp(up_knee, t)
	leg.thigh_front = down.thigh_front.lerp(up.thigh_front, t).normalized()
	leg.shin_front = down.shin_front.lerp(up.shin_front, t).normalized()


# Driving off the planted skate: the pose he pushes from, its skate held where
# it was set down.
func _pushing_pose(p: KeeperPose) -> void:
	if _from == From.FEET:
		_falling_pose(p, 1.0)
		return
	p.copy_from(_launch())
	p.legs[_push_leg()].ankle.x = _plant - _side * _along


# Falling `down` of the way from the stance onto the lead knee, as the
# butterfly's drop does (eased in, landing at speed), the push skate held on
# the ice where it stood as he drives off it.
func _falling_pose(p: KeeperPose, down: float) -> void:
	var launch: KeeperPose = _launch()
	KeeperDrop.blend_body(p, _stance, launch, down)
	KeeperDrop.blend_leg(p.legs[_lead()], _stance.legs[_lead()], _stance_knees[_lead()], launch.legs[_lead()],
			down)
	var push: KeeperPose.Leg = p.legs[_push_leg()]
	push.copy_from(_stance.legs[_push_leg()])
	push.knee_pole = push.knee_pole.lerp(launch.legs[_push_leg()].knee_pole, down)
	push.shin_front = push.shin_front.lerp(launch.legs[_push_leg()].shin_front, down).normalized()
	push.ankle.x -= _side * _along


# His state on the wire (KeeperWire); the stances are built once.
func wire(w: KeeperWire) -> void:
	fall = w.s16(fall, KeeperWire.FRACTION)
	x = w.s16(x, KeeperWire.MM)
	z = w.s16(z, KeeperWire.MM)
	yaw = w.s32(yaw, KeeperWire.ANGLE)
	speed = w.s16(speed, KeeperWire.SPEED)
	drift.wire(w)
	phase = w.s8(phase)
	_side = w.s16(_side, KeeperWire.MM)
	_origin = w.v2_16(_origin, KeeperWire.MM)
	_heading = w.v2_16(_heading, KeeperWire.ANGLE)
	_yaw_from = w.s32(_yaw_from, KeeperWire.ANGLE)
	_yaw_to = w.s32(_yaw_to, KeeperWire.ANGLE)
	_along = w.s16(_along, KeeperWire.MM)
	_target = w.s16(_target, KeeperWire.MM)
	_peak = w.s16(_peak, KeeperWire.MM)
	_from = w.s8(_from)
	_clock = w.s32(_clock, KeeperWire.MS)
	_fold = w.s16(_fold, KeeperWire.FRACTION)
	_stop = w.s16(_stop, KeeperWire.MM)
	_stop_from_speed = w.s16(_stop_from_speed, KeeperWire.SPEED)
	_stop_side = w.s16(_stop_side, KeeperWire.MM)
	_plant = w.s16(_plant, KeeperWire.MM)
	w.leg(_released)
	_released_knee = w.v3_16(_released_knee, KeeperWire.MM)
	_rotating = w.bit(_rotating)
	_turn_s = w.s32(_turn_s, KeeperWire.MS)
	_turn_from = w.s16(_turn_from, KeeperWire.FRACTION)
	_load_s = w.s32(_load_s, KeeperWire.MS)
	w.pose(_stance)
	for i: int in 2:
		_stance_knees[i] = w.v3_16(_stance_knees[i], KeeperWire.MM)
