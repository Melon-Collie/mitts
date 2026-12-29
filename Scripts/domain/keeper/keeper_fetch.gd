class_name KeeperFetch
extends RefCounted

# A loose puck in front of him he goes and gets: in front of the goal line, or
# beside the post below it, never behind the cage (KeeperTrip's); slow enough to
# cover once there; that no opponent can get a stick on first; and that is no
# teammate's, who play every one they are on before the opponents are. One a
# single push from him he goes for on that alone; one further out, inside the
# dots, he strides out for only when an opponent is about to be on it. He
# covers it once it is in his reach (KeeperCover); this is the skate there.
# Pure, in the net's frame (x across, z back into the net, the ice in front −z).
#
# The race is priced against him: the opponent at full sprint from the first
# instant, straight at the puck, his stick's length short of it, so his time is
# never overestimated; and the keeper's own time the skate to where his glove
# lands on it and a drop onto it, with his read of the play as the margin to set
# out (he sees the opponent late). Once he has gone he goes on while he still
# wins it.

# Where he stands to cover a puck: this far short of it, past the front of his
# blade held out in the low ready with a puck's width to spare (~0.63 m), so
# he never skates his stick onto it, and inside the glove's reach on the ice
# ahead of his knees from the butterfly (KeeperCover's, to ~0.8 m).
const COVER_AHEAD_M: float = 0.7
# Behind the goal line, a puck this near the cage across is behind it.
const CAGE_CLEAR_M: float = GameRules.NET_HALF_WIDTH + GameRules.PUCK_COLLISION_RADIUS + 0.1
# The furthest out he goes for one: the dots.
const OUT_M: float = KeeperPositioning.DOT_LINE_M
# A puck stopping within this of where it is he goes to where it stops; one
# sliding on he meets, looked for this far ahead in steps this long.
const DYING_M: float = 1.0
const AHEAD_S: float = 2.0
const STEP_S: float = 0.1

# Where he skates to, and his turn there (square to the puck); and whether he
# strides out to it.
var spot := Vector2.ZERO
var facing: float = 0.0
var stride: bool = false


# Whether he goes for the puck at `puck` sliding at `velocity`, with
# `opponents` and his `teammates` where they are, from where `motor` has him;
# his read of the play `read_s`; `going` if he already has. Sets `spot`,
# `facing` and `stride`.
func plan(puck: Vector2, velocity: Vector2, motor: KeeperMotor, opponents: PackedVector2Array,
		teammates: PackedVector2Array, read_s: float, going: bool) -> bool:
	var at: Vector2 = _meets_at(puck, velocity, motor)
	if at.y > 0.0 and absf(at.x) < CAGE_CLEAR_M:
		return false
	var me := Vector2(motor.x, motor.z)
	var way: Vector2 = at - me
	var d: float = way.length()
	stride = d > motor.slide.glide_reach(motor.slide.push_speed) + COVER_AHEAD_M
	var theirs: float = their_time(at, opponents)
	if stride and (at.y > 0.0 or at.y < -OUT_M or theirs > KeeperTrip.NOBODY_NEAR_S):
		return false
	spot = at - way.normalized() * minf(COVER_AHEAD_M, d) if d > 1e-4 else me
	facing = KeeperPositioning.facing(spot, at)
	var mine: float = _his_time(me.distance_to(spot), motor, stride)
	if d > KeeperCover.FEET_M:
		var ours: float = their_time(at, teammates)
		if ours < INF and ours + KeeperTrip.CLAIM_S <= (minf(theirs, mine) if going else theirs):
			return false
	return mine + (0.0 if going else read_s) < theirs


static func _his_time(d: float, motor: KeeperMotor, striding: bool) -> float:
	var there: float = KeeperTrip.stride_s(d, motor) if striding \
			else KeeperFootwork.push_time(d, motor.footwork.t_push_speed, motor.footwork.accel)
	return there + motor.save_move.drop_s


# How soon the first of `opponents` gets a stick on a puck at `at`: at full
# sprint from the first instant, straight at it, his stick's length short of
# it; INF with none.
static func their_time(at: Vector2, opponents: PackedVector2Array) -> float:
	var theirs: float = INF
	for o: Vector2 in opponents:
		theirs = minf(theirs, maxf(o.distance_to(at) - GameRules.DEFAULT_STICK_LENGTH_M, 0.0)
				/ GameRules.DEFAULT_SKATER_MAX_SPEED_M_S)
	return theirs


# Where a puck at `at` sliding at `v` comes to rest.
static func _stops_at(at: Vector2, v: Vector2) -> Vector2:
	var speed: float = v.length()
	if speed < 1e-6:
		return at
	return at + v / speed * (speed * speed / (2.0 * GameRules.PUCK_ICE_DECEL_M_S2))


# Where he plays a puck at `at` sliding at `v`: where it stops, if that is near;
# else the first place on its way he is down on it by the time it gets there, if
# it is slow enough for his glove by then.
static func _meets_at(at: Vector2, v: Vector2, motor: KeeperMotor) -> Vector2:
	var rest: Vector2 = _stops_at(at, v)
	if at.distance_to(rest) <= DYING_M:
		return rest
	var speed: float = v.length()
	var way: Vector2 = v / speed
	var me := Vector2(motor.x, motor.z)
	for i: int in int(AHEAD_S / STEP_S) + 1:
		var t: float = i * STEP_S
		var now: float = speed - GameRules.PUCK_ICE_DECEL_M_S2 * t
		if now <= 0.0:
			break
		var by: Vector2 = at + way * 0.5 * (speed + now) * t
		if now <= KeeperCover.STOPS_M_S and _his_time(maxf(me.distance_to(by) - COVER_AHEAD_M, 0.0), motor, true) <= t:
			return by
	return rest
