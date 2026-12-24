class_name KeeperTrip
extends RefCounted

# Going out behind his net to play the puck: a rim or a dump-in of theirs
# stopped along the end boards, and a puck lying back there that one of theirs
# would get to first moved out of harm's way. He goes only for a puck inside
# the trapezoid painted behind his net, only when he is set there before it
# arrives, and only when he could be back in front of his net before whoever is
# on it first could have it shot. Pure, in the net's frame (x across, z back
# into the net, the ice in front −z), at the planner's rate.
#
# He skates round the cage (`_way`), strides facing the way he goes, and stops
# on the far side of the puck from where it comes, turned to it and in toward
# the boards, his blade on the ice on its line. Stopped (`stopped`), it is left
# for a teammate who gets there first or with nobody near, else sent round the
# boards on the side away from them (`send`). Then he skates home the shorter
# way, his brain taking over once he is in front of his goal line.
#
# The races are priced as KeeperFetch's are, against him: every opponent
# straight at the puck at full thrust from the speed he has.

enum Phase { NONE, OUT, STOPPED, BACK }

# The line a puck rides round the end boards on.
const BOARDS_Z: float = GameRules.INNER_HALF_LENGTH - GameRules.GOAL_LINE_Z - GameRules.PUCK_COLLISION_RADIUS
# How far his middle keeps from the cage as he skates round it: his pads' half
# width in his stance, and the netting's give.
const CAGE_CLEAR_M: float = 0.55
const CAGE_X: float = GameRules.NET_BACK_HALF_WIDTH + CAGE_CLEAR_M
const CAGE_Z: float = GameRules.NET_DEPTH + CAGE_CLEAR_M
# Beside a post, level with this far out from the goal line, he is round it.
const POST_OUT_M: float = 0.15
# The point on his way he skates at: near enough that he cuts no corner of the
# cage, far enough that he never digs in for it.
const LOOK_M: float = 1.0
# Where he stops: his middle this far off the boards and this far past the
# puck, turned in toward the boards; and the blade's middle this far in off the
# boards, its toe against them.
const OFF_BOARDS_M: float = 0.7
const PAST_PUCK_M: float = 0.5
const TURNED_IN_RAD: float = deg_to_rad(30.0)
const TOE_IN_M: float = 0.13
# The blade goes down once he is this near his spot.
const AT_SPOT_M: float = 0.3
# On his spot this long before the puck gets there, his blade down.
const SET_S: float = 0.15
# Stopping a puck and leaving it or moving it on.
const HANDLE_S: float = 0.3
# A puck stopped with no opponent this near it in time is left where it is.
const NOBODY_NEAR_S: float = 2.0
# A puck lying back there with no opponent this near it in time he stays home for.
const LEFT_LYING_S: float = 3.0
# How much sooner than theirs a teammate has to be on a puck for it to be his.
const CLAIM_S: float = 0.2
# The pace he sends one round the boards at: past the corner's bleed, up the wall.
const SEND_M_S: float = 16.0
# Slower than this a puck back there is lying there.
const LYING_M_S: float = 0.5
# He looks no further out than this for a puck on its way back there: centre ice.
const FROM_M: float = GameRules.GOAL_LINE_Z
# The net's frame to the rink's end the puck's walk is made in.
const _TO_RINK := Vector3(0.0, 0.0, GameRules.GOAL_LINE_Z)
# The puck's path is walked this far on, in steps this long.
const WALK_S: float = 3.0
const STEP_S: float = 0.05
# Samples of the walk between looks at whether a skater plays it first.
const RACE_EVERY: int = 4
# Where a puck won behind the net is shot from: the slot; and catching a pass
# there and shooting it.
const SLOT := Vector2(0.0, -3.0)
const SHOOT_S: float = 0.3

var phase: int = Phase.NONE
# Where he skates to and his turn there, this look; whether that is the end of
# his way; and where the puck meets his blade.
var spot := Vector2.ZERO
var facing: float = 0.0
var arriving: bool = false
var meet := Vector2.ZERO
# Which way he sends a stopped puck (net frame, unit); ZERO, not yet or left.
var send := Vector2.ZERO

