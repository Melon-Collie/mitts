class_name KeeperRim
extends RefCounted

# Stopping a rim behind his net: a loose puck on the ice whose path runs round
# behind the cage and on out the other side he goes and meets with his blade
# on its line, stops dead and leaves, when three things hold, each priced the
# pessimistic way KeeperFetch prices its race (every opponent at full sprint
# from the first instant, his stick's length short):
#   SET   he is set on its path before it gets there, his read to spare;
#   CUT   no stick of theirs reaches it upstream of him before it passes;
#   HOME  he is back on his post before the stopped puck can be a shot.
# A teammate with a stick on the meet before the puck has it instead. Pure, in
# the net's frame (x across, z back into the net, the ice in front −z).

enum Why { GOES, NO_RIM, OURS, NOT_SET, CUT_OFF, NOT_HOME }

const STEP_S: float = 1.0 / 30.0
const STEPS: int = 150
# A puck slower than this is not walked: it is the fetch's, or nobody's.
const MIN_SPEED_M_S: float = 2.0
# His body's half-width across the way he faces: half his chest and a pad
# outside it.
const BODY_M: float = KeeperAnatomy.CHEST_WIDTH_M * 0.5 + KeeperAnatomy.PAD_WIDTH_M
# How far across from the net's centre he meets it: clear of the cage's back
# corner by his body, on either side.
const MEET_X_M: float = GameRules.NET_BACK_HALF_WIDTH + BODY_M
# How far ahead of him his blade lies on the puck's line, held out.
const BLADE_AHEAD_M: float = 1.0
# The way round the cage: out past the post and past the back corner by his body.
const ROUND_X_M: float = GameRules.NET_BACK_HALF_WIDTH + BODY_M
const ROUND_Z_M: float = GameRules.NET_DEPTH + BODY_M
# A point of the way round the cage is passed from this near it.
const PASSED_M: float = 0.25

# Which side of the net he meets it on (the sign of x), where he stands, his
# turn there, and where his blade lies on the puck's line.
var side: float = 0.0
var spot := Vector2.ZERO
var facing: float = 0.0
var blade := Vector2.ZERO
# When the puck gets to his blade, from now.
var puck_s: float = 0.0
# Why the last plan came out as it did, and what each condition had to spare
# on the side it took (seconds; the read not yet taken off `set_margin_s`).
var why: int = Why.NO_RIM
var set_margin_s: float = 0.0
var cut_margin_s: float = 0.0
var home_margin_s: float = 0.0

var _path := PackedVector2Array()
var _best: float = -INF


func _init() -> void:
	_path.resize(STEPS)


# Whether he goes for the puck at `puck` (its height `height` over the ice)
# moving at `velocity` (`rise` upward), from where `motor` has him, with
# `opponents` where they are, `moving` as they are, and `mates` where they
# are; his read of the play `read_s`, his stick's speed out `stick_m_s`;
# `going` the side he is already out on for it (0 not yet). Out, he keeps to
# that side and is not asked again whether he is set in time: the price of
# getting set is for a trip not begun, and with the puck nearly on his blade
# it would call him late where he stands.
func plan(puck: Vector2, height: float, velocity: Vector2, rise: float, motor: KeeperMotor,
		opponents: PackedVector2Array, moving: PackedVector2Array, mates: PackedVector2Array, read_s: float,
		stick_m_s: float, going: float = 0.0) -> bool:
	why = Why.NO_RIM
	if velocity.length_squared() < MIN_SPEED_M_S * MIN_SPEED_M_S:
		return false
	var near: int = _walk(puck, height, velocity, rise)
	_best = -INF
	if going != 0.0:
		var meet: int = _passes(going)
		if meet < 0:
			return false
		_weigh(meet, motor, opponents, moving, stick_m_s)
	else:
		if near < 0:
			return false
		var far: int = _crossing(near + 1, -signf(_path[near].x))
		if far < 0:
			return false
		_weigh(near, motor, opponents, moving, stick_m_s)
		_weigh(far, motor, opponents, moving, stick_m_s)
	if KeeperFetch.their_time(blade, mates) < puck_s:
		why = Why.OURS
		return false
	var read: float = read_s if going == 0.0 else 0.0
	if going == 0.0 and set_margin_s - read <= 0.0:
		why = Why.NOT_SET
	elif cut_margin_s <= 0.0:
		why = Why.CUT_OFF
	elif home_margin_s - read <= 0.0:
		why = Why.NOT_HOME
	else:
		why = Why.GOES
	return why == Why.GOES


