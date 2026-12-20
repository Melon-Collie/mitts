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
# His turn on the way back, from along the boards to out from his post.
const BACK_TURN_RAD: float = PI * 0.5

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
# `opponents` and `mates` where they are; his read of the play `read_s`, his
# stick's speed out `stick_m_s`; `going` if he already has.
func plan(puck: Vector2, height: float, velocity: Vector2, rise: float, motor: KeeperMotor,
		opponents: PackedVector2Array, mates: PackedVector2Array, read_s: float, stick_m_s: float,
		going: bool) -> bool:
	why = Why.NO_RIM
	if velocity.length_squared() < MIN_SPEED_M_S * MIN_SPEED_M_S:
		return false
	var near: int = _walk(puck, height, velocity, rise)
	if near < 0:
		return false
	var far: int = _crossing(near + 1, -signf(_path[near].x))
	if far < 0:
		return false
	_best = -INF
	_weigh(near, motor, opponents, stick_m_s)
	_weigh(far, motor, opponents, stick_m_s)
	if KeeperFetch.their_time(blade, mates) < puck_s:
		why = Why.OURS
		return false
	if set_margin_s - (0.0 if going else read_s) <= 0.0:
		why = Why.NOT_SET
	elif cut_margin_s <= 0.0:
		why = Why.CUT_OFF
	elif home_margin_s - (0.0 if going else read_s) <= 0.0:
		why = Why.NOT_HOME
	else:
		why = Why.GOES
	return why == Why.GOES


# Meeting it at step `meet` of the path weighed against the best so far (by
# the least of its three margins), and taken as the plan when it is better.
func _weigh(meet: int, motor: KeeperMotor, opponents: PackedVector2Array, stick_m_s: float) -> void:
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
	var turn: float = absf(wrapf(KeeperPositioning.facing(stands, at) - motor.yaw, -PI, PI))
	var out_s: float = KeeperFootwork.push_time(_way_round(Vector2(motor.x, motor.z), stands, s),
			motor.footwork.t_push_speed, motor.footwork.accel) + motor.route.pivot_time(turn)
	var set_s: float = t_puck - out_s - BLADE_AHEAD_M / stick_m_s
	var cut_s: float = INF
	for i: int in meet:
		cut_s = minf(cut_s, KeeperFetch.their_time(_path[i], opponents) - float(i + 1) * STEP_S)
	var post := Vector2(s * GameRules.NET_HALF_WIDTH, 0.0)
	var back_s: float = KeeperFootwork.push_time(_way_round(stands, post, s), motor.footwork.t_push_speed,
			motor.footwork.accel) + motor.route.pivot_time(BACK_TURN_RAD)
	var home_s: float = KeeperFetch.their_time(at, opponents) + _threat_s(at, post, opponents) - t_puck - back_s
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
static func _threat_s(at: Vector2, post: Vector2, opponents: PackedVector2Array) -> float:
	var d: float = at.distance_to(post)
	var carried: float = d / GameRules.DEFAULT_SKATER_MAX_SPEED_M_S
	var passed: float = d / GameRules.DEFAULT_QUICK_PASS_POWER_M_S
	var first: float = KeeperFetch.their_time(at, opponents)
	var taken: float = INF
	for o: Vector2 in opponents:
		var on_puck: float = maxf(o.distance_to(at) - GameRules.DEFAULT_STICK_LENGTH_M, 0.0) \
				/ GameRules.DEFAULT_SKATER_MAX_SPEED_M_S
		if on_puck <= first + 1e-6:
			continue
		var on_post: float = maxf(o.distance_to(post) - GameRules.DEFAULT_STICK_LENGTH_M, 0.0) \
				/ GameRules.DEFAULT_SKATER_MAX_SPEED_M_S
		taken = minf(taken, maxf(passed, on_post - first))
	return minf(carried, taken)


# How far he skates from `from` to `to` on `s`'s side of the net, round the
# cage where it is between them: out past the post, then past the back corner.
static func _way_round(from: Vector2, to: Vector2, s: float) -> float:
	var at: Vector2 = from
	var d: float = 0.0
	var front: bool = from.y < 0.0
	if front == (to.y > GameRules.NET_DEPTH):
		var first := Vector2(s * ROUND_X_M, 0.0 if front else ROUND_Z_M)
		var second := Vector2(s * ROUND_X_M, ROUND_Z_M if front else 0.0)
		if absf(at.x) < ROUND_X_M:
			d += at.distance_to(first)
			at = first
		if absf(to.x) < ROUND_X_M:
			d += at.distance_to(second)
			at = second
	return d + at.distance_to(to)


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


# Whether the step from `was` to `now` comes in across MEET_X_M behind the
# cage from outside it on side `s` (0: from either side).
static func _crosses(was: Vector2, now: Vector2, s: float) -> bool:
	if now.y <= GameRules.NET_DEPTH or s == 0.0:
		return false
	return was.x * s > MEET_X_M and now.x * s <= MEET_X_M


static func _boards_z() -> float:
	return GameRules.INNER_HALF_LENGTH - GameRules.GOAL_LINE_Z