# Which way the puck goes past him (+1 toward +x).
var _along: float = 1.0
var _meet_s: float = 0.0
var _held_s: float = 0.0
var _way_pts := PackedVector2Array()
static var _model_pts := PackedVector2Array()


# The skaters as they stand and skate, net frame, index-matched.
class Bodies:
	extends RefCounted
	var at := PackedVector2Array()
	var going := PackedVector2Array()

	func clear() -> void:
		at.clear()
		going.clear()

	# The side attacking the net at `goal` (the rink), its carrier and his mates.
	func fill_attack(goal: Vector3, carrier: Vector3, carrier_v: Vector3, mates: Array[Vector3],
			mate_vs: Array[Vector3]) -> void:
		clear()
		_add(goal, carrier, carrier_v)
		for i: int in mates.size():
			_add(goal, mates[i], mate_vs[i])

	func _add(goal: Vector3, p: Vector3, v: Vector3) -> void:
		at.append(Vector2(p.x - goal.x, (p.z - goal.z) * signf(goal.z)))
		going.append(Vector2(v.x, v.z * signf(goal.z)))


func active() -> bool:
	return phase != Phase.NONE


func reset() -> void:
	phase = Phase.NONE
	send = Vector2.ZERO


# One look at the planner's rate, `dt` after the last: whether he goes, goes on,
# or comes back, for the loose puck at `puck` moving at `velocity` (`loose`
# false once somebody has it or it is dead). `his` is whether he may play it at
# all: not a teammate's rim, nor one he would wave an icing off by touching.
func decide(dt: float, puck: Vector3, velocity: Vector3, loose: bool, his: bool, motor: KeeperMotor,
		theirs: Bodies, ours: Bodies, read_s: float) -> void:
	send = Vector2.ZERO
	match phase:
		Phase.NONE:
			if loose and his and motor.rest != KeeperRoute.Rest.DOWN \
					and _finds(puck, velocity, motor, theirs, ours, read_s):
				phase = Phase.OUT
		Phase.OUT:
			if not loose or not _still_comes(puck, velocity, motor, theirs):
				_go_home(motor)
		Phase.STOPPED:
			_held_s += dt
			_play_on(Vector2(puck.x, puck.z), loose, theirs, ours, motor)
	if phase == Phase.BACK and motor.z <= -POST_OUT_M * 0.5:
		phase = Phase.NONE
	if phase != Phase.NONE:
		_steer(motor)


# The puck is dead on his blade.
func stopped() -> void:
	phase = Phase.STOPPED
	_held_s = 0.0


# Where his blade's middle goes for the puck, net frame.
func blade_at() -> Vector2:
	return Vector2(meet.x, minf(meet.y, BOARDS_Z - TOE_IN_M))


# He was wrong, or somebody has it: home, or on with his game if he had not
# left the front of his net.
func _go_home(motor: KeeperMotor) -> void:
	phase = Phase.BACK if motor.z > -POST_OUT_M * 0.5 else Phase.NONE


# A stopped puck: moved on once held long enough, or sooner with one of theirs
# about to be on it; left if a teammate has it from here.
func _play_on(puck: Vector2, loose: bool, theirs: Bodies, ours: Bodies, motor: KeeperMotor) -> void:
	if not loose:
		_go_home(motor)
		return
	var they: float = soonest(puck, theirs)
	if _held_s < HANDLE_S and they > HANDLE_S:
		return
	if they < NOBODY_NEAR_S and soonest(puck, ours) + CLAIM_S > they:
		var who: Vector2 = _first(puck, theirs)
		send = Vector2(1.0 if puck.x >= who.x else -1.0, 0.0)
	_go_home(motor)