# Meeting it at step `meet` of the path weighed against the best so far (by
# the least of its three margins), and taken as the plan when it is better.
func _weigh(meet: int, motor: KeeperMotor, opponents: PackedVector2Array, moving: PackedVector2Array,
		stick_m_s: float) -> void:
	var at: Vector2 = _path[meet]
	var s: float = signf(at.x)
	var t_puck: float = float(meet + 1) * STEP_S
	var travel: Vector2 = (at - _path[meet - 1]).normalized() if meet > 0 else Vector2(-s, 0.0)
	# Downstream of his blade, his body off the boards by its half-width and
	# clear of the cage's back where he is behind it.
	var stands: Vector2 = at + travel * BLADE_AHEAD_M
	stands.y = minf(stands.y, _boards_z() - BODY_M)
	if absf(stands.x) < ROUND_X_M:
		stands.y = maxf(stands.y, ROUND_Z_M)
	var out_s: float = trip_time(Vector2(motor.x, motor.z), stands, s, motor)
	var set_s: float = t_puck - out_s - BLADE_AHEAD_M / stick_m_s
	var cut_s: float = INF
	for i: int in meet:
		cut_s = minf(cut_s, their_time(_path[i], opponents, moving) - float(i + 1) * STEP_S)
	var post := Vector2(s * GameRules.NET_HALF_WIDTH, 0.0)
	var back_s: float = trip_time(stands, post, s, motor)
	var home_s: float = their_time(at, opponents, moving) + _threat_s(at, post, opponents, moving) - t_puck - back_s
	var least: float = minf(set_s, minf(cut_s, home_s))
	if least <= _best:
		return
	_best = least
	side = s
	blade = at
	spot = stands
	facing = KeeperPositioning.facing(stands, at)
	puck_s = t_puck
	set_margin_s = set_s
	cut_margin_s = cut_s
	home_margin_s = home_s


# The least time a puck lying dead at `at` takes to be at the mouth beside
# `post` once a stick of theirs is on it: carried there at a skater's top
# speed, or passed there when another of them can be at the post to take it.
static func _threat_s(at: Vector2, post: Vector2, opponents: PackedVector2Array, moving: PackedVector2Array) -> float:
	var d: float = at.distance_to(post)
	var carried: float = d / GameRules.DEFAULT_SKATER_MAX_SPEED_M_S
	var passed: float = d / GameRules.DEFAULT_QUICK_PASS_POWER_M_S
	var first: float = their_time(at, opponents, moving)
	var taken: float = INF
	for i: int in opponents.size():
		if _skates_to(at, opponents[i], moving[i]) <= first + 1e-6:
			continue
		taken = minf(taken, maxf(passed, _skates_to(post, opponents[i], moving[i]) - first))
	return minf(carried, taken)


# How soon the first of `opponents`, moving at `moving`, gets a stick on a
# puck at `at`; INF with none.
static func their_time(at: Vector2, opponents: PackedVector2Array, moving: PackedVector2Array) -> float:
	var theirs: float = INF
	for i: int in opponents.size():
		theirs = minf(theirs, _skates_to(at, opponents[i], moving[i]))
	return theirs


# How soon a skater at `from` moving at `velocity` has his stick on `at`: what
# he has toward it now kept, built up to a skater's top speed at a skater's
# thrust, straight at it, his stick's length short of it. Speed he has any
# other way costs him nothing.
static func _skates_to(at: Vector2, from: Vector2, velocity: Vector2) -> float:
	var to: Vector2 = at - from
	var d: float = to.length() - GameRules.DEFAULT_STICK_LENGTH_M
	if d <= 0.0:
		return 0.0
	var top: float = GameRules.DEFAULT_SKATER_MAX_SPEED_M_S
	var push: float = GameRules.DEFAULT_SKATER_THRUST_M_S2
	var has: float = clampf(velocity.dot(to.normalized()), 0.0, top)
	var built_m: float = (top * top - has * has) / (2.0 * push)
	if built_m >= d:
		return (sqrt(has * has + 2.0 * push * d) - has) / push
	return (top - has) / push + (d - built_m) / top


