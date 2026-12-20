extends GutTest

# Stopping a rim behind his net (KeeperRim): a puck on the ice that runs round
# behind the cage and on out the other side, gone for when he is set on its
# line first, no stick of theirs cuts it off upstream and he is home before
# it can be a shot; left to a teammate who has it first.

const READ_S: float = 0.13
const REST: float = AITrajectory.PUCK_REST_HEIGHT_M
const TOP: float = GameRules.DEFAULT_SKATER_MAX_SPEED_M_S
const STICK: float = GameRules.DEFAULT_STICK_LENGTH_M
# The most the plan may price a trip under what the motor takes: inside the
# least read any tier sets out with.
const UNDER_S: float = -0.12
const DT: float = preload("res://Scripts/game/constants.gd").TICK_DURATION

var _motor := KeeperMotor.new()
var _rim := KeeperRim.new()
var _stick_m_s: float = GoalieSkillProfile.hard().blocker_react_max_speed_mps
# A rim down the side boards from well out, slow enough to be set for.
var _puck := Vector2(GameRules.INNER_HALF_WIDTH - 0.2, -20.0)
var _slow := Vector2(0.0, 14.0)


func before_each() -> void:
	_motor = KeeperMotor.new()
	_motor.z = -CreaseRules.ARC_RADIUS
	_rim = KeeperRim.new()
	_puck = Vector2(GameRules.INNER_HALF_WIDTH - 0.2, -20.0)
	_slow = Vector2(0.0, 14.0)


func _plan(opponents: PackedVector2Array = PackedVector2Array(), mates: PackedVector2Array = PackedVector2Array(),
		read_s: float = READ_S, going: bool = false) -> bool:
	# Each of them at top speed toward centre ice's end of the rink, as _man's is.
	var moving := PackedVector2Array()
	moving.resize(opponents.size())
	moving.fill(Vector2(0.0, TOP))
	return _rim.plan(_puck, REST, _slow, 0.0, _motor, opponents, moving, mates, read_s, _stick_m_s, going)


# A man of theirs who gets a stick on `at` in `s` seconds, straight out from
# it up the ice and coming at top speed.
func _man(at: Vector2, s: float) -> Vector2:
	return at + Vector2(0.0, -1.0) * (STICK + s * TOP)


func test_a_rim_with_nobody_near_is_his() -> void:
	assert_true(_plan(), "alone: he goes")
	assert_eq(_rim.why, KeeperRim.Why.GOES)
	assert_almost_eq(absf(_rim.blade.x), KeeperRim.MEET_X_M, 0.6, "his blade clear of the cage's corner")
	assert_gt(_rim.blade.y, GameRules.NET_DEPTH, "behind the cage's back")
	assert_gt(_rim.spot.y, GameRules.NET_DEPTH, "and so is he")
	assert_lt(_rim.spot.y, GameRules.INNER_HALF_LENGTH - GameRules.GOAL_LINE_Z - KeeperRim.BODY_M + 1e-4,
			"off the boards by his body")
	assert_almost_eq(_rim.spot.distance_to(_rim.blade), KeeperRim.BLADE_AHEAD_M, 0.6, "the blade held out ahead")
	assert_almost_eq(KeeperPositioning.facing(_rim.spot, _rim.blade), _rim.facing, 1e-5, "turned to it")
	assert_gt(_rim.puck_s, 0.0)


func test_the_mirrored_rim_is_the_mirrored_plan() -> void:
	assert_true(_plan())
	var side: float = _rim.side
	var spot: Vector2 = _rim.spot
	var puck_s: float = _rim.puck_s
	_puck.x = -_puck.x
	assert_true(_plan(), "from the other side")
	assert_eq(_rim.side, -side)
	assert_almost_eq(_rim.spot.x, -spot.x, 1e-4)
	assert_almost_eq(_rim.spot.y, spot.y, 1e-4)
	assert_almost_eq(_rim.puck_s, puck_s, 1e-5)


func test_a_puck_that_does_not_rim_through_is_not_his() -> void:
	_slow = Vector2(0.0, 1.5)
	assert_false(_plan(), "too slow to walk")
	assert_eq(_rim.why, KeeperRim.Why.NO_RIM)
	_slow = Vector2(0.0, 9.0)
	assert_false(_plan(), "dies before it is through")
	assert_eq(_rim.why, KeeperRim.Why.NO_RIM)
	_puck = Vector2(0.0, -15.0)
	_slow = Vector2(0.0, 14.0)
	assert_false(_plan(), "at his net, not round it")
	assert_eq(_rim.why, KeeperRim.Why.NO_RIM)


func test_a_puck_in_the_air_behind_the_net_is_not_his() -> void:
	var from := Vector2(5.0, 3.0)
	var along := Vector2(-15.0, 0.0)
	_rim.plan(from, REST, along, 0.0, _motor, PackedVector2Array(), PackedVector2Array(), PackedVector2Array(), READ_S, _stick_m_s, false)
	assert_ne(_rim.why, KeeperRim.Why.NO_RIM, "on the ice it is a rim")
	_rim.plan(from, 1.0, along, 3.0, _motor, PackedVector2Array(), PackedVector2Array(), PackedVector2Array(), READ_S, _stick_m_s, false)
	assert_eq(_rim.why, KeeperRim.Why.NO_RIM, "in the air it is not")