# Whether there is a puck back there for him to go for: where he meets it and
# where he stands for it, on `meet`, `_along` and `_meet_s`, of the places he
# can be set for it in time the one nearest him.
func _finds(puck: Vector3, velocity: Vector3, motor: KeeperMotor, theirs: Bodies, ours: Bodies,
		read_s: float) -> bool:
	if puck.z < -FROM_M or (velocity.z <= 0.0 and puck.z <= 0.0):
		return false
	var p: Vector3 = puck + _TO_RINK
	var v: Vector3 = velocity
	var best: float = INF
	for i: int in int(WALK_S / STEP_S) + 1:
		var at := Vector2(p.x, p.z - _TO_RINK.z)
		var t: float = i * STEP_S
		var lying: bool = Vector2(v.x, v.z).length() < LYING_M_S
		if _playable(at) and p.y <= GameRules.PUCK_AIRBORNE_HEIGHT_M:
			var along: float = _side_for(at, v, lying, motor)
			var mine: float = time_to(stand_at(at, along), motor) + SET_S
			if (lying or mine + read_s <= t) and mine < best:
				best = mine
				meet = at
				_along = along
				_meet_s = maxf(mine, t)
		elif best < INF:
			break
		if lying:
			return best < INF and _worth_it(i == 0, motor, theirs, ours, read_s)
		if i % RACE_EVERY == 0 and (soonest(at, theirs) < t or soonest(at, ours) < t):
			break
		var stepped: Transform3D = AITrajectory.step_puck_3d(p, v, STEP_S)
		p = stepped.origin
		v = stepped.basis.x
	return best < INF and _worth_it(false, motor, theirs, ours, read_s)


# On his way: whether the puck still comes by where he set out to meet it, or
# lies short of there, and he is on it before any of theirs. He goes on with no
# time left to come back and leave it, since he can move it on.
func _still_comes(puck: Vector3, velocity: Vector3, motor: KeeperMotor, theirs: Bodies) -> bool:
	var p: Vector3 = puck + _TO_RINK
	var v: Vector3 = velocity
	for i: int in int(WALK_S / STEP_S) + 1:
		var at := Vector2(p.x, p.z - _TO_RINK.z)
		if Vector2(v.x, v.z).length() < LYING_M_S:
			if not _playable(at):
				return false
			_along = _side_for(at, v, true, motor) if at.distance_to(meet) > AT_SPOT_M else _along
			meet = at
			_meet_s = time_to(stand_at(at, _along), motor)
			return _meet_s <= soonest(at, theirs)
		var stepped: Transform3D = AITrajectory.step_puck_3d(p, v, STEP_S)
		var next: Vector3 = stepped.origin
		if at.y > 0.0 and signf(v.x) == _along and (meet.x - p.x) * (meet.x - next.x) <= 0.0:
			var share: float = clampf((meet.x - p.x) / (next.x - p.x), 0.0, 1.0) if next.x != p.x else 0.0
			var by: Vector3 = p.lerp(next, share)
			meet.y = by.z - _TO_RINK.z
			_meet_s = (i + share) * STEP_S
			var there: bool = Vector2(motor.x, motor.z).distance_to(stand_at(meet, _along)) <= AT_SPOT_M
			return by.y <= GameRules.PUCK_AIRBORNE_HEIGHT_M and _meet_s <= soonest(meet, theirs) \
					and (there or time_to(stand_at(meet, _along), motor) <= _meet_s)
		p = next
		v = stepped.basis.x
	return false


# The side of a puck at `at` he stands on: past it the way it goes; for one
# lying there, the side he comes to it from.
static func _side_for(at: Vector2, v: Vector3, lying: bool, motor: KeeperMotor) -> float:
	if lying:
		return -1.0 if motor.x < at.x else 1.0
	return -1.0 if v.x < 0.0 else 1.0


func _worth_it(lying: bool, motor: KeeperMotor, theirs: Bodies, ours: Bodies, read_s: float) -> bool:
	var they: float = soonest(meet, theirs)
	if lying and (they > LEFT_LYING_S or soonest(meet, ours) + CLAIM_S <= they):
		return false
	return _back_in_time(meet, _along, _meet_s + HANDLE_S + read_s, they, motor.glide.accel, _way_pts)