# How long the way from `from` to `to` on `s`'s side takes him striding
# (`skate`), set on it: the way's length as one run, and CLOSE_S for what the
# run leaves out (the glide eases onto its spot over CLOSE_S where
# stride_time brakes as late as it can, and his edges take speed off through
# the turns). test_keeper_rim.gd holds it against the motor.
static func trip_time(from: Vector2, to: Vector2, s: float, motor: KeeperMotor) -> float:
	var run: float = 0.0
	var at: Vector2 = from
	for i: int in 3:
		var by: Vector2 = _next(at, to, s)
		run += at.distance_to(by)
		at = by
		if by == to:
			break
	return motor.glide.stride_time(run) + KeeperGlide.CLOSE_S


# Asks `motor` for the next of the way to `to` (turned `turn` there) on
# `s`'s side: striding, round the cage where it is between him and it, by the
# post and by the back corner, each skated on through at the T-push's speed
# the way he came to it (a point left turning in toward the next draws him
# across the cage's corner), not stopped on.
static func skate(motor: KeeperMotor, to: Vector2, turn: float, s: float) -> void:
	var at := Vector2(motor.x, motor.z)
	var by: Vector2 = _next(at, to, s)
	if by == to:
		motor.go_to(to, turn, KeeperRoute.Rest.FEET, Vector2.ZERO, true, true)
		return
	var on: Vector2 = (by - at).normalized()
	motor.go_to(by, KeeperPositioning.facing(at, by), KeeperRoute.Rest.FEET, on * motor.glide.t_push_speed,
			true, true)


# The next point of the way round the cage from `at` to `to`: `to` itself
# once nothing of the cage is between them.
static func _next(at: Vector2, to: Vector2, s: float) -> Vector2:
	var post := Vector2(s * ROUND_X_M, 0.0)
	var corner := Vector2(s * ROUND_X_M, ROUND_Z_M)
	var inside: bool = absf(at.x) < ROUND_X_M - PASSED_M
	if to.y > GameRules.NET_DEPTH:
		if at.y < ROUND_Z_M and inside:
			return post
		if at.y < ROUND_Z_M - PASSED_M and absf(to.x) < ROUND_X_M:
			return corner
	elif at.y > PASSED_M:
		if at.y > GameRules.NET_DEPTH and inside:
			return corner
		if absf(to.x) < ROUND_X_M:
			return post
	return to


# The loose puck's path into _path, on the ice, until it has crossed in behind
# the cage; the step it first crosses MEET_X_M there on, −1 for a puck that
# does not, or that is off the ice when it does.
func _walk(puck: Vector2, height: float, velocity: Vector2, rise: float) -> int:
	var p := Vector3(puck.x, height, GameRules.GOAL_LINE_Z + puck.y)
	var v := Vector3(velocity.x, rise, velocity.y)
	var was: Vector2 = puck
	var first: int = -1
	for i: int in STEPS:
		var stepped: Transform3D = AITrajectory.step_puck_3d(p, v, STEP_S)
		p = stepped.origin
		v = stepped.basis.x
		var now := Vector2(p.x, p.z - GameRules.GOAL_LINE_Z)
		_path[i] = now
		if first < 0 and _crosses(was, now, signf(was.x) if absf(was.x) > MEET_X_M else 0.0):
			if AITrajectory.is_puck_airborne(p, v):
				return -1
			first = i
		was = now
	return first


# The first step from `from` on that the path crosses MEET_X_M on side `s`
# behind the cage, going out; −1 for none.
func _crossing(from: int, s: float) -> int:
	for i: int in range(maxi(from, 1), STEPS):
		var was: Vector2 = _path[i - 1]
		var now: Vector2 = _path[i]
		if now.y > GameRules.NET_DEPTH and was.x * s < MEET_X_M and now.x * s >= MEET_X_M:
			return i
	return -1


# The first step of the path across MEET_X_M on side `s` behind the cage,
# either way; −1 for none. Where he is out for it: the puck is by then often
# between the two crossings, with no way in left to find.
func _passes(s: float) -> int:
	for i: int in range(1, STEPS):
		var was: float = _path[i - 1].x * s - MEET_X_M
		var now: float = _path[i].x * s - MEET_X_M
		if _path[i].y > GameRules.NET_DEPTH and was * now <= 0.0 and was != now:
			return i
	return -1


# Whether the step from `was` to `now` comes in across MEET_X_M behind the
# cage from outside it on side `s` (0: from either side).
static func _crosses(was: Vector2, now: Vector2, s: float) -> bool:
	if now.y <= GameRules.NET_DEPTH or s == 0.0:
		return false
	return was.x * s > MEET_X_M and now.x * s <= MEET_X_M


static func _boards_z() -> float:
	return GameRules.INNER_HALF_LENGTH - GameRules.GOAL_LINE_Z