func test_he_has_to_be_set_first_with_his_read_to_spare() -> void:
	assert_true(_plan())
	var spare: float = _rim.set_margin_s
	assert_gt(spare, READ_S)
	assert_false(_plan(PackedVector2Array(), PackedVector2Array(), spare + 0.02), "not by his read: he stays")
	assert_eq(_rim.why, KeeperRim.Why.NOT_SET)
	assert_true(_plan(PackedVector2Array(), PackedVector2Array(), spare + 0.02, true), "once going, on")


func test_a_stick_of_theirs_upstream_cuts_it_off() -> void:
	assert_true(_plan())
	var corner := Vector2(GameRules.INNER_HALF_WIDTH - 0.5, -4.0)
	assert_false(_plan(PackedVector2Array([corner])), "a man standing on its way")
	assert_eq(_rim.why, KeeperRim.Why.CUT_OFF)
	assert_lt(_rim.cut_margin_s, 0.0)


func test_he_has_to_be_home_before_it_can_be_a_shot() -> void:
	assert_true(_plan())
	var blade: Vector2 = _rim.blade
	var late := PackedVector2Array([_man(blade, _rim.puck_s + 0.2)])
	assert_false(_plan(late), "a man on it just after him: he stays")
	assert_eq(_rim.why, KeeperRim.Why.NOT_HOME)
	assert_gt(_rim.cut_margin_s, 0.0, "who could not have cut it off")
	var far := PackedVector2Array([_man(blade, _rim.puck_s + 5.0)])
	assert_true(_plan(far), "a man seconds off: he goes")


func test_a_teammate_first_to_it_has_it() -> void:
	assert_true(_plan())
	var mate := PackedVector2Array([_rim.blade + Vector2(0.0, -1.0)])
	assert_false(_plan(PackedVector2Array(), mate))
	assert_eq(_rim.why, KeeperRim.Why.OURS)


# The trip as the motor skates it, asked at the planner's rate: seconds until
# he is idle on `to`.
func _skated(to: Vector2, facing: float, s: float) -> float:
	for tick: int in 600:
		if tick % 3 == 0:
			KeeperRim.skate(_motor, to, facing, s)
		_motor.step(DT)
		if _motor.is_idle() and Vector2(_motor.x, _motor.z).distance_to(to) < 0.01:
			return float(tick + 1) * DT
	return INF


func test_the_trip_is_priced_as_the_motor_skates_it() -> void:
	for start: Vector2 in [Vector2(0.0, -CreaseRules.ARC_RADIUS), Vector2(0.0, -0.6), Vector2(-0.9, -0.4),
			Vector2(0.9, -0.4)]:
		for stand: Vector2 in [Vector2(0.58, 2.63), Vector2(2.58, 2.63)]:
			_motor = KeeperMotor.new()
			_motor.x = start.x
			_motor.z = start.y
			var plan: float = KeeperRim.trip_time(start, stand, 1.0, _motor)
			var took: float = _skated(stand, KeeperPositioning.facing(stand, stand + Vector2(1.0, 0.5)), 1.0)
			assert_between(plan - took, UNDER_S, 0.3, "out from %s to %s: planned %.2f, took %.2f" % [start, stand, plan, took])
			var home: Vector2 = _motor.post.overlap_spot(Vector2(GameRules.NET_HALF_WIDTH, 0.0), 1.0)
			plan = KeeperRim.trip_time(stand, home, 1.0, _motor)
			took = _skated(home, 0.0, 1.0)
			assert_between(plan - took, UNDER_S, 0.3, "home from %s: planned %.2f, took %.2f" % [stand, plan, took])


func test_he_goes_round_the_cage_not_through_it() -> void:
	var stand := Vector2(0.58, 2.63)
	for tick: int in 300:
		if tick % 3 == 0:
			KeeperRim.skate(_motor, stand, 0.0, 1.0)
		_motor.step(DT)
		var behind_line: bool = _motor.z > 0.0 and _motor.z < GameRules.NET_DEPTH
		assert_false(behind_line and absf(_motor.x) < GameRules.NET_BACK_HALF_WIDTH + 0.5 * KeeperRim.BODY_M,
				"in the cage at tick %d: (%.2f, %.2f)" % [tick, _motor.x, _motor.z])
	assert_almost_eq(Vector2(_motor.x, _motor.z).distance_to(stand), 0.0, 0.01, "and gets there")


func test_a_forechecker_is_priced_from_how_he_is_skating() -> void:
	var at := Vector2(0.0, 3.0)
	var from := PackedVector2Array([Vector2(0.0, -17.0)])
	var still: float = KeeperRim.their_time(at, from, PackedVector2Array([Vector2.ZERO]))
	var flying: float = KeeperRim.their_time(at, from, PackedVector2Array([Vector2(0.0, TOP)]))
	var away: float = KeeperRim.their_time(at, from, PackedVector2Array([Vector2(0.0, -TOP)]))
	assert_almost_eq(flying, KeeperFetch.their_time(at, from), 1e-4, "at top speed at it: the fetch's sprint")
	assert_gt(still, flying, "from a standstill he is later")
	assert_almost_eq(away, still, 1e-5, "and skating away buys him nothing")