# Whether he has a puck at `at` played, `played_s` from now, before the first of
# theirs is on it (`they_s`), and is home before they could have it shot.
static func _back_in_time(at: Vector2, along: float, played_s: float, they_s: float, his_accel: float,
		pts: PackedVector2Array) -> bool:
	if played_s > they_s:
		return false
	var home: float = GoaliePushRules.time_to_set(_length(stand_at(at, along), SLOT * 0.3, pts),
			KeeperGlide.STRIDE_M_S, his_accel)
	return played_s + home <= they_s + at.distance_to(SLOT) / KeeperPositioning.PASS_M_S + SHOOT_S


# Behind his goal line, inside the trapezoid, and not under the cage.
static func _playable(at: Vector2) -> bool:
	if at.y <= 0.0 or (absf(at.x) < CAGE_X and at.y < GameRules.NET_DEPTH + GameRules.PUCK_COLLISION_RADIUS):
		return false
	var back: float = clampf(at.y / (GameRules.RINK_HALF_LENGTH - GameRules.GOAL_LINE_Z), 0.0, 1.0)
	return absf(at.x) <= lerpf(RinkMarkings.TRAPEZOID_GOAL_LINE_HALF_M, RinkMarkings.TRAPEZOID_BOARDS_HALF_M, back)


# Where he stands to stop a puck met at `at` going `along`.
static func stand_at(at: Vector2, along: float) -> Vector2:
	return Vector2(at.x + along * PAST_PUCK_M, clampf(at.y, CAGE_Z, BOARDS_Z - OFF_BOARDS_M))


# Whether a keeper at `from`, from a standstill, goes and stops a puck that is at
# `at` going `along` in `t`, against `theirs`, his read of it `read_s`: the trip
# as `_finds` prices it, for a caller with no motor.
static func would_stop(from: Vector2, at: Vector2, along: float, t: float, theirs: Bodies, read_s: float) -> bool:
	if not _playable(at):
		return false
	var accel: float = GameRules.DEFAULT_GOALIE_LATERAL_ACCEL_M_S2
	var set_s: float = SET_S + read_s + GoaliePushRules.time_to_set(
			_length(from, stand_at(at, along), _model_pts), KeeperGlide.STRIDE_M_S, accel)
	return set_s <= t and _back_in_time(at, along, t + HANDLE_S + read_s, soonest(at, theirs), accel, _model_pts)


# His time to be stopped on `to` from where `motor` has him, up off a post
# first.
func time_to(to: Vector2, motor: KeeperMotor) -> float:
	var up: float = motor.post.rise_s if motor.rest == KeeperRoute.Rest.POST else 0.0
	return up + stride_s(_length(Vector2(motor.x, motor.z), to, _way_pts), motor)


# Striding `d` and stopping, the turn into it the T-push's share of the way.
static func stride_s(d: float, motor: KeeperMotor) -> float:
	return GoaliePushRules.time_to_set(d, KeeperGlide.STRIDE_M_S, motor.glide.accel)


# How soon the first of `who` gets a stick on a puck at `at`: straight at it at
# full thrust from the way he is going, his stick's length short of it; INF
# with none.
static func soonest(at: Vector2, who: Bodies) -> float:
	var best: float = INF
	for i: int in who.at.size():
		best = minf(best, _reaches_s(who.at[i], who.going[i], at))
	return best


static func _reaches_s(from: Vector2, going: Vector2, at: Vector2) -> float:
	var to: Vector2 = at - from
	var d: float = to.length() - GameRules.DEFAULT_STICK_LENGTH_M
	if d <= 0.0:
		return 0.0
	var top: float = GameRules.DEFAULT_SKATER_MAX_SPEED_M_S
	var v: float = minf(going.dot(to.normalized()), top)
	var stop: float = 0.0
	if v < 0.0:
		stop = -v / GameRules.DEFAULT_SKATER_STOP_DECEL_M_S2
		d += 0.5 * -v * stop
		v = 0.0
	var a: float = GameRules.DEFAULT_SKATER_THRUST_M_S2
	var to_top: float = (top * top - v * v) / (2.0 * a)
	if d <= to_top:
		return stop + (sqrt(v * v + 2.0 * a * d) - v) / a
	return stop + (top - v) / a + (d - to_top) / top


static func _first(at: Vector2, who: Bodies) -> Vector2:
	var best := Vector2.ZERO
	var soon: float = INF
	for i: int in who.at.size():
		var t: float = _reaches_s(who.at[i], who.going[i], at)
		if t < soon:
			soon = t
			best = who.at[i]
	return best


# The next of his way there: a point LOOK_M along it, faced; his spot and his
# turn on it at the end.
func _steer(motor: KeeperMotor) -> void:
	var at := Vector2(motor.x, motor.z)
	var end: Vector2 = SLOT * 0.3 if phase == Phase.BACK else stand_at(meet, _along)
	_length(at, end, _way_pts)
	var left: float = LOOK_M
	arriving = false
	for i: int in range(1, _way_pts.size()):
		var leg: float = _way_pts[i - 1].distance_to(_way_pts[i])
		if leg >= left:
			spot = _way_pts[i - 1].lerp(_way_pts[i], left / leg)
			facing = KeeperPositioning.facing(at, spot)
			return
		left -= leg
	spot = end
	arriving = true
	if phase != Phase.BACK:
		facing = KeeperPositioning.facing(Vector2.ZERO, Vector2(-_along, 0.0).rotated(-_along * TURNED_IN_RAD))


# The shorter way round the cage from `from` to `to`, its corners on `out`;
# its length.
static func _length(from: Vector2, to: Vector2, out: PackedVector2Array) -> float:
	var best: float = INF
	var side: float = 1.0
	for s: float in [1.0, -1.0]:
		var d: float = _way(from, to, s, out)
		if d < best:
			best = d
			side = s
	return _way(from, to, side, out)


# The way round the cage on `side`, corners it need not go by left out.
static func _way(from: Vector2, to: Vector2, side: float, out: PackedVector2Array) -> float:
	out.clear()
	out.append(from)
	var by_post := Vector2(side * CAGE_X, -POST_OUT_M)
	var behind := Vector2(side * CAGE_X, CAGE_Z)
	var going_in: bool = from.y > to.y
	var first: Vector2 = behind if going_in else by_post
	var second: Vector2 = by_post if going_in else behind
	if not _clear(from, to):
		if not _clear(from, second):
			out.append(first)
		if not _clear(out[out.size() - 1], to) or out.size() == 1:
			out.append(second)
	out.append(to)
	var d: float = 0.0
	for i: int in range(1, out.size()):
		d += out[i - 1].distance_to(out[i])
	return d


# Whether skating straight from `a` to `b` keeps him off the cage.
static func _clear(a: Vector2, b: Vector2) -> bool:
	var lo := Vector2(-CAGE_X + 0.01, 0.0)
	var hi := Vector2(CAGE_X - 0.01, CAGE_Z - 0.01)
	var way: Vector2 = b - a
	var t0: float = 0.0
	var t1: float = 1.0
	for axis: int in 2:
		if absf(way[axis]) < 1e-6:
			if a[axis] <= lo[axis] or a[axis] >= hi[axis]:
				return true
			continue
		var ta: float = (lo[axis] - a[axis]) / way[axis]
		var tb: float = (hi[axis] - a[axis]) / way[axis]
		t0 = maxf(t0, minf(ta, tb))
		t1 = minf(t1, maxf(ta, tb))
	return t0 >= t1


# His trip on the wire (KeeperWire); where he skates is planned afresh each
# look, and goes with it for the ticks between.
func wire(w: KeeperWire) -> void:
	phase = w.s8(phase)
	spot = w.v2_16(spot, KeeperWire.MM)
	facing = w.s32(facing, KeeperWire.ANGLE)
	arriving = w.bit(arriving)
	meet = w.v2_16(meet, KeeperWire.MM)
	send = w.v2_16(send, KeeperWire.ANGLE)
	_along = 1.0 if w.bit(_along > 0.0) else -1.0
	_meet_s = w.s16(_meet_s, KeeperWire.MS)
	_held_s = w.s16(_held_s, KeeperWire.MS)
